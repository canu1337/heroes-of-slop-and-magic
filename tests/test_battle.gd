extends "res://tests/framework/test_case.gd"


func _army(entries: Array) -> Array:
	var a := []
	for e in entries:
		a.append(null if e == null else {"unit": e[0], "count": e[1]})
	return a


func _battle(a0: Array, a1: Array, seed_value := 1, heroes := [null, null]) -> Battle:
	var b := Battle.new()
	b.setup([_army(a0), _army(a1)], heroes, seed_value, 0)
	return b


## Plays actions until it is `s`'s turn, defending with everyone else.
func _skip_to(b: Battle, s: BattleStack) -> void:
	var guard := 0
	while b.current != s and guard < 50:
		b.perform({"type": Battle.Act.DEFEND, "dest": b.current.pos})
		guard += 1


func _count_events(b: Battle, type: String) -> int:
	var n := 0
	for e in b.events:
		if e["type"] == type:
			n += 1
	return n


func test_deployment() -> void:
	var b := _battle([["levy", 10], null, ["crossbowman", 5]], [["bog_imp", 10]])
	check_eq(b.stacks.size(), 3)
	check_eq(b.stacks[0].pos, Vector2i(0, 0))
	check_eq(b.stacks[1].pos, Vector2i(0, 4))
	check_eq(b.stacks[2].pos, Vector2i(10, 0))


func test_turn_order_by_speed() -> void:
	# levy speed 4, bog_imp 6, wyrm 9
	var b := _battle([["levy", 10]], [["bog_imp", 10], ["marsh_wyrm", 1]])
	check_eq(b.current.type.id, "marsh_wyrm")
	b.perform({"type": Battle.Act.DEFEND, "dest": b.current.pos})
	check_eq(b.current.type.id, "bog_imp")
	b.perform({"type": Battle.Act.DEFEND, "dest": b.current.pos})
	check_eq(b.current.type.id, "levy")
	b.perform({"type": Battle.Act.DEFEND, "dest": b.current.pos})
	check_eq(b.round_num, 2)
	check_eq(b.current.type.id, "marsh_wyrm")


func test_wait_acts_at_end_slowest_first() -> void:
	var b := _battle([["levy", 10], ["outrider", 1]], [["bog_imp", 10]])
	# order: outrider(8), imp(6), levy(4)
	check_eq(b.current.type.id, "outrider")
	b.perform({"type": Battle.Act.WAIT, "dest": b.current.pos})
	check_eq(b.current.type.id, "bog_imp")
	b.perform({"type": Battle.Act.WAIT, "dest": b.current.pos})
	check_eq(b.current.type.id, "levy")
	b.perform({"type": Battle.Act.DEFEND, "dest": b.current.pos})
	check_eq(b.current.type.id, "bog_imp", "slowest waiter first")
	check(not b.is_legal({"type": Battle.Act.WAIT, "dest": b.current.pos}), "cannot wait twice")
	b.perform({"type": Battle.Act.DEFEND, "dest": b.current.pos})
	check_eq(b.current.type.id, "outrider")


func test_walk_range_and_obstacles() -> void:
	var b := _battle([["levy", 1]], [["levy", 1]])
	var s := b.stacks[0]
	_skip_to(b, s)
	s.pos = Vector2i(0, 4)
	# Wall at column 1 except the top row.
	for r in range(1, 9):
		b.obstacles[Vector2i(1, r)] = true
	var reach := b.reachable(s)
	check(not reach.has(Vector2i(2, 4)), "wall blocks walker")
	check(reach.has(Vector2i(0, 0)), "can walk 4 up")
	check(reach.has(Vector2i(1, 0)), "odd-row shift: 4 steps")
	check(not reach.has(Vector2i(2, 0)), "5 steps is too far")


func test_flyer_ignores_obstacles() -> void:
	var b := _battle([["marsh_wyrm", 1]], [["levy", 1]])
	var s := b.current
	s.pos = Vector2i(0, 4)
	for r in 9:
		b.obstacles[Vector2i(1, r)] = true
	var reach := b.reachable(s)
	check(reach.has(Vector2i(5, 4)), "flyer crosses wall")
	check(not reach.has(Vector2i(1, 4)), "cannot land on obstacle")
	check(reach.has(Vector2i(9, 4)))
	check(not reach.has(Vector2i(10, 4)), "beyond speed 9")


