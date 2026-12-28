class_name UnitType
extends RefCounted
## Static definition of a creature type, loaded from data/units.json.

## Gold-equivalent value of one unit of a non-gold resource (for scoring and AI).
const RARE_RESOURCE_VALUE := 200

var id: String
var name: String
var faction: String
## Sound family for hit / death sounds (human, goblin, beast, brute, slime, fire, stone): Audio
## plays "hit_<voice>" / "death_<voice>" when data/audio.json has them, else plain "hit" / "death".
var voice: String
var tier: int
var attack: int
var defense: int
var dmg_min: int
var dmg_max: int
var hp: int
var speed: int
var shots: int
var growth: int
var cost: Dictionary
var abilities: PackedStringArray
## Battle traits the creature always has (same keys as artifact / elite traits: stun_chance, regen,
## lifesteal, ...; plus explode = damage per starting creature to its neighbours when wiped out,
## breath = its melee hit also burns the stack behind the target).
var traits: Dictionary
## A spell effect its hits put on the target: {spell, rounds} (e.g. a spider's web = slow).
var on_hit: Dictionary
## One line on what makes it special (unit card, Guide).
var desc: String
## The base creature this is the town upgrade of ("" for base creatures): not in ids_for_faction.
var upgrade_of: String
## Gold-equivalent worth of one creature.
var value: int


static func from_dict(type_id: String, d: Dictionary) -> UnitType:
	var t := UnitType.new()
	t.id = type_id
	t.name = d.get("name", type_id)
	t.faction = d.get("faction", "neutral")
	t.voice = d.get("voice", "")
	t.tier = int(d.get("tier", 1))
	t.attack = int(d["attack"])
	t.defense = int(d["defense"])
	t.dmg_min = int(d["dmg"][0])
	t.dmg_max = int(d["dmg"][1])
	t.hp = int(d["hp"])
	t.speed = int(d["speed"])
	t.shots = int(d.get("shots", 0))
	t.growth = int(d.get("growth", 0))
	t.cost = {}
	for k in d.get("cost", {}):
		t.cost[k] = int(d["cost"][k])
	t.abilities = PackedStringArray(d.get("abilities", []))
	t.traits = d.get("traits", {})
	t.on_hit = d.get("on_hit", {})
	t.desc = d.get("desc", "")
	t.upgrade_of = d.get("upgrade_of", "")
	t.value = 0
	for k in t.cost:
		t.value += t.cost[k] if k == "gold" else t.cost[k] * RARE_RESOURCE_VALUE
	return t


func has(ability: String) -> bool:
	return abilities.has(ability)


func is_ranged() -> bool:
	return shots > 0


func is_flying() -> bool:
	return has("flying")
