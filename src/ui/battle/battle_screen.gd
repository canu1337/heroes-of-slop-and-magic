class_name BattleScreen
extends Control
## Battle screen: renders a Battle, plays back its event log, takes mouse/touch/gamepad input.
##
## To start a battle from elsewhere: set BattleScreen.request, change scene to battle_screen.tscn,
## listen to `finished`. With no request (dev mode) a random battle is generated.
## request = {armies: [a0, a1], heroes: [h0, h1], seed: int, ai_sides: [1], titles: ["You", "Wolves"]}
##
## Dev command-line args (after `--`):
##   --seed=N  --autoplay  --speed=0..3  --hover=c,r  --pad
##   --screenshot=/abs/path.png  --shot-after=SECONDS  --quit-after=SECONDS
##   --click=c,r[,dx,dy]  real OS-level mouse click on a hex (dx,dy: offset in hex radii), then screenshot
##   --spellbook (open it before the shot)  --aim=SPELL_ID (aim a spell before the shot; combine with --hover)

signal finished(result: Dictionary)

## Boss HP the card shows: synced to the logic when playback is caught up (and at the start),
## moved by each played hit in between (the logic is already at the end of the action). -1 = not yet synced.
var _boss_shown_hp := -1
const ROT_COLOR := Color("#9acd32")
const STEP_TIME := 0.11
const ATTACK_TIME := 0.32
const AI_THINK := 0.3
const SPEEDS: Array[float] = [1.0, 2.0, 4.0, 0.0]
const SPEED_NAMES: Array[String] = ["1x", "2x", "4x", "Instant"]
const STICK_DEADZONE := 0.5
const TURN_CARDS := 10

static var request: Dictionary = {}

var battle: Battle
var ai_sides: Array = [1]
var titles: Array = ["Your army", "Enemy"]
var heroes: Array = [null, null]
var auto_play := false
var speed_idx := 0

var _busy := false
var _event_idx := 0
var _legal: Array[Dictionary] = []
var _reach: Dictionary = {}
var _candidate: Dictionary = {}
var _hover_stack: BattleStack = null
var _pad_mode := false
var _pad_dir := Vector2.ZERO
## Last mouse position in field-local coordinates.
var _mouse_local := Vector2(-9999, -9999)
var _stick_cooldown := 0.0
var _cursor_anchor_x := -1.0
var _log_lines: Array[String] = []
const LOG_MAX := 2000  # the whole battle, for the log view (L / R3)
var _log_view: Control
var _log_rows: VBoxContainer
var _log_scroll: ScrollContainer
var _retreat_armed := 0.0
var _args: Dictionary = {}
var _request: Dictionary = {}
## Spell being aimed ("" = none) and the spellbook overlay.
var _spell_mode := ""
var _spellbook: Control
var _spell_rows: VBoxContainer

var field: BattleField
var _top_bar: HBoxContainer
var _round_label: Label
## The Warlord's card (under the enemy hero card), only in boss battles.
var _boss_panel: PanelContainer
var _boss_name: Label
var _boss_hp: StatBar
var _boss_next: Label
var _hero_cards: Array[BattleHeroCard] = []
var _unit_card: UnitCard
var _preview_label: Label
var _preview_sub: Label
var _log_label: Label
var _btn_wait: Button
var _btn_defend: Button
var _btn_retreat: Button
var _btn_auto: Button
var _btn_speed: Button
var _btn_spells: Button
var _end_overlay: Control
var _end_label: Label
var _end_title: Label
var _end_losses: HBoxContainer  ## one column per side: its losses, one unit per row
var _preview_panel: PanelContainer
var _actions: GridContainer


## A battle ignores field clicks this long after it opens: the click (or its bounce) that chose
## "Fight" in the map's encounter dialog must not give the first stack an order.
const START_CLICK_GRACE_MS := 350
var _clicks_from := 0


func _ready() -> void:
	_clicks_from = Time.get_ticks_msec() + START_CLICK_GRACE_MS
	InputSetup.ensure()
	UiTheme.apply(get_window())
	Audio.music("battle")
	_request = request
	request = {}
	speed_idx = clampi(Settings.current.battle_speed, 0, SPEEDS.size() - 1)  # dev --speed overrides
	if _request.is_empty():
		_parse_args()  # dev options only when run standalone
	_build_ui()
	resized.connect(_layout)
	_start(_request if not _request.is_empty() else _dev_request())
	if _args.has("screenshot"):
		_take_screenshot_later(_args["screenshot"], float(_args.get("shot-after", "1.5")))
	if _args.has("quit-after"):
		get_tree().create_timer(float(_args["quit-after"])).timeout.connect(get_tree().quit)


func _start(req: Dictionary) -> void:
	battle = Battle.new()
	heroes = req.get("heroes", [null, null])
	battle.setup(req["armies"], heroes, int(req.get("seed", 0)))
	ai_sides = req.get("ai_sides", [1])
	titles = req.get("titles", ["Your army", "Enemy"])
	field.terrain = BattlefieldArt.normalize(str(req.get("terrain", "")))
	field.background = BattlefieldArt.background(field.terrain)
	field.bind(battle)
	_event_idx = battle.events.size()
	_log_lines.clear()
	_log("Battle begins!")
	_end_overlay.visible = false
	_boss_shown_hp = battle.boss.total_hp() if battle.boss != null else -1
	_refresh_side_panels()
	_layout()
	_advance()


# --- Turn loop -----------------------------------------------------------------

func _speed() -> float:
	return SPEEDS[speed_idx]


func _scaled(t: float) -> float:
	var s := _speed()
	return 0.0 if s <= 0.0 else t / s


func _is_ai_turn() -> bool:
	return battle.current != null and (auto_play or ai_sides.has(battle.current.side))


func _advance() -> void:
	while true:
		_refresh_hud()
		if battle.is_over():
			_busy = false
			_show_end()
			return
		if not _is_ai_turn():
			_busy = false
			_begin_player_turn()
			_refresh_hud()
			return
		_busy = true
		_clear_highlights()
		var think := _scaled(AI_THINK)
		if think > 0.0:
			await get_tree().create_timer(think).timeout
		else:
			await get_tree().process_frame
		if battle.is_over() or not _is_ai_turn():
			continue
		battle.perform(BattleAI.choose_action(battle))
		await _play_new_events()


func _do(action: Dictionary) -> void:
	if _busy or action.is_empty() or battle.is_over():
		return
	_busy = true
	_clear_highlights()
	if action["type"] == Battle.Act.CAST:
		if battle.current.side == 0:
			Settings.current.note_spell(action["spell"])  # the hero card's quick casts follow what you use
		_spell_mode = ""
		field.spell_targets = {}
	if not battle.perform(action):
		push_warning("Illegal action from UI: %s" % action)
	await _play_new_events()
	_advance()


func _begin_player_turn() -> void:
	_legal = battle.get_legal_actions()
	_reach = battle.reachable(battle.current)
	field.reach = {}
	for p in _reach:
		field.reach[p] = true
	field.targets = {}
	for a in _legal:
		if a["type"] == Battle.Act.MELEE or a["type"] == Battle.Act.SHOOT:
			field.targets[battle.stacks[a["target"]].pos] = true
	if _pad_mode:
		_pad_dir = Vector2.ZERO
		field.cursor = battle.current.pos
		_cursor_anchor_x = BattleField.hex_center(field.cursor).x
	_update_candidate()


func _clear_highlights() -> void:
	_legal = []
	_candidate = {}
	field.reach = {}
	field.targets = {}
	field.path = []
	field.attack_from = Vector2i(-1, -1)
	field.attack_target = Vector2i(-1, -1)
	_set_preview("")
	field.queue_redraw()


# --- Event playback -------------------------------------------------------------

