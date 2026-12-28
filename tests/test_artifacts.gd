extends "res://tests/framework/test_case.gd"
## Artifacts: data, pickup, full-slot swaps, stat / economy / battle effects, generation, saving.


func _mini_run() -> RunState:
	var run := RunState.new()
	for r in Economy.resources():
		run.resources[r] = 0
	run.map = AdventureMap.new(12, 6)
	run.hero = Hero.new()
	run.hero.max_move_points = 1000
	run.hero.move_points = 1000
	run.hero.pos = Vector2i(1, 1)
	run.hero.set_army([{"unit": "halberdier", "count": 30}])
	run.town_id = run.map.add_object("town", Vector2i(0, 0), {"faction": "bastion",
		"built": ["dwelling_1"], "built_day": 0, "pool": {"levy": 50}}).id
	run.fortress_id = run.map.add_object("fortress", Vector2i(11, 5), {"army": [{"unit": "levy", "count": 1}], "hero": null}).id
	return run


func test_data_is_valid() -> void:
	var ids := Artifacts.all_ids()
	check(ids.size() >= 20)
	for id in ids:
		var a := Artifacts.get_def(id)
		check(Artifacts.RARITIES.has(a["rarity"]), id)
		check(Artifacts.describe(id) != "", "described: " + id)
		for sp in a["mods"].get("spells", []):
			check(Spells.has(sp), "%s grants a real spell" % id)
	for rarity in Artifacts.RARITIES:
		check(Artifacts.pool(rarity).size() >= int(Artifacts.data()["placement"][rarity]), rarity)


func test_pickup_passes_through_and_scores() -> void:
	var run := _mini_run()
	run.map.add_object("artifact", Vector2i(3, 1), {"artifact": "iron_sword"})
	run.move_hero(Vector2i(5, 1))
	check_eq(run.hero.pos, Vector2i(5, 1), "doesn't stop the hero")
	check_eq(run.hero.artifacts, ["iron_sword"])
	check(run.map.object_at(Vector2i(3, 1)) == null)
	check_eq(run.stats["gathered_value"], 600)
	check_eq(run.hero.total_attack(), run.hero.attack + 1)
	check_eq(run.hero.battle_stats()["attack"], run.hero.attack + 1)


func test_full_slots_swap_or_leave() -> void:
	var run := _mini_run()
	for i in Artifacts.slots():
		run.hero.artifacts.append("spyglass")
	run.found_artifacts = ["spyglass"]
	run.map.add_object("artifact", Vector2i(3, 1), {"artifact": "sword_of_valor"})
	run.move_hero(Vector2i(5, 1))
	check_eq(run.hero.pos, Vector2i(3, 1), "stops to decide")
	check(not run.can_act())
	check(not run.choose(Artifacts.slots() + 1), "bad index")
	check(run.choose(Artifacts.slots()), "leave it")
	check_eq(run.map.object_at(Vector2i(3, 1)).data["artifact"], "sword_of_valor", "still there")
	check_eq(run.hero.artifacts.count("sword_of_valor"), 0)
	# Step off and back on; swap slot 2.
	run.move_hero(Vector2i(4, 1))
	run.move_hero(Vector2i(3, 1))
	check(run.choose(2))
	check(run.hero.artifacts.has("sword_of_valor"))
	check_eq(run.hero.artifacts.size(), Artifacts.slots())
	check_eq(run.map.object_at(Vector2i(3, 1)).data["artifact"], "spyglass", "old one left behind")
	var score: int = run.stats["gathered_value"]
	# Swapping back and forth doesn't farm score.
	run.move_hero(Vector2i(4, 1))
	run.move_hero(Vector2i(3, 1))
	run.choose(run.hero.artifacts.find("sword_of_valor"))
	check_eq(run.stats["gathered_value"], score, "no swap farming")


func test_losing_knowledge_clamps_mana() -> void:
	var run := _mini_run()
	run.hero.artifacts = ["tome_of_lore"]
	for i in Artifacts.slots() - 1:
		run.hero.artifacts.append("spyglass")
	run.hero.mana = run.hero.max_mana()
	run.map.add_object("artifact", Vector2i(2, 1), {"artifact": "iron_sword"})
	run.move_hero(Vector2i(2, 1))
	run.choose(0)
	check_eq(run.hero.mana, run.hero.max_mana())
	check_eq(run.hero.max_mana(), Spells.max_mana(run.hero.knowledge))


func test_daily_effects() -> void:
	var run := _mini_run()
	run.hero.artifacts = ["golden_goose", "woodcutters_axe", "travelers_boots", "spyglass"]
	var gold: int = run.resources["gold"]
	run.end_day()
	check_eq(run.resources["gold"] - gold, run.town_income()["gold"] + 500)
	check_eq(run.resources["wood"], 1)
	check_eq(run.hero.move_points, 1200)
	check_eq(run.sight(), int(Economy.get_value("hero_sight")) + 3)


func test_recruit_discount() -> void:
	var run := _mini_run()
	var base: int = UnitDB.get_type("levy").cost["gold"]
	run.hero.artifacts = ["merchants_seal"]
	check_eq(run.unit_cost("levy")["gold"], roundi(base * 0.85))
	run.resources["gold"] = run.unit_cost("levy")["gold"] * 10
	run.hero.pos = Vector2i(1, 0)
	check(run.recruit(run.town_id, "levy", 10))
	check_eq(run.resources["gold"], 0)


