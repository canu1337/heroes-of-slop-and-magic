class_name Elites
extends RefCounted
## Elite map monsters (data/elites.json): a modifier on a guard, with loot for beating it.

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		_data = JSON.parse_string(FileAccess.get_file_as_string("res://data/elites.json"))
	return _data


static func ids() -> Array:
	var out: Array = data()["elites"].keys()
	out.sort()
	return out


static func get_def(id: String) -> Dictionary:
	return data()["elites"].get(id, {})


## "Frenzied (+3 attack, +2 speed)".
static func describe(id: String) -> String:
	var d := get_def(id)
	return "" if d.is_empty() else "%s (%s)" % [d["name"], d["desc"]]
