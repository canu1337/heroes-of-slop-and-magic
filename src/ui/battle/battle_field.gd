class_name BattleField
extends Node2D
## Draws the hex grid, obstacles and highlights, and owns the stack tokens.
## Local origin = top-left of the field.

const R := 43.0

var battle: Battle
var tokens: Dictionary = {}  # stack id -> StackToken

## Highlight state (set by BattleScreen, then queue_redraw()).
var reach: Dictionary = {}          # Vector2i -> true
var targets: Dictionary = {}        # Vector2i -> true (attackable enemy hexes)
var cursor := Vector2i(-1, -1)      # hovered / gamepad cursor hex
var attack_from := Vector2i(-1, -1) # chosen hex to melee from
var attack_target := Vector2i(-1, -1)
var path: Array[Vector2i] = []
var spell_targets: Dictionary = {}  # Vector2i -> true (valid targets while aiming a spell)
var spell_area: Array[Vector2i] = []  # hexes the aimed spell would affect
var show_cursor := true
## A hovered stack's reach (not the active one): where it can walk this turn, and the ring of hexes it
## could strike from there. Tinted by side (enemy red, yours blue) so threats can be read before moving.
var other_reach: Dictionary = {}    # Vector2i -> true
var other_strike: Dictionary = {}   # Vector2i -> true
var other_enemy := true
## Battle terrain (BattlefieldArt): picks the obstacle props. Set before bind().
var terrain := BattlefieldArt.DEFAULT
## Felt-mat picture under the grid (the grid is then drawn as thin lines); null = flat hexes.
var background: Texture2D
var _mat_shadow: StyleBoxFlat
var _props: Array[PropToken] = []
## How far the background extends past the field on each side (shows the board's rim / table).
const BG_MARGIN := Vector2(46, 34)

var _units: Node2D
var _fx: Node2D


func _ready() -> void:
	_units = Node2D.new()
	_units.y_sort_enabled = true
	add_child(_units)
	_fx = Node2D.new()
	_fx.draw.connect(_draw_overlay)
	add_child(_fx)


static func field_size() -> Vector2:
	return Vector2(sqrt(3.0) * R * (Battle.COLS + 0.5), R * (1.5 * (Battle.ROWS - 1) + 2.0))


static func hex_center(p: Vector2i) -> Vector2:
	return Hex.to_pixel(p, R) + Vector2(sqrt(3.0) * R / 2.0, R)


static func pixel_to_hex(local: Vector2) -> Vector2i:
	return Hex.from_pixel(local - Vector2(sqrt(3.0) * R / 2.0, R), R)


static func hex_corners(c: Vector2, r: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 6:
		var a := deg_to_rad(60 * i - 30)
		pts.append(c + Vector2(cos(a), sin(a)) * r)
	return pts


func bind(p_battle: Battle) -> void:
	battle = p_battle
	for t in tokens.values():
		t.queue_free()
	tokens.clear()
	for pr in _props:
		pr.queue_free()
	_props.clear()
	for p: Vector2i in battle.obstacles:
		var id := BattlefieldArt.prop_for(terrain, p)
		if UnitSprites.load_path(BattlefieldArt.prop_path(id)) == null:
			continue  # no art: _draw falls back to a vector rock
		var pr := PropToken.new()
		pr.setup(id, R)
		pr.position = hex_center(p)
		_units.add_child(pr)
		_props.append(pr)
	ensure_tokens()
	queue_redraw()


## Creates tokens for stacks that don't have one yet (summoned mid-battle).
func ensure_tokens() -> void:
	for s in battle.stacks:
		if tokens.has(s.id):
			continue
		var tok := StackToken.new()
		tok.setup(s, R)
		tok.position = hex_center(s.pos)
		_units.add_child(tok)
		tokens[s.id] = tok


## Snaps every token to the logic state (after playback, or when animations are skipped).
func sync_tokens() -> void:
	ensure_tokens()
	for s in battle.stacks:
		var tok: StackToken = tokens[s.id]
		tok.position = hex_center(s.pos)
		tok.shown_count = s.count
		tok.visible = s.is_alive()
		tok.modulate.a = 1.0
		tok.reset_pose()
		tok.active = battle.current == s
		tok.queue_redraw()


func set_token_flags(hover_id: int, target_id: int) -> void:
	for id in tokens:
		var tok: StackToken = tokens[id]
		var h: bool = id == hover_id
		var t: bool = id == target_id
		var a: bool = battle.current != null and battle.current.id == id
		if tok.hovered != h or tok.targeted != t or tok.active != a:
			tok.hovered = h
			tok.targeted = t
			tok.active = a
			tok.queue_redraw()


func float_text(at: Vector2, text: String, col: Color, duration: float) -> void:
	if duration <= 0.0:
		return
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 6)
	l.add_theme_font_size_override("font_size", 20)
	l.position = at + Vector2(-40, -70)
	l.size = Vector2(80, 24)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_fx.add_child(l)
	var tw := l.create_tween()
	tw.set_parallel(true)
	tw.tween_property(l, "position:y", l.position.y - 30, duration)
	tw.tween_property(l, "modulate:a", 0.0, duration).set_delay(duration * 0.5)
	tw.chain().tween_callback(l.queue_free)


