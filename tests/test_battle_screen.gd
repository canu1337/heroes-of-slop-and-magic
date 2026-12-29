extends "res://tests/framework/test_case.gd"
## Drives the battle screen's input logic without rendering (both sides human, no AI awaits).


func _screen() -> BattleScreen:
	BattleScreen.request = {
		"armies": [[{"unit": "halberdier", "count": 10}], [{"unit": "levy", "count": 10}]],
		"heroes": [null, null], "seed": 1, "ai_sides": [],
	}
	var scr: BattleScreen = load("res://scenes/battle_screen.tscn").instantiate()
	(Engine.get_main_loop() as SceneTree).root.add_child(scr)
	scr.battle.obstacles.clear()
	scr._set_pad_mode(true)
	scr._clicks_from = 0  # skip the start-of-battle click grace (tested on its own)
	return scr


func test_pad_cursor_moves_straight_up_and_down() -> void:
	var scr := _screen()
	scr._move_cursor_to(Vector2i(5, 4))
	var x0 := BattleField.hex_center(scr.field.cursor).x
	for i in 4:
		scr._step_cursor(Vector2.UP)
	check_eq(scr.field.cursor.y, 0, "4 steps up")
	check(absf(BattleField.hex_center(scr.field.cursor).x - x0) < BattleField.R, "stays in column")
	for i in 20:
		scr._step_cursor(Vector2.DOWN)
	check_eq(scr.field.cursor.y, 8, "clamped at bottom")
	check(absf(BattleField.hex_center(scr.field.cursor).x - x0) < BattleField.R, "still in column")
	scr.free()


func test_pad_cursor_left_right() -> void:
	var scr := _screen()
	scr._move_cursor_to(Vector2i(5, 4))
	scr._step_cursor(Vector2.RIGHT)
	check_eq(scr.field.cursor, Vector2i(6, 4))
	scr._step_cursor(Vector2.LEFT)
	scr._step_cursor(Vector2.LEFT)
	check_eq(scr.field.cursor, Vector2i(4, 4))
	scr.free()


func test_attack_direction_selects_hex() -> void:
	var scr := _screen()
	var b := scr.battle
	var me := b.current
	var enemy: BattleStack = b.enemies_of(me)[0]
	enemy.pos = Vector2i(5, 4)
	me.pos = Vector2i(3, 4)
	scr._begin_player_turn()
	var right := scr._candidate_at(enemy.pos, Vector2.RIGHT)
	check_eq(right["type"], Battle.Act.MELEE)
	check_eq(right["dest"], Vector2i(6, 4), "attack from the right")
	var left := scr._candidate_at(enemy.pos, Vector2.LEFT)
	check_eq(left["dest"], Vector2i(4, 4), "attack from the left")
	var none := scr._candidate_at(enemy.pos, Vector2.ZERO)
	check_eq(none["dest"], Vector2i(4, 4), "no direction: closest hex")
	var mv := scr._candidate_at(Vector2i(3, 2), Vector2.ZERO)
	check_eq(mv["type"], Battle.Act.MOVE)
	check(scr._candidate_at(me.pos, Vector2.ZERO).is_empty(), "own hex: nothing")
	scr.free()


func test_target_cycling() -> void:
	var scr := _screen()
	var b := scr.battle
	b.current.pos = Vector2i(4, 4)
	b.enemies_of(b.current)[0].pos = Vector2i(5, 4)
	scr._begin_player_turn()
	scr._cycle_target(1)
	check_eq(scr.field.cursor, Vector2i(5, 4))
	check(not scr._candidate.is_empty(), "candidate set on target")
	scr.free()


## Real input path: push mouse events into the viewport like the OS would.
func _click(scr: BattleScreen, hex: Vector2i, offset := Vector2.ZERO) -> void:
	var pos := scr.field.get_global_transform_with_canvas() * (BattleField.hex_center(hex) + offset)
	var vp := scr.get_viewport()
	var mv := InputEventMouseMotion.new()
	mv.position = pos
	mv.global_position = pos
	mv.relative = Vector2(5, 5)
	vp.push_input(mv, true)
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = pos
	down.global_position = pos
	vp.push_input(down, true)
	var up := down.duplicate()
	up.pressed = false
	vp.push_input(up, true)


func test_mouse_click_moves_and_attacks() -> void:
	var scr := _screen()
	scr._set_pad_mode(false)
	var b := scr.battle
	var me := b.current
	var enemy: BattleStack = b.enemies_of(me)[0]
	me.pos = Vector2i(3, 4)
	enemy.pos = Vector2i(5, 4)
	scr.field.sync_tokens()
	scr._begin_player_turn()
	_click(scr, Vector2i(3, 2))
	check_eq(me.pos, Vector2i(3, 2), "click on empty hex moves")
	# Now it's the enemy's turn (human too): skip it.
	b.perform({"type": Battle.Act.DEFEND, "dest": b.current.pos})
	scr._busy = false
	scr._begin_player_turn()
	var before := enemy.count
	_click(scr, enemy.pos, Vector2(-BattleField.R * 0.6, 0))
	check(enemy.count < before, "click on enemy attacks")
	scr.free()


