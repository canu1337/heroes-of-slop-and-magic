class_name Audio
extends Node
## Sound effects and music. Screens never play files directly: they call Audio.play("melee") /
## Audio.music("battle"); data/audio.json maps ids to files, volume (dB) and pitch jitter.
## Sound files come from tools/audio/prepare_sfx.py (CC0 packs, see assets/audio/LICENSES.md).
##
## Buses "Music" and "SFX" (children of Master) are created in code. One instance lives on the root
## (ensure()); every Button in the tree clicks when pressed (set meta "silent" to opt out).

const DATA_PATH := "res://data/audio.json"
const POOL := 12            # simultaneous sound effects
const REPEAT_GAP := 0.04    # s: the same id again within this is dropped (ten deaths in one frame)
const FADE := 1.2           # s: music crossfade

static var _inst: Audio
static var _data: Dictionary = {}
static var _streams := {}  # path -> AudioStream
static var log_plays := "--audio-log" in OS.get_cmdline_user_args()  # dev: print each sound (no ears here)

var _players: Array[AudioStreamPlayer] = []
var _next := 0
var _last := {}  # id -> ticks msec
var _music: Array[AudioStreamPlayer] = []  # two, crossfading
var _music_id := ""
var _fades := {}  # music player -> its running fade Tween (a new switch kills it: a stale fade-out would stop the new track)
var _rng := RandomNumberGenerator.new()
var _silent := false  # muted runs (tests, screenshots) don't even start playbacks


static func ensure() -> Audio:
	if _inst == null or not is_instance_valid(_inst):
		_inst = Audio.new()
		_inst.name = "Audio"
		var root := (Engine.get_main_loop() as SceneTree).root
		root.add_child.call_deferred(_inst)
	return _inst


static func data() -> Dictionary:
	if _data.is_empty():
		var f := FileAccess.open(DATA_PATH, FileAccess.READ)
		_data = JSON.parse_string(f.get_as_text()) if f != null else {"sfx": {}, "music": {}}
	return _data


static func has_sound(id: String) -> bool:
	return data()["sfx"].has(id)


## Plays a sound effect by id (unknown ids warn once and stay silent).
static func play(id: String) -> void:
	ensure()._play(id)


## Switches the music ("" stops it). The same track again keeps playing.
## "<base>_<voice>" (e.g. hit_slime) if there is such a sound, else `base`. Returns the id played.
static func play_voiced(base: String, voice: String) -> String:
	var id := base + "_" + voice
	if voice == "" or not has_sound(id):
		id = base
	play(id)
	return id


## A music track's files: "files" (one is picked at random each time the track starts) or "file".
static func music_files(def: Dictionary) -> Array:
	if def.has("files"):
		return def["files"]
	return [def["file"]] if def.has("file") else []


static func music(track: String) -> void:
	ensure()._switch_music(track)


## Quits the game after silencing everything: playbacks still running at exit are reported as leaks.
static func quit(tree: SceneTree) -> void:
	if _inst != null and is_instance_valid(_inst):
		for p in _inst._players + _inst._music:
			p.stop()
			p.stream = null
		_streams.clear()
		await tree.process_frame
		await tree.process_frame
	tree.quit()


static func current_music() -> String:
	return _inst._music_id if _inst != null and is_instance_valid(_inst) else ""


## Bus volume, 0..1 (settings).
static func set_volume(bus: String, linear: float) -> void:
	_ensure_buses()
	var i := AudioServer.get_bus_index(bus)
	AudioServer.set_bus_volume_db(i, linear_to_db(maxf(linear, 0.0001)))
	AudioServer.set_bus_mute(i, linear <= 0.001)


static func _ensure_buses() -> void:
	for b in ["Music", "SFX"]:
		if AudioServer.get_bus_index(b) == -1:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, b)
			AudioServer.set_bus_send(i, "Master")


