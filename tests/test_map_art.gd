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


func _road_map(tiles: Array) -> AdventureMap:
	var m := AdventureMap.new(12, 12)
	for p: Vector2i in tiles:
		m.road[m.idx(p)] = 1
	m.reveal(Vector2i(6, 6), 20)
	return m


func test_road_chains() -> void:
	var v := MapView.new()
	var straight := v.road_chains(_road_map([Vector2i(1, 2), Vector2i(2, 2), Vector2i(3, 2), Vector2i(4, 2)]))
	check_eq(straight.size(), 1, "a straight road is one chain")
	check_eq(straight[0].size(), 4, "through every tile")
	var tee := v.road_chains(_road_map([Vector2i(1, 2), Vector2i(2, 2), Vector2i(3, 2), Vector2i(2, 3), Vector2i(2, 4)]))
	check_eq(tee.size(), 3, "a T junction: three arms")
	var loop := v.road_chains(_road_map([Vector2i(2, 2), Vector2i(3, 2), Vector2i(3, 3), Vector2i(2, 3)]))
	var edges := 0
	for c in loop:
		edges += c.size() - 1
	check_eq(edges, 4, "a ring: every link drawn once")
	check_eq(v.road_chains(_road_map([Vector2i(5, 5)])).size(), 1, "a lone tile still shows")
	var fog := _road_map([Vector2i(1, 2), Vector2i(2, 2)])
	fog.explored[fog.idx(Vector2i(2, 2))] = 0
	var c := v.road_chains(fog)
	check(c.size() == 1 and c[0].size() == 1, "unexplored road tiles are not drawn")
	v.free()
