class_name HubScreen
extends Control
## The War Council, between runs: last run's Renown, upgrades and unlocks to buy,
## faction and difficulty choice, Begin run. Emits `start_run(faction, heat)`.

signal start_run(faction: String, heat: int)
signal back  ## to the main menu (Menu button, Esc / B)

var profile: Profile
var faction := "bastion"
var heat := 0

var _renown_label: Label
var _last_box: VBoxContainer
var _career_label: Label
var _upgrade_rows: VBoxContainer
var _faction_row: HBoxContainer
var _traits: RichTextLabel  # the chosen faction's mechanics (data/factions.json)
var _heat_label: Label
var _heat_desc: Label
var _btn_begin: Button
var _focus_key := ""


func setup(p_profile: Profile) -> void:
	profile = p_profile
	if not profile.factions().has(faction):
		faction = "bastion"
	heat = clampi(heat, 0, profile.heat_unlocked)
	if _renown_label == null:
		_build()
	_refresh()


func _build() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(UiKit.floor_bg())
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	add_child(margin)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
	margin.add_child(root)

	# Header: title ribbon | Renown token.
	var head := HBoxContainer.new()
	var rib := UiKit.panel("RibbonNavy")
	var title := UiKit.label("The War Council", 26)
	title.theme_type_variation = "Header"
	rib.add_child(title)
	head.add_child(rib)
	var hgap := Control.new()
	hgap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(hgap)
	var token := UiKit.panel()
	token.add_theme_stylebox_override("panel", UiTheme.box("card", 14, UiTheme.CARD_PAD, Vector4(14, 4, 16, 4)))
	var trow := HBoxContainer.new()
	trow.add_theme_constant_override("separation", 8)
	trow.add_child(UiKit.icon("xp", 28))
	_renown_label = UiKit.label("", 22)
	_renown_label.theme_type_variation = "Title"
	trow.add_child(_renown_label)
	token.add_child(trow)
	token.tooltip_text = "Renown: earned every run, won or lost. Spend it on lasting advantages."
	head.add_child(token)
	var gear := UiKit.button("Settings", func() -> void: SettingsDialog.open(self), 0)
	gear.name = "SettingsButton"
	gear.icon = UiKit.icon_texture("menu", 18)
	gear.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(gear)
	var guide := UiKit.button("Guide", func() -> void: GuideDialog.open(self), 0)
	guide.name = "GuideButton"
	guide.icon = UiKit.icon_texture("spellbook", 18)
	guide.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	InputHints.bind_tooltip(guide, "What the game's words mean", InputHints.of("guide"))
	head.add_child(guide)
	var menu := UiKit.button("Main menu", func() -> void: back.emit(), 0)
	menu.name = "MenuButton"
	menu.icon = UiKit.icon_texture("retreat", 18)
	menu.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	InputHints.bind_tooltip(menu, "Back to the main menu", InputHints.of("ui_cancel"))
	head.add_child(menu)
	root.add_child(head)

	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 14)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(cols)

	# Left: choose an army (faction cards), difficulty, last run.
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(390, 0)
	left.add_theme_constant_override("separation", 12)
	cols.add_child(left)
	_faction_row = HBoxContainer.new()
	_faction_row.add_theme_constant_override("separation", 10)
	left.add_child(_faction_row)
	_traits = RichTextLabel.new()
	_traits.bbcode_enabled = true
	_traits.fit_content = true
	_traits.scroll_active = false
	_traits.add_theme_font_size_override("normal_font_size", 15)
	_traits.add_theme_font_size_override("bold_font_size", 15)
	_traits.add_theme_color_override("default_color", Palette.INK)
	_traits.name = "FactionTraits"
	var traits_card := UiKit.panel()
	traits_card.add_child(_traits)
	left.add_child(traits_card)
	var heat_card := UiKit.panel()
	var hcol := VBoxContainer.new()
	hcol.add_theme_constant_override("separation", 4)
	heat_card.add_child(hcol)
	var hrow := HBoxContainer.new()
	hrow.add_theme_constant_override("separation", 8)
	var hl := UiKit.label("Difficulty", 17)
	hl.theme_type_variation = "Title"
	hl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hrow.add_child(hl)
	hrow.add_child(UiKit.button("◀", _cycle_heat.bind(-1), 40))
	_heat_label = UiKit.label("", 20)
	_heat_label.custom_minimum_size = Vector2(34, 0)
	_heat_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hrow.add_child(_heat_label)
	hrow.add_child(UiKit.button("▶", _cycle_heat.bind(1), 40))
	hcol.add_child(hrow)
	_heat_desc = UiKit.label("", 13)
	_heat_desc.theme_type_variation = "Dim"
	_heat_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_heat_desc.custom_minimum_size = Vector2(350, 0)
	hcol.add_child(_heat_desc)
	left.add_child(heat_card)
	var last := UiKit.panel()
	last.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var lcol := VBoxContainer.new()
	lcol.add_theme_constant_override("separation", 6)
	last.add_child(lcol)
	_last_box = VBoxContainer.new()
	lcol.add_child(_last_box)
	lcol.add_child(HSeparator.new())
	_career_label = UiKit.label("", 13)
	_career_label.theme_type_variation = "Dim"
	lcol.add_child(_career_label)
	left.add_child(last)

	# Right: upgrades and unlocks as a grid of cards; Begin run bottom-right.
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 10)
	cols.add_child(right)
	var shop := UiKit.panel()
	shop.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	shop.add_child(scroll)
	_upgrade_rows = VBoxContainer.new()
	_upgrade_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_upgrade_rows.add_theme_constant_override("separation", 8)
	scroll.add_child(_upgrade_rows)
	right.add_child(shop)
	_btn_begin = UiKit.button("Begin run", _begin, 240)
	_btn_begin.theme_type_variation = "RedButton"
	_btn_begin.custom_minimum_size.y = 52
	_btn_begin.add_theme_font_size_override("font_size", 20)
	right.add_child(UiKit.action_row([_btn_begin]))


