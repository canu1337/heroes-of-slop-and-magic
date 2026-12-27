class_name Game
extends Control
## Root of a play session: owns the Profile and the RunState; shows the hub (War Council)
## between runs, the map during a run, and swaps in the battle screen.
## A finished run is banked into the profile (and saved) as soon as it ends.
##
## The run in progress is autosaved (RunSave) after every change and on quit; launching resumes it.
##
## Dev args (after `--`): --seed=N (skips the hub; nothing is saved unless --profile / --save is given),
## --save=PATH (run save file, default user://run.save),
## --profile=PATH (profile file, default user://profile.json), --hub (start on the hub even with --seed),
## --menu (start on the main menu even with --seed; launches without --seed always do),
## --faction=ID, --heat=N, --screenshot=/abs.png (after the script), and
## --script="step|step|..." where a step is one of:
##   click:x,y        real mouse click on map tile (x, y)
##   key:E            key press (Godot key name)
##   pad:A            gamepad button (A, B, X, Y, START, BACK, UP, DOWN, LEFT, RIGHT)
##   wait:SECONDS     shot:/abs/path.png

const BATTLE_SCENE := preload("res://scenes/battle_screen.tscn")

var profile: Profile
var run: RunState
var hub: HubScreen
var menu: MainMenu
var _saved: RunState  ## a run to resume from the main menu (Continue)
var map_screen: MapScreen
var battle_screen: BattleScreen
var _args: Dictionary = {}
var _save_path := ""
var _saved_events := -1
var _save_timer := 0.0


func _input(event: InputEvent) -> void:
	if InputSetup.repeated_click(event):
		get_viewport().set_input_as_handled()  # before the GUI sees it


func _ready() -> void:
	set_low_cpu(true)
	InputSetup.ensure()
	Audio.ensure()
	UiTheme.apply(get_window())
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		_args[kv[0]] = kv[1] if kv.size() > 1 else "true"
	var dev := _args.has("seed")
	profile = Profile.load_from(_args.get("profile", "" if dev else Profile.DEFAULT_PATH))
	Settings.current = Settings.load_from(_args.get("settings", "" if dev else Settings.DEFAULT_PATH))
	# Browsers allow fullscreen only from a click: on the web the Settings dialog does it.
	Settings.current.apply(null if OS.has_feature("web") else get_window())
	_save_path = _args.get("save", "" if dev else RunSave.DEFAULT_PATH)
	get_tree().set_auto_accept_quit(false)  # save the run first (see _notification)
	map_screen = MapScreen.new()
	map_screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	map_screen.battle_requested.connect(_on_battle_requested)
	map_screen.run_closed.connect(show_hub)
	map_screen.quit_requested.connect(show_menu)
	map_screen.visible = false
	add_child(map_screen)
	hub = HubScreen.new()
	hub.start_run.connect(new_run)
	hub.back.connect(show_menu)
	add_child(hub)
	menu = MainMenu.new()
	menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	menu.play.connect(_on_play)
	menu.quit.connect(quit_game)
	menu.visible = false
	add_child(menu)
	var saved := RunSave.load_run(_save_path)
	if saved != null and (saved.over or profile.already_banked(saved)):
		profile.record_run(saved)
		RunSave.archive(saved, _archive_dir())
		RunSave.delete(_save_path)
		saved = null
	if _args.has("terrain-style"):  # dev: try a terrain surface look on the map
		MapView.dev_terrain_style = _args["terrain-style"]
	if not dev or _args.has("menu"):
		_saved = saved
		show_menu()
	elif saved != null and not _args.has("hub"):
		_begin(saved, true)
	elif dev and not _args.has("hub"):
		new_run(_args.get("faction", "bastion"), int(_args.get("heat", "0")))
		if _args.has("reveal") and run != null:  # dev: lift the fog (screenshots of the whole map)
			run.map.explored.fill(1)
	else:
		show_hub()
	if _args.has("script") or _args.has("screenshot"):
		_run_script.call_deferred()


func _process(delta: float) -> void:
	if run == null:
		return
	run.add_play_time(delta)
	if run.over:
		if not run.recorded:
			profile.record_run(run)
			if _save_path != "":  # dev runs (--seed) never touch user://
				RunSave.archive(run, _archive_dir())
			RunSave.delete(_save_path)
		return
	_save_timer += delta
	# Save on every logic change (events), and now and then for the play-time clock.
	if run.events.size() != _saved_events or _save_timer > 20.0:
		autosave()


## Finished runs are archived in user://runs for the real save only; any other save (tests, --save=)
## gets its own folder beside it ("<save>_runs"): a test save in user:// once filled the real archive.
func _archive_dir() -> String:
	if _save_path == RunSave.DEFAULT_PATH:
		return RunSave.ARCHIVE_DIR
	return _save_path.get_basename() + "_runs"


func autosave() -> void:
	if run == null or run.over or _save_path == "":
		return
	RunSave.save(run, _save_path)
	_saved_events = run.events.size()
	_save_timer = 0.0


