class_name MarketDialog
extends Control
## Marketplace: sell or buy one or five of each non-gold resource. Emits `closed`.

signal closed

var run: RunState
var _res_label: ResourceBar
var _rows: VBoxContainer
var _focus_key := ""


static func open(parent: Node, p_run: RunState) -> MarketDialog:
	var d := MarketDialog.new()
	d.run = p_run
	d.add_to_group("modal")
	d._build()
	parent.add_child(d)
	return d


func _build() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.45)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var p := UiKit.panel()
	p.custom_minimum_size = Vector2(640, 0)
	center.add_child(p)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	p.add_child(box)
	var t := UiKit.label("Marketplace", 22, Palette.ATTACK_FROM)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t)
	var rates := Buildings.market_rates()
	var sub := UiKit.label("Sell for %d gold, buy for %d gold." % [rates["sell"], rates["buy"]], 14, Palette.TEXT_DIM)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(sub)
	_res_label = ResourceBar.new(14)
	_res_label.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(_res_label)
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 6)
	box.add_child(_rows)
	var crow := HBoxContainer.new()
	crow.alignment = BoxContainer.ALIGNMENT_CENTER
	crow.add_child(UiKit.button("Done", _close, 140))
	box.add_child(crow)
	_refresh()


func _refresh() -> void:
	for c in _rows.get_children():
		c.queue_free()
	_res_label.show_values(run.resources)
	var focus: Button = null
	for r in Economy.resources():
		if r == "gold":
			continue
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var name := HBoxContainer.new()
		name.custom_minimum_size = Vector2(150, 0)
		name.add_child(ResourceIcon.new(r, 22))
		name.add_child(UiKit.label(" %s (%d)" % [r.capitalize(), run.resources[r]], 15))
		row.add_child(name)
		for spec in [["Sell 1", -1], ["Sell 5", -5], ["Buy 1", 1], ["Buy 5", 5]]:
			var n: int = spec[1]
			var b := UiKit.button(spec[0], _trade.bind(r, n), 100)
			b.disabled = run.resources[r] < -n if n < 0 else run.resources["gold"] < n * int(Buildings.market_rates()["buy"])
			row.add_child(b)
			if "%s%d" % [r, n] == _focus_key:
				focus = b
		_rows.add_child(row)
	if focus != null and not focus.disabled:
		UiKit.focus_later(focus)


func _trade(res: String, n: int) -> void:
	_focus_key = "%s%d" % [res, n]
	if n < 0:
		run.market_sell(res, -n)
	else:
		run.market_buy(res, n)
	_refresh()


func _close() -> void:
	closed.emit()
	queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pad_cancel"):
		get_viewport().set_input_as_handled()
		_close()