static func _stream(path: String) -> AudioStream:
	if not _streams.has(path):
		_streams[path] = load(path) if ResourceLoader.exists(path) else null
	return _streams[path]


## Tests, bots and dev screenshot runs stay silent: --mute, --screenshot, or no display (headless).
static func should_mute() -> bool:
	if DisplayServer.get_name() == "headless":
		return true
	for a in OS.get_cmdline_user_args():
		if a == "--mute" or a.begins_with("--screenshot"):
			return true
	return false


func _ready() -> void:
	_ensure_buses()
	_silent = should_mute()
	if _silent:
		AudioServer.set_bus_mute(0, true)
	_rng.randomize()
	for i in POOL:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_players.append(p)
	for i in 2:
		var m := AudioStreamPlayer.new()
		m.bus = "Music"
		m.volume_db = -80.0
		add_child(m)
		_music.append(m)
	if _music_id != "":  # music() was called before we entered the tree
		var t := _music_id
		_music_id = ""
		_switch_music(t)
	get_tree().node_added.connect(_on_node_added)


func _exit_tree() -> void:
	_streams.clear()  # the static cache would keep streams alive past exit
	for p in _players + _music:
		p.stop()
		p.stream = null


func _on_node_added(n: Node) -> void:
	if n is BaseButton and not n.has_meta("silent"):
		(n as BaseButton).pressed.connect(func() -> void: Audio.play("ui_click"))


func _play(id: String) -> void:
	if not is_inside_tree():  # quitting: dialogs freed after us still try to play their close sound
		return
	var def: Dictionary = data()["sfx"].get(id, {})
	if def.is_empty():
		if not _last.has("?" + id):
			_last["?" + id] = 0
			push_warning("Audio: no sound '%s' in %s" % [id, DATA_PATH])
		return
	var now := Time.get_ticks_msec()
	if now - int(_last.get(id, -100000)) < REPEAT_GAP * 1000.0:
		return
	_last[id] = now
	if log_plays:
		print("AUDIO ", id)
	if _players.is_empty() or _silent:
		return
	var files: Array = def["files"]
	var s := _stream(str(files[_rng.randi() % files.size()]))
	if s == null:
		return
	# A free player, else the one that started longest ago.
	var p: AudioStreamPlayer = null
	for i in POOL:
		var c := _players[(_next + i) % POOL]
		if not c.playing:
			p = c
			break
	if p == null:
		p = _players[_next % POOL]
	_next = (_players.find(p) + 1) % POOL
	p.stream = s
	p.volume_db = float(def.get("volume_db", 0.0))
	var j := float(def.get("pitch_jitter", 0.0))
	p.pitch_scale = 1.0 + _rng.randf_range(-j, j)
	p.play()


func _switch_music(track: String) -> void:
	if track == _music_id:
		return
	_music_id = track
	if _music.is_empty():
		return  # not in the tree yet: _ready starts it
	if log_plays:
		print("AUDIO music ", track)
	if _silent:
		return
	var old := _music[0]
	var new := _music[1]
	_music.reverse()
	for m in _music:
		if _fades.has(m) and (_fades[m] as Tween).is_valid():
			(_fades[m] as Tween).kill()
		_fades.erase(m)
	if old.playing:
		var tw := create_tween()
		tw.tween_property(old, "volume_db", -80.0, FADE)
		tw.tween_callback(old.stop)
		_fades[old] = tw
	var def: Dictionary = data()["music"].get(track, {})
	if def.is_empty():
		return
	var files := music_files(def)
	if files.is_empty():
		return
	var s := _stream(str(files[_rng.randi() % files.size()]))
	if s == null:
		return
	if "loop" in s:
		s.set("loop", true)
	new.stream = s
	new.volume_db = -80.0
	new.play()
	_fades[new] = create_tween()
	_fades[new].tween_property(new, "volume_db", float(def.get("volume_db", -6.0)), FADE)
