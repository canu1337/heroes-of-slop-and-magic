extends "res://tests/framework/test_case.gd"
## Map screen through real (pushed) input events.


func _screen() -> MapScreen:
	var run := RunState.create(1)
	var scr := MapScreen.new()
	scr.set_anchors_preset(Control.PRESET_FULL_RECT)
	(Engine.get_main_loop() as SceneTree).root.add_child(scr)
	scr._layout()
	scr.start(run)
	return scr


func _click(scr: MapScreen, p: Vector2i) -> void:
	var pos := scr.view.get_global_transform_with_canvas() * MapView.tile_center(p)
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = pos
		ev.global_position = pos
		scr.get_viewport().push_input(ev, true)


func test_click_twice_moves_hero() -> void:
	var scr := _screen()
	var run := scr.run
	# Find a free, reachable, unguarded tile within today's movement.
	var target := Vector2i(-1, -1)
	for d in [Vector2i(0, -2), Vector2i(1, -2), Vector2i(2, 0), Vector2i(0, -1), Vector2i(1, -1)]:
		var p: Vector2i = run.hero.pos + d
		var res := run.path_to(p)
		if not res.is_empty() and run.map.object_at(p) == null and run.map.guard_of(p) < 0:
			target = p
			break
	check(target.x >= 0, "found a target tile")
	_click(scr, target)
	check_eq(scr.view.path.size() > 1, true, "first click previews a path")
	check(run.hero.pos != target, "first click doesn't move")
	_click(scr, target)
	check_eq(run.hero.pos, target, "second click moves")
	scr.free()


func test_end_day_key() -> void:
	var scr := _screen()
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_E
	ev.keycode = KEY_E
	ev.pressed = true
	scr.get_viewport().push_input(ev, true)
	check_eq(scr.run.day, 2)
	scr.free()


func _key(scr: Control, code: Key) -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = code
		ev.keycode = code
		ev.pressed = pressed
		scr.get_viewport().push_input(ev, true)


func _click_control(c: Control) -> void:
	var pos := c.get_global_transform_with_canvas() * (c.size * 0.5)
	var mv := InputEventMouseMotion.new()
	mv.position = pos
	mv.global_position = pos
	c.get_viewport().push_input(mv, true)
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = pos
		ev.global_position = pos
		c.get_viewport().push_input(ev, true)


func _find_button(root: Node, text: String) -> Button:
	for n in root.find_children("*", "Button", true, false):
		if (n as Button).text == text:
			return n
	return null


func test_town_key_opens_town_and_builds() -> void:
	var scr := _screen()
	_key(scr, KEY_T)
	var town: TownDialog = null
	for c in scr.get_children():
		if c is TownDialog:
			town = c
	check(town != null, "T opens the town")
	if town == null:
		scr.free()
		return
	# Let containers lay out before clicking.
	await (Engine.get_main_loop() as SceneTree).process_frame
	await (Engine.get_main_loop() as SceneTree).process_frame
	var cards := town._grid.get_children().filter(func(c): return not c.is_queued_for_deletion())
	var barracks: Button = cards[Buildings.all_ids().find("dwelling_3")].get_meta("button")
	_click_control(barracks)
	check(scr.run.is_built("dwelling_3"), "clicking Build builds")
	check(scr.run.built_today())
	_key(scr, KEY_ESCAPE)
	check(not is_instance_valid(town) or town.is_queued_for_deletion(), "Escape closes the town")
	scr.free()


