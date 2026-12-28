class_name RunSave
extends RefCounted
## Saves / restores a whole RunState (mid-run save). Uses var_to_str so ints, Vector2i and
## packed arrays keep their types. One save slot; Game autosaves after every change and
## deletes the save once the run is over and banked.

const VERSION := 1
const DEFAULT_PATH := "user://run.save"


static func to_dict(run: RunState) -> Dictionary:
	var m := run.map
	var objs := []
	var ids := m.objects.keys()
	ids.sort()
	for id in ids:
		var o: MapObject = m.objects[id]
		objs.append({"id": o.id, "kind": o.kind, "pos": o.pos, "data": o.data})
	var h := run.hero
	return {
		"version": VERSION,
		"seed": run.seed_value, "run_id": run.run_id, "rng_seed": run.rng.seed, "rng_state": run.rng.state,
		"faction": run.faction, "day": run.day, "day_limit": run.day_limit,
		"resources": run.resources, "town_id": run.town_id, "fortress_id": run.fortress_id,
		"pending": run.pending, "choices": run.choices, "over": run.over, "won": run.won, "stats": run.stats,
		"mods": run.mods, "recorded": run.recorded, "game_version": run.game_version, "play_seconds": run.play_seconds,
		"map": {"w": m.width, "h": m.height, "terrain": m.terrain, "road": m.road, "deco": m.deco,
			"explored": m.explored, "next_id": m._next_id, "objects": objs, "biome": m.biome, "layout": m.layout},
		"hero": {"name": h.name, "pos": h.pos, "move_points": h.move_points, "max_move_points": h.max_move_points,
			"attack": h.attack, "defense": h.defense, "xp": h.xp, "level": h.level, "army": h.army,
			"visited": h.visited, "perks": h.perks,
			"power": h.power, "knowledge": h.knowledge, "mana": h.mana, "spells": h.spells,
			"artifacts": h.artifacts},
		"found_artifacts": run.found_artifacts, "egg_wins": run.egg_wins,
		"journal": run.journal,
	}


static func from_dict(d: Dictionary) -> RunState:
	if int(d.get("version", 0)) != VERSION:
		return null
	var run := RunState.new()
	run.seed_value = d["seed"]
	run.run_id = d["run_id"]
	run.rng.seed = d["rng_seed"]
	run.rng.state = d["rng_state"]
	run.faction = d["faction"]
	run.day = d["day"]
	run.day_limit = d["day_limit"]
	run.resources = d["resources"]
	run.town_id = d["town_id"]
	run.fortress_id = d["fortress_id"]
	run.pending = d["pending"]
	run.choices = d.get("choices", [])
	run.over = d["over"]
	run.won = d["won"]
	run.stats = d["stats"]
	var mods := Meta.default_mods()
	mods.merge(d["mods"], true)
	run.mods = mods
	run.recorded = d["recorded"]
	run.game_version = str(d.get("game_version", ""))  # older saves: unknown
	run.play_seconds = d["play_seconds"]
	var md: Dictionary = d["map"]
	var m := AdventureMap.new(md["w"], md["h"])
	m.terrain = md["terrain"]
	m.road = md["road"]
	m.deco = md["deco"]
	m.explored = md["explored"]
	for od: Dictionary in md["objects"]:
		var o := MapObject.new(od["id"], od["kind"], od["pos"], od["data"])
		m.objects[o.id] = o
		m.obj_at[o.pos] = o.id
	m._next_id = md["next_id"]
	m.biome = str(md.get("biome", "meadow"))  # older saves: the classic map
	m.layout = str(md.get("layout", "diagonal"))
	m._rebuild_guards()
	run.map = m
	var hd: Dictionary = d["hero"]
	var h := Hero.new()
	h.name = hd["name"]
	h.pos = hd["pos"]
	h.move_points = hd["move_points"]
	h.max_move_points = hd["max_move_points"]
	h.attack = hd["attack"]
	h.defense = hd["defense"]
	h.xp = hd["xp"]
	h.level = hd["level"]
	h.army = hd["army"]
	h.visited = hd["visited"]
	h.perks = hd.get("perks", {})
	h.power = hd.get("power", 1)
	h.knowledge = hd.get("knowledge", 2)
	h.spells = hd.get("spells", [])
	h.artifacts = hd.get("artifacts", [])
	h.mana = hd.get("mana", h.max_mana())
	run.found_artifacts = d.get("found_artifacts", [])
	run.egg_wins = int(d.get("egg_wins", 0))
	run.journal = d.get("journal", [])
	run.hero = h
	run.sync_stealth()
	return run


## Atomic write (temp file + rename).
static func save(run: RunState, path := DEFAULT_PATH) -> bool:
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_error("Can't write run save to %s" % tmp)
		return false
	f.store_string(var_to_str(to_dict(run)))
	f.close()
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(path)) == OK


## The saved run, or null if there is none (or it can't be read).
static func load_run(path := DEFAULT_PATH) -> RunState:
	if path == "" or not FileAccess.file_exists(path):
		return null
	var v = str_to_var(FileAccess.get_file_as_string(path))
	if not v is Dictionary:
		push_warning("Run save at %s is unreadable; ignoring it." % path)
		return null
	return from_dict(v)


const ARCHIVE_DIR := "user://runs"
const ARCHIVE_KEEP := 20


## Keeps a finished run (state + journal) in user://runs/ for debugging; prunes to the newest 20.
## Returns the archive path ("" on failure).
static func archive(run: RunState, dir := ARCHIVE_DIR) -> String:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	var path := "%s/%s_seed%d_%s.save" % [dir, stamp, run.seed_value, "won" if run.won else "lost"]
	if not save(run, path):
		return ""
	var files := Array(DirAccess.get_files_at(dir)).filter(func(f: String): return f.ends_with(".save"))
	files.sort()
	while files.size() > ARCHIVE_KEEP:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(dir + "/" + files.pop_front()))
	return path


static func delete(path := DEFAULT_PATH) -> void:
	if path != "" and FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
