class_name StatBar
extends ProgressBar
## A cardboard bar (movement, mana, XP, HP) with its value written on it.
##   var b := StatBar.new("move"); b.set_values(1200, 1500)   -> "1200 / 1500"

var _label: Label


func _init(kind := "mana", height := 18.0) -> void:
	show_percentage = false
	custom_minimum_size = Vector2(60, height)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mouse_filter = Control.MOUSE_FILTER_PASS
	add_theme_stylebox_override("fill", UiTheme.box("bar_" + kind, 7, UiTheme.PAD, Vector4.ZERO))
	_label = Label.new()
	_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override("font_size", int(height * 0.72))
	_label.add_theme_color_override("font_color", Palette.CREAM)
	_label.add_theme_color_override("font_outline_color", Color(0.15, 0.1, 0.05, 0.85))
	_label.add_theme_constant_override("outline_size", 4)
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_label)


func set_values(v: float, mx: float, text := "") -> void:
	max_value = maxf(1.0, mx)
	value = clampf(v, 0.0, max_value)
	_label.text = text if text != "" else "%d / %d" % [int(v), int(mx)]


func text() -> String:
	return _label.text
