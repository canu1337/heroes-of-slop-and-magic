class_name Buildings
extends RefCounted
## Town building definitions, loaded from data/buildings.json.
## A building: {id, name, cost, requires: [ids], tier? (dwelling), income?, growth?, desc?}.
## Costs may use "$rare", resolved to the faction's rare resource (see `cost_for`).

const PATH := "res://data/buildings.json"

static var _data: Dictionary = {}
static var _by_id: Dictionary = {}


static func _load() -> void:
	if not _data.is_empty():
		return
	_data = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	for b: Dictionary in _data["buildings"]:
		_by_id[b["id"]] = b


static func all_ids() -> Array:
	_load()
	return _data["buildings"].map(func(b): return b["id"])


static func get_def(id: String) -> Dictionary:
	_load()
	return _by_id[id]


static func start_built() -> Array:
	_load()
	return _data["start_built"].duplicate()


static func market_rates() -> Dictionary:
	_load()
	return _data["market"]


## Shop settings (data/buildings.json "shops"): stock, prices, training.
static func shops() -> Dictionary:
	_load()
	return _data["shops"]


## Caravan settings: {fee, move_per_day}.
static func caravan() -> Dictionary:
	_load()
	return _data["caravan"]


static func rare_for(faction: String) -> String:
	_load()
	return _data["faction_rare"][faction]


static func display_name(id: String, faction: String) -> String:
	var b := get_def(id)
	if b.has("upgrades"):
		return "Upgrade: " + UnitDB.get_type(upgraded_unit(id, faction)).name
	if b.has("names"):
		return b["names"][faction]
	return b["name"]


static func cost_for(id: String, faction: String) -> Dictionary:
	var cost := {}
	var raw: Dictionary = get_def(id)["cost"]
	for r in raw:
		var key: String = rare_for(faction) if r == "$rare" else r
		cost[key] = int(raw[r])
	return cost


## The dwelling tier an upgrade building improves (1-5), or 0.
static func upgrades(id: String) -> int:
	return int(get_def(id).get("upgrades", 0))


## The creature an upgrade building turns its dwelling's into.
static func upgraded_unit(id: String, faction: String) -> String:
	var t := upgrades(id)
	if t == 0:
		return ""
	return UnitDB.upgrade_for(UnitDB.ids_for_faction(faction)[t - 1])


## Dwelling tier (1-5), or 0 for other buildings.
static func tier(id: String) -> int:
	return int(get_def(id).get("tier", 0))


## The faction unit a dwelling produces ("" for non-dwellings).
static func dwelling_unit(id: String, faction: String) -> String:
	var t := tier(id)
	if t == 0:
		return ""
	return UnitDB.ids_for_faction(faction)[t - 1]

