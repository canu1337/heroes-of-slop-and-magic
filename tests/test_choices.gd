extends "res://tests/framework/test_case.gd"
## Level-up rewards, chest choices and army management.


func _mini_run() -> RunState:
	var run := RunState.new()
	for r in Economy.resources():
		run.resources[r] = 0
	run.map = AdventureMap.new(12, 6)
	run.hero = Hero.new()
	run.hero.max_move_points = 1000
	run.hero.move_points = 1000
	run.hero.pos = Vector2i(1, 1)
	run.hero.set_army([{"unit": "halberdier", "count": 30}])
	run.town_id = run.map.add_object("town", Vector2i(0, 0), {"faction": "bastion",
		"built": ["dwelling_1"], "built_day": 0, "pool": {}}).id
	run.fortress_id = run.map.add_object("fortress", Vector2i(11, 5), {"army": [{"unit": "levy", "count": 1}], "hero": null}).id
	return run


func test_chest_stops_and_offers_gold_or_xp() -> void:
	var run := _mini_run()
	run.map.add_object("chest", Vector2i(3, 1), {"gold": 1000})
	run.move_hero(Vector2i(6, 1))
	check_eq(run.hero.pos, Vector2i(3, 1), "stops at the chest")
	check_eq(run.choices.size(), 1)
	check(not run.can_act(), "must choose first")
	check_eq(run.move_hero(Vector2i(6, 1)), 0)
	check_eq(run.stats["gathered_value"], 1000, "counts for score either way")
	check(run.choose(0))
	check_eq(run.resources["gold"], 1000)
	check(run.can_act())


func test_chest_xp_can_level_up() -> void:
	var run := _mini_run()
	run.map.add_object("chest", Vector2i(2, 1), {"gold": 1200})
	run.move_hero(Vector2i(2, 1))
	check(run.choose(1))
	check_eq(run.resources["gold"], 0)
	check_eq(run.hero.xp, 1200)
	check_eq(run.hero.level, 2)
	check_eq(run.choices.size(), 1, "level-up choice queued")
	check_eq(run.choices[0]["kind"], "level_up")


func test_level_up_choice() -> void:
	var run := _mini_run()
	run._gain_xp(3000)  # level 1 -> 3
	check_eq(run.hero.level, 3)
	check_eq(run.choices.size(), 2, "one choice per level")
	var opts: Array = run.choices[0]["options"]
	var primaries := ["attack", "defense", "power", "knowledge"]
	check(primaries.has(opts[0]) and primaries.has(opts[1]) and opts[0] != opts[1], "two different primaries")
	check_eq(opts.size(), 3, "plus a perk or spell")
	check(not primaries.has(opts[2]))
	check(not run.choose(5), "bad index")
	var stats_before := run.hero.attack + run.hero.defense + run.hero.power + run.hero.knowledge
	check(run.choose(1))
	check_eq(run.hero.attack + run.hero.defense + run.hero.power + run.hero.knowledge, stats_before + 1)
	var third: String = run.choices[0]["options"][2]
	check(run.choose(2))
	if third.begins_with("spell:"):
		check(run.hero.knows(third.substr(6)), "spell learned")
	else:
		check_eq(run.hero.perks.size(), 1, "perk taken")
	check(run.can_act())
	run.end_day()


func test_perk_effects() -> void:
	var run := _mini_run()
	var sight0 := run.sight()
	run.hero.apply_level_reward("eagle_eye")
	check_eq(run.sight(), sight0 + 2)
	run.hero.apply_level_reward("logistics")
	check_eq(run.hero.max_move_points, 1150)
	run.hero.apply_level_reward("estates")
	var g: int = run.resources["gold"]
	run.end_day()
	check_eq(run.resources["gold"], g + int(Economy.get_value("town_income")) + 200)


func test_maxed_perks_not_offered() -> void:
	var run := _mini_run()
	for p in Hero.data()["perks"]:
		for i in int(p["max"]):
			run.hero.apply_level_reward(p["id"])
	var opts := run.level_up_options(5)
	check(opts.size() == 2 or opts[2].begins_with("spell:"), "no maxed perk offered")
	for sp in Spells.pool(run.schools()):
		run.hero.spells.append(sp)
	check_eq(run.level_up_options(5).size(), 2, "nothing left to learn: two primaries")


func test_options_deterministic() -> void:
	var a := RunState.create(77)
	var b := RunState.create(77)
	check_eq(a.level_up_options(4), b.level_up_options(4))


func test_army_management() -> void:
	var h := Hero.new()
	h.set_army([{"unit": "levy", "count": 10}, {"unit": "crossbowman", "count": 4}])
	check(h.move_slot(0, 3))
	check(h.army[0] == null and h.army[3]["unit"] == "levy", "move into empty slot")
	check(h.move_slot(1, 3))
	check_eq(h.army[3]["unit"], "crossbowman", "swap different units")
	check_eq(h.army[1]["unit"], "levy")
	check_eq(h.split_slot(1, 4), 0, "split into first empty slot")
	check_eq(h.army[1]["count"], 6)
	check(h.split_slot(1, 6) == -1, "can't split everything")
	check(h.move_slot(0, 1))
	check_eq(h.army[1]["count"], 10, "merge same unit")
	check(h.army[0] == null)
	check(h.dismiss_slot(3))
	check(not h.dismiss_slot(1), "can't dismiss the last stack")
	check(not h.move_slot(0, 2), "nothing to move")
