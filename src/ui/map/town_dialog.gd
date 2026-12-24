class_name TownDialog
extends Control
## The town screen: build (one building per day, from anywhere), recruit (hero at town),
## trade (Marketplace). Emits `closed` and frees itself.

signal closed

var run: RunState
var _res_label: ResourceBar
var _info_label: Label
var _income_bar: ResourceBar
var _grid: GridContainer
var _btn_recruit: Button
var _btn_market: Button
var _focus_id := ""  # building to keep focused across refreshes


static func open(parent: Node, p_run: RunState) -> TownDialog:
	var d := TownDialog.new()
	d.run = p_run
	d.add_to_group("modal")
	d._build()
	parent.add_child(d)
	return d


func hero_at_town() -> bool:
	var t := run.town()
	return maxi(absi(t.pos.x - run.hero.pos.x), absi(t.pos.y - run.hero.pos.y)) <= 1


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
	p.custom_minimum_size = Vector2(900, 0)
	center.add_child(p)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	p.add_child(box)
	var t := UiKit.label("Town — %s" % run.faction.capitalize(), 22, Palette.ATTACK_FROM)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t)
	_res_label = ResourceBar.new(14, Palette.TEXT_DIM)
	_res_label.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(_res_label)
	var info_row := HBoxContainer.new()
	info_row.alignment = BoxContainer.ALIGNMENT_CENTER
	info_row.add_theme_constant_override("separation", 6)
	info_row.add_child(UiKit.label("Income", 14))
	_income_bar = ResourceBar.new(14)
	info_row.add_child(_income_bar)
	_info_label = UiKit.label("", 14)
	info_row.add_child(_info_label)
	box.add_child(info_row)
	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.add_theme_constant_override("h_separation", 8)
	_grid.add_theme_constant_override("v_separation", 6)
	box.add_child(_grid)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	_btn_recruit = UiKit.button("Recruit", _open_recruit, 160)
	_btn_market = UiKit.button("Marketplace", _open_market, 160)
	row.add_child(_btn_recruit)
	row.add_child(_btn_market)
	row.add_child(UiKit.button("Done", _close, 140))
	box.add_child(row)
	_refresh()


func _refresh() -> void:
	for c in _grid.get_children():
		c.queue_free()
	_res_label.show_values(run.resources)
	var income := run.town_income()
	_income_bar.show_values(income, false)
	_info_label.text = "per day.   %s" % [
		"You have already built today." if run.built_today() else "You can build one building per day."]
	var focus: Control = null
	var first_buildable: Control = null
	for id in Buildings.all_ids():
		var card := _card(id)
		_grid.add_child(card)
		var btn: Button = card.get_meta("button")
		if id == _focus_id:
			focus = btn
		if first_buildable == null and not btn.disabled:
			first_buildable = btn
	_btn_recruit.disabled = not hero_at_town()
	_btn_recruit.tooltip_text = "" if hero_at_town() else "Your hero must be at the town to recruit."
	_btn_recruit.text = "Recruit" if hero_at_town() else "Recruit (hero away)"
	_btn_market.visible = run.is_built("market")
	if focus == null or focus.disabled:
		focus = first_buildable
	if focus == null:
		focus = _btn_recruit if not _btn_recruit.disabled else null
	if focus != null:
		UiKit.focus_later(focus)


func _card(id: String) -> Control:
	var reason := run.build_block_reason(id)
	var built := reason == "built"
	var card := UiKit.panel(Palette.PANEL.lightened(0.06) if built else Palette.PANEL)
	card.custom_minimum_size = Vector2(436, 0)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	card.add_child(row)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 0)
	col.add_child(UiKit.label(Buildings.display_name(id, run.faction), 15,
		Palette.ATTACK_FROM if built else Palette.TEXT))
	var desc := UiKit.label(description(id), 12, Palette.TEXT_DIM)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size = Vector2(290, 0)
	col.add_child(desc)
	if reason == "requires":
		col.add_child(UiKit.label("Requires " + _missing(id), 12, Color("#ff7a5a")))
	if not built:
		var cost := Buildings.cost_for(id, run.faction)
		var cl := ResourceBar.new(12)
		for r in cost:
			if run.resources.get(r, 0) < int(cost[r]):
				cl.short[r] = true
		cl.show_values(cost, false)
		col.add_child(cl)
	row.add_child(col)
	var label: String = {"": "Build", "built": "Built", "today": "Tomorrow", "cost": "Can't afford",
		"busy": "Build", "requires": "Locked"}[reason]
	var btn := UiKit.button(label, _build_building.bind(id), 120)
	btn.disabled = reason != ""
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn.clip_text = true
	row.add_child(btn)
	card.set_meta("button", btn)
	return card


func _missing(id: String) -> String:
	for r in Buildings.get_def(id)["requires"]:
		if not run.is_built(r):
			return Buildings.display_name(r, run.faction)
	return ""


func description(id: String) -> String:
	var u := Buildings.dwelling_unit(id, run.faction)
	if u != "":
		var t := UnitDB.get_type(u)
		return "Recruit %s (tier %d): %d per week." % [UiKit.plural(t.name), t.tier, run.growth_of(u)]
	return Buildings.get_def(id).get("desc", "")


func _build_building(id: String) -> void:
	_focus_id = id
	run.build(id)
	_refresh()


func _open_recruit() -> void:
	var d := RecruitDialog.open(self, run, run.town_id, "Recruit")
	d.closed.connect(_refresh)


func _open_market() -> void:
	var d := MarketDialog.open(self, run)
	d.closed.connect(_refresh)


func _close() -> void:
	closed.emit()
	queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pad_cancel"):
		get_viewport().set_input_as_handled()
		_close()
