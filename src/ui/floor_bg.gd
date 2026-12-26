class_name FloorBg
extends Control
## The wooden bedroom floor behind a screen, tiled. `origin` is where texture (0, 0) lands, in this
## control's coordinates: the map screen keeps it on the map's world origin, so the floor seen
## through unexplored tiles and the floor around the UI cards are one floor that scrolls with the map.

var texture: Texture2D
var origin := Vector2.ZERO:
	set(v):
		if v != origin:
			origin = v
			queue_redraw()


func _init() -> void:
	texture = UiTheme.floor_texture()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED


func _draw() -> void:
	if texture == null:
		return
	var ts := texture.get_size()
	var phase := Vector2(fposmod(origin.x, ts.x), fposmod(origin.y, ts.y))
	draw_texture_rect(texture, Rect2(phase - ts, size + ts * 2.0), true)
