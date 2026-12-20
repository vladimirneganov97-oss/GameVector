extends Node
## Автозагрузка «Sfx» (Project Settings → Autoload → audio_bank.gd, имя Sfx).
## Читает res://audio/sound_manifest.json и проигрывает звуки по имени, по кадру анимации
## и по событиям курса. Не проверялось в запущенном движке (Godot 4.x): сначала прогнать сцену-тест.

const AUDIO_ROOT := "res://audio/"
const MANIFEST := "res://audio/sound_manifest.json"
const BUSES := ["UI", "Combat", "Siege", "World", "Ambience", "Course", "Stinger", "Music"]
const DEFAULT_DB := {"Music": -4.0, "Ambience": -2.0, "UI": 0.0, "Combat": 0.0, "Siege": 0.0, "World": 0.0, "Course": 0.0, "Stinger": 0.0}
const VOICE_LIMIT := {"UI": 6, "Combat": 24, "Siege": 8, "World": 12, "Course": 4, "Stinger": 3, "Ambience": 8, "Music": 2}
const MIN_GAP_MS := 35         # не чаще одного звука с одним именем за 35 мс
const MAX_DIST := 900.0        # слышимость позиционных звуков, px

var _m: Dictionary = {}
var _streams: Dictionary = {}  # имя → Array[AudioStream]
var _last_idx: Dictionary = {}
var _last_ms: Dictionary = {}
var _players: Array = []       # все AudioStreamPlayer/2D
var _music_a: AudioStreamPlayer
var _music_b: AudioStreamPlayer
var _music_cur := ""
var _amb: Dictionary = {}      # имя → AudioStreamPlayer
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # звуки совета и событий работают на паузе
	_rng.randomize()
	_make_buses()
	var f := FileAccess.open(MANIFEST, FileAccess.READ)
	if f == null:
		push_warning("Sfx: нет %s, звук отключён" % MANIFEST)
		return
	var parsed = JSON.parse_string(f.get_as_text())
	if parsed is Dictionary:
		_m = parsed
	_music_a = _new_player("Music")
	_music_b = _new_player("Music")


func _make_buses() -> void:
	for b in BUSES:
		if AudioServer.get_bus_index(b) == -1:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, b)
			AudioServer.set_bus_send(i, "Master")
			AudioServer.set_bus_volume_db(i, DEFAULT_DB.get(b, 0.0))


