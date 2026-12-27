extends "res://tests/framework/test_case.gd"
## The Guide's content (data/guide.json) and dialog.


func test_every_entry_is_complete_and_icons_exist() -> void:
	var secs := GuideDialog.sections()
	check(secs.size() >= 5, "sections")
	var terms := {}
	for s: Dictionary in secs:
		check(str(s.get("title", "")) != "", "section title")
		check((s["entries"] as Array).size() > 0, "entries in " + str(s["title"]))
		for e: Dictionary in s["entries"]:
			check(str(e.get("term", "")) != "" and str(e.get("text", "")).length() > 10, "term and text: %s" % e)
			if e.has("icon"):
				check(ResourceLoader.exists("res://assets/icons/icon_%s.png" % e["icon"]), "icon exists: " + str(e["icon"]))
			terms[str(e["term"]).to_lower()] = true
	for t in ["attack", "defense", "power", "knowledge", "mana", "speed", "retaliation", "guard zone"]:
		check(terms.has(t), "the guide explains " + t)


func test_numbers_match_the_rules() -> void:
	var text := JSON.stringify(GuideDialog.data())
	check(text.contains("%d maximum mana" % int(Spells.data()["mana"]["per_knowledge"])), "mana per knowledge")
	check(text.contains("%d a day" % int(Economy.get_value("town_income"))), "town income")
	check(text.contains("(%d at the start)" % int(Economy.get_value("hero_move_points"))), "movement")
	check(text.contains("%d weeks (%d days)" % [int(Economy.get_value("day_limit")) / 7, int(Economy.get_value("day_limit"))]), "run length")
	check(text.contains("loses %d days" % int(Economy.get_value("retreat_days_lost"))), "retreat cost")
	var shops := Buildings.shops()
	check(text.contains("%d gold worth of resources still in your treasury" % RunState.TREASURY_RATE), "treasury rate")
	check(text.contains("at %s times their worth" % str(shops["smithy"]["price_mult"])), "artifact price")
	check(text.contains("costs %d gold more than the last (the first is %d)" % [int(shops["train_price"]["step"]), int(shops["train_price"]["base"])]), "lesson prices")
	check(text.contains("sells %d spells a week" % int(shops["mage_guild"]["spells"])), "spells in stock")


func test_dialog_switches_sections_and_closes_on_escape() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var d := GuideDialog.open(tree.root, 1)
	await tree.process_frame
	check_eq(d.shown, 1)
	check_eq(str(d.section_buttons[1].theme_type_variation), "NavyButton", "shown section is navy")
	d.section_buttons[2].pressed.emit()
	check_eq(d.shown, 2, "clicking a section shows it")
	var closed := [false]
	d.closed.connect(func() -> void: closed[0] = true)
	var ev := InputEventKey.new()
	ev.keycode = KEY_ESCAPE
	ev.physical_keycode = KEY_ESCAPE
	ev.pressed = true
	tree.root.push_input(ev, true)
	check(closed[0], "Esc closes it")
	await tree.process_frame
