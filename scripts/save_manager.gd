class_name SaveManager
extends RefCounted
## Сохранения. Запись атомарная (через временный файл) с резервной копией .bak,
## чтение при повреждении основного файла берёт копию. В файл пишется версия формата.

const SAVE_DIRECTORY := "user://defense_saves"
## Версия формата. Поднимай при изменении структуры сохранения и добавляй шаг в _migrate().
const SAVE_VERSION := 1


func _slot_path(slot: int) -> String:
	return "%s/slot_%d.json" % [SAVE_DIRECTORY, slot]


func save_game(slot: int, data: Dictionary) -> bool:
	DirAccess.make_dir_recursive_absolute(SAVE_DIRECTORY)
	var path := _slot_path(slot)
	var temp_path := path + ".tmp"
	var backup_path := path + ".bak"
	var payload := data.duplicate()
	payload["save_version"] = SAVE_VERSION
	var file := FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		push_error("Cannot open save slot: " + temp_path)
		return false
	file.store_string(JSON.stringify(payload))
	file.close()
	# Прежнее сохранение остаётся копией, пока новое не встало на место.
	if FileAccess.file_exists(path):
		DirAccess.copy_absolute(path, backup_path)
		DirAccess.remove_absolute(path)
	if DirAccess.rename_absolute(temp_path, path) != OK:
		if DirAccess.copy_absolute(temp_path, path) != OK:
			push_error("Cannot finalize save slot: " + path)
			return false
		DirAccess.remove_absolute(temp_path)
	return true


func has_save(slot: int) -> bool:
	return FileAccess.file_exists(_slot_path(slot))


func load_game(slot: int) -> Dictionary:
	var path := _slot_path(slot)
	var data := _read_dictionary(path)
	if data.is_empty():
		data = _read_dictionary(path + ".bak")
		if not data.is_empty():
			push_warning("Save slot %d was damaged; restored from backup." % slot)
	if data.is_empty():
		return {}
	return _migrate(data)


func delete_game(slot: int) -> bool:
	var path := _slot_path(slot)
	for extra in [path + ".bak", path + ".tmp"]:
		if FileAccess.file_exists(extra):
			DirAccess.remove_absolute(extra)
	if not FileAccess.file_exists(path):
		return false
	return DirAccess.remove_absolute(path) == OK


func slot_summary(slot: int) -> Dictionary:
	var data := load_game(slot)
	if data.is_empty():
		return {"exists": false}
	data["exists"] = true
	return data


func _read_dictionary(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	return parsed


## Приводит старые сохранения к текущей версии. Сейчас все поля совместимы:
## версия 0 (до появления save_version) читается без изменений.
func _migrate(data: Dictionary) -> Dictionary:
	var version := int(data.get("save_version", 0))
	if version > SAVE_VERSION:
		push_warning("Save made by a newer game version (%d > %d)." % [version, SAVE_VERSION])
	# Пример шага на будущее:
	# if version < 2:
	#     data["new_field"] = default_value
	data["save_version"] = SAVE_VERSION
	return data
