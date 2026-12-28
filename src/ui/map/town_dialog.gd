class_name TownDialog
extends Control
## The town screen, one dialog with tabs (docs/UI.md): Build (one building per day, from anywhere),
## Recruit (hero at the town), Market (once built), Shop (Blacksmith / Mage Guild, ShopPage).
## LB / RB or Q / E switch tabs. Emits `closed`.
## Build: a row of the five dwellings (tier 1 → 5, with the creature each one recruits) and the
## Marketplace, then economy, growth and shop buildings; every card shows its picture, what it gives,
## its cost (missing resources in red) and what it still needs.

signal closed

const TABS := ["build", "recruit", "market", "shop"]
const CARD := Vector2(160, 234)
const COLUMNS := 7

var run: RunState
var tab := "build"
var _res_label: ResourceBar
var _income_bar: ResourceBar
var _build_token: Label
var _grid: GridContainer
var _page: VBoxContainer
var _btn_build: Button
var _btn_recruit: Button
var _btn_market: Button
var _btn_shop: Button
var _focus_id := ""  # building to keep focused across refreshes


static func open(parent: Node, p_run: RunState) -> TownDialog:
	var d := TownDialog.new()
	d.run = p_run
	d.add_to_group("modal")
	d._build()
	parent.add_child(d)
	return d


## Every tab gets the Build grid's height (rows of CARD), so the window doesn't jump between tabs.
## From the card size, not measured: right after a purchase the new cards aren't laid out yet and their
## wrapped labels report a huge height, which once blew the window up to full screen.
## Once laid out, the grid's real height (a card with an extra line of text) also holds for the other tabs.
func _fit_page_after_layout() -> void:
	await get_tree().process_frame
	if _grid != null and is_instance_valid(_grid) and _grid.is_inside_tree():
		_page.custom_minimum_size.y = maxf(page_height(), _grid.size.y)


static func page_height() -> float:
	var rows := ceili(Buildings.all_ids().size() / float(COLUMNS))
	return rows * CARD.y + (rows - 1) * 10.0


## A Blacksmith or Mage Guild stands (the Shop tab shows).
func has_shop() -> bool:
	return run.is_built("smithy") or run.is_built("mage_guild")


## Recruiting is open: the hero is at the town, or a Caravan Post sends the recruits.
func can_recruit() -> bool:
	return hero_at_town() or run.is_built("caravan")


func hero_at_town() -> bool:
	var t := run.town()
	return maxi(absi(t.pos.x - run.hero.pos.x), absi(t.pos.y - run.hero.pos.y)) <= 1


func _build() -> void:
	var box := UiKit.dialog_frame(self, "%s town" % run.faction.capitalize(), 1236, _close,
		"RibbonNavy")
	var strip := HBoxContainer.new()
	strip.add_theme_constant_override("separation", 10)
	_res_label = ResourceBar.new(16)
	strip.add_child(_res_label)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	strip.add_child(gap)
	strip.add_child(UiKit.label("Income", 14))
	_income_bar = ResourceBar.new(14)
	strip.add_child(_income_bar)
	strip.add_child(UiKit.label("per day", 14))
	_build_token = UiKit.label("", 14)
	_build_token.add_theme_font_override("font", UiTheme.font(600))
	strip.add_child(_build_token)
	box.add_child(strip)

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 6)
	var group := ButtonGroup.new()
	_btn_build = _tab_button("Build", "build", group)
	_btn_recruit = _tab_button("Recruit", "recruit", group)
	_btn_market = _tab_button("Market", "market", group)
	_btn_shop = _tab_button("Shop", "shop", group)
	for b in [_btn_build, _btn_recruit, _btn_market, _btn_shop]:
		tabs.add_child(b)
	var hint := UiKit.label("", 12)
	InputHints.bind_either(hint, "Q / E to switch", "LB / RB to switch")
	hint.theme_type_variation = "Dim"
	hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tabs.add_child(hint)
	box.add_child(tabs)
	box.add_child(HSeparator.new())

	_page = VBoxContainer.new()
	_page.custom_minimum_size = Vector2(0, page_height())
	box.add_child(_page)
	box.add_child(UiKit.action_row([UiKit.button("Done", _close, 140)]))
	_show_tab("build")


func _tab_button(text: String, id: String, group: ButtonGroup) -> Button:
	var b := UiKit.button(text, _show_tab.bind(id), 130)
	b.toggle_mode = true
	b.button_group = group
	b.name = "Tab_" + id
	return b


func _show_tab(id: String) -> void:
	if id == "recruit" and not can_recruit():
		id = "build"
	if id == "shop" and not has_shop():
		id = "build"
	if id == "market" and not run.is_built("market"):
		id = "build"
	tab = id
	for c in _page.get_children():
		_page.remove_child(c)
		c.queue_free()
	_grid = null
	match id:
		"build":
			_grid = GridContainer.new()
			_grid.columns = COLUMNS
			_grid.add_theme_constant_override("h_separation", 8)
			_grid.add_theme_constant_override("v_separation", 10)
			_page.add_child(_grid)
		"recruit":
			var r := RecruitDialog.page(run, run.town_id)
			r.changed.connect(_refresh)  # the top bar's resources follow each purchase
			_page.add_child(r)
		"shop":
			var sh := ShopPage.page(run)
			sh.changed.connect(_refresh)
			_page.add_child(sh)
		"market":
			var m := MarketDialog.page(run)
			m.changed.connect(_refresh)
			_page.add_child(m)
	_refresh()


