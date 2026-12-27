class_name MapObject
extends RefCounted
## Something on the adventure map. `data` holds kind-specific fields:
##   resource: {res, amount}            chest: {gold}
##   mine:     {res, owner (-1 / 0)}     shrine: {stat, amount}
##   dwelling: {unit, available}        town: {faction, built: [ids], built_day, pool: {unit: count}}
##   mage_tower: {max_level} (teaches a spell once, refills mana)
##   artifact: {artifact: id} (picked up; stays if the hero's slots are full and they leave it)
##   monster:  {unit, count}            fortress: {army: [...], hero: {attack, defense, boss}}
##   portal:   {to: other portal id}    (stepping on it moves the hero to the other one)
##   oasis:    {move, day}              (+move points once a day)   observatory: {radius} (reveals once)
##   chest {hoard: true}: the landmark Dragon's hoard

## Kinds the hero can walk through (visited on the way). Others stop movement / are path endpoints.
const PASS_THROUGH := ["resource", "chest", "mine", "shrine", "mage_tower", "artifact", "oasis", "observatory"]

var id: int
var kind: String
var pos: Vector2i
var data: Dictionary


func _init(p_id: int, p_kind: String, p_pos: Vector2i, p_data: Dictionary) -> void:
	id = p_id
	kind = p_kind
	pos = p_pos
	data = p_data


func pass_through() -> bool:
	return PASS_THROUGH.has(kind)
