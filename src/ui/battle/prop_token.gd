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
	var feet := Vector2(0, StackToken.FOOT_Y + 4)
	# Contact shadow, then the prop.
	var pts := PackedVector2Array()
	for i in 20:
		var a := TAU * i / 20
		pts.append(feet + Vector2(cos(a) * size.x * 0.42, sin(a) * radius * 0.2))
	draw_colored_polygon(pts, Color(0, 0, 0, 0.28))
	draw_texture_rect(UnitSprites.get_scaled_path(path, px), Rect2((feet - Vector2(size.x / 2, size.y)).round(), size), false)
