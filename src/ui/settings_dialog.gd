class_name SettingsDialog
extends Control
## Settings: music and sound volume, fullscreen, battle speed. Changes apply at once (a sound plays
## when the sound volume moves) and are saved when the dialog closes. Esc / B / ✕ close it.
## Opened from the War Council and the map's pause menu.

signal closed

const SPEED_NAMES := ["1x", "2x", "4x", "Instant"]

var settings: Settings
var music_slider: HSlider
var sfx_slider: HSlider
var mode_buttons: Array[Button] = []   ## [Windowed, Fullscreen]
var speed_buttons: Array[Button] = []


static func open(parent: Node, p_settings: Settings = null) -> SettingsDialog:
	var d := SettingsDialog.new()
	d.settings = p_settings if p_settings != null else Settings.current
	d.add_to_group("modal")
	d._build()
	parent.add_child(d)
	UiKit.focus_later(d.music_slider)
	return d


func _build() -> void:
	var box := UiKit.dialog_frame(self, "Settings", 520, close)
	box.add_theme_constant_override("separation", 14)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 14)
	box.add_child(grid)
	music_slider = _volume_row(grid, "Music", settings.music, func(v: float) -> void:
		settings.music = v
		settings.apply(null))
	sfx_slider = _volume_row(grid, "Sounds", settings.sfx, func(v: float) -> void:
		settings.sfx = v
		settings.apply(null))
	sfx_slider.drag_ended.connect(func(_changed: bool) -> void: Audio.play("buy"))  # hear the new level

	grid.add_child(_row_label("Display"))
	var modes := HBoxContainer.new()
	modes.add_theme_constant_override("separation", 6)
	var mgroup := ButtonGroup.new()
	for i in 2:
		var b := UiKit.button(["Windowed", "Fullscreen"][i], _set_fullscreen.bind(i == 1), 110)
		b.toggle_mode = true
		b.button_group = mgroup
		b.button_pressed = (i == 1) == settings.fullscreen
		modes.add_child(b)
		mode_buttons.append(b)
	_style_choices()
	grid.add_child(modes)
	grid.add_child(Control.new())

	grid.add_child(_row_label("Battle speed"))
	var speeds := HBoxContainer.new()
	speeds.add_theme_constant_override("separation", 6)
	var group := ButtonGroup.new()
	for i in SPEED_NAMES.size():
		var b := UiKit.button(SPEED_NAMES[i], _set_speed.bind(i), 70)
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = i == settings.battle_speed
		speeds.add_child(b)
		speed_buttons.append(b)
	_style_choices()
	grid.add_child(speeds)
	grid.add_child(Control.new())

	var note := UiKit.label("Battle speed is also changed in battle (Speed button); the last choice is kept.", 12)
	note.theme_type_variation = "Dim"
	note.autowrap_mode = TextServer.AUTOWRAP_WORD
	note.custom_minimum_size.x = 460
	box.add_child(note)
	var done := UiKit.button("Done", close, 120)
	done.theme_type_variation = "NavyButton"
	box.add_child(UiKit.action_row([done]))


func _row_label(text: String) -> Label:
	var l := UiKit.label(text, 16)
	l.custom_minimum_size.x = 120
	return l


func _volume_row(grid: GridContainer, title: String, value: float, on_change: Callable) -> HSlider:
	grid.add_child(_row_label(title))
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.05
	s.value = value
	s.custom_minimum_size = Vector2(240, 24)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	grid.add_child(s)
	var pct := UiKit.label("%d%%" % roundi(value * 100), 15)
	pct.custom_minimum_size.x = 50
	grid.add_child(pct)
	s.value_changed.connect(func(v: float) -> void:
		pct.text = "%d%%" % roundi(v * 100)
		on_change.call(v))
	return s


func _set_speed(i: int) -> void:
	settings.battle_speed = i
	_style_choices()


func _set_fullscreen(on: bool) -> void:
	settings.fullscreen = on
	settings.apply(get_window())
	_style_choices()


## The chosen option of each row is navy.
func _style_choices() -> void:
	for i in speed_buttons.size():
		speed_buttons[i].theme_type_variation = "NavyButton" if i == settings.battle_speed else ""
	for i in mode_buttons.size():
		mode_buttons[i].theme_type_variation = "NavyButton" if (i == 1) == settings.fullscreen else ""


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pad_cancel"):
		get_viewport().set_input_as_handled()
		close()


func close() -> void:
	if is_queued_for_deletion():
		return
	settings.save()
	queue_free()
	closed.emit()