func test_weekly_units() -> void:
	var run := _mini_run()
	run.hero.artifacts = ["horn_of_the_pack"]
	for i in 7:
		run.end_day()
	check(run.hero.army.any(func(e): return e != null and e["unit"] == "wolf" and e["count"] == 6), "wolves joined")


func test_battle_effects() -> void:
	var h := Hero.new()
	h.artifacts = ["banner_of_haste", "spellbinders_ring", "staff_of_embers", "mana_pearl", "grimoire_of_flame"]
	var stats := h.battle_stats("bastion")
	check(stats["spells"].has("fireball"), "granted spell")
	var b := Battle.new()
	b.setup([[{"unit": "halberdier", "count": 5}], [{"unit": "goblin", "count": 5}]], [stats, null], 1)
	var mine: BattleStack = b.living(0)[0]
	check_eq(mine.get_speed(), mine.type.speed + 1)
	check_eq(b.spell_cost(0, "fireball"), int(Spells.get_def("fireball")["cost"]) - 3)
	check_eq(b.spell_power(0, "fireball"), h.total_power() + 2)
	check_eq(b.mana_regen[0], Spells.round_regen(h.total_knowledge()) + 2)


func test_generated_map_has_artifacts_and_heirloom() -> void:
	var mods := Meta.mods_for({"heirloom": 2}, 0)
	var run := RunState.create(5, "bastion", mods)
	var arts := run.map.objects_of_kind("artifact")
	check_eq(arts.size(), 7)
	var rar := {}
	for o in arts:
		var r: String = Artifacts.get_def(o.data["artifact"])["rarity"]
		rar[r] = rar.get(r, 0) + 1
	check_eq(rar, {"minor": 3, "major": 3, "relic": 1})
	check_eq(run.hero.artifacts.size(), 2, "heirloom")
	check_eq(Artifacts.get_def(run.hero.artifacts[0])["rarity"], "minor")
	var again := RunState.create(5, "bastion", mods)
	check_eq(again.hero.artifacts, run.hero.artifacts, "seeded")


func test_save_round_trip() -> void:
	var run := RunState.create(9)
	run.hero.artifacts = ["lucky_coin", "oak_shield"]
	run.found_artifacts = ["lucky_coin", "oak_shield", "spyglass"]
	var back := RunSave.from_dict(RunSave.to_dict(run))
	check_eq(back.hero.artifacts, run.hero.artifacts)
	check_eq(back.found_artifacts, run.found_artifacts)


func test_warlord_claims_a_skipped_relic() -> void:
	var run := _mini_run()
	var f: MapObject = run.map.objects[run.fortress_id]
	f.data["hero"] = {"attack": 4, "defense": 4, "power": 2, "knowledge": 2, "spells": ["firebolt"], "faction": "mire"}
	var relic := run.map.add_object("artifact", Vector2i(8, 1), {"artifact": "crown_of_command"})
	run.map.add_object("artifact", Vector2i(9, 1), {"artifact": "sword_of_valor"})  # majors don't count
	check_eq(run.warlord_relic(), "crown_of_command")
	run._start_encounter("warlord_march", f)
	check_eq(run.pending["relic"], "crown_of_command")
	check_eq(run.pending["hero"]["attack"], 7)
	check_eq(run.pending["hero"]["defense"], 7)
	check_eq(f.data["hero"]["attack"], 4, "fortress data itself unchanged")
	check_eq(run.pending_battle_request()["heroes"][1]["attack"], 7)
	# Taken by the hero: no relic for the Warlord.
	run.pending = {}
	run.map.remove_object(relic.id)
	check_eq(run.warlord_relic(), "")
	run._start_encounter("fortress", f)
	check_eq(run.pending["relic"], "")
	check_eq(run.pending["hero"]["attack"], 4)


func test_warlord_relic_battle_effects() -> void:
	var base := {"attack": 4, "defense": 4, "power": 2, "knowledge": 2, "spells": ["firebolt"], "faction": "mire"}
	var orb := Artifacts.apply_to_battle_hero(base, "orb_of_storms")
	check(orb["spells"].has("chain_lightning") and orb["mana_regen"] == 3)
	check_eq(base["spells"], ["firebolt"], "original untouched")
	var purse := Artifacts.apply_to_battle_hero(base, "endless_purse")
	check_eq(purse["attack"], 6, "useless-in-battle relics use warlord_mods")
	var boots := Artifacts.apply_to_battle_hero(base, "seven_league_boots")
	check_eq(boots["unit_speed"], 1)
	for id in Artifacts.pool("relic"):
		check(Artifacts.warlord_describe(id) != "", id)
	var b := Battle.new()
	b.setup([[{"unit": "levy", "count": 5}], [{"unit": "goblin", "count": 5}]], [null, Artifacts.apply_to_battle_hero(base, "war_drums")], 1)
	var gob: BattleStack = b.living(1)[0]
	check_eq(gob.get_speed(), gob.type.speed + 2)
