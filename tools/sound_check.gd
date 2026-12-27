extends Control
## Sound check: listen to every sound effect (each file, or "as in game": random variant + pitch jitter)
## and music track, and mark it OK / Wrong / Unsure with a note. Verdicts are saved at once to
## tools/audio/review.json, which a later Claude session reads to replace what's wrong.
##   godot --path . res://tools/sound_check.tscn
## Keys: Up / Down pick a row, Space plays it (as in game), 1 / 2 / 3 = OK / Wrong / Unsure (then next row).
## Alternatives: with build/audio_packs/candidates.json (tools/audio/candidates.py), rows get an
## "Alternatives" button: audition other sounds from the packs and mark the ones to use ("picks" in
## review.json, pack-relative paths; prepare_sfx.py builds them). Jingles share one list with an
## assign button per jingle sound. In the list: Up / Down, Space plays, Enter toggles, Esc goes back.

const REVIEW := "res://tools/audio/review.json"
const VERDICTS := ["ok", "wrong", "unsure"]
const VERDICT_NAMES := ["OK", "Wrong", "Unsure"]
const PACKS := "res://build/audio_packs/"
const JINGLE_IDS := ["victory", "defeat", "level_up", "new_week", "new_day", "artifact", "encounter", "retreat"]
const VOICES := {"human": "Levy, Crossbowman, Halberdier, Outrider, Sunblade, Bandit",
	"goblin": "Goblin, Bog Imp", "beast": "Wolf, Spirit Wolf, Harpy, Marsh Wyrm", "brute": "Troll, Ogre",
	"slime": "Spitter, Mudhulk, Rot Hydra", "fire": "Fire Elemental", "stone": "Earth Elemental, Skeleton"}

## Where each sound plays in the game (so it can be judged in context).
const WHERE := {
	"ui_click": "Any button press.",
	"ui_open": "A window opens: town, hero & army, market, settings, battle log.",
	"ui_close": "That window closes.",
	"ui_tab": "Switching tabs in the town window.",
	"ui_error": "Not possible: not enough gold, can't go there.",
	"buy": "Building, recruiting, a market trade (and letting go of the Sounds slider in Settings).",
	"hero_step": "Each tile the hero walks on the map (plays many times in a row).",
	"pickup_gold": "Picking up a gold pile on the map.",
	"pickup_wood": "Picking up wood.",
	"pickup_ore": "Picking up ore.",
	"pickup_gem": "Picking up crystal or ichor.",
	"flag_mine": "Claiming a mine (you plant your flag).",
	"chest": "Opening a treasure chest.",
	"shrine": "Visiting a shrine that raises a hero stat.",
	"learn_spell": "Learning a new spell.",
	"encounter": "The hero walks into a monster's zone: a fight is about to start.",
	"back_off": "Stepping back from a fight, or fleeing to town after a retreat.",
	"new_day": "End day (an ordinary day).",
	"new_week": "A new week begins (creatures multiply).",
	"units_joined": "Creatures join your army.",
	"level_up": "The hero gains a level.",
	"artifact": "The hero finds an artifact.",
	"victory": "Battle won (end card).",
	"defeat": "Battle lost (end card).",
	"unit_move": "A unit moves across the battlefield.",
	"melee": "A melee attack lands.",
	"shoot": "A ranged unit fires (a hit follows).",
	"hit": "Fallback only: hurt sound for a unit without a voice (every unit has one now).",
	"death": "Fallback only: death sound for a unit without a voice (every unit has one now).",
	"cast": "The hero casts a spell.",
	"cast_fire": "The hero casts a fire / blast spell.",
	"buff": "A spell strengthens or heals a unit.",
	"defend": "A unit takes the Defend action.",
	"wait": "A unit takes the Wait action.",
	"round": "A new battle round starts.",
	"retreat": "You retreat from a battle (the army is lost).",
	"music:hub": "Music: main menu and War Council.",
	"music:map": "Music: the adventure map.",
	"music:battle": "Music: battles.",
}

