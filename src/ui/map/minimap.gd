class_name Minimap
extends Control
## The minimap texture (one pixel per tile, nearest-filtered) with the camera's view rectangle.
## Emits `jump(world_pos)` when clicked / dragged.

signal jump(world_pos: Vector2)

var texture: Texture2D
var map_size := Vector2i(1, 1)
## The camera's visible rectangle, in map tiles.
var view_tiles := Rect2()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func _rect() -> Rect2:
	var s := minf(size.x / map_size.x, size.y / map_size.y)
	var sz := Vector2(map_size) * s
	return Rect2((size - sz) / 2.0, sz)


func _draw() -> void:
	if texture == null:
		return
	var r := _rect()
	draw_rect(r.grow(3), Color("#3a2c1e"))
	draw_texture_rect(texture, r, false)
	var s := r.size.x / map_size.x
	var v := Rect2(r.position + view_tiles.position * s, view_tiles.size * s).intersection(r)
	draw_rect(v, Color(1, 1, 1, 0.9), false, 1.5)


func _gui_input(ev: InputEvent) -> void:
	var press: bool = ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT
	var drag: bool = ev is InputEventMouseMotion and (ev.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0
	if press or drag:
		var r := _rect()
		var frac: Vector2 = ((ev.position - r.position) / r.size).clamp(Vector2.ZERO, Vector2.ONE)
		jump.emit(frac * Vector2(map_size) * MapView.T)
		accept_event()
