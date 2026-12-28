extends "res://tests/framework/test_case.gd"
## Rule-changing artifacts (battle traits + run effects) and elite / mixed monster guards.


func _army(entries: Array) -> Array:
	var a := []
	for e in entries:
		a.append(null if e == null else e if e is Dictionary else {"unit": e[0], "count": e[1]})
	return a


func _battle(mine: Array, theirs: Array, traits := {}, seed_value := 3) -> Battle:
	var b := Battle.new()
	var hero := {"attack": 0, "defense": 0, "power": 0, "knowledge": 0, "spells": [], "traits": traits}
	b.setup([_army(mine), _army(theirs)], [hero, null], seed_value, 0)
	return b


func test_hero_battle_stats_carry_artifact_traits() -> void:
	var h := Hero.new()
	h.artifacts = ["vampire_fang", "twin_quiver"]
	var tr: Dictionary = h.battle_stats()["traits"]
	check(absf(float(tr["lifesteal"]) - 0.2) < 0.001)
	check_eq(int(tr["double_shot"]), 1)


func test_lifesteal_heals_and_revives() -> void:
	var b := _battle([["halberdier", 10]], [["levy", 40]], {"lifesteal": 0.5})
	var me := b.stacks[0]
	me.take_damage(60)  # 3 halberdiers down
	var before := me.total_hp()
	b._strike(me, b.stacks[1], false, false)
	check(me.total_hp() > before, "healed by the hit")
	var ev := b.events.filter(func(e: Dictionary) -> bool: return e["type"] == "heal" and e.get("lifesteal", false))
	check(not ev.is_empty(), "a heal event for the screen")


func test_no_lifesteal_on_ranged_hits() -> void:
	var b := _battle([["crossbowman", 10]], [["levy", 40]], {"lifesteal": 0.5})
	var me := b.stacks[0]
	me.take_damage(15)
	var before := me.total_hp()
	b._strike(me, b.stacks[1], true, false)
	check_eq(me.total_hp(), before)


func test_twin_quiver_shoots_twice() -> void:
	var b := _battle([["crossbowman", 10]], [["troll", 3]], {"double_shot": 1})
	var me := b.stacks[0]
	var n := b.events.size()
	b._shoot(me, b.stacks[1])
	var shots := b.events.slice(n).filter(func(e: Dictionary) -> bool: return e["type"] == "attack" and e["ranged"])
	check_eq(shots.size(), 2)
	check_eq(me.shots_left, me.type.shots - 2)


func test_stun_skips_the_next_turn() -> void:
	var b := _battle([["halberdier", 10]], [["troll", 3]], {"stun_chance": 1.0})
	var troll := b.stacks[1]
	b._strike(b.stacks[0], troll, false, false)
	check(troll.stunned, "stunned")
	# Its next turn is skipped.
	var guard := 0
	var acted := false
	var r := b.round_num
	while not b.is_over() and guard < 10 and b.round_num <= r + 1:
		if b.current == troll:
			acted = true
			break
		b.perform({"type": Battle.Act.DEFEND, "dest": b.current.pos})
		guard += 1
	check(not acted or b.round_num > r, "the troll lost a turn")
	check(not b.events.filter(func(e: Dictionary) -> bool: return e["type"] == "stunned").is_empty())
	check(not troll.stunned, "only one turn")


func test_retaliation_never_stuns() -> void:
	var b := _battle([["halberdier", 10]], [["troll", 3]], {"stun_chance": 1.0})
	b._strike(b.stacks[0], b.stacks[1], false, true)
	check(not b.stacks[1].stunned)


func test_damage_spread_widens_the_range() -> void:
	var b0 := _battle([["halberdier", 10]], [["troll", 3]])
	var b1 := _battle([["halberdier", 10]], [["troll", 3]], {"damage_spread": 1})
	var r0 := b0.damage_range(b0.stacks[0], b0.stacks[1], false)
	var r1 := b1.damage_range(b1.stacks[0], b1.stacks[1], false)
	check(r1.x < r0.x and r1.y > r0.y, "%s vs %s" % [r1, r0])