func _play_new_events() -> void:
	while _event_idx < battle.events.size():
		var e: Dictionary = battle.events[_event_idx]
		_event_idx += 1
		await _play_event(e)
		_boss_hp_event(e)
	field.sync_tokens()
	_sync_boss_hp()


func _sync_boss_hp() -> void:
	_boss_shown_hp = battle.boss.total_hp() if battle != null and battle.boss != null else -1
	_refresh_boss()


## The boss card's HP bar follows the playback hit by hit (the logic is already at the end of the action).
func _boss_hp_event(e: Dictionary) -> void:
	var b := battle.boss
	if b == null:
		return
	var id := int(e.get("defender", -1)) if e["type"] == "attack" else int(e.get("stack", -1))
	if id != b.id:
		return
	var hp := _boss_shown_hp if _boss_shown_hp >= 0 else b.total_hp()
	match e["type"]:
		"attack", "spell_damage", "rot_damage":
			hp -= int(e["damage"])
		"heal":
			hp += int(e["amount"])
		_:
			return
	_boss_shown_hp = clampi(hp, 0, b.type.hp)
	_refresh_boss()


func _play_event(e: Dictionary) -> void:
	match e["type"]:
		"move":
			var tok: StackToken = field.tokens[e["stack"]]
			var pts: Array[Vector2] = []
			for p: Vector2i in e["path"]:
				pts.append(BattleField.hex_center(p))
			Audio.play("unit_move")
			if e["flying"]:
				pts = [pts[0], pts[-1]]
				await tok.move_along(pts, _scaled(STEP_TIME * 3.0))
			else:
				await tok.move_along(pts, _scaled(STEP_TIME))
		"attack":
			var a: BattleStack = battle.stacks[e["attacker"]]
			var d: BattleStack = battle.stacks[e["defender"]]
			var at: StackToken = field.tokens[a.id]
			var dt: StackToken = field.tokens[d.id]
			var one := at.shown_count == 1
			var verb := ("shoots" if one else "shoot") if e["ranged"] else \
				(("strikes back at" if one else "strike back at") if e["retaliation"] else
				(("strikes at the fleeing" if one else "strike at the fleeing") if e.get("free", false) else ("attacks" if one else "attack")))
			var dname := d.type.name if dt.shown_count == 1 else _plural(d.type.name)
			_log("%s %s %s: %d damage%s" % [_stack_name(a, at.shown_count), verb, dname,
				e["damage"], (", %d perish" % e["kills"]) if e["kills"] > 0 else ""])
			var dur := _scaled(ATTACK_TIME)
			at.face_toward(dt.position)
			if not e["ranged"]:
				dt.face_toward(at.position)  # melee: the two stacks fight face to face
			if e["ranged"]:
				Audio.play("shoot")
				await _projectile(at.position, dt.position, dur)
				Audio.play_voiced("hit", d.type.voice)
			else:
				await at.lunge_toward(dt.position, dur)
				Audio.play("melee")
				if Audio.has_sound("hit_" + d.type.voice):  # the target cries out (only with its own sound)
					Audio.play("hit_" + d.type.voice)
			dt.flash(dur)
			dt.shown_count = maxi(0, dt.shown_count - int(e["kills"]))
			dt.queue_redraw()
			var txt := "-%d" % e["damage"]
			if e["kills"] > 0:
				txt += "  ☠%d" % e["kills"]
			field.float_text(dt.position, txt, Color("#ffcf70"), _scaled(1.2))
			if dur > 0.0:
				await get_tree().create_timer(dur * 0.5).timeout
		"death":
			var s: BattleStack = battle.stacks[e["stack"]]
			if s.initial_count > 1:
				_log("The %s are wiped out." % _plural(s.type.name))
			else:
				_log("The %s is slain." % s.type.name)
			Audio.play_voiced("death", s.type.voice)
			await field.tokens[s.id].fade_out(_scaled(0.35))
		"wait":
			var s: BattleStack = battle.stacks[e["stack"]]
			field.float_text(field.tokens[s.id].position, "Wait", Palette.TEXT_DIM, _scaled(0.8))
			Audio.play("wait")
		"defend":
			var s: BattleStack = battle.stacks[e["stack"]]
			field.float_text(field.tokens[s.id].position, "Defend", Color("#9fd3ff"), _scaled(0.8))
			Audio.play("defend")
		"cast":
			var sp := Spells.get_def(e["spell"])
			_log("%s casts %s." % ["Your hero" if e["side"] == 0 else titles[e["side"]], sp["name"]])
			Audio.play("cast_fire" if sp["school"] == "blast" else "cast")
			var at: Vector2 = BattleField.hex_center(e["target"]) if battle.in_bounds(e["target"]) \
				else BattleField.hex_center(Vector2i(0 if e["side"] == 0 else Battle.COLS - 1, Battle.ROWS / 2))
			if sp["effect"] != "buff":  # a buff names itself on the stack it lands on (the "buff" event)
				field.float_text(at + Vector2(0, -40), sp["name"], Palette.SCHOOL.get(sp["school"], Palette.SPELL), _scaled(1.0))
			_refresh_side_panels()
			if _scaled(0.35) > 0.0:
				await get_tree().create_timer(_scaled(0.35)).timeout
		"spell_damage":
			var s: BattleStack = battle.stacks[e["stack"]]
			var tok: StackToken = field.tokens[s.id]
			tok.flash(_scaled(ATTACK_TIME))
			tok.shown_count = maxi(0, tok.shown_count - int(e["kills"]))
			tok.queue_redraw()
			var txt := "-%d" % e["damage"]
			if e["kills"] > 0:
				txt += "  ☠%d" % e["kills"]
			field.float_text(tok.position, txt, Palette.SPELL.lightened(0.3), _scaled(1.2))
			Audio.play_voiced("hit", s.type.voice)
			_log("%s: %d damage%s" % [_stack_name(s, tok.shown_count + int(e["kills"])), e["damage"],
				(", %d perish" % e["kills"]) if e["kills"] > 0 else ""])
		"explode":
			var s: BattleStack = battle.stacks[e["stack"]]
			field.float_text(field.tokens[s.id].position + Vector2(0, -22), "Boom!", Color("#ff8a2a"), _scaled(1.0))
			_log("The %s explode, burning everything next to them for %d!" % [_plural(s.type.name), e["damage"]])
			Audio.play("cast_fire")
		"stun":
			var s: BattleStack = battle.stacks[e["stack"]]
			field.float_text(field.tokens[s.id].position + Vector2(0, -22), "Stunned!", Color("#ffd24a"), _scaled(0.9))
			_log("The %s %s stunned." % [_plural(s.type.name) if field.tokens[s.id].shown_count > 1 else s.type.name,
				"are" if field.tokens[s.id].shown_count > 1 else "is"])
		"stunned":
			var s: BattleStack = battle.stacks[e["stack"]]
			field.float_text(field.tokens[s.id].position, "Stunned", Color("#ffd24a"), _scaled(0.8))
			var n: int = field.tokens[s.id].shown_count
			_log("%s %s the turn, stunned." % [_stack_name(s, n), "loses" if n == 1 else "lose"])
			if _scaled(0.3) > 0.0:
				await get_tree().create_timer(_scaled(0.3)).timeout
		"rebirth":
			var s: BattleStack = battle.stacks[e["stack"]]
			_log("The Phoenix Feather blazes: the %s rise from the ashes!" % _plural(s.type.name))
			Audio.play("level_up")
		"rot":
			var s: BattleStack = battle.stacks[e["stack"]]
			field.float_text(field.tokens[s.id].position + Vector2(0, -22), "Rot", ROT_COLOR, _scaled(0.9))
			field.tokens[s.id].queue_redraw()
		"rot_damage":
			var s: BattleStack = battle.stacks[e["stack"]]
			var tok: StackToken = field.tokens[s.id]
			tok.flash(_scaled(ATTACK_TIME))
			tok.shown_count = maxi(0, tok.shown_count - int(e["kills"]))
			tok.queue_redraw()
			var txt := "-%d" % e["damage"]
			if e["kills"] > 0:
				txt += "  ☠%d" % e["kills"]
			field.float_text(tok.position, txt, ROT_COLOR, _scaled(1.0))
			_log("%s rot: %d damage%s" % [_stack_name(s, tok.shown_count + int(e["kills"])), e["damage"],
				(", %d perish" % e["kills"]) if e["kills"] > 0 else ""])
			if _scaled(0.25) > 0.0:
				await get_tree().create_timer(_scaled(0.25)).timeout
		"buff":
			var s: BattleStack = battle.stacks[e["stack"]]
			var sp := Spells.get_def(e["spell"])
			field.tokens[s.id].queue_redraw()
			field.float_text(field.tokens[s.id].position, sp["name"], Palette.SCHOOL[sp["school"]], _scaled(1.0))
			Audio.play("buff")
		"expire":
			var s: BattleStack = battle.stacks[e["stack"]]
			if field.tokens.has(s.id):
				field.tokens[s.id].queue_redraw()
		"heal":
			var s: BattleStack = battle.stacks[e["stack"]]
			var tok: StackToken = field.tokens[s.id]
			tok.shown_count = s.count
			if e.get("risen", false):  # a wiped-out stack stands up again (Raise the Fallen)
				tok.position = BattleField.hex_center(s.pos)
				tok.reset_pose()
				tok.modulate.a = 0.0
				tok.visible = true
				create_tween().tween_property(tok, "modulate:a", 1.0, maxf(0.01, _scaled(0.5)))
			tok.queue_redraw()
			var txt := "+%d HP" % e["amount"]
			if e["revived"] > 0:
				txt += "  +%d" % e["revived"]
				_log("%d %s rise again%s." % [e["revived"], _plural(s.type.name) if e["revived"] > 1 else s.type.name,
					" from the dead" if e.get("risen", false) else ""])
			field.float_text(tok.position, txt, Color("#8ae07a"), _scaled(1.2))
			Audio.play("buff")
		"summon":
			field.ensure_tokens()
			var s: BattleStack = battle.stacks[e["stack"]]
			var tok: StackToken = field.tokens[s.id]
			tok.position = BattleField.hex_center(s.pos)
			tok.shown_count = s.count
			_log("%s appear!" % _stack_name(s, s.count))
			field.float_text(tok.position, "+%d" % s.count, Palette.SPELL, _scaled(1.0))
		"boss_warn":
			var ab := Warlords.ability(e["ability"])
			_log("%s prepares %s: %s." % [battle.boss.type.name, ab["name"], ab["desc"]])
			field.float_text(field.tokens[e["stack"]].position + Vector2(0, -60), "Next round: %s" % ab["name"],
				Color("#ffb347"), _scaled(1.4))
			_refresh_boss()
		"boss_ability":
			var ab := Warlords.ability(e["ability"])
			_log("%s uses %s!" % [battle.boss.type.name, ab["name"]])
			Audio.play("cast_fire" if str(e.get("spell", "")) == "fireball" else "cast")
			field.tokens[e["stack"]].flash(_scaled(ATTACK_TIME))
			field.float_text(field.tokens[e["stack"]].position + Vector2(0, -60), ab["name"] + "!", Color("#ff7a59"), _scaled(1.2))
			if _scaled(0.4) > 0.0:
				await get_tree().create_timer(_scaled(0.4)).timeout
			_refresh_boss()
		"boss_enrage":
			_log("%s is enraged!" % battle.boss.type.name)
			Audio.play("buff")
			field.tokens[e["stack"]].queue_redraw()
			field.float_text(field.tokens[e["stack"]].position + Vector2(0, -60), "Enraged!", Color("#ff4b3a"), _scaled(1.4))
			_refresh_boss()
		"boss_down":
			_log("%s falls! The Warlord's army breaks and flees." % battle.boss.type.name)
			field.float_text(field.tokens[e["stack"]].position + Vector2(0, -60), "The Warlord falls!", Color("#f3c54a"), _scaled(1.6))
			_refresh_boss()
		"reinforce":
			var s: BattleStack = battle.stacks[e["stack"]]
			field.tokens[s.id].shown_count = s.count
			field.tokens[s.id].queue_redraw()
		"round":
			_log("— Round %d —" % e["round"])
			if e["round"] > 1:
				Audio.play("round")
			_refresh_side_panels()
		"retreat":
			_log("%s retreat!" % titles[e["side"]])
			Audio.play("retreat")
		"turn":
			field.sync_tokens()
			_refresh_hud()


