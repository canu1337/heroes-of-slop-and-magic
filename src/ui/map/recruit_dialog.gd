class_name RecruitDialog
extends Control
## Recruit creatures from a town or dwelling. Emits `closed` and frees itself.
## `open()` shows it as a dialog (dwellings on the map); `page()` builds it as a tab page inside
## another dialog (the town's Recruit tab): no frame, no Done button, no own Escape handling.

signal closed
signal changed  ## resources / army changed (a page inside the town screen: it refreshes its resource bar)

const SPRITE := Vector2(64, 64)

var run: RunState
var object_id: int
var embedded := false
var _amounts: Dictionary = {}  # unit -> chosen amount
var _rows: VBoxContainer
var _res_label: ResourceBar
var _title: String
var _box: VBoxContainer


static func open(parent: Node, p_run: RunState, p_object_id: int, title: String) -> RecruitDialog:
	var d := RecruitDialog.new()
	d.run = p_run
	d.object_id = p_object_id
	d._title = title
	d._build()
	parent.add_child(d)
	return d


static func page(p_run: RunState, p_object_id: int) -> RecruitDialog:
	var d := RecruitDialog.new()
	d.run = p_run
	d.object_id = p_object_id
	d.embedded = true
	d._build()
	return d


func _get_minimum_size() -> Vector2:
	return _box.get_combined_minimum_size() if embedded and _box != null else Vector2.ZERO


func _build() -> void:
	if embedded:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_box = VBoxContainer.new()
		_box.set_anchors_preset(Control.PRESET_FULL_RECT)
		_box.add_theme_constant_override("separation", 10)
		_box.minimum_size_changed.connect(update_minimum_size)
		add_child(_box)
	else:
		_box = UiKit.dialog_frame(self, _title, 820, _close)
		_res_label = ResourceBar.new(15)
		_res_label.alignment = BoxContainer.ALIGNMENT_CENTER
		_box.add_child(_res_label)
	if run.by_caravan(object_id):
		var note := UiKit.label("Your hero is away: recruits go by caravan, +%d%% gold, and join on day %d (%d day(s) on the road)." % [
			roundi(float(Buildings.caravan()["fee"]) * 100), run.day + run.caravan_days(), run.caravan_days()], 14)
		note.name = "CaravanNote"
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_box.add_child(note)
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 6)
	_box.add_child(_rows)
	if not embedded:
		_box.add_child(UiKit.action_row([UiKit.button("Done", _close, 140)]))
	_refresh()


func _refresh() -> void:
	for c in _rows.get_children():
		c.queue_free()
	if _res_label != null:
		_res_label.show_values(run.resources)
	var pool := run.recruit_pool(object_id)
	var units := pool.keys()
	units.sort_custom(func(a, b): return UnitDB.get_type(a).tier < UnitDB.get_type(b).tier)
	var first_focus: Control = null
	for u in units:
		var row := _row(u, pool[u])
		_rows.add_child(row)
		var buy: Button = row.get_meta("buy")
		if first_focus == null and not buy.disabled:
			first_focus = buy
	if units.is_empty():
		var l := UiKit.label("Nothing to recruit here.", 15)
		l.theme_type_variation = "Dim"
		_rows.add_child(l)
	# Town upgrades for the troops the hero brought (only at the town itself).
	if object_id == run.town_id:
		for i in run.hero.army.size():
			var why := run.upgrade_block_reason(i)
			if why == "" or why == "cost":
				var row := _upgrade_row(i, why)
				_rows.add_child(row)
				if first_focus == null and why == "":
					first_focus = row.get_meta("buy")
	if first_focus != null and is_visible_in_tree():
		UiKit.focus_later(first_focus)


