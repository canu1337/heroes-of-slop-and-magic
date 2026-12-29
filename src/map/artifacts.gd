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


## Battle mods when the Warlord carries it (warlord_mods override mods).
static func warlord_mods(id: String) -> Dictionary:
	var a := get_def(id)
	return a.get("warlord_mods", a["mods"])


static func warlord_describe(id: String) -> String:
	var a := get_def(id)
	return str(a["warlord_desc"]) if a.has("warlord_desc") else describe(id)


## Copy of a battle hero dict (Hero.battle_stats shape) with an artifact's battle mods added.
## Battle traits: Battle reads them from the hero's "traits" (sums over the carried artifacts).
const TRAIT_KEYS := ["lifesteal", "double_shot", "stun_chance", "boss_damage", "damage_spread", "start_haste", "phoenix"]


static func traits(ids: Array) -> Dictionary:
	var out := {}
	for k: String in TRAIT_KEYS:
		var v := total(ids, k)
		if v != 0.0:
			out[k] = v
	return out


static func apply_to_battle_hero(hero: Dictionary, id: String) -> Dictionary:
	var h := hero.duplicate(true)
	var m := warlord_mods(id)
	var tr: Dictionary = h.get("traits", {})
	for k: String in TRAIT_KEYS:
		if m.has(k):
			tr[k] = float(tr.get(k, 0.0)) + float(m[k])
	h["traits"] = tr
	for k in ["attack", "defense", "power", "knowledge", "unit_speed", "mana_regen", "spell_discount"]:
		if m.has(k):
			h[k] = int(h.get(k, 0)) + int(m[k])
	var spells: Array = h.get("spells", [])
	for sp in m.get("spells", []):
		if not spells.has(sp):
			spells.append(sp)
	h["spells"] = spells
	var sp_pow: Dictionary = h.get("school_power", {})
	for s in m.get("school_power", {}):
		sp_pow[s] = int(sp_pow.get(s, 0)) + int(m["school_power"][s])
	h["school_power"] = sp_pow
	var arts: Array = h.get("artifacts", [])
	arts.append(id)
	h["artifacts"] = arts
	return h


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
	if m.has("lifesteal"):
		parts.append("your melee troops heal %d%% of the damage they deal (fallen ones rise)" % roundi(float(m["lifesteal"]) * 100))
	if m.has("double_shot"):
		parts.append("your shooters fire twice")
	if m.has("stun_chance"):
		parts.append("%d%% chance that a melee attack stuns the target (it loses its next turn)" % roundi(float(m["stun_chance"]) * 100))
	if m.has("boss_damage"):
		parts.append("+%d%% damage against the Warlord" % roundi(float(m["boss_damage"]) * 100))
	if m.has("damage_spread"):
		parts.append("your troops' damage is wild: from half to double (blessed troops never roll low)")
	if m.has("start_haste"):
		parts.append("your troops start each battle hasted (%d rounds)" % int(m["start_haste"]))
	if m.has("phoenix"):
		parts.append("once per battle, your first stack wiped out rises again at half strength")
	if m.has("raise_share"):
		parts.append("after a won battle, %d%% of the slain rise as Skeletons in your army" % roundi(float(m["raise_share"]) * 100))
	if m.has("stealth"):
		parts.append("walk past monsters: only stepping on one starts a fight")
	if m.has("days"):
		parts.append("the Warlord marches %d days later (once)" % int(m["days"]))
	if m.has("bleed"):
		parts.append("but your army loses %d%% after each won battle" % roundi(float(m["bleed"]) * 100))
	if m.has("egg"):
		var g: Dictionary = m["egg"]
		var un: String = UnitDB.get_type(g["unit"]).name
		var brood := ("a " + un) if int(g["count"]) == 1 else "%d %ss" % [int(g["count"]), un]
		parts.append("after %d won battles it hatches %s, and %d more join each week" % [int(g["wins"]), brood, int(g["weekly"])])
	if m.has("weekly_units"):
		var w: Dictionary = m["weekly_units"]
		parts.append("%s ×%d join you each week" % [UnitDB.get_type(w["unit"]).name, int(w["count"])])
	return ", ".join(parts)
