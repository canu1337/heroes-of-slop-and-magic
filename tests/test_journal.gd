extends "res://tests/framework/test_case.gd"
## Run journal: every action is recorded, and replaying it rebuilds the run exactly.


## Plays like the UI would: manual battles (request -> AI battle -> resolve), quick combat,
## choices, building, recruiting, market, army moves, ending days.
func _play(run: RunState, steps: int, manual_only := false) -> void:
	var fort: Vector2i = run.map.objects[run.fortress_id].pos
	for i in steps:
		if run.over:
			return
		if not run.choices.is_empty():
			run.choose(i % 2)
		elif not run.pending.is_empty():
			if i % 2 == 0 and not manual_only:
				run.quick_combat()
			else:
				var req := run.pending_battle_request()
				var b := Battle.new()
				b.setup(req["armies"], req["heroes"], req["seed"])
				while not b.is_over():
					b.perform(BattleAI.choose_action(b))
				run.resolve_battle(RunState.battle_result(b))
		elif i % 7 == 3:
			run.build(["town_hall", "market", "smithy", "mage_guild"][i % 4])
			run.market_sell("wood", 1)
			run.shop_train("attack")
			for id in run.shop_spells():
				run.shop_buy_spell(id)
			for id in run.shop_artifacts():
				run.shop_buy_artifact(id)
			run.army_move(0, 4)
			run.army_move(4, 0)
		elif run.move_hero(fort) == 0:
			for u in run.town().data["pool"]:
				run.recruit(run.town_id, u, run.max_recruitable(run.town_id, u))
			run.end_day()


func test_replay_rebuilds_the_run() -> void:
	var run := RunState.create(13, "bastion", Meta.mods_for({"heirloom": 1}, 1))
	_play(run, 120)
	check(run.journal.size() > 30, "journal has entries: %d" % run.journal.size())
	var ops := {}
	for e in run.journal:
		ops[e[0]] = true
	for op in ["move_hero", "end_day", "build"]:
		check(ops.has(op), "journals " + op)
	var back := RunReplay.replay(run)
	check_eq(RunReplay.snapshot(back), RunReplay.snapshot(run), "replay matches")
	check_eq(back.journal.size(), run.journal.size(), "replay journals the same actions")


func test_journal_survives_save_and_battles_replay() -> void:
	var run := RunState.create(4)
	_play(run, 80, true)
	var back := RunSave.from_dict(RunSave.to_dict(run))
	check_eq(back.journal.size(), run.journal.size())
	# Find a manual battle and replay it from its request and actions.
	var steps := []
	RunReplay.replay(back, -1, func(i: int, e: Array, r: RunState) -> void:
		if e[0] == "pending_battle_request":
			steps.append(i))
	for i in steps:
		var before := RunReplay.replay(back, i)
		var req := before._battle_request()  # same request the UI got (rng not advanced yet)
		var res_entry: Array = back.journal[i + 1]
		if res_entry[0] != "resolve_battle":
			continue
		var result: Dictionary = res_entry[1][0]
		var b := RunReplay.replay_battle(req, result["actions"])
		check(b.is_over(), "replayed battle finishes")
		check_eq(b.winner, result["winner"], "same winner")
		check_eq(b.losses_value(0), result["losses_value"][0], "same losses")
		return
	check(false, "the run had a manual battle")


func test_no_double_journal_from_internal_calls() -> void:
	var run := RunState.create(5)
	var f: MapObject = run.map.objects[run.fortress_id]
	run._start_encounter("fortress", f)
	run.quick_combat()
	check_eq(run.journal.map(func(e): return e[0]), ["quick_combat"], "quick combat is one entry")
