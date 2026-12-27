extends "res://tests/framework/test_case.gd"
## Settings: saved per machine, applied at once, used as the battle speed default.

const TMP := "user://test_settings.json"


func _clean() -> void:
	for f in [TMP, TMP + ".tmp"]:
		if FileAccess.file_exists(f):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(f))


func test_round_trip_and_bad_files() -> void:
	_clean()
	var s := Settings.load_from(TMP)
	check_eq(s.music, 0.7, "defaults when there is no file")
	s.music = 0.25
	s.sfx = 0.0
	s.fullscreen = true
	s.battle_speed = 2
	check(s.save(), "saved")
	var r := Settings.load_from(TMP)
	check_eq(r.to_dict(), s.to_dict(), "loads what was saved")
	var f := FileAccess.open(TMP, FileAccess.WRITE)
	f.store_string("{\"music\": 7, \"battle_speed\": 99}")
	f.close()
	r = Settings.load_from(TMP)
	check_eq(r.music, 1.0, "clamped")
	check_eq(r.battle_speed, 3, "clamped")
	f = FileAccess.open(TMP, FileAccess.WRITE)
	f.store_string("not json")
	f.close()
	check_eq(Settings.load_from(TMP).sfx, 0.8, "unreadable file: defaults")
	var dev := Settings.load_from("")
	dev.music = 0.1
	check(dev.save(), "path '' saves nothing, successfully")
	_clean()


func test_dialog_applies_and_saves_on_close() -> void:
	_clean()
	var tree := Engine.get_main_loop() as SceneTree
	var s := Settings.load_from(TMP)
	var d := SettingsDialog.open(tree.root, s)
	await tree.process_frame
	d.music_slider.value = 0.5
	check_eq(s.music, 0.5)
	check(absf(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Music")) - linear_to_db(0.5)) < 0.01,
		"music bus follows the slider")
	d.sfx_slider.value = 0.0
	check(AudioServer.is_bus_mute(AudioServer.get_bus_index("SFX")), "0% mutes the bus")
	d.speed_buttons[3].pressed.emit()
	check_eq(s.battle_speed, 3)
	check_eq(str(d.speed_buttons[3].theme_type_variation), "NavyButton", "the choice is highlighted")
	check(not FileAccess.file_exists(TMP), "not written before closing")
	var esc := InputEventAction.new()
	esc.action = "ui_cancel"
	esc.pressed = true
	tree.root.push_input(esc)
	await tree.process_frame
	check(not is_instance_valid(d) or d.is_queued_for_deletion(), "Esc closes it")
	check_eq(Settings.load_from(TMP).battle_speed, 3, "saved on close")
	Settings.new().apply(null)  # back to default volumes for the other tests
	_clean()


func test_battles_start_at_the_saved_speed() -> void:
	var old := Settings.current
	Settings.current = Settings.new()
	Settings.current.battle_speed = 2
	BattleScreen.request = {
		"armies": [[{"unit": "halberdier", "count": 10}], [{"unit": "levy", "count": 10}]],
		"heroes": [null, null], "seed": 1, "ai_sides": [],
	}
	var scr: BattleScreen = load("res://scenes/battle_screen.tscn").instantiate()
	(Engine.get_main_loop() as SceneTree).root.add_child(scr)
	check_eq(scr.speed_idx, 2, "starts at the saved speed")
	check(scr._btn_speed.text.begins_with("Speed 4x"), "button shows it")
	scr._on_speed()
	check_eq(Settings.current.battle_speed, 3, "changing it in battle becomes the new default")
	scr.free()
	Settings.current = old


func test_hub_button_opens_settings() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var hub := HubScreen.new()
	tree.root.add_child(hub)
	hub.setup(Profile.load_from(""))
	await tree.process_frame
	var b: Button = hub.find_child("SettingsButton", true, false)
	check(b != null, "hub has a Settings button")
	b.pressed.emit()
	check_eq(hub.find_children("*", "SettingsDialog", true, false).size(), 1, "opens the dialog")
	hub.free()


func test_recent_spells_feed_the_quick_casts() -> void:
	var s := Settings.new()
	check_eq(s.quick_spells(["firebolt", "haste", "slow", "bless"]), ["firebolt", "haste", "slow"], "before any cast: book order")
	s.note_spell("bless")
	s.note_spell("haste")
	check_eq(s.recent_spells, ["haste", "bless"], "newest first")
	check_eq(s.quick_spells(["firebolt", "haste", "slow", "bless"]), ["haste", "bless", "firebolt"], "recent first, then the book")
	check_eq(s.quick_spells(["firebolt"]), ["firebolt"], "spells the hero doesn't know are skipped")
	for id in ["a", "b", "c", "d"]:
		s.note_spell(id)
	check_eq(s.recent_spells.size(), Settings.RECENT_SPELLS, "capped")
	var path := ProjectSettings.globalize_path("user://test_settings_recent.json")
	s.path = path
	s.save()
	check_eq(Settings.load_from(path).recent_spells, s.recent_spells, "saved and loaded")
	DirAccess.remove_absolute(path)
