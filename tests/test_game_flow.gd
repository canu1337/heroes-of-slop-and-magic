extends "res://tests/framework/test_case.gd"
## Hub -> run -> banked Renown (saved to disk) -> hub, through the Game scene.

const TMP := "user://test_flow_profile.json"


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
	if FileAccess.file_exists(TMP):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP))
	var tree := Engine.get_main_loop() as SceneTree
	var g: Game = load("res://scenes/game.tscn").instantiate()
	g._args = {"profile": TMP}  # never touch the real profile
	tree.root.add_child(g)
	await tree.process_frame
	await tree.process_frame
	check(g.hub.visible and not g.map_screen.visible, "starts on the hub")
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
	g.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP))
