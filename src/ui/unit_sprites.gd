class_name UnitSprites
extends RefCounted
## Toy sprites made by tools/art/art.py: unit figures (assets/units/<unit id>.png) and battlefield
## props (assets/objects/<id>.png). They face right and stand at the bottom edge of the image.
## get_scaled / get_scaled_path give a copy pre-shrunk to exact screen pixels (draw it 1:1).

static var _cache: Dictionary = {}  # res path -> Texture2D or null
static var _scaled: Dictionary = {}  # "path@WxH" -> ImageTexture
static var _feet: Dictionary = {}  # path -> float


static func get_texture(unit_id: String) -> Texture2D:
	return load_path("res://assets/units/%s.png" % unit_id)


static func load_path(path: String) -> Texture2D:
	if not _cache.has(path):
		_cache[path] = load(path) as Texture2D if ResourceLoader.exists(path) else null
	return _cache[path]


## On-screen size of a unit's figure: taller for higher tiers, never wider than max_w.
static func figure_size(tex: Texture2D, tier: int, base_h: float, max_w: float) -> Vector2:
	var h := base_h * (0.8 + 0.1 * tier)
	var s := h / tex.get_height()
	s = minf(s, max_w / tex.get_width())
	return tex.get_size() * s


## The figure pre-shrunk with Lanczos to exactly px_size screen pixels, so it can be drawn 1:1.
## Sharper than GPU mipmaps (which blend in a smaller, blurrier level). Cached per size.
static func get_scaled(unit_id: String, px_size: Vector2i) -> Texture2D:
	return get_scaled_path("res://assets/units/%s.png" % unit_id, px_size)


## The sprite pre-shrunk with Lanczos to exactly px_size screen pixels, so it can be drawn 1:1.
## Sharper than GPU mipmaps (which blend in a smaller, blurrier level). Cached per size.
## `pad` adds that many transparent pixels around the image (the texture grows by 2 * pad): for drawing on
## a canvas item with texture repeat on (the map), where filtering at a sub-pixel position would otherwise
## wrap the bottom row onto the top edge as a thin line.
static func get_scaled_path(path: String, px_size: Vector2i, pad := 0) -> Texture2D:
	var tex := load_path(path)
	if tex == null or px_size.x < 1 or px_size.y < 1:
		return tex
	var key := "%s@%dx%d+%d" % [path, px_size.x, px_size.y, pad]
	if not _scaled.has(key):
		var img := tex.get_image()
		if img == null:
			return tex
		img = img.duplicate() as Image
		img.clear_mipmaps()
		if img.is_compressed():
			img.decompress()
		img.resize(px_size.x, px_size.y, Image.INTERPOLATE_LANCZOS)
		if pad > 0:
			img.convert(Image.FORMAT_RGBA8)
			var big := Image.create_empty(px_size.x + 2 * pad, px_size.y + 2 * pad, false, Image.FORMAT_RGBA8)
			big.blit_rect(img, Rect2i(Vector2i.ZERO, px_size), Vector2i(pad, pad))
			img = big
		_scaled[key] = ImageTexture.create_from_image(img)
	return _scaled[key]


## Where the sprite stands, as a fraction of its width: the middle of the opaque pixels in its bottom
## rows (a hydra's heads or a raised weapon push the image centre away from the feet).
static func foot_x(path: String) -> float:
	if not _feet.has(path):
		var tex := load_path(path)
		var img: Image = tex.get_image() if tex != null else null
		var fx := 0.5
		if img != null:
			img = img.duplicate() as Image
			if img.is_compressed():
				img.decompress()
			var w := img.get_width()
			var h := img.get_height()
			var sum := 0.0
			var n := 0
			for y in range(int(h * 0.88), h):
				for x in w:
					if img.get_pixel(x, y).a > 0.5:
						sum += x
						n += 1
			if n > 0:
				fx = sum / n / w
		_feet[path] = fx
	return _feet[path]


static func unit_path(unit_id: String) -> String:
	return "res://assets/units/%s.png" % unit_id
