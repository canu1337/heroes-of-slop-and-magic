class_name ResourceIcon
extends Control
## One resource icon (ResourceIcons.draw); tooltip = the resource's name.

var res: String


func _init(p_res := "gold", px := 20) -> void:
	res = p_res
	custom_minimum_size = Vector2(px, px)
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tooltip_text = p_res.capitalize()
	mouse_filter = Control.MOUSE_FILTER_PASS


func _draw() -> void:
	ResourceIcons.draw(self, res, size / 2.0, minf(size.x, size.y))