func _row(u: String, available: int) -> Control:
	var t := UnitDB.get_type(u)
	var maxn := run.max_recruitable(object_id, u)
	var amount: int = clampi(_amounts.get(u, maxn), 0, maxn)
	_amounts[u] = amount
	var card := UiKit.panel("Inset")
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	card.add_child(row)
	var img := TextureRect.new()
	img.custom_minimum_size = SPRITE
	img.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	var tex := UnitSprites.get_texture(u)
	if tex != null:
		var k := minf(SPRITE.x / tex.get_width(), SPRITE.y / tex.get_height())
		img.texture = UnitSprites.get_scaled(u, Vector2i(roundi(tex.get_width() * k), roundi(tex.get_height() * k)))
	row.add_child(img)
	var info := VBoxContainer.new()
	info.custom_minimum_size = Vector2(250, 0)
	info.add_theme_constant_override("separation", 2)
	info.alignment = BoxContainer.ALIGNMENT_CENTER
	var name_l := UiKit.label("%s  · tier %d" % [t.name, t.tier], 16)
	name_l.theme_type_variation = "Title"
	info.add_child(name_l)
	var stats := HBoxContainer.new()
	stats.add_theme_constant_override("separation", 8)
	stats.add_child(UiKit.stat("attack", str(t.attack), "Attack", 13))
	stats.add_child(UiKit.stat("defense", str(t.defense), "Defense", 13))
	stats.add_child(UiKit.stat("damage", "%d–%d" % [t.dmg_min, t.dmg_max], "Damage", 13))
	stats.add_child(UiKit.stat("hp", str(t.hp), "Health", 13))
	stats.add_child(UiKit.stat("speed", str(t.speed), "Speed", 13))
	info.add_child(stats)
	if t.shots > 0 or not t.abilities.is_empty():
		var tags := ([("%d shots" % t.shots)] if t.shots > 0 else []) + Array(t.abilities).map(func(a): return str(a).replace("_", " "))
		var tl := UiKit.label(" · ".join(tags), 12)
		tl.theme_type_variation = "Dim"
		info.add_child(tl)
	row.add_child(info)
	var cost := VBoxContainer.new()
	cost.custom_minimum_size = Vector2(150, 0)
	cost.alignment = BoxContainer.ALIGNMENT_CENTER
	cost.add_theme_constant_override("separation", 2)
	var price := ResourceBar.new(14)
	price.show_values(run.recruit_cost(object_id, u), false)
	cost.add_child(price)
	var av := UiKit.label("%d available" % available, 13)
	av.theme_type_variation = "Dim"
	cost.add_child(av)
	row.add_child(cost)
	var minus := UiKit.button("−", _change.bind(u, -1), 36)
	var amt := UiKit.label(str(amount), 18)
	amt.custom_minimum_size = Vector2(42, 0)
	amt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var plus := UiKit.button("+", _change.bind(u, 1), 36)
	var buy := UiKit.button("Send" if run.by_caravan(object_id) else "Recruit", _buy.bind(u), 110)
	buy.theme_type_variation = "NavyButton"
	buy.disabled = amount <= 0
	for c in [minus, amt, plus, buy]:
		c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(c)
	card.set_meta("buy", buy)
	return card


func _upgrade_row(slot: int, why: String) -> Control:
	var e: Dictionary = run.hero.army[slot]
	var a := UnitDB.get_type(e["unit"])
	var b := UnitDB.get_type(UnitDB.upgrade_for(a.id))
	var n := int(e["count"])
	var card := UiKit.panel("Inset")
	card.name = "Upgrade%d" % slot
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	card.add_child(row)
	var img := TextureRect.new()
	img.custom_minimum_size = SPRITE
	img.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	var tex := UnitSprites.get_texture(b.id)
	if tex != null:
		var k := minf(SPRITE.x / tex.get_width(), SPRITE.y / tex.get_height())
		img.texture = UnitSprites.get_scaled(b.id, Vector2i(roundi(tex.get_width() * k), roundi(tex.get_height() * k)))
	row.add_child(img)
	var l := UiKit.label("Upgrade your %d %s to %s" % [n, UiKit.plural(a.name) if n != 1 else a.name, UiKit.plural(b.name) if n != 1 else b.name], 16)
	l.theme_type_variation = "Title"
	l.custom_minimum_size = Vector2(380, 0)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(l)
	var total := {}
	var each := run.upgrade_cost(a.id)
	for r in each:
		total[r] = int(each[r]) * n
	var price := ResourceBar.new(14)
	for r in total:
		if int(run.resources.get(r, 0)) < int(total[r]):
			price.short[r] = true
	price.show_values(total, false)
	price.custom_minimum_size = Vector2(150, 0)
	price.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(price)
	var buy := UiKit.button("Upgrade" if why == "" else "Can't afford", _upgrade.bind(slot), 130)
	buy.theme_type_variation = "NavyButton"
	buy.disabled = why != ""
	buy.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(buy)
	card.set_meta("buy", buy)
	return card


func _upgrade(slot: int) -> void:
	run.upgrade_slot(slot)
	Audio.play("buy")
	_refresh()
	changed.emit()


func _change(u: String, delta: int) -> void:
	_amounts[u] = clampi(_amounts.get(u, 0) + delta, 0, run.max_recruitable(object_id, u))
	_refresh()


func _buy(u: String) -> void:
	run.recruit(object_id, u, _amounts.get(u, 0))
	Audio.play("buy")
	_amounts.erase(u)
	_refresh()
	changed.emit()


func _close() -> void:
	closed.emit()
	queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if embedded:
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pad_cancel"):
		get_viewport().set_input_as_handled()
		_close()
