class_name UnitSprites
extends RefCounted
## Painted-plastic unit figures (assets/units/<unit id>.png, made by tools/art/art.py).
## Figures face right and stand on their feet at the bottom edge of the image.

static var _cache: Dictionary = {}  # unit id -> Texture2D or null
static var _scaled: Dictionary = {}  # "id@WxH" -> ImageTexture


static func get_texture(unit_id: String) -> Texture2D:
	if not _cache.has(unit_id):
		var path := "res://assets/units/%s.png" % unit_id
		_cache[unit_id] = load(path) as Texture2D if ResourceLoader.exists(path) else null
	return _cache[unit_id]


## On-screen size of a unit's figure: taller for higher tiers, never wider than max_w.
static func figure_size(tex: Texture2D, tier: int, base_h: float, max_w: float) -> Vector2:
	var h := base_h * (0.8 + 0.1 * tier)
	var s := h / tex.get_height()
	s = minf(s, max_w / tex.get_width())
	return tex.get_size() * s


## The figure pre-shrunk with Lanczos to exactly px_size screen pixels, so it can be drawn 1:1.
## Sharper than GPU mipmaps (which blend in a smaller, blurrier level). Cached per size.
static func get_scaled(unit_id: String, px_size: Vector2i) -> Texture2D:
	var tex := get_texture(unit_id)
	if tex == null or px_size.x < 1 or px_size.y < 1:
		return tex
	var key := "%s@%dx%d" % [unit_id, px_size.x, px_size.y]
	if not _scaled.has(key):
		var img := tex.get_image()
		if img == null:
			return tex
		img = img.duplicate() as Image
		img.clear_mipmaps()
		if img.is_compressed():
			img.decompress()
		img.resize(px_size.x, px_size.y, Image.INTERPOLATE_LANCZOS)
		_scaled[key] = ImageTexture.create_from_image(img)
	return _scaled[key]
