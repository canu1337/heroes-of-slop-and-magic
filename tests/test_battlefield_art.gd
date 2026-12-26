extends "res://tests/framework/test_case.gd"
## Battle terrain looks: every walkable map terrain has a rug and props, prop choice is stable.


func test_every_walkable_map_terrain_has_art() -> void:
	for name: String in AdventureMap.Terrain.keys():
		var t := name.to_lower()
		if t == "water":
			continue
		check(t in BattlefieldArt.terrains(), "terrain %s listed" % t)
		check(BattlefieldArt.background(t) != null, "background for %s" % t)


func test_every_prop_has_a_sprite() -> void:
	for t: String in BattlefieldArt.terrains():
		for c in Battle.COLS:
			for r in Battle.ROWS:
				var id := BattlefieldArt.prop_for(t, Vector2i(c, r))
				check(UnitSprites.load_path(BattlefieldArt.prop_path(id)) != null, "sprite for %s" % id)


func test_prop_choice_is_stable_and_unknown_terrain_falls_back() -> void:
	check_eq(BattlefieldArt.prop_for("swamp", Vector2i(4, 3)), BattlefieldArt.prop_for("swamp", Vector2i(4, 3)))
	check_eq(BattlefieldArt.normalize("water"), "grass")
	check_eq(BattlefieldArt.normalize(""), "grass")
	check(BattlefieldArt.background("lava") != null, "fallback background")