func _refresh() -> void:
	_renown_label.text = "Renown: %d" % profile.renown
	_refresh_last_run()
	_career_label.text = "Runs: %d   Wins: %d\nRenown earned in total: %d\nHighest difficulty won: %s" % [
		profile.runs, profile.wins, profile.renown_total,
		"—" if profile.best_heat_won < 0 else str(profile.best_heat_won)]
	_refresh_upgrades()
	_refresh_factions()
	_heat_label.text = str(heat)
	_heat_desc.text = _heat_text()
	if _focus_key == "":
		UiKit.focus_later(_btn_begin)


func _refresh_last_run() -> void:
	for c in _last_box.get_children():
		c.queue_free()
	var lr := profile.last_run
	if lr.is_empty():
		_last_box.add_child(UiKit.label("Welcome, commander.", 18, Palette.TITLE))
		var intro := UiKit.label("Each run is a small realm with a Warlord in a fortress. Defeat the Warlord "
			+ "before the march on your town. Whatever you gather and defeat earns Renown, "
			+ "even if you fall; spend it here on lasting advantages.", 14)
		intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		intro.custom_minimum_size = Vector2(350, 0)
		_last_box.add_child(intro)
		return
	_last_box.add_child(UiKit.label("Last run: %s" % ("Victory" if lr["won"] else "Defeat"), 18,
		Palette.TITLE if lr["won"] else Palette.BAD))
	_last_box.add_child(UiKit.label("%s, difficulty %d, %d days, %s" % [str(lr["faction"]).capitalize(),
		int(lr["heat"]), int(lr["days"]), RunState.format_time(float(lr["play_seconds"]))], 14, Palette.INK_DIM))
	for part in lr["parts"]:
		var row := HBoxContainer.new()
		var l := UiKit.label(str(part[0]), 14)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
		row.add_child(UiKit.label("%+d" % int(part[1]), 14))
		_last_box.add_child(row)
	var tot := HBoxContainer.new()
	var tl := UiKit.label("Renown earned", 15, Palette.TITLE)
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tot.add_child(tl)
	tot.add_child(UiKit.label(str(int(lr["renown"])), 15, Palette.TITLE))
	_last_box.add_child(tot)


func _refresh_factions() -> void:
	for c in _faction_row.get_children():
		_faction_row.remove_child(c)
		c.queue_free()
	var info: Dictionary = Meta.data().get("factions", {})
	var open := profile.factions()
	for f in info:
		var owned := open.has(f)
		var b := Button.new()
		b.toggle_mode = true
		b.button_pressed = f == faction
		b.disabled = not owned
		b.custom_minimum_size = Vector2(190, 170)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.theme_type_variation = "NavyButton" if f == faction else ""
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		var path := "res://assets/objects/map_hero_%s.png" % f
		if ResourceLoader.exists(path):
			var tex := UnitSprites.load_path(path)
			var k := 110.0 / maxf(tex.get_width(), tex.get_height())
			b.icon = UnitSprites.get_scaled_path(path, Vector2i(roundi(tex.get_width() * k), roundi(tex.get_height() * k)))
		b.text = str(info[f]["name"]) + ("" if owned else "\n(unlock below)")
		b.tooltip_text = str(info[f]["desc"])
		b.add_theme_font_size_override("font_size", 17)
		b.name = "Faction_" + f
		b.pressed.connect(_pick_faction.bind(f))
		_faction_row.add_child(b)
		if f == faction and _focus_key == "nav":
			UiKit.focus_later(b)
	var lines := PackedStringArray()
	for t: Dictionary in Factions.traits(faction):
		lines.append("[b]%s[/b]: %s" % [t["name"], t["text"]])
	_traits.text = "\n".join(lines)


