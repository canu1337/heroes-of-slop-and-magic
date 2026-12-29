class_name Hero
extends RefCounted
## The player's hero on the adventure map.

const ARMY_SLOTS := 5

var name := "Hero"
var pos := Vector2i.ZERO
var move_points := 0
var max_move_points := 1500
var attack := 1
var defense := 1
var power := 1
var knowledge := 2
## Mana carries over between battles; regenerates daily (RunState.end_day) and per battle round.
var mana := 20
var spells: Array = []
## Carried artifacts (ids), all active; at most Artifacts.slots().
var artifacts: Array = []
var xp := 0
var level := 1
## Army: ARMY_SLOTS entries, each {"unit", "count"} or null.
var army: Array = []
## Object ids of one-time sites already visited (shrines).
var visited: Dictionary = {}
## Level-up perks taken: id -> count (see data/hero.json).
var perks: Dictionary = {}

const DATA_PATH := "res://data/hero.json"
static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		_data = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	return _data


static func perk_def(id: String) -> Dictionary:
	for p in data()["perks"]:
		if p["id"] == id:
			return p
	return {}


func _init() -> void:
	army.resize(ARMY_SLOTS)


# Effective stats: base + artifacts. Use these everywhere except when changing the base.
func art(key: String) -> float:
	return Artifacts.total(artifacts, key)


func total_attack() -> int:
	return attack + int(art("attack"))


func total_defense() -> int:
	return defense + int(art("defense"))


func total_power() -> int:
	return power + int(art("power"))


func total_knowledge() -> int:
	return knowledge + int(art("knowledge"))


func daily_move() -> int:
	return max_move_points + int(art("move"))


## Learned spells plus those granted by artifacts.
func all_spells() -> Array:
	var out := spells.duplicate()
	for sp in Artifacts.granted_spells(artifacts):
		if not out.has(sp):
			out.append(sp)
	return out


## Effective power for one spell: hero power + faction affinity + artifact school bonuses.
func spell_power(id: String, faction := "") -> int:
	return Spells.power_for(id, total_power(), faction) \
		+ int(Artifacts.total_dict(artifacts, "school_power").get(Spells.get_def(id)["school"], 0))


func spell_cost(id: String) -> int:
	return maxi(1, int(Spells.get_def(id)["cost"]) - int(art("spell_discount")))


func max_mana() -> int:
	return Spells.max_mana(total_knowledge())


func knows(spell: String) -> bool:
	return all_spells().has(spell)


func has_free_artifact_slot() -> bool:
	return artifacts.size() < Artifacts.slots()


## Stats the Battle needs (faction = affinity school).
func battle_stats(faction := "") -> Dictionary:
	return {"attack": total_attack(), "defense": total_defense(), "power": total_power(),
		"knowledge": total_knowledge(), "mana": mana, "spells": all_spells(), "faction": faction,
		"unit_speed": int(art("unit_speed")) + int(skill_stat("unit_speed")),
		"mana_regen": int(art("mana_regen")) + int(skill_stat("mana_regen")),
		"spell_discount": int(art("spell_discount")), "school_power": Artifacts.total_dict(artifacts, "school_power"),
		"artifacts": artifacts.duplicate(), "traits": battle_traits()}


## Battle traits from artifacts and skills (summed).
func battle_traits() -> Dictionary:
	var tr := Artifacts.traits(artifacts)
	for id in perks:
		for k: String in perk_def(id).get("traits", {}):
			tr[k] = float(tr.get(k, 0.0)) + float(perk_def(id)["traits"][k]) * perk_level(id)
	return tr


## A skill bonus summed over ranks: section "stats" (battle stats) or "run" (RunState effects).
func skill_stat(key: String, section := "stats") -> float:
	var v := 0.0
	for id in perks:
		v += float(perk_def(id).get(section, {}).get(key, 0.0)) * perk_level(id)
	return v


## An artifact mod plus the same run effect from skills (raise_share, recover).
func bonus(key: String) -> float:
	return art(key) + skill_stat(key, "run")


