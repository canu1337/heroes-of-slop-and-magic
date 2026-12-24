class_name Hex
extends RefCounted
## Hex math for pointy-top hexes in "odd-r" offset layout (odd rows shifted right).
## Offset coords are Vector2i(col, row). Cube coords are Vector3i(x, y, z), x + y + z = 0.

const CUBE_DIRS: Array[Vector3i] = [
	Vector3i(1, -1, 0), Vector3i(1, 0, -1), Vector3i(0, 1, -1),
	Vector3i(-1, 1, 0), Vector3i(-1, 0, 1), Vector3i(0, -1, 1),
]


static func to_cube(p: Vector2i) -> Vector3i:
	var x := p.x - ((p.y - (p.y & 1)) >> 1)
	var z := p.y
	return Vector3i(x, -x - z, z)


static func from_cube(c: Vector3i) -> Vector2i:
	return Vector2i(c.x + ((c.z - (c.z & 1)) >> 1), c.z)


static func distance(a: Vector2i, b: Vector2i) -> int:
	var d := to_cube(a) - to_cube(b)
	return maxi(absi(d.x), maxi(absi(d.y), absi(d.z)))


## The 6 neighbours, unbounded (callers filter by grid bounds).
static func neighbors(p: Vector2i) -> Array[Vector2i]:
	var c := to_cube(p)
	var out: Array[Vector2i] = []
	for d in CUBE_DIRS:
		out.append(from_cube(c + d))
	return out


static func is_adjacent(a: Vector2i, b: Vector2i) -> bool:
	return distance(a, b) == 1


## Centre of a hex in pixels, for hexes of the given radius (centre to corner).
static func to_pixel(p: Vector2i, radius: float) -> Vector2:
	var w := sqrt(3.0) * radius
	return Vector2(w * (p.x + 0.5 * (p.y & 1)), 1.5 * radius * p.y)


## Inverse of to_pixel: the hex containing a pixel position.
static func from_pixel(pos: Vector2, radius: float) -> Vector2i:
	var q := (sqrt(3.0) / 3.0 * pos.x - pos.y / 3.0) / radius
	var r := (2.0 / 3.0 * pos.y) / radius
	return from_cube(_cube_round(q, -q - r, r))


static func _cube_round(fx: float, fy: float, fz: float) -> Vector3i:
	var rx := roundf(fx)
	var ry := roundf(fy)
	var rz := roundf(fz)
	var dx := absf(rx - fx)
	var dy := absf(ry - fy)
	var dz := absf(rz - fz)
	if dx > dy and dx > dz:
		rx = -ry - rz
	elif dy > dz:
		ry = -rx - rz
	else:
		rz = -rx - ry
	return Vector3i(int(rx), int(ry), int(rz))
