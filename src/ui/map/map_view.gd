class_name MapView
extends Node2D
## Draws the adventure map: terrain, roads, decorations, objects, fog, hero, path preview, cursor.
## Local coordinates: tile (x, y) occupies [x*T, (x+1)*T) x [y*T, (y+1)*T).

const T := 48.0
const RES_COL := {
	"gold": Color("#ffd24a"), "wood": Color("#9b6a3a"), "ore": Color("#9a9aa0"),
	"crystal": Color("#7fe3ff"), "ichor": Color("#7ddc4a"),
}
const TERRAIN_COL := {
	AdventureMap.Terrain.GRASS: Color("#557d34"), AdventureMap.Terrain.DIRT: Color("#7d6a42"),
	AdventureMap.Terrain.SAND: Color("#c2ad72"), AdventureMap.Terrain.SWAMP: Color("#4a5e40"),
	AdventureMap.Terrain.SNOW: Color("#dfe6ea"), AdventureMap.Terrain.WATER: Color("#2f5d8a"),
}

var run: RunState
var hero_draw_pos := Vector2.ZERO
var path: Array[Vector2i] = []
var path_costs: Array[int] = []
var cursor := Vector2i(-1, -1)
var show_cursor := false
## Visible area in local coordinates (set by the screen), to skip off-screen tiles.
var visible_rect := Rect2()


static func tile_center(p: Vector2i) -> Vector2:
	return Vector2(p.x + 0.5, p.y + 0.5) * T


static func pixel_to_tile(local: Vector2) -> Vector2i:
	return Vector2i(floori(local.x / T), floori(local.y / T))


func bind(p_run: RunState) -> void:
	run = p_run
	hero_draw_pos = tile_center(run.hero.pos)
	queue_redraw()


func _draw() -> void:
	if run == null:
		return
	var m := run.map
	var x0 := maxi(0, floori(visible_rect.position.x / T) - 1)
	var y0 := maxi(0, floori(visible_rect.position.y / T) - 1)
	var x1 := mini(m.width - 1, ceili(visible_rect.end.x / T) + 1)
	var y1 := mini(m.height - 1, ceili(visible_rect.end.y / T) + 1)
	var font := ThemeDB.fallback_font
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			_draw_tile(m, Vector2i(x, y))
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			if m.is_road(Vector2i(x, y)):
				_draw_road(m, Vector2i(x, y))
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var p := Vector2i(x, y)
			if not m.is_explored(p):
				continue
			var d := m.deco[m.idx(p)]
			if d != AdventureMap.Deco.NONE:
				_draw_deco(p, d)
			var o := m.object_at(p)
			if o != null:
				_draw_object(o, font)
	_draw_path()
	_draw_hero()
	# Fog on top
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var p := Vector2i(x, y)
			if not m.is_explored(p):
				draw_rect(Rect2(Vector2(p) * T, Vector2(T, T)), Color("#0b0d0a"))
	if show_cursor and m.in_bounds(cursor):
		draw_rect(Rect2(Vector2(cursor) * T + Vector2(2, 2), Vector2(T - 4, T - 4)), Color.WHITE, false, 2.5)


func _hash(p: Vector2i) -> float:
	var h := (p.x * 73856093) ^ (p.y * 19349663)
	return float(absi(h) % 1000) / 1000.0


func _draw_tile(m: AdventureMap, p: Vector2i) -> void:
	var r := Rect2(Vector2(p) * T, Vector2(T, T))
	var c: Color = TERRAIN_COL[m.terrain_at(p)]
	c = c.lightened((_hash(p) - 0.5) * 0.08)
	draw_rect(r, c)
	if m.terrain_at(p) == AdventureMap.Terrain.WATER:
		var y := r.position.y + T * (0.3 + 0.4 * _hash(p + Vector2i(7, 3)))
		draw_line(Vector2(r.position.x + 10, y), Vector2(r.position.x + T - 14, y), c.lightened(0.25), 2.0)


