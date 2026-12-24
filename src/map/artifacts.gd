class_name Artifacts
extends RefCounted
## Artifact definitions (data/artifacts.json) and summing their modifiers.
## An artifact: {id, name, rarity: minor|major|relic, value (score), mods: {...}} — see "mod_keys".

const PATH := "res://data/artifacts.json"
const RARITIES := ["minor", "major", "relic"]

static var _data: Dictionary = {}
static var _by_id: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		_data = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		for a: Dictionary in _data["artifacts"]:
			_by_id[a["id"]] = a
	return _data


static func get_def(id: String) -> Dictionary:
	data()
	return _by_id[id]


static func slots() -> int:
	return int(data()["slots"])


static func all_ids() -> Array:
	return data()["artifacts"].map(func(a): return a["id"])


## Ids of a rarity, sorted (for seeded picks), minus `exclude`.
static func pool(rarity: String, exclude: Array = []) -> Array:
	var out := []
	for a: Dictionary in data()["artifacts"]:
		if a["rarity"] == rarity and not exclude.has(a["id"]):
			out.append(a["id"])
	out.sort()
	return out


## Sum of a numeric mod over artifacts.
static func total(ids: Array, key: String) -> float:
	var v := 0.0
	for id in ids:
		v += float(get_def(id)["mods"].get(key, 0))
	return v


## Sum of a {name: number} mod (income, school_power) over artifacts.
static func total_dict(ids: Array, key: String) -> Dictionary:
	var out := {}
	for id in ids:
		var d: Dictionary = get_def(id)["mods"].get(key, {})
		for k in d:
			out[k] = out.get(k, 0) + int(d[k])
	return out


## Spells granted while carried.
static func granted_spells(ids: Array) -> Array:
	var out := []
	for id in ids:
		for sp in get_def(id)["mods"].get("spells", []):
			if not out.has(sp):
				out.append(sp)
	return out


## Human-readable effect list, e.g. "+3 attack, +500 gold per day".
static func describe(id: String) -> String:
	var m: Dictionary = get_def(id)["mods"]
	var parts := []
	for k in ["attack", "defense", "power", "knowledge"]:
		if m.has(k):
			parts.append("+%d %s" % [int(m[k]), k])
	if m.has("move"):
		parts.append("+%d movement per day" % int(m["move"]))
	if m.has("sight"):
		parts.append("+%d sight" % int(m["sight"]))
	for r in m.get("income", {}):
		parts.append("+%d %s per day" % [int(m["income"][r]), r])
	if m.has("recruit_discount"):
		parts.append("recruits cost %d%% less gold" % roundi(float(m["recruit_discount"]) * 100))
	if m.has("unit_speed"):
		parts.append("+%d speed for all your troops in battle" % int(m["unit_speed"]))
	if m.has("mana_regen"):
		parts.append("+%d mana per battle round" % int(m["mana_regen"]))
	if m.has("spell_discount"):
		parts.append("spells cost %d less mana" % int(m["spell_discount"]))
	for s in m.get("school_power", {}):
		parts.append("+%d power for %s spells" % [int(m["school_power"][s]), Spells.school_name(s)])
	for sp in m.get("spells", []):
		parts.append("grants %s" % Spells.get_def(sp)["name"])
	if m.has("xp_bonus"):
		parts.append("+%d%% experience from battles" % roundi(float(m["xp_bonus"]) * 100))
	if m.has("weekly_units"):
		var w: Dictionary = m["weekly_units"]
		parts.append("%s ×%d join you each week" % [UnitDB.get_type(w["unit"]).name, int(w["count"])])
	return ", ".join(parts)