var _review := {}           ## id -> {verdict, note}
var _rows: Array[Dictionary] = []  ## {id, panel, buttons: [Button x3], note: LineEdit}
var _sel := 0
var _player := AudioStreamPlayer.new()
var _music_player := AudioStreamPlayer.new()
var _music_on := ""
var _status: Label
var _scroll: ScrollContainer
var _list: VBoxContainer
var _candidates := {}       ## id -> [{path, gain_db}]
var _alt: VBoxContainer     ## the alternatives view (null when closed)
var _alt_rows: Array[Dictionary] = []  ## {path, gain, panel, toggles: {id: Button}}
var _alt_sel := 0
var _alt_targets: Array = []
var _alt_scroll: ScrollContainer
var _col: VBoxContainer


func _ready() -> void:
	InputSetup.ensure()
	Audio.ensure()
	UiTheme.apply(get_window())
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_player.bus = "SFX"
	_music_player.bus = "Music"
	add_child(_player)
	add_child(_music_player)
	_load_review()
	add_child(UiKit.floor_bg())
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 14)
	add_child(margin)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	margin.add_child(col)
	_col = col
	if FileAccess.file_exists(PACKS + "candidates.json"):
		var c = JSON.parse_string(FileAccess.get_file_as_string(PACKS + "candidates.json"))
		if c is Dictionary:
			_candidates = c
	var card := UiKit.panel()
	card.add_theme_stylebox_override("panel", UiTheme.box("card", 14, UiTheme.CARD_PAD, Vector4(14, 8, 14, 8)))
	var hcol := VBoxContainer.new()
	card.add_child(hcol)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	var rib := UiKit.panel("RibbonNavy")
	var t := UiKit.label("Sound check", 24)
	t.theme_type_variation = "Header"
	rib.add_child(t)
	head.add_child(rib)
	_status = UiKit.label("", 15)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_status)
	head.add_child(_nofocus(UiKit.button("Stop all", _stop_all, 110)))
	hcol.add_child(head)
	var help := UiKit.label("Up / Down: pick a row    Space: play it (as in game)    1 / 2 / 3: OK / Wrong / Unsure, then the next row.    Alternatives: other sounds to pick from (Enter marks one, Esc goes back).    Saved at once to tools/audio/review.json.", 13)
	help.autowrap_mode = TextServer.AUTOWRAP_WORD
	help.theme_type_variation = "Dim"
	hcol.add_child(help)
	col.add_child(card)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(_scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6)
	_scroll.add_child(list)
	_list = list
	var data := Audio.data()
	for id in data["sfx"]:
		_add_row(list, id, data["sfx"][id]["files"])
	for track in data["music"]:
		_add_row(list, "music:" + track, Audio.music_files(data["music"][track]))
	for v in VOICES:  # creature-specific hits / deaths: no sound yet until picked (plain hit / death until then)
		for base in ["hit", "death"]:
			var vid: String = base + "_" + v
			if not data["sfx"].has(vid) and _candidates.has(vid):
				_add_row(list, vid, [])
	_select(0)
	_refresh_status()
	for a in OS.get_cmdline_user_args():  # dev: --screenshot=/abs.png (muted, quits)
		if a.begins_with("--screenshot="):
			await get_tree().create_timer(1.0).timeout
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(a.trim_prefix("--screenshot="))
			Audio.quit(get_tree())


