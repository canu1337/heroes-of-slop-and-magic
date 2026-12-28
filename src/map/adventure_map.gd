class_name AdventureMap
extends RefCounted
## Tile grid for the adventure map: terrain, roads, decorations (blocking), objects, fog.
## Movement is 8-directional; a step costs the terrain cost of the tile being left
## (road if both tiles are road), diagonals x1.41.

enum Terrain { GRASS, DIRT, SAND, SWAMP, SNOW, WATER }
enum Deco { NONE, TREE, MOUNTAIN, ROCK }

const TERRAIN_COST := {
	Terrain.GRASS: 100, Terrain.DIRT: 125, Terrain.SAND: 150,
	Terrain.SWAMP: 175, Terrain.SNOW: 150, Terrain.WATER: 0,
}
const ROAD_COST := 65
const DIRS: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1),
]

var width: int
var height: int
var terrain: PackedByteArray
var road: PackedByteArray
var deco: PackedByteArray
var explored: PackedByteArray
var objects: Dictionary = {}   # id -> MapObject
var obj_at: Dictionary = {}    # Vector2i -> id
var _guards: Dictionary = {}   # Vector2i -> monster id (tiles in a monster's zone of control)
var _next_id := 0
## The run's biome and layout (data/biomes.json), for display.
var biome := "meadow"
var layout := "diagonal"
## Cloak of Shadows: guard zones shrink to the monster's own tile (RunState keeps this in step with the hero).
var stealth := false


func _init(w: int, h: int) -> void:
	width = w
	height = h
	terrain = PackedByteArray()
	terrain.resize(w * h)
	road = PackedByteArray()
	road.resize(w * h)
	deco = PackedByteArray()
	deco.resize(w * h)
	explored = PackedByteArray()
	explored.resize(w * h)


func idx(p: Vector2i) -> int:
	return p.y * width + p.x