## The click that chose "Fight" on the map (or its bounce) must not order the first stack.
func test_clicks_right_after_the_battle_opens_are_ignored() -> void:
	var scr := _screen()
	scr._clicks_from = Time.get_ticks_msec() + BattleScreen.START_CLICK_GRACE_MS
	scr._set_pad_mode(false)
	var me := scr.battle.current
	me.pos = Vector2i(3, 4)
	scr.battle.enemies_of(me)[0].pos = Vector2i(9, 4)
	scr.field.sync_tokens()
	scr._begin_player_turn()
	_click(scr, Vector2i(3, 2))
	check_eq(me.pos, Vector2i(3, 4), "ignored during the grace")
	scr._clicks_from = 0
	_click(scr, Vector2i(3, 2))
	check_eq(me.pos, Vector2i(3, 2), "then clicks work")
	scr.free()


func _press_at(pos: Vector2) -> void:
	var vp := (Engine.get_main_loop() as SceneTree).root
	var mv := InputEventMouseMotion.new()
	mv.position = pos
	vp.push_input(mv, true)
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = pos
	vp.push_input(down, true)
	var up := down.duplicate()
	up.pressed = false
	vp.push_input(up, true)


func test_end_screen_click_anywhere_continues() -> void:
	for where in ["center", "corner"]:
		var scr := _screen()
		var got := []
		scr.finished.connect(func(r: Dictionary) -> void: got.append(r))
		scr._show_end()
		var size := (Engine.get_main_loop() as SceneTree).root.get_visible_rect().size
		_press_at(size * 0.5 if where == "center" else Vector2(20, 20))
		check_eq(got.size(), 1, "one click on the %s continues" % where)
		scr.free()


func _magic_screen() -> BattleScreen:
	BattleScreen.request = {
		"armies": [[{"unit": "halberdier", "count": 10}], [{"unit": "goblin", "count": 30}]],
		"heroes": [{"attack": 0, "defense": 0, "power": 2, "knowledge": 3, "spells": ["firebolt", "spirit_wolves"]}, null],
		"seed": 1, "ai_sides": [],
	}
	var scr: BattleScreen = load("res://scenes/battle_screen.tscn").instantiate()
	(Engine.get_main_loop() as SceneTree).root.add_child(scr)
	scr.speed_idx = 3  # instant playback
	scr.battle.obstacles.clear()
	scr._clicks_from = 0
	while scr.battle.current.side != 0:
		scr.battle.perform({"type": Battle.Act.DEFEND, "dest": scr.battle.current.pos})
	scr._begin_player_turn()
	return scr


func test_cast_firebolt_with_mouse() -> void:
	var scr := _magic_screen()
	var tree := Engine.get_main_loop() as SceneTree
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_B
	ev.pressed = true
	scr.get_viewport().push_input(ev, true)
	check(scr._spellbook.visible, "B opens the spellbook")
	await tree.process_frame
	await tree.process_frame
	var btn: Button = null
	for b in scr._spell_rows.find_children("*", "Button", true, false):
		if (b as Button).text.begins_with("Firebolt"):
			btn = b
	check(btn != null and not btn.disabled, "Firebolt castable")
	if btn == null:
		scr.free()
		return
	var pos := btn.get_global_transform_with_canvas() * (btn.size * 0.5)
	for pressed in [true, false]:
		var mb := InputEventMouseButton.new()
		mb.button_index = MOUSE_BUTTON_LEFT
		mb.pressed = pressed
		mb.position = pos
		mb.global_position = pos
		scr.get_viewport().push_input(mb, true)
	check(not scr._spellbook.visible and scr._spell_mode == "firebolt", "aiming")
	var gob: BattleStack = scr.battle.living(1)[0]
	var hp := gob.total_hp()
	var me := scr.battle.current
	_click(scr, gob.pos)
	await tree.process_frame
	check_eq(hp - gob.total_hp(), Spells.amount("firebolt", 2), "clicked target takes the damage")
	check_eq(scr.battle.mana[0], 30 - 5)
	check(scr.battle.current == me and scr._spell_mode == "", "still our turn, aiming over")
	scr.free()


