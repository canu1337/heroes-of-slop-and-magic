class_name ArmyDialog
extends Control
## Army management: pick a slot, then another to move / swap / merge; split or dismiss.
## Slot order is battle deployment order (top to bottom). Emits `closed`.

signal closed

var run: RunState
var selected := -1
var _slots: HBoxContainer
var _info: Label
var _btn_split: Button
var _btn_dismiss: Button
var _dismiss_armed := false
var _artifacts: Label


static func open(parent: Node, p_run: RunState) -> ArmyDialog:
	var d := ArmyDialog.new()
	d.run = p_run
	d.add_to_group("modal")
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
	center.add_child(p)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	p.add_child(box)
	var t := UiKit.label("Army", 22, Palette.ATTACK_FROM)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t)
	var sub := UiKit.label("Slots deploy top to bottom on the battlefield. Pick a stack, then a slot "
		+ "to move it there (same creatures merge).", 13, Palette.TEXT_DIM)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(sub)
	_slots = HBoxContainer.new()
	_slots.add_theme_constant_override("separation", 8)
	_slots.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(_slots)
	_info = UiKit.label("", 14)
	_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_info)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	_btn_split = UiKit.button("Split in half", _split, 150)
	_btn_dismiss = UiKit.button("Dismiss", _dismiss, 150)
	row.add_child(_btn_split)
	row.add_child(_btn_dismiss)
	row.add_child(UiKit.button("Done", _close, 140))
	box.add_child(row)
	box.add_child(UiKit.label("Artifacts (%d / %d)" % [run.hero.artifacts.size(), Artifacts.slots()], 18, Palette.ATTACK_FROM))
	_artifacts = UiKit.label(artifacts_text(run.hero), 14)
	box.add_child(_artifacts)
	_refresh()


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
		b.custom_minimum_size = Vector2(150, 110)
		b.toggle_mode = true
		b.button_pressed = i == selected
		if e == null:
			b.text = "Slot %d\n—\nempty" % (i + 1)
		else:
			var t := UnitDB.get_type(e["unit"])
			b.text = "Slot %d\n%s\n×%d\nAtt %d  Def %d  HP %d" % [i + 1, t.name, e["count"], t.attack, t.defense, t.hp]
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
