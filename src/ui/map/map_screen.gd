class_name MapScreen
extends Control
## Adventure map screen. Owns no battle UI: emits `battle_requested(request)` and expects
## `battle_finished(result)` to be called back (see Game).
##
## Mouse: click a tile to preview the path, click it again to go. Right-drag scrolls.
## Gamepad: left stick / d-pad moves a tile cursor, A previews/goes, B clears the path,
## right stick scrolls, Y ends the day, X opens the town (when next to it), Select centres.
## Keyboard: arrows / WASD scroll, E end day, T town, C centre, Space go.

signal battle_requested(request: Dictionary)
signal run_closed  ## the player dismissed the run-over screen
signal quit_requested  ## "Save and quit" from the pause menu

const SIDE_W := 290.0
const TOP_H := 40.0
const BOTTOM_H := 34.0
const STEP_TIME := 0.07
const SCROLL_SPEED := 900.0
const STICK_DEADZONE := 0.5

var run: RunState
var view: MapView
var _cam := Vector2.ZERO
var _area: Control
var _res_label: ResourceBar
var _day_label: Label
var _time_label: Label
var _hero_label: Label
var _army_box: VBoxContainer
var _minimap: TextureRect
var _msg_label: Label
var _hover_label: Label
var _btn_end_day: Button
var _btn_town: Button
var _event_idx := 0
var _busy := false
var _pad_mode := false
var _stick_cooldown := 0.0
var _dragging := false
var _planned_dest := Vector2i(-1, -1)
var _messages: Array[String] = []
var _args: Dictionary = {}


func _ready() -> void:
	InputSetup.ensure()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_ui()
	resized.connect(_layout)
	_layout()


func start(p_run: RunState, resumed := false) -> void:
	run = p_run
	_event_idx = run.events.size()
	for c in get_children():
		if c.is_in_group("modal") or c is Dialog or c is RecruitDialog:
			c.queue_free()
	view.bind(run)
	view.hero_draw_pos = MapView.tile_center(run.hero.pos)
	_planned_dest = Vector2i(-1, -1)
	_messages.clear()
	if resumed:
		_say("Run resumed: week %d, day %d. %d days remain." % [run.week(), run.day_of_week(), maxi(0, run.days_left())])
	else:
		_say("Week 1, day 1. The Warlord waits to the north-east; %d days remain. Take the relic near him, or he will." % run.days_left())
	_center_on(run.hero.pos)
	_refresh()
	if not run.pending.is_empty():
		_show_encounter.call_deferred()
	elif not run.choices.is_empty():
		_show_choice.call_deferred()


func _modal_open() -> bool:
	for c in get_children():
		if c.is_queued_for_deletion():
			continue
		if c is Dialog or c is RecruitDialog or c.is_in_group("modal"):
			return true
	return false


func _can_input() -> bool:
	return run != null and not _busy and not _modal_open() and is_visible_in_tree()


# --- Input --------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if not _can_input():
		return
	if event is InputEventMouseMotion:
		if _dragging:
			_cam -= event.relative
			_apply_camera()
		elif not _pad_mode or event.relative.length() > 2.0:
			_pad_mode = false
			view.show_cursor = false
			_hover(_tile_at(event.position))
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT or event.button_index == MOUSE_BUTTON_MIDDLE:
			_dragging = event.pressed
		elif event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			_pad_mode = false
			view.show_cursor = false
			if _area.get_global_rect().has_point(event.position):
				_click_tile(_tile_at(event.position))
	elif event is InputEventJoypadButton or event is InputEventJoypadMotion:
		if event is InputEventJoypadButton or absf(event.axis_value) > STICK_DEADZONE:
			_set_pad_mode(true)

	if event.is_action_pressed("map_menu"):
		get_viewport().set_input_as_handled()
		_open_menu()
	elif event.is_action_pressed("map_hero"):
		_open_hero()
	elif event.is_action_pressed("map_end_day"):
		_end_day()
	elif event.is_action_pressed("map_town"):
		_open_town()
	elif event.is_action_pressed("map_center"):
		_center_on(run.hero.pos)
	elif event.is_action_pressed("map_go"):
		if _planned_dest.x >= 0:
			_go(_planned_dest)
	elif event.is_action_pressed("pad_confirm"):
		_click_tile(view.cursor)
	elif event.is_action_pressed("pad_cancel"):
		_clear_plan()
		view.cursor = run.hero.pos
		_center_on(run.hero.pos)
	elif event.is_action_pressed("pad_up"):
		_move_cursor(Vector2i(0, -1))
	elif event.is_action_pressed("pad_down"):
		_move_cursor(Vector2i(0, 1))
	elif event.is_action_pressed("pad_left"):
		_move_cursor(Vector2i(-1, 0))
	elif event.is_action_pressed("pad_right"):
		_move_cursor(Vector2i(1, 0))


