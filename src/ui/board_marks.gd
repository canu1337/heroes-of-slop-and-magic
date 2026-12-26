class_name BoardMarks
extends RefCounted
## Board-game markers drawn on the map and the battle mat: round cardboard tokens (path steps,
## destination) and a cut-out cardboard arrow (attack direction). Ink outline, soft drop shadow.

const SHADOW := Color(0.1, 0.05, 0.0, 0.32)
const OUTLINE := Color("#3a2c1e")


## A round token at `c`; `text` (e.g. days) is printed on it.
static func token(ci: CanvasItem, c: Vector2, radius: float, fill: Color, text := "", font_size := 12) -> void:
	ci.draw_circle(c + Vector2(1.2, 2.2), radius + 0.5, SHADOW, true, -1.0, true)
	ci.draw_circle(c, radius, OUTLINE, true, -1.0, true)
	ci.draw_circle(c, radius - 1.6, fill, true, -1.0, true)
	ci.draw_arc(c + Vector2(-radius * 0.15, -radius * 0.2), radius * 0.55, PI * 1.05, PI * 1.55, 6,
		Color(1, 1, 1, 0.45), maxf(1.0, radius * 0.16), true)
	if text != "":
		var font := UiTheme.font(650)
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		ci.draw_string(font, c + Vector2(-w / 2.0, font_size * 0.36), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, OUTLINE)


## A chunky cut-out arrow from `a` to `b` (tip at b).
static func arrow(ci: CanvasItem, a: Vector2, b: Vector2, fill: Color, width := 9.0) -> void:
	var dir := (b - a).normalized()
	var n := dir.orthogonal()
	var head := width * 1.5
	var neck := b - dir * head * 1.1
	var pts := PackedVector2Array([a + n * width / 2, neck + n * width / 2, neck + n * head, b,
		neck - n * head, neck - n * width / 2, a - n * width / 2])
	var sh := PackedVector2Array()
	for p in pts:
		sh.append(p + Vector2(1.5, 2.5))
	ci.draw_colored_polygon(sh, SHADOW)
	ci.draw_colored_polygon(pts, fill)
	var outline := pts.duplicate()
	outline.append(pts[0])
	ci.draw_polyline(outline, OUTLINE, 2.0, true)