func test_market_and_recruit_from_town() -> void:
	var scr := _screen()
	var run := scr.run
	run.resources["wood"] = 20
	run.build("market")
	var town := TownDialog.open(scr, run)
	var tree := Engine.get_main_loop() as SceneTree
	await tree.process_frame
	await tree.process_frame
	check(town._btn_market.visible, "market tab shown once built")
	_click_control(town._btn_market)
	await tree.process_frame
	var found := town.find_children("*", "MarketDialog", true, false)
	check_eq(found.size(), 1, "market tab opens inside the town")
	if found.size() == 1:
		var market: MarketDialog = found[0]
		await tree.process_frame
		await tree.process_frame
		var gold: int = run.resources["gold"]
		_click_control(_find_button(market._rows.get_child(0), "Sell 5"))
		check_eq(run.resources["wood"], 10, "20 - 5 (market) - 5 sold")
		check_eq(run.resources["gold"], gold + 500)
		check_eq(int(town._res_label.values["gold"]), gold + 500, "the town's resource bar follows the trade")
	_click_control(town._btn_recruit)
	await tree.process_frame
	check_eq(town.find_children("*", "RecruitDialog", true, false).size(), 1, "recruit tab (hero starts next to the town)")
	check_eq(town.find_children("*", "MarketDialog", true, false).filter(func(c): return not c.is_queued_for_deletion()).size(), 0, "one page at a time")
	var rec: RecruitDialog = town.find_children("*", "RecruitDialog", true, false)[0]
	var gold_before: int = run.resources["gold"]
	var bought := false
	for u in run.recruit_pool(run.town_id):
		if run.max_recruitable(run.town_id, u) > 0:
			rec._amounts[u] = 1
			rec._buy(u)
			bought = true
			break
	check(bought and run.resources["gold"] < gold_before, "recruited one")
	check_eq(int(town._res_label.values["gold"]), int(run.resources["gold"]), "the town's bar follows the recruiting")
	_key(scr, KEY_E)
	check_eq(town.tab, "market", "E / RB: next tab")
	_key(scr, KEY_ESCAPE)
	check(town.is_queued_for_deletion(), "Escape closes the town from any tab")
	scr.free()


func test_level_up_dialog_and_army_screen() -> void:
	var scr := _screen()
	var run := scr.run
	var tree := Engine.get_main_loop() as SceneTree
	run._gain_xp(run.hero.xp_for_next_level())
	scr._process_events()
	var dlg: Dialog = null
	for c in scr.get_children():
		if c is Dialog:
			dlg = c
	check(dlg != null, "level-up dialog shown")
	if dlg != null:
		await tree.process_frame
		await tree.process_frame
		var skill: String = run.choices[0]["options"][0]
		_click_control(_find_button(dlg, MapScreen.reward_name(skill)))
		check_eq(run.hero.perk_level(skill), 1, "clicked the first skill")
		check(run.choices.is_empty())
		await tree.process_frame
	_key(scr, KEY_H)
	var army: HeroDialog = null
	for c in scr.get_children():
		if c is HeroDialog:
			army = c
	check(army != null, "H opens the army screen")
	if army != null:
		await tree.process_frame
		await tree.process_frame
		var first = run.hero.army[0]
		_click_control(army.slot_button(0))
		_click_control(army.slot_button(4))
		check(run.hero.army[0] == null and run.hero.army[4] == first, "moved slot 1 to slot 5 by clicking")
		check(run.events[-1]["type"] == "army", "army change emits an event (autosave)")
	scr.free()


func _pad(scr: Control, button: JoyButton) -> void:
	for pressed in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.button_index = button
		ev.pressed = pressed
		scr.get_viewport().push_input(ev, true)


func test_gamepad_a_presses_dialog_buttons() -> void:
	InputSetup.ensure()
	var scr := _screen()
	var tree := Engine.get_main_loop() as SceneTree
	var got := []
	var d := Dialog.open(scr, "Test", "Pick", ["First", "Second"])
	d.chosen.connect(func(i: int) -> void: got.append(i))
	await tree.process_frame
	await tree.process_frame
	_pad(scr, JOY_BUTTON_A)
	check_eq(got, [0], "A presses the focused (first) button")
	# Army screen: A selects a stack, B deselects, B again closes.
	var army := HeroDialog.open(scr, scr.run)
	await tree.process_frame
	await tree.process_frame
	_pad(scr, JOY_BUTTON_A)
	check_eq(army.selected, 0, "A selects slot 1")
	await tree.process_frame
	_pad(scr, JOY_BUTTON_B)
	check_eq(army.selected, -1, "B deselects")
	_pad(scr, JOY_BUTTON_B)
	check(army.is_queued_for_deletion(), "B closes")
	scr.free()


func test_artifact_swap_dialog() -> void:
	var scr := _screen()
	var run := scr.run
	var tree := Engine.get_main_loop() as SceneTree
	for i in Artifacts.slots():
		run.hero.artifacts.append("spyglass")
	var o := run.map.add_object("artifact", run.hero.pos, {"artifact": "crown_of_command"})
	run._visit(o)
	scr._process_events()
	var dlg: Dialog = null
	for c in scr.get_children():
		if c is Dialog:
			dlg = c
	check(dlg != null, "swap dialog shown")
	if dlg != null:
		await tree.process_frame
		await tree.process_frame
		var b: Button = null
		for n in dlg.find_children("*", "Button", true, false):
			if b == null and (n as Button).text.begins_with("Swap for Spyglass"):
				b = n
		check(b != null, "one button per carried artifact")
		_click_control(b)
		check(run.hero.artifacts.has("crown_of_command"), "swapped by clicking")
		check(run.can_act())
		await tree.process_frame
	scr.free()