func test_illegal_actions_rejected() -> void:
	var b := _battle([["levy", 1]], [["levy", 1]])
	var s := b.stacks[0]
	_skip_to(b, s)
	check(not b.perform({"type": Battle.Act.MOVE, "dest": Vector2i(9, 4)}), "too far")
	check(not b.perform({"type": Battle.Act.SHOOT, "dest": s.pos, "target": 1}), "levy can't shoot")
	check(not b.perform({"type": Battle.Act.MELEE, "dest": s.pos, "target": 1}), "not adjacent")
	check(b.current == s, "turn unchanged")
	check_eq(s.pos, Vector2i(0, 0))


func test_damage_multiplier() -> void:
	var b := _battle([["halberdier", 1]], [["halberdier", 1]])
	var a := b.stacks[0]
	var d := b.stacks[1]
	# halberdier: attack 6, defense 7
	check(is_equal_approx(b.damage_multiplier(a, d, false), 0.975), "base -1")
	a.attack_bonus = 1
	check_eq(b.damage_multiplier(a, d, false), 1.0)
	a.attack_bonus = 5
	check(is_equal_approx(b.damage_multiplier(a, d, false), 1.2), "+4 diff")
	a.attack_bonus = 100
	check(is_equal_approx(b.damage_multiplier(a, d, false), 4.0), "cap +300%")
	a.attack_bonus = 0
	d.defense_bonus = 7
	check(is_equal_approx(b.damage_multiplier(a, d, false), 0.8), "-8 diff")
	d.defense_bonus = 100
	check(is_equal_approx(b.damage_multiplier(a, d, false), 0.3), "cap -70%")


func test_defend_bonus() -> void:
	var b := _battle([["halberdier", 1]], [["levy", 1]])
	var s := b.stacks[0]
	check_eq(s.get_defense(), 7)
	s.defending = true
	check_eq(s.get_defense(), 9)
	var l := b.stacks[1]
	l.defending = true
	check_eq(l.get_defense(), 2, "min +1")


func test_melee_with_retaliation() -> void:
	var b := _battle([["halberdier", 10]], [["halberdier", 10]])
	var a := b.stacks[0]
	var d := b.stacks[1]
	a.pos = Vector2i(4, 4)
	d.pos = Vector2i(5, 4)
	_skip_to(b, a)
	check(b.perform({"type": Battle.Act.MELEE, "dest": a.pos, "target": d.id}), "melee legal")
	check(d.count < 10, "defender took damage")
	check(a.count < 10, "attacker took retaliation")
	var atk := b.events.filter(func(e): return e["type"] == "attack")
	check_eq(atk.size(), 2)
	check(atk[1]["retaliation"] and atk[1]["attacker"] == d.id, "second strike is d's retaliation")
	# Defender's own attack is answered by the attacker's (unused) retaliation.
	_skip_to(b, d)
	b.perform({"type": Battle.Act.MELEE, "dest": d.pos, "target": a.id})
	var attacks := 0
	for e in b.events:
		if e["type"] == "attack":
			attacks += 1
	check(attacks >= 4, "both strikes answered (got %d)" % attacks)


func test_no_retaliation_ability() -> void:
	var b := _battle([["levy", 30]], [["rot_hydra", 1]])
	var h := b.stacks[1]
	var l := b.stacks[0]
	h.pos = Vector2i(5, 4)
	l.pos = Vector2i(4, 4)
	_skip_to(b, h)
	var before := l.count
	b.perform({"type": Battle.Act.MELEE, "dest": h.pos, "target": l.id})
	check(l.count < before)
	check_eq(_count_events(b, "attack"), 1, "no retaliation against hydra")


