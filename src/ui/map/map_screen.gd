class_name MapScreen
extends Control
## Adventure map screen. Owns no battle UI: emits `battle_requested(request)` and expects
## `battle_finished(result)` to be called back (see Game).
##
## Mouse: click a tile to preview the path, click it again to go. Right-drag scrolls.
## Gamepad: left stick / d-pad moves a tile cursor, A previews/goes, B clears the path,
## right stick scrolls, LT / RT zoom, Y ends the day, X opens the town (when next to it), Select centres.
## Keyboard: arrows / WASD scroll, + / - zoom (or the mouse wheel), E end day, T town, C centre, Space go.

signal battle_requested(request: Dictionary)
signal run_closed  ## the player dismissed the run-over screen
signal quit_requested  ## "Main menu" from the pause menu (the run is saved; Continue resumes it)

## Layout (docs/UI.md): top strip, map on the floor, right column (hero card, minimap, actions),
## context card under the map. Sizes in canvas px at 1280x800.
const SIDE_W := 292.0
const TOP_H := 54.0      # top strip (incl. its top margin)
const BOTTOM_H := 64.0   # context card (incl. its bottom margin)
const GAP := 10.0        # between cards in the right column
const PAD_X := 18.0      # floor margin left / right of the map and between map and column
const PAD_Y := 7.0       # floor margin above / below the map
const GUIDE_MAP := 5      # data/guide.json section opened from the map ("The map")
const STEP_TIME := 0.11  # s per tile; the hero toy hops once per tile
const HOP_PX := 7.0       # hop height
const SCROLL_SPEED := 900.0
const SCROLL_EASE := 14.0  # how fast scrolling reaches full speed / stops (1/s)
## Zoom goes by levels ZOOM_STEP^k (k = ZOOM_LEVELS.x .. y): a level's toy sprites are scaled once,
## and the next level up and down are scaled ahead on worker threads, so the map is crisp right away.
const ZOOM_STEP := 1.15    # per wheel notch / +- key
const ZOOM_LEVELS := Vector2i(-5, 3)
const ZOOM_MIN := 0.4972   # ZOOM_STEP^-5
const ZOOM_MAX := 1.5209   # ZOOM_STEP^3
const ZOOM_EASE := 16.0    # how fast the zoom reaches its target (1/s)
const STICK_DEADZONE := 0.5

var run: RunState
var view: MapView
var _cam := Vector2.ZERO
var _area: Control  ## the whole screen: the map runs under the panels
## The part of the screen no panel covers (screen coords): the camera centres and clamps on it.
var _free := Rect2()
## Arrow-key / stick scrolling eases in and out (px/s).
var _scroll_vel := Vector2.ZERO
## World rect the map last drew (the view grown by REDRAW_MARGIN): moving the camera inside it only
## moves the map node, without redrawing every tile and toy.
var _drawn := Rect2()
## Map zoom (view scale): eased toward _zoom_target, keeping the world point under _zoom_anchor (screen)
## in place. The map redraws (crisp toys at the new scale) once it settles.
var zoom := 1.0
var _zoom_target := 1.0
var _zoom_anchor := Vector2.ZERO
var _zoom_world := Vector2.ZERO
const REDRAW_MARGIN := MapView.T * 40  # the maps are small (36 tiles): in practice, all of it at once
var _res_label: ResourceBar
var _day_label: Label
var _time_label: Label
var _day_pips: Pips
var _days_left_label: Label
var _hero_card: HeroCard
var _minimap: Minimap
var _toasts: Toasts
var _hover_label: Label
var _hint_label: Label
var _threat_badge: HBoxContainer
var _threat_tag: PanelContainer
var _threat_tag_label: Label
var _floor: FloorBg
var _btn_end_day: Button
var _btn_town: Button
var _event_idx := 0
var _busy := false
var _pad_mode := false
var _stick_cooldown := 0.0
var _dragging := false
var _planned_dest := Vector2i(-1, -1)
const END_DAY_GAP_MS := 500
var _last_end_day := -100000
var _last_say_key := ""   # key of the newest message (see _say)
var _sent_units := {}      # unit -> count in the caravan the newest message is about
var _messages: Array[String] = []
var _args: Dictionary = {}


