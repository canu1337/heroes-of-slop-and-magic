extends "res://tests/framework/test_case.gd"


func _open_map(w := 10, h := 10) -> AdventureMap:
	var m := AdventureMap.new(w, h)
	return m  # all grass, no deco


func test_step_costs() -> void:
	var m := _open_map()
	check_eq(m.step_cost(Vector2i(1, 1), Vector2i(2, 1)), 100)
	check_eq(m.step_cost(Vector2i(1, 1), Vector2i(2, 2)), 141)
	m.terrain[m.idx(Vector2i(1, 1))] = AdventureMap.Terrain.SWAMP
	check_eq(m.step_cost(Vector2i(1, 1), Vector2i(2, 1)), 175, "cost of the tile left")
	m.road[m.idx(Vector2i(4, 4))] = 1
	m.road[m.idx(Vector2i(5, 4))] = 1
	check_eq(m.step_cost(Vector2i(4, 4), Vector2i(5, 4)), AdventureMap.ROAD_COST)


func test_path_avoids_blocked() -> void:
	var m := _open_map()
	for y in range(0, 9):
		m.deco[m.idx(Vector2i(5, y))] = AdventureMap.Deco.MOUNTAIN
	var res := m.find_path(Vector2i(2, 2), Vector2i(8, 2))
	check(not res.is_empty(), "path found around the wall")
	for p in res["path"]:
		check(not m.is_blocked(p), "path avoids %s" % p)
	check(res["path"].has(Vector2i(5, 9)), "goes through the gap")
	check_eq(res["costs"][0], 0)
	m.deco[m.idx(Vector2i(5, 9))] = AdventureMap.Deco.ROCK
	check(m.find_path(Vector2i(2, 2), Vector2i(8, 2)).is_empty(), "fully walled: no path")


func test_guard_zone_is_endpoint_only() -> void:
	var m := _open_map(12, 3)
	m.add_object("monster", Vector2i(6, 1), {"unit": "wolf", "count": 5})
	check_eq(m.guard_of(Vector2i(5, 0)), m.guard_of(Vector2i(6, 1)))
	check(m.guard_of(Vector2i(3, 1)) < 0)
	# The 3-tall corridor is fully covered by the zone: no way past.
	check(m.find_path(Vector2i(1, 1), Vector2i(10, 1)).is_empty(), "cannot sneak past")
	var res := m.find_path(Vector2i(1, 1), Vector2i(5, 1))
	check(not res.is_empty(), "can path into the zone")
	check_eq(res["path"][-1], Vector2i(5, 1))
	var atk := m.find_path(Vector2i(1, 1), Vector2i(6, 1))
	check(not atk.is_empty(), "can path onto the monster (attack)")
	check_eq(atk["path"].size(), 6)


func test_blocking_objects_are_endpoints() -> void:
	var m := _open_map(10, 1)
	m.add_object("dwelling", Vector2i(5, 0), {"unit": "wolf", "available": 3})
	check(m.find_path(Vector2i(0, 0), Vector2i(9, 0)).is_empty())
	m.remove_object(m.object_at(Vector2i(5, 0)).id)
	m.add_object("resource", Vector2i(5, 0), {"res": "gold", "amount": 100})
	check(not m.find_path(Vector2i(0, 0), Vector2i(9, 0)).is_empty(), "pickups pass through")


func test_reveal() -> void:
	var m := _open_map()
	m.reveal(Vector2i(5, 5), 2)
	check(m.is_explored(Vector2i(5, 5)))
	check(m.is_explored(Vector2i(7, 5)))
	check(not m.is_explored(Vector2i(9, 9)))


func test_hero_army_and_levels() -> void:
	var h := Hero.new()
	check(h.add_units("levy", 10))
	check(h.add_units("levy", 5))
	check_eq(h.army[0], {"unit": "levy", "count": 15})
	for u in ["crossbowman", "halberdier", "outrider", "sunblade"]:
		check(h.add_units(u, 1))
	check(not h.can_add("bog_imp"), "army full")
	check(h.can_add("levy"), "merge allowed when full")
	var need := h.xp_for_next_level()
	check_eq(h.gain_xp(need - 1), 0)
	check_eq(h.gain_xp(1), 1)
	check_eq(h.level, 2)
	check_eq(h.xp_progress(), Vector2i(0, h.xp_for_next_level() - need), "the XP bar starts empty after a level-up")
	h.gain_xp(100)
	check_eq(h.xp_progress().x, 100)
	check_eq(h.attack, 1, "stats come from the level-up choice (RunState), not gain_xp")
	h.apply_level_reward("attack")
	check_eq(h.attack, 2)


func test_split_monster() -> void:
	var a := RunState.split_monster("wolf", 20)
	var total := 0
	var stacks := 0
	for e in a:
		if e != null:
			total += e["count"]
			stacks += 1
	check_eq(total, 20)
	check_eq(stacks, 4)
	check_eq(RunState.split_monster("troll", 1).filter(func(e): return e != null).size(), 1)
