class_name MapArt
extends RefCounted
## Adventure-map toy sprites (data/map_art.json): which sprite and size each map object / decoration uses.

static var _sprites: Dictionary = {}


static func _ensure() -> void:
	if _sprites.is_empty():
		var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/map_art.json"))
		_sprites = d["sprites"]


## {path, h, w} (h / w in tiles) for "kind:variant", falling back to "kind"; {} if neither has art.
static func sprite(kind: String, variant := "") -> Dictionary:
	_ensure()
	var key := kind + ":" + variant
	if not _sprites.has(key):
		key = kind
	if not _sprites.has(key):
		return {}
	var e: Array = _sprites[key]
	var path := "res://assets/objects/%s.png" % e[0]
	if UnitSprites.load_path(path) == null:
		return {}
	return {"path": path, "h": float(e[1]), "w": float(e[2])}


static func keys() -> Array:
	_ensure()
	return _sprites.keys()


static func terrain_name(t: int) -> String:
	return str(AdventureMap.Terrain.keys()[t]).to_lower()
