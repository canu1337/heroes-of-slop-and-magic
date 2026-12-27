extends "res://tests/framework/test_case.gd"
## Meta progression: modifiers, profile spending, banking runs, save/load.

const TMP := "user://test_profile.json"


func _profile() -> Profile:
	var p := Profile.new()
	p.path = ""
	return p


func test_default_mods_change_nothing() -> void:
	var a := RunState.create(9)
	var b := RunState.create(9, "bastion", Meta.mods_for({}, 0))
	check_eq(a.resources, b.resources)
	check_eq(a.hero.army, b.hero.army)
	check_eq(a.map.objects[a.fortress_id].data["army"], b.map.objects[b.fortress_id].data["army"])
	check_eq(a.day_limit, 21)


func test_upgrades_apply_to_run() -> void:
	var lv := {"war_chest": 2, "veterans": 1, "drill_attack": 1, "pathfinding": 2, "scouting": 1,
		"foundations": 2, "prospecting": 1}
	var run := RunState.create(9, "bastion", Meta.mods_for(lv, 0))
	var base := RunState.create(9)
	check_eq(run.resources["gold"], base.resources["gold"] + 800)
	check_eq(run.hero.army[0]["count"], roundi(18 * 1.2))
	check_eq(run.hero.attack, base.hero.attack + 1)
	check_eq(run.hero.max_move_points, roundi(base.hero.max_move_points * 1.2))
	check_eq(run.sight(), base.sight() + 1)
	check(run.is_built("town_hall") and run.is_built("well") and not run.is_built("dwelling_3"))
	check_eq(run.mine_income("gold"), 625)


func test_prebuilt_dwelling_has_recruits() -> void:
	var run := RunState.create(9, "bastion", Meta.mods_for({"foundations": 3}, 0))
	check(run.is_built("dwelling_3"))
	check(run.recruit_pool(run.town_id).get("halberdier", 0) > 0)


func test_heat_mods() -> void:
	var m := Meta.mods_for({}, 3)
	check(absf(m["warlord_mult"] - 1.15) < 0.001)
	check(absf(m["monster_growth"] - 0.2) < 0.001)
	check_eq(int(m["day_delta"]), -1)
	check(absf(m["renown_mult"] - 1.6) < 0.001)
	var run := RunState.create(9, "bastion", m)
	var base := RunState.create(9)
	check_eq(run.day_limit, 20)
	var wl := MapGenerator._army_value_of(run.map.objects[run.fortress_id].data["army"])
	var wl0 := MapGenerator._army_value_of(base.map.objects[base.fortress_id].data["army"])
	check(wl > wl0 * 1.05, "Warlord stronger at heat 3 (rounding eats part of +15% on the few top-tier units)")
	var all := Meta.mods_for({}, Meta.max_heat())
	check_eq(int(all["day_delta"]), -3)


func test_renown_parts_sum() -> void:
	var run := RunState.create(9, "bastion", Meta.mods_for({}, 2))
	run.stats["gathered_value"] = 5000
	run.stats["kills_value"] = 3000
	run.resources = {"gold": 0}  # no treasury part (test_town covers it)
	run.over = true
	var total := 0
	for p in run.renown_parts():
		total += int(p[1])
	check_eq(total, run.renown())
	check_eq(run.renown(), 40 + int(40 * 0.4), "loss halves 80, then +40% for heat 2")
	run.won = true
	var won_sub := 80 + 100 + 5 * run.days_left()
	check_eq(run.renown(), won_sub + roundi(won_sub * 0.4))


func test_buy_upgrades_and_unlocks() -> void:
	var p := _profile()
	p.renown = 400
	check(p.buy_upgrade("war_chest"))
	check_eq(p.renown, 250)
	check_eq(p.next_cost("war_chest"), 300)
	check(not p.buy_upgrade("war_chest"), "can't afford tier 2")
	check(not p.buy_unlock("faction_mire"))
	p.renown = 10000
	check(p.buy_upgrade("war_chest"))
	check(p.buy_upgrade("war_chest"))
	check_eq(p.next_cost("war_chest"), -1, "maxed")
	check(not p.buy_upgrade("war_chest"))
	check_eq(p.factions(), ["bastion"])
	check(p.buy_unlock("faction_mire"))
	check(not p.buy_unlock("faction_mire"), "once")
	check_eq(p.factions(), ["bastion", "mire"])


func test_record_run_once_and_heat_unlock() -> void:
	var p := _profile()
	var run := RunState.create(9, "bastion", p.run_mods(0))
	run.stats["kills_value"] = 10000
	p.record_run(run)
	check_eq(p.runs, 0, "not over yet: nothing banked")
	run.over = true
	run.won = true
	p.record_run(run)
	p.record_run(run)
	check_eq(p.runs, 1, "banked once")
	check_eq(p.renown, run.renown())
	check_eq(p.heat_unlocked, 1, "win unlocks difficulty 1")
	check_eq(p.last_run["renown"], run.renown())
	# A win below the highest unlocked level doesn't unlock more.
	var r2 := RunState.create(10, "bastion", p.run_mods(0))
	r2.over = true
	r2.won = true
	p.record_run(r2)
	check_eq(p.heat_unlocked, 1)
	check_eq(int(p.run_mods(5)["heat"]), 1, "can't pick a locked difficulty")


func test_mire_run() -> void:
	var run := RunState.create(9, "mire")
	check_eq(run.hero.army[0]["unit"], "bog_imp")
	check_eq(run.map.objects[run.fortress_id].data["army"][0]["unit"], "levy")
	check(run.recruit_pool(run.town_id).has("spitter"))


func test_save_and_load() -> void:
	if FileAccess.file_exists(TMP):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP))
	var p := Profile.load_from(TMP)
	check_eq(p.renown, 0, "fresh profile when no file")
	p.renown = 1000
	p.buy_upgrade("scouting")
	p.buy_unlock("faction_mire")
	p.heat_unlocked = 2
	check(p.save())
	var q := Profile.load_from(TMP)
	check_eq(q.renown, 1000 - 120 - 400)
	check_eq(q.upgrade_level("scouting"), 1)
	check(q.has_unlock("faction_mire"))
	check_eq(q.heat_unlocked, 2)
	var f := FileAccess.open(TMP, FileAccess.WRITE)
	f.store_string("{not json")
	f.close()
	check_eq(Profile.load_from(TMP).renown, 0, "corrupt file: fresh profile, no crash")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP))
