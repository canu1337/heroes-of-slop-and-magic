extends "res://tests/framework/test_case.gd"
## Button hints follow the device in use: keyboard glyphs after keys / mouse, pad glyphs after a pad.


func _push(ev: InputEvent) -> void:
	(Engine.get_main_loop() as SceneTree).root.push_input(ev, true)


func test_glyphs_come_from_the_input_map() -> void:
	InputSetup.ensure()
	check_eq(InputHints.of("map_end_day"), ["E", "Y"])
	check_eq(InputHints.of("map_hero"), ["H", "LB"])
	check_eq(InputHints.of("map_menu"), ["Esc", "Menu"])
	check_eq(InputHints.of("battle_retreat", "RT"), ["R", "RT"])
	check_eq(InputHints.of("no_such_action"), ["", ""])


func test_bound_controls_switch_with_real_input() -> void:
	InputSetup.ensure()
	var tree := Engine.get_main_loop() as SceneTree
	InputHints.set_pad(false)
	InputHints.ensure()
	await tree.process_frame  # the tracker joins the root deferred
	var b := Button.new()
	tree.root.add_child(b)
	InputHints.bind(b, "End day", InputHints.of("map_end_day"))
	InputHints.bind_tooltip(b, "Ends the day", ["E", ""])
	var l := Label.new()
	tree.root.add_child(l)
	InputHints.bind_either(l, "Q / E to switch", "LB / RB to switch")
	check_eq(b.text, "End day  [E]")
	check_eq(l.text, "Q / E to switch")
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_A
	pad.pressed = true
	_push(pad)
	check(InputHints.pad, "a pad button switches to pad hints")
	check_eq(b.text, "End day  [Y]")
	check_eq(b.tooltip_text, "Ends the day", "no pad binding: label only")
	check_eq(l.text, "LB / RB to switch")
	var drift := InputEventJoypadMotion.new()
	drift.axis = JOY_AXIS_LEFT_X
	drift.axis_value = 0.1
	var mouse := InputEventMouseMotion.new()
	mouse.relative = Vector2(1, 0)
	_push(mouse)
	check(InputHints.pad, "a tiny mouse jiggle keeps pad hints")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_W
	key.pressed = true
	_push(key)
	check(not InputHints.pad, "a key press switches back")
	check_eq(b.text, "End day  [E]")
	_push(drift)
	check(not InputHints.pad, "stick drift inside the dead zone doesn't switch")
	InputHints.relabel(b, "Finish day")
	check_eq(b.text, "Finish day  [E]")
	b.free()
	l.free()
