extends Control
## Sound check: listen to every sound effect (each file, or "as in game": random variant + pitch jitter)
## and music track, and mark it OK / Wrong / Unsure with a note. Verdicts are saved at once to
## tools/audio/review.json, which a later Claude session reads to replace what's wrong.
##   godot --path . res://tools/sound_check.tscn
## Keys: Up / Down pick a row, Space plays it (as in game), 1 / 2 / 3 = OK / Wrong / Unsure (then next row).

const REVIEW := "res://tools/audio/review.json"
const VERDICTS := ["ok", "wrong", "unsure"]
const VERDICT_NAMES := ["OK", "Wrong", "Unsure"]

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
	"hit": "A shot or a damage spell hits.",
	"death": "Units die.",
	"cast": "The hero casts a spell.",
	"cast_fire": "The hero casts a fire / blast spell.",
	"buff": "A spell strengthens or heals a unit.",
	"defend": "A unit takes the Defend action.",
	"wait": "A unit takes the Wait action.",
	"round": "A new battle round starts.",
	"retreat": "You retreat from a battle.",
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
	var help := UiKit.label("Up / Down: pick a row    Space: play it (as in game)    1 / 2 / 3: OK / Wrong / Unsure, then the next row.    Click a row to pick it.    Everything is saved at once to tools/audio/review.json.", 13)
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
	var data := Audio.data()
	for id in data["sfx"]:
		_add_row(list, id, data["sfx"][id]["files"])
	for track in data["music"]:
		_add_row(list, "music:" + track, [data["music"][track]["file"]])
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
	var where := UiKit.label(WHERE.get(id, ""), 12)
	where.autowrap_mode = TextServer.AUTOWRAP_WORD
	where.theme_type_variation = "Dim"
	names.add_child(where)
	row.add_child(names)
	var plays := HBoxContainer.new()
	plays.custom_minimum_size.x = 300
	plays.add_theme_constant_override("separation", 4)
	var is_music := id.begins_with("music:")
	if is_music:
		plays.add_child(_nofocus(UiKit.button("Play / stop", func() -> void: _toggle_music(id), 120)))
	else:
		plays.add_child(_nofocus(UiKit.button("As in game", func() -> void: _play_game(id), 110)))
		for i in files.size():
			var fb := _nofocus(UiKit.button(str(i + 1), _play_file.bind(id, i), 38))
			fb.tooltip_text = String(files[i]).get_file()
			plays.add_child(fb)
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
	_music_player.stream = load(d["file"])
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