func _process(delta: float) -> void:
	if run == null or not is_visible_in_tree():
		return
	var clock := RunState.format_time(run.play_seconds)
	if _time_label.text != clock:
		_time_label.text = clock
	# Safety net: a decision the run is waiting on must always have its dialog open,
	# otherwise every action is blocked (can_act() is false) with nothing to click.
	if not _busy and not run.over and not _modal_open():
		if not run.pending.is_empty():
			_show_encounter()
		elif not run.choices.is_empty():
			_show_choice()
	if not _modal_open():
		var scroll := Vector2.ZERO
		if Input.is_physical_key_pressed(KEY_LEFT) or Input.is_physical_key_pressed(KEY_A):
			scroll.x -= 1
		if Input.is_physical_key_pressed(KEY_RIGHT) or Input.is_physical_key_pressed(KEY_D):
			scroll.x += 1
		if Input.is_physical_key_pressed(KEY_UP) or Input.is_physical_key_pressed(KEY_W):
			scroll.y -= 1
		if Input.is_physical_key_pressed(KEY_DOWN) or Input.is_physical_key_pressed(KEY_S):
			scroll.y += 1
		var pads := Input.get_connected_joypads()
		if not pads.is_empty():
			var dev: int = pads[0]
			var right := Vector2(Input.get_joy_axis(dev, JOY_AXIS_RIGHT_X), Input.get_joy_axis(dev, JOY_AXIS_RIGHT_Y))
			if right.length() > 0.25:
				scroll += right
			var left := Vector2(Input.get_joy_axis(dev, JOY_AXIS_LEFT_X), Input.get_joy_axis(dev, JOY_AXIS_LEFT_Y))
			_stick_cooldown -= delta
			if left.length() > STICK_DEADZONE:
				if _stick_cooldown <= 0.0 and _can_input():
					_set_pad_mode(true)
					var step := Vector2i(roundi(left.normalized().x), roundi(left.normalized().y))
					_move_cursor(step)
					_stick_cooldown = 0.13
			else:
				_stick_cooldown = 0.0
		if scroll != Vector2.ZERO:
			_cam += scroll * SCROLL_SPEED * delta
			_apply_camera()


func _set_pad_mode(on: bool) -> void:
	if _pad_mode == on:
		return
	_pad_mode = on
	view.show_cursor = on
	if on and not run.map.in_bounds(view.cursor):
		view.cursor = run.hero.pos
	view.queue_redraw()


func _move_cursor(step: Vector2i) -> void:
	if step == Vector2i.ZERO:
		return
	var n := view.cursor + step
	if not run.map.in_bounds(n):
		return
	view.cursor = n
	_hover(n)
	# Keep the cursor on screen.
	var c := MapView.tile_center(n)
	var half := _area.size / 2.0 - Vector2(MapView.T * 2, MapView.T * 2)
	_cam.x = clampf(_cam.x, c.x - half.x, c.x + half.x) if half.x > 0 else c.x
	_cam.y = clampf(_cam.y, c.y - half.y, c.y + half.y) if half.y > 0 else c.y
	_apply_camera()


func _tile_at(screen_pos: Vector2) -> Vector2i:
	return MapView.pixel_to_tile(view.get_global_transform_with_canvas().affine_inverse() * screen_pos)


func _hover(p: Vector2i) -> void:
	view.cursor = p
	_hover_label.text = _describe_tile(p)
	view.queue_redraw()