func _ready() -> void:
	InputSetup.ensure()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_ui()
	view.draw.connect(_prefetch_zoom_neighbours, CONNECT_DEFERRED)  # each full map redraw (new toys explored)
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
	view.cursor = run.hero.pos
	_planned_dest = Vector2i(-1, -1)
	_messages.clear()
	if resumed:
		_say("Run resumed: week %d, day %d. %d days remain." % [run.week(), run.day_of_week(), maxi(0, run.days_left())])
	else:
		_say(intro_text(run))
	zoom = zoom_level(Settings.current.map_zoom)
	_zoom_target = zoom
	_drawn = Rect2()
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
			_pan(-event.relative / zoom)
		elif not _pad_mode or event.relative.length() > 2.0:
			_pad_mode = false
			view.show_cursor = false
			_hover(_tile_at(event.position))
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT or event.button_index == MOUSE_BUTTON_MIDDLE:
			_dragging = event.pressed
		elif event.pressed and (event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			zoom_by(ZOOM_STEP if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / ZOOM_STEP, event.position)
		elif event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			_pad_mode = false
			view.show_cursor = false
			if _area.get_global_rect().has_point(event.position):
				_click_tile(_tile_at(event.position))
	elif event is InputEventJoypadButton or event is InputEventJoypadMotion:
		if event is InputEventJoypadButton or absf(event.axis_value) > STICK_DEADZONE:
			_set_pad_mode(true)

	# Gamepad: the triggers zoom (around the cursor tile in pad mode).
	for t: Array in [[JOY_AXIS_TRIGGER_RIGHT, ZOOM_STEP], [JOY_AXIS_TRIGGER_LEFT, 1.0 / ZOOM_STEP]]:
		if InputSetup.trigger_pulled(event, t[0]):
			var at := _free.get_center()
			if _pad_mode:
				at = view.get_global_transform_with_canvas() * MapView.tile_center(view.cursor)
			zoom_by(t[1], at)
	if event is InputEventKey and event.pressed and not event.echo \
			and event.keycode in [KEY_EQUAL, KEY_PLUS, KEY_KP_ADD, KEY_MINUS, KEY_KP_SUBTRACT]:
		var zin: bool = event.keycode in [KEY_EQUAL, KEY_PLUS, KEY_KP_ADD]
		zoom_by(ZOOM_STEP if zin else 1.0 / ZOOM_STEP, _free.get_center())
	if event.is_action_pressed("map_menu"):
		get_viewport().set_input_as_handled()
		_open_menu()
	elif event.is_action_pressed("guide"):
		get_viewport().set_input_as_handled()
		GuideDialog.open(self, GUIDE_MAP)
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
		var want := scroll.limit_length(1.0) * SCROLL_SPEED
		_scroll_vel = _scroll_vel.lerp(want, 1.0 - exp(-delta * SCROLL_EASE))
		if want == Vector2.ZERO and _scroll_vel.length() < 20.0:
			_scroll_vel = Vector2.ZERO
		if _scroll_vel != Vector2.ZERO:
			_pan(_scroll_vel * delta / zoom)
	if zoom != _zoom_target:
		zoom = lerpf(zoom, _zoom_target, 1.0 - exp(-delta * ZOOM_EASE))
		if absf(zoom - _zoom_target) < 0.002:
			zoom = _zoom_target
		_keep_zoom_anchor()
		if zoom == _zoom_target:
			_zoom_settled()


## Moves the camera by `world` px. While a zoom eases in, the point it zooms around moves along
## (the zoom sets the camera from it each frame, which made scrolling stop until the zoom ended).
func _pan(world: Vector2) -> void:
	_cam += world
	if zoom != _zoom_target:
		_zoom_world += world
	_apply_camera()


## Zooms by `factor` around `screen_pos` (the mouse; the free area's centre for keys), eased.
func zoom_by(factor: float, screen_pos: Vector2) -> void:
	var target := zoom_level(_zoom_target * factor)
	if is_equal_approx(target, _zoom_target):
		return
	_zoom_target = target
	_zoom_anchor = screen_pos
	_zoom_world = view.get_global_transform_with_canvas().affine_inverse() * screen_pos


## Instant zoom (no easing), e.g. restoring the saved one.
func set_zoom(z: float) -> void:
	zoom = zoom_level(z)
	_zoom_target = zoom
	_apply_camera()
	_zoom_settled()


## The zoom level nearest z.
static func zoom_level(z: float) -> float:
	var k := clampi(roundi(log(maxf(z, 0.01)) / log(ZOOM_STEP)), ZOOM_LEVELS.x, ZOOM_LEVELS.y)
	return pow(ZOOM_STEP, k)


func _keep_zoom_anchor() -> void:
	# view.position = free centre - cam * zoom, and the anchor's world point must stay under the anchor.
	_cam = (_free.get_center() - _area.global_position - (_zoom_anchor - _area.global_position)) / zoom + _zoom_world
	_apply_camera()


func _zoom_settled() -> void:
	_drawn = Rect2()  # redraw at the new scale: toys pick their pixel size from it
	_apply_camera()
	view.redraw_overlay()
	if not is_equal_approx(Settings.current.map_zoom, zoom):
		Settings.current.map_zoom = zoom
		Settings.current.save()


## The day ribbon: centred over the map area, but never over the resource amounts (big numbers once
## overlapped the ichor count).
func _place_ribbon() -> void:
	var ribbon: Control = get_node_or_null("Day")
	var top: Control = get_node_or_null("Top")
	if ribbon == null or top == null or _res_label == null:
		return
	ribbon.size = ribbon.get_combined_minimum_size() + Vector2(40, 0)
	var res_end := top.position.x + 16.0 + _res_label.get_combined_minimum_size().x + 16.0
	ribbon.position = Vector2(maxf(((size.x - SIDE_W - PAD_X) - ribbon.size.x) / 2.0, res_end), 3)


## Scales the toys for the next zoom level in and out ahead of time (worker threads).
func _prefetch_zoom_neighbours() -> void:
	for f: float in [ZOOM_STEP, 1.0 / ZOOM_STEP]:
		if zoom * f <= ZOOM_MAX * 1.001 and zoom * f >= ZOOM_MIN * 0.999:
			view.prefetch_scale(f)


func _set_pad_mode(on: bool) -> void:
	if _pad_mode == on:
		return
	_pad_mode = on
	InputHints.set_pad(on)
	view.show_cursor = on
	if on and not run.map.in_bounds(view.cursor):
		view.cursor = run.hero.pos
	view.redraw_overlay()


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
	var half := _free.size / 2.0 / zoom - Vector2(MapView.T * 2, MapView.T * 2)
	_cam.x = clampf(_cam.x, c.x - half.x, c.x + half.x) if half.x > 0 else c.x
	_cam.y = clampf(_cam.y, c.y - half.y, c.y + half.y) if half.y > 0 else c.y
	_apply_camera()


func _tile_at(screen_pos: Vector2) -> Vector2i:
	return MapView.pixel_to_tile(view.get_global_transform_with_canvas().affine_inverse() * screen_pos)


var _hovered := Vector2i(-99, -99)


func _hover(p: Vector2i) -> void:
	if p == _hovered and p == view.cursor:
		return  # same tile: nothing to redraw (a full map redraw per mouse move made scrolling stutter)
	_hovered = p
	view.cursor = p
	_show_context(p)
	view.redraw_overlay()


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
	_show_context(p)
	_hint_label.text = ("Reachable today" if days == 0 else "%d more day%s to get there" % [days, "" if days == 1 else "s"]) \
		+ ("   ·   A again to go   ·   B cancel" if _pad_mode else "   ·   click again to go")
	view.redraw_overlay()


func _days_needed(costs: Array[int]) -> int:
	var total: int = costs[-1]
	if total <= run.hero.move_points:
		return 0
	return ceili(float(total - run.hero.move_points) / run.hero.daily_move())


func _clear_plan() -> void:
	_planned_dest = Vector2i(-1, -1)
	view.path = []
	view.path_costs = []
	view.redraw_overlay()


# --- Actions ------------------------------------------------------------------------

## One hop per tile: up and down (a sine arc), leaning forward on the way up and back on the way down.
func _hop_phase(t: float) -> void:
	view.hero_hop = sin(t * PI) * HOP_PX if t < 1.0 else 0.0
	view.hero_lean = sin(t * TAU) * 0.08 if t < 1.0 else 0.0
	view.redraw_overlay()


func _go(dest: Vector2i) -> void:
	if not _can_input():
		return
	_busy = true
	var mp_before := run.hero.move_points
	# How the objects along the way look now: they keep that look until the hero gets there.
	var before := {}
	var planned := run.path_to(dest)
	for q: Vector2i in (planned["path"] if not planned.is_empty() else []):
		var o := run.map.object_at(q)
		before[q] = null if o == null else MapObject.new(o.id, o.kind, o.pos, o.data.duplicate(true))
	run.move_hero(dest)
	view.ghosts = {}
	for q in before:
		var now := run.map.object_at(q)
		var was: MapObject = before[q]
		if (now == null) != (was == null) or (now != null and (now.kind != was.kind or now.data != was.data)):
			view.ghosts[q] = was
	var steps: Array[Vector2i] = []
	for i in range(_event_idx, run.events.size()):
		if run.events[i]["type"] == "step":
			steps.append(run.events[i]["pos"])
	# The walk already happened in the logic (fog lifted, pickups taken): one map redraw now, then only
	# the overlay (hero) moves along the steps.
	view.queue_redraw()
	# The planned path keeps its colours from before the walk; each dot goes as the hero reaches it.
	if not view.path.is_empty() and view.path[0] == MapView.pixel_to_tile(view.hero_draw_pos):
		view.path_mp = mp_before
	else:
		view.path = []  # the walk doesn't follow the plan shown: drop it rather than mislead
		view.path_costs = []
	view.path_walked = 0
	for p in steps:
		var tw := create_tween()
		Audio.play("hero_step")
		tw.tween_property(view, "hero_draw_pos", MapView.tile_center(p), STEP_TIME)
		tw.parallel().tween_method(_hop_phase, 0.0, 1.0, STEP_TIME)
		await tw.finished
		if view.ghosts.has(p):  # the hero is there: the pickup / flag happens now
			view.ghosts.erase(p)
			view.queue_redraw()
		view.path_walked += 1
		_follow_hero(p)
	_hop_phase(1.0)
	if not view.ghosts.is_empty():
		view.ghosts = {}
		view.queue_redraw()
	view.path_mp = -1
	view.path_walked = 0
	view.hero_draw_pos = MapView.tile_center(run.hero.pos)
	var teleported := false
	for i in range(_event_idx, run.events.size()):
		teleported = teleported or run.events[i]["type"] == "teleport"
	if teleported:
		_follow_hero(run.hero.pos)
		view.queue_redraw()  # new ground uncovered over there
	if run.hero.pos == dest or teleported:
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
	# Half a second between two end days: a doubled click / key press ended two days at once.
	var now := Time.get_ticks_msec()
	if now - _last_end_day < END_DAY_GAP_MS:
		return
	_last_end_day = now
	run.end_day()
	if _planned_dest.x >= 0:
		var res := run.path_to(_planned_dest)
		if not res.is_empty():
			view.path_costs = res["costs"]
	_process_events()


func _open_menu() -> void:
	var d := Dialog.open(self, "Paused", "Your run is saved automatically after every move.",
		["Resume", "Settings", "Guide", "Abandon run", "Save and exit to menu"])
	d.chosen.connect(func(i: int) -> void:
		if i == 1:
			SettingsDialog.open(self)
		elif i == 2:
			GuideDialog.open(self, GUIDE_MAP)
		elif i == 3:
			_confirm_abandon()
		elif i == 4:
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
## Which sound a run event makes ("" = none). new_week replaces new_day's dice that morning.
func event_sound(e: Dictionary) -> String:
	match e["type"]:
		"pickup":
			match str(e["res"]):
				"gold": return "pickup_gold"
				"wood": return "pickup_wood"
				"ore": return "pickup_ore"
				_: return "pickup_gem"
		"flag_mine": return "flag_mine"
		"shrine", "oasis", "observatory": return "shrine"
		"teleport": return "learn_spell"
		"new_day": return "" if run.day > 1 and run.day_of_week() == 1 else "new_day"
		"new_week": return "new_week"
		"encounter": return "encounter"
		"level_up": return "level_up"
		"artifact": return "artifact"
		"units_joined", "caravan_arrived", "bog_feeds", "gravedigger", "egg_hatched", "egg_grew": return "units_joined"
		"elite_loot": return "pickup_gold"
		"learn_spell": return "learn_spell"
		"chest_xp": return "chest"
		"backed_off", "retreated": return "back_off"
		# run_over: silent; every run ends in a battle, whose end card already played the jingle.
	return ""


## The first message of a run: who the Warlord is, where, and how long.
static func intro_text(r: RunState) -> String:
	var f: MapObject = r.map.objects.get(r.fortress_id)
	var where := " to the " + AdventureMap.direction_word(r.hero.pos, f.pos) if f != null else ""
	var w := r.warlord()
	var who := "The Warlord" if w.is_empty() else "%s, the Warlord (%s)," % [w["name"], Warlords.archetype(w["archetype"])["title"]]
	var txt := "Week 1, day 1. %s waits in the fortress%s; %d days remain. Take the relic near the fortress, or the Warlord will." % [
		who, where, r.days_left()]
	var b: Dictionary = MapGenerator.biome_data()["biomes"].get(r.map.biome, {})
	if not b.is_empty():
		txt += " This land: %s. %s" % [b["name"], b["twist_text"]]
	return txt


func _warlord_line() -> String:
	var w := run.warlord()
	if w.is_empty():
		return ""
	return "\n\n%s\nKill the Warlord to win: the whole army breaks." % Warlords.describe(w)


## "5 Levies, 1 Outrider".
static func units_text(units: Dictionary) -> String:
	var parts := []
	for u in units:
		var n := int(units[u])
		var nm := UnitDB.get_type(u).name
		parts.append("%d %s" % [n, UiKit.plural(nm) if n > 1 else nm])
	return ", ".join(parts)


func _process_events() -> void:
	var encounter := false
	var visit := -1
	var finished := false
	var choice := false
	var week := -1     # a new week began in this batch: its news go on the week card, not the toasts
	var news := []
	var note := func(msg: String) -> void:
		if week >= 0:
			news.append(msg)
			_messages.append(msg)  # still in the message log
		else:
			_say(msg)
	while _event_idx < run.events.size():
		var e: Dictionary = run.events[_event_idx]
		_event_idx += 1
		var snd := event_sound(e)
		if snd != "":
			Audio.play(snd)
		match e["type"]:
			"pickup":
				_say("Found %d %s%s." % [e["amount"], e["res"], " in a treasure chest" if e.get("chest", false) else ""])
			"flag_mine":
				_say("You claim the %s mine (+%d %s per day)." % [e["res"], run.mine_income(e["res"]), e["res"]])
			"shrine":
				_say("The shrine grants +%d %s." % [e["amount"], e["stat"]])
			"teleport":
				_say("The portal whisks your hero away.")
			"oasis":
				_say("The oasis refreshes your troops: +%d movement." % e["amount"])
			"observatory":
				_say("From the observatory you chart the land around.")
				view.queue_redraw()
			"new_day":
				_day_transition(run.day > 1 and run.day_of_week() == 1)
				_say("Day %d (week %d). Income: %s. %d day(s) left." % [run.day_of_week(), run.week(), UiKit.cost_text(e["income"]), maxi(0, run.days_left())])
			"new_week":
				week = int(e["week"])
				_messages.append("A new week begins: creatures multiply.")
				if not run.warlord().is_empty():
					_messages.append(Warlords.taunt(week, run.warlord()["name"]))
			"no_move_points":
				_say("Your hero is out of movement for today.")
			"no_army":
				_say("Your hero has no army: recruit troops in town before fighting.")
			"encounter":
				encounter = true
			"visit_town", "visit_dwelling":
				visit = e["object"]
			"level_up":
				var st := str(e.get("stat", ""))
				_say("Your hero reaches level %d!%s" % [e["level"], "" if st == "" else " %s." % Hero.data()["level_up_stats"][st]["name"]])
			"choice":
				choice = true
			"artifact":
				var a := Artifacts.get_def(e["artifact"])
				_say("You found the %s (%s): %s." % [a["name"], a["rarity"], Artifacts.describe(a["id"])])
			"artifact_left":
				_say("You leave the %s where it lies." % Artifacts.get_def(e["artifact"])["name"])
			"elite_loot":
				_say("The %s guard leaves rich spoils: +%d gold." % [Elites.get_def(e["elite"])["name"].to_lower(), e["gold"]])
			"gravedigger":
				if e["joined"]:
					_say("Gravedigger's Ring: %d Skeletons rise from the slain and join you." % e["count"])
				else:
					_say("Gravedigger's Ring: %d Skeletons rise, but your army has no free slot for them." % e["count"])
			"egg_warm":
				_say("The Dragon Egg grows warm: %d more won battle%s and it hatches." % [e["left"], "" if e["left"] == 1 else "s"])
			"egg_full":
				_say("The Dragon Egg cracks, but your army has no free slot: it waits for room.")
			"egg_hatched":
				var hn: String = UnitDB.get_type(e["unit"]).name
				_say("The Dragon Egg hatches: %s joins your army!" % ("a " + hn) if e["count"] == 1 else "The Dragon Egg hatches: %d %s join your army!" % [e["count"], UiKit.plural(hn)])
			"egg_grew":
				if e["joined"]:
					note.call("Your brood grows: %d more %s." % [e["count"], UnitDB.get_type(e["unit"]).name if e["count"] == 1 else UiKit.plural(UnitDB.get_type(e["unit"]).name)])
				else:
					note.call("A new %s hatched, but your army has no free slot for it." % UnitDB.get_type(e["unit"]).name)
			"first_aid":
				_say("First Aid: %d of your fallen troops are patched up and rejoin." % e["count"])
			"bleed":
				_say("The Bloodblade drinks its due: %d of your troops are lost." % e["count"])
			"days_gained":
				_say("The %s slows time: the Warlord marches %d days later." % [Artifacts.get_def(e["artifact"])["name"], e["days"]])
			"bog_feeds":
				var bn := UiKit.plural(UnitDB.get_type(e["unit"]).name) if e["count"] > 1 else UnitDB.get_type(e["unit"]).name
				if e["joined"]:
					_say("The bog feeds: %d %s rise from the slain and join your army." % [e["count"], bn])
				else:
					_say("The bog feeds: %d %s rise, but your army has no free slot for them." % [e["count"], bn])
			"garrison":
				note.call("Garrisons: your %d mine%s send %d %s to the town." % [e["mines"], "" if e["mines"] == 1 else "s",
					e["count"], UiKit.plural(UnitDB.get_type(e["unit"]).name)])
			"units_joined":
				var nm := UiKit.plural(UnitDB.get_type(e["unit"]).name)
				if e["joined"]:
					note.call("%d %s answer the %s and join your army." % [e["count"], nm, Artifacts.get_def(e["artifact"])["name"]])
				else:
					note.call("%d %s came, but your army has no free slot for them." % [e["count"], nm])
			"learn_spell":
				if e.get("source", "") == "guild":
					var gs := Spells.get_def(e["spell"])
					_say("You learn %s (%s)." % [gs["name"], Spells.school_name(gs["school"])])
				elif e["spell"] != "":
					var sp := Spells.get_def(e["spell"])
					_say("The Mage Tower teaches you %s (%s). Your mana is restored." % [sp["name"], Spells.school_name(sp["school"])])
				else:
					_say("The Mage Tower has nothing new to teach, but your mana is restored.")
			"caravan_sent":
				_caravan_sent(e)
			"caravan_arrived":
				note.call("The caravan arrives: %s join your army." % units_text(e["units"]))
			"caravan_waiting":
				note.call("The caravan with %s waits: your army has no free slot for them." % units_text(e["units"]))
			"chest_xp":
				_say("Your hero studies the chest's contents: +%d XP." % e["amount"])
			"level_reward":
				_say("Your hero gains %s." % reward_name(e["reward"]))
			"backed_off":
				_say("You think better of it and step back.")
				view.hero_draw_pos = MapView.tile_center(run.hero.pos)
			"retreated":
				_say("You flee back to town. Your army is lost and two days pass: recruit in town before fighting again.")
				view.hero_draw_pos = MapView.tile_center(run.hero.pos)
				_center_on(run.hero.pos)
			"run_over":
				finished = true
	_refresh()
	# No card when the week starts with the Warlord's march: the final battle is all that's left.
	var march := encounter and str(run.pending.get("kind", "")) == "warlord_march"
	if week >= 0 and not finished and not march:
		var card := WeekCard.open(self, run, week, news)
		card.closed.connect(_after_events.bind(false, encounter, choice, visit))
		return
	_after_events(finished, encounter, choice, visit)


## What follows a batch of events: the end of the run, an encounter, a choice or a visit.
func _after_events(finished: bool, encounter: bool, choice: bool, visit: int) -> void:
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
		d = Dialog.open(self, "Level %d!" % c["level"], "Choose a skill:\n\n" + "\n".join(lines), names)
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
		text = "%s block your way." % monster_text(o.data)
		if str(o.data.get("elite", "")) != "":
			text += "\nElite: %s. Beat them for extra gold." % Elites.describe(o.data["elite"])
		text += "\n\n" + threat_text(run.threat(o.id))
	elif p["kind"] == "fortress":
		title = "The Warlord's fortress"
		text = "You storm the Warlord's fortress. Win, and the run is yours."
		text += _warlord_line()
		text += _relic_line(p.get("relic", ""))
	else:
		title = "The Warlord marches!"
		text = "Time is up. The Warlord's host has come for you. This is the final battle."
		text += _warlord_line()
		text += _relic_line(p.get("relic", ""))
	var options := ["Fight", "Quick combat"]
	if run.can_back_off():
		options.append("Back off")
	var d := Dialog.open(self, title, text, options)
	d.chosen.connect(_on_encounter_choice)


## "Threat: Hard — you'd win about half the time, losing ~40% of your army."
## "A pack of Wolves (10–19)" or "A pack of Wolves (10–19) with a few Goblins (1–4)".
static func monster_text(data: Dictionary) -> String:
	var parts := []
	var groups := [{"unit": data["unit"], "count": data["count"]}]
	groups.append_array(data.get("extra", []))
	for g: Dictionary in groups:
		parts.append("%s %s (%s)" % [UiKit.count_word(int(g["count"])), UiKit.plural(UnitDB.get_type(g["unit"]).name),
			UiKit.count_range(int(g["count"]))])
	var txt: String = parts[0]
	for i in range(1, parts.size()):
		txt += " with " + str(parts[i]).to_lower()
	return txt


static func threat_text(t: Dictionary) -> String:
	if t.is_empty():
		return ""
	return "Threat: %s — %s." % [t["rating"], threat_odds(t)]


## "you'd win about 50% of the time, losing ~40% of your army"
static func threat_odds(t: Dictionary) -> String:
	if t.is_empty():
		return ""
	var win := roundi(float(t["win"]) * 100)
	var odds := "you'd almost surely lose" if win == 0 else ("you'd win about %d%% of the time" % win if win < 100 else "you should win")
	return "%s, losing ~%d%% of your army" % [odds, roundi(minf(1.0, float(t["loss"])) * 100)]


## Shows the threat badge for a rating ({} hides it).
func _set_threat(t: Dictionary) -> void:
	_threat_badge.visible = not t.is_empty()
	if t.is_empty():
		return
	var rating := str(t["rating"])
	_threat_tag.add_theme_stylebox_override("panel", UiTheme.box("tag_" + rating.to_lower(), 5, 0, Vector4(8, 2, 8, 3)))
	_threat_tag_label.text = rating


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
		var enemy_title: String = run.warlord().get("name", "The Warlord")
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


func _say(msg: String, key := "") -> void:
	if key != "" and key == _last_say_key and not _messages.is_empty():
		_messages[-1] = msg
	else:
		_messages.append(msg)
	_last_say_key = key
	if _toasts != null:
		_toasts.add(msg, key)


## Units bought into one caravan (same day, same arrival) share one message, updated per purchase.
func _caravan_sent(e: Dictionary) -> void:
	var key := "caravan:%d:%d" % [run.day, int(e["arrive"])]
	if key != _last_say_key:
		_sent_units = {}
	_sent_units[e["unit"]] = int(_sent_units.get(e["unit"], 0)) + int(e["count"])
	_say("A caravan leaves town with %s: it reaches your hero on day %d." % [units_text(_sent_units), e["arrive"]], key)


## The context card under the map: what is at `p`, and what pressing / clicking does.
func _show_context(p: Vector2i) -> void:
	_hover_label.text = _describe_tile(p)
	var seen := run.map.object_at(p) if run.map.in_bounds(p) and run.map.is_explored(p) else null
	_set_threat(run.threat(seen.id) if seen != null and seen.kind == "monster" else {})
	var hint := ""
	if run.map.in_bounds(p) and run.map.is_explored(p):
		for c in run.caravans():
			if run.caravan_tile(c) == p:
				_hover_label.text = "Caravan: %s, reaches your hero on day %d" % [units_text(c["units"]), int(c["arrive"])]
		if p == run.hero.pos:
			var o := run.map.object_at(p)
			hint = "Your hero" + (("   ·   %s to recruit" % ("A" if _pad_mode else "click")) if o != null and (o.kind == "town" or o.kind == "dwelling") else "")
		else:
			hint = ("A: plan a path   ·   B: back to the hero   ·   LT / RT: zoom" if _pad_mode else "Click to plan a path, click again to go   ·   right-drag to scroll, wheel to zoom")
	_hint_label.text = hint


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
				var th := run.threat(o.id)
				var el := str(o.data.get("elite", ""))
				return "%s%s — %s" % ["" if el == "" else Elites.get_def(el)["name"] + " elite: ", monster_text(o.data), threat_odds(th)]
			"mine":
				return "%s mine (%s) — +%d per day" % [o.data["res"].capitalize(), "yours" if o.data["owner"] == 0 else "unclaimed", run.mine_income(o.data["res"])]
			"resource":
				return "%d %s" % [o.data["amount"], o.data["res"]]
			"chest":
				return "Dragon's hoard: a heap of treasure (well guarded)" if o.data.get("hoard", false) else "Treasure chest"
			"portal":
				var other: MapObject = m.objects.get(int(o.data.get("to", -1)))
				return "Portal — steps you to its twin%s" % ("" if other == null or not m.is_explored(other.pos)
					else " (%s of here)" % AdventureMap.direction_word(o.pos, other.pos))
			"oasis":
				return "Oasis — +%d movement once a day%s" % [o.data["move"], " (used today)" if int(o.data.get("day", -1)) == run.day else ""]
			"observatory":
				return "Observatory — reveals the land around it%s" % (" — visited" if run.hero.visited.has(o.id) else "")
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
				var w := run.warlord()
				var who := "The Warlord's fortress" if w.is_empty() else "The fortress of %s, the Warlord (%s)" % [
					w["name"], Warlords.archetype(w["archetype"])["title"]]
				if run.warlord_relic() == "":
					return who
				return who + ". A relic lies somewhere on the map: leave it and the Warlord will carry it into battle."
	var g := m.guard_of(p)
	var terrain: String = AdventureMap.Terrain.keys()[m.terrain_at(p)].capitalize()
	var deco: String = ["", " (forest)", " (mountains)", " (rocks)"][m.deco[m.idx(p)]]
	var txt := ("Road" if m.is_road(p) else terrain) + deco
	if g >= 0:
		txt += " — guarded"
	return txt


# --- HUD ---------------------------------------------------------------------------

## Top bar tooltips for the "+N" after each resource: where tomorrow's income comes from.
static func income_tips(r: RunState) -> Dictionary:
	var tips := {}
	for p in r.income_sources():
		for res in p["income"]:
			if int(p["income"][res]) == 0:
				continue
			if not tips.has(res):
				tips[res] = "%s each new day:" % str(res).capitalize()
			tips[res] += "\n  %s: +%d" % [p["source"], int(p["income"][res])]
	return tips


func _refresh() -> void:
	if run == null:
		return
	_res_label.deltas = run.daily_income()
	_res_label.delta_tips = income_tips(run)
	_res_label.show_values(run.resources)
	_place_ribbon.call_deferred()  # wider amounts / income push it right (after the bar re-measures)
	var left := run.days_left()
	_day_label.text = "Week %d  ·  Day %d" % [run.week(), run.day_of_week()]
	_day_pips.set_filled(run.day_of_week())
	_days_left_label.text = ("Warlord marches in %d day%s" % [left, "" if left == 1 else "s"]) if left > 0 else "The Warlord marches!"
	_days_left_label.add_theme_color_override("font_color", Palette.CREAM if left > 5 else Color("#ffb09a"))
	_hero_card.show_hero(run)
	_update_minimap()
	var carts: Array[Vector2] = []
	for c in run.caravans():
		var tile := run.caravan_tile(c)
		if run.map.is_explored(tile):
			carts.append(MapView.tile_center(tile))
	if carts != view.caravan_pos:
		view.caravan_pos = carts
		view.redraw_overlay()
	if run.map.in_bounds(view.cursor):
		_show_context(view.cursor)
	view.queue_redraw()


func _update_minimap() -> void:
	var m := run.map
	var img := Image.create(m.width, m.height, false, Image.FORMAT_RGB8)
	for y in m.height:
		for x in m.width:
			var p := Vector2i(x, y)
			var c := Color("#6b4a2c")  # unexplored: the floor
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
	_minimap.map_size = Vector2i(m.width, m.height)
	_minimap.queue_redraw()


func _center_on(p: Vector2i) -> void:
	_cam = MapView.tile_center(p)
	_apply_camera()


func _follow_hero(p: Vector2i) -> void:
	var c := MapView.tile_center(p)
	var half := _free.size / 2.0 / zoom - Vector2(MapView.T * 3, MapView.T * 3)
	if absf(c.x - _cam.x) > half.x or absf(c.y - _cam.y) > half.y:
		_cam = _cam.lerp(c, 0.5)
		_apply_camera()


func _apply_camera() -> void:
	if run == null or _area == null:
		return
	var world := Vector2(run.map.width, run.map.height) * MapView.T
	var half := _free.size / 2.0 / zoom
	# A map smaller than the view (zoomed out) sits in its middle.
	_cam.x = world.x / 2.0 if world.x < 2.0 * half.x else clampf(_cam.x, half.x, world.x - half.x)
	_cam.y = world.y / 2.0 if world.y < 2.0 * half.y else clampf(_cam.y, half.y, world.y - half.y)
	view.scale = Vector2(zoom, zoom)
	view.position = (_free.get_center() - _area.position - _cam * zoom).round()
	_floor.origin = _area.position + view.position  # one floor: under the map and around the cards
	_floor.zoom = zoom
	if _minimap != null:
		_minimap.view_tiles = Rect2((_cam - half) / MapView.T, _free.size / zoom / MapView.T)
		_minimap.queue_redraw()
	var seen := Rect2(-view.position / zoom, _area.size / zoom)  # the whole screen, panels included
	if not _drawn.encloses(seen):
		_drawn = seen.grow(REDRAW_MARGIN)
		view.visible_rect = _drawn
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
	_floor = UiKit.floor_bg()
	add_child(_floor)
	_area = Control.new()
	_area.clip_contents = true
	_area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_area)
	view = MapView.new()
	_area.add_child(view)
	_toasts = Toasts.new()
	_toasts.name = "Toasts"
	add_child(_toasts)

	# Top strip: resources | (day ribbon, placed in _layout) | clock, menu.
	var top := UiKit.panel()
	top.name = "Top"
	top.add_theme_stylebox_override("panel", UiTheme.box("card", 14, UiTheme.CARD_PAD, Vector4(16, 6, 10, 6)))
	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 10)
	_res_label = ResourceBar.new(18)
	_res_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_res_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top_row.add_child(_res_label)
	_time_label = UiKit.label("", 15)
	_time_label.theme_type_variation = "Dim"
	_time_label.custom_minimum_size.x = 56
	_time_label.tooltip_text = "Play time this run"
	_time_label.mouse_filter = Control.MOUSE_FILTER_PASS
	_time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	top_row.add_child(_time_label)
	var menu := UiKit.button("Menu", _open_menu, 0, false)
	menu.icon = UiKit.icon_texture("menu", 18)
	InputHints.bind_tooltip(menu, "Save, settings, quit", InputHints.of("map_menu"))
	top_row.add_child(menu)
	top.add_child(top_row)
	add_child(top)

	var ribbon := UiKit.panel("RibbonNavy")
	ribbon.name = "Day"
	var rcol := VBoxContainer.new()
	rcol.add_theme_constant_override("separation", 0)
	var drow := HBoxContainer.new()
	drow.alignment = BoxContainer.ALIGNMENT_CENTER
	drow.add_theme_constant_override("separation", 8)
	drow.add_child(UiKit.icon("day", 20))
	_day_label = UiKit.label("", 17)
	_day_label.theme_type_variation = "Header"
	drow.add_child(_day_label)
	_day_pips = Pips.new(7, 4.5)
	drow.add_child(_day_pips)
	rcol.add_child(drow)
	_days_left_label = UiKit.label("", 13)
	_days_left_label.theme_type_variation = "Header"
	_days_left_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rcol.add_child(_days_left_label)
	ribbon.add_child(rcol)
	add_child(ribbon)

	# Right column: hero card, minimap, actions (main action bottom-right).
	var side := VBoxContainer.new()
	side.name = "Side"
	side.add_theme_constant_override("separation", GAP)
	_hero_card = HeroCard.new()
	_hero_card.open_hero.connect(_open_hero)
	side.add_child(_hero_card)
	var hero_btn := UiKit.button("", _open_hero, 0, false)
	InputHints.bind(hero_btn, "Hero & army", InputHints.of("map_hero"))
	hero_btn.icon = UiKit.icon_texture("army", 20)
	side.add_child(hero_btn)
	var mm := UiKit.panel()
	mm.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mm.add_theme_stylebox_override("panel", UiTheme.box("card", 14, UiTheme.CARD_PAD, Vector4(12, 12, 12, 12)))
	_minimap = Minimap.new()
	_minimap.jump.connect(func(world: Vector2) -> void:
		_cam = world
		_apply_camera())
	mm.add_child(_minimap)
	side.add_child(mm)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", GAP)
	_btn_town = UiKit.button("", _open_town, 0, false)
	InputHints.bind(_btn_town, "Town", InputHints.of("map_town"))
	_btn_town.icon = UiKit.icon_texture("town", 22)
	_btn_end_day = UiKit.button("", _end_day, 0, false)
	InputHints.bind(_btn_end_day, "End day", InputHints.of("map_end_day"))
	_btn_end_day.icon = UiKit.icon_texture("day", 22)
	_btn_end_day.theme_type_variation = "RedButton"
	for b in [_btn_town, _btn_end_day]:
		b.custom_minimum_size.y = 46
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		actions.add_child(b)
	side.add_child(actions)
	add_child(side)

	# Context card under the map.
	var bottom := UiKit.panel()
	bottom.name = "Bottom"
	bottom.add_theme_stylebox_override("panel", UiTheme.box("card", 14, UiTheme.CARD_PAD, Vector4(16, 9, 16, 9)))
	var bcol := VBoxContainer.new()
	bcol.add_theme_constant_override("separation", 0)
	bcol.alignment = BoxContainer.ALIGNMENT_CENTER
	var hrow := HBoxContainer.new()
	hrow.add_theme_constant_override("separation", 6)
	# Threat badge (monsters only): warning icon + a tag coloured by the rating.
	_threat_badge = HBoxContainer.new()
	_threat_badge.name = "ThreatBadge"
	_threat_badge.add_theme_constant_override("separation", 4)
	_threat_badge.add_child(UiKit.icon("threat", 20))
	_threat_tag = PanelContainer.new()
	_threat_tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_threat_tag_label = UiKit.label("", 12, Palette.CREAM)
	_threat_tag_label.add_theme_font_override("font", UiTheme.font(650))
	_threat_tag.add_child(_threat_tag_label)
	_threat_badge.add_child(_threat_tag)
	_threat_badge.visible = false
	hrow.add_child(_threat_badge)
	_hover_label = UiKit.label("", 16)
	_hover_label.add_theme_font_override("font", UiTheme.font(600))
	_hover_label.clip_text = true
	_hover_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hrow.add_child(_hover_label)
	bcol.add_child(hrow)
	_hint_label = UiKit.label("", 13)
	_hint_label.theme_type_variation = "Dim"
	_hint_label.clip_text = true
	bcol.add_child(_hint_label)
	bottom.add_child(bcol)
	add_child(bottom)


func _layout() -> void:
	if _area == null:
		return
	var w := size.x
	var h := size.y
	var top: Control = get_node("Top")
	top.position = Vector2(PAD_X, PAD_Y)
	top.size = Vector2(w - 2 * PAD_X, TOP_H - PAD_Y)
	_place_ribbon()
	var side: Control = get_node("Side")
	side.position = Vector2(w - SIDE_W - PAD_X, TOP_H + PAD_Y)
	side.size = Vector2(SIDE_W, h - TOP_H - 2 * PAD_Y)
	var map_w := w - SIDE_W - 3 * PAD_X
	var bottom: Control = get_node("Bottom")
	bottom.position = Vector2(PAD_X, h - BOTTOM_H)
	bottom.size = Vector2(map_w, BOTTOM_H - PAD_Y)
	_free = Rect2(Vector2(PAD_X, TOP_H + PAD_Y), Vector2(map_w, h - TOP_H - BOTTOM_H - 2 * PAD_Y))
	_area.position = Vector2.ZERO
	_area.size = Vector2(w, h)
	_drawn = Rect2()  # new size: draw again
	_toasts.position = _free.position + Vector2(_free.size.x - 320, 10)
	_toasts.size = Vector2(310, 0)
	_apply_camera()