func _level_up_dialog(scr: MapScreen) -> Dialog:
	for c in scr.get_children():
		if c is Dialog and not c.is_queued_for_deletion() and (c as Dialog).find_children("*", "Button", true, false).size() == 3:
			return c
	return null


## Regression: closing the quick-combat result dialog must show a level-up it caused
## (the closing dialog used to count as "still open", leaving the game stuck).
func test_level_up_after_quick_combat_dialog() -> void:
	var scr := _screen()
	var run := scr.run
	var tree := Engine.get_main_loop() as SceneTree
	var d := Dialog.open(scr, "Quick combat", "Victory!", ["OK"])
	d.chosen.connect(func(_i):
		run._gain_xp(1000)
		scr._process_events())
	await tree.process_frame
	await tree.process_frame
	_click_control(_find_button(d, "OK"))
	await tree.process_frame
	check(_level_up_dialog(scr) != null, "level-up dialog shown")
	scr.free()


func test_unresolved_choice_reopens() -> void:
	var scr := _screen()
	var run := scr.run
	var tree := Engine.get_main_loop() as SceneTree
	run._gain_xp(1000)  # no _process_events: the dialog was never opened
	await tree.process_frame
	await tree.process_frame
	check(_level_up_dialog(scr) != null, "safety net opens it")
	scr.free()


func test_back_off_button() -> void:
	var scr := _screen()
	var run := scr.run
	var tree := Engine.get_main_loop() as SceneTree
	var start := run.hero.pos
	var m := run.map.add_object("monster", start + Vector2i(2, 0), {"unit": "ogre", "count": 30})
	run.map.objects[m.id] = m
	run._start_encounter("monster", m)
	run.pending["from"] = start
	run.hero.pos = start + Vector2i(1, 0)
	scr._process_events()
	await tree.process_frame
	await tree.process_frame
	var dlg: Dialog = null
	for c in scr.get_children():
		if c is Dialog and not c.is_queued_for_deletion():
			dlg = c
	check(dlg != null, "encounter dialog")
	if dlg != null:
		var label_text := ""
		for l in dlg.find_children("*", "Label", true, false):
			label_text += (l as Label).text
		check(label_text.contains("Threat: "), "shows the threat")
		_click_control(_find_button(dlg, "Back off"))
		check(run.pending.is_empty(), "backed off")
		check_eq(run.hero.pos, start)
		await tree.process_frame
	scr.free()


func test_floor_is_shared_with_unexplored_tiles() -> void:
	var scr := _screen()
	var run := scr.run
	# The floor behind the UI is anchored on the map's world origin, so it lines up with the floor
	# showing through unexplored tiles, also after scrolling.
	check_eq(scr._floor.origin, scr._area.position + scr.view.position)
	scr._cam += Vector2(150, 90)
	scr._apply_camera()
	check_eq(scr._floor.origin, scr._area.position + scr.view.position)
	var hidden := Vector2i(-1, -1)
	for y in run.map.height:
		for x in run.map.width:
			if not run.map.is_explored(Vector2i(x, y)):
				hidden = Vector2i(x, y)
	check(hidden.x >= 0, "some tile is unexplored at the start")
	check_eq(scr.view._terr(run.map, hidden), MapView.FLOOR)
	check_eq(scr.view._terr(run.map, Vector2i(-1, 0)), MapView.FLOOR, "off the map: floor")
	check_eq(scr.view._terr(run.map, run.hero.pos), run.map.terrain_at(run.hero.pos))
	scr.free()


func test_threat_badge_on_monsters_only() -> void:
	var scr := _screen()
	var run := scr.run
	var mon: MapObject = null
	for id in run.map.objects:
		if run.map.objects[id].kind == "monster":
			mon = run.map.objects[id]
			break
	check(mon != null, "the map has monsters")
	run.map.explored[run.map.idx(mon.pos)] = 1
	scr._show_context(mon.pos)
	var rating: String = run.threat(mon.id)["rating"]
	check(scr._threat_badge.visible, "badge shown for a monster")
	check_eq(scr._threat_tag_label.text, rating)
	check(scr._hover_label.text.contains("your army"), "odds spelled out next to the badge")
	scr._show_context(run.hero.pos)
	check(not scr._threat_badge.visible, "no badge elsewhere")
	scr.free()


