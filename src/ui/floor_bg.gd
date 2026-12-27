class_name FloorBg
extends Control
## The wooden bedroom floor behind a screen, tiled. `origin` is where texture (0, 0) lands, in this
## control's coordinates: the map screen keeps it on the map's world origin, so the floor seen
## through unexplored tiles and the floor around the UI cards are one floor that scrolls with the map.

var texture: Texture2D
## Scale of the planks (the map screen's zoom), so the floor zooms with the map.
var zoom := 1.0:
	set(v):
		if v != zoom:
			zoom = v
			queue_redraw()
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
	var tz := ts * zoom
	var phase := Vector2(fposmod(origin.x, tz.x), fposmod(origin.y, tz.y))
	draw_set_transform(phase - tz, 0.0, Vector2(zoom, zoom))
	draw_texture_rect(texture, Rect2(Vector2.ZERO, size / zoom + ts * 2.0), true)
	draw_set_transform(Vector2.ZERO)
