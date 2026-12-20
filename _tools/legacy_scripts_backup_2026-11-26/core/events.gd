extends Node
## Events — шина сигналов. Любая система сообщает о событиях здесь,
## другие системы и UI подписываются. Никаких прямых ссылок между системами.

signal status_message(text: String)
signal wave_started(wave: int)
signal wave_cleared(wave: int)
signal phase_changed(phase: StringName)
signal gate_toggled(open: bool)
signal gate_damaged(hp: float, max_hp: float)
signal gate_destroyed
signal wall_damaged(section_id: int, hp: float, max_hp: float)
signal wall_destroyed(section_id: int)
signal keep_damaged(hp: float, max_hp: float)
signal unit_died(faction: StringName, kind: StringName)
signal reserve_changed(kind: StringName, remaining: int)
signal selection_changed(count: int)
signal beacon_lit(beacon_id: int, ally_id: StringName, travel_time: float)
signal ally_arrived(beacon_id: int, ally_id: StringName)
signal supply_changed(value: float, max_value: float)
signal supply_post_destroyed(post_id: int)
signal starvation_tick
signal battle_won(wave: int, prestige: int)
signal battle_lost(wave: int, prestige: int)
signal next_wave_info(composition: Dictionary)


func status(text: String) -> void:
	status_message.emit(text)


func clear_status() -> void:
	status_message.emit("")
