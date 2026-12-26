class_name Pips
extends Control
## A row of round pips, `filled` of `count` (days of the week, upgrade tiers).

var count := 7
var filled := 0
var on_color := Palette.CREAM
var off_color := Color(1, 1, 1, 0.22)
var radius := 5.0


func _init(p_count := 7, p_radius := 5.0) -> void:
	count = p_count
	radius = p_radius
	custom_minimum_size = Vector2(count * radius * 2.8, radius * 2 + 2)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_filled(n: int) -> void:
	filled = n
	queue_redraw()


func _draw() -> void:
	var step := radius * 2.8
	var x0 := (size.x - step * count) / 2.0 + step / 2.0
	for i in count:
		var c := Vector2(x0 + i * step, size.y / 2.0)
		draw_circle(c, radius, on_color if i < filled else off_color)
		draw_arc(c, radius, 0, TAU, 16, Color(0, 0, 0, 0.35), 1.0, true)
