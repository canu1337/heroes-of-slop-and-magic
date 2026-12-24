class_name RecruitDialog
extends Control
## Recruit creatures from a town or dwelling. Emits `closed` and frees itself.

signal closed

var run: RunState
var object_id: int
var _amounts: Dictionary = {}  # unit -> chosen amount
var _rows: VBoxContainer
var _res_label: ResourceBar
var _title: String


static func open(parent: Node, p_run: RunState, p_object_id: int, title: String) -> RecruitDialog:
	var d := RecruitDialog.new()
	d.run = p_run
	d.object_id = p_object_id
	d._title = title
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
	p.custom_minimum_size = Vector2(820, 0)
	center.add_child(p)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	p.add_child(box)
	var t := UiKit.label(_title, 22, Palette.ATTACK_FROM)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t)
	_res_label = ResourceBar.new(14, Palette.TEXT_DIM)
	_res_label.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(_res_label)
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 6)
	box.add_child(_rows)
	var close := UiKit.button("Done", _close, 140)
	var crow := HBoxContainer.new()
	crow.alignment = BoxContainer.ALIGNMENT_CENTER
	crow.add_child(close)
	box.add_child(crow)
	_refresh()


func _refresh() -> void:
	for c in _rows.get_children():
		c.queue_free()
	_res_label.show_values(run.resources)
	var pool := run.recruit_pool(object_id)
	var units := pool.keys()
	units.sort_custom(func(a, b): return UnitDB.get_type(a).tier < UnitDB.get_type(b).tier)
	var first_focus: Control = null
	for u in units:
		var t := UnitDB.get_type(u)
		var maxn := run.max_recruitable(object_id, u)
		var amount: int = clampi(_amounts.get(u, maxn), 0, maxn)
		_amounts[u] = amount
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var info := UiKit.label("%s  (T%d)\nAtt %d  Def %d  Dmg %d–%d  HP %d  Spd %d%s" % [
			t.name, t.tier, t.attack, t.defense, t.dmg_min, t.dmg_max, t.hp, t.speed,
			("  Shots %d" % t.shots) if t.shots > 0 else ""], 14)
		info.custom_minimum_size = Vector2(300, 0)
		row.add_child(info)
		var cost := VBoxContainer.new()
		cost.custom_minimum_size = Vector2(170, 0)
		cost.add_theme_constant_override("separation", 0)
		var price := ResourceBar.new(14, Palette.TEXT_DIM)
		price.show_values(run.unit_cost(u), false)
		cost.add_child(price)
		cost.add_child(UiKit.label("Available: %d" % pool[u], 14, Palette.TEXT_DIM))
		row.add_child(cost)
		var minus := UiKit.button("−", _change.bind(u, -1), 34)
		var amt := UiKit.label(str(amount), 16)
		amt.custom_minimum_size = Vector2(40, 0)
		amt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var plus := UiKit.button("+", _change.bind(u, 1), 34)
		var buy := UiKit.button("Recruit", _buy.bind(u), 100)
		buy.disabled = amount <= 0
		for c in [minus, amt, plus, buy]:
			row.add_child(c)
		_rows.add_child(row)
		if first_focus == null and not buy.disabled:
			first_focus = buy
	if units.is_empty():
		_rows.add_child(UiKit.label("Nothing to recruit here.", 15, Palette.TEXT_DIM))
	if first_focus != null:
		UiKit.focus_later(first_focus)


func _change(u: String, delta: int) -> void:
	_amounts[u] = clampi(_amounts.get(u, 0) + delta, 0, run.max_recruitable(object_id, u))
	_refresh()


func _buy(u: String) -> void:
	run.recruit(object_id, u, _amounts.get(u, 0))
	_amounts.erase(u)
	_refresh()


func _close() -> void:
	closed.emit()
	queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pad_cancel"):
		get_viewport().set_input_as_handled()
		_close()