func _draw_road(m: AdventureMap, p: Vector2i) -> void:
	var center := tile_center(p)
	var rc := Color("#a8875a")
	draw_circle(center, 6.0, rc)
	for d in AdventureMap.DIRS:
		var n := p + d
		# Diagonals only when the two orthogonal tiles aren't both road (avoids thick knots).
		if d.x != 0 and d.y != 0 and (m.is_road(p + Vector2i(d.x, 0)) or m.is_road(p + Vector2i(0, d.y))):
			continue
		if m.in_bounds(n) and m.is_road(n):
			draw_line(center, (center + tile_center(n)) / 2.0, rc, 12.0)


func _draw_deco(p: Vector2i, d: int) -> void:
	var c := tile_center(p)
	match d:
		AdventureMap.Deco.TREE:
			for i in 3:
				var off := Vector2((i - 1) * 13.0, (i % 2) * 8.0 - 4.0) + Vector2(_hash(p + Vector2i(i, 0)) * 6 - 3, 0)
				var base := c + off + Vector2(0, 10)
				draw_rect(Rect2(base + Vector2(-2, -4), Vector2(4, 8)), Color("#4a3320"))
				draw_colored_polygon(PackedVector2Array([base + Vector2(-10, -2), base + Vector2(10, -2), base + Vector2(0, -26)]), Color("#1f4f25"))
		AdventureMap.Deco.MOUNTAIN:
			var b := c + Vector2(0, 16)
			draw_colored_polygon(PackedVector2Array([b + Vector2(-23, 0), b + Vector2(23, 0), b + Vector2(2, -36)]), Color("#6b6158"))
			draw_colored_polygon(PackedVector2Array([b + Vector2(-8, -24), b + Vector2(10, -24), b + Vector2(2, -36)]), Color("#e8e8e8"))
		AdventureMap.Deco.ROCK:
			draw_circle(c + Vector2(0, 6), 12.0, Color("#55524c"))
			draw_circle(c + Vector2(-3, 2), 9.0, Color("#77736a"))


