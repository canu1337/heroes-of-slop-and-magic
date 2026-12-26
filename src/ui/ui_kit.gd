class_name UiKit
extends RefCounted
## Small helpers to build placeholder UI in code.


## A cardboard card (UiTheme); `variation`: "", "Inset", "Selected", "RibbonNavy", "RibbonRed", "Bare".
static func panel(variation := "") -> PanelContainer:
	var p := PanelContainer.new()
	p.theme_type_variation = variation
	return p


## The wooden bedroom floor, tiled, filling its parent (behind every screen).
static func floor_bg() -> FloorBg:
	return FloorBg.new()


## `col` overrides the theme colour (leave it out to keep the theme's / the type variation's).
static func label(text := "", size := 15, col := Color.TRANSPARENT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	if col.a > 0.0:
		l.add_theme_color_override("font_color", col)
	return l


static func button(text: String, cb: Callable, min_w := 120.0, focusable := true) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_w, 34)
	b.focus_mode = Control.FOCUS_ALL if focusable else Control.FOCUS_NONE
	b.pressed.connect(cb)
	return b


static func resource_text(res: Dictionary, keys: Array = []) -> String:
	var parts := []
	for r in (keys if not keys.is_empty() else Economy.resources()):
		if res.get(r, 0) != 0 or keys.is_empty():
			parts.append("%s %d" % [r.capitalize(), res.get(r, 0)])
	return "   ".join(parts)


static func cost_text(cost: Dictionary) -> String:
	var parts := []
	for r in cost:
		parts.append("%d %s" % [cost[r], r])
	return ", ".join(parts)


## Vague army size, as scouts would report it.
static func count_word(n: int) -> String:
	if n < 5:
		return "A few"
	if n < 10:
		return "Several"
	if n < 20:
		return "A pack of"
	if n < 50:
		return "Lots of"
	if n < 100:
		return "A horde of"
	return "A throng of"


static func count_range(n: int) -> String:
	for b in [[1, 4], [5, 9], [10, 19], [20, 49], [50, 99]]:
		if n <= b[1]:
			return "%d–%d" % b
	return "100+"


static func plural(n: String) -> String:
	if n.ends_with("s"):
		return n
	if n.ends_with("man"):
		return n.substr(0, n.length() - 3) + "men"
	if n.ends_with("y") and not n.ends_with("ey"):
		return n.substr(0, n.length() - 1) + "ies"
	if n.ends_with("f"):
		return n.substr(0, n.length() - 1) + "ves"
	return n + "s"


## grab_focus at the end of the frame, if the control still exists and is in the tree.
static func focus_later(c: Control) -> void:
	var ref: WeakRef = weakref(c)  # a captured Control that gets freed would log an error
	var cb := func() -> void:
		var ctl := ref.get_ref() as Control
		if ctl != null and ctl.is_inside_tree() and ctl.is_visible_in_tree():
			ctl.grab_focus()
	cb.call_deferred()


## A UI icon from assets/icons (icon_<name>.png), Lanczos-scaled to `px` screen pixels.
static func icon(name: String, px := 20) -> TextureRect:
	var r := TextureRect.new()
	r.texture = icon_texture(name, px)
	r.custom_minimum_size = Vector2(px, px)
	r.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


static func icon_texture(name: String, px := 20) -> Texture2D:
	return UnitSprites.get_scaled_path("res://assets/icons/icon_%s.png" % name, Vector2i(px, px))


## Icon + value, e.g. a sword and "3". Hover shows `tip`.
static func stat(icon_name: String, text: String, tip := "", size := 15) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 4)
	h.add_child(icon(icon_name, size + 5))
	var l := label(text, size)
	l.name = "Value"
	h.add_child(l)
	h.tooltip_text = tip
	h.mouse_filter = Control.MOUSE_FILTER_PASS
	return h


## The standard dialog look (docs/UI.md): `owner` fills the screen over a dimmed board, with a
## cardboard card under a ribbon header (`ribbon`: "RibbonNavy" / "RibbonRed") and a × close button
## when `on_close` is valid. Returns the card's content column; the header label is meta "title".
static func dialog_frame(owner: Control, title: String, width: float, on_close := Callable(),
		ribbon := "RibbonNavy") -> VBoxContainer:
	owner.set_anchors_preset(Control.PRESET_FULL_RECT)
	owner.mouse_filter = Control.MOUSE_FILTER_STOP
	# A card slides out when the dialog shows, and is put down when it goes.
	owner.tree_entered.connect(func() -> void:
		if owner.visible:
			Audio.play("ui_open"))
	owner.visibility_changed.connect(func() -> void:
		if owner.is_inside_tree():
			Audio.play("ui_open" if owner.visible else "ui_close"))
	owner.tree_exiting.connect(func() -> void:  # closed by freeing it (most dialogs)
		if owner.visible and owner.is_visible_in_tree():
			Audio.play("ui_close"))
	var dim := ColorRect.new()
	dim.color = Color(0.08, 0.04, 0.0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_PASS  # clicks outside the card reach `owner`
	owner.add_child(dim)
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_PASS
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	owner.add_child(center)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", -10)
	center.add_child(outer)
	var rib := panel(ribbon)
	rib.z_index = 1
	rib.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var rrow := HBoxContainer.new()
	rrow.add_theme_constant_override("separation", 12)
	var t := label(title, 20)
	t.theme_type_variation = "Header"
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.custom_minimum_size.x = 200
	rrow.add_child(t)
	rib.add_child(rrow)
	outer.add_child(rib)
	var card := panel()
	card.add_theme_stylebox_override("panel", UiTheme.box("card", 14, UiTheme.CARD_PAD, Vector4(20, 24, 20, 16)))
	card.custom_minimum_size = Vector2(width, 0)
	outer.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	card.add_child(box)
	if on_close.is_valid():
		var x := button("×", on_close, 0, false)
		InputHints.bind_tooltip(x, "Close", ["Esc", "B"])
		x.custom_minimum_size = Vector2(34, 30)
		x.add_theme_font_size_override("font_size", 20)
		x.name = "Close"
		# Top-right corner of the card (an overlay filling the card's content area).
		var corner := Control.new()
		corner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(corner)
		x.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		x.offset_left = -22
		x.offset_right = 16
		x.offset_top = -40
		x.offset_bottom = -8
		corner.add_child(x)
		box.set_meta("close", x)
	box.set_meta("title", t)
	return box


## A row of buttons aligned right (the primary action last, bottom-right).
static func action_row(buttons: Array) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override("separation", 10)
	for b in buttons:
		row.add_child(b)
	return row
