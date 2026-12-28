extends "res://tests/framework/test_case.gd"
## The Warlord as a boss on the field (data/warlords.json, Battle boss section, MapGenerator).


func _army(entries: Array) -> Array:
	var a := []
	for e in entries:
		a.append(null if e == null else {"unit": e[0], "count": e[1]})
	return a


func _boss(arch: String, hp := 400, walls := true) -> Dictionary:
	return {"archetype": arch, "name": "Test Lord", "hp": hp, "dmg_min": 10, "dmg_max": 12, "value": 5000,
		"power": 4, "walls": walls}


func _battle(arch: String, mine: Array = [["levy", 20]], theirs: Array = [["bog_imp", 10]], hp := 400) -> Battle:
	var b := Battle.new()
	var hero := {"attack": 0, "defense": 0, "power": 2, "knowledge": 0, "spells": [], "boss": _boss(arch, hp)}
	b.setup([_army(mine), _army(theirs)], [null, hero], 3)
	return b


func _pass_round(b: Battle) -> void:
	var r := b.round_num
	var guard := 0
	while not b.is_over() and b.round_num == r and guard < 60:
		b.perform({"type": Battle.Act.DEFEND, "dest": b.current.pos})
		guard += 1


func _events(b: Battle, type: String) -> Array:
	return b.events.filter(func(e): return e["type"] == type)


func test_the_warlord_stands_behind_the_walls() -> void:
	var b := _battle("tyrant")
	check(b.boss != null, "a boss stack")
	check_eq(b.boss.pos, Battle.BOSS_POS)
	check_eq(b.boss.type.hp, 400, "hp from the boss dict")
	check_eq(b.boss.count, 1)
	check_eq(b.boss.type.value, 5000)
	for p in Battle.FORTRESS_WALLS:
		check(b.obstacles.has(p), "wall at %s" % p)
	check_eq(b.obstacles.size(), Battle.FORTRESS_WALLS.size(), "only the walls")
	check(not b.surviving_army(1).any(func(e): return e != null and str(e["unit"]).begins_with("warlord")),
		"not part of the army afterwards")


func test_no_walls_out_in_the_field() -> void:
	var b := Battle.new()
	var hero := {"attack": 0, "defense": 0, "power": 2, "knowledge": 0, "spells": [], "boss": _boss("tyrant", 400, false)}
	b.setup([_army([["levy", 5]]), _army([["bog_imp", 5]])], [null, hero], 3, 0)
	check(b.boss != null)
	check_eq(b.obstacles.size(), 0, "the march fights in the open")


func test_killing_the_warlord_wins_even_with_troops_left() -> void:
	var b := _battle("tyrant", [["levy", 20]], [["bog_imp", 30]], 50)
	b.boss.take_damage(1000)
	b._check_winner()
	check_eq(b.winner, 0)
	check_eq(_events(b, "boss_down").size(), 1)
	check(not b.living(1).is_empty(), "the army is still standing: it flees")


func test_the_ability_is_announced_then_used() -> void:
	var b := _battle("tyrant")  # war cry: first round 2, every 3
	check_eq(_events(b, "boss_warn").size(), 1, "round 1 warns of round 2")
	check_eq(int(_events(b, "boss_warn")[0]["round"]), 2)
	_pass_round(b)
	check_eq(b.round_num, 2)
	var used := _events(b, "boss_ability")
	check_eq(used.size(), 1, "used at round 2")
	for st in b.living(1):
		check(st.effects.has("bless"), "%s blessed" % st.type.id)
	check_eq(b.boss_next, 5)
	_pass_round(b)
	_pass_round(b)
	check_eq(b.round_num, 4)
	check_eq(_events(b, "boss_warn").size(), 2, "and warns again before round 5")


func test_pyromancer_burns_the_player() -> void:
	var b := _battle("pyromancer", [["levy", 40], ["crossbowman", 10]])
	var before := 0
	for st in b.living(0):
		before += st.total_hp()
	_pass_round(b)
	var after := 0
	for st in b.living(0):
		after += st.total_hp()
	check_eq(_events(b, "boss_ability").size(), 1)
	check(after < before, "a free fireball on the player's troops (%d -> %d)" % [before, after])
	check_eq(b.mana[1], 0, "it costs no mana")


func test_beastmaster_calls_wolves() -> void:
	var b := _battle("beastmaster")
	var n := b.stacks.size()
	_pass_round(b)
	check(b.stacks.size() > n, "a pack joins")
	check(b.stacks[-1].summoned and b.stacks[-1].side == 1)


func test_enrage_below_half_health() -> void:
	var b := _battle("tyrant", [["levy", 20]], [["bog_imp", 10]], 400)
	var atk := b.boss.get_attack()
	var spd := b.boss.get_speed()
	b.boss.take_damage(201)
	b._check_winner()
	check(b.boss.enraged)
	check_eq(_events(b, "boss_enrage").size(), 1)
	var e: Dictionary = Warlords.data()["enrage"]
	check_eq(b.boss.get_attack(), atk + int(e["attack"]))
	check_eq(b.boss.get_speed(), spd + int(e["speed"]))
	b._check_winner()
	check_eq(_events(b, "boss_enrage").size(), 1, "once")


