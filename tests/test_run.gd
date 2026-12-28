extends "res://tests/framework/test_case.gd"


func test_generation_is_valid_for_many_seeds() -> void:
	for seed_value in 15:
		var run := RunState.create(seed_value)
		var m := run.map
		var town: MapObject = m.objects[run.town_id]
		var fort: MapObject = m.objects[run.fortress_id]
		check(m.is_passable(run.hero.pos), "seed %d: hero on passable tile" % seed_value)
		var all := m.reachable_from(run.hero.pos, true)
		check(all.has(fort.pos), "seed %d: fortress reachable" % seed_value)
		for o: MapObject in m.objects.values():
			check(all.has(o.pos), "seed %d: %s at %s reachable" % [seed_value, o.kind, o.pos])
		var counts := {}
		for o: MapObject in m.objects.values():
			counts[o.kind] = counts.get(o.kind, 0) + 1
		check(counts.get("mine", 0) >= 6, "seed %d: mines %d" % [seed_value, counts.get("mine", 0)])
		check(counts.get("monster", 0) >= 10, "seed %d: monsters %d" % [seed_value, counts.get("monster", 0)])
		check(counts.get("resource", 0) >= 15, "seed %d: piles" % seed_value)
		check(m.guard_of(run.hero.pos) < 0, "seed %d: hero not starting in a guard zone" % seed_value)
		check(town.pos != run.hero.pos)
		# Two unguarded mines near the start should be reachable without a fight.
		var free := m.reachable_from(run.hero.pos)
		var free_mines := 0
		for o in m.objects_of_kind("mine"):
			if free.has(o.pos):
				free_mines += 1
		check(free_mines >= 1, "seed %d: a mine reachable without fighting" % seed_value)


func test_generation_deterministic() -> void:
	var a := RunState.create(77)
	var b := RunState.create(77)
	check_eq(a.map.terrain, b.map.terrain)
	check_eq(a.map.objects.size(), b.map.objects.size())
	for id in a.map.objects:
		check_eq(a.map.objects[id].pos, b.map.objects[id].pos)


## A tiny hand-made run for precise checks.
func _mini_run() -> RunState:
	var run := RunState.new()
	run.rng.seed = 1
	for r in Economy.resources():
		run.resources[r] = 0
	run.resources["gold"] = 1000
	run.map = AdventureMap.new(12, 6)
	run.hero = Hero.new()
	run.hero.max_move_points = 1000
	run.hero.move_points = 1000
	run.hero.pos = Vector2i(1, 1)
	run.hero.set_army([{"unit": "halberdier", "count": 30}])
	run.town_id = run.map.add_object("town", Vector2i(0, 0), {"faction": "bastion",
		"built": ["dwelling_1", "dwelling_5"], "built_day": 0, "pool": {"levy": 10, "sunblade": 1}}).id
	run.fortress_id = run.map.add_object("fortress", Vector2i(11, 5), {"army": [{"unit": "levy", "count": 1}], "hero": null}).id
	return run


func test_move_spends_points_and_stops() -> void:
	var run := _mini_run()
	var steps := run.move_hero(Vector2i(10, 1))
	check_eq(steps, 9, "moves 9 tiles")
	check_eq(run.hero.pos, Vector2i(10, 1))
	check_eq(run.hero.move_points, 100)
	run.move_hero(Vector2i(10, 3))
	check_eq(run.hero.pos, Vector2i(10, 2), "only 1 step left")
	check_eq(run.hero.move_points, 0)


func test_pickups_and_mines() -> void:
	var run := _mini_run()
	run.map.add_object("resource", Vector2i(3, 1), {"res": "wood", "amount": 5})
	var mine := run.map.add_object("mine", Vector2i(5, 1), {"res": "gold", "owner": -1})
	run.move_hero(Vector2i(6, 1))
	check_eq(run.hero.pos, Vector2i(6, 1), "walked through pickup and mine")
	check_eq(run.resources["wood"], 5)
	check(run.map.object_at(Vector2i(3, 1)) == null, "pile removed")
	check_eq(mine.data["owner"], 0)
	check_eq(run.stats["gathered_value"], 5 * UnitType.RARE_RESOURCE_VALUE)
	run.end_day()
	check_eq(run.resources["gold"], 1000 + int(Economy.get_value("town_income")) + 500, "town + mine income")
	check_eq(run.hero.move_points, 1000)


func test_shrine_once() -> void:
	var run := _mini_run()
	run.map.add_object("shrine", Vector2i(2, 1), {"stat": "attack", "amount": 1})
	var a0 := run.hero.attack
	run.move_hero(Vector2i(3, 1))
	run.move_hero(Vector2i(1, 1))
	check_eq(run.hero.attack, a0 + 1, "only once")


func test_monster_encounter_and_win() -> void:
	var run := _mini_run()
	var mon := run.map.add_object("monster", Vector2i(6, 1), {"unit": "goblin", "count": 4})
	run.move_hero(Vector2i(6, 1))
	check_eq(run.hero.pos, Vector2i(5, 1), "stopped on entering the zone")
	check(not run.pending.is_empty(), "encounter pending")
	check_eq(run.move_hero(Vector2i(1, 1)), 0, "cannot move during an encounter")
	var result := run.quick_combat()
	check_eq(result["winner"], 0)
	check(run.pending.is_empty())
	check(not run.map.objects.has(mon.id), "monster removed")
	check(run.stats["kills_value"] > 0)
	check_eq(run.stats["battles_won"], 1)


