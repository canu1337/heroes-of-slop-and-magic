class_name Settings
extends RefCounted
## Player settings (per machine, apart from the profile): volumes, window mode, battle speed.
## Saved as JSON (default user://settings.json, atomic write). `Settings.current` is the live copy:
## Game loads it at start; dev runs (--seed) and tests use path "" (never written).

const DEFAULT_PATH := "user://settings.json"

static var current := Settings.new()

var path := ""
var music := 0.7        ## 0..1
var sfx := 0.8          ## 0..1
var fullscreen := false
var battle_speed := 0   ## index into BattleScreen.SPEEDS
var map_zoom := 1.0     ## adventure map zoom (MapScreen.ZOOM_MIN..ZOOM_MAX)
var recent_spells: Array = []  ## spell ids the player cast last (newest first): battle hero card quick casts

const RECENT_SPELLS := 3


static func load_from(p_path: String) -> Settings:
	var s := Settings.new()
	s.path = p_path
	if p_path == "" or not FileAccess.file_exists(p_path):
		return s
	var json := JSON.new()  # (JSON.parse_string would log an error for a damaged file)
	var parsed = json.data if json.parse(FileAccess.get_file_as_string(p_path)) == OK else null
	if not parsed is Dictionary:
		push_warning("Settings at %s are unreadable; using defaults." % p_path)
		return s
	var d: Dictionary = parsed
	s.music = clampf(float(d.get("music", s.music)), 0.0, 1.0)
	s.sfx = clampf(float(d.get("sfx", s.sfx)), 0.0, 1.0)
	s.fullscreen = bool(d.get("fullscreen", s.fullscreen))
	s.battle_speed = clampi(int(d.get("battle_speed", s.battle_speed)), 0, 3)
	s.map_zoom = clampf(float(d.get("map_zoom", s.map_zoom)), 0.5, 1.6)
	var rec = d.get("recent_spells", [])
	if rec is Array:
		for id in rec:
			if id is String and s.recent_spells.size() < RECENT_SPELLS:
				s.recent_spells.append(id)
	return s


## The player cast `id`: it moves to the front of recent_spells (saved at once).
func note_spell(id: String) -> void:
	recent_spells.erase(id)
	recent_spells.push_front(id)
	recent_spells.resize(mini(recent_spells.size(), RECENT_SPELLS))
	save()


## Up to RECENT_SPELLS of `known` for the quick-cast buttons: the recently cast ones first, then the rest
## in spellbook order.
func quick_spells(known: Array) -> Array:
	var out := []
	for id in recent_spells + known:
		if known.has(id) and not out.has(id) and out.size() < RECENT_SPELLS:
			out.append(id)
	return out


func to_dict() -> Dictionary:
	return {"music": music, "sfx": sfx, "fullscreen": fullscreen, "battle_speed": battle_speed,
		"recent_spells": recent_spells, "map_zoom": map_zoom}


func save() -> bool:
	if path == "":
		return true
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_error("Can't write settings to %s" % tmp)
		return false
	f.store_string(JSON.stringify(to_dict(), "  "))
	f.close()
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(path)) == OK


## Applies volumes and the window mode (window may be null in tests).
func apply(win: Window) -> void:
	Audio.set_volume("Music", music)
	Audio.set_volume("SFX", sfx)
	if win != null and DisplayServer.get_name() != "headless":
		var want := Window.MODE_FULLSCREEN if fullscreen else Window.MODE_WINDOWED
		if (win.mode == Window.MODE_FULLSCREEN or win.mode == Window.MODE_EXCLUSIVE_FULLSCREEN) != fullscreen:
			win.mode = want
