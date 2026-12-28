extends "res://tests/framework/test_case.gd"
## Every sound the code asks for exists in data/audio.json, and every file there loads.


func _source_ids() -> Dictionary:
	var ids := {}
	# A whole literal id (not "hit_" + voice), or the base of a voiced sound (play_voiced("hit", ...)).
	var re := RegEx.create_from_string("Audio\\.play(?:_voiced)?\\(\"([a-z_]+)\"[,)]")
	var re2 := RegEx.create_from_string("return \"([a-z_]+)\"")
	var stack := ["res://src"]
	while not stack.is_empty():
		var dir: String = stack.pop_back()
		for d in DirAccess.get_directories_at(dir):
			stack.append(dir.path_join(d))
		for f in DirAccess.get_files_at(dir):
			if not f.ends_with(".gd"):
				continue
			var text := FileAccess.get_file_as_string(dir.path_join(f))
			for m in re.search_all(text):
				ids[m.get_string(1)] = f
			if f == "map_screen.gd":  # event_sound() returns ids
				var start := text.find("func event_sound")
				var body := text.substr(start, text.find("\nfunc ", start + 10) - start)
				for m in re2.search_all(body):
					ids[m.get_string(1)] = f
			# Ternaries: Audio.play("a" if x else "b")
			for m in RegEx.create_from_string("Audio\\.play\\(\"[a-z_]+\" if [^)]* else \"([a-z_]+)\"").search_all(text):
				ids[m.get_string(1)] = f
	return ids


func test_every_sound_used_is_defined() -> void:
	var ids := _source_ids()
	check(ids.size() > 25, "found the sounds the code plays (%d)" % ids.size())
	for id in ids:
		check(Audio.has_sound(id), "sound '%s' (used in %s) is in data/audio.json" % [id, ids[id]])


func test_every_audio_file_loads() -> void:
	var d := Audio.data()
	for id in d["sfx"]:
		check(not (d["sfx"][id]["files"] as Array).is_empty(), id + " has files")
		for f in d["sfx"][id]["files"]:
			check(load(f) is AudioStream, "loads " + str(f))
	for t in ["hub", "map", "battle"]:
		check(d["music"].has(t), "music for " + t)
		var files := Audio.music_files(d["music"][t])
		check(not files.is_empty(), "music has files: " + t)
		for f in files:
			check(load(f) is AudioStream, "music loads: " + f)


func test_play_and_music_switch_without_errors() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	Audio.ensure()
	await tree.process_frame
	Audio.play("melee")
	Audio.play("melee")  # within REPEAT_GAP: dropped, not an error
	Audio.music("map")
	check_eq(Audio.current_music(), "map")
	Audio.music("battle")
	check_eq(Audio.current_music(), "battle")
	Audio.music("")
	await tree.create_timer(Audio.FADE + 0.3).timeout  # let the fades finish (no streams held at exit)
	check(AudioServer.get_bus_index("SFX") >= 0 and AudioServer.get_bus_index("Music") >= 0, "buses exist")


## Switching again before a crossfade ends (a very short battle): exactly one track plays afterwards.
## (A stale fade-out used to stop the new track: silence until the next switch.)
func test_quick_music_switches_leave_one_track() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var a := Audio.ensure()
	await tree.process_frame
	var was := a._silent
	a._silent = false  # really start the players (the test run's audio driver is a dummy)
	for track in ["map", "battle", "map", "battle", "map"]:
		Audio.music(track)
		await tree.create_timer(0.25).timeout
	await tree.create_timer(Audio.FADE + 0.3).timeout
	var playing := 0
	for m in a._music:
		if m.playing:
			playing += 1
			check(m.volume_db > -20.0, "the one left is audible")
	check_eq(playing, 1, "one music track")
	Audio.music("")
	await tree.create_timer(Audio.FADE + 0.3).timeout
	for m in a._music:
		m.stop()
		m.stream = null
	a._silent = was


func test_creature_voices() -> void:
	var voices := ["human", "goblin", "beast", "brute", "slime", "fire", "stone"]
	for id in UnitDB.all_ids():
		var v := UnitDB.get_type(id).voice
		check(v in voices, "%s has a known voice (%s)" % [id, v])
	Audio.ensure()
	check_eq(Audio.play_voiced("hit", "nonexistent"), "hit", "no voiced sound: the plain one")
	check_eq(Audio.play_voiced("death", ""), "death")
	for v in voices:
		var id := Audio.play_voiced("hit", v)
		check(id == "hit" or id == "hit_" + v, "voiced or plain")
