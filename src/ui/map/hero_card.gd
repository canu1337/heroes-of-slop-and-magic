class_name HeroCard
extends PanelContainer
## The adventure map's hero card (right column): portrait, level + XP bar, movement and mana bars,
## attack / defense / power / knowledge, artifacts and spells, and the army as five slot cards.
## Clicking it emits `open_hero` (the Hero screen).

signal open_hero

const PORTRAIT := 60
const SLOT := Vector2(44, 58)

var title: Label
var xp_bar: StatBar
var move_bar: StatBar
var mana_bar: StatBar
var stats := {}  ## stat id -> its value Label
var _extras: HBoxContainer
var _perks: Label
var _portrait: TextureRect
var _slots: Array[PanelContainer] = []


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	add_child(col)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	col.add_child(head)
	var frame := UiKit.panel("Inset")
	frame.custom_minimum_size = Vector2(PORTRAIT, PORTRAIT)
	_portrait = TextureRect.new()
	_portrait.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	_portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(_portrait)
	frame.add_theme_stylebox_override("panel", UiTheme.box("card_inset", 10, 0, Vector4(2, 2, 2, 2)))
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(frame)
	var hv := VBoxContainer.new()
	hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hv.alignment = BoxContainer.ALIGNMENT_CENTER
	head.add_child(hv)
	title = UiKit.label("", 18)
	title.theme_type_variation = "Title"
	hv.add_child(title)
	xp_bar = StatBar.new("xp", 16)
	xp_bar.tooltip_text = "Experience: win battles to level up."
	hv.add_child(hv_row("xp", xp_bar))

	move_bar = StatBar.new("move")
	move_bar.tooltip_text = "Movement left today (refills at the start of each day)."
	col.add_child(hv_row("move", move_bar))
	mana_bar = StatBar.new("mana")
	col.add_child(hv_row("mana", mana_bar))

	var srow := HBoxContainer.new()
	srow.add_theme_constant_override("separation", 0)
	col.add_child(srow)
	for s in [["attack", "Attack: your creatures deal more damage."], ["defense", "Defense: your creatures take less damage."],
			["power", "Power: stronger spells."], ["knowledge", "Knowledge: more mana."]]:
		var st := UiKit.stat(s[0], "0", s[1])
		st.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		srow.add_child(st)
		stats[s[0]] = st.get_node("Value")

	_extras = HBoxContainer.new()
	_extras.add_theme_constant_override("separation", 12)
	col.add_child(_extras)
	_perks = UiKit.label("", 12)
	_perks.theme_type_variation = "Dim"
	_perks.autowrap_mode = TextServer.AUTOWRAP_WORD
	col.add_child(_perks)

	var arow := HBoxContainer.new()
	arow.add_theme_constant_override("separation", 4)
	arow.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(arow)
	for i in Hero.ARMY_SLOTS:
		var p := PanelContainer.new()
		p.custom_minimum_size = SLOT
		p.add_theme_stylebox_override("panel", UiTheme.box("card_inset", 10, 0, Vector4(2, 2, 2, 2)))
		p.mouse_filter = Control.MOUSE_FILTER_PASS
		arow.add_child(p)
		_slots.append(p)


static func hv_row(icon_name: String, bar: Control) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	h.add_child(UiKit.icon(icon_name, 20))
	h.add_child(bar)
	return h


func show_hero(run: RunState) -> void:
	var h := run.hero
	var path := "res://assets/objects/map_hero_%s.png" % run.faction
	if ResourceLoader.exists(path):
		var tex := UnitSprites.load_path(path)
		var s := float(PORTRAIT - 6) / maxf(tex.get_width(), tex.get_height())
		_portrait.texture = UnitSprites.get_scaled_path(path, Vector2i(roundi(tex.get_width() * s), roundi(tex.get_height() * s)))
	title.text = "Hero · Level %d" % h.level
	xp_bar.set_values(h.xp, h.xp_for_next_level(), "%d / %d XP" % [h.xp, h.xp_for_next_level()])
	move_bar.set_values(h.move_points, h.daily_move())
	mana_bar.set_values(h.mana, h.max_mana())
	mana_bar.tooltip_text = "Mana for spells in battle: +%d per day, +%d per battle round." % [
		Spells.day_regen(h.total_knowledge()), Spells.round_regen(h.total_knowledge()) + int(h.art("mana_regen"))]
	stats["attack"].text = str(h.total_attack())
	stats["defense"].text = str(h.total_defense())
	stats["power"].text = str(h.total_power())
	stats["knowledge"].text = str(h.total_knowledge())

	for c in _extras.get_children():
		c.queue_free()
	var art_names := []
	for a in h.artifacts:
		art_names.append(Artifacts.get_def(a)["name"])
	_extras.add_child(UiKit.stat("artifact", "%d / %d" % [h.artifacts.size(), Artifacts.slots()],
		"Artifacts: " + (", ".join(art_names) if not art_names.is_empty() else "none yet"), 14))
	var spell_names := []
	for id in h.all_spells():
		spell_names.append(Spells.get_def(id)["name"])
	_extras.add_child(UiKit.stat("spellbook", str(spell_names.size()),
		"Spells: " + (", ".join(spell_names) if not spell_names.is_empty() else "none yet"), 14))
	var perk_names := []
	for id in h.perks:
		perk_names.append("%s %d" % [Hero.perk_def(id)["name"], h.perks[id]])
	_perks.text = ", ".join(perk_names)
	_perks.visible = not perk_names.is_empty()

	for i in _slots.size():
		_fill_slot(_slots[i], h.army[i] if i < h.army.size() else null)


func _fill_slot(p: PanelContainer, e: Variant) -> void:
	for c in p.get_children():
		c.queue_free()
	p.tooltip_text = ""
	if e == null:
		return
	var t := UnitDB.get_type(e["unit"])
	p.tooltip_text = "%s ×%d" % [t.name, e["count"]]
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", -4)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(box)
	var tex := UnitSprites.get_texture(t.id)
	var img := TextureRect.new()
	img.mouse_filter = Control.MOUSE_FILTER_IGNORE
	img.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	img.custom_minimum_size = Vector2(SLOT.x - 4, SLOT.y - 20)
	if tex != null:
		var s := minf((SLOT.x - 6) / tex.get_width(), (SLOT.y - 20) / tex.get_height())
		img.texture = UnitSprites.get_scaled(t.id, Vector2i(roundi(tex.get_width() * s), roundi(tex.get_height() * s)))
	box.add_child(img)
	var l := UiKit.label("%d" % e["count"], 13)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_override("font", UiTheme.font(650))
	box.add_child(l)


func _gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		open_hero.emit()
