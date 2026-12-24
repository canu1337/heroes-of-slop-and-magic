class_name BattleStack
extends RefCounted
## A stack of identical creatures on the battlefield.

var id: int
var side: int
var slot: int
var type: UnitType
var count: int
var initial_count: int
## HP of the top (possibly wounded) creature.
var top_hp: int
var pos: Vector2i
var shots_left: int
var retaliated := false
var defending := false
var waited := false
var attack_bonus := 0
var defense_bonus := 0


func _init(p_type: UnitType, p_count: int, p_side: int, p_slot: int) -> void:
	type = p_type
	count = p_count
	initial_count = p_count
	side = p_side
	slot = p_slot
	top_hp = p_type.hp
	shots_left = p_type.shots


func is_alive() -> bool:
	return count > 0


func total_hp() -> int:
	if count <= 0:
		return 0
	return (count - 1) * type.hp + top_hp


func get_attack() -> int:
	return type.attack + attack_bonus


func get_defense() -> int:
	var d := type.defense + defense_bonus
	if defending:
		d += maxi(1, ceili(d * 0.25))
	return d


func can_retaliate() -> bool:
	return is_alive() and (not retaliated or type.has("unlimited_retaliation"))


## Applies damage, returns the number of creatures killed.
func take_damage(dmg: int) -> int:
	var before := count
	var remaining := total_hp() - dmg
	if remaining <= 0:
		count = 0
		top_hp = 0
	else:
		count = ceili(float(remaining) / type.hp)
		top_hp = remaining - (count - 1) * type.hp
	return before - count


func casualties() -> int:
	return initial_count - count