func _add_row(list: VBoxContainer, id: String, files: Array) -> void:
	var panel := UiKit.panel()
	panel.add_theme_stylebox_override("panel", UiTheme.box("card", 14, UiTheme.CARD_PAD, Vector4(14, 8, 14, 8)))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	panel.add_child(row)
	var names := VBoxContainer.new()
	names.custom_minimum_size.x = 420
	names.add_child(UiKit.label(id, 17))
	var desc: String = WHERE.get(id, "")
	if desc == "" and (id.begins_with("hit_") or id.begins_with("death_")):
		var v := id.get_slice("_", 1)
		desc = "%s, for %s (%s). Not set yet: plays the plain %s sound." % [
			"Hurt" if id.begins_with("hit_") else "Dies", v, VOICES.get(v, ""), id.get_slice("_", 0)]
	var where := UiKit.label(desc, 12)
	where.autowrap_mode = TextServer.AUTOWRAP_WORD
	where.theme_type_variation = "Dim"
	names.add_child(where)
	row.add_child(names)
	var plays := HBoxContainer.new()
	plays.custom_minimum_size.x = 320
	plays.add_theme_constant_override("separation", 4)
	var is_music := id.begins_with("music:")
	if is_music:
		plays.add_child(_nofocus(UiKit.button("Play / stop", func() -> void: _toggle_music(id), 120)))
	elif files.is_empty():
		var none := UiKit.label("(no sound yet)", 13)
		none.theme_type_variation = "Dim"
		plays.add_child(none)
	else:
		plays.add_child(_nofocus(UiKit.button("As in game", func() -> void: _play_game(id), 110)))
		for i in files.size():
			var fb := _nofocus(UiKit.button(str(i + 1), _play_file.bind(id, i), 38))
			fb.tooltip_text = String(files[i]).get_file()
			plays.add_child(fb)
	if _candidates.has(id):
		var ab := _nofocus(UiKit.button("Alternatives", func() -> void: _open_alternatives(id), 120))
		ab.name = "Alt"
		plays.add_child(ab)
	row.add_child(plays)
	var buttons: Array[Button] = []
	for v in 3:
		var b := _nofocus(UiKit.button(VERDICT_NAMES[v], _set_verdict.bind(id, VERDICTS[v]), 80))
		row.add_child(b)
		buttons.append(b)
	var note := LineEdit.new()
	note.placeholder_text = "note"
	note.tooltip_text = "What's wrong, or what it should sound like"
	note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	note.text = str(_review.get(id, {}).get("note", ""))
	note.text_changed.connect(func(s: String) -> void: _set_note(id, s))
	row.add_child(note)
	list.add_child(panel)
	var r := {"id": id, "panel": panel, "buttons": buttons, "note": note}
	_rows.append(r)
	panel.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			_select(_rows.find(r)))
	_style_row(r)
	_style_alt_button(r)


## Buttons never keep the keyboard focus here: Space must play the picked row, not re-press a button.
func _nofocus(b: Button) -> Button:
	b.focus_mode = Control.FOCUS_NONE
	return b


# --- Playing ------------------------------------------------------------------

func _def(id: String) -> Dictionary:
	return Audio.data()["sfx"][id]


func _play_file(id: String, i: int) -> void:
	_select(_index_of(id))
	_player.stream = load(_def(id)["files"][i])
	_player.volume_db = float(_def(id).get("volume_db", 0.0))
	_player.pitch_scale = 1.0
	_player.play()


func _play_game(id: String) -> void:
	_select(_index_of(id))
	if not Audio.data()["sfx"].has(id):
		return
	var d := _def(id)
	var files: Array = d["files"]
	_player.stream = load(files[randi() % files.size()])
	_player.volume_db = float(d.get("volume_db", 0.0))
	var j := float(d.get("pitch_jitter", 0.0))
	_player.pitch_scale = randf_range(1.0 - j, 1.0 + j)
	_player.play()


func _toggle_music(id: String) -> void:
	_select(_index_of(id))
	if _music_on == id and _music_player.playing:
		_music_player.stop()
		_music_on = ""
		return
	var d: Dictionary = Audio.data()["music"][id.trim_prefix("music:")]
	var files := Audio.music_files(d)
	_music_player.stream = load(files[randi() % files.size()])
	_music_player.volume_db = float(d.get("volume_db", 0.0))
	_music_player.play()
	_music_on = id


func _stop_all() -> void:
	_player.stop()
	_music_player.stop()
	_music_on = ""


# --- Verdicts -----------------------------------------------------------------

func _load_review() -> void:
	if FileAccess.file_exists(REVIEW):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(REVIEW))
		if parsed is Dictionary:
			_review = parsed


func _save_review() -> void:
	var f := FileAccess.open(REVIEW, FileAccess.WRITE)
	if f == null:
		push_error("Can't write " + REVIEW)
		return
	var keys := _review.keys()
	keys.sort()
	var out := {}
	for k in keys:
		out[k] = _review[k]
	f.store_string(JSON.stringify(out, "  ") + "\n")


func _set_verdict(id: String, v: String) -> void:
	var e: Dictionary = _review.get(id, {})
	e["verdict"] = "" if e.get("verdict", "") == v else v  # clicking it again clears it
	_review[id] = e
	_save_review()
	_style_row(_rows[_index_of(id)])
	_refresh_status()


