class_name Meta
extends RefCounted
## Meta progression definitions (data/meta.json) and the run modifiers they produce.
##
## Run modifiers ("mods") are a flat Dictionary that RunState and MapGenerator read; see DEFAULT_MODS.
## Upgrade and difficulty ("heat") entries add their "mods" values on top of the defaults.

const PATH := "res://data/meta.json"

const DEFAULT_MODS := {
	"start_gold": 0, "army_mult": 1.0, "hero_attack": 0, "hero_defense": 0, "move_mult": 1.0,
	"sight": 0, "prebuilt": [], "mine_mult": 1.0,
	"warlord_mult": 1.0, "monster_growth": 0.1, "day_delta": 0, "monster_mult": 1.0,
	"town_income_mult": 1.0, "renown_mult": 1.0, "heat": 0, "schools": [], "extra_spells": 0,
	"start_artifacts": 0,
}

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		_data = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return _data


static func upgrades() -> Array:
	return data()["upgrades"]


static func upgrade(id: String) -> Dictionary:
	for u in upgrades():
		if u["id"] == id:
			return u
	return {}


static func unlocks() -> Array:
	return data()["unlocks"]


static func unlock(id: String) -> Dictionary:
	for u in unlocks():
		if u["id"] == id:
			return u
	return {}


static func heat_levels() -> Array:
	return data()["heat"]


static func max_heat() -> int:
	return heat_levels().size()


static func default_mods() -> Dictionary:
	return DEFAULT_MODS.duplicate(true)


## Modifiers for a run: upgrade levels {id: tier count}, difficulty `heat` (0 = none) and
## owned unlock ids (unlocks may carry "schools").
static func mods_for(upgrade_levels: Dictionary, heat: int, owned_unlocks: Array = []) -> Dictionary:
	var mods := default_mods()
	for id in owned_unlocks:
		for school in unlock(id).get("schools", []):
			mods["schools"].append(school)
	for u in upgrades():
		var lvl := int(upgrade_levels.get(u["id"], 0))
		if lvl <= 0:
			continue
		_add(mods, u.get("mods", {}), lvl)
		if u.has("prebuilt"):
			for i in mini(lvl, u["prebuilt"].size()):
				mods["prebuilt"].append(u["prebuilt"][i])
	var levels := heat_levels()
	for i in clampi(heat, 0, levels.size()):
		_add(mods, levels[i]["mods"], 1)
	mods["heat"] = heat
	mods["renown_mult"] = 1.0 + float(data()["heat_renown_bonus"]) * heat
	return mods


static func _add(mods: Dictionary, extra: Dictionary, times: int) -> void:
	for k in extra:
		mods[k] = mods[k] + extra[k] * times
