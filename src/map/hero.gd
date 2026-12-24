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
var xp := 0
var level := 1
## Army: ARMY_SLOTS entries, each {"unit", "count"} or null.
var army: Array = []
## Object ids of one-time sites already visited (shrines).
var visited: Dictionary = {}


func _init() -> void:
	army.resize(ARMY_SLOTS)


func battle_stats() -> Dictionary:
	return {"attack": attack, "defense": defense}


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


## XP needed to reach the next level: 1000, 3000, 6000, 10000, ...
func xp_for_next_level() -> int:
	return 1000 * level * (level + 1) / 2


## Adds XP; returns the number of levels gained. Each level: +1 attack or defense (alternating).
func gain_xp(amount: int) -> int:
	xp += amount
	var gained := 0
	while xp >= xp_for_next_level():
		level += 1
		gained += 1
		if level % 2 == 0:
			attack += 1
		else:
			defense += 1
	return gained