func _projectile(from: Vector2, to: Vector2, dur: float) -> void:
	if dur <= 0.0:
		return
	var p := Polygon2D.new()
	var pts := PackedVector2Array()
	for i in 8:
		pts.append(Vector2(cos(TAU * i / 8), sin(TAU * i / 8)) * 5.0)
	p.polygon = pts
	p.color = Palette.ATTACK_FROM
	var lift := Vector2(0, -30)
	p.position = from + lift
	field.add_child(p)
	var tw := p.create_tween()
	tw.tween_property(p, "position", to + lift, dur * 0.7)
	await tw.finished
	p.queue_free()


# --- Input ------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if find_children("*", "GuideDialog", true, false).size() > 0:
		return  # the Guide is open over the battle: it takes the keys
	var log_key := event.is_action_pressed("battle_log")
	if _log_view != null and _log_view.visible:
		if log_key or event.is_action_pressed("ui_cancel") or event.is_action_pressed("pad_cancel"):
			get_viewport().set_input_as_handled()
			_close_log()
		elif event.is_action_pressed("pad_up") or event.is_action_pressed("pad_down"):
			_log_scroll.scroll_vertical += 60 * (1 if event.is_action_pressed("pad_down") else -1)
		return
	if log_key:
		get_viewport().set_input_as_handled()
		_open_log()
		return
	if event.is_action_pressed("guide"):
		get_viewport().set_input_as_handled()
		GuideDialog.open(self, 3)  # "Battle"
		return
	var spells_key := event.is_action_pressed("battle_spells") \
		or InputSetup.trigger_pulled(event, JOY_AXIS_TRIGGER_LEFT)
	if _spellbook != null and _spellbook.visible:
		if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pad_cancel") or spells_key:
			get_viewport().set_input_as_handled()
			_close_spellbook()
		return
	if _spell_mode != "" and (event.is_action_pressed("ui_cancel") or event.is_action_pressed("pad_cancel")
			or (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT)):
		get_viewport().set_input_as_handled()
		_cancel_spell()
		return
	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		if not _pad_mode and (event is InputEventJoypadButton or absf(event.axis_value) > STICK_DEADZONE):
			_set_pad_mode(true)
	elif event is InputEventMouseMotion:
		if _pad_mode and event.relative.length() > 2.0:
			_set_pad_mode(false)
		if not _pad_mode:
			_mouse_hover(event.position)
	elif event is InputEventMouseButton and event.pressed:
		if _pad_mode:
			_set_pad_mode(false)
		_mouse_hover(event.position)
		if event.button_index == MOUSE_BUTTON_LEFT:
			if Time.get_ticks_msec() < _clicks_from:
				print("input: ignored a battlefield click right after the battle opened")
			else:
				_do(_candidate)

	if spells_key:
		_on_spells()
	elif event.is_action_pressed("battle_wait"):
		_on_wait()
	elif event.is_action_pressed("battle_defend"):
		_on_defend()
	elif event.is_action_pressed("battle_auto"):
		_on_auto()
	elif event.is_action_pressed("battle_speed"):
		_on_speed()
	elif event.is_action_pressed("battle_retreat") or InputSetup.trigger_pulled(event, JOY_AXIS_TRIGGER_RIGHT):
		_on_retreat()
	elif event.is_action_pressed("pad_confirm"):
		if _end_overlay.visible:
			_on_continue()
		else:
			_do(_candidate)
	elif event.is_action_pressed("pad_cancel"):
		if battle.current != null:
			_move_cursor_to(battle.current.pos)
	elif event.is_action_pressed("pad_next_target"):
		_cycle_target(1)
	elif event.is_action_pressed("pad_prev_target"):
		_cycle_target(-1)
	elif event.is_action_pressed("pad_up"):
		_step_cursor(Vector2.UP)
	elif event.is_action_pressed("pad_down"):
		_step_cursor(Vector2.DOWN)
	elif event.is_action_pressed("pad_left"):
		_step_cursor(Vector2.LEFT)
	elif event.is_action_pressed("pad_right"):
		_step_cursor(Vector2.RIGHT)


