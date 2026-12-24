class_name HeroDialog
extends Control
## Hero screen: stats and mana, army management (pick a slot, then another to move / swap /
## merge; split or dismiss; slot order is battle deployment order), spellbook and artifacts.
## Emits `closed`.

signal closed

var run: RunState
var selected := -1
var _slots: HBoxContainer
var _info: Label
var _btn_split: Button
var _btn_dismiss: Button
var _dismiss_armed := false
var _artifacts: Label
var _scrolls: Array[ScrollContainer] = []


static func open(parent: Node, p_run: RunState) -> HeroDialog:
	var d := HeroDialog.new()
	d.run = p_run
	d.add_to_group("modal")
	d._build()
	parent.add_child(d)
	return d


func _build() -> void:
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
	center.add_child(p)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	p.add_child(box)
	var t := UiKit.label("Hero", 22, Palette.ATTACK_FROM)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t)
	var h := run.hero
	var st := UiKit.label("Level %d   Attack %d   Defense %d   Power %d   Knowledge %d   Mana %d / %d (+%d per day, +%d per battle round)" % [
		h.level, h.total_attack(), h.total_defense(), h.total_power(), h.total_knowledge(), h.mana, h.max_mana(),
		Spells.day_regen(h.total_knowledge()), Spells.round_regen(h.total_knowledge()) + int(h.art("mana_regen"))], 15)
	st.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(st)
	var sub := UiKit.label("Slots deploy top to bottom on the battlefield. Pick a stack, then a slot "
		+ "to move it there (same creatures merge).", 13, Palette.TEXT_DIM)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(sub)
	_slots = HBoxContainer.new()
	_slots.add_theme_constant_override("separation", 8)
	_slots.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(_slots)
	_info = UiKit.label("", 14)
	_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_info)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	_btn_split = UiKit.button("Split in half", _split, 150)
	_btn_dismiss = UiKit.button("Dismiss", _dismiss, 150)
	row.add_child(_btn_split)
	row.add_child(_btn_dismiss)
	row.add_child(UiKit.button("Done", _close, 140))
	box.add_child(row)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 20)
	box.add_child(cols)
	var spells_col := VBoxContainer.new()
	spells_col.add_child(UiKit.label("Spellbook (%d)   [right stick / wheel scrolls]" % h.all_spells().size(), 18, Palette.ATTACK_FROM))
	spells_col.add_child(_scroll(spellbook_rows(run), 330))
	cols.add_child(spells_col)
	var arts_col := VBoxContainer.new()
	arts_col.add_child(UiKit.label("Artifacts (%d / %d)" % [h.artifacts.size(), Artifacts.slots()], 18, Palette.ATTACK_FROM))
	_artifacts = UiKit.label(artifacts_text(h), 13)
	_artifacts.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_artifacts.custom_minimum_size = Vector2(380, 0)
	arts_col.add_child(_scroll(_artifacts, 330))
	cols.add_child(arts_col)
	_refresh()


func _scroll(content: Control, height: float) -> ScrollContainer:
	var sc := ScrollContainer.new()
	_scrolls.append(sc)
	sc.custom_minimum_size = Vector2(0, height)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.add_child(content)
	return sc


## One label per known spell (learned and granted by artifacts), with the hero's numbers.
static func spellbook_rows(r: RunState) -> VBoxContainer:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	var h := r.hero
	var ids := h.all_spells()
	ids.sort_custom(func(a, b): return [Spells.get_def(a)["school"], Spells.get_def(a)["level"]] < [Spells.get_def(b)["school"], Spells.get_def(b)["level"]])
	if ids.is_empty():
		col.add_child(UiKit.label("No spells yet. Mage Towers and level-ups teach them.", 13, Palette.TEXT_DIM))
	for id in ids:
		var sp := Spells.get_def(id)
		var granted := not h.spells.has(id)
		var l := UiKit.label("%s — %s %d, %d mana%s\n%s" % [sp["name"], Spells.school_name(sp["school"]), int(sp["level"]),
			h.spell_cost(id), " (from an artifact)" if granted else "", Spells.describe(id, h.spell_power(id, r.faction))], 13)
		l.add_theme_color_override("font_color", Palette.SCHOOL.get(sp["school"], Palette.TEXT))
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(400, 0)
		col.add_child(l)
	return col


static func artifacts_text(h: Hero) -> String:
	if h.artifacts.is_empty():
		return "None yet. Artifacts lie around the map, often guarded."
	var lines := []
	for id in h.artifacts:
		var a := Artifacts.get_def(id)
		lines.append("%s (%s) — %s" % [a["name"], a["rarity"], Artifacts.describe(id)])
	return "\n".join(lines)


func slot_button(i: int) -> Button:
	return _slots.get_child(i) as Button


func _refresh(focus_slot := -1) -> void:
	for c in _slots.get_children():
		_slots.remove_child(c)
		c.queue_free()
	var army := run.hero.army
	for i in Hero.ARMY_SLOTS:
		var e = army[i]
		var b := Button.new()
		b.custom_minimum_size = Vector2(150, 110)
		b.toggle_mode = true
		b.button_pressed = i == selected
		if e == null:
			b.text = "Slot %d\n—\nempty" % (i + 1)
		else:
			var t := UnitDB.get_type(e["unit"])
			b.text = "Slot %d\n%s\n×%d\nAtt %d  Def %d  HP %d" % [i + 1, t.name, e["count"], t.attack, t.defense, t.hp]
		b.add_theme_font_size_override("font_size", 14)
		b.pressed.connect(_on_slot.bind(i))
		_slots.add_child(b)
	var sel = army[selected] if selected >= 0 else null
	_btn_split.disabled = sel == null or sel["count"] < 2 or not army.has(null)
	_btn_dismiss.disabled = sel == null or run.hero.stack_count() <= 1
	if not _dismiss_armed:
		_btn_dismiss.text = "Dismiss"
	if sel == null:
		_info.text = "Pick a stack."
	else:
		_info.text = "%s ×%d selected: pick a slot to move it to." % [UnitDB.get_type(sel["unit"]).name, sel["count"]]
	var f := focus_slot if focus_slot >= 0 else maxi(selected, 0)
	UiKit.focus_later(slot_button(f))


func _on_slot(i: int) -> void:
	_dismiss_armed = false
	if selected < 0:
		if run.hero.army[i] != null:
			selected = i
	elif selected == i:
		selected = -1
	else:
		run.army_move(selected, i)
		selected = -1
	_refresh(i)


func _split() -> void:
	if selected < 0:
		return
	var n: int = run.hero.army[selected]["count"] / 2
	var at := run.army_split(selected, n)
	_refresh(at if at >= 0 else selected)


func _dismiss() -> void:
	if selected < 0:
		return
	if not _dismiss_armed:
		_dismiss_armed = true
		_btn_dismiss.text = "Really dismiss?"
		return
	_dismiss_armed = false
	run.army_dismiss(selected)
	selected = -1
	_refresh()


func _process(delta: float) -> void:
	var y := Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y)
	if absf(y) > 0.25:
		for sc in _scrolls:
			sc.scroll_vertical += int(y * 600.0 * delta)


func _close() -> void:
	closed.emit()
	queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pad_cancel"):
		get_viewport().set_input_as_handled()
		if selected >= 0:
			selected = -1
			_dismiss_armed = false
			_refresh()
		else:
			_close()
