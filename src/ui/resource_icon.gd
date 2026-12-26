class_name ResourceIcon
extends Control
## One resource icon (assets/icons/icon_res_*.png, or ResourceIcons.draw for unknown ones); tooltip = its name.

var res: String


func _init(p_res := "gold", px := 20) -> void:
	res = p_res
	custom_minimum_size = Vector2(px, px)
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tooltip_text = p_res.capitalize()
	mouse_filter = Control.MOUSE_FILTER_PASS


func _draw() -> void:
	# The board-game icon (assets/icons/icon_res_<res>.png), at exact screen pixels; vector fallback.
	var px := int(minf(size.x, size.y))
	var path := "res://assets/icons/icon_res_%s.png" % res
	if px > 0 and ResourceLoader.exists(path):
		var tex := UnitSprites.get_scaled_path(path, Vector2i(px, px))
		draw_texture(tex, ((size - Vector2(px, px)) / 2.0).round())
		return
	ResourceIcons.draw(self, res, size / 2.0, minf(size.x, size.y))