func _process(delta: float) -> void:
	if _retreat_armed > 0.0:
		_retreat_armed -= delta
		if _retreat_armed <= 0.0:
			InputHints.relabel(_btn_retreat, "Retreat")
	var pads := Input.get_connected_joypads()
	if pads.is_empty():
		return
	var dev: int = pads[0]
	var left := Vector2(Input.get_joy_axis(dev, JOY_AXIS_LEFT_X), Input.get_joy_axis(dev, JOY_AXIS_LEFT_Y))
	_stick_cooldown -= delta
	if left.length() > STICK_DEADZONE:
		if _stick_cooldown <= 0.0:
			_set_pad_mode(true)
			_step_cursor(left)
			_stick_cooldown = 0.16
	else:
		_stick_cooldown = 0.0
	var right := Vector2(Input.get_joy_axis(dev, JOY_AXIS_RIGHT_X), Input.get_joy_axis(dev, JOY_AXIS_RIGHT_Y))
	if right.length() > STICK_DEADZONE and not right.normalized().is_equal_approx(_pad_dir):
		_set_pad_mode(true)
		_pad_dir = right.normalized()
		_update_candidate()


func _set_pad_mode(on: bool) -> void:
	if _pad_mode == on:
		return
	_pad_mode = on
	InputHints.set_pad(on)
	if on and battle != null and battle.current != null and not battle.in_bounds(field.cursor):
		field.cursor = battle.current.pos
		_cursor_anchor_x = BattleField.hex_center(field.cursor).x
	_update_candidate()


func _mouse_hover(viewport_pos: Vector2) -> void:
	_mouse_local = field.get_global_transform_with_canvas().affine_inverse() * viewport_pos
	var hex := BattleField.pixel_to_hex(_mouse_local)
	field.cursor = hex if battle.in_bounds(hex) else Vector2i(-1, -1)
	_update_candidate()


## Gamepad cursor: step to the neighbour that best matches the stick/d-pad direction.
func _step_cursor(dir: Vector2) -> void:
	if battle == null:
		return
	var from := field.cursor
	if not battle.in_bounds(from):
		from = battle.current.pos if battle.current != null else Vector2i(5, 4)
	var dirn := dir.normalized()
	var from_px := BattleField.hex_center(from)
	if _cursor_anchor_x < 0.0 or absf(dirn.x) > 0.3:
		_cursor_anchor_x = -1.0
	var best := from
	var best_score := -INF
	for n in Hex.neighbors(from):
		if not battle.in_bounds(n):
			continue
		var c := BattleField.hex_center(n)
		var score := (c - from_px).normalized().dot(dirn)
		if _cursor_anchor_x >= 0.0:
			# Vertical moves zig-zag around a fixed column instead of drifting sideways.
			score -= absf(c.x - _cursor_anchor_x) * 0.001
		if score > best_score:
			best_score = score
			best = n
	if best_score < 0.3:
		return
	if _cursor_anchor_x < 0.0:
		_cursor_anchor_x = BattleField.hex_center(best).x if absf(dirn.x) > 0.3 else from_px.x
	_move_cursor_to(best, false)


func _move_cursor_to(p: Vector2i, reset_anchor := true) -> void:
	field.cursor = p
	_pad_dir = Vector2.ZERO
	if reset_anchor:
		_cursor_anchor_x = BattleField.hex_center(p).x
	_update_candidate()


func _cycle_target(step: int) -> void:
	if field.targets.is_empty():
		return
	_set_pad_mode(true)
	var hexes: Array = field.targets.keys()
	hexes.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y < b.y or (a.y == b.y and a.x < b.x))
	var i := hexes.find(field.cursor)
	if i < 0:
		i = 0 if step > 0 else hexes.size() - 1
	else:
		i = posmod(i + step, hexes.size())
	_move_cursor_to(hexes[i])


# --- Candidate action under the cursor ------------------------------------------

func _update_candidate() -> void:
	if battle == null:
		return
	var hex := field.cursor
	_hover_stack = battle.stack_at(hex) if battle.in_bounds(hex) else null
	_candidate = {}
	if not _busy and not battle.is_over() and not _is_ai_turn() and battle.in_bounds(hex):
		var dir := _pad_dir
		if not _pad_mode:
			dir = _mouse_local - BattleField.hex_center(hex)
			dir = dir / BattleField.R if dir.length() > BattleField.R * 0.25 else Vector2.ZERO
		_candidate = _spell_candidate(hex) if _spell_mode != "" else _candidate_at(hex, dir)
	field.path = []
	field.spell_area = []
	field.attack_from = Vector2i(-1, -1)
	field.attack_target = Vector2i(-1, -1)
	_set_preview("")
	if not _candidate.is_empty():
		var t: Battle.Act = _candidate["type"]
		if t == Battle.Act.MOVE or t == Battle.Act.MELEE:
			if _candidate["dest"] != battle.current.pos:
				field.path = battle.path_to(battle.current, _candidate["dest"], _reach)
		if t == Battle.Act.MELEE:
			field.attack_from = _candidate["dest"]
			field.attack_target = battle.stacks[_candidate["target"]].pos
		if t == Battle.Act.CAST:
			var sp := Spells.get_def(_candidate["spell"])
			if sp["target"] == "hex":
				for y in Battle.ROWS:
					for x in Battle.COLS:
						if Hex.distance(Vector2i(x, y), _candidate["dest"]) <= int(sp.get("radius", 0)):
							field.spell_area.append(Vector2i(x, y))
			else:
				for st in battle.spell_affected(battle.current.side, _candidate["spell"], _candidate["dest"]):
					field.spell_area.append(st.pos)
			if field.spell_area.is_empty():
				field.spell_area.append(_candidate["dest"])
		_set_preview(_describe(_candidate))
	elif _spell_mode != "" and not _busy:
		_set_preview("%s: pick a target\nRight-click / B to cancel" % Spells.get_def(_spell_mode)["name"])
	field.show_cursor = true
	var target_id: int = _candidate.get("target", -1) if not _candidate.is_empty() and _candidate["type"] != Battle.Act.CAST else -1
	field.set_token_flags(_hover_stack.id if _hover_stack != null else -1, target_id)
	# Hovering another stack (not the one acting, not while aiming a spell) shows where it can reach.
	var other := _hover_stack if _hover_stack != null and _hover_stack != battle.current and _spell_mode == "" else null
	field.show_reach_of(other, 0)  # side 0 = the player
	field.queue_redraw()
	_refresh_info()


