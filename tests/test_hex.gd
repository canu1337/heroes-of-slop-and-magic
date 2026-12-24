extends "res://tests/framework/test_case.gd"


func test_cube_roundtrip() -> void:
	for c in 11:
		for r in 9:
			var p := Vector2i(c, r)
			check_eq(Hex.from_cube(Hex.to_cube(p)), p, "roundtrip %s" % p)


func test_neighbors_are_adjacent_and_unique() -> void:
	for p in [Vector2i(3, 2), Vector2i(3, 3), Vector2i(0, 0)]:
		var ns := Hex.neighbors(p)
		check_eq(ns.size(), 6)
		var seen := {}
		for n in ns:
			check_eq(Hex.distance(p, n), 1, "neighbor of %s" % p)
			seen[n] = true
		check_eq(seen.size(), 6)


func test_odd_r_neighbors() -> void:
	# Even row: up-right neighbour is same column. Odd row: up-right is column + 1.
	check(Hex.neighbors(Vector2i(2, 2)).has(Vector2i(2, 1)), "even row up-right")
	check(Hex.neighbors(Vector2i(2, 2)).has(Vector2i(1, 1)), "even row up-left")
	check(Hex.neighbors(Vector2i(2, 3)).has(Vector2i(3, 2)), "odd row up-right")
	check(Hex.neighbors(Vector2i(2, 3)).has(Vector2i(2, 2)), "odd row up-left")


func test_distance() -> void:
	check_eq(Hex.distance(Vector2i(0, 0), Vector2i(10, 0)), 10)
	check_eq(Hex.distance(Vector2i(0, 0), Vector2i(0, 8)), 8)
	check_eq(Hex.distance(Vector2i(0, 4), Vector2i(10, 4)), 10)


func test_pixel_roundtrip() -> void:
	for c in 11:
		for r in 9:
			var p := Vector2i(c, r)
			check_eq(Hex.from_pixel(Hex.to_pixel(p, 32.0), 32.0), p)
			check_eq(Hex.from_pixel(Hex.to_pixel(p, 32.0) + Vector2(10, -8), 32.0), p, "offset pixel %s" % p)