func test_the_warlord_holds_the_back_line_early() -> void:
	var b := _battle("tyrant", [["levy", 20]], [["bog_imp", 10]])
	var guard := 0
	while b.current != b.boss and guard < 20:
		b.perform({"type": Battle.Act.DEFEND, "dest": b.current.pos})
		guard += 1
	check(b.current == b.boss)
	var a := BattleAI.choose_action(b)
	check(a["type"] != Battle.Act.MOVE, "doesn't walk out in round 1")


func test_each_run_has_a_named_warlord() -> void:
	var names := {}
	var archs := {}
	for seed_value in range(1, 13):
		var run := RunState.create(seed_value)
		var w := run.warlord()
		check(Warlords.archetype(w.get("archetype", "")).size() > 0, "seed %d: an archetype" % seed_value)
		check(str(w.get("name", "")) != "")
		check(int(w["hp"]) >= 100 and int(w["value"]) > 0)
		archs[w["archetype"]] = true
		names[w["name"]] = true
		var again := RunState.create(seed_value)
		check_eq(again.warlord()["name"], w["name"], "seeded")
	check(archs.size() >= 3, "the archetypes vary over seeds: %s" % [archs.keys()])


func test_assaulting_the_fortress_puts_the_warlord_behind_walls() -> void:
	var run := RunState.create(5)
	var f: MapObject = run.map.objects[run.fortress_id]
	run._start_encounter("fortress", f)
	var req := run._battle_request()
	check_eq(req["terrain"], "fortress")
	check(req["heroes"][1]["boss"]["walls"], "walls on")
	check(not f.data["hero"]["boss"].has("walls"), "the map's data is untouched")
	var b := Battle.new()
	b.setup(req["armies"], req["heroes"], req["seed"])
	check(b.boss != null)
	check_eq(b.obstacles.size(), Battle.FORTRESS_WALLS.size())


func test_no_warlord_units_as_map_monsters() -> void:
	for seed_value in range(1, 6):
		var run := RunState.create(seed_value)
		for o in run.map.objects_of_kind("monster"):
			check(UnitDB.get_type(o.data["unit"]).faction != "warlord")


func test_describe_mentions_the_ability() -> void:
	var txt := Warlords.describe(_boss("pyromancer"))
	check(txt.contains("Test Lord") and txt.contains("Firestorm"), txt)


func test_the_intro_names_the_warlord_and_the_way() -> void:
	var run := RunState.create(4)
	var txt := MapScreen.intro_text(run)
	check(txt.contains(run.warlord()["name"]), txt)
	var f: MapObject = run.map.objects[run.fortress_id]
	check(txt.contains(" to the " + AdventureMap.direction_word(run.hero.pos, f.pos) + ";"), txt)
	check_eq(AdventureMap.direction_word(Vector2i(5, 5), Vector2i(5, 1)), "north")
	check_eq(AdventureMap.direction_word(Vector2i(5, 5), Vector2i(1, 9)), "south-west")


## Raise the Fallen: boss-sized (a fifth of the army's HP), and a wiped-out stack stands up again.
func test_necromancer_raises_a_wiped_out_stack() -> void:
	var b := _battle("necromancer", [["levy", 20]], [["bog_imp", 10], ["marsh_wyrm", 6]])
	var wyrm: BattleStack = null
	for st in b.stacks:
		if st.type.id == "marsh_wyrm":
			wyrm = st
	wyrm.take_damage(wyrm.total_hp())
	check(not wyrm.is_alive(), "wiped out")
	var army_hp := 10 * UnitDB.get_type("bog_imp").hp + 6 * UnitDB.get_type("marsh_wyrm").hp
	b._boss_use("raise_fallen")
	check(wyrm.is_alive(), "the wyrms rise")
	var want := mini(wyrm.initial_count * wyrm.type.hp, roundi(army_hp * 0.2))
	check_eq(wyrm.total_hp(), want, "a fifth of the army's health")
	var ev: Dictionary = b.events[-1]
	check(ev["type"] == "heal" and ev.get("risen", false), "the screen is told it rose")


func test_raise_heals_the_most_valuable_loss_and_skips_taken_hexes() -> void:
	var b := _battle("necromancer", [["levy", 20]], [["bog_imp", 10], ["rot_hydra", 4]])
	var imp: BattleStack = null
	var hydra: BattleStack = null
	for st in b.stacks:
		if st.type.id == "bog_imp":
			imp = st
		elif st.type.id == "rot_hydra":
			hydra = st
	imp.take_damage(imp.total_hp())  # imps wiped out, but someone stands on their hex
	b.living(0)[0].pos = imp.pos
	hydra.take_damage(70)  # one hydra lost: worth more than all the imps
	b._boss_use("raise_fallen")
	check_eq(hydra.count, 4, "the hydra is back")
	check(not imp.is_alive(), "the imps' hex is taken: they stay down")


func test_raise_falls_back_to_skeletons() -> void:
	var b := _battle("necromancer", [["levy", 20], ["crossbowman", 5]], [["bog_imp", 10]])
	var xb: BattleStack = b.living(0)[1]
	xb.take_damage(xb.total_hp())  # only the player has fallen
	var n := b.stacks.size()
	b._boss_use("raise_fallen")
	check(b.stacks.size() > n and b.stacks[-1].type.id == "skeleton" and b.stacks[-1].side == 1, "skeletons rise for the Warlord")