func _click_tile(p: Vector2i) -> void:
	if not _can_input() or not run.map.in_bounds(p) or not run.can_act():
		return
	if p == run.hero.pos:
		var o := run.map.object_at(p)
		if o != null and (o.kind == "town" or o.kind == "dwelling"):
			_open_recruit(o)
		return
	if p == _planned_dest:
		_go(p)
		return
	var res := run.path_to(p)
	if res.is_empty():
		_clear_plan()
		_say("You can't get there.")
		return
	_planned_dest = p
	view.path = res["path"]
	view.path_costs = res["costs"]
	var days := _days_needed(res["costs"])
	_hover_label.text = _describe_tile(p) + ("   — %s. Click again to go." % ("reachable today" if days == 0 else "%d more day(s)" % days))
	view.queue_redraw()


func _days_needed(costs: Array[int]) -> int:
	var total: int = costs[-1]
	if total <= run.hero.move_points:
		return 0
	return ceili(float(total - run.hero.move_points) / run.hero.daily_move())


func _clear_plan() -> void:
	_planned_dest = Vector2i(-1, -1)
	view.path = []
	view.path_costs = []
	view.queue_redraw()


# --- Actions ------------------------------------------------------------------------

func _go(dest: Vector2i) -> void:
	if not _can_input():
		return
	_busy = true
	run.move_hero(dest)
	var steps: Array[Vector2i] = []
	for i in range(_event_idx, run.events.size()):
		if run.events[i]["type"] == "step":
			steps.append(run.events[i]["pos"])
	for p in steps:
		var tw := create_tween()
		tw.tween_property(view, "hero_draw_pos", MapView.tile_center(p), STEP_TIME)
		tw.tween_callback(view.queue_redraw)
		await tw.finished
		_follow_hero(p)
	view.hero_draw_pos = MapView.tile_center(run.hero.pos)
	if run.hero.pos == dest:
		_clear_plan()
	else:
		var res := run.path_to(dest)
		if res.is_empty():
			_clear_plan()
		else:
			view.path = res["path"]
			view.path_costs = res["costs"]
	_busy = false
	_process_events()


func _end_day() -> void:
	if not _can_input() or not run.can_act():
		return
	run.end_day()
	if _planned_dest.x >= 0:
		var res := run.path_to(_planned_dest)
		if not res.is_empty():
			view.path_costs = res["costs"]
	_process_events()


func _open_menu() -> void:
	var d := Dialog.open(self, "Paused", "Your run is saved automatically after every move.",
		["Resume", "Abandon run", "Save and quit"])
	d.chosen.connect(func(i: int) -> void:
		if i == 1:
			_confirm_abandon()
		elif i == 2:
			quit_requested.emit())


func _confirm_abandon() -> void:
	var d := Dialog.open(self, "Abandon the run?", "It counts as a defeat: you keep half the Renown earned so far.",
		["Keep playing", "Abandon"])
	d.chosen.connect(func(i: int) -> void:
		if i == 1:
			run.abandon()
			_process_events())


func _open_hero() -> void:
	if not _can_input() or not run.can_act():
		return
	var d := HeroDialog.open(self, run)
	d.closed.connect(_refresh)


func _open_town() -> void:
	if not _can_input() or not run.can_act():
		return
	var d := TownDialog.open(self, run)
	d.closed.connect(_refresh)


func _open_recruit(o: MapObject) -> void:
	if o.kind == "town":
		var d := TownDialog.open(self, run)
		d.closed.connect(_refresh)
		return
	var title := "Town" if o.kind == "town" else "%s dwelling" % UnitDB.get_type(o.data["unit"]).name
	var d := RecruitDialog.open(self, run, o.id, title)
	d.closed.connect(_refresh)


