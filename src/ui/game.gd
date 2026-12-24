class_name Game
extends Control
## Root of a play session: owns the Profile and the RunState; shows the hub (War Council)
## between runs, the map during a run, and swaps in the battle screen.
## A finished run is banked into the profile (and saved) as soon as it ends.
##
## Dev args (after `--`): --seed=N (skips the hub; nothing is saved unless --profile is given),
## --profile=PATH (profile file, default user://profile.json), --hub (start on the hub even with --seed),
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
var map_screen: MapScreen
var battle_screen: BattleScreen
var _args: Dictionary = {}


func _ready() -> void:
	InputSetup.ensure()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		_args[kv[0]] = kv[1] if kv.size() > 1 else "true"
	var dev := _args.has("seed")
	profile = Profile.load_from(_args.get("profile", "" if dev else Profile.DEFAULT_PATH))
	map_screen = MapScreen.new()
	map_screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	map_screen.battle_requested.connect(_on_battle_requested)
	map_screen.run_closed.connect(show_hub)
	map_screen.visible = false
	add_child(map_screen)
	hub = HubScreen.new()
	hub.start_run.connect(new_run)
	add_child(hub)
	if dev and not _args.has("hub"):
		new_run(_args.get("faction", "bastion"), int(_args.get("heat", "0")))
	else:
		show_hub()
	if _args.has("script") or _args.has("screenshot"):
		_run_script.call_deferred()


func _process(delta: float) -> void:
	if run != null:
		run.add_play_time(delta)
		if run.over and not run.recorded:
			profile.record_run(run)


func show_hub() -> void:
	if run != null and run.over:
		profile.record_run(run)
	map_screen.visible = false
	hub.visible = true
	hub.setup(profile)


func new_run(faction := "bastion", heat := 0) -> void:
	var seed_value := int(_args["seed"]) if _args.has("seed") else randi()
	run = RunState.create(seed_value, faction, profile.run_mods(heat))
	hub.visible = false
	map_screen.visible = true
	map_screen.start(run)


func _on_battle_requested(req: Dictionary) -> void:
	BattleScreen.request = req
	battle_screen = BATTLE_SCENE.instantiate()
	battle_screen.finished.connect(_on_battle_finished)
	map_screen.visible = false
	add_child(battle_screen)


func _on_battle_finished(result: Dictionary) -> void:
	battle_screen.queue_free()
	battle_screen = null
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
		await get_tree().create_timer(0.25).timeout
	if _args.has("screenshot"):
		await get_tree().create_timer(float(_args.get("shot-after", "0.5"))).timeout
		await _shot(_args["screenshot"])
		get_tree().quit()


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
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("Screenshot saved: ", path)
