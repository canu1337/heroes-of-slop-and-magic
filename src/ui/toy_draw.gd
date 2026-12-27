class_name ToyDraw
extends RefCounted
## Draws a toy sprite standing on the ground: soft cast shadow (light from the upper left, so it falls
## a little back and right), a darker contact shadow under the base, then the sprite pre-shrunk to exact
## screen pixels (UnitSprites.get_scaled_path) and anchored on its feet (UnitSprites.foot_x).
## Seen from slightly above, a base's footprint sits above the sprite's bottom edge, so the sprite's
## bottom goes in the front half of the shadow: `foot` is the shadow's centre.


## What draw() paints: everything, or only the shadows / only the sprite. A scene full of toys draws
## all shadows first, then all sprites: shadows lie under every toy (also the neighbours'), and the
## renderer batches runs of untextured shadows / same-texture sprites into few draw calls.
enum { ALL, SHADOWS, SPRITES }

## When not null, every sprite drawn is noted here: [path, size in local units] -> true (MapView uses it
## to scale ahead for the next zoom level).
static var seen = null


## Returns the drawn size in local units.
static func draw(ci: CanvasItem, path: String, foot: Vector2, height: float, max_w: float,
		tint := Color.WHITE, flip := false, shadow := true, parts := ALL, batch: TriBatch = null,
		lift := 0.0, lean := 0.0) -> Vector2:
	var tex := UnitSprites.load_path(path)
	if tex == null:
		return Vector2.ZERO
	var size := tex.get_size() * minf(height / tex.get_height(), max_w / tex.get_width())
	if seen != null and parts != SHADOWS:
		seen[[path, size]] = true
	var scale := ci.get_screen_transform().get_scale().abs()
	var px := Vector2i((size * scale).round())
	size = Vector2(px) / scale
	var ry := clampf(size.x * 0.16, 3.0, 12.0)
	var bottom := foot + Vector2(0, ry * 0.55)
	if shadow and parts != SPRITES:
		# Soft edges (hard-edged, the two read as two separate shadows on light ground, e.g. sand): the
		# fade runs across the old hard edge, solid inside ~0.8x, clear at 1.25x.
		var own := batch == null
		var tb := TriBatch.new() if own else batch
		tb.soft_ellipse(foot + Vector2(size.x * 0.06, -ry * 0.15), Vector2(size.x * 0.48, ry * 1.05) * 1.25, Color(0, 0, 0, 0.36), 0.36)
		tb.soft_ellipse(bottom - Vector2(0, ry * 0.35), Vector2(size.x * 0.34, ry * 0.5) * 1.3, Color(0, 0, 0, 0.42), 0.4)
		if own:
			tb.flush(ci)
	if parts == SHADOWS:
		return size
	var fx := UnitSprites.foot_x(path)
	var f := -1.0 if flip else 1.0
	# `lift` raises the toy off the ground (its shadows stay), `lean` tilts it around its feet (radians, clockwise).
	ci.draw_set_transform((bottom - Vector2(0, lift)).round(), lean, Vector2(f, 1))
	# 1 px transparent border: the map draws with texture repeat on, so an edge must never wrap onto opaque pixels.
	var pad := Vector2.ONE / scale
	ci.draw_texture_rect(UnitSprites.get_scaled_path(path, px, 1),
		Rect2(Vector2(-size.x * fx, -size.y).round() - pad, size + pad * 2), false, tint)
	ci.draw_set_transform(Vector2.ZERO)
	return size


## A filled ellipse; added to `batch` instead when given (drawn later in one call).
static func ellipse(ci: CanvasItem, c: Vector2, r: Vector2, col: Color, batch: TriBatch = null) -> void:
	var pts := PackedVector2Array()
	for i in 24:
		var a := TAU * i / 24
		pts.append(c + Vector2(cos(a) * r.x, sin(a) * r.y))
	if batch != null:
		batch.polygon(pts, col)
	else:
		ci.draw_colored_polygon(pts, col)