## Reads new run events: messages, then dialogs for encounters / visits / end of run.
func _process_events() -> void:
	var encounter := false
	var visit := -1
	var finished := false
	var choice := false
	while _event_idx < run.events.size():
		var e: Dictionary = run.events[_event_idx]
		_event_idx += 1
		match e["type"]:
			"pickup":
				_say("Found %d %s%s." % [e["amount"], e["res"], " in a treasure chest" if e.get("chest", false) else ""])
			"flag_mine":
				_say("You claim the %s mine (+%d %s per day)." % [e["res"], run.mine_income(e["res"]), e["res"]])
			"shrine":
				_say("The shrine grants +%d %s." % [e["amount"], e["stat"]])
			"new_day":
				_day_transition(run.day > 1 and run.day_of_week() == 1)
				_say("Day %d (week %d). Income: %s. %d day(s) left." % [run.day_of_week(), run.week(), UiKit.cost_text(e["income"]), maxi(0, run.days_left())])
			"new_week":
				_say("A new week begins: creatures multiply.")
			"no_move_points":
				_say("Your hero is out of movement for today.")
			"encounter":
				encounter = true
			"visit_town", "visit_dwelling":
				visit = e["object"]
			"level_up":
				_say("Your hero reaches level %d!" % e["level"])
			"choice":
				choice = true
			"artifact":
				var a := Artifacts.get_def(e["artifact"])
				_say("You found the %s (%s): %s." % [a["name"], a["rarity"], Artifacts.describe(a["id"])])
			"artifact_left":
				_say("You leave the %s where it lies." % Artifacts.get_def(e["artifact"])["name"])
			"units_joined":
				var nm := UiKit.plural(UnitDB.get_type(e["unit"]).name)
				if e["joined"]:
					_say("%d %s answer the %s and join your army." % [e["count"], nm, Artifacts.get_def(e["artifact"])["name"]])
				else:
					_say("%d %s came, but your army has no free slot for them." % [e["count"], nm])
			"learn_spell":
				if e["spell"] != "":
					var sp := Spells.get_def(e["spell"])
					_say("The Mage Tower teaches you %s (%s). Your mana is restored." % [sp["name"], Spells.school_name(sp["school"])])
				else:
					_say("The Mage Tower has nothing new to teach, but your mana is restored.")
			"chest_xp":
				_say("Your hero studies the chest's contents: +%d XP." % e["amount"])
			"level_reward":
				_say("Your hero gains %s." % reward_name(e["reward"]))
			"backed_off":
				_say("You think better of it and step back.")
				view.hero_draw_pos = MapView.tile_center(run.hero.pos)
			"retreated":
				_say("You flee back to town. Your army is lost, and two days pass.")
				view.hero_draw_pos = MapView.tile_center(run.hero.pos)
				_center_on(run.hero.pos)
			"run_over":
				finished = true
	_refresh()
	if finished:
		_show_run_over()
	elif encounter:
		_show_encounter()
	elif choice or not run.choices.is_empty():
		_show_choice()
	elif visit >= 0:
		_open_recruit(run.map.objects[visit])


static func reward_name(id: String) -> String:
	if id.begins_with("spell:"):
		return "Learn %s" % Spells.get_def(id.substr(6))["name"]
	var stats: Dictionary = Hero.data()["level_up_stats"]
	if stats.has(id):
		return stats[id]["name"]
	return Hero.perk_def(id)["name"]


static func reward_desc(id: String) -> String:
	if id.begins_with("spell:"):
		var sp := Spells.get_def(id.substr(6))
		return "%s %d spell. %s" % [Spells.school_name(sp["school"]), int(sp["level"]), Spells.describe(sp["id"], 1)]
	var stats: Dictionary = Hero.data()["level_up_stats"]
	if stats.has(id):
		return stats[id]["desc"]
	return Hero.perk_def(id)["desc"]


