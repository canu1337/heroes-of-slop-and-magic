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
var hero_draw_pos := Vector2.ZERO:
	set(v):
		hero_draw_pos = v
		redraw_overlay()
## While walking: how high the hero toy is lifted off the felt (px; its shadow stays on the ground) and
## how far it leans into the step (radians, positive = forward).
var hero_hop := 0.0
var hero_lean := 0.0
## Caravans on the road (world positions, set by MapScreen from RunState.caravans), drawn as wagons.
var caravan_pos: Array[Vector2] = []
var path: Array[Vector2i] = []
## While the hero walks: the move points it had when it set off (the logic has already spent them, so
## colouring by what is left turned the dots ahead red), and how many path tiles it has walked so far
## (those dots are gone). -1 / 0 when standing.
var path_mp := -1
## While the hero walks: how objects on tiles it hasn't reached yet looked before the walk (the logic
## has already picked them up / flagged them), drawn instead of their current state. pos -> MapObject,
## null = nothing was there. MapScreen erases a tile as the hero reaches it.
var ghosts := {}
var _felt_key := 0
var _sprites_drawn := {}  # ToyDraw.seen of the last full redraw (prefetch_scale)
var _felt_corner_polys: Array = []  # [points, uvs, texture] per cut corner (see _draw)
var _felt_seam_tris: Array = []     # TriBatch.take() of the seams
var path_walked := 0
var path_costs: Array[int] = []
var cursor := Vector2i(-1, -1)
var show_cursor := false
## Visible area in local coordinates (set by the screen), to skip off-screen tiles.
var visible_rect := Rect2()
## Terrain surface: "felt" (user pick 2026-12-26) = craft felt pieces, assets/terrain/felt/<terrain>.png,
## with rounded hand-cut corners and stitched seams where terrains meet; "" = flat colours (dev / fallback).
## A printed rug and plastic tiles were tried and rejected.
var terrain_style := "felt"
static var dev_terrain_style := ""
var _tb := TriBatch.new()  # untextured shapes of the current pass, drawn in one call (TriBatch)
var _pass := ToyDraw.ALL  # which part of the toys _draw is painting (see ToyDraw)
const FLOOR := -1  # pseudo-terrain: no felt here (unexplored / off the map), the floor shows
const TEX_SIZE := 576.0  # terrain textures cover 12 x 12 tiles (a multiple of T: regions never wrap)
## Path, caravans, hero and cursor are drawn on this child node: they change often (hover, walking),
## and redrawing them must not redraw the whole map underneath. Call `redraw_overlay()` for them.
var overlay: Node2D
var _ci: CanvasItem = self  # where the overlay functions draw (the overlay node while it paints)
var _hero_face := 1.0  # +1 right / -1 left: the hero toy looks where it last moved
var _hero_last_x := 0.0


static func tile_center(p: Vector2i) -> Vector2:
	return Vector2(p.x + 0.5, p.y + 0.5) * T


static func pixel_to_tile(local: Vector2) -> Vector2i:
	return Vector2i(floori(local.x / T), floori(local.y / T))


