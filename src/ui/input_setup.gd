class_name InputSetup
extends RefCounted
## Registers game input actions in code (keeps project.godot free of serialized events).
## Gamepad layout follows the Xbox / Steam Deck convention.

static var _done := false


static func ensure() -> void:
	if _done:
		return
	_done = true
	_add("battle_wait", [KEY_W], [JOY_BUTTON_Y])
	_add("battle_defend", [KEY_D], [JOY_BUTTON_X])
	_add("battle_auto", [KEY_A], [JOY_BUTTON_START])
	_add("battle_speed", [KEY_S], [JOY_BUTTON_BACK])
	_add("battle_spells", [KEY_B], [])
	_add_axis("battle_spells", JOY_AXIS_TRIGGER_LEFT)
	_add("battle_retreat", [KEY_R], [])
	_add("map_end_day", [KEY_E], [JOY_BUTTON_Y])
	_add("map_town", [KEY_T], [JOY_BUTTON_X])
	_add("map_center", [KEY_C], [JOY_BUTTON_BACK])
	_add("map_go", [KEY_SPACE], [])
	_add("map_menu", [KEY_ESCAPE], [JOY_BUTTON_START])
	_add("map_army", [KEY_H], [JOY_BUTTON_LEFT_SHOULDER])
	_add("pad_confirm", [], [JOY_BUTTON_A])
	_add("pad_cancel", [], [JOY_BUTTON_B])
	_add("pad_next_target", [], [JOY_BUTTON_RIGHT_SHOULDER])
	_add("pad_prev_target", [], [JOY_BUTTON_LEFT_SHOULDER])
	_add("pad_up", [], [JOY_BUTTON_DPAD_UP])
	_add("pad_down", [], [JOY_BUTTON_DPAD_DOWN])
	_add("pad_left", [], [JOY_BUTTON_DPAD_LEFT])
	_add("pad_right", [], [JOY_BUTTON_DPAD_RIGHT])
	# Godot's default ui_accept / ui_cancel have no gamepad buttons: without these, A did
	# nothing on focused dialog buttons.
	_add("ui_accept", [], [JOY_BUTTON_A])
	_add("ui_cancel", [], [JOY_BUTTON_B])


static func _add_axis(action: String, axis: JoyAxis) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var e := InputEventJoypadMotion.new()
	e.axis = axis
	e.axis_value = 1.0
	InputMap.action_add_event(action, e)


static func _add(action: String, keys: Array, buttons: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for k in keys:
		var e := InputEventKey.new()
		e.physical_keycode = k
		InputMap.action_add_event(action, e)
	for b in buttons:
		var e := InputEventJoypadButton.new()
		e.button_index = b
		InputMap.action_add_event(action, e)
