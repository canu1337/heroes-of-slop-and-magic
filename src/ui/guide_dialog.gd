class_name GuideDialog
extends Control
## The Guide: what the game's words mean (attack, power, retaliation, guard zones...), from data/guide.json.
## Sections on the left (navy = shown), their entries on the right: icon, term, explanation.
## Opened from the War Council, the map's pause menu and the battle screen (key G / Guide button).
## Esc / B / ✕ close it; Up / Down move between sections, the right stick or wheel scrolls.

signal closed

const PATH := "res://data/guide.json"

static var _data: Dictionary = {}

var section_buttons: Array[Button] = []
var shown := 0
var _entries: VBoxContainer
var _scroll: ScrollContainer


static func data() -> Dictionary:
	if _data.is_empty():
		_data = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return _data


static func sections() -> Array:
	return data()["sections"]


static func open(parent: Node, section := 0) -> GuideDialog:
	var d := GuideDialog.new()
	d.add_to_group("modal")
	d._build()
	parent.add_child(d)
	d.show_section(section)
	UiKit.focus_later(d.section_buttons[section])
	return d


func _build() -> void:
	var box := UiKit.dialog_frame(self, "Guide", 900, close)
	box.add_theme_constant_override("separation", 12)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	box.add_child(row)
	var side := VBoxContainer.new()
	side.add_theme_constant_override("separation", 6)
	row.add_child(side)
	for i in sections().size():
		var b := UiKit.button(str(sections()[i]["title"]), show_section.bind(i), 190)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.focus_entered.connect(show_section.bind(i))  # moving the focus (keys, pad) turns the page
		side.add_child(b)
		section_buttons.append(b)
	var page := UiKit.panel("Inset")
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(page)
	_scroll = ScrollContainer.new()
	_scroll.custom_minimum_size = Vector2(640, 470)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	page.add_child(_scroll)
	_entries = VBoxContainer.new()
	_entries.add_theme_constant_override("separation", 12)
	_entries.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_entries)
	var done := UiKit.button("Done", close, 120)
	done.theme_type_variation = "NavyButton"
	box.add_child(UiKit.action_row([done]))


func show_section(i: int) -> void:
	shown = clampi(i, 0, sections().size() - 1)
	for k in section_buttons.size():
		section_buttons[k].theme_type_variation = "NavyButton" if k == shown else ""
	for c in _entries.get_children():
		_entries.remove_child(c)
		c.queue_free()
	for e: Dictionary in sections()[shown]["entries"]:
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 10)
		var icon_box := CenterContainer.new()
		icon_box.custom_minimum_size = Vector2(30, 26)
		icon_box.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		if e.has("icon") and ResourceLoader.exists("res://assets/icons/icon_%s.png" % e["icon"]):
			icon_box.add_child(UiKit.icon(str(e["icon"]), 24))
		line.add_child(icon_box)
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 0)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var term := UiKit.label(str(e["term"]), 17, Palette.NAVY)
		col.add_child(term)
		var text := UiKit.label(str(e["text"]), 14)
		text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text.custom_minimum_size.x = 560
		col.add_child(text)
		line.add_child(col)
		_entries.add_child(line)
	_scroll.scroll_vertical = 0


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pad_cancel"):
		get_viewport().set_input_as_handled()
		close()
	elif event is InputEventJoypadMotion and event.axis == JOY_AXIS_RIGHT_Y and absf(event.axis_value) > 0.3:
		_scroll.scroll_vertical += int(event.axis_value * 40)  # right stick scrolls the page
		get_viewport().set_input_as_handled()


func close() -> void:
	if is_queued_for_deletion():
		return
	queue_free()
	closed.emit()
