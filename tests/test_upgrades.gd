extends "res://tests/framework/test_case.gd"
## Town unit upgrades: upgrade_N buildings, the dwelling's pool, upgrading army stacks.


func _run() -> RunState:
	var run := RunState.create(1)  # the hero starts next to the town
	for r in run.resources:
		run.resources[r] = 50
	run.resources["gold"] = 50000
	return run


func test_every_faction_creature_has_an_upgrade_with_a_sprite() -> void:
	for f in ["bastion", "mire"]:
		var base := UnitDB.ids_for_faction(f)
		check_eq(base.size(), 5, f)
		for u: String in base:
			var up := UnitDB.upgrade_for(u)
			check(up != "", "upgrade of " + u)
			if up != "":
				check_eq(UnitDB.get_type(up).tier, UnitDB.get_type(u).tier)
				check(UnitDB.get_type(up).value > UnitDB.get_type(u).value, "dearer: " + up)
				check(UnitSprites.load_path(UnitSprites.unit_path(up)) != null, "sprite " + up)


func test_upgrade_building_converts_the_pool() -> void:
	var run := _run()
	var levy := Buildings.dwelling_unit("dwelling_1", run.faction)
	var up := UnitDB.upgrade_for(levy)
	var n: int = run.town().data["pool"].get(levy, 0)
	check(n > 0, "levies waiting")
	check(run.build("upgrade_1"))
	check_eq(int(run.town().data["pool"].get(up, 0)), n, "the waiting levies are upgraded")
	check(not run.town().data["pool"].has(levy))
	check_eq(run.town_unit("dwelling_1"), up)
	# Weekly growth now comes as the upgraded creature.
	run._new_week()
	check(int(run.town().data["pool"][up]) > n)
	check(not run.town().data["pool"].has(levy))


func test_upgrade_needs_its_dwelling() -> void:
	var run := _run()
	check_eq(run.build_block_reason("upgrade_3"), "requires")


func test_upgrade_converts_the_army_and_caravans_for_free() -> void:
	var run := _run()
	var base := Buildings.dwelling_unit("dwelling_1", run.faction)
	var up := UnitDB.upgrade_for(base)
	run.hero.set_army([{"unit": base, "count": 10}, {"unit": "wolf", "count": 3}])
	run.town().data["caravans"] = [{"units": {base: 4}, "left": run.day, "arrive": run.day + 2}]
	var gold: int = run.resources["gold"]
	run.build("upgrade_1")
	check_eq(run.resources["gold"], gold - int(Buildings.cost_for("upgrade_1", run.faction)["gold"]), "only the building is paid")
	check_eq(run.hero.army[0], {"unit": up, "count": 10})
	check_eq(run.hero.army[1]["unit"], "wolf", "neutrals stay")
	check_eq(run.town().data["caravans"][0]["units"], {up: 4})
	check(run.events.any(func(e: Dictionary) -> bool: return e["type"] == "upgraded" and e["count"] == 10))


func test_later_arrivals_come_upgraded() -> void:
	var run := _run()
	var base := Buildings.dwelling_unit("dwelling_1", run.faction)
	var up := UnitDB.upgrade_for(base)
	check_eq(run.own_unit(base), base)
	run.build("upgrade_1")
	check_eq(run.own_unit(base), up)
	check_eq(run.own_unit(up), up)
	check_eq(run.own_unit("wolf"), "wolf")
	var other := "bog_imp" if run.faction == "bastion" else "levy"
	check_eq(run.own_unit(other), other, "the other faction's creatures stay as they are")
	# A full army with the upgraded stack can still take the base creature from a map dwelling.
	run.hero.set_army([{"unit": up, "count": 5}, {"unit": "wolf", "count": 1}, {"unit": "goblin", "count": 1},
		{"unit": "bandit", "count": 1}, {"unit": "harpy", "count": 1}])
	check(run.hero.can_add(run.own_unit(base)))


func test_no_upgraded_creatures_in_the_wild() -> void:
	for sd in range(1, 6):
		var run := RunState.create(sd)
		for o in run.map.objects_of_kind("monster"):
			check_eq(UnitDB.get_type(o.data["unit"]).upgrade_of, "", o.data["unit"])


func test_town_ui_upgrade_card() -> void:
	var run := _run()
	var scr := MapScreen.new()
	scr.set_anchors_preset(Control.PRESET_FULL_RECT)
	var tree := Engine.get_main_loop() as SceneTree
	tree.root.add_child(scr)
	scr._layout()
	scr.start(run)
	var base := Buildings.dwelling_unit("dwelling_1", run.faction)
	run.hero.set_army([{"unit": base, "count": 10}])
	var town := TownDialog.open(scr, run)
	await tree.process_frame
	await tree.process_frame
	var up_btn: Button = null
	for n in town.find_children("*", "Button", true, false):
		if (n as Button).text == "Upgrade" and up_btn == null:  # the first: tier 1 (both start dwellings offer one)
			up_btn = n
	check(up_btn != null, "the built dwelling offers its upgrade")
	if up_btn != null:
		up_btn.pressed.emit()
		check(run.is_built("upgrade_1"), "built from the dwelling card (%s)" % run.build_block_reason("upgrade_1"))
		check_eq(run.hero.army[0]["unit"], UnitDB.upgrade_for(base))
	scr.free()