func _draw() -> void:
	if battle == null:
		return
	_fx.queue_redraw()
	if background != null:
		var mat := Rect2(-BG_MARGIN, field_size() + BG_MARGIN * 2.0)
		if _mat_shadow == null:
			_mat_shadow = StyleBoxFlat.new()
			_mat_shadow.bg_color = Color(0.12, 0.06, 0.02, 0.22)
			_mat_shadow.set_corner_radius_all(22)
			_mat_shadow.shadow_color = Color(0.12, 0.06, 0.02, 0.25)
			_mat_shadow.shadow_size = 10
		draw_style_box(_mat_shadow, Rect2(mat.position + Vector2(2, 4), mat.size))  # the mat lies on the floor
		draw_texture_rect(background, mat, false)
	else:
		draw_rect(Rect2(Vector2(-8, -8), field_size() + Vector2(16, 16)), Palette.BG.darkened(0.3))
	var reach_col := BattlefieldArt.reach_color(terrain) if background != null else Palette.REACH
	for c in Battle.COLS:
		for r in Battle.ROWS:
			var p := Vector2i(c, r)
			var center := hex_center(p)
			var pts := hex_corners(center, R - 1.0)
			if background == null:
				draw_colored_polygon(pts, Palette.HEX_FILL if (c + r) % 2 == 0 else Palette.HEX_FILL_ALT)
			if reach.has(p):
				draw_colored_polygon(pts, reach_col)
			pts.append(pts[0])
			if background == null:
				draw_polyline(pts, Palette.HEX_LINE, 1.5)
			else:
				draw_polyline(pts, Color(0.12, 0.1, 0.05, 0.28), 1.5)
	if not other_reach.is_empty():
		var tint := Palette.BAD if other_enemy else Palette.NAVY
		for p: Vector2i in other_reach:
			draw_colored_polygon(hex_corners(hex_center(p), R - 2.0), Color(tint, 0.26))
		for p: Vector2i in other_strike:
			draw_colored_polygon(hex_corners(hex_center(p), R - 2.0), Color(tint, 0.11))
	for p: Vector2i in battle.obstacles:
		if UnitSprites.load_path(BattlefieldArt.prop_path(BattlefieldArt.prop_for(terrain, p))) == null:
			_draw_rock(hex_center(p))
	# Path preview
	for i in range(1, path.size()):
		BoardMarks.token(self, hex_center(path[i]), 5.0 if i < path.size() - 1 else 7.0, Color("#f6e7c4"))
	for p in targets:
		_outline(p, Palette.TARGET, 3.0)
	for p in spell_area:
		if battle.in_bounds(p):
			draw_colored_polygon(hex_corners(hex_center(p), R - 2.0), Color(Palette.SPELL, 0.35))
	for p in spell_targets:
		if battle.in_bounds(p):
			_outline(p, Palette.SPELL, 2.5)
	if attack_from.x >= 0:
		_outline(attack_from, Palette.ATTACK_FROM, 3.0)
	if show_cursor and battle.in_bounds(cursor):
		_outline(cursor, Palette.HOVER, 2.0)


## Drawn above the units: the attack direction arrow.
func _draw_overlay() -> void:
	if attack_from.x < 0 or attack_target.x < 0:
		return
	var a := hex_center(attack_from)
	var b := hex_center(attack_target)
	BoardMarks.arrow(_fx, a.lerp(b, 0.15), a.lerp(b, 0.68), Color("#f2c14e"))


## Fills other_reach / other_strike for stack s (empty for null or a dead stack).
func show_reach_of(s: BattleStack, viewer_side: int) -> void:
	other_reach = {}
	other_strike = {}
	if s == null or not s.is_alive():
		return
	other_enemy = s.side != viewer_side
	for p in battle.reachable(s):
		other_reach[p] = true
	for p: Vector2i in other_reach:
		for n in Hex.neighbors(p):
			if battle.in_bounds(n) and not other_reach.has(n) and not battle.obstacles.has(n):
				other_strike[n] = true


func _outline(p: Vector2i, col: Color, w: float) -> void:
	var pts := hex_corners(hex_center(p), R - 3.0)
	pts.append(pts[0])
	draw_polyline(pts, Color(BoardMarks.OUTLINE, 0.55), w + 2.0, true)
	draw_polyline(pts, col, w, true)


func _draw_rock(c: Vector2) -> void:
	var pts := PackedVector2Array()
	var radii := [0.62, 0.5, 0.66, 0.55, 0.6, 0.48, 0.64, 0.52]
	for i in radii.size():
		var a := TAU * i / radii.size()
		pts.append(c + Vector2(cos(a), sin(a) * 0.7) * R * radii[i] + Vector2(0, 4))
	draw_colored_polygon(pts, Palette.ROCK_DARK)
	var top := PackedVector2Array()
	for p in pts:
		top.append(c + (p - c) * 0.8 + Vector2(0, -6))
	draw_colored_polygon(top, Palette.ROCK)
