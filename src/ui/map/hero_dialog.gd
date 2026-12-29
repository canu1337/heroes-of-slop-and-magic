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
	var h := run.hero
	var box := UiKit.dialog_frame(self, "Hero · Level %d" % h.level, 900, _close)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 18)
	box.add_child(top)
	var portrait := TextureRect.new()
	portrait.custom_minimum_size = Vector2(96, 96)
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	var path := "res://assets/objects/map_hero_%s.png" % run.faction
	if ResourceLoader.exists(path):
		var tex := UnitSprites.load_path(path)
		var k := 92.0 / maxf(tex.get_width(), tex.get_height())
		portrait.texture = UnitSprites.get_scaled_path(path, Vector2i(roundi(tex.get_width() * k), roundi(tex.get_height() * k)))
	top.add_child(portrait)
	var stats := VBoxContainer.new()
	stats.add_theme_constant_override("separation", 6)
	stats.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(stats)
	var srow := HBoxContainer.new()
	srow.add_theme_constant_override("separation", 22)
	srow.add_child(UiKit.stat("attack", "Attack %d" % h.total_attack(), "Your creatures deal more damage.", 16))
	srow.add_child(UiKit.stat("defense", "Defense %d" % h.total_defense(), "Your creatures take less damage.", 16))
	srow.add_child(UiKit.stat("power", "Power %d" % h.total_power(), "Stronger spells.", 16))
	srow.add_child(UiKit.stat("knowledge", "Knowledge %d" % h.total_knowledge(), "More mana, faster regeneration.", 16))
	stats.add_child(srow)
	var mana := StatBar.new("mana", 18)
	mana.set_values(h.mana, h.max_mana(), "Mana %d / %d   (+%d per day, +%d per battle round)" % [h.mana, h.max_mana(),
		Spells.day_regen(h.total_knowledge()), Spells.round_regen(h.total_knowledge()) + int(h.art("mana_regen"))])
	stats.add_child(HeroCard.hv_row("mana", mana))
	var xp := StatBar.new("xp", 18)
	var prog := h.xp_progress()
	xp.set_values(prog.x, prog.y, "%d / %d XP to level %d" % [prog.x, prog.y, h.level + 1])
	stats.add_child(HeroCard.hv_row("xp", xp))
	var perk_names := []
	for id in h.perks:
		perk_names.append("%s %d" % [Hero.perk_def(id)["name"], h.perks[id]])
	if not perk_names.is_empty():
		var pl := UiKit.label("Perks: " + ", ".join(perk_names), 13)
		pl.theme_type_variation = "Dim"
		stats.add_child(pl)

	box.add_child(HSeparator.new())
	var ahead := HBoxContainer.new()
	var at := UiKit.label("Army", 18)
	at.theme_type_variation = "Title"
	ahead.add_child(at)
	var sub := UiKit.label("   Slots deploy top to bottom on the battlefield. Pick a stack, then a slot to move it (same creatures merge).", 13)
	sub.theme_type_variation = "Dim"
	sub.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ahead.add_child(sub)
	box.add_child(ahead)
	_slots = HBoxContainer.new()
	_slots.add_theme_constant_override("separation", 8)
	_slots.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(_slots)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	_info = UiKit.label("", 14)
	_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_info)
	_btn_split = UiKit.button("Split in half", _split, 150)
	_btn_dismiss = UiKit.button("Dismiss", _dismiss, 150)
	row.add_child(_btn_split)
	row.add_child(_btn_dismiss)
	box.add_child(row)

	box.add_child(HSeparator.new())
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 20)
	box.add_child(cols)
	var spells_col := VBoxContainer.new()
	var sh := UiKit.stat("spellbook", "Spellbook (%d)" % h.all_spells().size(), "Right stick / mouse wheel scrolls", 17)
	sh.get_node("Value").theme_type_variation = "Title"
	spells_col.add_child(sh)
	spells_col.add_child(_scroll(spellbook_rows(run), 220))
	cols.add_child(spells_col)
	var arts_col := VBoxContainer.new()
	var ah := UiKit.stat("artifact", "Artifacts (%d / %d)" % [h.artifacts.size(), Artifacts.slots()], "", 17)
	ah.get_node("Value").theme_type_variation = "Title"
	arts_col.add_child(ah)
	_artifacts = UiKit.label(artifacts_text(h), 13)
	_artifacts.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_artifacts.custom_minimum_size = Vector2(380, 0)
	arts_col.add_child(_scroll(_artifacts, 220))
	cols.add_child(arts_col)
	box.add_child(UiKit.action_row([UiKit.button("Done", _close, 140)]))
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
		col.add_child(UiKit.label("No spells yet. Mage Towers and level-ups teach them.", 13, Palette.INK_DIM))
	for id in ids:
		var sp := Spells.get_def(id)
		var granted := not h.spells.has(id)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		row.add_child(UiKit.icon("school_" + str(sp["school"]), 22))
		var l := UiKit.label("%s — %s %d, %d mana%s\n%s" % [sp["name"], Spells.school_name(sp["school"]), int(sp["level"]),
			h.spell_cost(id), " (from an artifact)" if granted else "", Spells.describe(id, h.spell_power(id, r.faction))], 13)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(370, 0)
		row.add_child(l)
		col.add_child(row)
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
		b.custom_minimum_size = Vector2(150, 118)
		b.toggle_mode = true
		b.button_pressed = i == selected
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		if i == selected:
			b.theme_type_variation = "NavyButton"
		if e == null:
			b.text = "Slot %d\nempty" % (i + 1)
		else:
			var t := UnitDB.get_type(e["unit"])
			var tex := UnitSprites.get_texture(t.id)
			if tex != null:
				var k := minf(80.0 / tex.get_width(), 60.0 / tex.get_height())
				b.icon = UnitSprites.get_scaled(t.id, Vector2i(roundi(tex.get_width() * k), roundi(tex.get_height() * k)))
			b.text = "%s ×%d" % [t.name, e["count"]]
			b.tooltip_text = "Attack %d  Defense %d  Damage %d–%d  HP %d  Speed %d" % [t.attack, t.defense, t.dmg_min, t.dmg_max, t.hp, t.speed]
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