func test_unlimited_retaliation() -> void:
	var b := _battle([["bog_imp", 5], ["bog_imp", 5]], [["mudhulk", 5]])
	var hulk := b.stacks[2]
	hulk.pos = Vector2i(5, 4)
	b.stacks[0].pos = Vector2i(4, 4)
	b.stacks[1].pos = Vector2i(6, 4)
	b.perform({"type": Battle.Act.MELEE, "dest": b.stacks[0].pos, "target": hulk.id})
	b.perform({"type": Battle.Act.MELEE, "dest": b.stacks[1].pos, "target": hulk.id})
	var rets := 0
	for e in b.events:
		if e["type"] == "attack" and e["retaliation"]:
			rets += 1
	check_eq(rets, 2, "hulk retaliates against both")


func test_retaliation_once_per_round() -> void:
	var b := _battle([["bog_imp", 5], ["bog_imp", 5]], [["halberdier", 5]])
	var hal := b.stacks[2]
	hal.pos = Vector2i(5, 4)
	b.stacks[0].pos = Vector2i(4, 4)
	b.stacks[1].pos = Vector2i(6, 4)
	b.perform({"type": Battle.Act.MELEE, "dest": b.stacks[0].pos, "target": hal.id})
	b.perform({"type": Battle.Act.MELEE, "dest": b.stacks[1].pos, "target": hal.id})
	var rets := 0
	for e in b.events:
		if e["type"] == "attack" and e["retaliation"]:
			rets += 1
	check_eq(rets, 1)


func test_double_strike() -> void:
	var b := _battle([["sunblade", 1]], [["ogre", 2]])
	var s := b.stacks[0]
	s.pos = Vector2i(4, 4)
	b.stacks[1].pos = Vector2i(5, 4)
	b.perform({"type": Battle.Act.MELEE, "dest": s.pos, "target": 1})
	check_eq(_count_events(b, "attack"), 3, "strike, retaliation, strike")


func test_shooting() -> void:
	var b := _battle([["crossbowman", 10]], [["levy", 10]])
	var x := b.stacks[0]
	check(b.can_shoot(x))
	check(b.perform({"type": Battle.Act.SHOOT, "dest": x.pos, "target": 1}))
	check_eq(x.shots_left, 11)
	check(b.stacks[1].count < 10)
	check_eq(_count_events(b, "attack"), 1, "no retaliation vs ranged")


func test_shooter_blocked_when_adjacent() -> void:
	var b := _battle([["crossbowman", 10]], [["levy", 10]])
	var x := b.stacks[0]
	x.pos = Vector2i(4, 4)
	b.stacks[1].pos = Vector2i(5, 4)
	check(not b.can_shoot(x))
	check(not b.is_legal({"type": Battle.Act.SHOOT, "dest": x.pos, "target": 1}))
	check(is_equal_approx(b.damage_multiplier(x, b.stacks[1], false),
		0.5 * (1.0 + 0.05 * 3)), "half damage in melee")


func test_battle_ends_and_results() -> void:
	var b := _battle([["sunblade", 5]], [["levy", 1]])
	var s := b.stacks[0]
	s.pos = Vector2i(9, 0)
	b.perform({"type": Battle.Act.MELEE, "dest": s.pos, "target": 1})
	check(b.is_over())
	check_eq(b.winner, 0)
	check_eq(b.losses_value(1), 20)
	check_eq(b.losses_value(0), 0)
	var army := b.surviving_army(0)
	check_eq(army[0], {"unit": "sunblade", "count": 5})
	check_eq(b.events[-1]["type"], "end")


func test_hero_bonuses_apply() -> void:
	var b := _battle([["levy", 1]], [["levy", 1]], 1, [{"attack": 3, "defense": 2}, null])
	check_eq(b.stacks[0].get_attack(), 4)
	check_eq(b.stacks[0].get_defense(), 3)
	check_eq(b.stacks[1].get_attack(), 1)


func _auto(b: Battle) -> int:
	var guard := 0
	while not b.is_over() and guard < 5000:
		var a := BattleAI.choose_action(b)
		if not b.perform(a):
			return -2
		guard += 1
	return b.winner