func test_war_horn_hastes_at_the_start() -> void:
	var b := _battle([["levy", 10], ["halberdier", 5]], [["troll", 1]], {"start_haste": 2})
	for st in b.living(0):
		check_eq(int(st.effects.get("haste", 0)), 2)
	check(not b.living(1)[0].effects.has("haste"), "not the enemy")


func test_phoenix_once_per_battle() -> void:
	var b := _battle([["levy", 10], ["halberdier", 4]], [["troll", 3]], {"phoenix": 1})
	var levy := b.stacks[0]
	levy.take_damage(levy.total_hp())
	b._on_death(levy)
	check(levy.is_alive(), "rises")
	check_eq(levy.total_hp(), 25, "at half strength")
	var hal := b.stacks[1]
	hal.take_damage(hal.total_hp())
	b._on_death(hal)
	check(not hal.is_alive(), "only the first")


func test_warlords_bane() -> void:
	var b := _battle([["halberdier", 10]], [["levy", 5]], {"boss_damage": 0.5})
	var t := b.stacks[1]
	var plain := b.damage_multiplier(b.stacks[0], t, false)
	t.boss = true
	check(absf(b.damage_multiplier(b.stacks[0], t, false) - plain * 1.5) < 0.001)


func test_gravedigger_bleed_hourglass() -> void:
	var run := RunState.create(5)
	run.hero.artifacts.append("gravediggers_ring")
	var n0 := run.hero.army_size()
	run._gravedigger(2000)
	check_eq(run.hero.army_size(), n0 + mini(15, floori(2000 * 0.1 / UnitDB.get_type("skeleton").value)), "skeletons join")
	run.hero.artifacts.append("bloodblade")
	var n1 := run.hero.army_size()
	run._bleed()
	check(run.hero.army_size() < n1, "the Bloodblade takes its due")
	var limit := run.day_limit
	run._take_artifact("hourglass")
	check_eq(run.day_limit, limit + 3)
	run.hero.artifacts.erase("hourglass")
	run._take_artifact("hourglass")
	check_eq(run.day_limit, limit + 3, "only the first time")


func test_cloak_lets_the_hero_walk_past_guards() -> void:
	var run := RunState.create(5)
	var mon: MapObject = run.map.objects_of_kind("monster")[0]
	var side := mon.pos + Vector2i(1, 0)
	if not run.map.is_passable(side) or run.map.object_at(side) != null:
		side = mon.pos + Vector2i(-1, 0)
	run.sync_stealth()
	check(run.map.guard_of(side) == mon.id or not run.map.is_passable(side), "guarded without the cloak")
	run.hero.artifacts.append("cloak_of_shadows")
	run.sync_stealth()
	check_eq(run.map.guard_of(side), -1, "the zone shrinks")
	check_eq(run.map.guard_of(mon.pos), mon.id, "the monster's own tile still fights")


func test_every_artifact_describes_itself() -> void:
	for a: Dictionary in Artifacts.data()["artifacts"]:
		check(Artifacts.describe(a["id"]) != "", a["id"])


# --- Elite and mixed guards -----------------------------------------------------------

func test_elite_stacks_get_their_bonuses() -> void:
	var b := _battle([["levy", 10]], [{"unit": "wolf", "count": 10, "elite": "frenzied"}, {"unit": "wolf", "count": 5, "elite": "vampiric"}])
	var fr := b.stacks[1]
	check_eq(fr.get_attack(), UnitDB.get_type("wolf").attack + 3)
	check_eq(fr.get_speed(), UnitDB.get_type("wolf").speed + 2)
	check(b.trait_of(b.stacks[2], "lifesteal") > 0.3, "vampiric")


func test_regenerating_elite_heals_each_round() -> void:
	var b := _battle([["levy", 10]], [{"unit": "troll", "count": 3, "elite": "regenerating"}])
	var t := b.stacks[1]
	t.take_damage(40)
	var before := t.total_hp()
	b._regen_tick()
	check(t.total_hp() > before)