func quit_game() -> void:
	autosave()
	Audio.quit(get_tree())


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		quit_game()


## Low-processor mode: the engine renders a frame only when something on screen changed, so the hub
## and the map cost ~nothing while you think. Battles animate all the time (the active stack pulses),
## so there it is off: frames are paced by vsync alone, without the mode's sleep between iterations.
static func set_low_cpu(on: bool) -> void:
	OS.low_processor_usage_mode = on


func _exit_tree() -> void:
	set_low_cpu(false)  # tests create and free Games: don't leave the engine sleeping between frames


## Main menu. A run in progress is saved and kept for Continue.
func show_menu() -> void:
	if run != null:
		if run.over:
			profile.record_run(run)
		else:
			autosave()
			_saved = run
		run = null
	map_screen.visible = false
	hub.visible = false
	menu.visible = true
	menu.setup("" if _saved == null else "day %d, week %d" % [_saved.day, _saved.week()])
	Audio.music("hub")


func _on_play() -> void:
	menu.visible = false
	if _saved != null:
		var r := _saved
		_saved = null
		_begin(r, true)
	else:
		show_hub()


func show_hub() -> void:
	if run != null and run.over:
		profile.record_run(run)
	map_screen.visible = false
	menu.visible = false
	hub.visible = true
	hub.setup(profile)
	Audio.music("hub")


func new_run(faction := "bastion", heat := 0) -> void:
	var seed_value := int(_args["seed"]) if _args.has("seed") else randi()
	_begin(RunState.create(seed_value, faction, profile.run_mods(heat)), false)


func _begin(p_run: RunState, resumed: bool) -> void:
	run = p_run
	_saved_events = -1
	hub.visible = false
	menu.visible = false
	map_screen.visible = true
	map_screen.start(run, resumed)
	Audio.music("map")


func _on_battle_requested(req: Dictionary) -> void:
	BattleScreen.request = req
	battle_screen = BATTLE_SCENE.instantiate()
	battle_screen.finished.connect(_on_battle_finished)
	map_screen.visible = false
	set_low_cpu(false)
	add_child(battle_screen)


func _on_battle_finished(result: Dictionary) -> void:
	battle_screen.queue_free()
	battle_screen = null
	set_low_cpu(true)
	Audio.music("map")
	map_screen.visible = true
	map_screen.battle_finished(result)


# --- Dev scripting -------------------------------------------------------------------

func _run_script() -> void:
	await get_tree().create_timer(0.5).timeout
	var steps: PackedStringArray = _args.get("script", "").split("|", false)
	for step in steps:
		var kv := step.split(":", true, 1)
		var arg: String = kv[1] if kv.size() > 1 else ""
		match kv[0]:
			"click":
				var xy := arg.split(",")
				await _click_tile(Vector2i(int(xy[0]), int(xy[1])))
			"key":
				await _press_key(OS.find_keycode_from_string(arg))
			"pad":
				await _press_pad(arg)
			"wait":
				await get_tree().create_timer(float(arg)).timeout
			"shot":
				await _shot(arg)
			"settings":  # open the settings dialog over whatever is showing
				SettingsDialog.open(self)
			"battle":  # a random dev battle (e.g. to check a web build, which can't open other scenes)
				_on_battle_requested({})
		await get_tree().create_timer(0.25).timeout
	if _args.has("screenshot"):
		await get_tree().create_timer(float(_args.get("shot-after", "0.5"))).timeout
		await _shot(_args["screenshot"])
		Audio.quit(get_tree())


func _click_tile(p: Vector2i) -> void:
	var canvas_pos := map_screen.view.get_global_transform_with_canvas() * MapView.tile_center(p)
	var win := get_viewport().get_screen_transform() * canvas_pos
	var mv := InputEventMouseMotion.new()
	mv.position = win
	mv.global_position = win
	mv.relative = Vector2(4, 4)
	Input.parse_input_event(mv)
	await get_tree().process_frame
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = win
		ev.global_position = win
		Input.parse_input_event(ev)
		await get_tree().process_frame


func _press_key(code: Key) -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = code
		ev.physical_keycode = code
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await get_tree().process_frame


func _press_pad(name: String) -> void:
	var buttons := {"A": JOY_BUTTON_A, "B": JOY_BUTTON_B, "X": JOY_BUTTON_X, "Y": JOY_BUTTON_Y,
		"START": JOY_BUTTON_START, "BACK": JOY_BUTTON_BACK, "UP": JOY_BUTTON_DPAD_UP,
		"DOWN": JOY_BUTTON_DPAD_DOWN, "LEFT": JOY_BUTTON_DPAD_LEFT, "RIGHT": JOY_BUTTON_DPAD_RIGHT}
	for pressed in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.button_index = buttons[name.to_upper()]
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await get_tree().process_frame


func _shot(path: String) -> void:
	# Low-processor mode draws no frame while nothing changes (the hub): force one.
	var low := OS.low_processor_usage_mode
	set_low_cpu(false)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	set_low_cpu(low)
	print("Screenshot saved: ", path)