func test_ai_battle_finishes_and_is_deterministic() -> void:
	var a0 := [["levy", 30], ["crossbowman", 10], ["halberdier", 6], ["outrider", 3], ["sunblade", 1]]
	var a1 := [["bog_imp", 30], ["spitter", 10], ["mudhulk", 6], ["marsh_wyrm", 3], ["rot_hydra", 1]]
	var b1 := Battle.new()
	b1.setup([_army(a0), _army(a1)], [null, null], 42)
	var w1 := _auto(b1)
	check(w1 == 0 or w1 == 1, "battle finished with a winner (got %d)" % w1)
	var b2 := Battle.new()
	b2.setup([_army(a0), _army(a1)], [null, null], 42)
	_auto(b2)
	check_eq(b2.events.size(), b1.events.size(), "same seed, same event count")
	check_eq(str(b2.events[-1]), str(b1.events[-1]), "same seed, same outcome")


func test_ai_stronger_army_wins() -> void:
	var wins := 0
	for seed_value in 20:
		var b := Battle.new()
		b.setup([_army([["halberdier", 20], ["crossbowman", 15]]), _army([["bandit", 15]])], [null, null], seed_value)
		if _auto(b) == 0:
			wins += 1
	check_eq(wins, 20, "overwhelming army always wins")


func test_retreat() -> void:
	var b := _battle([["levy", 10]], [["bog_imp", 10]], 1, [{"attack": 0, "defense": 0}, null])
	var mine := b.stacks[0]
	_skip_to(b, b.stacks[1])
	check(not b.can_retreat(0), "not on enemy turn")
	check(not b.can_retreat(1), "neutrals cannot retreat")
	_skip_to(b, mine)
	check(b.retreat(0))
	check_eq(b.winner, 1)
	check_eq(b.retreated, 0)
	check_eq(b.surviving_army(0).filter(func(e): return e != null).size(), 0, "army lost")
	check_eq(b.losses_value(0), 200, "retreat losses count")


func test_preview_attack() -> void:
	var b := _battle([["halberdier", 10]], [["levy", 20]])
	var a := b.stacks[0]
	var t := b.stacks[1]
	var p := b.preview_attack(a, t, false)
	# halberdier att 6 vs levy def 1: x1.25; 10 x [3,5] -> [37, 62]
	check_eq(p["dmg"], Vector2i(37, 62))
	check_eq(p["kills"], Vector2i(7, 12))
	check(p["ret_dmg"].y > 0, "levies would retaliate")
	var big := b.preview_attack(t, a, false)
	check(big["kills"].x >= 0)
	var shot := b.preview_attack(a, t, true)
	check_eq(shot["ret_dmg"], Vector2i.ZERO, "no retaliation for ranged")


func test_turn_order_preview() -> void:
	var b := _battle([["levy", 10], ["outrider", 1]], [["bog_imp", 10]])
	var order := b.turn_order_preview(6)
	check_eq(order.size(), 6)
	check_eq(order[0].type.id, "outrider")
	check_eq(order[1].type.id, "bog_imp")
	check_eq(order[2].type.id, "levy")
	check_eq(order[3].type.id, "outrider", "next round starts")
	b.perform({"type": Battle.Act.WAIT, "dest": b.current.pos})
	order = b.turn_order_preview(3)
	check_eq(order[0].type.id, "bog_imp")
	check_eq(order[2].type.id, "outrider", "waiting stack at the end of the round")


func test_moving_away_from_an_enemy_gives_it_a_free_hit() -> void:
	var b := _battle([["halberdier", 10]], [["goblin", 10], ["wolf", 3]])
	var me: BattleStack = b.living(0)[0]
	var gob: BattleStack = b.living(1)[0]
	var wolf: BattleStack = b.living(1)[1]
	me.pos = Vector2i(5, 5)
	gob.pos = Vector2i(6, 5)
	wolf.pos = Vector2i(10, 1)
	_skip_to(b, me)
	var hp := me.total_hp()
	var away := Vector2i(3, 5)
	check_eq(b.free_strikers(me, away).size(), 1)
	var n := b.events.size()
	check(b.perform({"type": Battle.Act.MOVE, "dest": away}))
	var hits := b.events.slice(n).filter(func(e): return e["type"] == "attack" and e.get("free", false))
	check_eq(hits.size(), 1, "one free hit")
	check(me.total_hp() < hp, "took damage")
	check(not gob.retaliated, "not its retaliation")
	check_eq(me.pos, away)
	var types := b.events.slice(n).map(func(e): return e["type"])
	check(types.find("attack") < types.find("move"), "hit lands before the move")


