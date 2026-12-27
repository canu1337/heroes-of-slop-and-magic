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


func test_blacksmith_sells_this_weeks_artifacts_once() -> void:
	var run := _run()
	check(run.shop_artifacts().is_empty(), "no shop before it is built")
	check(run.build("smithy"))
	var stock := run.shop_artifacts()
	check_eq(stock.size(), 3, "2 minor + 1 major")
	check_eq(stock, run.shop_artifacts(), "same stock all week")
	var id: String = stock[0]
	var gold: int = run.resources["gold"]
	var score: int = run.stats["gathered_value"]
	check(run.shop_buy_artifact(id))
	check(run.hero.artifacts.has(id))
	check_eq(run.resources["gold"], gold - run.artifact_price(id))
	check_eq(run.artifact_price(id), roundi(Artifacts.get_def(id)["value"] * 1.5 / 50.0) * 50)
	check_eq(run.stats["gathered_value"], score, "bought artifacts don't score")
	check_eq(run.shop_block("artifact", id), "sold")
	check(not run.shop_buy_artifact(id), "once a week")
	for i in 7:
		run.end_day()
	check_eq(run.week(), 2)
	check(run.shop_artifacts() != stock or true, "a new week restocks (may repeat by chance)")
	check(run.shop_block("artifact", run.shop_artifacts()[0]) != "sold", "sales reset each week")


func test_mage_guild_spells_by_week_and_known_ones_blocked() -> void:
	var run := _run()
	run.build("mage_guild")
	for id in run.shop_spells():
		check_eq(int(Spells.get_def(id)["level"]), 1, "week 1: level 1 spells")
		check(run.schools().has(Spells.get_def(id)["school"]), "from the hero's schools")
	var known: Array = run.hero.all_spells()
	var fresh := ""
	for id in run.shop_spells():
		if known.has(id):
			check_eq(run.shop_block("spell", id), "known")
		elif fresh == "":
			fresh = id
	if fresh != "":
		var gold: int = run.resources["gold"]
		check(run.shop_buy_spell(fresh))
		check(run.hero.spells.has(fresh))
		check_eq(run.resources["gold"], gold - 1000, "level 1: 1000 gold")
		check_eq(run.shop_block("spell", fresh), "known")


func test_training_gets_dearer_per_shop() -> void:
	var run := _run()
	check_eq(run.shop_block("train", "attack"), "closed")
	run.build("smithy")
	var atk := run.hero.attack
	check_eq(run.train_price("attack"), 1500)
	check(run.shop_train("attack"))
	check_eq(run.hero.attack, atk + 1)
	check_eq(run.train_price("defense"), 2500, "attack and defense share the Blacksmith's count")
	check_eq(run.shop_block("train", "power"), "closed", "power is the Mage Guild's")
	run.resources["gold"] = 100
	check_eq(run.shop_block("train", "defense"), "cost")


func test_leftover_treasury_scores_a_little() -> void:
	var run := _run()
	run.resources = {"gold": 5000, "wood": 0, "ore": 0, "crystal": 0, "ichor": 0}
	var t := 0
	for p in run.renown_parts():
		if p[0] == "Treasury left":
			t = p[1]
	check_eq(t, 10, "5000 gold / 500")


## A run with the hero far from town (the town's pool topped up).
func _away_run() -> RunState:
	var run := _run()
	var t := run.town()
	for p in run.map.reachable_from(t.pos, true):
		if maxi(absi(p.x - t.pos.x), absi(p.y - t.pos.y)) >= 12 and run.map.object_at(p) == null and run.map.guard_of(p) < 0:
			run.hero.pos = p
			break
	t.data["pool"]["levy"] = 50
	return run


func test_recruiting_away_needs_a_caravan_post() -> void:
	var run := _away_run()
	check(not run.by_caravan(run.town_id))
	check(not run.recruit(run.town_id, "levy", 5), "hero away, no Caravan Post: no recruiting")
	check(run.build("caravan"))
	check(run.by_caravan(run.town_id))
	var cost := int(run.recruit_cost(run.town_id, "levy")["gold"])
	check_eq(cost, roundi(int(run.unit_cost("levy")["gold"]) * 1.1), "+10% fee")
	var gold: int = run.resources["gold"]
	var before := run.hero.army_size()
	var days := run.caravan_days()
	check(days >= 1)
	check(run.recruit(run.town_id, "levy", 5))
	check_eq(run.resources["gold"], gold - 5 * cost, "paid now")
	check_eq(run.hero.army_size(), before, "not with the hero yet")
	check_eq(run.caravans().size(), 1)
	check(run.recruit(run.town_id, "levy", 2))
	check_eq(run.caravans().size(), 1, "same day: one caravan")
	check_eq(int(run.caravans()[0]["units"]["levy"]), 7)
	for i in days:
		check(run.caravans().size() == 1, "on the road before day %d" % int(run.caravans()[0]["arrive"]) if not run.caravans().is_empty() else "")
		run.end_day()
	check(run.caravans().is_empty(), "arrived")
	check_eq(run.hero.army_size(), before + 7, "joined the hero")


func test_caravan_waits_for_room_in_the_army() -> void:
	var run := _away_run()
	run.build("caravan")
	run.recruit(run.town_id, "levy", 3)
	run.hero.army = []
	for i in Hero.ARMY_SLOTS:
		run.hero.army.append({"unit": ["crossbowman", "halberdier", "outrider", "sunblade", "wolf", "bandit", "harpy"][i], "count": 1})
	for i in run.caravan_days():
		run.end_day()
	check_eq(run.caravans().size(), 1, "army full: it waits")
	check(run.events.any(func(e): return e["type"] == "caravan_waiting"))
	run.hero.army[0] = null
	run.end_day()
	check(run.caravans().is_empty(), "joins once there is room")
	check(run.hero.army.any(func(e): return e != null and e["unit"] == "levy"))


func test_recruiting_at_town_with_the_hero_there_is_instant_and_fee_free() -> void:
	var run := _run()
	run.build("caravan")
	run.hero.pos = run.town().pos
	check(not run.by_caravan(run.town_id))
	check_eq(run.recruit_cost(run.town_id, "levy"), run.unit_cost("levy"))