func _pick_faction(f: String) -> void:
	_focus_key = "nav"
	if profile.factions().has(f):
		faction = f
	_refresh()


func _refresh_upgrades() -> void:
	for c in _upgrade_rows.get_children():
		c.queue_free()
	var focus: Button = null
	_upgrade_rows.add_child(_section("Lasting advantages"))
	var grid := _grid()
	for u in Meta.upgrades():
		var id: String = u["id"]
		var lvl := profile.upgrade_level(id)
		var n: int = u["costs"].size()
		var cost := profile.next_cost(id)
		var b := _card(grid, u, lvl, n, "Maxed" if cost < 0 else "Buy  %d" % cost,
			cost >= 0 and profile.renown >= cost, _buy_upgrade.bind(id))
		if _focus_key == id:
			focus = b
	_upgrade_rows.add_child(_section("Unlocks"))
	grid = _grid()
	for u in Meta.unlocks():
		var id: String = u["id"]
		var owned := profile.has_unlock(id)
		var b := _card(grid, u, 1 if owned else 0, 0, "Unlocked" if owned else "Buy  %d" % int(u["cost"]),
			not owned and profile.renown >= int(u["cost"]), _buy_unlock.bind(id))
		if _focus_key == id:
			focus = b
	if focus != null:
		if focus.disabled:
			UiKit.focus_later(_btn_begin)
		else:
			UiKit.focus_later(focus)


func _section(text: String) -> Label:
	var l := UiKit.label(text, 18)
	l.theme_type_variation = "Title"
	return l


func _grid() -> GridContainer:
	var g := GridContainer.new()
	g.columns = 3
	g.add_theme_constant_override("h_separation", 8)
	g.add_theme_constant_override("v_separation", 8)
	g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_upgrade_rows.add_child(g)
	return g


## One upgrade / unlock card: icon, name, tier pips, description, buy button (Renown cost).
func _card(grid: GridContainer, u: Dictionary, level: int, tiers: int, btn_text: String, enabled: bool, cb: Callable) -> Button:
	var card := UiKit.panel("Selected" if tiers > 0 and level >= tiers or tiers == 0 and level > 0 else "Inset")
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(0, 118)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 3)
	card.add_child(col)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	var icon_name := str(u.get("icon", ""))
	if icon_name.begins_with("res:"):
		top.add_child(ResourceIcon.new(icon_name.substr(4), 24))
	elif icon_name != "":
		top.add_child(UiKit.icon(icon_name, 24))
	var name_l := UiKit.label(str(u["name"]), 15)
	name_l.add_theme_font_override("font", UiTheme.font(600))
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_l.clip_text = true
	top.add_child(name_l)
	if tiers > 0:
		var pips := Pips.new(tiers, 5.0)
		pips.on_color = Palette.TITLE
		pips.off_color = Color(Palette.INK_DIM, 0.25)
		pips.set_filled(level)
		pips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		top.add_child(pips)
	col.add_child(top)
	var d := UiKit.label(str(u["desc"]), 12)
	d.theme_type_variation = "Dim"
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(d)
	var b := UiKit.button(btn_text, cb, 0)
	if enabled:
		b.theme_type_variation = "NavyButton"
		b.icon = UiKit.icon_texture("xp", 16)
	b.disabled = not enabled
	col.add_child(b)
	grid.add_child(card)
	return b


func _heat_text() -> String:
	if heat == 0:
		var more := "  Win a run to unlock difficulty 1." if profile.heat_unlocked == 0 else ""
		return "Standard rules.%s" % more
	var lines := []
	var levels := Meta.heat_levels()
	for i in heat:
		lines.append(levels[i]["desc"])
	return "+%d%% Renown. %s" % [roundi(float(Meta.data()["heat_renown_bonus"]) * heat * 100), " ".join(lines)]


func _cycle_heat(d: int) -> void:
	_focus_key = "nav"
	heat = clampi(heat + d, 0, profile.heat_unlocked)
	_refresh()


func _buy_upgrade(id: String) -> void:
	_focus_key = id
	profile.buy_upgrade(id)
	_refresh()


func _buy_unlock(id: String) -> void:
	_focus_key = id
	profile.buy_unlock(id)
	_refresh()


func _begin() -> void:
	start_run.emit(faction, heat)


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or get_tree().get_nodes_in_group("modal").any(func(n: Node) -> bool: return n.is_inside_tree()):
		return
	if event.is_action_pressed("guide"):
		get_viewport().set_input_as_handled()
		GuideDialog.open(self)
	elif event.is_action_pressed("ui_cancel") or event.is_action_pressed("pad_cancel"):
		get_viewport().set_input_as_handled()
		back.emit()
