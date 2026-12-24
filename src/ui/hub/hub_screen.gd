class_name HubScreen
extends Control
## The War Council, between runs: last run's Renown, upgrades and unlocks to buy,
## faction and difficulty choice, Begin run. Emits `start_run(faction, heat)`.

signal start_run(faction: String, heat: int)

var profile: Profile
var faction := "bastion"
var heat := 0

var _renown_label: Label
var _last_box: VBoxContainer
var _career_label: Label
var _upgrade_rows: VBoxContainer
var _faction_label: Label
var _heat_label: Label
var _heat_desc: Label
var _btn_begin: Button
var _focus_key := ""


func setup(p_profile: Profile) -> void:
	profile = p_profile
	if not profile.factions().has(faction):
		faction = "bastion"
	heat = clampi(heat, 0, profile.heat_unlocked)
	if _renown_label == null:
		_build()
	_refresh()


func _build() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := ColorRect.new()
	bg.color = Palette.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	add_child(margin)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 14)
	margin.add_child(root)

	var head := HBoxContainer.new()
	var title := UiKit.label("The War Council", 30, Palette.ATTACK_FROM)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	_renown_label = UiKit.label("", 24)
	head.add_child(_renown_label)
	root.add_child(head)

	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 16)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(cols)

	# Left: last run + career.
	var left := UiKit.panel()
	left.custom_minimum_size = Vector2(380, 0)
	var lcol := VBoxContainer.new()
	lcol.add_theme_constant_override("separation", 8)
	left.add_child(lcol)
	_last_box = VBoxContainer.new()
	lcol.add_child(_last_box)
	lcol.add_child(HSeparator.new())
	_career_label = UiKit.label("", 14, Palette.TEXT_DIM)
	lcol.add_child(_career_label)
	cols.add_child(left)

	# Right: upgrades and unlocks.
	var right := UiKit.panel()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	right.add_child(scroll)
	_upgrade_rows = VBoxContainer.new()
	_upgrade_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_upgrade_rows.add_theme_constant_override("separation", 6)
	scroll.add_child(_upgrade_rows)
	cols.add_child(right)

	# Bottom: run setup.
	var setup_panel := UiKit.panel()
	var scol := VBoxContainer.new()
	scol.add_theme_constant_override("separation", 6)
	setup_panel.add_child(scol)
	var srow := HBoxContainer.new()
	srow.add_theme_constant_override("separation", 10)
	srow.alignment = BoxContainer.ALIGNMENT_CENTER
	scol.add_child(srow)
	srow.add_child(UiKit.label("Faction", 16, Palette.TEXT_DIM))
	srow.add_child(UiKit.button("◀", _cycle_faction.bind(-1), 40))
	_faction_label = UiKit.label("", 17)
	_faction_label.custom_minimum_size = Vector2(110, 0)
	_faction_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	srow.add_child(_faction_label)
	srow.add_child(UiKit.button("▶", _cycle_faction.bind(1), 40))
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(20, 0)
	srow.add_child(gap)
	srow.add_child(UiKit.label("Difficulty", 16, Palette.TEXT_DIM))
	srow.add_child(UiKit.button("◀", _cycle_heat.bind(-1), 40))
	_heat_label = UiKit.label("", 17)
	_heat_label.custom_minimum_size = Vector2(40, 0)
	_heat_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	srow.add_child(_heat_label)
	srow.add_child(UiKit.button("▶", _cycle_heat.bind(1), 40))
	var gap2 := Control.new()
	gap2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	srow.add_child(gap2)
	_btn_begin = UiKit.button("Begin run", _begin, 200)
	_btn_begin.custom_minimum_size.y = 44
	srow.add_child(_btn_begin)
	for c in srow.get_children():
		(c as Control).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_heat_desc = UiKit.label("", 13, Palette.TEXT_DIM)
	_heat_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	scol.add_child(_heat_desc)
	root.add_child(setup_panel)


func _refresh() -> void:
	_renown_label.text = "Renown: %d" % profile.renown
	_refresh_last_run()
	_career_label.text = "Runs: %d   Wins: %d\nRenown earned in total: %d\nHighest difficulty won: %s" % [
		profile.runs, profile.wins, profile.renown_total,
		"—" if profile.best_heat_won < 0 else str(profile.best_heat_won)]
	_refresh_upgrades()
	_faction_label.text = faction.capitalize()
	_heat_label.text = str(heat)
	_heat_desc.text = _heat_text()
	if _focus_key == "":
		_btn_begin.grab_focus.call_deferred()


