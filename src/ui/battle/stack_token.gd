class_name StackToken
extends Node2D
## A battle stack drawn as a painted plastic toy figure (UnitSprites) on a team-coloured disc,
## standing on its hex; falls back to a vector placeholder when a unit has no sprite.
## Origin = hex centre. Toy-like motion: hops while walking, tilts into attacks, topples when killed.

const FOOT_Y := 16.0

var stack: BattleStack
var radius: float
var active := false
var hovered := false
var targeted := false
## Count shown on the badge (updated during playback, may lag the logic state).
var shown_count := 0

var _pulse := 0.0
var _lunge := Vector2.ZERO
var _flash := 0.0
var _hop := 0.0     # px above the ground while hopping along a path
var _tilt := 0.0    # radians, leaning forward (attack) or falling over (death)
var _face := 0.0    # +1 right / -1 left while turned (walking, fighting); 0 = the side's default


func setup(p_stack: BattleStack, p_radius: float) -> void:
	# Figures are pre-shrunk to their exact screen size (UnitSprites.get_scaled) and drawn 1:1.
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	stack = p_stack
	radius = p_radius
	shown_count = stack.count


func _process(delta: float) -> void:
	if active:
		_pulse = fmod(_pulse + delta * 3.0, TAU)
		queue_redraw()


## Which way the figure looks: +1 right, -1 left.
func facing() -> float:
	return _face if _face != 0.0 else side_facing()


## The side's resting direction: towards the enemy's starting edge.
func side_facing() -> float:
	return 1.0 if stack.side == 0 else -1.0


## Turns to look at a point (an enemy in melee, a shot's target). Stays turned until the next move.
func face_toward(point: Vector2) -> void:
	var dx := point.x - position.x
	if absf(dx) > 1.0:
		_face = signf(dx)
		queue_redraw()


static var _tags: Array[StyleBox] = []


func _draw() -> void:
	var side_col: Color = Palette.SIDE[stack.side]
	var dark: Color = Palette.SIDE_DARK[stack.side]
	var lift := 10.0 if stack.type.is_flying() else 0.0
	var o := _lunge + Vector2(0, -lift - _hop)

	# Ground ring / shadow
	var ring_col := Color(0, 0, 0, 0.35)
	if active:
		ring_col = Palette.ATTACK_FROM.lerp(Color.WHITE, 0.35 * (0.5 + 0.5 * sin(_pulse)))
	elif targeted:
		ring_col = Palette.TARGET
	elif hovered:
		ring_col = Palette.HOVER
	if active:
		# The acting stack: a soft gold glow on the floor and a thick pulsing gold ring (ink-edged so it
		# reads on any felt), wider than the disc.
		var p := 0.5 + 0.5 * sin(_pulse)
		var gr := Vector2(radius * 0.98, radius * 0.42) * (1.0 + 0.05 * p)
		_draw_ellipse(Vector2(0, FOOT_Y), gr, Color(Palette.ATTACK_FROM, 0.22 + 0.12 * p))
		_draw_ellipse(Vector2(0, FOOT_Y), gr * 0.82, Color(Palette.ATTACK_FROM, 0.25 + 0.1 * p))
	_draw_ellipse(Vector2(0, FOOT_Y), Vector2(radius * 0.62, radius * 0.24), Color(0, 0, 0, 0.35))
	# Team disc: the side's colour, like a coloured stand under a toy.
	_draw_ellipse(Vector2(0, FOOT_Y - 1), Vector2(radius * 0.56, radius * 0.2), Color(dark, 0.9))
	_draw_ellipse_outline(Vector2(0, FOOT_Y - 1), Vector2(radius * 0.56, radius * 0.2), side_col.lightened(0.2), 2.0)
	if active:
		var rr := Vector2(radius * 0.84, radius * 0.35) * (1.0 + 0.04 * sin(_pulse))
		_draw_ellipse_outline(Vector2(0, FOOT_Y), rr, Color(Palette.INK, 0.8), 6.0)
		_draw_ellipse_outline(Vector2(0, FOOT_Y), rr, ring_col, 3.5)
	elif targeted or hovered:
		_draw_ellipse_outline(Vector2(0, FOOT_Y), Vector2(radius * 0.66, radius * 0.27), ring_col, 2.5)

	_draw_figure(o, side_col, dark)

	if stack.boss:
		# The Warlord: no count, a gold ring (the boss bar above the field shows the health).
		_draw_ellipse_outline(Vector2(0, FOOT_Y), Vector2(radius * 0.74, radius * 0.31), Color(Palette.INK, 0.7), 5.0)
		_draw_ellipse_outline(Vector2(0, FOOT_Y), Vector2(radius * 0.74, radius * 0.31), Color("#f3c54a"), 2.5)
		_draw_effects()
		return
	# Count badge: a stitched tag in the side's colour (same piece as the turn-order cards).
	var font := UiTheme.font(650)
	var txt := str(shown_count)
	var fs := 14
	var w := maxf(font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 12, 26)
	var badge := Rect2(Vector2(radius * 0.18 * side_facing() - w / 2 + radius * 0.25 * side_facing(), FOOT_Y - 3), Vector2(w, 19))
	if _tags.is_empty():
		_tags = [UiTheme.box("tag_navy", 5, 0, Vector4.ZERO), UiTheme.box("tag_red", 5, 0, Vector4.ZERO)]
	draw_style_box(_tags[stack.side], badge)
	draw_string(font, badge.position + Vector2(0, 14.5), txt, HORIZONTAL_ALIGNMENT_CENTER, w, fs, Palette.CREAM)
	_draw_effects()
	if stack.summoned:
		_draw_ellipse_outline(Vector2(0, FOOT_Y), Vector2(radius * 0.72, radius * 0.31), Color(Palette.SPELL, 0.8), 1.5)


