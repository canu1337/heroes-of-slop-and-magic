class_name ShopPage
extends Control
## The town's Shop tab: one column per shop building (Blacksmith / Mage Guild, faction names), each with
## its picture, this week's stock (artifacts or spells: icon, name, effect, price, Buy) and its two
## lessons (+1 stat, price rising with each lesson). A shop not built yet shows what building it
## gives. Bought from anywhere, like building. Emits `changed` after each purchase.

signal changed

const SHOPS := ["smithy", "mage_guild"]
const COL_W := 470.0

var run: RunState
var _box: HBoxContainer
var _focus_key := ""  # item to keep focused across refreshes ("artifact:id", "spell:id", "train:stat")


static func page(p_run: RunState) -> ShopPage:
	var d := ShopPage.new()
	d.run = p_run
	d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	d._box = HBoxContainer.new()
	d._box.set_anchors_preset(Control.PRESET_FULL_RECT)
	d._box.alignment = BoxContainer.ALIGNMENT_CENTER
	d._box.add_theme_constant_override("separation", 16)
	d._box.minimum_size_changed.connect(d.update_minimum_size)
	d.add_child(d._box)
	d._refresh()
	return d


func _get_minimum_size() -> Vector2:
	return _box.get_combined_minimum_size() if _box != null else Vector2.ZERO


## Short reason shown on a disabled Buy button.
static func block_text(reason: String) -> String:
	match reason:
		"sold":
			return "Sold"
		"known":
			return "Known"
		"slots":
			return "Slots full"
		"cost":
			return "Can't afford"
	return "—"


## Hover text on a disabled Buy button: why.
static func block_tip(reason: String) -> String:
	match reason:
		"sold":
			return "Bought this week: new stock comes next week."
		"known":
			return "Your hero already knows this spell."
		"slots":
			return "Every artifact slot is full."
		"cost":
			return "Not enough gold."
	return ""


func _refresh() -> void:
	for c in _box.get_children():
		_box.remove_child(c)
		c.queue_free()
	var focus: Button = null
	for shop in SHOPS:
		var col := _column(shop)
		_box.add_child(col)
		for b: Button in col.find_children("*", "Button", true, false):
			if b.get_meta("key", "") == _focus_key and not b.disabled:
				focus = b
	if focus == null:
		for b: Button in _box.find_children("*", "Button", true, false):
			if not b.disabled:
				focus = b
				break
	if focus != null and is_visible_in_tree():
		UiKit.focus_later(focus)


func _column(shop: String) -> PanelContainer:
	var panel := UiKit.panel("Inset")
	panel.custom_minimum_size = Vector2(COL_W, 0)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	panel.add_child(col)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	var pic := TownDialog.building_picture(shop, run.faction)
	if pic != "":
		var img := TextureRect.new()
		img.custom_minimum_size = Vector2(64, 60)
		img.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		var tex := UnitSprites.load_path(pic)
		var k := minf(62.0 / tex.get_width(), 58.0 / tex.get_height())
		img.texture = UnitSprites.get_scaled_path(pic, Vector2i(roundi(tex.get_width() * k), roundi(tex.get_height() * k)))
		head.add_child(img)
	var titles := VBoxContainer.new()
	titles.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var name_l := UiKit.label(Buildings.display_name(shop, run.faction), 18)
	name_l.add_theme_font_override("font", UiTheme.font(600))
	titles.add_child(name_l)
	var sub := UiKit.label("New stock each week" if shop == "smithy" else "New spells each week, up to level %d" % clampi(run.week(), 1, 3), 12)
	sub.theme_type_variation = "Dim"
	titles.add_child(sub)
	head.add_child(titles)
	col.add_child(head)
	col.add_child(HSeparator.new())
	if not run.is_built(shop):
		var no := UiKit.label("Not built yet. Build it in the Build tab.", 14)
		no.theme_type_variation = "Dim"
		no.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(no)
		return panel
	if shop == "smithy":
		for id: String in run.shop_artifacts():
			var a := Artifacts.get_def(id)
			col.add_child(_row("icon_artifact", "%s (%s)" % [a["name"], a["rarity"]], Artifacts.describe(id),
				run.artifact_price(id), run.shop_block("artifact", id), "artifact:" + id, run.shop_buy_artifact.bind(id)))
	else:
		for id: String in run.shop_spells():
			var sp := Spells.get_def(id)
			col.add_child(_row("school_" + str(sp["school"]), "%s (level %d)" % [sp["name"], int(sp["level"])],
				"%d mana. %s" % [int(sp["cost"]), Spells.describe(id, run.hero.total_power())],
				run.spell_price(id), run.shop_block("spell", id), "spell:" + id, run.shop_buy_spell.bind(id)))
	col.add_child(HSeparator.new())
	for stat: String in Buildings.shops()[shop]["train"]:
		var what := "Drill" if shop == "smithy" else "Study"
		col.add_child(_row(stat, "%s: +1 %s" % [what, stat], "Lessons here cost %d more gold each time." % int(Buildings.shops()["train_price"]["step"]),
			run.train_price(stat), run.shop_block("train", stat), "train:" + stat, run.shop_train.bind(stat)))
	return panel


func _row(icon: String, title: String, desc: String, price: int, reason: String, key: String, buy: Callable) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var ic := UiKit.icon(icon.trim_prefix("icon_"), 24)
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(ic)
	var text := VBoxContainer.new()
	text.add_theme_constant_override("separation", 0)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var t := UiKit.label(title, 14)
	t.add_theme_font_override("font", UiTheme.font(600))
	text.add_child(t)
	var d := UiKit.label(desc, 12)
	d.theme_type_variation = "Dim"
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d.custom_minimum_size.x = COL_W - 230
	text.add_child(d)
	row.add_child(text)
	var cost := ResourceBar.new(13)
	if reason == "cost":
		cost.short = {"gold": true}
	cost.show_values({"gold": price}, false)
	cost.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(cost)
	var b := UiKit.button("Buy" if reason == "" else block_text(reason), _buy.bind(buy, key), 92)
	b.disabled = reason != ""
	b.tooltip_text = block_tip(reason)
	b.set_meta("key", key)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(b)
	return row


func _buy(buy: Callable, key: String) -> void:
	_focus_key = key
	if buy.call():
		Audio.play("buy")
		changed.emit()
	_refresh()
