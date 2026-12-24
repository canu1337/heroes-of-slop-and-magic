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
