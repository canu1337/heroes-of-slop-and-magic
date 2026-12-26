class_name MapView
extends Node2D
## Draws the adventure map: terrain, roads, decorations, objects, fog, hero, path preview, cursor.
## Local coordinates: tile (x, y) occupies [x*T, (x+1)*T) x [y*T, (y+1)*T).

const T := 48.0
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
## Terrain surface look: assets/terrain/<style>/<terrain>.png — "felt" (user pick 2026-12-26: craft felt
## pieces with stitched seams where terrains meet); "" = flat colours. The rug / plastic-tile code paths
## were tried and are kept only for comparison (their textures were removed).
var terrain_style := "felt"
static var dev_terrain_style := ""
const TEX_SIZE := 384.0  # terrain textures cover 8 x 8 tiles
var _hero_face := 1.0  # +1 right / -1 left: the hero toy looks where it last moved
var _hero_last_x := 0.0


static func tile_center(p: Vector2i) -> Vector2:
	return Vector2(p.x + 0.5, p.y + 0.5) * T


static func pixel_to_tile(local: Vector2) -> Vector2i:
	return Vector2i(floori(local.x / T), floori(local.y / T))


func bind(p_run: RunState) -> void:
	run = p_run
	if dev_terrain_style != "":
		terrain_style = dev_terrain_style
	hero_draw_pos = tile_center(run.hero.pos)
	_hero_last_x = hero_draw_pos.x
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
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	if terrain_style == "tile":
		draw_rect(Rect2(Vector2(x0, y0) * T, Vector2(x1 - x0 + 1, y1 - y0 + 1) * T), Color("#2a2118"))
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			_draw_tile(m, Vector2i(x, y))
	if terrain_style == "rug":
		for y in range(y0, y1 + 1):
			for x in range(x0, x1 + 1):
				_blend_edges(m, Vector2i(x, y))
	elif terrain_style == "felt":
		for y in range(y0, y1 + 1):
			for x in range(x0, x1 + 1):
				_stitch_edges(m, Vector2i(x, y))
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


func _terrain_tex(t: int) -> Texture2D:
	return UnitSprites.load_path("res://assets/terrain/%s/%s.png" % [terrain_style, MapArt.terrain_name(t)])


## Where tile p samples its terrain texture (world-aligned, so neighbours of one terrain join up;
## plastic tiles are separate pieces, so each gets its own random patch).
func _tex_region(p: Vector2i) -> Rect2:
	var o := Vector2(fposmod(p.x * T, TEX_SIZE), fposmod(p.y * T, TEX_SIZE))
	if terrain_style == "tile":
		o = Vector2(floorf(_hash(p) * 8.0), floorf(_hash(p + Vector2i(11, 5)) * 8.0)) * T
	return Rect2(o, Vector2(T, T))


func _draw_tile(m: AdventureMap, p: Vector2i) -> void:
	var r := Rect2(Vector2(p) * T, Vector2(T, T))
	var tex: Texture2D = _terrain_tex(m.terrain_at(p)) if terrain_style != "" else null
	if tex != null:
		if terrain_style == "tile":
			# A molded plastic tile: inset (dark gaps show the board), lit bevel top-left, shade bottom-right.
			var water := m.terrain_at(p) == AdventureMap.Terrain.WATER
			var tr := r.grow(-1.5 if not water else -2.5)
			draw_texture_rect_region(tex, tr, _tex_region(p))
			draw_line(tr.position, tr.position + Vector2(tr.size.x, 0), Color(1, 1, 1, 0.28), 2.0)
			draw_line(tr.position, tr.position + Vector2(0, tr.size.y), Color(1, 1, 1, 0.2), 2.0)
			draw_line(tr.end, tr.end - Vector2(tr.size.x, 0), Color(0, 0, 0, 0.3), 2.0)
			draw_line(tr.end, tr.end - Vector2(0, tr.size.y), Color(0, 0, 0, 0.25), 2.0)
		else:
			draw_texture_rect_region(tex, r, _tex_region(p))
		return
	var c: Color = TERRAIN_COL[m.terrain_at(p)]
	c = c.lightened((_hash(p) - 0.5) * 0.08)
	draw_rect(r, c)
	if m.terrain_at(p) == AdventureMap.Terrain.WATER:
		var y := r.position.y + T * (0.3 + 0.4 * _hash(p + Vector2i(7, 3)))
		draw_line(Vector2(r.position.x + 10, y), Vector2(r.position.x + T - 14, y), c.lightened(0.25), 2.0)


const BLEND_W := 14.0