func test_untargeted_spell_and_cancel() -> void:
	var scr := _magic_screen()
	var tree := Engine.get_main_loop() as SceneTree
	scr._on_spells()
	scr._pick_spell("firebolt")
	check_eq(scr._spell_mode, "firebolt")
	var esc := InputEventKey.new()
	esc.physical_keycode = KEY_ESCAPE
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	scr.get_viewport().push_input(esc, true)
	check_eq(scr._spell_mode, "", "Escape cancels aiming")
	check(not scr.field.reach.is_empty() and scr.field.spell_targets.is_empty(), "normal move range back")
	var n := scr.battle.stacks.size()
	scr._pick_spell("spirit_wolves")
	await tree.process_frame
	check_eq(scr.battle.stacks.size(), n + 1, "summoned at once (no target)")
	check(scr.field.tokens.has(n), "token created for the summon")
	scr.free()


func _trigger(scr: Control, v: float, axis := JOY_AXIS_TRIGGER_LEFT) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.axis = axis
	ev.axis_value = v
	scr.get_viewport().push_input(ev, true)


## Regression: an analog trigger sends a stream of motion events; the spellbook must toggle once
## per pull, not on every event (it used to blink open/closed while half-held).
func test_left_trigger_toggles_spellbook_once_per_pull() -> void:
	var scr := _magic_screen()
	for v in [0.2, 0.45, 0.65, 0.7, 0.62, 0.8, 0.5, 0.75, 1.0, 0.9]:
		_trigger(scr, v)
	check(scr._spellbook.visible, "open after one jittery pull")
	for v in [0.6, 0.4, 0.2, 0.0]:
		_trigger(scr, v)
	check(scr._spellbook.visible, "releasing doesn't close it")
	for v in [0.3, 0.7, 0.9]:
		_trigger(scr, v)
	check(not scr._spellbook.visible, "second pull closes it")
	for v in [0.1, 0.0]:
		_trigger(scr, v)
	scr.free()


## Pads had no way to retreat: RT arms it (the button asks to confirm), a second pull retreats.
func test_right_trigger_retreats_after_confirm() -> void:
	var scr := _magic_screen()
	await (Engine.get_main_loop() as SceneTree).process_frame
	check(scr.battle.can_retreat(scr.battle.current.side), "the hero's side may retreat")
	for v in [0.4, 0.8, 1.0, 0.2, 0.0]:
		_trigger(scr, v, JOY_AXIS_TRIGGER_RIGHT)
	check(scr._retreat_armed > 0.0, "first pull asks to confirm")
	check_eq(scr._btn_retreat.text, "Confirm retreat?  [RT]")
	for v in [0.9, 0.1]:
		_trigger(scr, v, JOY_AXIS_TRIGGER_RIGHT)
	check(scr.battle.is_over(), "second pull retreats")
	scr.free()


func test_action_buttons_follow_the_device() -> void:
	var scr := _screen()
	InputHints.set_pad(true)
	check_eq(scr._btn_wait.text, "Wait  [Y]")
	check_eq(scr._btn_retreat.text, "Retreat  [RT]")
	var tree := Engine.get_main_loop() as SceneTree
	for i in 3:
		await tree.process_frame
	check(scr._actions.position.x + scr._actions.size.x <= scr.size.x + 0.5, "longer pad hints still fit on screen")
	InputHints.set_pad(false)
	check_eq(scr._btn_wait.text, "Wait  [W]")
	check_eq(scr._btn_speed.text, "Speed 1x  [S]")
	scr._on_speed()
	check(scr._btn_speed.text.ends_with("  [S]") and not scr._btn_speed.text.begins_with("Speed 1x"), "relabel keeps the glyph")
	scr.free()


func _key(scr: Control, code: Key) -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = code
		ev.keycode = code
		ev.pressed = pressed
		scr.get_viewport().push_input(ev, true)


func test_battle_log_opens_with_every_line() -> void:
	var scr := _screen()
	var tree := Engine.get_main_loop() as SceneTree
	for i in 30:
		scr._log("line %d" % i)
	_key(scr, KEY_L)
	await tree.process_frame
	check(scr._log_view != null and scr._log_view.visible, "L opens the log")
	check_eq(scr._log_rows.get_child_count(), scr._log_lines.size(), "every line, not only the last two")
	check(scr._log_lines.size() > 30, "battle start + the 30 lines")
	_key(scr, KEY_ESCAPE)
	await tree.process_frame
	check(not scr._log_view.visible, "Esc closes it")
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_RIGHT_STICK
	pad.pressed = true
	scr.get_viewport().push_input(pad, true)
	await tree.process_frame
	check(scr._log_view.visible, "R3 opens it on a pad")
	scr.free()