func _candidate_at(hex: Vector2i, dir: Vector2) -> Dictionary:
	var s := battle.current
	var t := battle.stack_at(hex)
	if t != null and t.side != s.side:
		for a in _legal:
			if a["type"] == Battle.Act.SHOOT and a["target"] == t.id:
				return a
		var best: Dictionary = {}
		var best_score := -INF
		for a in _legal:
			if a["type"] != Battle.Act.MELEE or a["target"] != t.id:
				continue
			var score: float
			if dir != Vector2.ZERO:
				var v := (BattleField.hex_center(a["dest"]) - BattleField.hex_center(hex)).normalized()
				score = v.dot(dir.normalized())
			else:
				# No direction given: closest spot, preferring to stay put.
				score = -Hex.distance(s.pos, a["dest"])
			if score > best_score:
				best_score = score
				best = a
		return best
	if t == null and hex != s.pos and _reach.has(hex):
		return {"type": Battle.Act.MOVE, "dest": hex, "target": -1}
	return {}


func _spell_candidate(hex: Vector2i) -> Dictionary:
	var side := battle.current.side
	if battle.spell_targets(side, _spell_mode).has(hex):
		return {"type": Battle.Act.CAST, "spell": _spell_mode, "dest": hex, "target": -1}
	return {}


func _describe_spell(a: Dictionary) -> String:
	var side := battle.current.side
	var id: String = a["spell"]
	var sp := Spells.get_def(id)
	var power := battle.spell_power(side, id)
	var amount := battle.cast_amount(side, id, power)
	var txt := "Cast %s (%d mana)" % [sp["name"], battle.spell_cost(side, id)]
	match sp["effect"]:
		"damage", "chain", "drain":
			var dmg := amount
			var parts := []
			for st in battle.spell_affected(side, id, a["dest"]):
				parts.append("%s ×%d: %d dmg, kills %d" % [st.type.name, st.count, dmg, Battle._kills_for(st, dmg)])
				if sp["effect"] == "chain":
					dmg = maxi(1, dmg / 2)
			txt += "\n" + ("; ".join(parts) if not parts.is_empty() else "No one in range")
		_:
			txt += "\n" + Spells.describe(id, power)
	return txt


func _describe(a: Dictionary) -> String:
	var s := battle.current
	if a["type"] == Battle.Act.CAST:
		return _describe_spell(a)
	match a["type"]:
		Battle.Act.MOVE:
			return "Move here (%d hexes)" % (battle.path_to(s, a["dest"], _reach).size() - 1) + _free_strike_text(s, a["dest"])
		Battle.Act.MELEE, Battle.Act.SHOOT:
			var t: BattleStack = battle.stacks[a["target"]]
			var ranged: bool = a["type"] == Battle.Act.SHOOT
			var p := battle.preview_attack(s, t, ranged)
			var txt := "%s %s ×%d: %s damage, kills %s" % ["Shoot" if ranged else "Attack",
				t.type.name, t.count, _range_text(p["dmg"]), _range_text(p["kills"])]
			if p["strikes"] > 1:
				txt += "  (strikes twice)"
			if p["ret_dmg"] != Vector2i.ZERO:
				txt += "\nRetaliation: %s damage, kills %s" % [_range_text(p["ret_dmg"]), _range_text(p["ret_kills"])]
			elif not ranged:
				txt += "\nNo retaliation"
			if not ranged and s.type.is_ranged():
				txt += "  (half damage in melee)"
			if not ranged:
				txt += _free_strike_text(s, a["dest"])
			return txt
	return ""


## Warning line for the free hits enemies get when `s` leaves their side.
func _free_strike_text(s: BattleStack, dest: Vector2i) -> String:
	var parts := []
	for e in battle.free_strikers(s, dest):
		var r := battle.damage_range(e, s, false)
		parts.append("%s %s" % [e.type.name, _range_text(r)])
	if parts.is_empty():
		return ""
	return "\nLeaving: free hit from " + ", ".join(parts) + " damage"


static func _range_text(v: Vector2i) -> String:
	return str(v.x) if v.x == v.y else "%d–%d" % [v.x, v.y]


# --- Buttons ------------------------------------------------------------------------

func _player_can_act() -> bool:
	return not _busy and battle != null and not battle.is_over() and not _is_ai_turn()


func _on_spells() -> void:
	if not _player_can_act() or not battle.has_hero[battle.current.side]:
		return
	_cancel_spell()
	_open_spellbook()


func _open_spellbook() -> void:
	for c in _spell_rows.get_children():
		_spell_rows.remove_child(c)
		c.queue_free()
	var side := battle.current.side
	var first: Button = null
	var known: Array = battle.spells[side]
	var head := "Mana %d / %d (+%d per round)" % [battle.mana[side], battle.max_mana[side], battle.mana_regen[side]]
	if not battle.can_cast(side) and battle.max_mana[side] > 0:
		head += " — already cast this round"
	_spell_rows.add_child(UiKit.label(head, 14, Palette.INK_DIM))
	if known.is_empty():
		_spell_rows.add_child(UiKit.label("Your hero knows no spells. Visit a Mage Tower.", 14))
	for id in known:
		var sp := Spells.get_def(id)
		var power := battle.spell_power(side, id)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var b := UiKit.button(str(sp["name"]), _pick_spell.bind(id), 200)
		b.icon = UiKit.icon_texture("school_" + str(sp["school"]), 20)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.disabled = battle.spell_targets(side, id).is_empty()
		row.add_child(b)
		var cost := HBoxContainer.new()  # mana cost: the mana icon + the amount
		cost.name = "Cost"
		cost.add_theme_constant_override("separation", 3)
		cost.custom_minimum_size = Vector2(46, 0)
		cost.add_child(UiKit.icon("mana", 20))
		var n := UiKit.label(str(battle.spell_cost(side, id)), 16)
		n.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		cost.add_child(n)
		cost.tooltip_text = "%d mana" % battle.spell_cost(side, id)
		row.add_child(cost)
		var d := UiKit.label("%s %d — %s" % [Spells.school_name(sp["school"]), int(sp["level"]), Spells.describe(id, power)], 13)
		d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		d.custom_minimum_size = Vector2(460, 0)
		row.add_child(d)
		_spell_rows.add_child(row)
		if first == null and not b.disabled:
			first = b
	var close := UiKit.button("", _close_spellbook, 140)
	InputHints.bind(close, "Close", ["Esc", "B"])
	_spell_rows.add_child(UiKit.action_row([close]))
	_spellbook.visible = true
	UiKit.focus_later(first if first != null else close)


## The whole battle so far, one line per event, rounds as headings; newest at the bottom.
func _open_log() -> void:
	if _log_view == null:
		_log_view = Control.new()
		_log_view.name = "BattleLog"
		_log_view.z_index = 10  # above the end card too (its ribbon has z 1): the log opens from there as well
		var col := UiKit.dialog_frame(_log_view, "Battle log", 640, _close_log)
		_log_scroll = ScrollContainer.new()
		_log_scroll.custom_minimum_size = Vector2(600, 440)
		_log_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		_log_rows = VBoxContainer.new()
		_log_rows.add_theme_constant_override("separation", 3)
		_log_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_log_scroll.add_child(_log_rows)
		col.add_child(_log_scroll)
		var close := UiKit.button("", _close_log, 140)
		InputHints.bind(close, "Close", InputHints.of("battle_log", "B"))
		col.add_child(UiKit.action_row([close]))
		_log_view.gui_input.connect(func(ev: InputEvent) -> void:
			if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
				_close_log())
		add_child(_log_view)
	for c in _log_rows.get_children():
		c.free()
	for line in _log_lines:
		var heading := line.begins_with("— Round")
		var l := UiKit.label(line.trim_prefix("— ").trim_suffix(" —") if heading else line, 15 if heading else 14)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		if heading:
			l.theme_type_variation = "Title"
		_log_rows.add_child(l)
	_log_view.visible = true
	await get_tree().process_frame
	await get_tree().process_frame
	_log_scroll.scroll_vertical = int(_log_scroll.get_v_scroll_bar().max_value)