func _show_choice() -> void:
	if run.choices.is_empty() or run.over or _modal_open():
		return
	var c: Dictionary = run.choices[0]
	var d: Dialog
	if c["kind"] == "artifact":
		var a := Artifacts.get_def(c["artifact"])
		var names := []
		for id in run.hero.artifacts:
			names.append("Swap for %s — %s" % [Artifacts.get_def(id)["name"], Artifacts.describe(id)])
		names.append("Leave it")
		d = Dialog.open(self, "Artifact: %s" % a["name"],
			"%s (%s): %s.\n\nYour %d artifact slots are full. Swap one for it (the old one stays here)?" % [
				a["name"], a["rarity"], Artifacts.describe(a["id"]), Artifacts.slots()], names, true)
	elif c["kind"] == "chest":
		d = Dialog.open(self, "Treasure chest",
			"The chest holds %d gold. You could keep it, or share it among the villagers\nfor stories and training: %d experience." % [c["gold"], c["xp"]],
			["Take %d gold" % c["gold"], "Gain %d XP" % c["xp"]])
	else:
		var lines := []
		var names := []
		for id in c["options"]:
			var n := reward_name(id)
			var lvl := run.hero.perk_level(id)
			if lvl > 0:
				n += " (%d)" % (lvl + 1)
			names.append(n)
			lines.append("%s: %s" % [n, reward_desc(id)])
		d = Dialog.open(self, "Level %d!" % c["level"], "Choose a reward:\n\n" + "\n".join(lines), names)
	d.chosen.connect(func(i: int) -> void:
		run.choose(i)
		_process_events())


func _show_encounter() -> void:
	var p := run.pending
	var text: String
	var title: String
	if p["kind"] == "monster":
		var o: MapObject = run.map.objects[p["object_id"]]
		var t := UnitDB.get_type(o.data["unit"])
		title = "Monsters!"
		text = "%s %s (%s) block your way." % [UiKit.count_word(o.data["count"]), UiKit.plural(t.name), UiKit.count_range(o.data["count"])]
		text += "\n\n" + threat_text(run.threat(o.id))
	elif p["kind"] == "fortress":
		title = "The Warlord's fortress"
		text = "You storm the Warlord's fortress. Win, and the run is yours."
		text += _relic_line(p.get("relic", ""))
	else:
		title = "The Warlord marches!"
		text = "Time is up. The Warlord's host has come for you. This is the final battle."
		text += _relic_line(p.get("relic", ""))
	var options := ["Fight", "Quick combat"]
	if run.can_back_off():
		options.append("Back off")
	var d := Dialog.open(self, title, text, options)
	d.chosen.connect(_on_encounter_choice)


## "Threat: Hard — you'd win about half the time, losing ~40% of your army."
static func threat_text(t: Dictionary) -> String:
	if t.is_empty():
		return ""
	var win := roundi(float(t["win"]) * 100)
	var odds := "you'd almost surely lose" if win == 0 else ("you'd win about %d%% of the time" % win if win < 100 else "you should win")
	return "Threat: %s — %s, losing ~%d%% of your army." % [t["rating"], odds, roundi(minf(1.0, float(t["loss"])) * 100)]


static func _relic_line(relic: String) -> String:
	if relic == "":
		return ""
	return "\n\nYou left the %s behind, and the Warlord has claimed it: %s." % [
		Artifacts.get_def(relic)["name"], Artifacts.warlord_describe(relic)]


func _on_encounter_choice(i: int) -> void:
	if i == 2:
		run.back_off()
		_process_events()
		return
	if i == 0:
		var req := run.pending_battle_request()
		var p := run.pending
		var enemy_title := "The Warlord"
		if p["kind"] == "monster":
			enemy_title = UiKit.plural(UnitDB.get_type(run.map.objects[p["object_id"]].data["unit"]).name)
		req["titles"] = ["Your hero", enemy_title]
		req["ai_sides"] = [1]
		battle_requested.emit(req)
	else:
		var army_before := run.hero.army.duplicate(true)
		var result := run.quick_combat()
		var text := "Victory!" if result["winner"] == 0 else ("Defeat." if result["retreated"] < 0 else "")
		text += "\nYou lost: %s" % _losses_text(army_before, result["survivors"][0])
		var d := Dialog.open(self, "Quick combat", text, ["OK"])
		d.chosen.connect(func(_i): _process_events())


## Called by Game when the battle screen finishes.
func battle_finished(result: Dictionary) -> void:
	run.resolve_battle(result)
	_process_events()


