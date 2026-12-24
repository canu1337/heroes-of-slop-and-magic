class_name Spells
extends RefCounted
## Spell definitions (data/spells.json) and the numbers derived from hero stats.
## A spell: {id, name, school, level 1-3, cost, target, effect, desc, ...effect params}.
##   target: enemy | ally | ally_wounded | hex | corpse | none
##   effect: damage (radius?) | chain (jumps) | buff (mods) | summon (unit) | drain | resurrect | animate (unit)
## "amount" = base + per_power * power (damage, HP, or summoned count); buffs last `rounds(power)`.

const PATH := "res://data/spells.json"

static var _data: Dictionary = {}
static var _by_id: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		_data = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		for s: Dictionary in _data["spells"]:
			_by_id[s["id"]] = s
	return _data


static func all_ids() -> Array:
	return data()["spells"].map(func(s): return s["id"])


static func get_def(id: String) -> Dictionary:
	data()
	return _by_id[id]


static func has(id: String) -> bool:
	data()
	return _by_id.has(id)


static func school_name(school: String) -> String:
	return data()["schools"][school]["name"]


static func schools() -> Array:
	return data()["schools"].keys()


static func affinity(faction: String) -> String:
	return data()["affinity"].get(faction, "")


## Schools a hero of `faction` can learn from: the base ones, unlocked ones and the faction's affinity.
static func available_schools(faction: String, unlocked: Array) -> Array:
	var out: Array = data()["base_schools"].duplicate()
	for s in unlocked + [affinity(faction)]:
		if s != "" and not out.has(s):
			out.append(s)
	return out


## Power for a spell: the hero's power, +1 in the faction's affinity school.
static func power_for(id: String, hero_power: int, faction: String) -> int:
	return hero_power + (1 if get_def(id)["school"] == affinity(faction) else 0)


static func amount(id: String, power: int) -> int:
	var s := get_def(id)
	return maxi(1, int(float(s.get("base", 0)) + float(s.get("per_power", 0)) * power))


static func rounds(power: int) -> int:
	return 2 + power / 2


static func describe(id: String, power: int) -> String:
	return get_def(id)["desc"].format({"amount": amount(id, power), "rounds": rounds(power)})


static func max_mana(knowledge: int) -> int:
	return int(data()["mana"]["per_knowledge"]) * knowledge


static func round_regen(knowledge: int) -> int:
	var m: Dictionary = data()["mana"]
	return int(m["round_regen_base"]) + int(float(m["round_regen_per_knowledge"]) * knowledge)


static func day_regen(knowledge: int) -> int:
	return ceili(max_mana(knowledge) * float(data()["mana"]["day_regen"]))


## Spells of the given schools and maximum level, sorted by id (for seeded picks).
static func pool(schools_list: Array, max_level := 3, exclude: Array = []) -> Array:
	var out := []
	for s: Dictionary in data()["spells"]:
		if schools_list.has(s["school"]) and int(s["level"]) <= max_level and not exclude.has(s["id"]):
			out.append(s["id"])
	out.sort()
	return out