func _close_log() -> void:
	if _log_view != null:
		_log_view.visible = false


func _close_spellbook() -> void:
	if _spellbook != null:
		_spellbook.visible = false


## A quick-cast button on the hero card: like picking the spell in the spellbook.
func _quick_cast(id: String) -> void:
	if not _player_can_act() or _busy:
		return
	_spell_mode = ""
	_pick_spell(id)
	_update_candidate()


func _pick_spell(id: String) -> void:
	_close_spellbook()
	var side := battle.current.side
	var targets := battle.spell_targets(side, id)
	if targets.is_empty():
		return
	if targets == [Vector2i(-1, -1)]:
		_do({"type": Battle.Act.CAST, "spell": id, "dest": Vector2i(-1, -1), "target": -1})
		return
	_spell_mode = id
	field.spell_targets = {}
	for t in targets:
		field.spell_targets[t] = true
	field.reach = {}
	field.targets = {}
	if _pad_mode and not targets.has(field.cursor):
		_move_cursor_to(targets[0])
	_update_candidate()


func _cancel_spell() -> void:
	if _spell_mode == "":
		return
	_spell_mode = ""
	field.spell_targets = {}
	field.spell_area = []
	if _player_can_act():
		_begin_player_turn()


func _on_wait() -> void:
	if _player_can_act() and not battle.current.waited:
		_do({"type": Battle.Act.WAIT, "dest": battle.current.pos, "target": -1})


func _on_defend() -> void:
	if _player_can_act():
		_do({"type": Battle.Act.DEFEND, "dest": battle.current.pos, "target": -1})


func _on_auto() -> void:
	auto_play = not auto_play
	_btn_auto.button_pressed = auto_play
	if auto_play and not _busy:
		_clear_highlights()
		_advance()


func _on_speed() -> void:
	speed_idx = (speed_idx + 1) % SPEEDS.size()
	Settings.current.battle_speed = speed_idx  # the last choice becomes the default
	Settings.current.save()
	InputHints.relabel(_btn_speed, "Speed %s" % SPEED_NAMES[speed_idx])


func _on_retreat() -> void:
	if not _player_can_act() or not battle.can_retreat(battle.current.side):
		return
	if _retreat_armed <= 0.0:
		_retreat_armed = 3.0
		InputHints.relabel(_btn_retreat, "Confirm retreat?")
		return
	_retreat_armed = 0.0
	InputHints.relabel(_btn_retreat, "Retreat")
	_busy = true
	_clear_highlights()
	battle.retreat(battle.current.side)
	await _play_new_events()
	_advance()


func _on_continue() -> void:
	if not _end_overlay.visible:
		return
	_end_overlay.visible = false
	var result := RunState.battle_result(battle)
	if finished.get_connections().is_empty():
		_start(_dev_request())  # dev mode: roll another battle
	else:
		finished.emit(result)


# --- HUD ------------------------------------------------------------------------------

func _refresh_hud() -> void:
	_round_label.text = "Round %d" % battle.round_num
	for c in _top_bar.get_children():
		c.queue_free()
	for s in battle.turn_order_preview(TURN_CARDS):
		_top_bar.add_child(_turn_card(s, s == battle.current))
	var can := _player_can_act()
	_btn_spells.disabled = not can or not battle.has_hero[battle.current.side] or battle.max_mana[battle.current.side] <= 0
	_hero_cards[0].update_quick(battle, can)
	_btn_wait.disabled = not can or battle.current.waited
	_btn_defend.disabled = not can
	_btn_retreat.disabled = not can or not battle.can_retreat(battle.current.side)
	_refresh_info()
	_log_label.text = "\n".join(_log_lines.slice(-2))
	if _candidate.is_empty() and _spell_mode == "":
		_set_preview("")


func _refresh_info() -> void:
	var s := _hover_stack if _hover_stack != null else battle.current
	_unit_card.show_stack(s, battle)


func _refresh_side_panels() -> void:
	for side in 2:
		_hero_cards[side].show_side(titles[side], heroes[side], battle, _army_sprite(side))
	_refresh_boss()


## The Warlord's card: name, health, and what comes next.
func _refresh_boss() -> void:
	if _boss_panel == null:
		return
	var b := battle.boss
	_boss_panel.visible = b != null
	if b == null:
		return
	_boss_panel.position.y = _hero_cards[1].position.y + _hero_cards[1].get_combined_minimum_size().y + 10.0
	var arch := battle.boss_archetype()
	var title: String = arch.get("title", "Warlord")
	_boss_name.text = b.type.name if b.type.name.contains(title) else "%s · %s" % [b.type.name, title]
	_boss_hp.set_values(_boss_shown_hp if _boss_shown_hp >= 0 else b.total_hp(), b.type.hp)
	var ab := battle.boss_ability()
	if not b.is_alive():
		_boss_next.text = "Defeated."
	else:
		var n := battle.boss_next - battle.round_num
		_boss_next.text = ("Enraged! " if b.enraged else "") + "%s %s." % [ab.get("name", ""),
			"next round" if n == 1 else ("in %d rounds" % n if n > 1 else "now")]
		_boss_next.tooltip_text = "%s: %s. Kill the Warlord to win: the army flees." % [ab.get("name", ""), ab.get("desc", "")]


## Portrait for a side without a hero: its strongest creature.
func _army_sprite(side: int) -> String:
	var best: BattleStack = null
	for st in battle.stacks:
		if st.side == side and not st.summoned and (best == null or st.type.tier > best.type.tier):
			best = st
	return UnitSprites.unit_path(best.type.id) if best != null else ""


## The action preview: first line large, the rest (retaliation, free hits) below it. Empty: a hint.
func _set_preview(txt: String) -> void:
	if _preview_label == null:
		return
	if txt == "":
		_preview_label.text = _turn_hint()
		_preview_label.add_theme_color_override("font_color", Palette.INK_DIM)
		_preview_sub.text = ""
		return
	var lines := txt.split("\n", true, 1)
	_preview_label.text = lines[0]
	_preview_label.add_theme_color_override("font_color", Palette.INK)
	_preview_sub.text = lines[1] if lines.size() > 1 else ""


func _turn_hint() -> String:
	if battle == null or battle.is_over() or battle.current == null:
		return ""
	if _is_ai_turn() or _busy:
		return "%s are acting…" % _plural(battle.current.type.name)
	return "Your %s: pick a hex to move, an enemy to attack" % _plural(battle.current.type.name)


func _turn_card(s: BattleStack, is_current: bool) -> Control:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UiTheme.box("card_small_current" if is_current else "card_small", 8, 0,
		Vector4(4, 4, 4, 4)))
	p.custom_minimum_size = Vector2(64, 68 if is_current else 60)
	p.size_flags_vertical = Control.SIZE_SHRINK_END
	p.tooltip_text = "%s ×%d" % [s.type.name, s.count]
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(col)
	var img := TextureRect.new()
	img.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	img.custom_minimum_size = Vector2(52, 34 if is_current else 28)
	img.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tex := UnitSprites.get_texture(s.type.id)
	if tex != null:
		var k := minf(50.0 / tex.get_width(), img.custom_minimum_size.y / tex.get_height())
		img.texture = UnitSprites.get_scaled(s.type.id, Vector2i(roundi(tex.get_width() * k), roundi(tex.get_height() * k)))
		img.flip_h = s.side == 1
	col.add_child(img)
	# The count on a small ribbon in the side's colour.
	var rib := PanelContainer.new()
	rib.add_theme_stylebox_override("panel", UiTheme.box("tag_navy" if s.side == 0 else "tag_red", 5, 0,
		Vector4(4, 1, 4, 2)))
	rib.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := UiKit.label("%d" % s.count, 13)
	l.theme_type_variation = "Header"
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rib.add_child(l)
	col.add_child(rib)
	return p


