extends "res://tests/framework/test_case.gd"
## Town building, growth bonuses, income and the marketplace.


func _run() -> RunState:
	var run := RunState.create(3)
	run.resources = {"gold": 20000, "wood": 30, "ore": 30, "crystal": 10, "ichor": 10}
	return run


func test_starting_town() -> void:
	var run := RunState.create(3)
	check(run.is_built("dwelling_1") and run.is_built("dwelling_2"))
	check(not run.is_built("dwelling_3"))
	var pool: Dictionary = run.town().data["pool"]
	check_eq(pool.keys().size(), 2, "only built tiers are recruitable")
	check_eq(pool["levy"], UnitDB.get_type("levy").growth)


func test_build_requirements_and_one_per_day() -> void:
	var run := _run()
	check_eq(run.build_block_reason("dwelling_4"), "requires")
	check_eq(run.build_block_reason("dwelling_1"), "built")
	check(run.build("dwelling_3"))
	check_eq(run.resources["gold"], 20000 - 1200)
	check_eq(run.resources["wood"], 25)
	check_eq(run.build_block_reason("dwelling_4"), "today")
	check(not run.build("town_hall"), "one build per day")
	run.end_day()
	check(run.build("dwelling_4"))


func test_new_dwelling_gives_growth_now() -> void:
	var run := _run()
	run.build("dwelling_3")
	check_eq(run.recruit_pool(run.town_id)["halberdier"], UnitDB.get_type("halberdier").growth)


func test_cost_uses_faction_rare() -> void:
	check_eq(Buildings.cost_for("dwelling_5", "bastion").get("crystal", 0), 3)
	check_eq(Buildings.cost_for("dwelling_5", "mire").get("ichor", 0), 3)
	var run := _run()
	run.resources["crystal"] = 0
	for b in ["dwelling_3", "dwelling_4"]:
		run.build(b)
		run.end_day()
	check_eq(run.build_block_reason("dwelling_5"), "cost", "needs crystal")


func test_cannot_afford() -> void:
	var run := RunState.create(3)
	run.resources["gold"] = 100
	check_eq(run.build_block_reason("town_hall"), "cost")


func test_growth_buildings() -> void:
	var run := _run()
	check_eq(run.growth_of("levy"), 12)
	run.build("well")
	check_eq(run.growth_of("levy"), 15, "+25%")
	check_eq(run.growth_of("sunblade"), 3, "2 * 1.25 rounds up")
	run.end_day()
	run.build("dwelling_3")
	run.end_day()
	run.build("citadel")
	check_eq(run.growth_of("levy"), 21, "+75%")
	var before: int = run.town().data["pool"]["levy"]
	while run.day_of_week() != 7:
		run.end_day()
	run.end_day()
	check_eq(run.town().data["pool"]["levy"], before + 21, "weekly growth uses the bonus")
	check(not run.town().data["pool"].has("outrider"), "unbuilt tiers don't grow")


func test_income_buildings() -> void:
	var run := _run()
	var base := int(Economy.get_value("town_income"))
	check_eq(run.town_income()["gold"], base)
	run.build("town_hall")
	check_eq(run.town_income()["gold"], base + 250)
	var g: int = run.resources["gold"]
	run.end_day()
	check(run.resources["gold"] >= g + base + 250, "paid next day (plus mines)")
	run.build("city_hall")
	check_eq(run.town_income()["gold"], base + 750)


func test_market() -> void:
	var run := _run()
	check(not run.market_sell("wood", 1), "needs a marketplace")
	run.build("market")
	var g: int = run.resources["gold"]
	check(run.market_sell("wood", 2))
	check_eq(run.resources["gold"], g + 200)
	check(run.market_buy("crystal", 3))
	check_eq(run.resources["gold"], g + 200 - 1200)
	check_eq(run.resources["crystal"], 13)
	check(not run.market_sell("wood", 999), "not enough wood")
	check(not run.market_buy("gold", 1), "gold isn't traded")
	run.resources["gold"] = 0
	check(not run.market_buy("ore", 1), "not enough gold")
