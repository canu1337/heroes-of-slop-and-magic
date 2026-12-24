class_name ResourceIcons
extends RefCounted
## Vector icons for the five resources, drawn in code (no image assets). One design is shared
## by the UI (ResourceIcon / ResourceBar) and the adventure map (piles and mines).

const COL := {
	"gold": Color("#ffd24a"), "wood": Color("#a8723e"), "ore": Color("#9a9aa6"),
	"crystal": Color("#7fe3ff"), "ichor": Color("#8ae04a"),
}
const OUTLINE := Color("#1a1610")


## Draws the icon for `res` centred on `c`, about `s` pixels tall, on any CanvasItem.
static func draw(ci: CanvasItem, res: String, c: Vector2, s: float) -> void:
	var k := s / 20.0  # designs are on a 20 px grid
	match res:
		"gold":  # three stacked coins
			for i in 3:
				var p := c + Vector2((i - 1) * 3.0, (1 - i) * 4.0 + 3.0) * k
				_ellipse(ci, p, Vector2(7.0, 3.6) * k, COL["gold"].darkened(0.35), OUTLINE, k)
				_ellipse(ci, p - Vector2(0, 1.6) * k, Vector2(7.0, 3.6) * k, COL["gold"], OUTLINE, k)
			ci.draw_circle(c + Vector2(1.5, -6.5) * k, 1.2 * k, Color(1, 1, 0.85))
		"wood":  # two logs
			for i in 2:
				var y := (i * 7.0 - 3.5) * k
				var x0 := (-7.0 + i * 2.0) * k
				var r := Rect2(c + Vector2(x0, y - 3.2 * k), Vector2(13.0 * k, 6.4 * k))
				ci.draw_rect(r, COL["wood"])
				ci.draw_rect(r, OUTLINE, false, maxf(1.0, k))
				var end := c + Vector2(x0 + 13.0 * k, y)
				ci.draw_circle(end, 3.3 * k, Color("#e0b47a"))
				ci.draw_arc(end, 3.3 * k, 0, TAU, 12, OUTLINE, maxf(1.0, k))
				ci.draw_circle(end, 1.1 * k, COL["wood"].darkened(0.3))
		"ore":  # a faceted rock
			var pts := _pts(c, k, [[-8, 5], [-6, -3], [-1, -7], [6, -5], [8, 3], [3, 7], [-5, 7]])
			ci.draw_colored_polygon(pts, COL["ore"])
			ci.draw_colored_polygon(_pts(c, k, [[-1, -7], [6, -5], [8, 3], [1, 0]]), COL["ore"].lightened(0.3))
			ci.draw_colored_polygon(_pts(c, k, [[-8, 5], [1, 0], [3, 7], [-5, 7]]), COL["ore"].darkened(0.3))
			_outline(ci, pts, k)
		"crystal":  # a cut gem
			var gem := _pts(c, k, [[0, -9], [7, -2], [0, 9], [-7, -2]])
			ci.draw_colored_polygon(gem, COL["crystal"])
			ci.draw_colored_polygon(_pts(c, k, [[0, -9], [7, -2], [0, -1]]), COL["crystal"].lightened(0.45))
			ci.draw_colored_polygon(_pts(c, k, [[-7, -2], [0, -1], [0, 9]]), COL["crystal"].darkened(0.3))
			_outline(ci, gem, k)
		"ichor":  # a drop
			var drop := PackedVector2Array()
			for i in 17:
				var a := PI * i / 16.0
				drop.append(c + Vector2(cos(a) * 6.5, sin(a) * 6.5 + 2.5) * k)
			drop.append(c + Vector2(0, -9) * k)
			ci.draw_colored_polygon(drop, COL["ichor"])
			_outline(ci, drop, k)
			ci.draw_circle(c + Vector2(-2.3, 2.0) * k, 1.6 * k, COL["ichor"].lightened(0.55))
		_:
			ci.draw_circle(c, 6.0 * k, Color.MAGENTA)


static func _pts(c: Vector2, k: float, xy: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in xy:
		out.append(c + Vector2(p[0], p[1]) * k)
	return out


static func _outline(ci: CanvasItem, pts: PackedVector2Array, k: float) -> void:
	var closed := pts.duplicate()
	closed.append(pts[0])
	ci.draw_polyline(closed, OUTLINE, maxf(1.0, k), true)


static func _ellipse(ci: CanvasItem, c: Vector2, r: Vector2, fill: Color, line: Color, k: float) -> void:
	var pts := PackedVector2Array()
	for i in 20:
		var a := TAU * i / 20.0
		pts.append(c + Vector2(cos(a) * r.x, sin(a) * r.y))
	ci.draw_colored_polygon(pts, fill)
	_outline(ci, pts, k)