func _show_end() -> void:
	var title: String
	if battle.retreated == 0:
		title = "You retreated"
	elif battle.winner == 0:
		title = "Victory!"
	else:
		title = "Defeat"
	_end_title.text = title
	for c in _end_losses.get_children():
		_end_losses.remove_child(c)
		c.queue_free()
	for side in 2:
		_end_losses.add_child(_losses_column(side))
	for c in _end_losses.find_children("*", "Control", true, false):
		(c as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE  # a click anywhere continues
	_end_label.text = "Click or press A to continue"
	_end_overlay.visible = true
	_clear_highlights()
	Audio.play("victory" if battle.winner == 0 and battle.retreated != 0 else "defeat")


## "<side> lost", then one row per stack that lost creatures: figure, -N, name (or "nothing").
func _losses_column(side: int) -> VBoxContainer:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	var head := UiKit.label("%s lost" % titles[side], 18, Palette.SIDE_DARK[side])
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(head)
	var any := false
	for s in battle.stacks:
		if s.side != side or s.casualties() <= 0:
			continue
		any = true
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var img := TextureRect.new()
		img.custom_minimum_size = Vector2(34, 34)
		img.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		var tex := UnitSprites.get_texture(s.type.id)
		if tex != null:
			var k := 32.0 / maxf(tex.get_width(), tex.get_height())
			img.texture = UnitSprites.get_scaled(s.type.id, Vector2i(maxi(1, roundi(tex.get_width() * k)), maxi(1, roundi(tex.get_height() * k))))
		row.add_child(img)
		var n := UiKit.label("-%d" % s.casualties(), 17, Palette.BAD)
		n.custom_minimum_size.x = 44
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(n)
		row.add_child(UiKit.label(_plural(s.type.name) if s.casualties() > 1 else s.type.name, 16))
		col.add_child(row)
	if not any:
		var none := UiKit.label("nothing", 16)
		none.theme_type_variation = "Dim"
		none.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(none)
	return col


func _log(line: String) -> void:
	_log_lines.append(line)
	if _log_lines.size() > LOG_MAX:
		_log_lines = _log_lines.slice(-LOG_MAX)
	if _log_label != null:
		_log_label.text = "\n".join(_log_lines.slice(-2))


func _stack_name(s: BattleStack, n: int) -> String:
	return "%d %s" % [n, _plural(s.type.name) if n != 1 else s.type.name]


static func _plural(n: String) -> String:
	return UiKit.plural(n)


# --- UI construction ---------------------------------------------------------------

func _build_ui() -> void:
	# The root must not swallow mouse events: field clicks are handled in _unhandled_input.
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(UiKit.floor_bg())

	field = BattleField.new()
	add_child(field)

	# Top: round token + turn order (sprite cards, current one raised).
	var top := HBoxContainer.new()
	top.name = "TopBar"
	top.add_theme_constant_override("separation", 6)
	var rnd := UiKit.panel()
	rnd.add_theme_stylebox_override("panel", UiTheme.box("card", 14, UiTheme.CARD_PAD, Vector4(12, 4, 12, 4)))
	rnd.custom_minimum_size = Vector2(86, 62)
	_boss_panel = UiKit.panel()
	_boss_panel.name = "BossCard"
	_boss_panel.mouse_filter = Control.MOUSE_FILTER_PASS
	var bv := VBoxContainer.new()
	bv.add_theme_constant_override("separation", 4)
	_boss_name = UiKit.label("", 15)
	_boss_name.add_theme_color_override("font_color", Palette.INK)
	_boss_name.autowrap_mode = TextServer.AUTOWRAP_WORD
	bv.add_child(_boss_name)
	_boss_hp = StatBar.new("hp", 18)
	bv.add_child(_boss_hp)
	_boss_next = UiKit.label("", 13)
	_boss_next.theme_type_variation = "Dim"
	_boss_next.autowrap_mode = TextServer.AUTOWRAP_WORD
	_boss_next.mouse_filter = Control.MOUSE_FILTER_PASS
	bv.add_child(_boss_next)
	_boss_panel.add_child(bv)
	_boss_panel.visible = false
	add_child(_boss_panel)
	_round_label = UiKit.label("", 15)
	_round_label.theme_type_variation = "Title"
	_round_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_round_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	rnd.add_child(_round_label)
	top.add_child(rnd)
	_top_bar = HBoxContainer.new()
	_top_bar.add_theme_constant_override("separation", 5)
	top.add_child(_top_bar)
	add_child(top)

	for side in 2:
		var card := BattleHeroCard.new(side, _on_spells, _quick_cast)
		add_child(card)
		_hero_cards.append(card)
	_btn_spells = _hero_cards[0].spell_button

	# Bottom: unit card | action preview (large) + last log lines | actions (Retreat apart, in red).
	_unit_card = UnitCard.new()
	add_child(_unit_card)
	_preview_panel = UiKit.panel()
	_preview_panel.add_theme_stylebox_override("panel", UiTheme.box("card", 14, UiTheme.CARD_PAD, Vector4(16, 8, 16, 8)))
	var mid := VBoxContainer.new()
	mid.add_theme_constant_override("separation", 1)
	_preview_label = UiKit.label("", 18)
	_preview_label.add_theme_font_override("font", UiTheme.font(600))
	_preview_label.clip_text = true
	mid.add_child(_preview_label)
	_preview_sub = UiKit.label("", 14, Palette.BAD)
	_preview_sub.clip_text = true
	mid.add_child(_preview_sub)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid.add_child(spacer)
	_log_label = UiKit.label("", 12)
	_log_label.theme_type_variation = "Dim"
	_log_label.clip_text = true
	_log_label.mouse_filter = Control.MOUSE_FILTER_STOP
	_log_label.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	InputHints.bind_tooltip(_log_label, "Whole battle log", InputHints.of("battle_log"))
	_log_label.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			accept_event()
			_open_log())
	mid.add_child(_log_label)
	_preview_panel.add_child(mid)
	add_child(_preview_panel)

	_actions = GridContainer.new()
	_actions.columns = 3
	_actions.add_theme_constant_override("h_separation", 6)
	_actions.add_theme_constant_override("v_separation", 6)
	_btn_wait = _button("Wait", _on_wait, "wait", "battle_wait")
	_btn_defend = _button("Defend", _on_defend, "defend", "battle_defend")
	_btn_auto = _button("Auto", _on_auto, "auto", "battle_auto")
	_btn_auto.toggle_mode = true
	_btn_speed = _button("Speed %s" % SPEED_NAMES[speed_idx], _on_speed, "speed", "battle_speed")
	_btn_retreat = _button("Retreat", _on_retreat, "retreat", "battle_retreat", "RT")
	_btn_retreat.theme_type_variation = "RedButton"
	for b in [_btn_wait, _btn_defend, _btn_auto, _btn_speed]:
		_actions.add_child(b)
	_actions.add_child(Control.new())
	_actions.add_child(_btn_retreat)
	add_child(_actions)
	# Hints change length with the device ("Auto [A]" / "Auto [Menu]"): lay out again.
	_actions.minimum_size_changed.connect(func() -> void: _layout.call_deferred())

	_end_overlay = Control.new()
	var ebox := UiKit.dialog_frame(_end_overlay, "", 520)
	_end_overlay.visible = false
	_end_title = ebox.get_meta("title")
	_end_label = UiKit.label("", 17)
	_end_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_end_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	_end_losses = HBoxContainer.new()
	_end_losses.name = "Losses"
	_end_losses.alignment = BoxContainer.ALIGNMENT_CENTER
	_end_losses.add_theme_constant_override("separation", 40)
	ebox.add_child(_end_losses)
	ebox.add_child(_end_label)
	# Only the overlay itself handles clicks (anywhere continues): its children must not swallow them.
	for c in _end_overlay.find_children("*", "Control", true, false):
		(c as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	_end_overlay.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed:
			_on_continue())
	add_child(_end_overlay)

	_spellbook = Control.new()
	var scol := UiKit.dialog_frame(_spellbook, "Spellbook", 700)
	_spellbook.visible = false
	_spell_rows = VBoxContainer.new()
	_spell_rows.add_theme_constant_override("separation", 6)
	scol.add_child(_spell_rows)
	_spellbook.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed:
			_close_spellbook())
	add_child(_spellbook)