func test_monster_army_mixed_and_elite() -> void:
	var data := {"unit": "wolf", "count": 20, "extra": [{"unit": "goblin", "count": 8}], "elite": "armored"}
	var army := RunState.monster_army(data)
	var units := {}
	var total := 0
	for e in army:
		if e != null:
			units[e["unit"]] = int(units.get(e["unit"], 0)) + int(e["count"])
			check_eq(e.get("elite", ""), "armored")
			total += 1
	check_eq(units, {"wolf": 20, "goblin": 8})
	check(total <= Battle.ARMY_SLOTS)


func test_generator_places_elites_and_mixed_guards() -> void:
	var elites := 0
	var mixed := 0
	for sd in range(1, 6):
		var run := RunState.create(sd)
		for o in run.map.objects_of_kind("monster"):
			if o.data.has("elite"):
				elites += 1
			if o.data.has("extra"):
				mixed += 1
	check(elites > 5 and mixed > 5, "elites %d, mixed %d" % [elites, mixed])


func test_elite_win_pays_loot() -> void:
	var run := RunState.create(5)
	var mon: MapObject = run.map.objects_of_kind("monster")[0]
	mon.data["elite"] = "armored"
	run._start_encounter("monster", mon)
	var gold: int = run.resources["gold"]
	run._resolve_battle({"winner": 0, "survivors": [run.hero.army, []], "losses_value": [0, 500], "retreated": -1})
	check(run.resources["gold"] > gold, "loot")
	check(not run.events.filter(func(e: Dictionary) -> bool: return e["type"] == "elite_loot").is_empty())


func _dragons(run: RunState) -> int:
	for e in run.hero.army:
		if e != null and e["unit"] == "young_dragon":
			return int(e["count"])
	return 0


func test_dragon_egg_hatches_after_wins_and_grows_weekly() -> void:
	var run := RunState.create(5)
	run.hero.artifacts.append("dragon_egg")
	for i in 3:
		run._egg_win()
	check_eq(_dragons(run), 0, "not yet")
	check_eq(run.egg_wins, 3)
	run._egg_win()
	check_eq(_dragons(run), 1, "hatches on the fourth win")
	check_eq(run.egg_wins, -1)
	run._egg_win()
	check_eq(_dragons(run), 1, "hatches once")
	run._new_week()
	check_eq(_dragons(run), 2, "grows each week")
	check(run.events.any(func(e): return e["type"] == "egg_grew" and e["joined"]))
	run.hero.artifacts.erase("dragon_egg")
	run._new_week()
	check_eq(_dragons(run), 2, "only while carried")
	var back := RunSave.from_dict(RunSave.to_dict(run))
	check_eq(back.egg_wins, -1, "saved")


func test_dragon_egg_waits_for_a_free_slot() -> void:
	var run := RunState.create(5)
	run.hero.artifacts.append("dragon_egg")
	run._new_week()
	check_eq(_dragons(run), 0, "a fresh egg does nothing weekly")
	var full: Array = []
	for i in Battle.ARMY_SLOTS:
		full.append({"unit": ["levy", "goblin", "wolf", "skeleton", "troll"][i], "count": 1})
	run.hero.set_army(full)
	run.egg_wins = 3
	run._egg_win()
	check_eq(_dragons(run), 0, "no room")
	check_eq(run.egg_wins, 4, "still waiting")
	check(run.events.any(func(e): return e["type"] == "egg_full"))
	run.hero.army[0] = null
	run._new_week()
	check_eq(_dragons(run), 1, "hatches when room frees up")


func test_dragon_egg_counts_real_battles() -> void:
	var run := RunState.create(5)
	run.hero.artifacts.append("dragon_egg")
	check(Artifacts.describe("dragon_egg").contains("4 won battles"), Artifacts.describe("dragon_egg"))
	run.pending = {"kind": "monster", "object_id": run.map.objects_of_kind("monster")[0].id}
	run._resolve_battle({"winner": 0, "losses_value": [0, 100], "survivors": [run.hero.army.duplicate(true), []], "retreated": -1})
	check_eq(run.egg_wins, 1)
