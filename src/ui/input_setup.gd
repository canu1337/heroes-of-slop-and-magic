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
	_add("battle_retreat", [KEY_R], [])
	_add("battle_log", [KEY_L], [JOY_BUTTON_RIGHT_STICK])
	_add("guide", [KEY_F1], [])  # the Guide (map, battle, War Council); pads use the pause menu / hub button
	_add("map_end_day", [KEY_E], [JOY_BUTTON_Y])
	_add("map_town", [KEY_T], [JOY_BUTTON_X])
	_add("map_center", [KEY_C], [JOY_BUTTON_BACK])
	_add("map_go", [KEY_SPACE], [])
	_add("map_menu", [KEY_ESCAPE], [JOY_BUTTON_START])
	_add("map_hero", [KEY_H], [JOY_BUTTON_LEFT_SHOULDER])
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


## Repeated clicks: a second press of the same mouse button at the same spot within REPEAT_MS is
## dropped (and its release), so one click can't buy twice or end two days. Faster than any
## deliberate double click (nothing in the game uses double clicks); it catches switch bounce and
## doubled events from the system. The user's mouse sends repeats up to ~67 ms apart (logs, 2026-12-29).
const REPEAT_MS := 120
static var _last_press := {}   # button index -> [msec, position]
static var _drop_release := {} # button index -> true


## True if `event` is such a repeat (the caller drops it). `now` in msec (tests pass their own).
static func repeated_click(event: InputEvent, now := -1) -> bool:
	if not (event is InputEventMouseButton):
		return false
	var mb := event as InputEventMouseButton
	if mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN \
			or mb.button_index == MOUSE_BUTTON_WHEEL_LEFT or mb.button_index == MOUSE_BUTTON_WHEEL_RIGHT:
		return false
	if now < 0:
		now = Time.get_ticks_msec()
	if not mb.pressed:
		return _drop_release.erase(mb.button_index)
	var last: Array = _last_press.get(mb.button_index, [-100000, Vector2.ZERO])
	_last_press[mb.button_index] = [now, mb.position]
	if now - int(last[0]) < REPEAT_MS and mb.position.distance_to(last[1]) < 8.0:
		_drop_release[mb.button_index] = true
		print("input: dropped a repeated click (%d ms after the last one)" % (now - int(last[0])))
		return true
	return false


## Analog triggers as buttons. Not in the InputMap: every motion event past the dead zone counts
## as a new "press" there, so a half-held trigger toggled things on and off. Feed every
## InputEventJoypadMotion here; it returns true once per pull (press at 0.6, release below 0.3).
const TRIGGER_PRESS := 0.6
const TRIGGER_RELEASE := 0.3
static var _trigger_down := {}


static func trigger_pulled(event: InputEvent, axis: JoyAxis) -> bool:
	if not (event is InputEventJoypadMotion) or (event as InputEventJoypadMotion).axis != axis:
		return false
	var v := (event as InputEventJoypadMotion).axis_value
	var key := [event.device, axis]
	if _trigger_down.get(key, false):
		if v < TRIGGER_RELEASE:
			_trigger_down[key] = false
		return false
	if v >= TRIGGER_PRESS:
		_trigger_down[key] = true
		return true
	return false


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
