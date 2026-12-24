extends "res://tests/framework/test_case.gd"


func test_all_units_load_with_sane_stats() -> void:
	var ids := UnitDB.all_ids()
	check(ids.size() >= 13, "expected at least 13 units, got %d" % ids.size())
	for id in ids:
		var t := UnitDB.get_type(id)
		check(t.hp > 0 and t.speed > 0, "%s hp/speed" % id)
		check(t.dmg_min >= 1 and t.dmg_max >= t.dmg_min, "%s dmg" % id)
		check(t.value > 0, "%s value" % id)


func test_factions_have_five_tiers() -> void:
	for f in ["bastion", "mire"]:
		var ids := UnitDB.ids_for_faction(f)
		check_eq(ids.size(), 5, f)
		for i in ids.size():
			check_eq(UnitDB.get_type(ids[i]).tier, i + 1, "%s tier order" % f)


func test_value_includes_rare_resources() -> void:
	check_eq(UnitDB.get_type("sunblade").value, 800 + UnitType.RARE_RESOURCE_VALUE)


func test_take_damage() -> void:
	var s := BattleStack.new(UnitDB.get_type("halberdier"), 10, 0, 0)  # 20 hp each
	check_eq(s.take_damage(25), 1)
	check_eq(s.count, 9)
	check_eq(s.top_hp, 15)
	check_eq(s.take_damage(14), 0)
	check_eq(s.top_hp, 1)
	check_eq(s.take_damage(1), 1)
	check_eq(s.top_hp, 20)
	check_eq(s.take_damage(10000), 8)
	check(not s.is_alive())
