extends SceneTree
## Renders generated maps to PNG (headless). Usage:
## godot --headless --path . --script res://tools/map_preview.gd -- /abs/out.png [seed]

const T := 14
const TERRAIN_COL := [Color("#5f8a3a"), Color("#8a7448"), Color("#c9b47a"), Color("#4f6b4a"), Color("#e8eef0"), Color("#2f5d8a")]
const OBJ_COL := {
	"town": Color("#3a6cf0"), "fortress": Color("#000000"), "monster": Color("#e03030"),
	"mine": Color("#ff9a20"), "resource": Color("#ffe060"), "chest": Color("#ffffff"),
	"shrine": Color("#c060ff"), "dwelling": Color("#30e0d0"), "mage_tower": Color("#7a50ff"),
	"artifact": Color("#ff60c0"),
}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0]
	var seed_value := int(args[1]) if args.size() > 1 else 1
	var run := RunState.create(seed_value)
	var m := run.map
	var img := Image.create(m.width * T, m.height * T, false, Image.FORMAT_RGB8)
	for y in m.height:
		for x in m.width:
			var p := Vector2i(x, y)
			var c: Color = TERRAIN_COL[m.terrain_at(p)]
			if m.is_road(p):
				c = Color("#b08850")
			img.fill_rect(Rect2i(x * T, y * T, T, T), c)
			match m.deco[m.idx(p)]:
				AdventureMap.Deco.TREE:
					img.fill_rect(Rect2i(x * T + 2, y * T + 2, T - 4, T - 4), Color("#1f4a1f"))
				AdventureMap.Deco.MOUNTAIN:
					img.fill_rect(Rect2i(x * T + 2, y * T + 2, T - 4, T - 4), Color("#5a5048"))
				AdventureMap.Deco.ROCK:
					img.fill_rect(Rect2i(x * T + 4, y * T + 4, T - 8, T - 8), Color("#777777"))
			if m.guard_of(p) >= 0 and m.object_at(p) == null:
				img.fill_rect(Rect2i(x * T + 6, y * T + 6, 2, 2), Color("#e03030"))
	for o: MapObject in m.objects.values():
		img.fill_rect(Rect2i(o.pos.x * T + 2, o.pos.y * T + 2, T - 4, T - 4), OBJ_COL.get(o.kind, Color("#ff66ff")))
	var h := run.hero.pos
	img.fill_rect(Rect2i(h.x * T + 4, h.y * T, T - 8, T), Color("#00ffff"))
	img.save_png(out)
	var counts := {}
	for o: MapObject in m.objects.values():
		counts[o.kind] = counts.get(o.kind, 0) + 1
	print(counts)
	for o in m.objects_of_kind("monster"):
		pass
	var mons := m.objects_of_kind("monster").map(func(o): return "%s x%d" % [o.data["unit"], o.data["count"]])
	print("monsters: ", ", ".join(mons))
	print("warlord: ", m.objects[run.fortress_id].data["army"])
	quit()