func test_defeat_ends_run() -> void:
	var run := _mini_run()
	run.hero.set_army([{"unit": "levy", "count": 1}])
	run.map.add_object("monster", Vector2i(4, 1), {"unit": "troll", "count": 5})
	run.move_hero(Vector2i(3, 1))
	run.quick_combat()
	check(run.over and not run.won, "lost the run")
	check(run.renown() >= 0)


func test_retreat_sends_hero_home() -> void:
	var run := _mini_run()
	var mon := run.map.add_object("monster", Vector2i(6, 1), {"unit": "troll", "count": 5})
	run.move_hero(Vector2i(5, 1))
	var day0 := run.day
	run.resolve_battle({"winner": 1, "retreated": 0, "survivors": [[], [{"unit": "troll", "count": 4}]],
		"losses_value": [7500, 1200]})
	check(not run.over, "run continues")
	check_eq(run.hero.army_size(), 0, "army lost")
	check_eq(run.day, day0 + 2, "two days lost")
	check(maxi(absi(run.hero.pos.x), absi(run.hero.pos.y)) <= 1, "hero next to town")
	check_eq(mon.data["count"], 4, "monster keeps survivors")
	while not run.choices.is_empty():  # the fight's XP may have levelled the hero
		run.choose(0)
	# Without an army the hero can't walk into the guard again (it used to lose the run in an empty fight).
	run.hero.move_points = 5000
	run.move_hero(Vector2i(5, 1))
	check(run.pending.is_empty() and not run.over, "no fight without an army")
	check(run.map.guard_of(run.hero.pos) < 0, "stopped outside the guard zone")
	check(run.events.any(func(e: Dictionary) -> bool: return e["type"] == "no_army"), "told why")
	run.hero.set_army([{"unit": "levy", "count": 5}])
	run.move_hero(Vector2i(5, 1))
	check(not run.pending.is_empty(), "with an army the fight starts again")


func test_weekly_growth() -> void:
	var run := _mini_run()
	var mon := run.map.add_object("monster", Vector2i(8, 4), {"unit": "goblin", "count": 20})
	for i in 7:
		run.end_day()
	check_eq(run.day, 8)
	var town: MapObject = run.map.objects[run.town_id]
	check_eq(town.data["pool"]["levy"], 10 + UnitDB.get_type("levy").growth)
	check_eq(mon.data["count"], 22)


func test_recruit() -> void:
	var run := _mini_run()
	run.hero.pos = Vector2i(1, 1)
	check_eq(run.max_recruitable(run.town_id, "levy"), 10)
	check(run.recruit(run.town_id, "levy", 10))
	check_eq(run.resources["gold"], 800)
	check(not run.recruit(run.town_id, "levy", 1), "pool empty")
	check(not run.recruit(run.town_id, "sunblade", 1), "needs crystal")
	run.hero.pos = Vector2i(6, 4)
	run.resources["crystal"] = 1
	run.resources["gold"] = 5000
	check(not run.recruit(run.town_id, "sunblade", 1), "too far from town")


func test_day_limit_forces_warlord() -> void:
	var run := _mini_run()
	run.day_limit = 3
	run.end_day()
	run.end_day()
	check(run.pending.is_empty(), "no march yet: day %d pending %s" % [run.day, run.pending])
	run.end_day()
	check_eq(run.pending.get("kind", ""), "warlord_march")
	run.quick_combat()
	check(run.over and run.won, "beat the (tiny) Warlord")
	check(run.renown() >= 100, "win bonus included: %d" % run.renown())


func test_play_time_stops_when_run_ends() -> void:
	var run := RunState.create(5)
	run.add_play_time(61.5)
	check_eq(RunState.format_time(run.play_seconds), "1:01")
	check_eq(RunState.format_time(3725.0), "1:02:05")
	run.over = true
	run.add_play_time(100.0)
	check_eq(int(run.play_seconds), 61, "frozen after the end")


func test_daily_income_matches_what_a_new_day_pays() -> void:
	var run := _mini_run()
	run.map.add_object("mine", Vector2i(3, 1), {"res": "ore", "owner": 0})
	run.map.add_object("mine", Vector2i(4, 1), {"res": "ore", "owner": 0})
	run.map.add_object("mine", Vector2i(5, 1), {"res": "gold", "owner": -1})  # not ours: no income
	var sources := run.income_sources()
	check_eq(sources[0]["source"], "Town")
	var names := sources.map(func(p): return p["source"])
	check("2 ore mines" in names, "owned mines grouped by resource: %s" % [names])
	check(not names.any(func(n): return "gold mine" in n), "unowned mine not listed")
	var expect := run.daily_income()
	check_eq(expect.get("ore", 0), 2 * run.mine_income("ore"))
	var before := run.resources.duplicate()
	run.end_day()
	for r in expect:
		check_eq(run.resources[r] - before.get(r, 0), expect[r], "new day pays the shown %s" % r)