func bind(p_run: RunState) -> void:
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED  # floor UVs in felt corners run past 1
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
	# Unexplored tiles are not drawn: the wooden floor behind the map (FloorBg, world-aligned) shows
	# through, as if the felt map were laid out as you explore.
	# Tiles grouped by terrain: consecutive draws of one texture batch into one draw call.
	var by_terrain := {}
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var p := Vector2i(x, y)
			if m.is_explored(p):
				var t := m.terrain_at(p)
				if not by_terrain.has(t):
					by_terrain[t] = []
				by_terrain[t].append(p)
	for t in by_terrain:
		for p: Vector2i in by_terrain[t]:
			_draw_tile(m, p)
	if terrain_style == "felt":
		# Corners and seams only change with exploration: built once, replayed on other redraws (they
		# were most of a full redraw's cost, which made zooming hang).
		var key := hash([x0, y0, x1, y1, m.explored, m.terrain, terrain_style])
		if key != _felt_key:
			_felt_key = key
			_felt_corner_polys = []
			for y in range(y0, y1 + 1):
				for x in range(x0, x1 + 1):
					if m.is_explored(Vector2i(x, y)):
						_felt_corners(m, Vector2i(x, y))
			for y in range(y0, y1 + 1):
				for x in range(x0, x1 + 1):
					if m.is_explored(Vector2i(x, y)):
						_felt_seams(m, Vector2i(x, y))
			_felt_seam_tris = _tb.take()
		for c: Array in _felt_corner_polys:
			draw_polygon(c[0], PackedColorArray([Color.WHITE]), c[1], c[2])
		_tb.put(_felt_seam_tris)
		_tb.flush(self)
	for y in range(y0 - 1, y1 + 2):
		for x in range(x0 - 1, x1 + 2):
			if not _explored(m, Vector2i(x, y)):
				_floor_shadow(m, Vector2i(x, y))
	_tb.flush(self)
	if terrain_style == "felt":
		_draw_felt_roads(m)
	else:
		for y in range(y0, y1 + 1):
			for x in range(x0, x1 + 1):
				if m.is_road(Vector2i(x, y)) and m.is_explored(Vector2i(x, y)):
					_draw_road(m, Vector2i(x, y))
	ToyDraw.seen = {}
	# Toys in two passes: every ground shadow, then every sprite (row by row, so nearer ones overlap).
	for pass_i: int in [ToyDraw.SHADOWS, ToyDraw.SPRITES]:
		_pass = pass_i
		for y in range(y0, y1 + 1):
			for x in range(x0, x1 + 1):
				var p := Vector2i(x, y)
				if not m.is_explored(p):
					continue
				var d := m.deco[m.idx(p)]
				if d != AdventureMap.Deco.NONE:
					_draw_deco(p, d)
				var o: MapObject = ghosts[p] if ghosts.has(p) else m.object_at(p)
				if o != null:
					_draw_object(o, font)
		_tb.flush(self)
	_pass = ToyDraw.ALL
	_sprites_drawn = ToyDraw.seen
	ToyDraw.seen = null
	redraw_overlay()


func _ready() -> void:
	overlay = Node2D.new()
	overlay.name = "Overlay"
	overlay.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	overlay.draw.connect(_draw_overlay)
	add_child(overlay)


## Scales the map's toys ahead (worker threads) for drawing at `factor` times the current scale.
func prefetch_scale(factor: float) -> void:
	var s := get_screen_transform().get_scale().abs() * factor
	var jobs: Array = []
	for k: Array in _sprites_drawn:
		jobs.append([k[0], Vector2i((k[1] * s).round()), 1])
	UnitSprites.prefetch(jobs)
	set_process(true)


func _process(_delta: float) -> void:
	if not UnitSprites.poll_prefetch():
		set_process(false)


## Redraws only what moves on top of the map (cheap): path, caravans, hero, cursor.
func redraw_overlay() -> void:
	if overlay != null:
		overlay.queue_redraw()


func _draw_overlay() -> void:
	if run == null:
		return
	_ci = overlay
	_draw_path()
	_draw_caravans()
	_draw_hero()
	if show_cursor and run.map.in_bounds(cursor):
		overlay.draw_rect(Rect2(Vector2(cursor) * T + Vector2(2, 2), Vector2(T - 4, T - 4)), Color.WHITE, false, 2.5)
	_ci = self


func _hash(p: Vector2i) -> float:
	var h := (p.x * 73856093) ^ (p.y * 19349663)
	return float(absi(h) % 1000) / 1000.0


func _terrain_tex(t: int) -> Texture2D:
	return UnitSprites.load_path("res://assets/terrain/%s/%s.png" % [terrain_style, MapArt.terrain_name(t)])


## Where tile p samples its terrain texture: world-aligned, so neighbours of one terrain join up.
func _explored(m: AdventureMap, p: Vector2i) -> bool:
	return m.in_bounds(p) and m.is_explored(p)


## Felt terrain at p, or FLOOR where the map is not laid out (unexplored or off the map).
func _terr(m: AdventureMap, p: Vector2i) -> int:
	return m.terrain_at(p) if _explored(m, p) else FLOOR


