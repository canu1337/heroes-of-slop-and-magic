extends "res://tests/framework/test_case.gd"
## Unit figures: every unit has a sprite, and on-screen sizes stay inside the hex footprint.


func test_every_unit_has_a_sprite() -> void:
	for id in UnitDB.all_ids():
		check(UnitSprites.get_texture(id) != null, "sprite for %s" % id)


func test_unknown_unit_has_none() -> void:
	check(UnitSprites.get_texture("no_such_unit") == null, "no sprite")


func test_figure_size_grows_with_tier_and_is_width_capped() -> void:
	var tex := UnitSprites.get_texture("levy")
	var t1 := UnitSprites.figure_size(tex, 1, 75.0, 100.0)
	var t5 := UnitSprites.figure_size(tex, 5, 75.0, 1000.0)
	check(t5.y > t1.y, "higher tier is taller")
	var wolf := UnitSprites.get_texture("wolf")
	check(UnitSprites.figure_size(wolf, 5, 300.0, 90.0).x <= 90.01, "width capped")


func test_scaled_sprite_has_exact_pixel_size_and_is_cached() -> void:
	var t := UnitSprites.get_scaled("levy", Vector2i(57, 71))
	check_eq(t.get_size(), Vector2(57, 71))
	check(UnitSprites.get_scaled("levy", Vector2i(57, 71)) == t, "cached")


func test_foot_x_is_within_the_sprite() -> void:
	for id in UnitDB.all_ids():
		var fx := UnitSprites.foot_x(UnitSprites.unit_path(id))
		check(fx > 0.15 and fx < 0.85, "%s feet at %.2f" % [id, fx])


func test_padded_scaled_sprite_has_a_clear_border() -> void:
	var t := UnitSprites.get_scaled_path(UnitSprites.unit_path("levy"), Vector2i(40, 50), 1)
	check_eq(t.get_size(), Vector2(42, 52), "1 px border on each side")
	var img := t.get_image()
	var clear := true
	for x in img.get_width():
		clear = clear and img.get_pixel(x, 0).a == 0.0 and img.get_pixel(x, img.get_height() - 1).a == 0.0
	for y in img.get_height():
		clear = clear and img.get_pixel(0, y).a == 0.0 and img.get_pixel(img.get_width() - 1, y).a == 0.0
	check(clear, "the border is fully transparent")
	check(UnitSprites.get_scaled_path(UnitSprites.unit_path("levy"), Vector2i(40, 50)).get_size() == Vector2(40, 50),
		"unpadded copy unchanged (a separate cache entry)")
