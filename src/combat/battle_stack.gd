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
var speed_bonus := 0
## Active spell effects: spell id -> rounds left (see Spells "buff" mods).
var effects: Dictionary = {}
## Summoned / animated for this battle only: not part of the army afterwards, no score.
var summoned := false
## A dead stack whose corpse was animated (can't be animated twice).
var animated := false
## The Warlord in person (one figure; killing it wins the battle). Also `summoned` (not in the army).
var boss := false
var enraged := false
## Rot (Mire melee hits): damage taken at each of the next `rot_rounds` round starts; no healing meanwhile.
var rot_dmg := 0
var rot_rounds := 0
## Shield wall bonus, kept up to date by Battle (adjacent allies).
var formation_bonus := 0
## Loses its next turn (Thunder Maul).
var stunned := false
## Elite monster modifier (data/elites.json id) and its battle traits, e.g. {"lifesteal": 0.3}.
var elite := ""
var elite_traits: Dictionary = {}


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


func _effect_sum(key: String) -> float:
	var v := 0.0
	for id in effects:
		v += float(Spells.get_def(id)["mods"].get(key, 0))
	return v


func get_attack() -> int:
	return maxi(0, type.attack + attack_bonus + int(_effect_sum("attack")))


func get_defense() -> int:
	var d := maxi(0, type.defense + defense_bonus + formation_bonus + int(_effect_sum("defense")))
	if defending:
		d += maxi(1, ceili(d * 0.25))
	return d


func get_speed() -> int:
	var sp := float(type.speed + speed_bonus + int(_effect_sum("speed")))
	for id in effects:
		sp *= float(Spells.get_def(id)["mods"].get("speed_mult", 1.0))
	return maxi(1, floori(sp))


func deals_max_damage() -> bool:
	return _effect_sum("max_damage") > 0.0


## Heals HP; with `revive`, fallen creatures come back (up to the starting count).
## Returns HP actually restored.
func heal(hp: int, revive: bool) -> int:
	if hp <= 0 or (count <= 0 and not revive) or rot_rounds > 0:
		return 0
	var cap := (initial_count if revive else count) * type.hp
	var before := total_hp()
	var after := mini(cap, before + hp)
	if after <= 0:
		return 0
	count = ceili(float(after) / type.hp)
	top_hp = after - (count - 1) * type.hp
	return after - before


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