## Shadow cast onto the floor tile p by the felt around it (light from the upper left: strongest
## below and right of the felt), including the outside of the felt's corners.
func _floor_shadow(m: AdventureMap, p: Vector2i) -> void:
	var r := Rect2(Vector2(p) * T, Vector2(T, T))
	for d: Vector2i in [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1)]:
		if not _explored(m, p + d):
			continue
		var k := 1.0 if d.y < 0 or d.x < 0 else 0.45
		for i in 3:
			var w := 8.0 - i * 2.5
			var col := Color(0.12, 0.06, 0.02, (0.12 + i * 0.08) * k)
			match d:
				Vector2i(0, -1): _tb.rect(Rect2(r.position, Vector2(T, w)), col)
				Vector2i(0, 1): _tb.rect(Rect2(r.position + Vector2(0, T - w), Vector2(T, w)), col)
				Vector2i(-1, 0): _tb.rect(Rect2(r.position, Vector2(w, T)), col)
				_: _tb.rect(Rect2(r.position + Vector2(T - w, 0), Vector2(w, T)), col)
	# Outside corners: the felt touches this tile only diagonally.
	for c: Array in CORNERS:
		var inward: Vector2 = c[1]
		var dg := p - Vector2i(int(inward.x), int(inward.y))
		if not _explored(m, dg) or _explored(m, p - Vector2i(int(inward.x), 0)) or _explored(m, p - Vector2i(0, int(inward.y))):
			continue
		var k := 1.0 if inward.x > 0 or inward.y > 0 else 0.45
		var vertex := r.position + (c[0] as Vector2) * T
		for i in 3:
			var rad := 8.0 - i * 2.5
			var pts := PackedVector2Array([vertex])
			for j in 7:
				var a := lerpf(0.0, PI / 2, j / 6.0)
				pts.append(vertex + Vector2(cos(a) * inward.x, sin(a) * inward.y) * rad)
			_tb.polygon(pts, Color(0.12, 0.06, 0.02, (0.12 + i * 0.08) * k))


func _tex_region(p: Vector2i) -> Rect2:
	return Rect2(Vector2(fposmod(p.x * T, TEX_SIZE), fposmod(p.y * T, TEX_SIZE)), Vector2(T, T))


func _draw_tile(m: AdventureMap, p: Vector2i) -> void:
	var r := Rect2(Vector2(p) * T, Vector2(T, T))
	var tex: Texture2D = _terrain_tex(m.terrain_at(p)) if terrain_style != "" else null
	if tex != null:
		draw_texture_rect_region(tex, r, _tex_region(p))
		return
	var c: Color = TERRAIN_COL[m.terrain_at(p)]
	c = c.lightened((_hash(p) - 0.5) * 0.08)
	draw_rect(r, c)
	if m.terrain_at(p) == AdventureMap.Terrain.WATER:
		var y := r.position.y + T * (0.3 + 0.4 * _hash(p + Vector2i(7, 3)))
		draw_line(Vector2(r.position.x + 10, y), Vector2(r.position.x + T - 14, y), c.lightened(0.25), 2.0)


# --- Felt: rounded hand-cut corners and stitched seams ------------------------------------------

const FELT_R := 13.0          # corner cut radius
const STITCH_IN := 4.0        # stitch distance from the seam
const SEAM_COL := Color(0, 0, 0, 0.3)
const STITCH_COL := Color(1, 0.97, 0.88, 0.85)
const STITCH_SHADOW := Color(0, 0, 0, 0.22)
## Corners of a tile: offset of the corner vertex (in tiles) and the direction pointing into the tile.
const CORNERS := [[Vector2(0, 0), Vector2(1, 1)], [Vector2(1, 0), Vector2(-1, 1)],
	[Vector2(1, 1), Vector2(-1, -1)], [Vector2(0, 1), Vector2(1, -1)]]


## A felt piece's corner is cut round where it sticks out into one other piece: the two tiles beside
## that corner and the diagonal one are all the same other terrain. Junctions of three or more
## terrains (or checkerboards) stay square, or their seams would tangle. Map edges: no cut.
func _convex(m: AdventureMap, p: Vector2i, inward: Vector2) -> bool:
	var t := _terr(m, p)
	var h := p + Vector2i(-int(inward.x), 0)
	var v := p + Vector2i(0, -int(inward.y))
	var dg := p + Vector2i(-int(inward.x), -int(inward.y))
	var o := _terr(m, h)
	return o != t and _terr(m, v) == o and _terr(m, dg) == o


