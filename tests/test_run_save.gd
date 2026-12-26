extends "res://tests/framework/test_case.gd"
## Mid-run save: a restored run is identical and keeps playing identically.

const TMP := "user://test_run.save"


func _advance(run: RunState, steps: int) -> void:
	# Deterministic play: walk towards the fortress, fight what comes, end days.
	for i in steps:
		if run.over:
			return
		if not run.pending.is_empty():
			run.quick_combat()
		elif run.move_hero(run.map.objects[run.fortress_id].pos) == 0:
			run.end_day()


func _snapshot(run: RunState) -> String:
	var d := RunSave.to_dict(run)
	d.erase("play_seconds")
	return var_to_str(d)


func test_round_trip_and_continue() -> void:
	var run := RunState.create(21, "bastion", Meta.mods_for({"foundations": 1}, 2))
	run.build("dwelling_3")
	_advance(run, 25)
	run.play_seconds = 321.5
	check(RunSave.save(run, TMP))
	var back := RunSave.load_run(TMP)
	check(back != null, "loads")
	if back == null:
		return
	check_eq(_snapshot(back), _snapshot(run), "identical after load")
	check_eq(back.play_seconds, 321.5)
	check_eq(back.mods["heat"], 2)
	check_eq(back.map.guard_of(Vector2i(0, 0)), run.map.guard_of(Vector2i(0, 0)))
	_advance(run, 40)
	_advance(back, 40)
	check_eq(_snapshot(back), _snapshot(run), "plays on identically (rng state restored)")
	RunSave.delete(TMP)
	check(not FileAccess.file_exists(TMP))


func test_pending_encounter_survives() -> void:
	var run := RunState.create(4)
	var guard := 0
	while run.pending.is_empty() and not run.over and guard < 200:
		guard += 1
		if run.move_hero(run.map.objects[run.fortress_id].pos) == 0:
			run.end_day()
	check(not run.pending.is_empty(), "reached an encounter")
	RunSave.save(run, TMP)
	var back := RunSave.load_run(TMP)
	check_eq(back.pending, run.pending)
	check(not back.can_act(), "still has to fight")
	var a := run.quick_combat()
	var b := back.quick_combat()
	check_eq(a["winner"], b["winner"])
	check_eq(a["survivors"], b["survivors"], "same battle seed after load")
	RunSave.delete(TMP)


func test_missing_or_bad_save() -> void:
	RunSave.delete(TMP)
	check(RunSave.load_run(TMP) == null)
	var f := FileAccess.open(TMP, FileAccess.WRITE)
	f.store_string("garbage {")
	f.close()
	check(RunSave.load_run(TMP) == null, "unreadable save is ignored")
	RunSave.delete(TMP)


func test_runs_remember_their_build() -> void:
	var run := RunState.create(5)
	check(run.game_version != "" and run.game_version == str(ProjectSettings.get_setting("application/config/version")),
		"a new run records the build (project.godot config/version)")
	var back := RunSave.from_dict(str_to_var(var_to_str(RunSave.to_dict(run))))
	check_eq(back.game_version, run.game_version, "kept in the save")
	var old := RunSave.to_dict(run)
	old.erase("game_version")
	check_eq(RunSave.from_dict(old).game_version, "", "saves from before 0.1.0: unknown, still load")
