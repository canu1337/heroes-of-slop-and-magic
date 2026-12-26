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
	ToyDraw.draw(self, BattlefieldArt.prop_path(prop_id), Vector2(0, StackToken.FOOT_Y),
		radius * BattlefieldArt.prop_size(prop_id), radius * 1.9)
