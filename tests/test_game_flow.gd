extends "res://tests/framework/test_case.gd"
## Hub -> run -> banked Renown (saved to disk) -> hub, through the Game scene.

const TMP := "user://test_flow_profile.json"
const SAVE := "user://test_flow_run.save"


func _game() -> Game:
	var g: Game = load("res://scenes/game.tscn").instantiate()
	g._args = {"profile": TMP, "save": SAVE}  # never touch the real profile / save
	(Engine.get_main_loop() as SceneTree).root.add_child(g)
	return g


func _clean() -> void:
	for f in [TMP, SAVE]:
		if FileAccess.file_exists(f):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(f))


func _click_control(c: Control) -> void:
	var pos := c.get_global_transform_with_canvas() * (c.size * 0.5)
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = pos
		ev.global_position = pos
		c.get_viewport().push_input(ev, true)


func test_hub_run_hub() -> void:
	_clean()
	var tree := Engine.get_main_loop() as SceneTree
	var g := _game()
	await tree.process_frame
	await tree.process_frame
	check(g.menu.visible and not g.hub.visible and not g.map_screen.visible, "starts on the main menu")
	check_eq(g.menu.btn_play.text, "Play", "no saved run: Play")
	var ver: Label = g.menu.find_child("Version", true, false)
	check(ver != null and ver.text == "v" + str(ProjectSettings.get_setting("application/config/version")), "menu shows the version")
	_click_control(g.menu.btn_play)
	await tree.process_frame
	await tree.process_frame
	check(g.hub.visible and not g.menu.visible, "Play opens the War Council")
	_click_control(g.hub._btn_begin)
	check(g.run != null and g.map_screen.visible and not g.hub.visible, "Begin run starts a run")
	if g.run == null:
		g.free()
		return
	g.run.stats["kills_value"] = 20000
	g.run.over = true
	g.run.won = true
	await tree.process_frame
	check(g.run.recorded, "banked as soon as the run ends")
	var saved := Profile.load_from(TMP)
	check_eq(saved.renown, g.run.renown(), "saved to disk")
	check_eq(saved.runs, 1)
	check_eq(saved.heat_unlocked, 1)
	g.map_screen.run_closed.emit()
	check(g.hub.visible and not g.map_screen.visible, "back to the hub")
	check_eq(g.hub._renown_label.text, "Renown: %d" % saved.renown)
	check(not FileAccess.file_exists(SAVE), "run save deleted once banked")
	g.free()
	_clean()


func test_quit_and_resume() -> void:
	_clean()
	var tree := Engine.get_main_loop() as SceneTree
	var g := _game()
	await tree.process_frame
	g.new_run("bastion", 0)
	g.run.end_day()
	g.run.end_day()
	var pos := g.run.hero.pos
	var id := g.run.run_id
	await tree.process_frame
	check(FileAccess.file_exists(SAVE), "autosaved")
	g.free()
	var g2 := _game()
	await tree.process_frame
	check(g2.menu.visible and g2.run == null, "launch shows the main menu")
	check_eq(g2.menu.btn_play.text, "Continue", "with a saved run: Continue")
	g2.menu.btn_play.pressed.emit()
	check(g2.run != null and g2.map_screen.visible, "Continue resumes the run")
	if g2.run != null:
		check_eq(g2.run.day, 3)
		check_eq(g2.run.hero.pos, pos)
		check_eq(g2.run.run_id, id)
		# Abandon from the pause menu path: counts as a defeat and is banked.
		g2.run.abandon()
		await tree.process_frame
		check(g2.profile.runs == 1 and not FileAccess.file_exists(SAVE), "abandon banks and clears the save")
	g2.free()
	var g3 := _game()
	await tree.process_frame
	check(g3.menu.visible and g3.menu.btn_play.text == "Play", "no save: Play")
	check_eq(g3.profile.runs, 1, "not banked twice")
	g3.free()
	_clean()


func test_low_cpu_on_map_off_in_battle() -> void:
	_clean()
	var tree := Engine.get_main_loop() as SceneTree
	var g := _game()
	await tree.process_frame
	check(OS.low_processor_usage_mode, "hub / map: frames only when something changes")
	g._on_battle_requested({})  # empty request: a random dev battle
	await tree.process_frame
	check(not OS.low_processor_usage_mode, "battles animate constantly: normal frame pacing")
	g.free()
	check(not OS.low_processor_usage_mode, "a freed Game leaves the engine as it found it")
	_clean()


func test_menu_round_trip() -> void:
	_clean()
	var tree := Engine.get_main_loop() as SceneTree
	var g := _game()
	await tree.process_frame
	g.menu.btn_play.pressed.emit()
	g.hub.back.emit()
	check(g.menu.visible and not g.hub.visible, "War Council: back to the menu")
	g.menu.btn_play.pressed.emit()
	g.new_run("bastion", 0)
	g.run.end_day()
	var id := g.run.run_id
	g.map_screen.quit_requested.emit()  # pause menu: Save and exit to menu
	check(g.menu.visible and not g.map_screen.visible, "run saved, back on the menu")
	check(FileAccess.file_exists(SAVE), "saved")
	check_eq(g.menu.btn_play.text, "Continue")
	g.menu.btn_play.pressed.emit()
	check(g.run != null and g.run.run_id == id and g.run.day == 2, "Continue picks the same run up")
	g.menu.btn_settings.pressed.emit()
	check_eq(g.menu.find_children("*", "SettingsDialog", true, false).size(), 1, "Settings from the menu")
	g.free()
	_clean()



func test_test_saves_never_archive_into_the_real_runs_folder() -> void:
	var g := Game.new()
	g._save_path = SAVE
	check(g._archive_dir() != RunSave.ARCHIVE_DIR, "a test save archives beside itself: " + g._archive_dir())
	g._save_path = RunSave.DEFAULT_PATH
	check_eq(g._archive_dir(), RunSave.ARCHIVE_DIR, "the real save keeps user://runs")
	g.free()
	_remove_test_archive()


## The archive folder the flow tests' finished runs land in.
static func _remove_test_archive() -> void:
	var dir := SAVE.get_basename() + "_runs"
	if DirAccess.dir_exists_absolute(dir):
		for f in DirAccess.get_files_at(dir):
			DirAccess.remove_absolute(dir.path_join(f))
		DirAccess.remove_absolute(dir)
