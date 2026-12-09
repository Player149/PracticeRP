extends RefCounted

const SPECIES_COUNT := 4

static func load_data(path: String) -> Dictionary:
	if path.is_empty() or not FileAccess.file_exists(path):
		return {}
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	return data if data is Dictionary else {}

static func number(data: Dictionary, key: String, minimum: int) -> int:
	var value = data.get(key)
	if value is int or value is float:
		return maxi(minimum, int(value))
	return minimum

static func species_list(data: Dictionary, key: String, maximum: int, unique: bool) -> Array[int]:
	var items: Array[int] = []
	var source = data.get(key, [])
	if source is Array:
		for value in source:
			if items.size() >= maximum:
				break
			if value is int or value is float:
				var kind := int(value)
				if kind >= 0 and kind < SPECIES_COUNT and (not unique or not items.has(kind)):
					items.append(kind)
	return items

static func save_data(path: String, data: Dictionary) -> void:
	if path.is_empty():
		return
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("Could not open progress save: %s" % path)
		return
	file.store_string(JSON.stringify(data))