func _new_player(bus: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.bus = bus
	p.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(p)
	return p


# ───────────── загрузка ─────────────
func _get_streams(sound: String) -> Array:
	if _streams.has(sound):
		return _streams[sound]
	var arr: Array = []
	var info: Dictionary = _m.get("sounds", {}).get(sound, {})
	for file in info.get("files", []):
		var s = load(AUDIO_ROOT + file)
		if s == null:
			continue
		if info.get("loop", false):
			if s is AudioStreamOggVorbis:
				s.loop = true
			elif s is AudioStreamWAV:
				s.loop_mode = AudioStreamWAV.LOOP_FORWARD
				s.loop_end = s.data.size() / (2 if s.stereo else 1) / 2
		arr.append(s)
	_streams[sound] = arr
	return arr


func has_sound(sound: String) -> bool:
	return _m.get("sounds", {}).has(sound)


func _pick(sound: String, arr: Array) -> AudioStream:
	if arr.size() == 1:
		return arr[0]
	var i := _rng.randi() % arr.size()
	if i == _last_idx.get(sound, -1):
		i = (i + 1) % arr.size()  # один и тот же вариант два раза подряд не играем
	_last_idx[sound] = i
	return arr[i]


func _busy(bus: String) -> int:
	var n := 0
	for p in _players:
		if is_instance_valid(p) and p.playing and p.bus == bus:
			n += 1
	return n


func _free_player(pos_aware: bool, bus: String) -> Node:
	for p in _players:
		if is_instance_valid(p) and not p.playing and (p is AudioStreamPlayer2D) == pos_aware:
			p.bus = bus
			return p
	var np: Node
	if pos_aware:
		var p2 := AudioStreamPlayer2D.new()
		p2.max_distance = MAX_DIST
		p2.attenuation = 1.6
		np = p2
	else:
		np = AudioStreamPlayer.new()
	np.process_mode = Node.PROCESS_MODE_ALWAYS
	np.bus = bus
	add_child(np)
	_players.append(np)
	return np


# ───────────── основное API ─────────────
## Проиграть звук по имени. pos = Vector2.INF → без позиции (интерфейс, курс).
func play(sound: String, pos: Vector2 = Vector2.INF, vol_db: float = 0.0, pitch_var: float = 0.05) -> Node:
	var info: Dictionary = _m.get("sounds", {}).get(sound, {})
	if info.is_empty():
		return null
	var arr := _get_streams(sound)
	if arr.is_empty():
		return null
	var now := Time.get_ticks_msec()
	if now - int(_last_ms.get(sound, -1000)) < MIN_GAP_MS:
		return null
	var bus: String = info.get("bus", "World")
	if _busy(bus) >= int(VOICE_LIMIT.get(bus, 12)):
		return null
	_last_ms[sound] = now
	var p = _free_player(pos != Vector2.INF, bus)
	p.stream = _pick(sound, arr)
	p.volume_db = vol_db
	p.pitch_scale = 1.0 + _rng.randf_range(-pitch_var, pitch_var)
	if p is AudioStreamPlayer2D:
		p.global_position = pos
	p.play()
	return p


## Цепочка звуков с задержками: [[имя, секунд], ...]
func play_seq(items: Array) -> void:
	for it in items:
		var name: String = it[0]
		var delay: float = float(it[1])
		if delay <= 0.0:
			play(name)
		else:
			get_tree().create_timer(delay, true).timeout.connect(play.bind(name))


# ───────────── кадры анимации (pixel_kit: units/*.json, civilians/*.json) ─────────────
## Вызывать при смене кадра: frame = индекс колонки в листе (idle 0–3, walk 4–11, attack/work 12–17, hurt 18–19, dead 20+).
func unit_frame(unit: String, anim: String, frame: int, pos: Vector2, surface: String = "grass") -> void:
	var fe: Dictionary = _m.get("frame_events", {})
	var table: Dictionary = fe.get("units", {}).get(unit, fe.get("civilians", {}).get(unit, {}))
	var sound = table.get(anim, {}).get(str(frame), "")
	if sound == "":
		return
	if sound == "footstep":
		sound = "footstep_" + surface  # grass | stone | wood
	play(sound, pos)


func fx_frame(fx_key: String, pos: Vector2) -> void:
	var s = _m.get("fx_events", {}).get(fx_key, "")
	if s != "":
		play(s, pos)


func projectile(kind: String, stage: String, pos: Vector2) -> void:
	var s = _m.get("projectile_events", {}).get(kind, {}).get(stage, "")
	if s != "":
		play(s, pos)


func siege_engine(kind: String, stage: String, pos: Vector2) -> void:
	var s = _m.get("siege_engine_events", {}).get(kind, {}).get(stage, "")
	if s != "":
		play(s, pos)


# ───────────── музыка и фон ─────────────
func play_music(sound: String, fade: float = 1.5) -> void:
	if sound == _music_cur or not has_sound(sound):
		return
	_music_cur = sound
	var arr := _get_streams(sound)
	if arr.is_empty():
		return
	var incoming := _music_b if _music_a.playing and _music_a.volume_db > -40.0 else _music_a
	var outgoing := _music_a if incoming == _music_b else _music_b
	incoming.stream = arr[0]
	incoming.volume_db = -60.0
	incoming.play()
	var tw := create_tween().set_parallel(true)
	tw.tween_property(incoming, "volume_db", 0.0, fade)
	tw.tween_property(outgoing, "volume_db", -60.0, fade)
	tw.chain().tween_callback(outgoing.stop)


func stop_music(fade: float = 1.0) -> void:
	_music_cur = ""
	for p in [_music_a, _music_b]:
		var tw := create_tween()
		tw.tween_property(p, "volume_db", -60.0, fade)
		tw.tween_callback(p.stop)


## Набор фоновых петель: set_ambience(["amb_day", "amb_river"]). Остальные затухают.
func set_ambience(names: Array, fade: float = 2.0) -> void:
	for n in _amb.keys():
		if not names.has(n):
			var old: AudioStreamPlayer = _amb[n]
			var tw := create_tween()
			tw.tween_property(old, "volume_db", -60.0, fade)
			tw.tween_callback(old.queue_free)
			_amb.erase(n)
	for n in names:
		if _amb.has(n) or not has_sound(n):
			continue
		var arr := _get_streams(n)
		if arr.is_empty():
			continue
		var p := _new_player("Ambience")
		p.stream = arr[0]
		p.volume_db = -60.0
		p.play()
		create_tween().tween_property(p, "volume_db", 0.0, fade)
		_amb[n] = p


# ───────────── система курса ─────────────
func course_engine(key: String) -> void:   # will_gain, focus_start, event_open, ...
	var s = _m.get("course_bindings", {}).get("engine", {}).get(key, "")
	if s != "":
		play(s)


func axis_changed(axis: String, delta: int) -> void:   # axis: "d" | "z" | "c"
	if delta == 0:
		return
	var s = _m.get("course_bindings", {}).get("axis", {}).get(axis, {}).get("up" if delta > 0 else "down", "")
	if s != "":
		play(s)


func focus_done(focus_id: String, big: bool = false) -> void:
	var list: Array = _m.get("course_bindings", {}).get("focus", {}).get(focus_id, [])
	if list.is_empty():
		course_engine("focus_complete_big" if big else "focus_complete")
		return
	var t := 0.0
	for s in list:
		if has_sound(s):
			play_seq([[s, t]])
			t += 0.45


func event_opened(event_id: String) -> void:
	var list: Array = _m.get("course_bindings", {}).get("events", {}).get(event_id, ["event_open"])
	play_seq([[list[0], 0.0]])
	if list.size() > 1 and has_sound(list[1]):
		play_seq([[list[1], 0.5]])


func year_card(year: int) -> void:
	var yc := "sting_year_late"
	if year < 986:
		yc = "sting_year_pagan"
	elif year < 995:
		yc = "sting_year_faith"
	elif year < 1010:
		yc = "sting_year_frontier"
	play(yc)
	play_seq([["gong_year", 0.0]])


## faction: "rus" | "pecheneg"; final = последняя волна (1014–1015).
func wave_start(faction: String = "rus", final: bool = false) -> void:
	var key := "final" if final else faction
	var seq: Array = _m.get("course_bindings", {}).get("wave_start", {}).get(key, [])
	var t := 0.0
	for s in seq:
		play_seq([[s, t]])
		t += 0.7


func wave_end(kind: String) -> void:   # repelled | victory_campaign | defeat
	var seq: Array = _m.get("course_bindings", {}).get("wave_end", {}).get(kind, [])
	var t := 0.0
	for s in seq:
		play_seq([[s, t]])
		t += 1.2


func music_for(state: String, faith: String = "", steppe: bool = false, wave: int = 1) -> void:
	match state:
		"menu":
			play_music("mus_menu")
		"build":
			play_music("mus_build")
		"council":
			play_music("mus_orthodox" if faith == "orthodox" else ("mus_pagan" if faith == "pagan" else "mus_build"))
		"siege":
			if steppe:
				play_music("mus_steppe")
			else:
				play_music("mus_siege_a" if wave <= 5 else "mus_siege_b")
		"epilogue":
			play_music("mus_epilogue")
	var amb: Array = ["amb_steppe_wind"] if (steppe and state == "siege") else ["amb_day"]
	set_ambience(amb)