func _losses_text(before: Array, after: Array) -> String:
	var left := {}
	for e in after:
		if e != null:
			left[e["unit"]] = left.get(e["unit"], 0) + e["count"]
	var parts := []
	for e in before:
		if e != null:
			var lost: int = e["count"] - left.get(e["unit"], 0)
			left[e["unit"]] = maxi(0, left.get(e["unit"], 0) - e["count"])
			if lost > 0:
				parts.append("%d %s" % [lost, UiKit.plural(UnitDB.get_type(e["unit"]).name) if lost > 1 else UnitDB.get_type(e["unit"]).name])
	return "nothing" if parts.is_empty() else ", ".join(parts)


func _show_run_over() -> void:
	var title := "Victory!" if run.won else "Defeat"
	var text := "%s\n\nBattles won: %d   Days: %d   Play time: %s\n\n" % [
		"The Warlord has fallen." if run.won else "Your hero has fallen.",
		run.stats["battles_won"], mini(run.day, run.day_limit), RunState.format_time(run.play_seconds)]
	for part in run.renown_parts():
		text += "%s: %+d\n" % [part[0], part[1]]
	text += "\nRenown earned: %d" % run.renown()
	var d := Dialog.open(self, title, text, ["Return to the War Council"])
	d.chosen.connect(func(_i): run_closed.emit())


func _say(msg: String) -> void:
	_messages.append(msg)
	if _msg_label != null:
		_msg_label.text = msg


# --- Tile descriptions ----------------------------------------------------------------

func _describe_tile(p: Vector2i) -> String:
	var m := run.map
	if not m.in_bounds(p):
		return ""
	if not m.is_explored(p):
		return "Unexplored"
	var o := m.object_at(p)
	if o != null:
		match o.kind:
			"monster":
				var t := UnitDB.get_type(o.data["unit"])
				var th := run.threat(o.id)
				return "%s %s (%s) — threat: %s" % [UiKit.count_word(o.data["count"]), UiKit.plural(t.name),
					UiKit.count_range(o.data["count"]), th.get("rating", "?")]
			"mine":
				return "%s mine (%s) — +%d per day" % [o.data["res"].capitalize(), "yours" if o.data["owner"] == 0 else "unclaimed", run.mine_income(o.data["res"])]
			"resource":
				return "%d %s" % [o.data["amount"], o.data["res"]]
			"chest":
				return "Treasure chest"
			"artifact":
				var a := Artifacts.get_def(o.data["artifact"])
				return "%s (%s artifact): %s" % [a["name"], a["rarity"], Artifacts.describe(a["id"])]
			"mage_tower":
				return "Mage Tower (spells up to level %d)%s" % [o.data["max_level"], " — visited" if run.hero.visited.has(o.id) else ""]
			"shrine":
				return "Shrine of %s (+%d)%s" % [o.data["stat"].capitalize(), o.data["amount"], " — visited" if run.hero.visited.has(o.id) else ""]
			"dwelling":
				return "%s dwelling — %d available" % [UnitDB.get_type(o.data["unit"]).name, o.data["available"]]
			"town":
				return "Your town"
			"fortress":
				var relic := run.warlord_relic()
				if relic == "":
					return "The Warlord's fortress"
				return "The Warlord's fortress. A relic lies somewhere on the map: leave it and he will carry it into battle."
	var g := m.guard_of(p)
	var terrain: String = AdventureMap.Terrain.keys()[m.terrain_at(p)].capitalize()
	var deco: String = ["", " (forest)", " (mountains)", " (rocks)"][m.deco[m.idx(p)]]
	var txt := ("Road" if m.is_road(p) else terrain) + deco
	if g >= 0:
		txt += " — guarded"
	return txt


# --- HUD ---------------------------------------------------------------------------

