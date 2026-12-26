extends "res://tests/framework/test_case.gd"
## Adventure-map toy sprites: every entry has art, every faction / resource has its town / mine / pile.


func test_every_entry_has_a_sprite() -> void:
	for key: String in MapArt.keys():
		var parts := key.split(":")
		check(not MapArt.sprite(parts[0], parts[1] if parts.size() > 1 else "").is_empty(), "art for %s" % key)


func test_factions_and_resources_are_covered() -> void:
	for f in ["bastion", "mire"]:
		check(MapArt.sprite("town", f)["path"].contains(f), "town %s" % f)
		check(MapArt.sprite("hero", f)["path"].contains(f), "hero %s" % f)
	for r: String in Economy.resources():
		check(MapArt.sprite("mine", r)["path"].contains(r), "mine %s" % r)
		check(not MapArt.sprite("resource", r).is_empty(), "pile %s" % r)


func test_unknown_variant_falls_back_to_the_kind() -> void:
	check_eq(MapArt.sprite("tree", "lava")["path"], MapArt.sprite("tree")["path"])
	check(MapArt.sprite("no_such_kind").is_empty(), "nothing for unknown kinds")


func test_every_terrain_has_a_felt_texture() -> void:
	for name: String in AdventureMap.Terrain.keys():
		var path := "res://assets/terrain/felt/%s.png" % name.to_lower()
		check(UnitSprites.load_path(path) != null, path)