## Rug: soft printed transitions — each edge next to another terrain fades that terrain in.
func _blend_edges(m: AdventureMap, p: Vector2i) -> void:
	var t := m.terrain_at(p)
	var r := Rect2(Vector2(p) * T, Vector2(T, T))
	for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var n := p + d
		if not m.in_bounds(n) or m.terrain_at(n) == t:
			continue
		var tex := _terrain_tex(m.terrain_at(n))
		if tex == null:
			continue
		var reg := _tex_region(p)
		var e0: Vector2
		var e1: Vector2
		match d:
			Vector2i(1, 0): e0 = Vector2(r.end.x, r.position.y); e1 = r.end
			Vector2i(-1, 0): e0 = r.position; e1 = Vector2(r.position.x, r.end.y)
			Vector2i(0, 1): e0 = Vector2(r.position.x, r.end.y); e1 = r.end
			_: e0 = r.position; e1 = Vector2(r.end.x, r.position.y)
		var inward := -Vector2(d) * BLEND_W
		var pts := PackedVector2Array([e0, e1, e1 + inward, e0 + inward])
		var uvs := PackedVector2Array()
		for q in pts:
			uvs.append((reg.position + (q - r.position)) / TEX_SIZE)
		var cols := PackedColorArray([Color(1, 1, 1, 0.5), Color(1, 1, 1, 0.5), Color(1, 1, 1, 0), Color(1, 1, 1, 0)])
		draw_polygon(pts, cols, uvs, tex)


## Felt: a dashed stitch along every edge where two pieces of felt (terrains) meet.
func _stitch_edges(m: AdventureMap, p: Vector2i) -> void:
	var t := m.terrain_at(p)
	var r := Rect2(Vector2(p) * T, Vector2(T, T))
	for d: Vector2i in [Vector2i(1, 0), Vector2i(0, 1)]:
		var n := p + d
		if not m.in_bounds(n) or m.terrain_at(n) == t:
			continue
		var a: Vector2 = Vector2(r.end.x, r.position.y) if d.x == 1 else Vector2(r.position.x, r.end.y)
		var b := r.end
		draw_line(a, b, Color(0, 0, 0, 0.35), 3.0)  # the seam between the two pieces
		var off := Vector2(-4, 0) if d.x == 1 else Vector2(0, -4)
		var dir := (b - a).normalized()
		var k := 3.0
		while k < T - 3.0:
			draw_line(a + dir * k + off, a + dir * (k + 5.0) + off, Color(1, 0.97, 0.88, 0.75), 1.5)
			draw_line(a + dir * k - off, a + dir * (k + 5.0) - off, Color(1, 0.97, 0.88, 0.75), 1.5)
			k += 9.0


func _draw_road(m: AdventureMap, p: Vector2i) -> void:
	var center := tile_center(p)
	var felt := terrain_style == "felt"
	var rc := Color("#c9a46a") if felt else Color("#a8875a")
	var halves: Array[Vector2] = []
	for d in AdventureMap.DIRS:
		var n := p + d
		# Diagonals only when the two orthogonal tiles aren't both road (avoids thick knots).
		if d.x != 0 and d.y != 0 and (m.is_road(p + Vector2i(d.x, 0)) or m.is_road(p + Vector2i(0, d.y))):
			continue
		if m.in_bounds(n) and m.is_road(n):
			halves.append((center + tile_center(n)) / 2.0)
	if felt:
		# A strip of tan felt: darker cut edge, then the strip, then a running stitch down the middle.
		draw_circle(center, 8.0, rc.darkened(0.35))
		for h in halves:
			draw_line(center, h, rc.darkened(0.35), 15.0)
	draw_circle(center, 6.0, rc)
	for h in halves:
		draw_line(center, h, rc, 11.0 if felt else 12.0)
	if felt:
		for h in halves:
			var dir := (h - center).normalized()
			var len := center.distance_to(h)
			var k := 2.0
			while k < len - 1.0:
				draw_line(center + dir * k, center + dir * minf(k + 4.0, len), Color(1, 0.96, 0.85, 0.85), 1.5)
				k += 8.0


## Ground point of a toy standing on tile p (the shadow's centre), a little below the tile centre.
static func tile_foot(p: Vector2i) -> Vector2:
	return tile_center(p) + Vector2(0, T * 0.28)


## Draws the toy for kind[:variant] on tile p. False if it has no art (caller draws the vector shape).
func _toy(kind: String, variant: String, p: Vector2i, tint := Color.WHITE, flip := false, offset := Vector2.ZERO, scale := 1.0) -> bool:
	var spr := MapArt.sprite(kind, variant)
	if spr.is_empty():
		return false
	ToyDraw.draw(self, spr["path"], tile_foot(p) + offset, spr["h"] * T * scale, spr["w"] * T * scale, tint, flip)
	return true


