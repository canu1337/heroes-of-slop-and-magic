class_name ResourceBar
extends HBoxContainer
## A row of resource icons with amounts, e.g. the top bar or a cost. Hover an icon for its name.
##   bar.show_values(run.resources)            all resources, zeros included
##   bar.show_values(cost, false)               only the resources present (a cost / income)
## `values` keeps what was last shown (tests read it).

var values: Dictionary = {}
var font_size := 15
var color := Palette.TEXT
## Amounts shown in this colour instead when `short` has them (can't afford).
var short: Dictionary = {}


func _init(p_font_size := 15, p_color := Palette.TEXT) -> void:
	font_size = p_font_size
	color = p_color
	add_theme_constant_override("separation", 4)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func show_values(res: Dictionary, all := true) -> void:
	values = res.duplicate()
	for c in get_children():
		remove_child(c)
		c.queue_free()
	var keys := Economy.resources() if all else Economy.resources().filter(func(r): return res.has(r))
	for k in res:  # anything not a known resource still shows, at the end
		if not keys.has(k):
			keys.append(k)
	var first := true
	for r in keys:
		if not first:
			var gap := Control.new()
			gap.custom_minimum_size = Vector2(font_size * 0.6, 0)
			gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(gap)
		first = false
		var icon := ResourceIcon.new(r, font_size + 5)
		add_child(icon)
		var l := UiKit.label(str(res.get(r, 0)), font_size, Color("#ff7a5a") if short.has(r) else color)
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(l)


## Plain-text form for logs / messages, e.g. "1000 gold, 2 wood".
func as_text() -> String:
	return UiKit.cost_text(values)