func army_value() -> int:
	var v := 0
	for e in army:
		if e != null:
			v += UnitDB.get_type(e["unit"]).value * e["count"]
	return v


func army_size() -> int:
	var n := 0
	for e in army:
		if e != null:
			n += e["count"]
	return n


## Can `unit` join the army (merges with a same-type stack, or takes a free slot)?
func can_add(unit: String) -> bool:
	for e in army:
		if e == null or e["unit"] == unit:
			return true
	return false


func add_units(unit: String, count: int) -> bool:
	if count <= 0:
		return false
	for e in army:
		if e != null and e["unit"] == unit:
			e["count"] += count
			return true
	for i in army.size():
		if army[i] == null:
			army[i] = {"unit": unit, "count": count}
			return true
	return false


func set_army(new_army: Array) -> void:
	army = []
	army.resize(ARMY_SLOTS)
	for i in mini(new_army.size(), ARMY_SLOTS):
		if new_army[i] != null and new_army[i]["count"] > 0:
			army[i] = {"unit": new_army[i]["unit"], "count": new_army[i]["count"]}


func swap_slots(a: int, b: int) -> void:
	var tmp = army[a]
	army[a] = army[b]
	army[b] = tmp


func stack_count() -> int:
	return army.filter(func(e): return e != null).size()


## Army screen: moves slot `a` onto slot `b`: into an empty slot, merging with the same unit,
## or swapping with a different one. Returns false if nothing happened.
func move_slot(a: int, b: int) -> bool:
	if a == b or a < 0 or b < 0 or a >= ARMY_SLOTS or b >= ARMY_SLOTS or army[a] == null:
		return false
	if army[b] != null and army[b]["unit"] == army[a]["unit"]:
		army[b]["count"] += army[a]["count"]
		army[a] = null
	else:
		swap_slots(a, b)
	return true


## Splits `n` creatures off slot `a` into the first empty slot. Returns the new slot or -1.
func split_slot(a: int, n: int) -> int:
	if army[a] == null or n <= 0 or n >= army[a]["count"]:
		return -1
	for i in ARMY_SLOTS:
		if army[i] == null:
			army[i] = {"unit": army[a]["unit"], "count": n}
			army[a]["count"] -= n
			return i
	return -1


## Dismisses a stack for good. The last stack can't be dismissed.
func dismiss_slot(a: int) -> bool:
	if army[a] == null or stack_count() <= 1:
		return false
	army[a] = null
	return true


func perk_level(id: String) -> int:
	return int(perks.get(id, 0))


## Applies a level-up reward: "attack", "defense" or a perk id.
func apply_level_reward(id: String) -> void:
	if id.begins_with("spell:"):
		var sp := id.substr(6)
		if not spells.has(sp):
			spells.append(sp)
		return
	match id:
		"attack":
			attack += 1
		"defense":
			defense += 1
		"power":
			power += 1
		"knowledge":
			knowledge += 1
			mana += Spells.data()["mana"]["per_knowledge"]
		_:
			perks[id] = perk_level(id) + 1
			if id == "logistics":
				var extra := int(data()["logistics_move"])
				max_move_points += extra
				move_points += extra


## XP needed to reach the next level: 1000, 3000, 6000, 10000, ...
func xp_for_next_level() -> int:
	return int(data().get("xp_base", 1000)) * level * (level + 1) / 2


## Total XP at which the current level was reached (0 at level 1).
func xp_for_this_level() -> int:
	return int(data().get("xp_base", 1000)) * (level - 1) * level / 2


## Progress inside the current level, for XP bars: Vector2i(gained since this level, needed for the next).
func xp_progress() -> Vector2i:
	var base := xp_for_this_level()
	return Vector2i(xp - base, xp_for_next_level() - base)


## Adds XP; returns the number of levels gained (RunState offers a reward choice for each).
func gain_xp(amount: int) -> int:
	xp += amount
	var gained := 0
	while xp >= xp_for_next_level():
		level += 1
		gained += 1
	return gained
