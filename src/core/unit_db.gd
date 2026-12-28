class_name UnitDB
extends RefCounted
## Lazily loaded registry of all unit types.

const PATH := "res://data/units.json"

static var _types: Dictionary = {}


static func get_type(type_id: String) -> UnitType:
	_ensure_loaded()
	assert(_types.has(type_id), "Unknown unit type: %s" % type_id)
	return _types.get(type_id)


static func has_type(type_id: String) -> bool:
	_ensure_loaded()
	return _types.has(type_id)


static func all_ids() -> Array:
	_ensure_loaded()
	return _types.keys()


## A faction's base creatures, tier 1 to 5 (town upgrades left out).
static func ids_for_faction(faction: String) -> Array:
	_ensure_loaded()
	var out := []
	for id in _types:
		if _types[id].faction == faction and _types[id].upgrade_of == "":
			out.append(id)
	out.sort_custom(func(a, b): return _types[a].tier < _types[b].tier)
	return out


## The town upgrade of a base creature ("" if it has none).
static func upgrade_for(base: String) -> String:
	_ensure_loaded()
	for id in _types:
		if _types[id].upgrade_of == base:
			return id
	return ""


static func _ensure_loaded() -> void:
	if not _types.is_empty():
		return
	var text := FileAccess.get_file_as_string(PATH)
	var data = JSON.parse_string(text)
	assert(data is Dictionary, "Failed to parse %s" % PATH)
	for id in data:
		_types[id] = UnitType.from_dict(id, data[id])