func _layout() -> void:
	if field == null:
		return
	var w := size.x
	var h := size.y
	var g := 10.0
	var top_h := 70.0
	var bottom_h := 104.0
	# The mat (field + its rim) gets everything between the turn order and the bottom cards;
	# shrink it slightly when it doesn't fit (sprites still render at exact screen pixels).
	var mat := BattleField.field_size() + BattleField.BG_MARGIN * 2.0
	var k := minf(1.0, minf((h - top_h - bottom_h - g) / mat.y, (w - 2 * 150.0 - 4 * g) / mat.x))
	field.scale = Vector2(k, k)
	var mat_size := mat * k
	var mat_pos := Vector2(roundf((w - mat_size.x) / 2.0), top_h)
	field.position = (mat_pos + BattleField.BG_MARGIN * k).round()
	var top: Control = get_node("TopBar")
	top.position = Vector2(g, 4)
	top.size = Vector2(w - 2 * g, top_h - 8)
	var side_w := mat_pos.x - 2 * g
	_hero_cards[0].position = Vector2(g, top_h + 4)
	_hero_cards[0].size = Vector2(side_w, 0)
	_hero_cards[1].position = Vector2(mat_pos.x + mat_size.x + g, top_h + 4)
	_hero_cards[1].size = Vector2(side_w, 0)
	if _boss_panel != null:
		_boss_panel.size = Vector2(side_w, 0)
		_boss_panel.position = _hero_cards[1].position + Vector2(0, _hero_cards[1].get_combined_minimum_size().y + g)
	var bottom_y := mat_pos.y + mat_size.y + 6.0
	var bh := h - bottom_y - g
	_unit_card.position = Vector2(g, bottom_y)
	_unit_card.size = Vector2(330, bh)
	var act_w := _actions.get_combined_minimum_size().x
	_actions.position = Vector2(w - g - act_w, bottom_y + 4)
	_actions.size = Vector2(act_w, bh)
	_preview_panel.position = Vector2(g * 2 + 330, bottom_y)
	_preview_panel.size = Vector2(w - act_w - 330 - g * 4 - 4, bh)


func _panel() -> PanelContainer:
	return UiKit.panel()


## A battle action button; `action` (InputMap) gives its key / pad hint, `pad` overrides the pad one.
func _button(text: String, cb: Callable, icon_name := "", action := "", pad := "") -> Button:
	var b := Button.new()
	if action != "":
		InputHints.bind(b, text, InputHints.of(action, pad))
	else:
		b.text = text
	if icon_name != "" and ResourceLoader.exists("res://assets/icons/icon_%s.png" % icon_name):
		b.icon = UiKit.icon_texture(icon_name, 18)
	b.custom_minimum_size = Vector2(0, 34)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	return b


# --- Dev helpers ---------------------------------------------------------------------

func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		_args[kv[0]] = kv[1] if kv.size() > 1 else "true"
	if _args.has("autoplay"):
		auto_play = true
	if _args.has("speed"):
		speed_idx = clampi(int(_args["speed"]), 0, SPEEDS.size() - 1)


## Map terrains for random dev battles (the fortress mat is only for the Warlord, behind walls).
static func _dev_open_terrains() -> Array:
	return BattlefieldArt.terrains().filter(func(t: String) -> bool: return t != "fortress")


func _dev_request() -> Dictionary:
	var seed_value := int(_args["seed"]) if _args.has("seed") else randi()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var player := [
		{"unit": "levy", "count": rng.randi_range(20, 35)},
		{"unit": "crossbowman", "count": rng.randi_range(8, 14)},
		{"unit": "halberdier", "count": rng.randi_range(4, 8)},
		{"unit": "outrider", "count": rng.randi_range(2, 4)},
		{"unit": "sunblade", "count": 1},
	]
	var enemy := [
		{"unit": "bog_imp", "count": rng.randi_range(20, 35)},
		{"unit": "spitter", "count": rng.randi_range(8, 14)},
		{"unit": "mudhulk", "count": rng.randi_range(4, 8)},
		{"unit": "marsh_wyrm", "count": rng.randi_range(2, 4)},
		{"unit": "rot_hydra", "count": 1},
	]
	var enemy_hero := {"attack": 1, "defense": 1, "power": 2, "knowledge": 3, "faction": "mire", "artifacts": ["orb_of_storms"],
			"spells": ["life_drain", "slow", "chain_lightning"]}
	if _args.has("boss"):  # dev: --boss=tyrant|pyromancer|necromancer|beastmaster, behind the fortress walls
		var arch: String = _args["boss"] if Warlords.archetype(_args["boss"]).size() > 0 else "tyrant"
		enemy_hero["boss"] = MapGenerator.boss_stats(arch, Warlords.archetype(arch)["names"][0], enemy)
		enemy_hero["boss"]["walls"] = true
		_args["terrain"] = "fortress"
	return {
		"armies": [player, enemy],
		"heroes": [{"attack": 2, "defense": 1, "power": 2, "knowledge": 4, "faction": "bastion",
			"spells": ["firebolt", "fireball", "haste", "bless", "spirit_wolves", "raise_dead", "animate_dead"]},
			enemy_hero],
		"seed": seed_value,
		"ai_sides": [1],
		"titles": ["Bastion (you)", "Mire"],
		"terrain": _args.get("terrain", _dev_open_terrains()[rng.randi() % _dev_open_terrains().size()]),
	}


func _take_screenshot_later(path: String, delay: float) -> void:
	if _args.has("pad"):
		_set_pad_mode(true)
	await get_tree().create_timer(delay).timeout
	if _args.has("spellbook"):
		_on_spells()
	if _args.has("log"):
		await _open_log()
	if _args.has("aim"):
		_pick_spell(_args["aim"])
	if _args.has("hover"):
		var parts: PackedStringArray = _args["hover"].split(",")
		_move_cursor_to(Vector2i(int(parts[0]), int(parts[1])))
		if parts.size() >= 4:
			_pad_dir = Vector2(float(parts[2]), float(parts[3])).normalized()
		_pad_mode = true  # keeps the simulated cursor from being overridden by the real mouse
		_update_candidate()
	if _args.has("click"):
		await _simulate_click(_args["click"])
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(path)
	print("Screenshot saved: ", path)
	Audio.quit(get_tree())


## Sends a mouse move + click through the full OS input path (window coordinates).
func _simulate_click(spec: String) -> void:
	var parts := spec.split(",")
	var hex := Vector2i(int(parts[0]), int(parts[1]))
	var off := Vector2.ZERO
	if parts.size() >= 4:
		off = Vector2(float(parts[2]), float(parts[3])) * BattleField.R * 0.6
	var canvas_pos := field.get_global_transform_with_canvas() * (BattleField.hex_center(hex) + off)
	var win_pos := get_viewport().get_screen_transform() * canvas_pos
	var mv := InputEventMouseMotion.new()
	mv.position = win_pos
	mv.global_position = win_pos
	mv.relative = Vector2(5, 5)
	Input.parse_input_event(mv)
	await get_tree().process_frame
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = win_pos
		ev.global_position = win_pos
		Input.parse_input_event(ev)
		await get_tree().process_frame
	await get_tree().create_timer(1.0).timeout
