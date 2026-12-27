class_name TriBatch
extends RefCounted
## Collects untextured shapes (polygons, rects, antialiased lines) into one triangle list and draws
## them with a single RenderingServer call: Godot issues one draw call per polygon / antialiased
## line, so a map's hundreds of stitches and shadows cost hundreds of calls otherwise.
## Shapes keep their order (later ones blend over earlier ones). Coordinates are the canvas item's
## local ones at the current draw transform (identity where used).

var _pts := PackedVector2Array()
var _cols := PackedColorArray()
var _idx := PackedInt32Array()


func is_empty() -> bool:
	return _idx.is_empty()


## A convex polygon (triangle fan from its first point).
func polygon(pts: PackedVector2Array, col: Color) -> void:
	var base := _pts.size()
	for p in pts:
		_pts.append(p)
		_cols.append(col)
	for i in range(1, pts.size() - 1):
		_idx.append_array([base, base + i, base + i + 1])


## An ellipse that fades out at its edge: solid inside r * (1 - feather), clear at r (n points round).
func soft_ellipse(c: Vector2, r: Vector2, col: Color, feather := 0.4, n := 24) -> void:
	var base := _pts.size()
	_pts.append(c)
	_cols.append(col)
	var clear := Color(col, 0.0)
	for i in n:
		var u := Vector2(cos(TAU * i / n), sin(TAU * i / n))
		_pts.append(c + u * r * (1.0 - feather))
		_cols.append(col)
		_pts.append(c + u * r)
		_cols.append(clear)
	for i in n:
		var a := base + 1 + i * 2
		var b := base + 1 + ((i + 1) % n) * 2
		_idx.append_array([base, a, b, a, a + 1, b + 1, a, b + 1, b])


func rect(r: Rect2, col: Color) -> void:
	polygon(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]), col)


## A line `width` px wide with a 1 px feathered edge on both sides (matches draw_line(..., true)).
func line(a: Vector2, b: Vector2, col: Color, width := 2.0) -> void:
	var d := b - a
	if d.length_squared() < 0.0001:
		return
	var n := d.normalized().orthogonal()
	var h := width / 2.0 - 0.15  # solid core, then a 1 px fade (as Godot's antialiased lines)
	var f := width / 2.0 + 0.85
	var clear := Color(col, 0.0)
	var base := _pts.size()
	# Rows across the line: outer edge (clear), inner edge (solid), inner edge (solid), outer edge (clear).
	for off: float in [-f, -h, h, f]:
		_pts.append(a + n * off)
		_pts.append(b + n * off)
		_cols.append(clear if absf(off) == f else col)
		_cols.append(clear if absf(off) == f else col)
	for row in 3:
		var i := base + row * 2
		_idx.append_array([i, i + 1, i + 3, i, i + 3, i + 2])


func polyline(pts: PackedVector2Array, col: Color, width := 2.0) -> void:
	for i in range(1, pts.size()):
		line(pts[i - 1], pts[i], col, width)


## Everything collected so far, to replay later with put() (the batch is emptied).
func take() -> Array:
	var out := [_pts, _cols, _idx]
	_pts = PackedVector2Array()
	_cols = PackedColorArray()
	_idx = PackedInt32Array()
	return out


## Appends shapes saved with take().
func put(saved: Array) -> void:
	var base := _pts.size()
	_pts.append_array(saved[0])
	_cols.append_array(saved[1])
	if base == 0:
		_idx.append_array(saved[2])
	else:
		for i: int in saved[2]:
			_idx.append(base + i)


## Draws everything collected on `ci` (call inside its _draw) and empties the batch.
func flush(ci: CanvasItem) -> void:
	if not _idx.is_empty():
		RenderingServer.canvas_item_add_triangle_array(ci.get_canvas_item(), _idx, _pts, _cols)
	_pts = PackedVector2Array()
	_cols = PackedColorArray()
	_idx = PackedInt32Array()
