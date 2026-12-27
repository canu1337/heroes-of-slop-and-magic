class_name UiTheme
extends RefCounted
## The game's global look (docs/UI.md): cream cardboard cards with stitched edges, felt ribbon headers,
## cardboard token buttons, Fredoka font, dark ink text. Pieces come from tools/art/ui_pieces.py
## (assets/ui/*.png). `apply(window)` sets it on the root window so every Control inherits it.
##
## Type variations (set `theme_type_variation`):
##   PanelContainer: "Inset" (box inside a card), "Selected", "RibbonNavy", "RibbonRed", "Bare" (no panel)
##   Button: "NavyButton", "RedButton"
##   Label: "Title" (bold, navy), "Header" (bold, on a ribbon: cream), "Dim"

const DIR := "res://assets/ui/"
## Shadow padding baked around each piece by ui_pieces.py (cards 6 px, small pieces 4 px).
const CARD_PAD := 6
const PAD := 4

static var _theme: Theme
static var _fonts := {}


static func get_theme() -> Theme:
	if _theme == null:
		_theme = _build()
	return _theme


static func apply(win: Window) -> void:
	win.theme = get_theme()


## Fredoka, with DejaVu Sans as the fallback for symbols it lacks (☠ ◀ ▶ ● ○ ✓ →). System fonts are
## never used: a web build has none, so the desktop must look the same (test_ui_kit checks coverage).
static func base_font() -> FontFile:
	var fredoka: FontFile = load("res://assets/fonts/Fredoka.ttf")
	if fredoka.fallbacks.is_empty():
		var dejavu: FontFile = load("res://assets/fonts/DejaVuSans.ttf")
		dejavu.allow_system_fallback = false
		fredoka.allow_system_fallback = false
		fredoka.fallbacks = [dejavu]
	return fredoka


## Fredoka at a given weight (400 regular .. 700 bold).
static func font(weight := 500) -> Font:
	if not _fonts.has(weight):
		var fv := FontVariation.new()
		fv.base_font = base_font()
		var ts := TextServerManager.get_primary_interface()
		fv.variation_opentype = {ts.name_to_tag("wght"): weight}
		_fonts[weight] = fv
	return _fonts[weight]


static func floor_texture() -> Texture2D:
	return load(DIR + "floor.png")


## A 9-slice stylebox from a piece. `r`: corner radius in the piece; `pad`: baked shadow padding.
static func box(piece: String, r: int, pad: int, content := Vector4(12, 10, 12, 10)) -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	sb.texture = load(DIR + piece + ".png")
	sb.set_texture_margin_all(pad + r + 2)
	sb.set_expand_margin_all(pad)
	# The middle band is a whole number of stitch periods (ui_pieces.py): tile it unscaled (TILE_FIT would squeeze a whole band into small panels).
	sb.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	sb.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	sb.content_margin_left = content.x
	sb.content_margin_top = content.y
	sb.content_margin_right = content.z
	sb.content_margin_bottom = content.w
	return sb


