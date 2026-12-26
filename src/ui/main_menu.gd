class_name MainMenu
extends Control
## Home screen: full-screen key art (assets/ui/menu_art.jpg: toy knights vs swamp monsters on the
## bedroom floor), the title on a ribbon, and Play / Settings / Exit. Play resumes a saved run when
## there is one (the button says so), else opens the War Council. Gamepad: focus starts on Play.

signal play
signal quit

var btn_play: Button
var btn_settings: Button
var btn_exit: Button
var _resume_label: Label


func _ready() -> void:
	var art := TextureRect.new()
	art.texture = load("res://assets/ui/menu_art.jpg")
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.set_anchors_preset(Control.PRESET_FULL_RECT)
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(art)
	# Darken the top (title) and the bottom (buttons) a little so they read on any part of the picture.
	for top in [true, false]:
		var g := Gradient.new()
		g.set_color(0, Color(0.05, 0.03, 0.02, 0.55))
		g.set_color(1, Color(0.05, 0.03, 0.02, 0.0))
		var gt := GradientTexture2D.new()
		gt.gradient = g
		gt.fill_from = Vector2(0.5, 0.0 if top else 1.0)
		gt.fill_to = Vector2(0.5, 1.0 if top else 0.0)
		var shade := TextureRect.new()
		shade.texture = gt
		shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		shade.stretch_mode = TextureRect.STRETCH_SCALE
		shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		shade.anchor_right = 1.0
		shade.anchor_top = 0.0 if top else 0.72
		shade.anchor_bottom = 0.3 if top else 1.0
		add_child(shade)

	var title_box := CenterContainer.new()
	title_box.anchor_right = 1.0
	title_box.offset_top = 34
	title_box.offset_bottom = 140
	title_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rib := UiKit.panel("RibbonNavy")
	rib.add_theme_stylebox_override("panel", UiTheme.box("ribbon_navy", 8, UiTheme.PAD, Vector4(40, 14, 40, 18)))
	var title := UiKit.label("Heroes of Slop and Magic", 50)
	title.theme_type_variation = "Header"
	title.add_theme_font_override("font", UiTheme.font(700))
	title.add_theme_color_override("font_outline_color", Color(0.06, 0.08, 0.18))
	title.add_theme_constant_override("outline_size", 6)
	title.name = "Title"
	rib.add_child(title)
	title_box.add_child(rib)
	add_child(title_box)

	var col := VBoxContainer.new()
	col.name = "Buttons"
	col.add_theme_constant_override("separation", 10)
	col.anchor_left = 0.5
	col.anchor_right = 0.5
	col.anchor_top = 1.0
	col.anchor_bottom = 1.0
	col.offset_left = -130
	col.offset_right = 130
	col.offset_top = -260
	col.offset_bottom = -44
	col.grow_vertical = Control.GROW_DIRECTION_BEGIN
	btn_play = UiKit.button("Play", func() -> void: play.emit(), 260)
	btn_play.theme_type_variation = "RedButton"
	col.add_child(btn_play)
	_resume_label = UiKit.label("", 14, Palette.CREAM)
	_resume_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_resume_label.add_theme_color_override("font_outline_color", Color(0.05, 0.03, 0.02))
	_resume_label.add_theme_constant_override("outline_size", 4)
	col.add_child(_resume_label)
	btn_settings = UiKit.button("Settings", _open_settings, 260)
	col.add_child(btn_settings)
	btn_exit = UiKit.button("Exit", func() -> void: quit.emit(), 260)
	col.add_child(btn_exit)
	add_child(col)
	var ver := UiKit.label("v" + str(ProjectSettings.get_setting("application/config/version", "")), 13, Palette.CREAM)
	ver.name = "Version"
	ver.add_theme_color_override("font_outline_color", Color(0.05, 0.03, 0.02))
	ver.add_theme_constant_override("outline_size", 4)
	ver.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	ver.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	ver.grow_vertical = Control.GROW_DIRECTION_BEGIN
	ver.offset_right = -14
	ver.offset_bottom = -10
	add_child(ver)
	if OS.has_feature("web"):
		btn_exit.visible = false  # a browser tab can't quit itself
	for b in [btn_play, btn_settings, btn_exit]:
		b.custom_minimum_size.y = 50
		b.add_theme_font_size_override("font_size", 22)
		b.focus_neighbor_left = b.get_path()
		b.focus_neighbor_right = b.get_path()


## `resume`: "" (no saved run) or a short description of the saved run ("Day 5, week 1").
func setup(resume: String) -> void:
	btn_play.text = "Continue" if resume != "" else "Play"
	_resume_label.text = ("Resume your run: " + resume) if resume != "" else ""
	_resume_label.visible = resume != ""
	UiKit.focus_later(btn_play)


func _open_settings() -> void:
	var d := SettingsDialog.open(self)
	d.closed.connect(func() -> void: UiKit.focus_later(btn_settings))