func _cycle_tab(step: int) -> void:
	var open := TABS.filter(func(t: String) -> bool:
		return t == "build" or (t == "recruit" and can_recruit()) or (t == "market" and run.is_built("market")) \
			or (t == "shop" and has_shop()))
	var i := open.find(tab)
	_show_tab(open[posmod(i + step, open.size())])


func _refresh() -> void:
	_res_label.show_values(run.resources)
	_income_bar.show_values(run.town_income(), false)
	var can_build := not run.built_today()
	_build_token.text = "●  You can build today" if can_build else "○  Built today: more tomorrow"
	_build_token.add_theme_color_override("font_color", Palette.GOOD if can_build else Palette.INK_DIM)
	_btn_recruit.disabled = not can_recruit()
	_btn_recruit.tooltip_text = "" if hero_at_town() else (
		"Your hero is away: recruits go by caravan (+%d%% gold, %d day(s) on the road)." % [roundi(float(Buildings.caravan()["fee"]) * 100), run.caravan_days()]
		if run.is_built("caravan") else "Your hero must be at the town to recruit (or build a Caravan Post).")
	_btn_recruit.text = "Recruit" if hero_at_town() else ("Recruit (caravan)" if run.is_built("caravan") else "Recruit (hero away)")
	_btn_market.visible = run.is_built("market")
	_btn_shop.visible = has_shop()
	var tab_buttons := {"build": _btn_build, "recruit": _btn_recruit, "market": _btn_market, "shop": _btn_shop}
	for k in tab_buttons:
		tab_buttons[k].set_pressed_no_signal(k == tab)
		tab_buttons[k].theme_type_variation = "NavyButton" if k == tab else ""
	if _grid == null:
		return
	for c in _grid.get_children():
		_grid.remove_child(c)
		c.queue_free()
	var focus: Control = null
	var first_buildable: Control = null
	for id in Buildings.all_ids():
		if Buildings.upgrades(id) > 0:
			continue  # shown on its dwelling's card
		var card := _card(id)
		_grid.add_child(card)
		var btn: Button = card.get_meta("button")
		if id == _focus_id or str(card.get_meta("id", "")) == _focus_id:
			focus = btn
		if first_buildable == null and not btn.disabled:
			first_buildable = btn
	_fit_page_after_layout.call_deferred()
	if focus == null or focus.disabled:
		focus = first_buildable
	if focus == null:
		focus = _btn_recruit if not _btn_recruit.disabled else null
	if focus != null:
		UiKit.focus_later(focus)


## The toy picture of a non-dwelling building: the faction's own (bld_<id>_<faction>.png), else the
## shared one ("" if there is none).
static func building_picture(id: String, faction := "") -> String:
	for p in ["res://assets/objects/bld_%s_%s.png" % [id, faction], "res://assets/objects/bld_%s.png" % id]:
		if (faction != "" or not p.contains("_.png")) and ResourceLoader.exists(p):
			return p
	return ""


func _card(id: String) -> Control:
	var reason := run.build_block_reason(id)
	var built := reason == "built"
	var card := UiKit.panel("Selected" if built else "Inset")
	card.custom_minimum_size = CARD
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 3)
	card.add_child(col)
	var name_l := UiKit.label(Buildings.display_name(id, run.faction) + ("  ✓" if built else ""), 15)
	name_l.theme_type_variation = "Title" if built else ""
	name_l.add_theme_font_override("font", UiTheme.font(600))
	name_l.clip_text = true
	col.add_child(name_l)
	# Picture: a dwelling shows its creature (the upgraded one once upgraded), the other buildings their
	# toy (assets/objects/bld_<id>.png).
	var u := run.town_unit(id)
	var up_id := "upgrade_%d" % Buildings.tier(id) if Buildings.tier(id) > 0 else ""
	if built and up_id != "" and not run.is_built(up_id):
		return _upgrade_card(id, up_id, card, col, name_l)
	var pic := UnitSprites.unit_path(u) if u != "" else building_picture(id, run.faction)
	if pic != "" and ResourceLoader.exists(pic):
		var img := TextureRect.new()
		img.name = "Picture"
		img.custom_minimum_size = Vector2(0, 76)
		img.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		var tex := UnitSprites.load_path(pic)
		if tex != null:
			var k := minf(90.0 / tex.get_width(), 74.0 / tex.get_height())
			img.texture = UnitSprites.get_scaled_path(pic, Vector2i(roundi(tex.get_width() * k), roundi(tex.get_height() * k)))
		if reason == "requires":
			img.modulate = Color(1, 1, 1, 0.45)
		col.add_child(img)
	var desc := UiKit.label(description(id), 12)
	desc.theme_type_variation = "Dim"
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(desc)
	if reason == "requires":
		var req := UiKit.label("Needs " + _missing_chain(id), 12, Palette.BAD)
		req.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(req)
	if not built:
		var cost := Buildings.cost_for(id, run.faction)
		var cl := ResourceBar.new(13)
		for r in cost:
			if run.resources.get(r, 0) < int(cost[r]):
				cl.short[r] = true
		cl.show_values(cost, false)
		col.add_child(cl)
	var label: String = {"": "Build", "built": "Built", "today": "Tomorrow", "cost": "Can't afford",
		"busy": "Build", "requires": "Locked"}[reason]
	var btn := UiKit.button(label, _build_building.bind(id), 0)
	if reason == "":
		btn.theme_type_variation = "NavyButton"
	btn.disabled = reason != ""
	btn.clip_text = true
	col.add_child(btn)
	card.set_meta("button", btn)
	return card