func test_pause_menu_opens_settings() -> void:
	var scr := _screen()
	scr._open_menu()
	var menus := scr.find_children("*", "Dialog", true, false)
	check_eq(menus.size(), 1, "pause menu open")
	(menus[0] as Dialog)._choose(1)
	check_eq(scr.find_children("*", "SettingsDialog", true, false).size(), 1, "Settings opens from the pause menu")
	check(scr._modal_open(), "and blocks map input")
	scr.free()


func test_top_bar_shows_daily_income() -> void:
	var scr := _screen()
	await (Engine.get_main_loop() as SceneTree).process_frame
	var d := scr._res_label.find_child("Delta_gold", true, false) as Label
	check(d != null, "gold income shown in the top bar")
	if d != null:
		check_eq(d.text, "+%d" % scr.run.daily_income()["gold"])
		check(d.tooltip_text.contains("Town: +"), "tooltip names the source: " + d.tooltip_text)
	scr.queue_free()


func test_guide_opens_from_pause_menu_and_f1() -> void:
	var scr := _screen()
	scr._open_menu()
	(scr.find_children("*", "Dialog", true, false)[0] as Dialog)._choose(2)
	var g := scr.find_children("*", "GuideDialog", true, false)
	check_eq(g.size(), 1, "Guide opens from the pause menu")
	check_eq((g[0] as GuideDialog).shown, MapScreen.GUIDE_MAP, "on the map section")
	check(scr._modal_open(), "and blocks map input")
	(g[0] as GuideDialog).close()
	await (Engine.get_main_loop() as SceneTree).process_frame
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_F1
	ev.pressed = true
	scr.get_viewport().push_input(ev, true)
	check_eq(scr.find_children("*", "GuideDialog", true, false).size(), 1, "F1 opens it too")
	scr.free()


func test_every_town_building_card_has_a_picture() -> void:
	var scr := _screen()
	var town := TownDialog.open(scr, scr.run)
	for id in Buildings.all_ids():
		if Buildings.upgrades(id) > 0:
			continue  # upgrades live on their dwelling's card
		var card := town._card(id)
		check(card.find_child("Picture", true, false) != null, "%s card shows a picture" % id)
		card.free()
	scr.free()


func test_mire_towns_get_their_own_building_pictures() -> void:
	for id in ["town_hall", "city_hall", "well", "citadel", "market"]:
		check_eq(TownDialog.building_picture(id, "mire"), "res://assets/objects/bld_%s_mire.png" % id)
		check_eq(TownDialog.building_picture(id, "bastion"), "res://assets/objects/bld_%s.png" % id, "bastion: shared")
	check_eq(TownDialog.building_picture("dwelling_1", "mire"), "", "dwellings show their creature instead")


func test_shop_tab_buys_and_refreshes_the_town_bar() -> void:
	var scr := _screen()
	var run := scr.run
	run.resources["gold"] = 20000
	run.resources["ore"] = 20
	var town := TownDialog.open(scr, run)
	var tree := Engine.get_main_loop() as SceneTree
	await tree.process_frame
	check(not town._btn_shop.visible, "no Shop tab before a shop is built")
	run.build("smithy")
	town._refresh()
	check(town._btn_shop.visible, "Shop tab once the Blacksmith stands")
	_click_control(town._btn_shop)
	await tree.process_frame
	await tree.process_frame
	var pages := town.find_children("*", "ShopPage", true, false)
	check_eq(pages.size(), 1, "shop page shown")
	var id: String = run.shop_artifacts()[0]
	var buy: Button = null
	for b: Button in pages[0].find_children("*", "Button", true, false):
		if b.get_meta("key", "") == "artifact:" + id:
			buy = b
	check(buy != null and not buy.disabled, "Buy button for this week's first artifact")
	_click_control(buy)
	check(run.hero.artifacts.has(id), "bought")
	check_eq(int(town._res_label.values["gold"]), int(run.resources["gold"]), "the town's bar follows")
	scr.free()