## Is the grid vertex (world px) a cut corner of tile p?
func _convex_at(m: AdventureMap, p: Vector2i, vertex: Vector2) -> bool:
	if not _explored(m, p):
		return false
	var off := (vertex - Vector2(p) * T) / T
	for c: Array in CORNERS:
		if (c[0] as Vector2).is_equal_approx(off):
			return _convex(m, p, c[1])
	return false


## The quarter-circle arc of a cut corner: from the tangent point on the horizontal edge to the one on
## the vertical edge, bowing towards the corner.
func _corner_arc(vertex: Vector2, inward: Vector2, radius: float, n := 9) -> PackedVector2Array:
	var c := vertex + inward * FELT_R
	var a0 := atan2(-inward.y, 0.0)
	var a1 := atan2(0.0, -inward.x)
	var pts := PackedVector2Array()
	for i in n:
		var a := lerp_angle(a0, a1, float(i) / (n - 1))
		pts.append(c + Vector2(cos(a), sin(a)) * radius)
	return pts


## Fills the cut-away part of each rounded corner with the neighbouring piece's felt.
func _felt_corners(m: AdventureMap, p: Vector2i) -> void:
	var origin := Vector2(p) * T
	var reg := _tex_region(p)
	for c: Array in CORNERS:
		var inward: Vector2 = c[1]
		if not _convex(m, p, inward):
			continue
		var other := _terr(m, p + Vector2i(-int(inward.x), 0))
		var vertex := origin + (c[0] as Vector2) * T
		var pts := PackedVector2Array([vertex])
		pts.append_array(_corner_arc(vertex, inward, FELT_R))
		var uvs := PackedVector2Array()
		var tex: Texture2D
		if other == FLOOR:  # the floor, aligned with FloorBg (world px / texture size; texture repeat on)
			tex = UiTheme.floor_texture()
			for q in pts:
				uvs.append(q / Vector2(tex.get_size()))
		else:
			tex = _terrain_tex(other)
			for q in pts:
				uvs.append((reg.position + (q - origin)) / TEX_SIZE)
		if tex == null:
			continue
		_felt_corner_polys.append([pts, uvs, tex])


## Seams on this tile's side: a dark half-seam and a running stitch, straight along each edge that
## borders another terrain (trimmed where a corner is cut) and curved around this tile's cut corners.
func _felt_seams(m: AdventureMap, p: Vector2i) -> void:
	var t := _terr(m, p)
	var r := Rect2(Vector2(p) * T, Vector2(T, T))
	for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var n := p + d
		var nt := _terr(m, n)
		if nt == t:
			continue
		var a: Vector2
		var b: Vector2
		match d:
			Vector2i(1, 0): a = Vector2(r.end.x, r.position.y); b = r.end
			Vector2i(-1, 0): a = r.position; b = Vector2(r.position.x, r.end.y)
			Vector2i(0, 1): a = Vector2(r.position.x, r.end.y); b = r.end
			_: a = r.position; b = Vector2(r.end.x, r.position.y)
		var dir := (b - a).normalized()
		var a2 := a + dir * FELT_R if _convex_at(m, p, a) or _convex_at(m, n, a) else a
		var b2 := b - dir * FELT_R if _convex_at(m, p, b) or _convex_at(m, n, b) else b
		var inward := -Vector2(d)
		_tb.line(a2 + inward * 1.0, b2 + inward * 1.0, SEAM_COL, 2.0)
		_dashes(PackedVector2Array([a2 + inward * STITCH_IN, b2 + inward * STITCH_IN]))
	for c: Array in CORNERS:
		var inward: Vector2 = c[1]
		if not _convex(m, p, inward):
			continue
		var vertex := r.position + (c[0] as Vector2) * T
		_tb.polyline(_corner_arc(vertex, inward, FELT_R), SEAM_COL, 2.5)
		_dashes(_corner_arc(vertex, inward, FELT_R - STITCH_IN))
		if _terr(m, p + Vector2i(-int(inward.x), 0)) != FLOOR:  # no stitches on the floor
			_dashes(_corner_arc(vertex, inward, FELT_R + STITCH_IN))