## Spell effects: one school icon each, on a small cardboard token.
func _draw_effects() -> void:
	var x := -radius * 0.55
	for id in stack.effects:
		var sp := Spells.get_def(id)
		var at := Vector2(x, -radius * 0.95)
		BoardMarks.token(self, at, 8.0, Palette.CREAM)
		var ic := UiKit.icon_texture("school_" + str(sp["school"]), 12)
		if ic != null:
			draw_texture(ic, at - Vector2(6, 6))
		x += 18.0
	if stack.rot_rounds > 0:  # Rot: a green drop
		var at := Vector2(x, -radius * 0.95)
		BoardMarks.token(self, at, 8.0, Palette.CREAM)
		draw_circle(at + Vector2(0, 1.5), 4.5, Color("#6f9a1e"))
		draw_colored_polygon(PackedVector2Array([at + Vector2(-3.6, -0.5), at + Vector2(3.6, -0.5), at + Vector2(0, -6.5)]), Color("#6f9a1e"))


func _draw_figure(o: Vector2, col: Color, dark: Color) -> void:
	var tex := UnitSprites.get_texture(stack.type.id)
	if tex == null:
		_draw_placeholder(o, col, dark)
		return
	var size := UnitSprites.figure_size(tex, stack.type.tier, radius * 1.75, radius * 2.3)
	if stack.boss:
		size *= 1.45  # the Warlord towers over the troops
	var f := facing()
	# Feet in the front half of the team disc (seen from slightly above), on a small contact shadow.
	var feet := o + Vector2(0, FOOT_Y + radius * 0.2 * 0.5)
	if _hop == 0.0 and stack.type.is_flying() == false:
		_draw_ellipse(feet - Vector2(0, radius * 0.05), Vector2(size.x * 0.32, radius * 0.09), Color(0, 0, 0, 0.32))
	# Pivot at the feet: flip to face the enemy, lean by _tilt (positive = forward).
	draw_set_transform(feet, _tilt * f, Vector2(f, 1))
	var tint := Color.WHITE.lerp(Color(2.2, 2.2, 2.2), _flash)
	var scale := get_screen_transform().get_scale().abs()
	var px := Vector2i((size * scale).round())
	tex = UnitSprites.get_scaled(stack.type.id, px)
	size = Vector2(px) / scale
	var fx := UnitSprites.foot_x(UnitSprites.unit_path(stack.type.id))
	draw_texture_rect(tex, Rect2(Vector2(-size.x * fx, -size.y).round(), size), false, tint)
	draw_set_transform(Vector2.ZERO)


