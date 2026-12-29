extends "res://tests/framework/test_case.gd"
## Battle magic: mana, casting rules, every spell effect, AI casting.


func _hero(spells: Array, power := 2, knowledge := 5, faction := "") -> Dictionary:
	return {"attack": 0, "defense": 0, "power": power, "knowledge": knowledge, "spells": spells, "faction": faction}


func _battle(spells: Array, mine: Array = [], theirs: Array = [], hero_mana := -1) -> Battle:
	var h := _hero(spells)
	if hero_mana >= 0:
		h["mana"] = hero_mana
	var b := Battle.new()
	b.setup([mine if not mine.is_empty() else [{"unit": "halberdier", "count": 10}, {"unit": "levy", "count": 20}],
		theirs if not theirs.is_empty() else [{"unit": "goblin", "count": 30}, {"unit": "ogre", "count": 3}]],
		[h, null], 1, 0)
	_my_turn(b)
	return b


func _my_turn(b: Battle) -> void:
	var guard := 0
	while b.current.side != 0 and guard < 50:
		b.perform({"type": Battle.Act.DEFEND, "dest": b.current.pos})
		guard += 1


func _my_turn_next_round(b: Battle) -> void:
	var r := b.round_num
	var guard := 0
	while (b.round_num == r or b.current.side != 0) and guard < 100:
		b.perform({"type": Battle.Act.DEFEND, "dest": b.current.pos})
		guard += 1


func _cast(b: Battle, id: String, target: Vector2i) -> bool:
	return b.perform({"type": Battle.Act.CAST, "spell": id, "dest": target})


func _enemy(b: Battle, unit: String) -> BattleStack:
	for s in b.living(1):
		if s.type.id == unit:
			return s
	return null


func test_mana_and_once_per_round() -> void:
	var b := _battle(["firebolt"])
	check_eq(b.max_mana[0], 50)
	check_eq(b.mana[0], 50, "starts full by default")
	var gob := _enemy(b, "goblin")
	var me := b.current
	check(_cast(b, "firebolt", gob.pos))
	check_eq(b.mana[0], 45)
	check(b.current == me, "casting doesn't use the stack's turn")
	check(not _cast(b, "firebolt", gob.pos), "once per round")
	check(b.spell_targets(0, "fireball").is_empty(), "unknown spell")
	check(b.spell_targets(1, "firebolt").is_empty(), "no hero on side 1")


func test_mana_from_hero_and_regen() -> void:
	var b := _battle(["firebolt"], [], [], 3)
	check(b.spell_targets(0, "firebolt").is_empty(), "not enough mana")
	var r := b.round_num
	while b.round_num == r:
		b.perform({"type": Battle.Act.DEFEND, "dest": b.current.pos})
	check_eq(b.mana[0], 3 + Spells.round_regen(5))


func test_firebolt_damage() -> void:
	var b := _battle(["firebolt"])
	var gob := _enemy(b, "goblin")
	var hp := gob.total_hp()
	_cast(b, "firebolt", gob.pos)
	check_eq(hp - gob.total_hp(), Spells.amount("firebolt", 2))
	check_eq(Spells.amount("firebolt", 2), 35)


func test_fireball_hits_everyone_in_radius() -> void:
	var b := _battle(["fireball"])
	var gob := _enemy(b, "goblin")
	var me: BattleStack = b.living(0)[0]
	me.pos = gob.pos + Vector2i(-1, 0)
	var hp_me := me.total_hp()
	var hp_gob := gob.total_hp()
	_cast(b, "fireball", gob.pos)
	check(gob.total_hp() < hp_gob, "enemy hit")
	check(me.total_hp() < hp_me, "own adjacent stack hit too")


func test_chain_lightning_halves() -> void:
	var b := _battle(["chain_lightning"], [], [{"unit": "troll", "count": 3}, {"unit": "troll", "count": 3}])
	var t: Array = b.living(1)
	var hp0: int = t[0].total_hp()
	var hp1: int = t[1].total_hp()
	_cast(b, "chain_lightning", t[0].pos)
	var full := Spells.amount("chain_lightning", 2)
	check_eq(hp0 - t[0].total_hp(), full)
	check_eq(hp1 - t[1].total_hp(), full / 2)


func test_buffs_and_expiry() -> void:
	var b := _battle(["haste"])
	var me := b.current
	var sp := me.get_speed()
	_cast(b, "haste", me.pos)
	check_eq(me.get_speed(), sp + 3)
	check_eq(me.effects["haste"], Spells.rounds(2))
	for i in 200:
		if not me.effects.has("haste") or b.is_over():
			break
		b.perform({"type": Battle.Act.DEFEND, "dest": b.current.pos})
	check(not me.effects.has("haste"), "expires")
	check_eq(me.get_speed(), sp)


