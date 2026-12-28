class_name WeekCard
extends Control
## The card shown when a new week begins: the Warlord's figure and words, then the week's news
## (growth, Garrisons, units that joined). Stays until closed (A / Enter / Esc / B / the button),
## unlike the toasts, which a new week used to flood. Emits `closed`.

signal closed

var _ok: Button


static func open(parent: Node, run: RunState, week: int, news: Array) -> WeekCard:
	var c := WeekCard.new()
	c.name = "WeekCard"
	c.add_to_group("modal")
	c._build(run, week, news)
	parent.add_child(c)
	UiKit.focus_later(c._ok)
	return c


func _build(run: RunState, week: int, news: Array) -> void:
	var box := UiKit.dialog_frame(self, "Week %d" % week, 520, Callable(), "RibbonRed")
	box.add_theme_constant_override("separation", 12)
	var w := run.warlord()
	if not w.is_empty():
		var arch := Warlords.archetype(w["archetype"])
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		var unit := str(arch.get("unit", ""))
		var tex := UnitSprites.get_texture(unit) if unit != "" else null
		if tex != null:
			var k := minf(96.0 / tex.get_width(), 110.0 / tex.get_height())
			var pic := TextureRect.new()
			pic.texture = UnitSprites.get_scaled(unit, Vector2i(roundi(tex.get_width() * k), roundi(tex.get_height() * k)))
			pic.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
			pic.custom_minimum_size = Vector2(100, 112)
			pic.flip_h = true  # faces the reader's side, like the enemy in battle
			row.add_child(pic)
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.alignment = BoxContainer.ALIGNMENT_CENTER
		col.add_theme_constant_override("separation", 6)
		var who := UiKit.label("%s, the Warlord (%s)" % [w["name"], arch["title"]], 17, Palette.RED)
		who.autowrap_mode = TextServer.AUTOWRAP_WORD
		col.add_child(who)
		var said := Warlords.speech(week, w["archetype"])
		if said == "":
			said = Warlords.taunt(week, w["name"])
		var quote := UiKit.label("“%s”" % said, 18, Palette.INK)
		quote.autowrap_mode = TextServer.AUTOWRAP_WORD
		quote.name = "Speech"
		col.add_child(quote)
		row.add_child(col)
		box.add_child(row)
		box.add_child(HSeparator.new())
	var lines := ["A new week begins: creatures multiply in your town and in the camps."]
	lines.append_array(news)
	lines.append("%d day%s until the Warlord marches." % [maxi(0, run.days_left()), "" if run.days_left() == 1 else "s"])
	for t: String in lines:
		var l := UiKit.label("•  " + t, 15, Palette.INK)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD
		l.custom_minimum_size = Vector2(480, 0)
		box.add_child(l)
	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_ok = UiKit.button("Onward", close, 160)
	_ok.theme_type_variation = "NavyButton"
	_ok.name = "Onward"
	btn_row.add_child(_ok)
	box.add_child(btn_row)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pad_cancel"):
		get_viewport().set_input_as_handled()
		close()


func close() -> void:
	if is_queued_for_deletion():
		return
	queue_free()
	closed.emit()
