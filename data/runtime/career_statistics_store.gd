extends RefCounted
## One atomic, replaceable record per player run. Autosaves/reloads replace the
## same identity, not another sample. Simulations never call this store.

const ANALYTICS := preload("res://data/runtime/run_analytics.gd")
var directory: String
var error_message := ""


func _init(path := "user://save/statistics") -> void:
	directory = path.trim_suffix("/")


func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > 16 * 1024 * 1024:
		return {}
	var parser := JSON.new()
	if parser.parse(file.get_as_text()) != OK:
		return {}
	var parsed: Variant = parser.data
	if not parsed is Dictionary or int(parsed.get("version", 0)) != 1 or not parsed.get("id") is String or not parsed.get("battles") is Array or not parsed.get("entities") is Dictionary:
		return {}
	return parsed


func records() -> Array[Dictionary]:
	error_message = ""
	var result: Array[Dictionary] = []
	var folder := DirAccess.open(directory)
	if folder == null:
		return result
	var names := {}
	for file in folder.get_files():
		if file.ends_with(".json") or file.ends_with(".json.bak"):
			names[file.trim_suffix(".bak")] = true
	for file: String in names:
		var record := _read(directory.path_join(file))
		if record.is_empty():
			record = _read(directory.path_join(file + ".bak"))
		if record.is_empty():
			error_message = "Some history records could not be read. Their files have been preserved."
		else:
			result.append(record)
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if float(a.get("started_at", 0)) != float(b.get("started_at", 0)):
			return float(a.get("started_at", 0)) < float(b.get("started_at", 0))
		return String(a.id) < String(b.id))
	return result


func checkpoint(run: RunState, new_run := false) -> Error:
	var record := ANALYTICS.snapshot(run)
	var error := _write(record)
	if error != OK:
		return error
	if new_run:
		for previous in records():
			if previous.id != record.id and previous.get("status", "") == "active":
				previous.status = "abandoned"
				error = _write(previous)
				if error != OK:
					return error
	return OK


func _write(record: Dictionary) -> Error:
	var error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory))
	if error != OK:
		return error
	var path := directory.path_join(String(record.id).sha256_text() + ".json")
	var backup := path + ".bak"
	# Do not destroy a damaged record when neither generation is readable.
	if FileAccess.file_exists(path) and _read(path).is_empty() and _read(backup).is_empty():
		return ERR_FILE_CORRUPT
	var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(record))
	file.flush()
	var write_error := file.get_error()
	file.close()
	if write_error != OK or _read(path + ".tmp").is_empty():
		return ERR_FILE_CANT_WRITE
	if FileAccess.file_exists(path):
		if not _read(path).is_empty():
			if FileAccess.file_exists(backup):
				error = DirAccess.remove_absolute(ProjectSettings.globalize_path(backup))
				if error != OK:
					return error
			error = DirAccess.rename_absolute(ProjectSettings.globalize_path(path), ProjectSettings.globalize_path(backup))
		else:
			error = DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		if error != OK:
			return error
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(path + ".tmp"), ProjectSettings.globalize_path(path))
