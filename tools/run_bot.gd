extends SceneTree
## Greedy bot that plays whole runs (logic only) to sanity-check difficulty.
## godot --headless --path . --script res://tools/run_bot.gd -- [seeds=10] [verbose]

const FIGHT_RATIO := 0.55      # fights monsters worth less than this share of its army
const ASSAULT_RATIO := 1.1     # storms the fortress when army value >= this x warlord value


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var seeds := int(args[0]) if args.size() > 0 else 10
	var verbose := args.has("verbose")
	for a in args:
		if a.begins_with("warlord="):
			MapGenerator.warlord_strength = float(a.substr(8))
	var wins := 0
	var renown := 0
	for s in seeds:
		var run := RunState.create(1000 + s)
		_play(run, verbose)
		var wl := _army_value(run.map.objects[run.fortress_id].data["army"]) if run.map.objects.has(run.fortress_id) else 0
		print("seed %d: %s day %d  renown %d  army %d  warlord %d  battles %d  gathered %d  kills %d" % [
			1000 + s, "WIN " if run.won else "lose", run.day, run.renown(), run.hero.army_value(), wl,
			run.stats["battles_won"], run.stats["gathered_value"], run.stats["kills_value"]])
		wins += int(run.won)
		renown += run.renown()
	print("wins %d / %d, avg renown %d" % [wins, seeds, renown / seeds])
	quit()


static func _army_value(army: Array) -> int:
	var v := 0
	for e in army:
		if e != null:
			v += UnitDB.get_type(e["unit"]).value * e["count"]
	return v


func _monster_value(o: MapObject) -> int:
	return UnitDB.get_type(o.data["unit"]).value * o.data["count"]


func _play(run: RunState, verbose: bool) -> void:
	var guard := 0
	while not run.over and guard < 5000:
		guard += 1
		if not run.pending.is_empty():
			var r := run.quick_combat()
			if verbose:
				print("  day %d battle %s -> %s" % [run.day, run.pending.get("kind", "done"), "won" if r["winner"] == 0 else "lost"])
			continue
		_recruit_here(run)
		var target := _choose_target(run)
		if target.x < 0 or run.move_hero(target) == 0:
			run.end_day()


func _recruit_here(run: RunState) -> void:
	for o: MapObject in run.map.objects.values():
		if (o.kind == "town" or o.kind == "dwelling") and maxi(absi(o.pos.x - run.hero.pos.x), absi(o.pos.y - run.hero.pos.y)) <= 1:
			var units := run.recruit_pool(o.id).keys()
			units.sort_custom(func(a, b): return UnitDB.get_type(a).tier > UnitDB.get_type(b).tier)
			for u in units:
				run.recruit(o.id, u, run.max_recruitable(o.id, u))


func _choose_target(run: RunState) -> Vector2i:
	var army := run.hero.army_value()
	var fort: MapObject = run.map.objects[run.fortress_id]
	if army >= ASSAULT_RATIO * _army_value(fort.data["army"]) or run.days_left() <= 2:
		return fort.pos
	var best := Vector2i(-1, -1)
	var best_cost := 1 << 30
	var town: MapObject = run.map.objects[run.town_id]
	var town_has := false
	for u in town.data["pool"]:
		if town.data["pool"][u] > 0 and run.max_recruitable(run.town_id, u) > 0:
			town_has = true
	for o: MapObject in run.map.objects.values():
		var want := false
		match o.kind:
			"resource", "chest":
				want = true
			"mine":
				want = o.data["owner"] != 0
			"shrine":
				want = not run.hero.visited.has(o.id)
			"dwelling":
				want = o.data["available"] > 0 and run.max_recruitable(o.id, o.data["unit"]) > 0
			"town":
				want = town_has and run.day_of_week() <= 2
			"monster":
				want = _monster_value(o) < FIGHT_RATIO * army
		if not want:
			continue
		var g := run.map.guard_of(o.pos)
		if g >= 0 and g != o.id and _monster_value(run.map.objects[g]) >= FIGHT_RATIO * army:
			continue
		var res := run.path_to(o.pos)
		if res.is_empty():
			continue
		# A guarded destination means fighting its guard on the way in.
		var last: Vector2i = res["path"][-2] if res["path"].size() >= 2 else o.pos
		var cost: int = res["costs"][-1]
		if o.kind == "town":
			cost /= 3
		if cost < best_cost:
			best_cost = cost
			best = o.pos
	return best