func _draw_deco(p: Vector2i, d: int) -> void:
	var c := tile_center(p)
	var tn := MapArt.terrain_name(run.map.terrain_at(p))
	match d:
		AdventureMap.Deco.TREE:
			# Two toy trees per tile (a small grove), jittered so forests don't look like a grid.
			var j := Vector2(_hash(p) * 8.0 - 4.0, _hash(p + Vector2i(3, 1)) * 4.0 - 2.0)
			if _toy("tree", tn, p, Color.WHITE, _hash(p) > 0.5, Vector2(-9, -9) + j, 0.85):
				_toy("tree", tn, p, Color.WHITE, _hash(p + Vector2i(1, 0)) > 0.5, Vector2(9, 1) + j, 0.95)
				return
		AdventureMap.Deco.MOUNTAIN:
			# Size and position jitter so mountain chains don't read as a row of copies.
			var k := 0.86 + 0.24 * _hash(p + Vector2i(5, 9))
			var jm := Vector2(_hash(p + Vector2i(2, 7)) * 8.0 - 4.0, _hash(p + Vector2i(9, 2)) * 4.0 - 2.0)
			if _toy("mountain", tn, p, Color.WHITE, _hash(p) > 0.5, jm, k):
				return
		AdventureMap.Deco.ROCK:
			if _toy("rock", tn, p, Color.WHITE, _hash(p) > 0.5, Vector2.ZERO, 0.85 + 0.3 * _hash(p + Vector2i(4, 4))):
				return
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
	if _draw_object_toy(o):
		return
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
			ResourceIcons.draw(self, o.data["res"], c + Vector2(0, -12), 18.0)
			if o.data["owner"] == 0:
				_flag(c + Vector2(14, -14), Palette.SIDE[0])
		"resource":
			draw_circle(c + Vector2(0, 10), 13.0, Color(0, 0, 0, 0.25))
			ResourceIcons.draw(self, o.data["res"], c + Vector2(0, 2), 28.0)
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


## Toy version of a map object; false if it has no art.
func _draw_object_toy(o: MapObject) -> bool:
	var used := Color(0.55, 0.55, 0.6)  # visited shrines / towers look spent
	var c := tile_center(o.pos)
	match o.kind:
		"town":
			return _toy("town", str(o.data.get("faction", "")), o.pos)
		"fortress":
			return _toy("fortress", "", o.pos)
		"mine":
			if not _toy("mine", str(o.data["res"]), o.pos):
				return false
			if o.data["owner"] == 0:
				_flag(c + Vector2(13, -22), Palette.SIDE[0])
			return true
		"resource":
			return _toy("resource", str(o.data["res"]), o.pos)
		"chest":
			return _toy("chest", "", o.pos)
		"shrine":
			return _toy("shrine", "", o.pos, used if run.hero.visited.has(o.id) else Color.WHITE)
		"mage_tower":
			return _toy("mage_tower", "", o.pos, used if run.hero.visited.has(o.id) else Color.WHITE)
		"dwelling":
			return _toy("dwelling", "", o.pos)
		"artifact":
			var rar: String = Artifacts.get_def(o.data["artifact"])["rarity"]
			if MapArt.sprite("artifact").is_empty():
				return false
			ToyDraw.ellipse(self, tile_foot(o.pos), Vector2(T * 0.42, T * 0.16), Color(Palette.RARITY[rar], 0.55))
			return _toy("artifact", "", o.pos)
		"monster":
			var t := UnitDB.get_type(o.data["unit"])
			var path := UnitSprites.unit_path(t.id)
			if UnitSprites.load_path(path) == null:
				return false
			# Monster stacks face left (towards the hero's side of most approaches) and grow with tier.
			ToyDraw.draw(self, path, tile_foot(o.pos), T * (0.85 + 0.08 * t.tier), T * 1.3, Color.WHITE, true)
			return true
	return false


func _flag(at: Vector2, col: Color) -> void:
	draw_line(at, at + Vector2(0, 16), Color("#2a2a2a"), 2.0)
	draw_colored_polygon(PackedVector2Array([at, at + Vector2(12, 4), at + Vector2(0, 8)]), col)


func _draw_hero() -> void:
	var c := hero_draw_pos
	if absf(c.x - _hero_last_x) > 0.5:
		_hero_face = signf(c.x - _hero_last_x)
		_hero_last_x = c.x
	var spr := MapArt.sprite("hero", run.faction)
	if not spr.is_empty():
		ToyDraw.draw(self, spr["path"], c + Vector2(0, T * 0.28), spr["h"] * T, spr["w"] * T, Color.WHITE, _hero_face < 0.0)
		return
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
