extends "res://tests/framework/test_case.gd"
## Faction mechanics (data/factions.json): Bastion's Shield wall and Garrisons, Mire's Rot and the bog.


func _army(entries: Array) -> Array:
	var a := []
	for e in entries:
		a.append(null if e == null else {"unit": e[0], "count": e[1]})
	return a


func _battle(mine: Array, theirs: Array) -> Battle:
	var b := Battle.new()
	b.setup([_army(mine), _army(theirs)], [null, null], 3, 0)
	return b


func test_shield_wall_counts_adjacent_allies() -> void:
	var b := _battle([["levy", 10], ["levy", 10], ["levy", 10], ["levy", 10], ["levy", 10]], [["bog_imp", 10], ["bog_imp", 10]])
	var mine := b.living(0)
	var c := Vector2i(4, 4)
	mine[0].pos = c
	var around := Hex.neighbors(c)
	for i in 4:
		mine[i + 1].pos = around[i]
	var theirs := b.living(1)
	theirs[0].pos = Vector2i(12, 4)
	theirs[1].pos = Vector2i(12, 5)
	b._update_formations()
	check_eq(mine[0].formation_bonus, 3, "four neighbours, capped at +3")
	check_eq(mine[0].get_defense(), UnitDB.get_type("levy").defense + 3)
	check(theirs[0].formation_bonus == 0, "Mire has no shield wall, even side by side")
	mine[0].pos = Vector2i(9, 0)
	b._update_formations()
	check_eq(mine[0].formation_bonus, 0, "alone: no bonus")


func test_shield_wall_follows_moves() -> void:
	var b := _battle([["levy", 10], ["halberdier", 5]], [["bog_imp", 10]])
	var mine := b.living(0)
	mine[0].pos = Vector2i(0, 4)
	mine[1].pos = Vector2i(0, 8)
	b.living(1)[0].pos = Vector2i(14, 4)
	b._update_formations()
	check_eq(mine[1].formation_bonus, 0)
	# Pass the turn to the halberdiers and walk them next to the levies.
	var guard := 0
	while b.current != mine[1] and guard < 20:
		b.perform({"type": Battle.Act.DEFEND, "dest": b.current.pos})
		guard += 1
	var dest := Vector2i(0, 5)
	check(Hex.distance(dest, mine[0].pos) == 1, "dest is next to the levies")
	check(b.perform({"type": Battle.Act.MOVE, "dest": dest}), "moved")
	check_eq(mine[1].pos, dest)
	check_eq(mine[1].formation_bonus, 1, "next to the levies now")


func test_rot_from_mire_melee() -> void:
	var b := _battle([["levy", 30]], [["mudhulk", 5]])
	var levy: BattleStack = b.living(0)[0]
	var hulk: BattleStack = b.living(1)[0]
	var hp := levy.total_hp()
	b._strike(hulk, levy, false, false)
	var hit := hp - levy.total_hp()
	check_eq(levy.rot_rounds, 2)
	check_eq(levy.rot_dmg, ceili(hit * float(Factions.get_def("mire")["rot_share"])))
	check_eq(levy.heal(50, false), 0, "no healing while rotting")
	var before := levy.total_hp()
	b._rot_tick()
	check_eq(levy.total_hp(), before - levy.rot_dmg, "rot bites at the round start")
	b._rot_tick()
	check_eq(levy.rot_rounds, 0, "then wears off")
	check(levy.heal(5, true) > 0, "healable again")
	# Bastion hits don't rot.
	b._strike(levy, hulk, false, false)
	check_eq(hulk.rot_rounds, 0)


func test_ranged_mire_hits_do_not_rot() -> void:
	var b := _battle([["levy", 30]], [["spitter", 5]])
	var levy: BattleStack = b.living(0)[0]
	b._strike(b.living(1)[0], levy, true, false)
	check_eq(levy.rot_rounds, 0)


func test_rot_can_end_the_battle() -> void:
	var b := _battle([["levy", 1]], [["mudhulk", 5]])
	var levy: BattleStack = b.living(0)[0]
	levy.rot_dmg = 100
	levy.rot_rounds = 2
	b._rot_tick()
	check(b.is_over(), "the last stack rotted away")
	check_eq(b.winner, 1)


func test_bog_feeds_after_a_win() -> void:
	var run := RunState.create(5, "mire")
	var before := run.hero.army_size()
	run._bog_feeds(5000)
	var n := floori(5000 * float(Factions.get_def("mire")["bog_share"]) / UnitDB.get_type("bog_imp").value)
	check(n > 0, "some imps from a 5000-gold fight")
	check_eq(run.events[-1]["type"], "bog_feeds")
	check_eq(int(run.events[-1]["count"]), n)
	check_eq(run.hero.army_size(), before + n)
	run._bog_feeds(1000000)
	check_eq(int(run.events[-1]["count"]), int(Factions.get_def("mire")["bog_max"]), "capped")
	var b := RunState.create(5, "bastion")
	var n_ev := b.events.size()
	b._bog_feeds(1000)
	check_eq(b.events.size(), n_ev, "only the Mire")


func test_garrisons_send_levies() -> void:
	var run := RunState.create(5, "bastion")
	var mines := run.map.objects_of_kind("mine")
	for o in mines:
		o.data["owner"] = -1
	mines[0].data["owner"] = 0
	mines[1].data["owner"] = 0
	var t := run.town()
	var before: int = t.data["pool"].get("levy", 0)
	run._garrisons()
	check_eq(int(t.data["pool"]["levy"]), before + 2 * int(Factions.get_def("bastion")["garrison_per_mine"]))
	var m := RunState.create(5, "mire")
	for o in m.map.objects_of_kind("mine"):
		o.data["owner"] = 0
	var n_ev := m.events.size()
	m._garrisons()
	check_eq(m.events.size(), n_ev, "only Bastion")


func test_every_trait_has_text() -> void:
	for f in ["bastion", "mire"]:
		check_eq(Factions.traits(f).size(), 2, f)
		for t: Dictionary in Factions.traits(f):
			check(str(t["name"]) != "" and str(t["text"]).length() > 20, t["id"])