func test_slow_weakness_stoneskin_bless() -> void:
	var b := _battle(["slow"])
	var ogre := _enemy(b, "ogre")
	_cast(b, "slow", ogre.pos)
	check_eq(ogre.get_speed(), 2, "4 halved")
	var s := BattleStack.new(UnitDB.get_type("levy"), 10, 0, 0)
	s.effects["weakness"] = 2
	check_eq(s.get_attack(), 0, "attack floors at 0")
	s.effects["stoneskin"] = 2
	check_eq(s.get_defense(), 5)
	s.effects["bless"] = 2
	check(s.deals_max_damage())
	var b2 := _battle([])
	var r := b2.damage_range(s, ogre, false)
	check_eq(r.x, r.y, "blessed: min = max")


func test_summon_and_merge_and_gone_after() -> void:
	var b := _battle(["spirit_wolves"])
	var n := b.stacks.size()
	check(_cast(b, "spirit_wolves", Vector2i(-1, -1)))
	check_eq(b.stacks.size(), n + 1)
	var w: BattleStack = b.stacks[-1]
	check(w.summoned and w.side == 0)
	check_eq(w.count, Spells.amount("spirit_wolves", 2))
	check(b.stack_at(w.pos) == w)
	var army := b.surviving_army(0)
	for e in army:
		check(e == null or e["unit"] != "spirit_wolf", "summons don't join the army")
	check_eq(army.size(), Battle.ARMY_SLOTS)


func test_life_drain_heals_wounded() -> void:
	var b := _battle(["life_drain"])
	var mine: BattleStack = b.living(0)[0]
	mine.take_damage(25)
	var wounded := mine.total_hp()
	var ogre := _enemy(b, "ogre")
	_cast(b, "life_drain", ogre.pos)
	check(mine.total_hp() > wounded, "healed")
	check(mine.count <= 10)


func test_raise_dead_revives() -> void:
	var b := _battle(["raise_dead"])
	var mine: BattleStack = b.living(0)[0]  # 10 halberdiers, 20 hp
	mine.take_damage(120)
	check_eq(mine.count, 4, "80 HP left")
	check(b.spell_targets(0, "raise_dead").has(mine.pos))
	_cast(b, "raise_dead", mine.pos)
	check_eq(mine.count, 8, "80 + 70 = 150 HP: 8 halberdiers")
	check_eq(b.surviving_army(0)[mine.slot]["count"], 8, "revived for good")
	_my_turn_next_round(b)
	_cast(b, "raise_dead", mine.pos)
	check_eq(mine.count, 10, "can't exceed the starting count")


func test_animate_dead() -> void:
	var b := _battle(["animate_dead"])
	var gob := _enemy(b, "goblin")
	check(b.spell_targets(0, "animate_dead").is_empty(), "no corpses yet")
	gob.take_damage(10000)
	var targets := b.spell_targets(0, "animate_dead")
	check(targets.has(gob.pos))
	_cast(b, "animate_dead", gob.pos)
	var sk: BattleStack = b.stacks[-1]
	check(sk.summoned and sk.type.id == "skeleton" and sk.side == 0)
	check_eq(sk.count, Spells.amount("animate_dead", 2) / 6)
	check(gob.animated)


func test_affinity_power() -> void:
	check_eq(Spells.power_for("haste", 2, "bastion"), 3)
	check_eq(Spells.power_for("firebolt", 2, "bastion"), 2)
	check_eq(Spells.power_for("life_drain", 1, "mire"), 2)
	check(Spells.available_schools("mire", []).has("necromancy"))
	check(not Spells.available_schools("bastion", []).has("necromancy"))
	check(Spells.available_schools("bastion", ["invocation"]).has("invocation"))


func test_ai_casts_when_worth_it() -> void:
	var b := _battle(["firebolt", "haste"])
	var a := BattleAI.choose_action(b)
	check_eq(a.get("type", -1), Battle.Act.CAST, "casts at the start of its turn")
	b.perform(a)
	var a2 := BattleAI.choose_action(b)
	check(a2["type"] != Battle.Act.CAST, "then acts normally")


func test_ai_battle_with_magic_finishes() -> void:
	for seed_value in 10:
		var b := Battle.new()
		b.setup([[{"unit": "halberdier", "count": 10}, {"unit": "crossbowman", "count": 10}],
			[{"unit": "mudhulk", "count": 10}, {"unit": "spitter", "count": 10}]],
			[_hero(["firebolt", "spirit_wolves", "bless"]), _hero(["life_drain", "slow", "animate_dead"], 2, 5, "mire")],
			seed_value)
		var guard := 0
		while not b.is_over() and guard < 3000:
			b.perform(BattleAI.choose_action(b))
			guard += 1
		check(b.is_over(), "seed %d finishes" % seed_value)


func test_run_hero_magic() -> void:
	var run := RunState.create(13)
	check_eq(run.hero.spells.size(), 2, "two starting spells")
	for sp in run.hero.spells:
		check(["blast", "enchant"].has(Spells.get_def(sp)["school"]), "base schools only for Bastion")
		check_eq(int(Spells.get_def(sp)["level"]), 1)
	check_eq(run.hero.mana, run.hero.max_mana())
	var same := RunState.create(13)
	check_eq(same.hero.spells, run.hero.spells, "seeded")
	var mods := Meta.mods_for({"scholar": 1}, 0, ["school_invocation"])
	var r2 := RunState.create(13, "bastion", mods)
	check_eq(r2.hero.spells.size(), 3, "Scholar: +1")
	check(r2.schools().has("invocation"))
	var wl: Dictionary = run.map.objects[run.fortress_id].data["hero"]
	check_eq(wl["spells"].size(), 3, "the Warlord casts too")
	check_eq(wl["faction"], "mire")