func in_bounds(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < width and p.y < height


func terrain_at(p: Vector2i) -> int:
	return terrain[idx(p)]


func is_road(p: Vector2i) -> bool:
	return road[idx(p)] != 0


func is_blocked(p: Vector2i) -> bool:
	var i := idx(p)
	return terrain[i] == Terrain.WATER or deco[i] != Deco.NONE


func is_passable(p: Vector2i) -> bool:
	return in_bounds(p) and not is_blocked(p)


func is_explored(p: Vector2i) -> bool:
	return explored[idx(p)] != 0


func step_cost(from: Vector2i, to: Vector2i) -> int:
	var base: int = ROAD_COST if is_road(from) and is_road(to) else TERRAIN_COST[terrain_at(from)]
	if from.x != to.x and from.y != to.y:
		return int(base * 1.41)
	return base


# --- Objects ---------------------------------------------------------------------

func add_object(kind: String, pos: Vector2i, data: Dictionary) -> MapObject:
	assert(not obj_at.has(pos), "tile already has an object: %s" % pos)
	var o := MapObject.new(_next_id, kind, pos, data)
	_next_id += 1
	objects[o.id] = o
	obj_at[pos] = o.id
	if kind == "monster":
		_rebuild_guards()
	return o


func remove_object(id: int) -> void:
	var o: MapObject = objects.get(id)
	if o == null:
		return
	objects.erase(id)
	obj_at.erase(o.pos)
	if o.kind == "monster":
		_rebuild_guards()


func object_at(p: Vector2i) -> MapObject:
	return objects.get(obj_at.get(p, -1))


func objects_of_kind(kind: String) -> Array[MapObject]:
	var out: Array[MapObject] = []
	for o: MapObject in objects.values():
		if o.kind == kind:
			out.append(o)
	return out


## Monster whose zone of control covers this tile (the monster's tile and its 8 neighbours), or -1.
func guard_of(p: Vector2i) -> int:
	var g: int = _guards.get(p, -1)
	if g >= 0 and stealth and obj_at.get(p, -1) != g:
		return -1
	return g


func _rebuild_guards() -> void:
	_guards.clear()
	for o: MapObject in objects.values():
		if o.kind != "monster":
			continue
		_guards[o.pos] = o.id
		for d in DIRS:
			var n := o.pos + d
			if is_passable(n) and not _guards.has(n):
				_guards[n] = o.id


# --- Fog -------------------------------------------------------------------------

func reveal(center: Vector2i, radius: int) -> void:
	for y in range(center.y - radius, center.y + radius + 1):
		for x in range(center.x - radius, center.x + radius + 1):
			var p := Vector2i(x, y)
			if in_bounds(p) and (p - center).length_squared() <= radius * radius + radius:
				explored[idx(p)] = 1


# --- Pathfinding ---------------------------------------------------------------

## Can the hero continue moving after entering `p` (when it isn't the destination)?
func _can_pass(p: Vector2i) -> bool:
	if guard_of(p) >= 0:
		return false
	var o := object_at(p)
	return o == null or o.pass_through()


## Cheapest path from `from` to `to`. Guarded tiles and blocking objects can only be the destination.
## Returns {"path": Array[Vector2i] (from..to), "costs": Array[int] cumulative} or {} if unreachable.
## `ignore_guards`: zones and objects don't stop the path (the town's caravans).
func find_path(from: Vector2i, to: Vector2i, ignore_guards := false) -> Dictionary:
	if from == to or not is_passable(to):
		return {}
	var dist := {from: 0}
	var parent := {}
	var open := [[0, from]]  # binary heap of [cost, pos]
	while not open.is_empty():
		var top: Array = _heap_pop(open)
		var cost: int = top[0]
		var p: Vector2i = top[1]
		if cost > dist.get(p, 1 << 30):
			continue
		if p == to:
			break
		# From a tile we can't pass, the only way on is into the guarding monster itself (an attack).
		var stuck := p != from and not ignore_guards and not _can_pass(p)
		var attack_target := guard_of(p) if stuck else -1
		if stuck and (attack_target < 0 or obj_at.get(to, -2) != attack_target):
			continue
		for d in DIRS:
			var n := p + d
			if not is_passable(n) or (stuck and n != to):
				continue
			var nc := cost + step_cost(p, n)
			if nc < dist.get(n, 1 << 30):
				dist[n] = nc
				parent[n] = p
				_heap_push(open, [nc, n])
	if not dist.has(to):
		return {}
	var path: Array[Vector2i] = [to]
	while path[0] != from:
		path.push_front(parent[path[0]])
	var costs: Array[int] = []
	for p in path:
		costs.append(dist[p])
	return {"path": path, "costs": costs}


## Every tile reachable from `from` with the same movement rules (for generator checks).
func reachable_from(from: Vector2i, ignore_guards := false) -> Dictionary:
	var seen := {from: true}
	var stack: Array[Vector2i] = [from]
	while not stack.is_empty():
		var p: Vector2i = stack.pop_back()
		if p != from and not ignore_guards and not _can_pass(p):
			continue
		for d in DIRS:
			var n := p + d
			if is_passable(n) and not seen.has(n):
				seen[n] = true
				stack.append(n)
	return seen


static func _heap_push(h: Array, item: Array) -> void:
	h.append(item)
	var i := h.size() - 1
	while i > 0:
		var parent_i := (i - 1) >> 1
		if h[parent_i][0] <= h[i][0]:
			break
		var tmp = h[parent_i]
		h[parent_i] = h[i]
		h[i] = tmp
		i = parent_i


static func _heap_pop(h: Array) -> Array:
	var top: Array = h[0]
	var last: Array = h.pop_back()
	if not h.is_empty():
		h[0] = last
		var i := 0
		while true:
			var l := 2 * i + 1
			var r := l + 1
			var m := i
			if l < h.size() and h[l][0] < h[m][0]:
				m = l
			if r < h.size() and h[r][0] < h[m][0]:
				m = r
			if m == i:
				break
			var tmp = h[m]
			h[m] = h[i]
			h[i] = tmp
			i = m
	return top


## "north-east", "south", ... from one tile toward another (y grows southward); "" on the same tile.
static func direction_word(from: Vector2i, to: Vector2i) -> String:
	var d := Vector2(to - from)
	if d.length() < 0.5:
		return ""
	var names := ["east", "south-east", "south", "south-west", "west", "north-west", "north", "north-east"]
	return names[posmod(roundi(d.angle() / (PI / 4.0)), 8)]