func test_recruit_tab_sends_by_caravan_when_the_hero_is_away() -> void:
	var scr := _screen()
	var run := scr.run
	run.resources["gold"] = 9000
	run.build("caravan")
	var t := run.town()
	for p in run.map.reachable_from(t.pos, true):
		if maxi(absi(p.x - t.pos.x), absi(p.y - t.pos.y)) >= 10 and run.map.object_at(p) == null and run.map.guard_of(p) < 0:
			run.hero.pos = p
			break
	var town := TownDialog.open(scr, run)
	var tree := Engine.get_main_loop() as SceneTree
	await tree.process_frame
	check(not town._btn_recruit.disabled, "Recruit tab open with a Caravan Post")
	check_eq(town._btn_recruit.text, "Recruit (caravan)")
	_click_control(town._btn_recruit)
	await tree.process_frame
	await tree.process_frame
	var rec: RecruitDialog = town.find_children("*", "RecruitDialog", true, false)[0]
	check(rec.find_child("CaravanNote", true, false) != null, "says it goes by caravan")
	rec._amounts["levy"] = 3
	rec._buy("levy")
	check_eq(run.caravans().size(), 1, "a caravan leaves")
	scr._refresh()
	check_eq(scr.view.caravan_pos.size(), 1, "and shows on the map")
	var archer := ""
	for u in run.recruit_pool(t.id):
		if u != "levy" and run.max_recruitable(t.id, u) > 0:
			archer = u
			break
	check(archer != "", "a second unit to buy")
	scr._process_events()
	var toasts := scr._toasts.get_children().filter(func(c): return not c.is_queued_for_deletion()).size()
	rec._amounts[archer] = 1
	rec._buy(archer)
	scr._process_events()
	check_eq(scr._toasts.get_children().filter(func(c): return not c.is_queued_for_deletion()).size(), toasts,
		"the second unit updates the caravan's message instead of adding one")
	check(scr._toasts.last().contains("3 Levies") and scr._toasts.last().contains(UnitDB.get_type(archer).name),
		"one message lists both: " + scr._toasts.last())
	scr.free()


func test_town_tabs_keep_one_window_size() -> void:
	var scr := _screen()
	var run := scr.run
	run.resources["gold"] = 20000
	run.resources["wood"] = 20
	run.resources["ore"] = 20
	run.build("market")
	run.town().data["built"].append("smithy")
	var town := TownDialog.open(scr, run)
	var tree := Engine.get_main_loop() as SceneTree
	var sizes := {}
	for t in ["build", "recruit", "market", "shop", "build"]:
		town._show_tab(t)
		for i in 3:
			await tree.process_frame
		var frame: Control = town.get_child(0)
		sizes[t] = town.find_children("*", "VBoxContainer", true, false)[0].size
	check_eq(sizes["recruit"], sizes["build"], "recruit = build")
	check_eq(sizes["market"], sizes["build"], "market = build")
	check_eq(sizes["shop"], sizes["build"], "shop = build")
	scr.free()


func test_path_dots_keep_their_colours_while_walking() -> void:
	var scr := _screen()
	var run := scr.run
	var dest := Vector2i(-1, -1)
	for p in run.map.reachable_from(run.hero.pos):
		var res := run.path_to(p)
		if not res.is_empty() and res["path"].size() >= 4 and res["costs"][-1] <= run.hero.move_points \
				and run.map.object_at(p) == null and run.map.guard_of(p) < 0:
			var clear := true
			for q in res["path"]:
				clear = clear and run.map.guard_of(q) < 0 and (q == run.hero.pos or run.map.object_at(q) == null)
			if clear:
				dest = p
				break
	check(dest.x >= 0, "a plain walk of 3+ steps exists")
	var mp := run.hero.move_points
	scr._click_tile(dest)
	check_eq(scr.view.path.size() >= 4, true, "planned")
	var pile_at: Vector2i = scr.view.path[2]
	var pile := run.map.add_object("resource", pile_at, {"res": "wood", "amount": 5})
	scr._click_tile(dest)  # go
	var tree := Engine.get_main_loop() as SceneTree
	await tree.process_frame
	check_eq(scr.view.path_mp, mp, "dots coloured by the move points at the start of the walk")
	check(run.map.object_at(pile_at) == null, "the logic has already picked up the wood")
	check(scr.view.ghosts.has(pile_at) and scr.view.ghosts[pile_at].id == pile.id,
		"but it is still drawn until the hero gets there")
	while scr._busy and MapView.pixel_to_tile(scr.view.hero_draw_pos) != pile_at:
		await tree.process_frame
	check(scr.view.ghosts.has(pile_at), "still there as the hero steps onto it")
	while scr._busy and scr.view.hero_draw_pos != MapView.tile_center(pile_at):
		await tree.process_frame
	await tree.process_frame
	check(not scr.view.ghosts.has(pile_at), "gone once the hero reaches it")
	while scr._busy:
		await tree.process_frame
	check_eq(scr.view.path_mp, -1, "back to normal once it stands")
	check(scr.view.ghosts.is_empty(), "nothing left over")
	check_eq(run.hero.pos, dest)
	scr.free()