static func _build() -> Theme:
	var t := Theme.new()
	t.default_font = font(500)
	t.default_font_size = 16

	t.set_stylebox("panel", "PanelContainer", box("card", 14, CARD_PAD, Vector4(16, 14, 16, 14)))
	t.set_stylebox("panel", "Panel", box("card", 14, CARD_PAD))
	for v in [["Inset", "card_inset", 10, 0], ["Selected", "card_selected", 10, 0],
			["RibbonNavy", "ribbon_navy", 8, PAD], ["RibbonRed", "ribbon_red", 8, PAD]]:
		t.set_type_variation(v[0], "PanelContainer")
		t.set_stylebox("panel", v[0], box(v[1], v[2], v[3], Vector4(10, 6, 10, 6)))
	t.set_type_variation("Bare", "PanelContainer")
	t.set_stylebox("panel", "Bare", StyleBoxEmpty.new())

	# Labels: dark ink on cardboard.
	t.set_color("font_color", "Label", Palette.INK)
	t.set_type_variation("Title", "Label")
	t.set_color("font_color", "Title", Palette.TITLE)
	t.set_font("font", "Title", font(650))
	t.set_type_variation("Header", "Label")
	t.set_color("font_color", "Header", Palette.CREAM)
	t.set_font("font", "Header", font(600))
	t.set_type_variation("Dim", "Label")
	t.set_color("font_color", "Dim", Palette.INK_DIM)
	t.set_color("font_color", "RichTextLabel", Palette.INK)
	t.set_color("default_color", "RichTextLabel", Palette.INK)

	_buttons(t, "Button", "btn", Palette.INK)
	t.set_type_variation("NavyButton", "Button")
	_buttons(t, "NavyButton", "btn_navy", Palette.CREAM)
	t.set_type_variation("RedButton", "Button")
	_buttons(t, "RedButton", "btn_red", Palette.CREAM)

	var sep := StyleBoxLine.new()
	sep.color = Color(Palette.INK_DIM, 0.45)
	sep.thickness = 2
	t.set_stylebox("separator", "HSeparator", sep)
	var vsep := StyleBoxLine.new()
	vsep.color = sep.color
	vsep.thickness = 2
	vsep.vertical = true
	t.set_stylebox("separator", "VSeparator", vsep)

	t.set_stylebox("background", "ProgressBar", box("bar_bg", 7, PAD, Vector4.ZERO))
	t.set_stylebox("fill", "ProgressBar", box("bar_mana", 7, PAD, Vector4.ZERO))
	# Sliders: the dark felt bar as the track, filled with the blue bar, a cardboard knob.
	var track := box("bar_bg", 7, PAD, Vector4.ZERO)
	track.content_margin_top = 6
	track.content_margin_bottom = 6
	t.set_stylebox("slider", "HSlider", track)
	t.set_stylebox("grabber_area", "HSlider", box("bar_mana", 7, PAD, Vector4.ZERO))
	t.set_stylebox("grabber_area_highlight", "HSlider", box("bar_mana", 7, PAD, Vector4.ZERO))
	var knob: Texture2D = load("res://assets/ui/knob.png")
	t.set_icon("grabber", "HSlider", knob)
	t.set_icon("grabber_highlight", "HSlider", load("res://assets/ui/knob_hl.png"))
	t.set_icon("grabber_disabled", "HSlider", knob)
	t.set_color("font_color", "ProgressBar", Palette.CREAM)

	t.set_color("font_color", "TooltipLabel", Palette.INK)
	t.set_stylebox("panel", "TooltipPanel", box("card_inset", 10, 0, Vector4(10, 6, 10, 6)))
	return t


static func _buttons(t: Theme, type: String, piece: String, ink: Color) -> void:
	var c := Vector4(11, 6, 11, 8)
	var hover := piece + "_hover" if piece != "btn" else "btn_hover"
	t.set_stylebox("normal", type, box(piece, 10, PAD, c))
	t.set_stylebox("hover", type, box(hover, 10, PAD, c))
	t.set_stylebox("pressed", type, box("btn_pressed" if piece == "btn" else hover, 10, PAD, Vector4(11, 8, 11, 6)))
	t.set_stylebox("hover_pressed", type, box("btn_pressed" if piece == "btn" else hover, 10, PAD, Vector4(11, 8, 11, 6)))
	t.set_stylebox("disabled", type, box("btn_disabled", 10, PAD, c))
	var focus := StyleBoxTexture.new()
	focus.texture = load(DIR + "focus.png")
	focus.set_texture_margin_all(14)
	focus.set_expand_margin_all(4)
	t.set_stylebox("focus", type, focus)
	t.set_font("font", type, font(600))
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		t.set_color(k, type, ink)
	t.set_color("font_disabled_color", type, Color(Palette.INK_DIM, 0.7))