func _refresh() -> void:
	if run == null:
		return
	_res_label.show_values(run.resources)
	var left := run.days_left()
	_day_label.text = "Week %d, Day %d   —   %s" % [run.week(), run.day_of_week(),
		("%d days until the Warlord marches" % left) if left > 0 else "The Warlord marches!"]
	_day_label.add_theme_color_override("font_color", Palette.TEXT if left > 5 else Color("#ff7a5a"))
	var h := run.hero
	_hero_label.text = "Hero — level %d (%d / %d XP)\nAttack %d   Defense %d\nMovement %d / %d" % [
		h.level, h.xp, h.xp_for_next_level(), h.total_attack(), h.total_defense(), h.move_points, h.daily_move()]
	_hero_label.text += "\nPower %d   Knowledge %d   Mana %d / %d" % [h.total_power(), h.total_knowledge(), h.mana, h.max_mana()]
	_hero_label.text += "\nArtifacts %d / %d" % [h.artifacts.size(), Artifacts.slots()]
	var spell_names := []
	for id in h.all_spells():
		spell_names.append(Spells.get_def(id)["name"])
	_hero_label.text += "\nSpells: " + (", ".join(spell_names) if not spell_names.is_empty() else "none")
	var perk_names := []
	for id in h.perks:
		perk_names.append("%s %d" % [Hero.perk_def(id)["name"], h.perks[id]])
	if not perk_names.is_empty():
		_hero_label.text += "\n" + ", ".join(perk_names)
	for c in _army_box.get_children():
		c.queue_free()
	for e in h.army:
		var l := UiKit.label("—" if e == null else "%s ×%d" % [UnitDB.get_type(e["unit"]).name, e["count"]], 14,
			Palette.TEXT_DIM if e == null else Palette.TEXT)
		_army_box.add_child(l)
	_update_minimap()
	if run.map.in_bounds(view.cursor):
		_hover_label.text = _describe_tile(view.cursor)
	view.queue_redraw()


func _update_minimap() -> void:
	var m := run.map
	var img := Image.create(m.width, m.height, false, Image.FORMAT_RGB8)
	for y in m.height:
		for x in m.width:
			var p := Vector2i(x, y)
			var c := Color("#0b0d0a")
			if m.is_explored(p):
				c = MapView.TERRAIN_COL[m.terrain_at(p)]
				if m.deco[m.idx(p)] != AdventureMap.Deco.NONE:
					c = c.darkened(0.45)
				elif m.is_road(p):
					c = Color("#a8875a")
				var o := m.object_at(p)
				if o != null:
					c = Palette.SIDE[1] if o.kind == "monster" or o.kind == "fortress" else Color("#ffd24a")
					if o.kind == "town" or (o.kind == "mine" and o.data["owner"] == 0):
						c = Palette.SIDE[0]
			img.set_pixel(x, y, c)
	img.set_pixelv(run.hero.pos, Color.WHITE)
	_minimap.texture = ImageTexture.create_from_image(img)


func _center_on(p: Vector2i) -> void:
	_cam = MapView.tile_center(p)
	_apply_camera()


func _follow_hero(p: Vector2i) -> void:
	var c := MapView.tile_center(p)
	var half := _area.size / 2.0 - Vector2(MapView.T * 3, MapView.T * 3)
	if absf(c.x - _cam.x) > half.x or absf(c.y - _cam.y) > half.y:
		_cam = _cam.lerp(c, 0.5)
		_apply_camera()


func _apply_camera() -> void:
	if run == null or _area == null:
		return
	var world := Vector2(run.map.width, run.map.height) * MapView.T
	var half := _area.size / 2.0
	_cam.x = clampf(_cam.x, half.x, maxf(half.x, world.x - half.x))
	_cam.y = clampf(_cam.y, half.y, maxf(half.y, world.y - half.y))
	view.position = (half - _cam).round()
	view.visible_rect = Rect2(_cam - half, _area.size)
	view.queue_redraw()


# --- UI construction -------------------------------------------------------------------

## Quick dusk-and-dawn flash with a "Day N" banner when a day ends (~0.8 s, never blocks input).
var _night: ColorRect
var _day_banner: Label
var _night_tween: Tween


