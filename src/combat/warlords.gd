class_name Warlords
extends RefCounted
## data/warlords.json: the Warlord archetypes (final boss), their abilities, names and taunts.

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		_data = JSON.parse_string(FileAccess.get_file_as_string("res://data/warlords.json"))
	return _data


static func archetype_ids() -> Array:
	return (data()["archetypes"] as Dictionary).keys()


static func archetype(id: String) -> Dictionary:
	return data()["archetypes"].get(id, {})


static func ability(id: String) -> Dictionary:
	return data()["abilities"].get(id, {})


## "Ashara the Ember Queen, Pyromancer: A sorcerer of fire. ..." for the map / encounter text.
static func describe(boss: Dictionary) -> String:
	var a := archetype(str(boss.get("archetype", "")))
	if a.is_empty():
		return ""
	var ab := ability(a["ability"])
	return "%s (%s). %s Every %d rounds: %s — %s." % [boss.get("name", "The Warlord"), a["title"], a["blurb"],
		int(a["every"]), ab["name"], ab["desc"]]


## The taunt for a week (cycles through the list).
static func taunt(week: int, boss_name: String) -> String:
	var t: Array = data()["taunts"]
	return str(t[clampi(week - 2, 0, t.size() - 1)]).format({"name": boss_name})


## What the Warlord says at the start of `week` (2 = the first new week); the archetype's lines in order.
static func speech(week: int, archetype_id: String) -> String:
	var lines: Array = archetype(archetype_id).get("speech", [])
	if lines.is_empty():
		return ""
	return str(lines[clampi(week - 2, 0, lines.size() - 1)])