func test_hovering_an_enemy_shows_its_reach() -> void:
	var scr := _magic_screen()
	var gob: BattleStack = null
	for s in scr.battle.stacks:
		if s.side == 1:
			gob = s
	scr.field.cursor = gob.pos
	scr._update_candidate()
	check(scr.field.other_enemy, "enemy tint")
	check_eq(scr.field.other_reach.size(), scr.battle.reachable(gob).size(), "its walk range")
	check(not scr.field.other_strike.is_empty(), "and the ring it can strike")
	for p in scr.field.other_strike:
		check(not scr.field.other_reach.has(p), "ring is outside the walk range")
	scr.field.cursor = scr.battle.current.pos
	scr._update_candidate()
	check(scr.field.other_reach.is_empty(), "the acting stack shows no extra range")
	scr.free()


func test_quick_cast_from_hero_card() -> void:
	var old := Settings.current
	Settings.current = Settings.new()
	var scr := _magic_screen()
	await (Engine.get_main_loop() as SceneTree).process_frame
	scr._refresh_side_panels()
	scr._refresh_hud()  # as _advance does when the player's turn starts
	var card := scr._hero_cards[0]
	check_eq(card.quick_buttons.keys(), ["firebolt", "spirit_wolves"], "the hero's spells, book order")
	var fb: Button = card.quick_buttons["firebolt"]
	check(not fb.disabled, "castable on our turn")
	fb.pressed.emit()
	check_eq(scr._spell_mode, "firebolt", "aiming like from the spellbook")
	var gob: BattleStack = null
	for s in scr.battle.stacks:
		if s.side == 1:
			gob = s
	scr._do({"type": Battle.Act.CAST, "spell": "firebolt", "dest": gob.pos, "target": gob.id})
	check_eq(Settings.current.recent_spells, ["firebolt"], "the cast is remembered")
	scr.free()
	Settings.current = old


func test_end_screen_lists_losses_one_unit_per_row() -> void:
	var scr := _magic_screen()
	var gob: BattleStack = null
	for s in scr.battle.stacks:
		if s.side == 1:
			gob = s
	gob.count -= 3
	scr._show_end()
	var cols := scr._end_losses.get_children()
	check_eq(cols.size(), 2, "a column per side")
	check_eq(cols[1].get_child_count(), 2, "header + one row for the stack that lost creatures")
	var row: HBoxContainer = cols[1].get_child(1)
	check_eq((row.get_child(1) as Label).text, "-3")
	check_eq((cols[0].get_child(1) as Label).text, "nothing")
	scr.free()


func test_a_buff_names_itself_once() -> void:
	var scr := _magic_screen()
	scr.speed_idx = 0  # normal playback: floating texts are shown
	var me := scr.battle.current
	scr._play_event({"type": "cast", "side": 0, "spell": "bless", "target": me.pos, "mana": 10})
	scr._play_event({"type": "buff", "stack": me.id, "spell": "bless", "rounds": 2})
	var named := scr.field.find_children("*", "Label", true, false).filter(func(l): return l.text == "Bless")
	check_eq(named.size(), 1, "one \"Bless\" over the stack, not a second one from the cast")
	scr.free()


## The boss card's HP bar follows the playback: not ahead of it (the logic already took the whole
## action) and not stuck until the next refresh.
func test_boss_hp_bar_follows_the_playback() -> void:
	BattleScreen.request = {
		"armies": [[{"unit": "halberdier", "count": 10}], [{"unit": "levy", "count": 10}]],
		"heroes": [null, {"attack": 0, "defense": 0, "power": 2, "knowledge": 0, "spells": [],
			"boss": {"archetype": "tyrant", "name": "Test Lord", "hp": 300, "dmg_min": 10, "dmg_max": 12,
				"value": 5000, "power": 4, "walls": false}}],
		"seed": 1, "ai_sides": [],
	}
	var scr: BattleScreen = load("res://scenes/battle_screen.tscn").instantiate()
	(Engine.get_main_loop() as SceneTree).root.add_child(scr)
	var b := scr.battle
	check(b.boss != null, "a boss battle")
	check_eq(int(scr._boss_hp.value), 300)
	var n := b.events.size()
	b._strike(b.stacks[0], b.boss, false, false)  # the logic takes the hit at once
	b._strike(b.stacks[0], b.boss, false, false)
	var hits := b.events.slice(n).filter(func(e: Dictionary) -> bool: return e["type"] == "attack")
	scr._refresh_side_panels()  # e.g. a cast refreshes the panels mid-playback
	check_eq(int(scr._boss_hp.value), 300, "not ahead of the playback")
	scr._boss_hp_event(hits[0])
	check_eq(int(scr._boss_hp.value), 300 - int(hits[0]["damage"]), "the first hit lands on the bar")
	scr._boss_hp_event(hits[1])
	check_eq(int(scr._boss_hp.value), b.boss.total_hp(), "then the second: caught up with the logic")
	scr.free()
