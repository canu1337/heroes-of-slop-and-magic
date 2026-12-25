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