## A running stitch along a polyline: 5 px stitches, 4 px gaps.
func _dashes(pts: PackedVector2Array, col := STITCH_COL, width := 2.0) -> void:
	var on := true
	var left := 5.0
	for i in range(1, pts.size()):
		var a := pts[i - 1]
		var seg := a.distance_to(pts[i])
		var dir := (pts[i] - a) / maxf(seg, 0.001)
		var pos := 0.0
		while pos < seg:
			var step := minf(left, seg - pos)
			if on:
				var s0 := a + dir * pos
				var s1 := a + dir * (pos + step)
				_tb.line(s0 + Vector2(0.6, 0.8), s1 + Vector2(0.6, 0.8), STITCH_SHADOW, width)
				_tb.line(s0, s1, col, width)
			pos += step
			left -= step
			if left <= 0.0:
				on = not on
				left = 5.0 if on else 4.0


const ROAD_HALF := 10.0            # half width of the felt road strip (px)
# The road's felt: the white snow felt dyed tan (keeps the fibres, any colour), sewn with soft cream thread
# like the terrain seams (user, 2026-12-27: the old flat tan line did not fit the felt look; picked from
# variants: orange felt read as a racetrack, dark thread as rails or film strip).
const ROAD_FELT := Color("#cda574")
var road_felt := ROAD_FELT
var road_tex := AdventureMap.Terrain.SNOW
var road_thread := Color(1, 0.95, 0.85, 0.55)
var road_stitch_in := 2.6


