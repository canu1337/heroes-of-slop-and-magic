class_name UiKit
extends RefCounted
## Small helpers to build placeholder UI in code.


static func panel(bg := Palette.PANEL) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = Palette.PANEL_BORDER
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	sb.set_content_margin_all(10)
	p.add_theme_stylebox_override("panel", sb)
	return p


static func label(text := "", size := 15, col := Palette.TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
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
