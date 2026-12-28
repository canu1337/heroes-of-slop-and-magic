extends "res://tests/framework/test_case.gd"
## Neutral creatures with abilities (data/units.json traits / on_hit / abilities).


func _battle(mine: Array, theirs: Array, seed_value := 3) -> Battle:
	var b := Battle.new()
	var a0 := []
	for e in mine:
		a0.append({"unit": e[0], "count": e[1]})
	var a1 := []
	for e in theirs:
		a1.append({"unit": e[0], "count": e[1]})
	b.setup([a0, a1], [{"attack": 0, "defense": 0, "power": 3, "knowledge": 3, "spells": ["firebolt", "fireball", "slow"]}, null], seed_value, 0)
	return b


func test_new_monsters_have_sprites_and_descriptions() -> void:
	for id in ["skeleton_archer", "fire_imp", "giant_spider", "goblin_shaman", "stone_golem", "basilisk", "treant", "young_dragon"]:
		var t := UnitDB.get_type(id)
		check(t != null and t.faction == "neutral", id)
		check(UnitSprites.load_path(UnitSprites.unit_path(id)) != null, "sprite " + id)
		if id != "skeleton_archer":
			check(t.desc != "", "desc " + id)


func test_spider_web_slows() -> void:
	var b := _battle([["halberdier", 5]], [["giant_spider", 5]])
	var hal := b.stacks[0]
	var sp0 := hal.get_speed()
	b._strike(b.stacks[1], hal, false, false)
	check(hal.effects.has("slow"), "webbed")
	check(hal.get_speed() < sp0)


func test_shaman_hex_weakens_from_range() -> void:
	var b := _battle([["halberdier", 5]], [["goblin_shaman", 5]])
	b._strike(b.stacks[1], b.stacks[0], true, false)
	check(b.stacks[0].effects.has("weakness"))


func test_golem_is_spell_immune() -> void:
	var b := _battle([["halberdier", 5]], [["stone_golem", 3], ["goblin", 10]])
	var golem := b.stacks[1]
	check(not b.targets_for(0, "firebolt").has(golem.pos), "can't be targeted")
	check(not b.targets_for(0, "slow").has(golem.pos))
	check(not b.spell_affected(0, "fireball", golem.pos).has(golem), "the blast passes it by")
	# Nor do its own kind's webs (on-hit spells) stick.
	var b2 := _battle([["stone_golem", 2]], [["giant_spider", 5]])
	b2._strike(b2.stacks[1], b2.stacks[0], false, false)
	check(not b2.stacks[0].effects.has("slow"))


func test_fire_imps_explode_on_death() -> void:
	var b := _battle([["halberdier", 10]], [["fire_imp", 6], ["goblin", 5]])
	var imp := b.stacks[1]
	var hal := b.stacks[0]
	var gob := b.stacks[2]
	imp.pos = Vector2i(5, 5)
	hal.pos = Vector2i(4, 5)
	gob.pos = Vector2i(6, 5)
	var h0 := hal.total_hp()
	var g0 := gob.total_hp()
	imp.take_damage(imp.total_hp())
	b._on_death(imp)
	check_eq(h0 - hal.total_hp(), 18, "3 per imp")
	check(gob.total_hp() < g0, "its own side burns too")
	check(not b.events.filter(func(e: Dictionary) -> bool: return e["type"] == "explode").is_empty())


func test_dragon_breath_hits_the_stack_behind() -> void:
	var b := _battle([["levy", 20], ["levy", 20]], [["young_dragon", 1]])
	var dragon := b.stacks[2]
	var front := b.stacks[0]
	var back := b.stacks[1]
	dragon.pos = Vector2i(6, 5)
	front.pos = Vector2i(5, 5)
	back.pos = Battle.hex_behind(dragon.pos, front.pos)
	check_eq(back.pos, Vector2i(4, 5))
	var b0 := back.total_hp()
	b._strike(dragon, front, false, false)
	check(back.total_hp() < b0, "burned")
	# Not on a retaliation.
	var b1 := back.total_hp()
	b._strike(dragon, front, false, true)
	check_eq(back.total_hp(), b1)


func test_basilisk_and_treant_traits() -> void:
	var b := _battle([["halberdier", 5]], [["basilisk", 2], ["treant", 1]])
	check(b.trait_of(b.stacks[1], "stun_chance") > 0.2)
	var treant := b.stacks[2]
	treant.take_damage(40)
	var hp := treant.total_hp()
	b._regen_tick()
	check(treant.total_hp() > hp, "regrows")


func test_generated_maps_use_new_monsters() -> void:
	var seen := {}
	for sd in range(1, 13):
		var run := RunState.create(sd)
		for o in run.map.objects_of_kind("monster"):
			seen[o.data["unit"]] = true
			for e: Dictionary in o.data.get("extra", []):
				seen[e["unit"]] = true
	var n := 0
	for id in ["skeleton_archer", "fire_imp", "giant_spider", "goblin_shaman", "stone_golem", "basilisk", "treant", "young_dragon"]:
		if seen.has(id):
			n += 1
	check(n >= 6, "new monsters on maps: %d of 8 (%s)" % [n, seen.keys()])
