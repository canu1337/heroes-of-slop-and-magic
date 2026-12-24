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
