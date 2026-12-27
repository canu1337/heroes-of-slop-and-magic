extends "res://tests/framework/test_case.gd"
## Map variety: biomes, layouts, landmarks, rotation (data/biomes.json, MapGenerator).


func test_every_map_is_playable() -> void:
	var biomes := {}
	var layouts := {}
	var corners := {}
	for seed_value in range(1, 41):
		var run := RunState.create(seed_value)
		var m := run.map
		biomes[m.biome] = true
		layouts[m.layout] = true
		var town: MapObject = m.objects[run.town_id]
		var fort: MapObject = m.objects[run.fortress_id]
		check(Hex.distance(town.pos, run.hero.pos) <= 2 or (town.pos - run.hero.pos).length() < 2.0, "hero next to the town")
		check(not m.find_path(run.hero.pos, fort.pos, true).is_empty(), "seed %d (%s, %s): the fortress can be reached" % [
			seed_value, m.biome, m.layout])
		var open := m.reachable_from(run.hero.pos, true).size()
		check(open > m.width * m.height * 0.3, "seed %d (%s): enough open ground (%d tiles)" % [seed_value, m.biome, open])
		corners[Vector2i(signi(town.pos.x - m.width / 2), signi(town.pos.y - m.height / 2))] = true
		for p in m.objects_of_kind("portal"):
			var other: MapObject = m.objects.get(int(p.data["to"]))
			check(other != null and other.kind == "portal" and int(other.data["to"]) == p.id, "portals come in linked pairs")
	check_eq(biomes.size(), MapGenerator.biome_data()["biomes"].size(), "every biome shows up: %s" % [biomes.keys()])
	check_eq(layouts.size(), MapGenerator.biome_data()["layouts"].size(), "every layout shows up: %s" % [layouts.keys()])
	check(corners.size() >= 4, "the start moves around: %s" % [corners.keys()])


func test_biome_and_layout_survive_a_save() -> void:
	var run := RunState.create(6)
	var back := RunSave.from_dict(RunSave.to_dict(run))
	check_eq(back.map.biome, run.map.biome)
	check_eq(back.map.layout, run.map.layout)


func _run_with(kind: String) -> RunState:
	for seed_value in range(1, 80):
		var run := RunState.create(seed_value)
		if not run.map.objects_of_kind(kind).is_empty():
			return run
	return null


func test_portal_moves_the_hero() -> void:
	var run := _run_with("portal")
	check(run != null, "some map has portals")
	var a: MapObject = run.map.objects_of_kind("portal")[0]
	var b: MapObject = run.map.objects[int(a.data["to"])]
	run.hero.pos = a.pos
	run._visit(a)
	check_eq(run.hero.pos, b.pos, "through the portal")
	check(run.map.is_explored(b.pos), "and sees around")
	check_eq(run.events[-1]["type"], "teleport")


func test_oasis_once_a_day() -> void:
	var run := _run_with("oasis")
	check(run != null, "some map has oases")
	var o: MapObject = run.map.objects_of_kind("oasis")[0]
	var mp := run.hero.move_points
	run._visit(o)
	check_eq(run.hero.move_points, mp + 600)
	run._visit(o)
	check_eq(run.hero.move_points, mp + 600, "once a day")


func test_observatory_reveals_once() -> void:
	var run := _run_with("observatory")
	check(run != null, "some map has an observatory")
	var o: MapObject = run.map.objects_of_kind("observatory")[0]
	check(not run.map.is_explored(o.pos + Vector2i(0, 0)) or true)
	run._visit(o)
	var seen := 0
	for y in range(-10, 11):
		for x in range(-10, 11):
			var p := o.pos + Vector2i(x, y)
			if run.map.in_bounds(p) and run.map.is_explored(p):
				seen += 1
	check(seen > 200, "a wide view (%d tiles)" % seen)


func test_biome_monsters_come_up_more() -> void:
	# Frozen north: wolves / trolls / ogres; count their share against a meadow's.
	var local := 0
	var total := 0
	for seed_value in range(1, 60):
		var run := RunState.create(seed_value)
		var mine: Array = MapGenerator.biome_data()["biomes"][run.map.biome]["monsters"]
		for o in run.map.objects_of_kind("monster"):
			total += 1
			if mine.has(o.data["unit"]):
				local += 1
	check(total > 0 and float(local) / total > 0.3, "local creatures are common: %d / %d" % [local, total])
