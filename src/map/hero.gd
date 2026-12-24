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


func max_mana() -> int:
	return Spells.max_mana(knowledge)


func knows(spell: String) -> bool:
	return spells.has(spell)


## Stats the Battle needs (faction = affinity school).
func battle_stats(faction := "") -> Dictionary:
	return {"attack": attack, "defense": defense, "power": power, "knowledge": knowledge,
		"mana": mana, "spells": spells.duplicate(), "faction": faction}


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
	return 1000 * level * (level + 1) / 2


## Adds XP; returns the number of levels gained (RunState offers a reward choice for each).
func gain_xp(amount: int) -> int:
	xp += amount
	var gained := 0
	while xp >= xp_for_next_level():
		level += 1
		gained += 1
	return gained