func test_building_keeps_the_town_window_size() -> void:
	var scr := _screen()
	var run := scr.run
	run.resources["gold"] = 20000
	run.resources["wood"] = 20
	run.resources["ore"] = 20
	var town := TownDialog.open(scr, run)
	var tree := Engine.get_main_loop() as SceneTree
	for i in 3:
		await tree.process_frame
	var box: Control = town.find_children("*", "VBoxContainer", true, false)[0]
	var before := box.size
	town._build_building("market")  # as the Build button does
	for i in 3:
		await tree.process_frame
	check_eq(box.size, before, "buying a building doesn't grow the window")
	scr.free()


func test_wheel_zooms_around_the_mouse() -> void:
	var old := Settings.current
	Settings.current = Settings.new()  # path "": never written
	var scr := _screen()
	var tree := Engine.get_main_loop() as SceneTree
	await tree.process_frame
	var at := scr._free.get_center() + Vector2(60, 40)
	var world_before: Vector2 = scr.view.get_global_transform_with_canvas().affine_inverse() * at
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_WHEEL_UP
	ev.pressed = true
	ev.position = at
	scr._unhandled_input(ev)
	for i in 120:
		await tree.process_frame
		if scr.zoom == scr._zoom_target:
			break
	check(scr.zoom > 1.1, "zoomed in: %.2f" % scr.zoom)
	var world_after: Vector2 = scr.view.get_global_transform_with_canvas().affine_inverse() * at
	check(world_after.distance_to(world_before) < 3.0, "the point under the mouse stays put (%s -> %s)" % [world_before, world_after])
	check_eq(Settings.current.map_zoom, scr.zoom, "remembered")
	for i in 20:
		scr.zoom_by(1.0 / MapScreen.ZOOM_STEP, at)
	check(absf(scr._zoom_target - MapScreen.ZOOM_MIN) < 0.001, "zoom out stops at the minimum")
	check(absf(MapScreen.zoom_level(1.3) - pow(MapScreen.ZOOM_STEP, 2)) < 0.0001, "zoom goes by levels")
	scr.free()
	Settings.current = old


func test_day_ribbon_never_covers_the_resources() -> void:
	var scr := _screen()
	var run := scr.run
	for r in run.resources:
		run.resources[r] = 9999999
	scr._refresh()
	var tree := Engine.get_main_loop() as SceneTree
	for i in 3:
		await tree.process_frame
	var ribbon: Control = scr.get_node("Day")
	var bar: Control = scr._res_label
	var bar_end := bar.global_position.x + bar.get_combined_minimum_size().x
	check(ribbon.global_position.x >= bar_end, "ribbon (x %d) right of the amounts (end %d)" % [ribbon.global_position.x, bar_end])
	scr.free()


func test_triggers_zoom_and_scrolling_works_while_zooming() -> void:
	var old := Settings.current
	Settings.current = Settings.new()  # path "": never written
	var scr := _screen()
	var tree := Engine.get_main_loop() as SceneTree
	await tree.process_frame
	scr._cam = Vector2(scr.run.map.width, scr.run.map.height) * MapView.T / 2.0  # away from the clamped edges
	scr._apply_camera()
	var z0 := scr._zoom_target
	var pull := InputEventJoypadMotion.new()
	pull.axis = JOY_AXIS_TRIGGER_RIGHT
	pull.axis_value = 1.0
	scr._unhandled_input(pull)
	check(scr._zoom_target > z0, "RT zooms in")
	var rel := InputEventJoypadMotion.new()
	rel.axis = JOY_AXIS_TRIGGER_RIGHT
	rel.axis_value = 0.0
	scr._unhandled_input(rel)
	# Mid-zoom, a pan must move the view (it used to be undone by the zoom until it settled).
	scr._process(0.016)
	check(scr.zoom != scr._zoom_target, "still easing")
	# The zoom eases around its anchor and drifts the camera a little each frame: measure one frame's
	# drift without a pan, then check the pan on top of it.
	var c0 := scr._cam
	scr._process(0.016)
	var drift := scr._cam.x - c0.x
	var cam := scr._cam
	scr._pan(Vector2(-40, 0))
	scr._process(0.016)
	check(scr.zoom != scr._zoom_target, "still easing")
	check(scr._cam.x - cam.x - drift < -30.0, "the pan sticks while zooming (%s -> %s, drift %.1f)" % [cam, scr._cam, drift])
	var lt := InputEventJoypadMotion.new()
	lt.axis = JOY_AXIS_TRIGGER_LEFT
	lt.axis_value = 1.0
	var before := scr._zoom_target
	scr._unhandled_input(lt)
	check(scr._zoom_target < before, "LT zooms out")
	scr.free()
	Settings.current = old


