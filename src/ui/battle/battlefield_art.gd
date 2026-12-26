class_name BattlefieldArt
extends RefCounted
## Battle terrain looks (data/battlefields.json): the play-rug background for a terrain and which
## toy prop stands on each obstacle hex (stable per hex, so a battle always looks the same).

const DEFAULT := "grass"
static var _data: Dictionary = {}


static func _ensure() -> void:
	if _data.is_empty():
		_data = JSON.parse_string(FileAccess.get_file_as_string("res://data/battlefields.json"))


static func terrains() -> Array:
	_ensure()
	return (_data["terrains"] as Dictionary).keys()


## Known terrain name, or the default for anything else (e.g. "water" or "").
static func normalize(terrain: String) -> String:
	_ensure()
	return terrain if (_data["terrains"] as Dictionary).has(terrain) else DEFAULT


## "" = printed rug (assets/battlefields/<terrain>.png), "felt" = felt mat (assets/battlefields/felt/).
static var style := ""


static func background(terrain: String) -> Texture2D:
	var dir := "res://assets/battlefields/" + (style + "/" if style != "" else "")
	return UnitSprites.load_path(dir + "%s.png" % normalize(terrain))


static func prop_for(terrain: String, hex: Vector2i) -> String:
	_ensure()
	var props: Array = _data["terrains"][normalize(terrain)]
	return props[absi(hex.x * 7 + hex.y * 13 + hex.x * hex.y) % props.size()]


## Colour of the reachable-hex highlight on this terrain (pale white vanishes on snow).
static func reach_color(terrain: String) -> Color:
	_ensure()
	var r: Dictionary = _data.get("reach", {})
	return Color(str(r[terrain])) if r.has(terrain) else Palette.REACH


## Prop height in hex radii.
static func prop_size(prop_id: String) -> float:
	_ensure()
	return float(_data["props"].get(prop_id, 1.4))


static func prop_path(prop_id: String) -> String:
	return "res://assets/objects/%s.png" % prop_id
