class_name Dialog
extends Control
## Modal message with buttons. Emits `chosen(index)` and frees itself.
## Gamepad: buttons are focusable (d-pad + A via the built-in ui_* actions).

signal chosen(index: int)

var _first: Button


static func open(parent: Node, title: String, text: String, options: Array) -> Dialog:
	var d := Dialog.new()
	d._build(title, text, options)
	parent.add_child(d)
	d._first.grab_focus.call_deferred()
	return d


func _build(title: String, text: String, options: Array) -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var p := UiKit.panel()
	p.custom_minimum_size = Vector2(460, 0)
	center.add_child(p)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	p.add_child(box)
	var t := UiKit.label(title, 22, Palette.ATTACK_FROM)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t)
	var body := UiKit.label(text, 16)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.custom_minimum_size = Vector2(440, 0)
	box.add_child(body)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	box.add_child(row)
	for i in options.size():
		var b := UiKit.button(options[i], _choose.bind(i), 140)
		row.add_child(b)
		if i == 0:
			_first = b


func _choose(i: int) -> void:
	chosen.emit(i)
	queue_free()