## Road tiles explored and linked to p (diagonals only where no orthogonal step links the two).
func _road_links(m: AdventureMap, p: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for d in AdventureMap.DIRS:
		if d.x != 0 and d.y != 0 and (m.is_road(p + Vector2i(d.x, 0)) or m.is_road(p + Vector2i(0, d.y))):
			continue
		if _explored(m, p + d) and m.is_road(p + d):
			out.append(p + d)
	return out


## The explored road network as chains of tile centres: each runs between ends / junctions (or round a loop).
func road_chains(m: AdventureMap) -> Array[PackedVector2Array]:
	var links := {}
	for y in m.height:
		for x in m.width:
			var p := Vector2i(x, y)
			if m.is_road(p) and m.is_explored(p):
				links[p] = _road_links(m, p)
	var used := {}  # "a|b" edges already in a chain
	var chains: Array[PackedVector2Array] = []
	var starts: Array = links.keys().filter(func(p): return (links[p] as Array).size() != 2)
	starts.append_array(links.keys())  # then whatever is left: loops
	for s: Vector2i in starts:
		for first: Vector2i in links[s]:
			if used.has(_edge(s, first)):
				continue
			var pts := PackedVector2Array([tile_center(s)])
			var prev := s
			var cur := first
			while true:
				used[_edge(prev, cur)] = true
				pts.append(tile_center(cur))
				var nxt: Array = (links[cur] as Array).filter(func(q): return q != prev and not used.has(_edge(cur, q)))
				if (links[cur] as Array).size() != 2 or nxt.is_empty():
					break
				prev = cur
				cur = nxt[0]
			chains.append(pts)
	for p: Vector2i in links:  # a lone road tile
		if (links[p] as Array).is_empty():
			chains.append(PackedVector2Array([tile_center(p)]))
	return chains


static func _edge(a: Vector2i, b: Vector2i) -> String:
	return "%d,%d|%d,%d" % ([a.x, a.y, b.x, b.y] if a < b else [b.x, b.y, a.x, a.y])


## Chaikin corner cutting (ends kept): grid zigzags become soft curves.
static func _smooth(pts: PackedVector2Array, rounds := 3) -> PackedVector2Array:
	for r in rounds:
		if pts.size() < 3:
			return pts
		var out := PackedVector2Array([pts[0]])
		for i in pts.size() - 1:
			out.append(pts[i].lerp(pts[i + 1], 0.25))
			out.append(pts[i].lerp(pts[i + 1], 0.75))
		out.append(pts[pts.size() - 1])
		pts = out
	return pts


## Points `off` px to the left (negative: right) of a polyline, mitred at the joints.
static func _offset_line(pts: PackedVector2Array, off: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in pts.size():
		var a := pts[maxi(i - 1, 0)]
		var b := pts[mini(i + 1, pts.size() - 1)]
		var n := (b - a).normalized().orthogonal()
		out.append(pts[i] + n * off)
	return out


## The road: a strip of tan felt laid on the mat. Soft shadow, darker cut edge, the felt, and a running stitch
## along both edges; round pads at ends and junctions. Textured parts go in one triangle array.
func _draw_felt_roads(m: AdventureMap) -> void:
	var chains := road_chains(m).map(func(c): return _smooth(c))
	var tex := _terrain_tex(road_tex)
	var ends := {}
	for c: PackedVector2Array in chains:
		ends[c[0]] = true
		ends[c[c.size() - 1]] = true
	# Shadow (the strip lies on top of the mat), untextured.
	for c: PackedVector2Array in chains:
		_strip(_tb, c, ROAD_HALF + 1.0, Vector2(1.2, 2.2), Color(0, 0, 0, 0.22))
	for e: Vector2 in ends:
		_tb.polygon(_disk(e + Vector2(1.2, 2.2), ROAD_HALF + 1.0), Color(0, 0, 0, 0.22))
	_tb.flush(self)
	var felt := _TexStrips.new()
	for layer in 2:  # cut edge, then the felt over it
		var half := ROAD_HALF + (1.4 if layer == 0 else 0.0)
		var col := road_felt.darkened(0.32) if layer == 0 else road_felt
		for c: PackedVector2Array in chains:
			felt.strip(c, half, col, TEX_SIZE)
		for e: Vector2 in ends:
			felt.disk(e, half, col, TEX_SIZE)
	felt.flush(self, tex)
	for c: PackedVector2Array in chains:
		if c.size() >= 2:
			_dashes(_offset_line(c, ROAD_HALF - road_stitch_in), road_thread, 1.6)
			_dashes(_offset_line(c, -(ROAD_HALF - road_stitch_in)), road_thread, 1.6)
	_tb.flush(self)


static func _disk(c: Vector2, r: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 20:
		pts.append(c + Vector2.from_angle(TAU * i / 20) * r)
	return pts


## An untextured strip `half` px either side of a polyline, into a TriBatch.
static func _strip(tb: TriBatch, pts: PackedVector2Array, half: float, shift: Vector2, col: Color) -> void:
	if pts.size() < 2:
		return
	var l := _offset_line(pts, half)
	var r := _offset_line(pts, -half)
	for i in pts.size() - 1:
		tb.polygon(PackedVector2Array([l[i] + shift, l[i + 1] + shift, r[i + 1] + shift, r[i] + shift]), col)


## Textured triangles (world-aligned UVs, the texture repeats), drawn with one call.
class _TexStrips:
	var pts := PackedVector2Array()
	var cols := PackedColorArray()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()

	func _add(p: Vector2, col: Color, tex_size: float) -> void:
		pts.append(p)
		cols.append(col)
		uvs.append(p / tex_size)

	func strip(line: PackedVector2Array, half: float, col: Color, tex_size: float) -> void:
		if line.size() < 2:
			return
		var l := MapView._offset_line(line, half)
		var r := MapView._offset_line(line, -half)
		var base := pts.size()
		for i in line.size():
			_add(l[i], col, tex_size)
			_add(r[i], col, tex_size)
		for i in line.size() - 1:
			var k := base + i * 2
			idx.append_array([k, k + 2, k + 1, k + 1, k + 2, k + 3])

	func disk(c: Vector2, r: float, col: Color, tex_size: float) -> void:
		var base := pts.size()
		_add(c, col, tex_size)
		var ring := MapView._disk(c, r)
		for p in ring:
			_add(p, col, tex_size)
		for i in ring.size():
			idx.append_array([base, base + 1 + i, base + 1 + (i + 1) % ring.size()])

	func flush(ci: CanvasItem, tex: Texture2D) -> void:
		if idx.is_empty():
			return
		RenderingServer.canvas_item_add_triangle_array(ci.get_canvas_item(), idx, pts, cols, uvs,
			PackedInt32Array(), PackedFloat32Array(), tex.get_rid() if tex != null else RID())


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
		if _explored(m, n) and m.is_road(n):
			halves.append((center + tile_center(n)) / 2.0)
	if felt:
		# A strip of tan felt: darker cut edge, then the strip, then a running stitch down the middle.
		draw_circle(center, 8.0, rc.darkened(0.35))
		for h in halves:
			draw_line(center, h, rc.darkened(0.35), 15.0)
	draw_circle(center, 6.0, rc)
	for h in halves:
		draw_line(center, h, rc, 11.0 if felt else 12.0)


## Ground point of a toy standing on tile p (the shadow's centre), a little below the tile centre.
static func tile_foot(p: Vector2i) -> Vector2:
	return tile_center(p) + Vector2(0, T * 0.28)


## Draws the toy for kind[:variant] on tile p. False if it has no art (caller draws the vector shape).
func _toy(kind: String, variant: String, p: Vector2i, tint := Color.WHITE, flip := false, offset := Vector2.ZERO, scale := 1.0) -> bool:
	var spr := MapArt.sprite(kind, variant)
	if spr.is_empty():
		return false
	ToyDraw.draw(self, spr["path"], tile_foot(p) + offset, spr["h"] * T * scale, spr["w"] * T * scale, tint, flip, true, _pass, _tb)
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
	if _pass == ToyDraw.SHADOWS:  # vector fallbacks (no sprite) are drawn whole in the sprite pass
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
	if _draw_object_toy(o) or _pass == ToyDraw.SHADOWS:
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
			if o.data["owner"] == 0 and _pass != ToyDraw.SHADOWS:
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
		"portal":
			draw_circle(c, 15.0, Color("#4a4a58"))
			draw_circle(c, 11.0, Color("#7a5ae0"))
		"oasis":
			draw_circle(c + Vector2(0, 4), 14.0, Color("#d8b060"))
			draw_circle(c + Vector2(0, 4), 9.0, Color("#3a8ad0"))
		"observatory":
			draw_rect(Rect2(c + Vector2(-9, -10), Vector2(18, 26)), Color("#8a8070"))
			draw_circle(c + Vector2(0, -10), 9.0, Color("#c07038") if not run.hero.visited.has(o.id) else Color("#555555"))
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
			if o.data.get("hoard", false):  # the Dragon's hoard: a heap of chests
				return _toy("chest", "", o.pos, Color.WHITE, false, Vector2(-8, -3), 1.1) \
					and _toy("chest", "", o.pos, Color.WHITE, true, Vector2(9, 0), 1.25) \
					and _toy("resource", "gold", o.pos, Color.WHITE, false, Vector2(0, 7), 1.0)
			return _toy("chest", "", o.pos)
		"shrine":
			return _toy("shrine", "", o.pos, used if run.hero.visited.has(o.id) else Color.WHITE)
		"mage_tower":
			return _toy("mage_tower", "", o.pos, used if run.hero.visited.has(o.id) else Color.WHITE)
		"dwelling":
			return _toy("dwelling", "", o.pos)
		"portal":
			return _toy("portal", "", o.pos)
		"oasis":
			return _toy("oasis", "", o.pos, used if int(o.data.get("day", -1)) == run.day else Color.WHITE)
		"observatory":
			return _toy("observatory", "", o.pos, used if run.hero.visited.has(o.id) else Color.WHITE)
		"artifact":
			var rar: String = Artifacts.get_def(o.data["artifact"])["rarity"]
			if MapArt.sprite("artifact").is_empty():
				return false
			if _pass != ToyDraw.SPRITES:
				ToyDraw.ellipse(self, tile_foot(o.pos), Vector2(T * 0.42, T * 0.16), Color(Palette.RARITY[rar], 0.55), _tb)
			return _toy("artifact", "", o.pos)
		"monster":
			var t := UnitDB.get_type(o.data["unit"])
			var path := UnitSprites.unit_path(t.id)
			if UnitSprites.load_path(path) == null:
				return false
			var el := str(o.data.get("elite", ""))
			if el != "" and _pass != ToyDraw.SPRITES:  # elite: a glow in the modifier's colour
				var ec := Color(str(Elites.get_def(el).get("color", "#ffd24a")))
				ToyDraw.ellipse(self, tile_foot(o.pos), Vector2(T * 0.48, T * 0.18), Color(ec, 0.6), _tb)
			# A mixed guard's second creature stands behind, smaller.
			for e: Dictionary in o.data.get("extra", []):
				var ep := UnitSprites.unit_path(str(e["unit"]))
				if UnitSprites.load_path(ep) != null:
					var et := UnitDB.get_type(e["unit"])
					ToyDraw.draw(self, ep, tile_foot(o.pos) + Vector2(15, -7), T * (0.6 + 0.06 * et.tier), T * 0.9, Color.WHITE, true, true, _pass, _tb)
				break
			# Monster stacks face left (towards the hero's side of most approaches) and grow with tier.
			ToyDraw.draw(self, path, tile_foot(o.pos) + (Vector2(-5, 3) if o.data.has("extra") else Vector2.ZERO),
				T * (0.85 + 0.08 * t.tier), T * 1.3, Color.WHITE, true, true, _pass, _tb)
			return true
	return false


func _flag(at: Vector2, col: Color) -> void:
	_ci.draw_line(at, at + Vector2(0, 16), Color("#2a2a2a"), 2.0)
	_ci.draw_colored_polygon(PackedVector2Array([at, at + Vector2(12, 4), at + Vector2(0, 8)]), col)


func _draw_caravans() -> void:
	var spr := MapArt.sprite("caravan", run.faction)
	for c in caravan_pos:
		if spr.is_empty():
			_ci.draw_circle(c, 9.0, Color("#8a5a2a"))
			continue
		ToyDraw.draw(_ci, spr["path"], c + Vector2(0, T * 0.3), spr["h"] * T, spr["w"] * T, Color.WHITE,
			false, true, ToyDraw.ALL, null)


func _draw_hero() -> void:
	var c := hero_draw_pos
	if absf(c.x - _hero_last_x) > 0.5:
		_hero_face = signf(c.x - _hero_last_x)
		_hero_last_x = c.x
	var spr := MapArt.sprite("hero", run.faction)
	if not spr.is_empty():
		# Walking: the toy hops (shadow stays on the felt) and rocks into the step, toward where it faces.
		ToyDraw.draw(_ci, spr["path"], c + Vector2(0, T * 0.28), spr["h"] * T, spr["w"] * T, Color.WHITE,
			_hero_face < 0.0, true, ToyDraw.ALL, null, hero_hop, hero_lean * _hero_face)
		return
	_ci.draw_circle(c + Vector2(0, 16), 13.0, Color(0, 0, 0, 0.35))
	# Horse
	_ci.draw_rect(Rect2(c + Vector2(-14, 0), Vector2(28, 10)), Color("#6a4a2a"))
	_ci.draw_line(c + Vector2(-10, 10), c + Vector2(-10, 18), Color("#4a3018"), 3.0)
	_ci.draw_line(c + Vector2(10, 10), c + Vector2(10, 18), Color("#4a3018"), 3.0)
	_ci.draw_rect(Rect2(c + Vector2(10, -6), Vector2(8, 10)), Color("#6a4a2a"))
	# Rider
	_ci.draw_rect(Rect2(c + Vector2(-5, -14), Vector2(10, 14)), Palette.SIDE[0])
	_ci.draw_circle(c + Vector2(0, -18), 5.0, Color("#f0d0a0"))
	_flag(c + Vector2(-8, -30), Palette.SIDE[0])


func _draw_path() -> void:
	if path.size() < 2:
		return
	# Cardboard tokens: green for steps you reach today, red-brown for later days; the destination
	# token shows how many more days it takes.
	var mp := run.hero.move_points if path_mp < 0 else path_mp
	var daily := maxi(1, run.hero.daily_move())
	for i in range(1 + path_walked, path.size()):
		var today := path_costs[i] <= mp
		var col := Color("#a6d97e") if today else Color("#e59a7c")
		var c := tile_center(path[i])
		if i == path.size() - 1:
			var days := 0 if today else ceili(float(path_costs[i] - mp) / daily)
			BoardMarks.token(_ci, c, 10.0, col, "" if days == 0 else str(days), 13)
		else:
			BoardMarks.token(_ci, c, 4.5, col)