func _day_transition(new_week: bool) -> void:
	if _night == null:
		_night = ColorRect.new()
		_night.color = Color("#0a0f2a")
		_night.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_night.set_anchors_preset(Control.PRESET_FULL_RECT)
		_day_banner = UiKit.label("", 40, Color("#ffe6a0"))
		_day_banner.set_anchors_preset(Control.PRESET_FULL_RECT)
		_day_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_day_banner.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_day_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_night.z_index = 50
		_day_banner.z_index = 51
		_area.add_child(_night)
		_area.add_child(_day_banner)
	if _night_tween != null:
		_night_tween.kill()
	_day_banner.text = ("Week %d\n" % run.week() if new_week else "") + "Day %d" % run.day_of_week()
	_night.modulate.a = 0.0
	_day_banner.modulate.a = 0.0
	_night.visible = true
	_night_tween = create_tween()
	_night_tween.tween_property(_night, "modulate:a", 0.65, 0.18)
	_night_tween.parallel().tween_property(_day_banner, "modulate:a", 1.0, 0.18)
	_night_tween.tween_interval(0.35)
	_night_tween.tween_property(_night, "modulate:a", 0.0, 0.4).set_trans(Tween.TRANS_SINE)
	_night_tween.parallel().tween_property(_day_banner, "modulate:a", 0.0, 0.4)
	_night_tween.tween_callback(func() -> void: _night.visible = false)


func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color("#0b0d0a")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	_area = Control.new()
	_area.clip_contents = true
	_area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_area)
	view = MapView.new()
	_area.add_child(view)

	var top := UiKit.panel()
	top.name = "Top"
	var top_row := HBoxContainer.new()
	_res_label = ResourceBar.new(16)
	_res_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_row.add_child(_res_label)
	_day_label = UiKit.label("", 15)
	top_row.add_child(_day_label)
	_time_label = UiKit.label("", 15)
	_time_label.custom_minimum_size.x = 80
	_time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_time_label.add_theme_color_override("font_color", Palette.TEXT_DIM)
	top_row.add_child(_time_label)
	top.add_child(top_row)
	add_child(top)

	var side := UiKit.panel()
	side.name = "Side"
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	_hero_label = UiKit.label("", 14)
	col.add_child(_hero_label)
	var army_btn := UiKit.button("Hero [H / LB]", _open_hero, 200, false)
	col.add_child(army_btn)
	_army_box = VBoxContainer.new()
	col.add_child(_army_box)
	_minimap = TextureRect.new()
	_minimap.custom_minimum_size = Vector2(180, 180)
	_minimap.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_minimap.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_minimap.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_minimap.mouse_filter = Control.MOUSE_FILTER_STOP
	_minimap.gui_input.connect(_on_minimap_input)
	col.add_child(_minimap)
	_btn_end_day = UiKit.button("End day [E / Y]", _end_day, 200, false)
	_btn_town = UiKit.button("Town [T / X]", _open_town, 200, false)
	col.add_child(_btn_town)
	col.add_child(_btn_end_day)
	side.add_child(col)
	add_child(side)

	var bottom := UiKit.panel()
	bottom.name = "Bottom"
	var brow := HBoxContainer.new()
	_hover_label = UiKit.label("", 14, Palette.ATTACK_FROM)
	_hover_label.custom_minimum_size = Vector2(420, 0)
	brow.add_child(_hover_label)
	_msg_label = UiKit.label("", 14, Palette.TEXT_DIM)
	_msg_label.clip_text = true
	_msg_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	brow.add_child(_msg_label)
	bottom.add_child(brow)
	add_child(bottom)


func _on_minimap_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.pressed and run != null:
		var frac: Vector2 = ev.position / _minimap.size
		_cam = frac * Vector2(run.map.width, run.map.height) * MapView.T
		_apply_camera()


func _layout() -> void:
	if _area == null:
		return
	var w := size.x
	var h := size.y
	var top: Control = get_node("Top")
	top.position = Vector2.ZERO
	top.size = Vector2(w, TOP_H)
	var side: Control = get_node("Side")
	side.position = Vector2(w - SIDE_W, TOP_H)
	side.size = Vector2(SIDE_W, h - TOP_H - BOTTOM_H)
	var bottom: Control = get_node("Bottom")
	bottom.position = Vector2(0, h - BOTTOM_H)
	bottom.size = Vector2(w, BOTTOM_H)
	_area.position = Vector2(0, TOP_H)
	_area.size = Vector2(w - SIDE_W, h - TOP_H - BOTTOM_H)
	_apply_camera()
