class_name ToyDraw
extends RefCounted
## Draws a toy sprite standing on the ground: soft cast shadow (light from the upper left, so it falls
## a little back and right), a darker contact shadow under the base, then the sprite pre-shrunk to exact
## screen pixels (UnitSprites.get_scaled_path) and anchored on its feet (UnitSprites.foot_x).
## Seen from slightly above, a base's footprint sits above the sprite's bottom edge, so the sprite's
## bottom goes in the front half of the shadow: `foot` is the shadow's centre.


## Returns the drawn size in local units.
static func draw(ci: CanvasItem, path: String, foot: Vector2, height: float, max_w: float,
		tint := Color.WHITE, flip := false, shadow := true) -> Vector2:
	var tex := UnitSprites.load_path(path)
	if tex == null:
		return Vector2.ZERO
	var size := tex.get_size() * minf(height / tex.get_height(), max_w / tex.get_width())
	var scale := ci.get_screen_transform().get_scale().abs()
	var px := Vector2i((size * scale).round())
	size = Vector2(px) / scale
	var ry := clampf(size.x * 0.16, 3.0, 12.0)
	var bottom := foot + Vector2(0, ry * 0.55)
	if shadow:
		ellipse(ci, foot + Vector2(size.x * 0.06, -ry * 0.15), Vector2(size.x * 0.48, ry * 1.05), Color(0, 0, 0, 0.26))
		ellipse(ci, bottom - Vector2(0, ry * 0.35), Vector2(size.x * 0.34, ry * 0.5), Color(0, 0, 0, 0.3))
	var fx := UnitSprites.foot_x(path)
	var f := -1.0 if flip else 1.0
	ci.draw_set_transform(bottom.round(), 0.0, Vector2(f, 1))
	ci.draw_texture_rect(UnitSprites.get_scaled_path(path, px), Rect2(Vector2(-size.x * fx, -size.y).round(), size), false, tint)
	ci.draw_set_transform(Vector2.ZERO)
	return size


static func ellipse(ci: CanvasItem, c: Vector2, r: Vector2, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 24:
		var a := TAU * i / 24
		pts.append(c + Vector2(cos(a) * r.x, sin(a) * r.y))
	ci.draw_colored_polygon(pts, col)
