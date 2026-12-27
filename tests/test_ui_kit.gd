extends "res://tests/framework/test_case.gd"
## UI building blocks: theme, icons, bars, pips, toasts, hero card.


func test_theme_builds_with_variations() -> void:
	var t := UiTheme.get_theme()
	check(t.default_font != null, "theme font")
	for v in ["Inset", "Selected", "RibbonNavy", "RibbonRed", "Bare"]:
		check(t.has_stylebox("panel", v), "panel variation " + v)
	for v in ["NavyButton", "RedButton"]:
		check(t.has_stylebox("normal", v), "button variation " + v)


func test_every_icon_loads() -> void:
	for n in ["attack", "defense", "power", "knowledge", "mana", "move", "xp", "hp", "speed", "damage", "day",
			"menu", "spellbook", "town", "army", "wait", "defend", "auto", "retreat", "artifact", "threat",
			"school_blast", "school_enchant", "school_invocation", "school_necromancy"]:
		var tex := UiKit.icon_texture(n, 20)
		check(tex != null and tex.get_width() == 20, "icon " + n)


func test_label_keeps_theme_colour_unless_given() -> void:
	var l := UiKit.label("x")
	check(not l.has_theme_color_override("font_color"), "no override by default")
	var r := UiKit.label("x", 15, Palette.BAD)
	check(r.has_theme_color_override("font_color"), "override when a colour is given")


func test_stat_bar_text_and_clamp() -> void:
	var b := StatBar.new("move")
	b.set_values(1200, 1500)
	check_eq(b.text(), "1200 / 1500")
	check_eq(b.value, 1200.0)
	b.set_values(-5, 0, "none")
	check_eq(b.value, 0.0)
	check_eq(b.text(), "none")
	b.free()


func test_toasts_cap_and_last() -> void:
	var t := Toasts.new()
	for i in 6:
		t.add("msg %d" % i)
	check_eq(t.last(), "msg 5")
	var live := t.get_children().filter(func(c: Node) -> bool: return not c.is_queued_for_deletion())
	check(live.size() <= Toasts.MAX + 2, "old toasts are dropped")
	t.free()


func test_hero_card_shows_army_and_stats() -> void:
	var run := RunState.new()
	run.faction = "bastion"
	run.hero = Hero.new()
	run.hero.set_army([{"unit": "halberdier", "count": 30}])
	var card := HeroCard.new()
	card.show_hero(run)
	check_eq(card.stats["attack"].text, str(run.hero.total_attack()))
	check_eq(card.move_bar.text(), "%d / %d" % [run.hero.move_points, run.hero.daily_move()])
	check(card.title.text.contains("Level %d" % run.hero.level), "level in title")
	check_eq(card._slots[0].tooltip_text, "Halberdier ×30")
	check_eq(card._slots[1].tooltip_text, "")
	card.free()


func test_battle_cards_show_stack_and_side() -> void:
	var b := Battle.new()
	b.setup([[{"unit": "halberdier", "count": 7}], [{"unit": "bog_imp", "count": 20}]],
		[{"attack": 2, "defense": 1, "power": 1, "knowledge": 2, "mana": 10, "spells": ["haste"], "faction": "bastion"}, null], 3)
	var uc := UnitCard.new()
	uc.show_stack(b.stacks[0])
	check_eq(uc.title.text, "Halberdier ×7")
	check_eq(uc.hp_bar.text(), "%d / %d" % [b.stacks[0].top_hp, b.stacks[0].type.hp])
	uc.show_stack(null)
	check(not uc.visible, "hidden without a stack")
	uc.free()
	var hc := BattleHeroCard.new(0, func() -> void: pass)
	hc.show_side("Bastion (you)", {"attack": 2, "defense": 1, "faction": "bastion"}, b, "")
	check_eq(hc.header.text, "Bastion (you)")
	check_eq(hc.stats["attack"].get_node("Value").text, "+2")
	check(hc.spell_button != null, "player card has the spellbook button")
	hc.free()
	var ec := BattleHeroCard.new(1, func() -> void: pass)
	ec.show_side("Wolves", null, b, UnitSprites.unit_path("bog_imp"))
	check(not ec.stats["attack"].visible, "no hero: no stats")
	check(ec.spell_button == null, "enemy card has no spell button")
	ec.free()


func test_every_resource_has_an_icon() -> void:
	for r in Economy.resources():
		check(ResourceLoader.exists("res://assets/icons/icon_res_%s.png" % r), "icon for " + str(r))


## Every non-ASCII character in the UI text and data is drawn by the bundled fonts (no system fallback:
## the web build has no system fonts, so a missing glyph would show as a box there).
func test_bundled_fonts_cover_all_text() -> void:
	var fonts: Array[FontFile] = [UiTheme.base_font()]
	fonts.append_array(UiTheme.base_font().fallbacks)
	var files: Array[String] = []
	_walk("res://src", files)
	_walk("res://data", files)
	var missing := {}
	for f in files:
		for line in FileAccess.get_file_as_string(f).split("\\n"):
			if line.strip_edges().begins_with("#"):
				continue
			for c in line:
				var u := c.unicode_at(0)
				if u > 127 and not fonts.any(func(ft: FontFile) -> bool: return ft.has_char(u)):
					missing[c] = f
	check_eq(missing, {}, "characters no bundled font has")


func _walk(d: String, out: Array[String]) -> void:
	for f in DirAccess.get_files_at(d):
		if f.ends_with(".gd") or f.ends_with(".json"):
			out.append(d + "/" + f)
	for s in DirAccess.get_directories_at(d):
		_walk(d + "/" + s, out)