func _set_note(id: String, s: String) -> void:
	var e: Dictionary = _review.get(id, {})
	e["note"] = s
	_review[id] = e
	_save_review()


func _style_row(r: Dictionary) -> void:
	var v: String = _review.get(r["id"], {}).get("verdict", "")
	for i in 3:
		var b: Button = r["buttons"][i]
		b.theme_type_variation = ("NavyButton" if i == 0 else "RedButton" if i == 1 else "Selected") if VERDICTS[i] == v else ""


func _refresh_status() -> void:
	var counts := {"ok": 0, "wrong": 0, "unsure": 0}
	for r in _rows:
		var v: String = _review.get(r["id"], {}).get("verdict", "")
		if counts.has(v):
			counts[v] += 1
	var done: int = counts["ok"] + counts["wrong"] + counts["unsure"]
	_status.text = "%d / %d checked:  %d OK,  %d wrong,  %d unsure" % [done, _rows.size(), counts["ok"], counts["wrong"], counts["unsure"]]


# --- Alternatives -------------------------------------------------------------

func _picks(id: String) -> Array:
	return _review.get(id, {}).get("picks", [])


func _style_alt_button(r: Dictionary) -> void:
	var b: Button = r["panel"].find_child("Alt", true, false)
	if b != null:
		var n := _picks(r["id"]).size()
		b.text = "Alternatives" if n == 0 else "Picked %d" % n
		b.theme_type_variation = "NavyButton" if n > 0 else ""


func _open_alternatives(id: String) -> void:
	_select(_index_of(id))
	_stop_all()
	_alt_targets = JINGLE_IDS if id in JINGLE_IDS else [id]
	_scroll.visible = false
	_alt = VBoxContainer.new()
	_alt.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_alt.add_theme_constant_override("separation", 6)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 10)
	bar.add_child(_nofocus(UiKit.button("Back", _close_alternatives, 90)))
	var names := ", ".join(_alt_targets.map(func(t: String) -> String: return t))
	var lab := UiKit.label("Alternatives for %s: mark the ones to use (several = variants; none = keep the current sound)." % names, 15)
	lab.add_theme_color_override("font_color", Palette.CREAM)
	lab.add_theme_color_override("font_outline_color", Color(0.05, 0.03, 0.02))
	lab.add_theme_constant_override("outline_size", 4)
	lab.autowrap_mode = TextServer.AUTOWRAP_WORD
	lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(lab)
	_alt.add_child(bar)
	_alt_scroll = ScrollContainer.new()
	_alt_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_alt_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 4)
	_alt_scroll.add_child(list)
	_alt.add_child(_alt_scroll)
	_col.add_child(_alt)
	_alt_rows.clear()
	for c in _candidates[id]:
		var panel := UiKit.panel()
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		panel.add_child(row)
		var path: String = c["path"]
		var gain := float(c["gain_db"])
		row.add_child(_nofocus(UiKit.button("Play", _play_candidate.bind(path, gain), 70)))
		var many := _alt_targets.size() > 1
		var name_l := UiKit.label(path.get_file().get_basename(), 14 if many else 15)
		name_l.custom_minimum_size.x = 210 if many else 260
		name_l.clip_text = true
		row.add_child(name_l)
		var pack := UiKit.label(path.get_slice("/", 0), 11)
		pack.theme_type_variation = "Dim"
		pack.custom_minimum_size.x = 110 if many else 180
		pack.clip_text = true
		row.add_child(pack)
		var toggles := {}
		for t in _alt_targets:
			var label: String = "Use" if not many else t.capitalize()
			var b := _nofocus(UiKit.button(label, _toggle_pick.bind(t, path), 84 if many else 110))
			if many:
				b.add_theme_font_size_override("font_size", 13)
			row.add_child(b)
			toggles[t] = b
		list.add_child(panel)
		var r := {"path": path, "gain": gain, "panel": panel, "toggles": toggles}
		_alt_rows.append(r)
		panel.gui_input.connect(func(e: InputEvent) -> void:
			if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
				_alt_select(_alt_rows.find(r)))
	_style_alt_rows()
	_alt_select(0)


