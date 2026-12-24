extends "res://tests/framework/test_case.gd"
## Monster threat rating and backing off from a fight.


func _mini_run(rows := 6) -> RunState:
	var run := RunState.new()
	for r in Economy.resources():
		run.resources[r] = 0
	run.map = AdventureMap.new(12, rows)
	run.hero = Hero.new()
	run.hero.max_move_points = 1000
	run.hero.move_points = 1000
	run.hero.pos = Vector2i(1, 1)
	run.hero.set_army([{"unit": "halberdier", "count": 20}, {"unit": "crossbowman", "count": 20}])
	run.town_id = run.map.add_object("town", Vector2i(0, 0), {"faction": "bastion",
		"built": ["dwelling_1"], "built_day": 0, "pool": {}}).id
	run.fortress_id = run.map.add_object("fortress", Vector2i(11, rows - 1), {"army": [{"unit": "levy", "count": 1}], "hero": null}).id
	return run


func test_ratings_follow_strength() -> void:
	var run := _mini_run()
	var weak := run.map.add_object("monster", Vector2i(6, 1), {"unit": "goblin", "count": 3})
	var huge := run.map.add_object("monster", Vector2i(6, 4), {"unit": "ogre", "count": 40})
	var tw := run.threat(weak.id)
	check(tw["rating"] in ["Trivial", "Easy"], "3 goblins: " + tw["rating"])
	check_eq(tw["win"], 1.0)
	var th := run.threat(huge.id)
	check_eq(th["rating"], "Deadly", "40 ogres")
	check(th["loss"] >= 0.9)
	var seed_state := run.rng.state
	run.threat(huge.id)
	check_eq(run.rng.state, seed_state, "run RNG untouched")
	check(run.journal.is_empty(), "not an action")


func test_back_off_returns_to_previous_tile() -> void:
	var run := _mini_run(3)  # a corridor: the path must cross the guard zone
	run.map.add_object("monster", Vector2i(6, 1), {"unit": "ogre", "count": 40})
	run.move_hero(Vector2i(5, 1))  # a tile in its zone (paths never cross a zone otherwise)
	check(not run.pending.is_empty(), "walked into the guard zone")
	var stop := run.hero.pos
	var from: Vector2i = run.pending.get("from", Vector2i(-1, -1))
	check(run.can_back_off())
	check(run.back_off())
	check(run.pending.is_empty() and run.can_act())
	check_eq(run.hero.pos, from)
	check(run.map.guard_of(run.hero.pos) < 0, "outside the zone")
	check(maxi(absi(stop.x - from.x), absi(stop.y - from.y)) == 1, "one step back")
	check_eq(run.journal[-1][0], "back_off")


func test_no_back_off_from_the_warlord_march() -> void:
	var run := _mini_run()
	run._start_encounter("warlord_march", run.map.objects[run.fortress_id])
	check(not run.can_back_off())
	check(not run.back_off())
