class_name PropToken
extends Node2D
## A toy terrain prop standing on an obstacle hex. Lives among the StackTokens (y-sorted with them),
## so a figure behind a tree is partly hidden by it. Origin = hex centre, like StackToken.

var prop_id: String
var radius: float


func setup(p_prop: String, p_radius: float) -> void:
	prop_id = p_prop
	radius = p_radius
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR


func _draw() -> void:
	var path := BattlefieldArt.prop_path(prop_id)
	var tex := UnitSprites.load_path(path)
	if tex == null:
		return
	var h := radius * BattlefieldArt.prop_size(prop_id)
	var size := tex.get_size() * minf(h / tex.get_height(), radius * 1.9 / tex.get_width())
	var scale := get_screen_transform().get_scale().abs()
	var px := Vector2i((size * scale).round())
	size = Vector2(px) / scale
	# Seen from slightly above, the base's footprint is centred above the sprite's bottom edge:
	# the shadow is centred on the hex's foot line and the prop's bottom sits in its front half.
	var foot := Vector2(0, StackToken.FOOT_Y)
	var ry := radius * 0.22
	var bottom := foot + Vector2(0, ry * 0.55)
	# Cast shadow (light from the upper left: falls a little back and right), then contact shadow.
	_ellipse(foot + Vector2(size.x * 0.06, -ry * 0.15), Vector2(size.x * 0.48, ry * 1.05), Color(0, 0, 0, 0.26))
	_ellipse(bottom - Vector2(0, ry * 0.35), Vector2(size.x * 0.34, ry * 0.5), Color(0, 0, 0, 0.3))
	draw_texture_rect(UnitSprites.get_scaled_path(path, px), Rect2((bottom - Vector2(size.x * UnitSprites.foot_x(path), size.y)).round(), size), false)


func _ellipse(c: Vector2, r: Vector2, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 24:
		var a := TAU * i / 24
		pts.append(c + Vector2(cos(a) * r.x, sin(a) * r.y))
	draw_colored_polygon(pts, col)