func _close_alternatives() -> void:
	_stop_all()
	if _alt != null:
		_alt.queue_free()
		_alt = null
	_alt_rows.clear()
	_scroll.visible = true
	for r in _rows:
		_style_alt_button(r)


func _play_candidate(path: String, gain: float) -> void:
	for i in _alt_rows.size():
		if _alt_rows[i]["path"] == path:
			_alt_select(i)
	var abs_path := ProjectSettings.globalize_path(PACKS + path)
	var stream: AudioStream
	if path.ends_with(".mp3"):
		stream = AudioStreamMP3.load_from_file(abs_path)
	else:
		stream = AudioStreamOggVorbis.load_from_file(abs_path)
	if path.begins_with("music/"):
		_player.stop()
		_music_player.stream = stream
		_music_player.volume_db = gain
		_music_player.play()
	else:
		_music_player.stop()
		_player.stream = stream
		_player.volume_db = gain
		_player.pitch_scale = 1.0
		_player.play()


func _toggle_pick(id: String, path: String) -> void:
	var e: Dictionary = _review.get(id, {})
	var picks: Array = e.get("picks", [])
	if path in picks:
		picks.erase(path)
	else:
		picks.append(path)
	e["picks"] = picks
	_review[id] = e
	_save_review()
	_style_alt_rows()


func _style_alt_rows() -> void:
	for r in _alt_rows:
		for t in r["toggles"]:
			(r["toggles"][t] as Button).theme_type_variation = "NavyButton" if r["path"] in _picks(t) else ""


func _alt_select(i: int) -> void:
	if _alt_rows.is_empty():
		return
	_alt_sel = clampi(i, 0, _alt_rows.size() - 1)
	for k in _alt_rows.size():
		var p: PanelContainer = _alt_rows[k]["panel"]
		p.add_theme_stylebox_override("panel", UiTheme.box("card_selected" if k == _alt_sel else "card", 14, UiTheme.CARD_PAD, Vector4(12, 4, 12, 4)))
	_alt_scroll.ensure_control_visible.call_deferred(_alt_rows[_alt_sel]["panel"])


# --- Selection / keys ---------------------------------------------------------

func _index_of(id: String) -> int:
	for i in _rows.size():
		if _rows[i]["id"] == id:
			return i
	return 0


func _select(i: int) -> void:
	_sel = clampi(i, 0, _rows.size() - 1)
	for k in _rows.size():
		var p: PanelContainer = _rows[k]["panel"]
		p.add_theme_stylebox_override("panel", UiTheme.box("card_selected" if k == _sel else "card", 14, UiTheme.CARD_PAD, Vector4(14, 8, 14, 8)))
	_scroll.ensure_control_visible.call_deferred(_rows[_sel]["panel"])


func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo:
		return
	if get_viewport().gui_get_focus_owner() is LineEdit and k.keycode != KEY_UP and k.keycode != KEY_DOWN:
		return  # typing a note
	if _alt != null:
		var r: Dictionary = _alt_rows[_alt_sel] if not _alt_rows.is_empty() else {}
		match k.keycode:
			KEY_UP:
				_alt_select(_alt_sel - 1)
			KEY_DOWN:
				_alt_select(_alt_sel + 1)
			KEY_SPACE:
				if not r.is_empty():
					_play_candidate(r["path"], r["gain"])
			KEY_ENTER, KEY_KP_ENTER:
				if not r.is_empty() and _alt_targets.size() == 1:
					_toggle_pick(_alt_targets[0], r["path"])
			KEY_ESCAPE, KEY_BACKSPACE:
				_close_alternatives()
			_:
				return
		get_viewport().set_input_as_handled()
		return
	var id: String = _rows[_sel]["id"]
	match k.keycode:
		KEY_UP:
			_select(_sel - 1)
		KEY_DOWN:
			_select(_sel + 1)
		KEY_SPACE:
			if id.begins_with("music:"):
				_toggle_music(id)
			else:
				_play_game(id)
		KEY_1, KEY_2, KEY_3:
			_set_verdict(id, VERDICTS[k.keycode - KEY_1])
			_select(_sel + 1)
		_:
			return
	get_viewport().set_input_as_handled()
