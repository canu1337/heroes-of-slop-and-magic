class_name UiKit
extends RefCounted
## Small helpers to build placeholder UI in code.


## A cardboard card (UiTheme); `variation`: "", "Inset", "Selected", "RibbonNavy", "RibbonRed", "Bare".
static func panel(variation := "") -> PanelContainer:
	var p := PanelContainer.new()
	p.theme_type_variation = variation
	return p


## The wooden bedroom floor, tiled, filling its parent (behind every screen).
static func floor_bg() -> TextureRect:
	var r := TextureRect.new()
	r.texture = UiTheme.floor_texture()
	r.stretch_mode = TextureRect.STRETCH_TILE
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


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