func _draw_placeholder(o: Vector2, col: Color, dark: Color) -> void:
	var t := stack.type
	var body_h := 18.0 + t.tier * 6.0
	var body_w := 16.0 + t.tier * 3.0
	var fill := col.lerp(Color.WHITE, _flash)
	var base := o + Vector2(0, FOOT_Y)
	# Body
	var body := Rect2(base + Vector2(-body_w / 2, -body_h), Vector2(body_w, body_h))
	draw_rect(body, fill)
	draw_rect(body, dark, false, 2.0)
	# Head
	var head_r := 6.0 + t.tier * 0.8
	var head_c := base + Vector2(0, -body_h - head_r + 2)
	draw_circle(head_c, head_r, fill)
	draw_arc(head_c, head_r, 0, TAU, 20, dark, 2.0)
	# Facing nose
	var f := facing()
	draw_colored_polygon(PackedVector2Array([
		head_c + Vector2(head_r * 0.6 * f, -3), head_c + Vector2((head_r + 6) * f, 0),
		head_c + Vector2(head_r * 0.6 * f, 3)]), dark)
	# Wings for flyers
	if t.is_flying():
		var wb := base + Vector2(-f * body_w * 0.3, -body_h * 0.75)
		draw_colored_polygon(PackedVector2Array([
			wb, wb + Vector2(-f * 22, -18), wb + Vector2(-f * 14, 4)]), dark.lightened(0.2))
	# Weapon: bow for ranged, blade for melee
	var hand := base + Vector2(f * body_w / 2, -body_h * 0.55)
	if t.is_ranged():
		draw_arc(hand + Vector2(f * 4, 0), 9, -PI / 2 if f > 0 else PI / 2, PI / 2 if f > 0 else 3 * PI / 2, 10, Palette.TEXT, 2.0)
	else:
		draw_line(hand, hand + Vector2(f * 12, -14 - t.tier * 2), Palette.TEXT, 2.5)
	# Initials on body
	var font := ThemeDB.fallback_font
	var initials := _initials(t.name)
	draw_string(font, body.position + Vector2(0, body_h * 0.5 + 6), initials,
		HORIZONTAL_ALIGNMENT_CENTER, body_w, 13, Palette.TEXT)


static func _initials(n: String) -> String:
	var parts := n.split(" ", false)
	if parts.size() >= 2:
		return (parts[0][0] + parts[1][0]).to_upper()
	return n.substr(0, 2)


func _draw_ellipse(c: Vector2, r: Vector2, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 24:
		var a := TAU * i / 24
		pts.append(c + Vector2(cos(a) * r.x, sin(a) * r.y))
	draw_colored_polygon(pts, col)


func _draw_ellipse_outline(c: Vector2, r: Vector2, col: Color, w: float) -> void:
	var pts := PackedVector2Array()
	for i in 25:
		var a := TAU * i / 24
		pts.append(c + Vector2(cos(a) * r.x, sin(a) * r.y))
	draw_polyline(pts, col, w)


# --- Animation helpers (durations already scaled by playback speed) ---

func move_along(points: Array[Vector2], per_step: float) -> void:
	if per_step <= 0.0:
		position = points[-1]
		_face = 0.0
		return
	var tw := create_tween()
	for i in range(1, points.size()):
		var a: Vector2 = points[i - 1]
		var b: Vector2 = points[i]
		tw.tween_method(func(t: float) -> void: _step(a, b, t), 0.0, 1.0, per_step)
	await tw.finished
	_hop = 0.0
	_face = 0.0
	queue_redraw()


## One hop from a to b: a small arc, like a toy picked up and set down on the next hex.
func _step(a: Vector2, b: Vector2, t: float) -> void:
	if t == 0.0 and absf(b.x - a.x) > 1.0:
		_face = signf(b.x - a.x)  # look where it walks
	position = a.lerp(b, t)
	_hop = sin(t * PI) * radius * 0.22
	queue_redraw()


func lunge_toward(target: Vector2, duration: float) -> void:
	if duration <= 0.0:
		return
	var dir := (target - position).normalized() * radius * 0.4
	var tw := create_tween()
	tw.tween_method(_set_lunge, Vector2.ZERO, dir, duration * 0.5)
	tw.parallel().tween_method(_set_tilt, 0.0, 0.25, duration * 0.5)
	tw.tween_method(_set_lunge, dir, Vector2.ZERO, duration * 0.5)
	tw.parallel().tween_method(_set_tilt, 0.25, 0.0, duration * 0.5)
	await tw.finished


func flash(duration: float) -> void:
	if duration <= 0.0:
		return
	var tw := create_tween()
	tw.tween_method(_set_flash, 0.8, 0.0, duration)


func fade_out(duration: float) -> void:
	if duration <= 0.0:
		visible = false
		return
	# Topple backwards like a knocked-over toy, then fade.
	var tw := create_tween()
	tw.tween_method(_set_tilt, 0.0, -PI / 2, duration * 0.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(self, "modulate:a", 0.0, duration * 0.4)
	await tw.finished
	visible = false


## Back to standing upright (after playback is skipped or snapped to the logic state).
func reset_pose() -> void:
	_hop = 0.0
	_tilt = 0.0
	_lunge = Vector2.ZERO
	queue_redraw()


func _set_tilt(v: float) -> void:
	_tilt = v
	queue_redraw()


func _set_lunge(v: Vector2) -> void:
	_lunge = v
	queue_redraw()


func _set_flash(v: float) -> void:
	_flash = v
	queue_redraw()