func test_repeated_clicks_are_dropped() -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.position = Vector2(300, 200)
	ev.pressed = true
	var up := ev.duplicate()
	up.pressed = false
	check(not InputSetup.repeated_click(ev, 10000), "a click")
	check(not InputSetup.repeated_click(up, 10010), "its release")
	check(InputSetup.repeated_click(ev, 10030), "the same click 30 ms later: dropped")
	check(InputSetup.repeated_click(up, 10040), "and its release")
	check(not InputSetup.repeated_click(ev, 10200), "a click 170 ms later goes through")
	check(not InputSetup.repeated_click(up, 10210))
	check(InputSetup.repeated_click(ev, 10310), "a bounce 110 ms later: dropped")
	check(InputSetup.repeated_click(up, 10320))
	check(not InputSetup.repeated_click(ev, 10500), "a real double click (190 ms) goes through")
	check(not InputSetup.repeated_click(up, 10510))
	var far := ev.duplicate()
	far.position = Vector2(500, 200)
	check(not InputSetup.repeated_click(far, 10530), "a quick click elsewhere goes through")


func test_end_day_twice_at_once_ends_one_day() -> void:
	var scr := _screen()
	var day := scr.run.day
	scr._end_day()
	scr._end_day()
	check_eq(scr.run.day, day + 1, "one day")
	scr._last_end_day -= MapScreen.END_DAY_GAP_MS
	scr._end_day()
	check_eq(scr.run.day, day + 2, "later: the next one")
	scr.free()


## A new week opens the week card (the Warlord's words + the news) instead of a burst of toasts;
## it stays until closed, then the map takes input again.
func test_new_week_card() -> void:
	var scr := _screen()
	var tree := Engine.get_main_loop() as SceneTree
	while scr.run.day_of_week() != 7:
		scr.run.end_day()
	scr._process_events()
	scr._last_end_day -= MapScreen.END_DAY_GAP_MS
	var toasts_before := scr._toasts.get_child_count()
	scr._end_day()
	var card := scr.get_node_or_null("WeekCard") as WeekCard
	check(card != null, "the week card is open")
	if card == null:
		scr.free()
		return
	var speech := card.find_child("Speech", true, false) as Label
	var w := scr.run.warlord()
	check(speech != null and speech.text.contains(Warlords.speech(scr.run.week(), w["archetype"])), "the Warlord speaks")
	check(scr._messages.has(Warlords.taunt(scr.run.week(), w["name"])), "the taunt stays in the message log")
	check(scr._toasts.get_child_count() <= toasts_before + 1, "no burst of toasts (only the day line)")
	check(scr._modal_open(), "map input waits")
	await tree.process_frame
	await tree.process_frame
	_key(scr, KEY_ESCAPE)
	await tree.process_frame
	check(not scr._modal_open(), "closed")
	scr.free()


## The week that starts with the Warlord's march gets no card: the march dialog opens straight away.
func test_no_week_card_when_the_warlord_marches() -> void:
	var scr := _screen()
	scr.run.day_limit = 7  # the march comes on day 8, the first day of week 2
	while scr.run.day < 7:
		scr.run.end_day()
	scr._process_events()
	scr._last_end_day -= MapScreen.END_DAY_GAP_MS
	scr._end_day()
	check_eq(scr.run.pending.get("kind", ""), "warlord_march")
	check(scr.get_node_or_null("WeekCard") == null, "no week card")
	var dialog_open := false
	for c in scr.get_children():
		if c is Dialog and not c.is_queued_for_deletion():
			dialog_open = true
	check(dialog_open, "the march dialog is up")
	scr.free()
