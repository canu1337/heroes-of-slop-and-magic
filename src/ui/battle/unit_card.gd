class_name UnitCard
extends PanelContainer
## Bottom-left battle card: the hovered (or acting) stack: sprite, name ×count, attack / defense /
## damage / speed, HP bar for the top creature, shots, abilities and spell effects.

var title: Label
var hp_bar: StatBar
var stats := {}
var _sprite: TextureRect
var _tags: Label


func _init() -> void:
	add_theme_stylebox_override("panel", UiTheme.box("card", 14, UiTheme.CARD_PAD, Vector4(12, 8, 12, 8)))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	add_child(row)
	_sprite = TextureRect.new()
	_sprite.custom_minimum_size = Vector2(64, 70)
	_sprite.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	_sprite.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_sprite)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 3)
	row.add_child(col)
	title = UiKit.label("", 16)
	title.theme_type_variation = "Title"
	title.clip_text = true
	col.add_child(title)
	var srow := HBoxContainer.new()
	srow.add_theme_constant_override("separation", 10)
	col.add_child(srow)
	for s in [["attack", "Attack"], ["defense", "Defense"], ["damage", "Damage per creature"], ["speed", "Speed (hexes per turn)"]]:
		var st := UiKit.stat(s[0], "", s[1], 14)
		srow.add_child(st)
		stats[s[0]] = st.get_node("Value")
	hp_bar = StatBar.new("hp", 15)
	hp_bar.tooltip_text = "Health of the top creature in the stack"
	col.add_child(HeroCard.hv_row("hp", hp_bar))
	_tags = UiKit.label("", 12)
	_tags.theme_type_variation = "Dim"
	_tags.clip_text = true
	col.add_child(_tags)


## `battle` (optional) adds side effects such as Gambler's Dice to the damage range.
func show_stack(s: BattleStack, battle: Battle = null) -> void:
	visible = s != null
	if s == null:
		return
	var t := s.type
	title.text = "%s ×%d" % [t.name, s.count]
	title.add_theme_color_override("font_color", Palette.NAVY if s.side == 0 else Palette.RED)
	stats["attack"].text = str(s.get_attack())
	stats["defense"].text = str(s.get_defense())
	var f := battle.spread_of(s) if battle != null else Vector2.ONE
	var lo := maxi(1, floori((t.dmg_max if s.deals_max_damage() else t.dmg_min) * f.x))  # Bless: every hit at max
	var hi := maxi(1, floori(t.dmg_max * f.y))
	stats["damage"].text = str(lo) if lo == hi else "%d–%d" % [lo, hi]
	stats["speed"].text = str(s.get_speed())
	hp_bar.set_values(s.top_hp, t.hp)
	var tex := UnitSprites.get_texture(t.id)
	if tex != null:
		var k := minf(62.0 / tex.get_width(), 68.0 / tex.get_height())
		_sprite.texture = UnitSprites.get_scaled(t.id, Vector2i(roundi(tex.get_width() * k), roundi(tex.get_height() * k)))
		_sprite.flip_h = s.side == 1
	var tags := []
	if t.is_ranged():
		tags.append("shoots anywhere (%d/%d)" % [s.shots_left, t.shots] if s.shots_left > 0 else "out of shots")
	for ab in t.abilities:
		tags.append(ab.replace("_", " "))
	if s.elite != "":
		tags.append("Elite: " + Elites.describe(s.elite))
	if s.stunned:
		tags.append("stunned")
	if s.defending:
		tags.append("defending")
	if s.summoned:
		tags.append("summoned")
	for id in s.effects:
		tags.append("%s (%d)" % [Spells.get_def(id)["name"], s.effects[id]])
	if s.formation_bonus > 0:
		tags.append("Shield wall +%d def" % s.formation_bonus)
	if s.rot_rounds > 0:
		tags.append("Rotting: -%d (%d), no healing" % [s.rot_dmg, s.rot_rounds])
	_tags.text = " · ".join(tags)
	_tags.tooltip_text = _tags.text if t.desc == "" else t.desc + "\n" + _tags.text
	if t.desc != "":
		_tags.text = t.desc + (" · " + _tags.text if _tags.text != "" else "")