func test_mana_carries_over_and_regenerates() -> void:
	var run := RunState.create(13)
	run.hero.mana = 3
	run.end_day()
	check_eq(run.hero.mana, 3 + Spells.day_regen(run.hero.knowledge))
	run.hero.mana = 0
	# A battle reports remaining mana back to the hero.
	run.pending = {"kind": "monster", "object_id": -1, "army": [{"unit": "goblin", "count": 1}], "hero": null}
	run.resolve_battle({"winner": 0, "retreated": -1, "survivors": [run.hero.army, []],
		"losses_value": [0, 20], "rounds": 1, "mana": [7, 0]})
	check_eq(run.hero.mana, 7)


func test_mage_tower_teaches_and_refills() -> void:
	var run := RunState.create(13)
	var towers := run.map.objects_of_kind("mage_tower")
	check_eq(towers.size(), 3)
	var t: MapObject = towers[0]
	run.hero.mana = 0
	var known := run.hero.spells.size()
	check(not run._visit(t), "walk-through")
	check_eq(run.hero.spells.size(), known + 1)
	check_eq(run.hero.mana, run.hero.max_mana())
	run._visit(t)
	check_eq(run.hero.spells.size(), known + 1, "once")


func test_quick_combat_with_spells() -> void:
	var run := RunState.create(13)
	run.hero.spells = ["firebolt"]
	run.pending = {"kind": "monster", "object_id": -1, "army": [{"unit": "goblin", "count": 25}], "hero": null}
	var req := run.pending_battle_request()
	check_eq(req["heroes"][0]["spells"], ["firebolt"])
	run.quick_combat()
	check(run.hero.mana < run.hero.max_mana(), "the AI spent mana for us")


func test_summon_units_never_on_the_map() -> void:
	for seed_value in 5:
		var run := RunState.create(seed_value)
		for o in run.map.objects_of_kind("monster"):
			check(UnitDB.get_type(o.data["unit"]).faction != "summon")


## Bless lasts its rounds: the preview, the real hit and the unit card all use max damage in later rounds too.
func test_bless_holds_in_later_rounds() -> void:
	var b := _battle(["bless"])
	var me := b.current
	check(_cast(b, "bless", me.pos))
	check_eq(int(me.effects["bless"]), Spells.rounds(2))
	_my_turn_next_round(b)
	while b.current != me and b.current.side == 0:
		b.perform({"type": Battle.Act.DEFEND, "dest": b.current.pos})
		_my_turn(b)
	check(b.current == me, "the blessed stack's turn, round %d" % b.round_num)
	check(me.deals_max_damage(), "still blessed in round 2")
	var ogre := _enemy(b, "ogre")
	var p := b.preview_attack(me, ogre, false)
	check_eq(p["dmg"].x, p["dmg"].y, "preview: min = max")
	var hp := ogre.total_hp()
	var dest := Vector2i(-1, -1)
	for h in Hex.neighbors(ogre.pos):
		if b.is_legal({"type": Battle.Act.MELEE, "dest": h, "target": ogre.id}):
			dest = h
			break
	if dest == Vector2i(-1, -1):
		ogre.pos = me.pos + Vector2i(1, 0)
		dest = me.pos
	check(b.perform({"type": Battle.Act.MELEE, "dest": dest, "target": ogre.id}), "attack")
	check_eq(hp - ogre.total_hp(), mini(hp, p["dmg"].y), "the hit is the max")
	var card := UnitCard.new()
	card.show_stack(me)
	check_eq(card.stats["damage"].text, str(me.type.dmg_max), "card shows blessed damage")
	card.free()


## Gambler's Dice + Bless: no bad rolls (1x-2x of max); the card and the preview show it.
func test_bless_with_gamblers_dice() -> void:
	var h := _hero(["bless"])
	h["traits"] = {"damage_spread": 1}
	var b := Battle.new()
	b.setup([[{"unit": "arbalest", "count": 20}], [{"unit": "ogre", "count": 30}]], [h, null], 1, 0)
	_my_turn(b)
	var me := b.current
	var ogre := b.living(1)[0]
	var plain := b.damage_range(me, ogre, true)
	check(_cast(b, "bless", me.pos))
	var r := b.damage_range(me, ogre, true)
	check(r.x > plain.x, "bless raises the low end: %s -> %s" % [plain, r])
	check_eq(r.y, plain.y, "same top")
	check_eq(b.spread_of(me), Vector2(1.0, 2.0))
	for i in 30:
		var d := b.roll_damage(me, ogre, true)
		check(d >= r.x and d <= r.y, "roll %d in %s" % [d, r])
	var card := UnitCard.new()
	card.show_stack(me, b)
	check_eq(card.stats["damage"].text, "%d–%d" % [me.type.dmg_max, me.type.dmg_max * 2])
	card.free()
