class_name MarketDialog
extends Control
## Marketplace: sell or buy one or five of each non-gold resource. Emits `closed`.

signal closed
signal changed  ## resources changed (a page inside the town screen: it refreshes its resource bar)

var run: RunState
var _res_label: ResourceBar
var _rows: VBoxContainer
var _focus_key := ""
var embedded := false
var _box: VBoxContainer


static func open(parent: Node, p_run: RunState) -> MarketDialog:
	var d := MarketDialog.new()
	d.run = p_run
	d.add_to_group("modal")
	d._build()
	parent.add_child(d)
	return d


## Built as a tab page inside another dialog (the town's Market tab).
static func page(p_run: RunState) -> MarketDialog:
	var d := MarketDialog.new()
	d.run = p_run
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
		_box = UiKit.dialog_frame(self, "Marketplace", 640, _close)
	var rates := Buildings.market_rates()
	var sub := UiKit.label("Sell any resource for %d gold, buy one for %d gold." % [rates["sell"], rates["buy"]], 14)
	sub.theme_type_variation = "Dim"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_box.add_child(sub)
	_res_label = ResourceBar.new(15)
	_res_label.alignment = BoxContainer.ALIGNMENT_CENTER
	_box.add_child(_res_label)
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 6)
	_box.add_child(_rows)
	if not embedded:
		_box.add_child(UiKit.action_row([UiKit.button("Done", _close, 140)]))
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
	if focus != null and not focus.disabled and is_visible_in_tree():
		UiKit.focus_later(focus)


func _trade(res: String, n: int) -> void:
	_focus_key = "%s%d" % [res, n]
	if n < 0:
		run.market_sell(res, -n)
	else:
		run.market_buy(res, n)
	Audio.play("buy")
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