## A built dwelling whose upgrade isn't: the base creature, the upgraded one, the upgrade's cost and button.
func _upgrade_card(id: String, up_id: String, card: Control, col: VBoxContainer, name_l: Label) -> Control:
	name_l.text = Buildings.display_name(id, run.faction) + "  ✓"
	var base := Buildings.dwelling_unit(id, run.faction)
	var up := Buildings.upgraded_unit(up_id, run.faction)
	var pics := HBoxContainer.new()
	pics.name = "Picture"
	pics.alignment = BoxContainer.ALIGNMENT_CENTER
	pics.custom_minimum_size = Vector2(0, 66)
	for u: String in [base, up]:
		var tex := UnitSprites.get_texture(u)
		var img := TextureRect.new()
		img.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		img.custom_minimum_size = Vector2(62, 64)
		if tex != null:
			var k := minf(60.0 / tex.get_width(), 62.0 / tex.get_height())
			img.texture = UnitSprites.get_scaled(u, Vector2i(roundi(tex.get_width() * k), roundi(tex.get_height() * k)))
		pics.add_child(img)
		if u == base:
			pics.add_child(UiKit.label("→", 16))
	col.add_child(pics)
	var a := UnitDB.get_type(base)
	var b := UnitDB.get_type(up)
	var desc := UiKit.label("Upgrade to %s: %d/%d att/def (was %d/%d), %d health (was %d)." % [
		UiKit.plural(b.name), b.attack, b.defense, a.attack, a.defense, b.hp, a.hp], 12)
	desc.theme_type_variation = "Dim"
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(desc)
	var reason := run.build_block_reason(up_id)
	var cost := Buildings.cost_for(up_id, run.faction)
	var cl := ResourceBar.new(13)
	for r in cost:
		if run.resources.get(r, 0) < int(cost[r]):
			cl.short[r] = true
	cl.show_values(cost, false)
	col.add_child(cl)
	var label: String = {"": "Upgrade", "today": "Tomorrow", "cost": "Can't afford", "busy": "Upgrade"}.get(reason, "Upgrade")
	var btn := UiKit.button(label, _build_building.bind(up_id), 0)
	if reason == "":
		btn.theme_type_variation = "NavyButton"
	btn.disabled = reason != ""
	btn.clip_text = true
	btn.tooltip_text = "%s → %s: the dwelling recruits %s from now on, and your %s can be upgraded on the Recruit tab." % [
		a.name, b.name, UiKit.plural(b.name), UiKit.plural(a.name)]
	col.add_child(btn)
	card.set_meta("button", btn)
	card.set_meta("id", up_id)
	return card


## The missing requirements, nearest first: "Barracks → Stables".
func _missing_chain(id: String) -> String:
	var chain: Array[String] = []
	var cur := id
	for _i in 8:
		var miss := ""
		for r in Buildings.get_def(cur)["requires"]:
			if not run.is_built(r):
				miss = r
				break
		if miss == "":
			break
		chain.push_front(Buildings.display_name(miss, run.faction))
		cur = miss
	return " → ".join(chain)


func description(id: String) -> String:
	var u := run.town_unit(id)
	if u != "":
		var t := UnitDB.get_type(u)
		return "%s, tier %d: %d per week." % [UiKit.plural(t.name), t.tier, run.growth_of(u)]
	return Buildings.get_def(id).get("desc", "")


func _build_building(id: String) -> void:
	_focus_id = id
	run.build(id)
	Audio.play("buy")
	_refresh()


func _close() -> void:
	closed.emit()
	queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pad_cancel"):
		get_viewport().set_input_as_handled()
		_close()
	elif (event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_LEFT_SHOULDER) \
			or (event is InputEventKey and event.pressed and event.keycode == KEY_Q):
		get_viewport().set_input_as_handled()
		_cycle_tab(-1)
	elif (event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_RIGHT_SHOULDER) \
			or (event is InputEventKey and event.pressed and event.keycode == KEY_E):
		get_viewport().set_input_as_handled()
		_cycle_tab(1)
