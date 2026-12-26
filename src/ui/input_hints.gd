class_name InputHints
extends Node
## Which device the player is using right now (keyboard + mouse, or a gamepad) and the button hints
## for it: "End day  [E]" with the keyboard, "End day  [Y]" with a pad, never both.
## One instance lives on the root (ensure()); it watches every input event without consuming it.
## Controls registered with bind() / bind_tooltip() relabel themselves when the device changes.
##
##   InputHints.bind(btn, "End day", InputHints.of("map_end_day"))   # glyphs from the InputMap
##   InputHints.bind(btn, "Spells", ["B", "LT"])                      # keys handled in code
##   InputHints.relabel(btn, "Confirm retreat?")                     # new label, same glyphs

signal changed(pad: bool)

const GROUP := "input_hints"
const MOTION_DEADZONE := 0.5   # stick / trigger travel that counts as using the pad
const MOUSE_TRAVEL := 4.0      # px of mouse motion that counts as using the mouse

static var pad := false
static var _inst: InputHints

const PAD_NAMES := {
	JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y",
	JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB",
	JOY_BUTTON_BACK: "View", JOY_BUTTON_START: "Menu",
	JOY_BUTTON_DPAD_UP: "D-pad", JOY_BUTTON_DPAD_DOWN: "D-pad", JOY_BUTTON_DPAD_LEFT: "D-pad",
	JOY_BUTTON_DPAD_RIGHT: "D-pad", JOY_BUTTON_LEFT_STICK: "L3", JOY_BUTTON_RIGHT_STICK: "R3",
}
const KEY_NAMES := {"Escape": "Esc", "Space": "Space"}


## The tracker on the root, created on first use.
static func ensure() -> InputHints:
	if _inst == null or not is_instance_valid(_inst):
		_inst = InputHints.new()
		_inst.name = "InputHints"
		(Engine.get_main_loop() as SceneTree).root.add_child.call_deferred(_inst)
	return _inst


## Switches the hints (also called by screens that detect the device themselves).
static func set_pad(on: bool) -> void:
	if pad == on:
		return
	pad = on
	var tree := Engine.get_main_loop() as SceneTree
	for n in tree.get_nodes_in_group(GROUP):
		_refresh(n)
	if _inst != null and is_instance_valid(_inst):
		_inst.changed.emit(on)


func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton and event.pressed:
		set_pad(true)
	elif event is InputEventJoypadMotion and absf(event.axis_value) > MOTION_DEADZONE:
		set_pad(true)
	elif event is InputEventKey and event.pressed:
		set_pad(false)
	elif event is InputEventMouseButton and event.pressed:
		set_pad(false)
	elif event is InputEventMouseMotion and event.relative.length() > MOUSE_TRAVEL:
		set_pad(false)


## [keyboard glyph, pad glyph] of an InputMap action ("" where it has none).
static func of(action: String, pad_override := "") -> Array:
	var key := ""
	var btn := ""
	if InputMap.has_action(action):
		for e in InputMap.action_get_events(action):
			if e is InputEventKey and key == "":
				var code := (e as InputEventKey).physical_keycode
				# Bindings are physical (key positions): name the key as the user's layout labels it
				# (W's position is Z on AZERTY). Headless has no layout: US names.
				var s := ""
				if DisplayServer.get_name() != "headless" and not OS.has_feature("web"):  # (unsupported there)
					s = OS.get_keycode_string(DisplayServer.keyboard_get_keycode_from_physical(code))
				if s == "":
					s = OS.get_keycode_string(code)
				key = KEY_NAMES.get(s, s)
			elif e is InputEventJoypadButton and btn == "":
				btn = PAD_NAMES.get((e as InputEventJoypadButton).button_index, "")
	return [key, pad_override if pad_override != "" else btn]


## The glyph for the current device ("" if this device has no binding).
static func glyph(glyphs: Array) -> String:
	return str(glyphs[1] if pad else glyphs[0])


## "Label  [glyph]", or just the label if the current device has no binding.
static func text(label: String, glyphs: Array) -> String:
	var g := glyph(glyphs)
	return label if g == "" else "%s  [%s]" % [label, g]


## Button / Label text that follows the device.
static func bind(c: Control, label: String, glyphs: Array) -> void:
	ensure()
	c.set_meta("hint", {"label": label, "glyphs": glyphs, "tooltip": false})
	c.add_to_group(GROUP)
	_refresh(c)


## Tooltip that follows the device.
static func bind_tooltip(c: Control, label: String, glyphs: Array) -> void:
	ensure()
	c.set_meta("hint_tip", {"label": label, "glyphs": glyphs})
	c.add_to_group(GROUP)
	_refresh(c)


## A bound control's new label (keeps its glyphs).
static func relabel(c: Control, label: String) -> void:
	var h: Dictionary = c.get_meta("hint")
	h["label"] = label
	_refresh(c)


## Plain text that is only one device's hint ("LB / RB to switch" vs "Q / E to switch").
static func bind_either(c: Control, key_text: String, pad_text: String) -> void:
	ensure()
	c.set_meta("hint", {"label": "", "either": [key_text, pad_text]})
	c.add_to_group(GROUP)
	_refresh(c)


static func _refresh(n: Node) -> void:
	if n.has_meta("hint"):
		var h: Dictionary = n.get_meta("hint")
		var t: String = str(h["either"][1 if pad else 0]) if h.has("either") else text(h["label"], h["glyphs"])
		n.set("text", t)
	if n.has_meta("hint_tip"):
		var h: Dictionary = n.get_meta("hint_tip")
		(n as Control).tooltip_text = text(h["label"], h["glyphs"])