func _refresh_last_run() -> void:
	for c in _last_box.get_children():
		c.queue_free()
	var lr := profile.last_run
	if lr.is_empty():
		_last_box.add_child(UiKit.label("Welcome, commander.", 18, Palette.ATTACK_FROM))
		var intro := UiKit.label("Each run is a small realm with a Warlord in his fortress. Defeat him "
			+ "before he marches on you. Whatever you gather and defeat earns Renown, "
			+ "even if you fall; spend it here on lasting advantages.", 14)
		intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		intro.custom_minimum_size = Vector2(350, 0)
		_last_box.add_child(intro)
		return
	_last_box.add_child(UiKit.label("Last run: %s" % ("Victory" if lr["won"] else "Defeat"), 18,
		Palette.ATTACK_FROM if lr["won"] else Color("#ff7a5a")))
	_last_box.add_child(UiKit.label("%s, difficulty %d, %d days, %s" % [str(lr["faction"]).capitalize(),
		int(lr["heat"]), int(lr["days"]), RunState.format_time(float(lr["play_seconds"]))], 14, Palette.TEXT_DIM))
	for part in lr["parts"]:
		var row := HBoxContainer.new()
		var l := UiKit.label(str(part[0]), 14)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
		row.add_child(UiKit.label("%+d" % int(part[1]), 14))
		_last_box.add_child(row)
	var tot := HBoxContainer.new()
	var tl := UiKit.label("Renown earned", 15, Palette.ATTACK_FROM)
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tot.add_child(tl)
	tot.add_child(UiKit.label(str(int(lr["renown"])), 15, Palette.ATTACK_FROM))
	_last_box.add_child(tot)


func _refresh_upgrades() -> void:
	for c in _upgrade_rows.get_children():
		c.queue_free()
	var focus: Button = null
	_upgrade_rows.add_child(UiKit.label("Lasting advantages", 17, Palette.ATTACK_FROM))
	for u in Meta.upgrades():
		var id: String = u["id"]
		var lvl := profile.upgrade_level(id)
		var n: int = u["costs"].size()
		var cost := profile.next_cost(id)
		var b := _row(u["name"], "■".repeat(lvl) + "□".repeat(n - lvl), u["desc"],
			"Maxed" if cost < 0 else "Buy (%d)" % cost, cost >= 0 and profile.renown >= cost,
			_buy_upgrade.bind(id))
		if _focus_key == id:
			focus = b
	_upgrade_rows.add_child(UiKit.label("Unlocks", 17, Palette.ATTACK_FROM))
	for u in Meta.unlocks():
		var id: String = u["id"]
		var owned := profile.has_unlock(id)
		var b := _row(u["name"], "", u["desc"], "Unlocked" if owned else "Buy (%d)" % int(u["cost"]),
			not owned and profile.renown >= int(u["cost"]), _buy_unlock.bind(id))
		if _focus_key == id:
			focus = b
	if focus != null:
		if focus.disabled:
			_btn_begin.grab_focus.call_deferred()
		else:
			focus.grab_focus.call_deferred()


func _row(name: String, tiers: String, desc: String, btn_text: String, enabled: bool, cb: Callable) -> Button:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 0)
	var top := HBoxContainer.new()
	top.add_child(UiKit.label(name, 15))
	if tiers != "":
		top.add_child(UiKit.label("  " + tiers, 14, Palette.ATTACK_FROM))
	col.add_child(top)
	var d := UiKit.label(desc, 12, Palette.TEXT_DIM)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(d)
	row.add_child(col)
	var b := UiKit.button(btn_text, cb, 130)
	b.disabled = not enabled
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(b)
	_upgrade_rows.add_child(row)
	return b


func _heat_text() -> String:
	if heat == 0:
		var more := "  Win a run to unlock difficulty 1." if profile.heat_unlocked == 0 else ""
		return "Standard rules.%s" % more
	var lines := []
	var levels := Meta.heat_levels()
	for i in heat:
		lines.append(levels[i]["desc"])
	return "+%d%% Renown. %s" % [roundi(float(Meta.data()["heat_renown_bonus"]) * heat * 100), " ".join(lines)]


func _cycle_faction(d: int) -> void:
	_focus_key = "nav"  # keep focus on the arrow
	var f := profile.factions()
	faction = f[(f.find(faction) + d + f.size()) % f.size()]
	_refresh()


func _cycle_heat(d: int) -> void:
	_focus_key = "nav"
	heat = clampi(heat + d, 0, profile.heat_unlocked)
	_refresh()


func _buy_upgrade(id: String) -> void:
	_focus_key = id
	profile.buy_upgrade(id)
	_refresh()


func _buy_unlock(id: String) -> void:
	_focus_key = id
	profile.buy_unlock(id)
	_refresh()


func _begin() -> void:
	start_run.emit(faction, heat)
