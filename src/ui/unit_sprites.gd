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
	var key := scaled_key(path, px_size, pad)
	if not _scaled.has(key):
		misses += 1
		var img := tex.get_image()
		if img == null:
			return tex
		_scaled[key] = ImageTexture.create_from_image(scale_image(img, px_size, pad))
	return _scaled[key]


static func scaled_key(path: String, px_size: Vector2i, pad: int) -> String:
	return "%s@%dx%d+%d" % [path, px_size.x, px_size.y, pad]


static func has_scaled(key: String) -> bool:
	return _scaled.has(key)


## The resize itself (pure: safe on a worker thread). `img` is not changed.
static func scale_image(img: Image, px_size: Vector2i, pad: int) -> Image:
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
	return img


## Scales ahead of time on worker threads (sizes the map will want at the next zoom level), so the
## redraw then finds them cached. jobs: [[path, px_size, pad], ...]. Call poll_prefetch() each frame;
## does nothing without thread support (the web build), where it would only stall.
static var _jobs: Array = []
static var misses := 0  # scaled on the spot (tests / perf probes)  # [task id, key, result holder]


static func prefetch(jobs: Array) -> void:
	if not OS.has_feature("threads"):
		return
	var queued := {}
	for j in _jobs:
		queued[j[1]] = true
	for job: Array in jobs:
		var key := scaled_key(job[0], job[1], job[2])
		if _scaled.has(key) or queued.has(key):
			continue
		var tex := load_path(job[0])
		var img: Image = tex.get_image() if tex != null else null
		if img == null:
			continue
		queued[key] = true
		var holder := [null]
		var size: Vector2i = job[1]
		var pad: int = job[2]
		var id := WorkerThreadPool.add_task(func() -> void: holder[0] = scale_image(img, size, pad), false, "sprite prefetch")
		_jobs.append([id, key, holder])


## Turns finished prefetches into textures (main thread). True while some are still running.
static func poll_prefetch() -> bool:
	var left: Array = []
	for j: Array in _jobs:
		if WorkerThreadPool.is_task_completed(j[0]):
			WorkerThreadPool.wait_for_task_completion(j[0])
			if j[2][0] != null and not _scaled.has(j[1]):
				_scaled[j[1]] = ImageTexture.create_from_image(j[2][0])
		else:
			left.append(j)
	_jobs = left
	return not _jobs.is_empty()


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