func test_no_free_hit_when_staying_adjacent_or_not_adjacent() -> void:
	var b := _battle([["halberdier", 10]], [["goblin", 10]])
	var me: BattleStack = b.living(0)[0]
	var gob: BattleStack = b.living(1)[0]
	me.pos = Vector2i(2, 2)
	gob.pos = Vector2i(9, 8)
	check(b.free_strikers(me, Vector2i(4, 2)).is_empty())
	me.pos = Vector2i(5, 5)
	gob.pos = Vector2i(6, 5)
	for d in Hex.neighbors(me.pos):
		if Hex.is_adjacent(d, gob.pos) and d != gob.pos:
			check(b.free_strikers(me, d).is_empty(), "sidestep around it is free")


func test_ai_caution_holds_back_briefly_and_never_when_stronger() -> void:
	var b := _battle([["wolf", 6]], [["wolf", 6]], 1)
	check_eq(BattleAI.caution(b, 1), 1.0, "even fight, round 1: hold back")
	b.round_num = 3
	check_eq(BattleAI.caution(b, 1), 0.5, "round 3: half")
	b.round_num = 5
	check_eq(BattleAI.caution(b, 1), 0.0, "round 5: charge")
	var strong := _battle([["wolf", 3]], [["wolf", 12]], 1)
	check_eq(BattleAI.caution(strong, 1), 0.0, "the much stronger army charges at once")
	check_eq(BattleAI.caution(strong, 0), 1.0, "the weaker one may still wait")


func test_ai_holding_back_heads_for_the_enemy_army_not_a_corner() -> void:
	# One enemy stack a bit nearer down the side, the bulk of the army straight ahead: the position
	# score must prefer closing in on the army over drifting towards the lone stack.
	var b := _battle([["levy", 5], ["halberdier", 20]], [["wolf", 5]], 1)
	b.stacks[0].pos = Vector2i(4, 8)
	b.stacks[1].pos = Vector2i(2, 2)
	var w := b.stacks[2]
	w.pos = Vector2i(9, 2)
	var ahead := BattleAI._position_score(b, w, Vector2i(7, 2), 0.0)
	var side := BattleAI._position_score(b, w, Vector2i(8, 7), 0.0)
	check(ahead > side, "towards the army (%.3f) beats sideways to the lone stack (%.3f)" % [ahead, side])


## Leaving an adjacent enemy to attack another gives it a free hit: the AI must count it in full.
## (A clamp after subtracting it made "walk off and get hit" tie with staying.)
func test_ai_does_not_walk_away_into_free_hits_for_a_small_prize() -> void:
	var b := _battle([["levy", 5]], [["mudhulk", 10], ["bog_imp", 1]])
	var me := b.stacks[0]
	var hulks := b.stacks[1]
	var imp := b.stacks[2]
	me.pos = Vector2i(5, 4)
	hulks.pos = Vector2i(6, 4)
	imp.pos = Vector2i(4, 7)
	_skip_to(b, me)
	check_eq(b.current, me)
	var a := BattleAI.choose_action(b)
	var stays: bool = a["type"] in [Battle.Act.DEFEND, Battle.Act.WAIT] or (a.has("dest") and Hex.is_adjacent(a["dest"], hulks.pos))
	check(stays, "stays next to the mudhulks instead of walking into their free hit: %s" % [a])
	# Not by luck of the action order: walking off to the imp scores clearly below staying.
	var leave := -INF
	var stay := -INF
	for act in b.get_legal_actions():
		var v := BattleAI._score(b, me, act)
		if act["type"] == Battle.Act.MELEE and act["target"] == imp.id:
			leave = maxf(leave, v)
		elif act["type"] == Battle.Act.MELEE and act["target"] == hulks.id and act["dest"] == me.pos:
			stay = maxf(stay, v)
	check(leave > -INF and stay > -INF, "both options exist")
	check(leave < stay - 1.0, "leaving (%.1f) costs more than staying (%.1f)" % [leave, stay])
