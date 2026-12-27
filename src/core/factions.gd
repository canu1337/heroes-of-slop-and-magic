class_name Factions
extends RefCounted
## Faction mechanics (data/factions.json). Battle: Bastion's Shield wall, Mire's Rot (Battle).
## Run: Bastion's Garrisons, Mire's "the bog feeds" (RunState).

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		_data = JSON.parse_string(FileAccess.get_file_as_string("res://data/factions.json"))
	return _data


## The faction's numbers ({} for factions without traits).
static func get_def(faction: String) -> Dictionary:
	return data().get(faction, {})


static func has_trait(faction: String, id: String) -> bool:
	for t: Dictionary in get_def(faction).get("traits", []):
		if t["id"] == id:
			return true
	return false


static func traits(faction: String) -> Array:
	return get_def(faction).get("traits", [])
