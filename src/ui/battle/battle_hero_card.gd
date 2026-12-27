class_name BattleHeroCard
extends VBoxContainer
## A side's card in battle: ribbon header (side colour), portrait, attack / defense / power, mana bar,
## artifacts. The player's card holds the Spellbook button and, under it, quick-cast buttons for the spells
## cast last (Settings.recent_spells; the first ones in the book before any cast); the enemy's spells
## show on hover.

var side := 0
var header: Label
var stats := {}
var mana_bar: StatBar
var spell_button: Button
var _portrait: TextureRect
var _body: PanelContainer
var _mana_row: Control
var _extra: Label
var quick_box: VBoxContainer        ## player card: one row per quick spell (button, mana icon, cost)
var quick_buttons: Dictionary = {}  ## spell id -> Button
var _on_quick: Callable


func _init(p_side: int, on_spells: Callable, on_quick := Callable()) -> void:
	side = p_side
	_on_quick = on_quick
	add_theme_constant_override("separation", 6)
	var rib := UiKit.panel("RibbonNavy" if side == 0 else "RibbonRed")
	rib.z_index = 1
	header = UiKit.label("", 16)
	header.theme_type_variation = "Header"
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header.clip_text = true
	rib.add_child(header)
	add_child(rib)
	_body = UiKit.panel()
	_body.add_theme_stylebox_override("panel", UiTheme.box("card", 14, UiTheme.CARD_PAD, Vector4(12, 12, 12, 12)))
	_body.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_body)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 7)
	_body.add_child(col)
	_portrait = TextureRect.new()
	_portrait.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	_portrait.custom_minimum_size = Vector2(0, 70)
	_portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_portrait)
	for s in [["attack", "Attack bonus for every creature"], ["defense", "Defense bonus for every creature"], ["power", "Spell power"]]:
		var st := UiKit.stat(s[0], "0", s[1], 15)
		col.add_child(st)
		stats[s[0]] = st
	mana_bar = StatBar.new("mana", 16)
	_mana_row = HeroCard.hv_row("mana", mana_bar)
	col.add_child(_mana_row)
	_extra = UiKit.label("", 12)
	_extra.theme_type_variation = "Dim"
	_extra.autowrap_mode = TextServer.AUTOWRAP_WORD
	col.add_child(_extra)
	if side == 0:
		spell_button = UiKit.button("", on_spells, 0, false)
		InputHints.bind(spell_button, "Spells", ["B", "LT"])
		spell_button.icon = UiKit.icon_texture("spellbook", 20)
		col.add_child(spell_button)
		quick_box = VBoxContainer.new()
		quick_box.name = "QuickSpells"
		quick_box.add_theme_constant_override("separation", 4)
		col.add_child(quick_box)


func show_side(title: String, hero: Variant, battle: Battle, army_sprite: String) -> void:
	header.text = title
	var path := ""
	if hero != null and hero.get("faction", "") != "":
		path = "res://assets/objects/map_hero_%s.png" % hero["faction"]
	if path == "" or not ResourceLoader.exists(path):
		path = army_sprite
	if path != "" and ResourceLoader.exists(path):
		var tex := UnitSprites.load_path(path)
		var s := 66.0 / maxf(tex.get_width(), tex.get_height())
		_portrait.texture = UnitSprites.get_scaled_path(path, Vector2i(roundi(tex.get_width() * s), roundi(tex.get_height() * s)))
		_portrait.flip_h = side == 1
	var has_hero := hero != null
	for k in stats:
		stats[k].visible = has_hero
	if has_hero:
		stats["attack"].get_node("Value").text = "+%d" % int(hero.get("attack", 0))
		stats["defense"].get_node("Value").text = "+%d" % int(hero.get("defense", 0))
		stats["power"].get_node("Value").text = str(battle.hero_power[side])
	var magic := has_hero and battle.max_mana[side] > 0
	_mana_row.visible = magic
	stats["power"].visible = magic
	if magic:
		mana_bar.set_values(battle.mana[side], battle.max_mana[side])
	if quick_box != null:
		_show_quick(battle, magic)
	var names := []
	for id in battle.spells[side]:
		names.append(Spells.get_def(id)["name"])
	_body.tooltip_text = ("Spells: " + ", ".join(names)) if side == 1 and not names.is_empty() else ""
	var arts := []
	if has_hero:
		for id in hero.get("artifacts", []):
			arts.append(Artifacts.get_def(id)["name"])
	_extra.text = "No hero" if not has_hero else ", ".join(arts)
	_extra.visible = _extra.text != ""


func _show_quick(battle: Battle, magic: bool) -> void:
	var ids: Array = Settings.current.quick_spells(battle.spells[side]) if magic else []
	if ids == quick_buttons.keys():
		return
	for c in quick_box.get_children():
		quick_box.remove_child(c)
		c.queue_free()
	quick_buttons = {}
	for id: String in ids:
		var sp := Spells.get_def(id)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 2)
		var b := UiKit.button(str(sp["name"]), _on_quick.bind(id), 0, false)
		b.icon = UiKit.icon_texture("school_" + str(sp["school"]), 14)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.clip_text = true
		b.disabled = true  # until update_quick (the HUD refresh) says it can be cast
		b.add_theme_font_size_override("font_size", 12)
		b.add_theme_constant_override("h_separation", 3)
		b.tooltip_text = "%s: %s" % [sp["name"], Spells.describe(id, battle.spell_power(side, id))]
		row.add_child(b)
		row.add_child(UiKit.icon("mana", 14))
		var cost := UiKit.label(str(battle.spell_cost(side, id)), 12)
		row.add_child(cost)
		quick_box.add_child(row)
		quick_buttons[id] = b


## Greys out the quick casts that can't be cast now (not our turn, already cast this round, mana, targets).
func update_quick(battle: Battle, can_act: bool) -> void:
	for id: String in quick_buttons:
		var b: Button = quick_buttons[id]
		b.disabled = not can_act or not battle.can_cast(side) or battle.mana[side] < battle.spell_cost(side, id) \
			or battle.spell_targets(side, id).is_empty()