func _draw_object(o: MapObject, font: Font) -> void:
	var c := tile_center(o.pos)
	match o.kind:
		"town":
			draw_rect(Rect2(c + Vector2(-20, -10), Vector2(40, 28)), Color("#c8c0b0"))
			for i in 4:
				draw_rect(Rect2(c + Vector2(-20 + i * 11, -16), Vector2(7, 6)), Color("#c8c0b0"))
			draw_rect(Rect2(c + Vector2(-6, 4), Vector2(12, 14)), Color("#3a2a1a"))
			_flag(c + Vector2(14, -16), Palette.SIDE[0])
		"fortress":
			draw_rect(Rect2(c + Vector2(-22, -14), Vector2(44, 32)), Color("#2a2228"))
			for i in 4:
				draw_rect(Rect2(c + Vector2(-22 + i * 12, -21), Vector2(8, 7)), Color("#2a2228"))
			draw_rect(Rect2(c + Vector2(-6, 2), Vector2(12, 16)), Color("#a02020"))
			_flag(c + Vector2(16, -21), Palette.SIDE[1])
		"monster":
			var t := UnitDB.get_type(o.data["unit"])
			draw_circle(c + Vector2(0, 14), 14.0, Color(0, 0, 0, 0.35))
			draw_rect(Rect2(c + Vector2(-9, -8), Vector2(18, 22)), Palette.SIDE[1])
			draw_circle(c + Vector2(0, -13), 7.0, Palette.SIDE[1])
			draw_string(font, c + Vector2(-T / 2, 8), StackToken._initials(t.name), HORIZONTAL_ALIGNMENT_CENTER, T, 12, Palette.TEXT)
		"mine":
			draw_arc(c + Vector2(0, 10), 14.0, PI, TAU, 12, Color("#3a3028"), 8.0)
			draw_rect(Rect2(c + Vector2(-10, 4), Vector2(20, 10)), Color("#151210"))
			draw_circle(c + Vector2(0, -10), 7.0, RES_COL[o.data["res"]])
			if o.data["owner"] == 0:
				_flag(c + Vector2(14, -14), Palette.SIDE[0])
		"resource":
			var col: Color = RES_COL[o.data["res"]]
			for i in 3:
				draw_circle(c + Vector2((i - 1) * 8, 8 - (i % 2) * 6), 7.0, col.darkened(0.15 * (i % 2)))
		"chest":
			draw_rect(Rect2(c + Vector2(-12, -4), Vector2(24, 16)), Color("#7a4e24"))
			draw_rect(Rect2(c + Vector2(-12, 1), Vector2(24, 3)), Color("#ffd24a"))
		"shrine":
			draw_colored_polygon(PackedVector2Array([c + Vector2(-8, 16), c + Vector2(8, 16), c + Vector2(4, -18), c + Vector2(-4, -18)]), Color("#8a5ac8"))
			draw_circle(c + Vector2(0, -20), 4.0, Color("#e0c8ff") if not run.hero.visited.has(o.id) else Color("#555555"))
		"artifact":
			var rar: String = Artifacts.get_def(o.data["artifact"])["rarity"]
			var col: Color = Palette.RARITY[rar]
			draw_circle(c + Vector2(0, 4), 13.0, Color(col, 0.25))
			draw_colored_polygon(PackedVector2Array([c + Vector2(0, -12), c + Vector2(9, 2),
				c + Vector2(0, 14), c + Vector2(-9, 2)]), col)
			draw_polyline(PackedVector2Array([c + Vector2(0, -12), c + Vector2(9, 2), c + Vector2(0, 14),
				c + Vector2(-9, 2), c + Vector2(0, -12)]), col.darkened(0.5), 1.5)
		"mage_tower":
			draw_rect(Rect2(c + Vector2(-8, -14), Vector2(16, 30)), Color("#5a4a8a"))
			draw_colored_polygon(PackedVector2Array([c + Vector2(-12, -14), c + Vector2(12, -14), c + Vector2(0, -30)]), Color("#3a2a6a"))
			draw_circle(c + Vector2(0, -4), 4.0, Palette.SPELL if not run.hero.visited.has(o.id) else Color("#555555"))
		"dwelling":
			draw_rect(Rect2(c + Vector2(-14, -2), Vector2(28, 18)), Color("#8a7a60"))
			draw_colored_polygon(PackedVector2Array([c + Vector2(-18, -2), c + Vector2(18, -2), c + Vector2(0, -20)]), Color("#30a0a0"))


func _flag(at: Vector2, col: Color) -> void:
	draw_line(at, at + Vector2(0, 16), Color("#2a2a2a"), 2.0)
	draw_colored_polygon(PackedVector2Array([at, at + Vector2(12, 4), at + Vector2(0, 8)]), col)


func _draw_hero() -> void:
	var c := hero_draw_pos
	draw_circle(c + Vector2(0, 16), 13.0, Color(0, 0, 0, 0.35))
	# Horse
	draw_rect(Rect2(c + Vector2(-14, 0), Vector2(28, 10)), Color("#6a4a2a"))
	draw_line(c + Vector2(-10, 10), c + Vector2(-10, 18), Color("#4a3018"), 3.0)
	draw_line(c + Vector2(10, 10), c + Vector2(10, 18), Color("#4a3018"), 3.0)
	draw_rect(Rect2(c + Vector2(10, -6), Vector2(8, 10)), Color("#6a4a2a"))
	# Rider
	draw_rect(Rect2(c + Vector2(-5, -14), Vector2(10, 14)), Palette.SIDE[0])
	draw_circle(c + Vector2(0, -18), 5.0, Color("#f0d0a0"))
	_flag(c + Vector2(-8, -30), Palette.SIDE[0])


func _draw_path() -> void:
	if path.size() < 2:
		return
	var mp := run.hero.move_points
	for i in range(1, path.size()):
		var today := path_costs[i] <= mp
		var col := Color("#7de07d") if today else Color("#e07d7d")
		var c := tile_center(path[i])
		if i == path.size() - 1:
			draw_circle(c, 9.0, Color.BLACK)
			draw_circle(c, 7.0, col)
		else:
			draw_circle(c, 5.0, Color.BLACK)
			draw_circle(c, 4.0, col)
