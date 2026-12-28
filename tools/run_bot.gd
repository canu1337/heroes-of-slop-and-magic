extends SceneTree
## Greedy bot that plays whole runs (logic only) to sanity-check difficulty.
## Prefer tools/bot.sh (same args): it splits the runs over all CPU cores.
## godot --headless --path . --script res://tools/run_bot.gd -- [seeds=10] [start=0] [warlord=X] [income=N] [gold=N] [meta=max] [heat=N] [faction=ID] [verbose]

const FIGHT_RATIO := 0.55      # fights monsters worth less than this share of its army
const ASSAULT_RATIO := 1.1     # storms the fortress when army value >= this x warlord value

# Rough human pace model (seconds) used to estimate how long a run takes to play by hand.
const T_DAY := 8.0             # look around, plan, end the day
const T_ORDER := 5.0           # pick a destination, click twice
const T_TILE := 0.07           # walking animation (MapScreen.STEP_TIME)
const T_EVENT := 1.5           # read a pickup / flag / shrine message
const T_VISIT := 25.0          # recruit dialog
const T_BATTLE := 15.0         # encounter dialog, battle setup and end screen
const T_ACTION := 4.0          # one player activation in a manual battle (+ AI playback)
const T_BUILD := 15.0          # open the town screen, read, build

var pace := {}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var seeds := int(args[0]) if args.size() > 0 else 10
	var verbose := args.has("verbose")
	var start := 0  # first seed index (tools/bot.sh gives each process its own slice)
	for a in args:
		if a.begins_with("start="):
			start = int(a.substr(6))
	for a in args:
		if a.begins_with("warlord="):
			MapGenerator.warlord_strength = float(a.substr(8))
		if a.begins_with("wl_power="):
			MapGenerator.warlord_power = int(a.substr(9))
		if a.begins_with("wl_knowledge="):
			MapGenerator.warlord_knowledge = int(a.substr(13))
		if a.begins_with("income="):  # override town_income for balance sweeps
			Economy.get_value("town_income")
			Economy._data["town_income"] = int(a.substr(7))
		if a.begins_with("gold="):  # override starting gold
			Economy.get_value("start_resources")["gold"] = int(a.substr(5))
	var meta_max := args.has("meta=max")
	var heat := 0
	var faction := "bastion"
	for a in args:
		if a.begins_with("heat="):
			heat = int(a.substr(5))
		if a.begins_with("faction="):
			faction = a.substr(8)
	var levels := {}
	if meta_max:
		for u in Meta.upgrades():
			levels[u["id"]] = u["costs"].size()
	var mods := Meta.mods_for(levels, heat)
	var wins := 0
	var renown := 0
	var minutes := 0.0
	for s in seeds:
		var run := RunState.create(1000 + start + s, faction, mods)
		pace = {"orders": 0, "tiles": 0, "events": 0, "visits": 0, "battles": 0, "actions": 0, "builds": 0}
		_play(run, verbose)
		var secs: float = run.day * T_DAY + pace["orders"] * T_ORDER + pace["tiles"] * T_TILE \
			+ pace["events"] * T_EVENT + pace["visits"] * T_VISIT + pace["battles"] * T_BATTLE + pace["actions"] * T_ACTION + pace["builds"] * T_BUILD
		minutes += secs / 60.0
		var left := {}
		for o: MapObject in run.map.objects.values():
			if o.kind in ["resource", "chest", "monster"] or (o.kind == "mine" and o.data["owner"] != 0) \
					or (o.kind == "shrine" and not run.hero.visited.has(o.id)):
				left[o.kind] = left.get(o.kind, 0) + 1
		print("  pace: ~%d min  %s  left %s  seen %d%%" % [roundi(secs / 60.0), pace, left, roundi(100.0 * _seen(run))])
		var wl := _army_value(run.map.objects[run.fortress_id].data["army"]) if run.map.objects.has(run.fortress_id) else 0
		print("seed %d: %s day %d  renown %d  army %d  warlord %d  battles %d  gathered %d  kills %d" % [
			1000 + start + s, "WIN " if run.won else "lose", run.day, run.renown(), run.hero.army_value(), wl,
			run.stats["battles_won"], run.stats["gathered_value"], run.stats["kills_value"]])
		wins += int(run.won)
		renown += run.renown()
	print("wins %d / %d, avg renown %d, est. %d min/run (all battles manual)" % [wins, seeds, renown / maxi(1, seeds), roundi(minutes / maxi(1, seeds))])
	print("TOTAL %d %d %d %.3f" % [wins, seeds, renown, minutes])  # parsed by tools/bot.sh
	quit()


static func _seen(run: RunState) -> float:
	var n := 0
	for x in run.map.width:
		for y in run.map.height:
			n += int(run.map.is_explored(Vector2i(x, y)))
	return float(n) / (run.map.width * run.map.height)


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
		if not run.choices.is_empty():
			var c: Dictionary = run.choices[0]
			if c["kind"] == "artifact":
				run.choose(_artifact_choice(run, c["artifact"]))
			else:
				run.choose(0 if c["kind"] == "chest" else c["level"] % 2)  # gold; alternate attack/defense
			continue
		if not run.pending.is_empty():
			var req := run.pending_battle_request()
			var b := Battle.new()
			b.setup(req["armies"], req["heroes"], req["seed"])
			while not b.is_over():
				if b.current != null and b.current.side == 0:
					pace["actions"] += 1
				b.perform(BattleAI.choose_action(b))
			var r := RunState.battle_result(b)
			run.resolve_battle(r)
			pace["battles"] += 1
			if verbose:
				print("  day %d battle %s -> %s" % [run.day, run.pending.get("kind", "done"), "won" if r["winner"] == 0 else "lost"])
			continue
		_build_something(run)
		_recruit_here(run)
		_shop(run)
		var target := _choose_target(run)
		var ev0 := run.events.size()
		var moved := 0 if target.x < 0 else run.move_hero(target)
		if moved == 0:
			run.end_day()
		else:
			pace["orders"] += 1
			pace["tiles"] += moved
			for i in range(ev0, run.events.size()):
				if run.events[i]["type"] in ["pickup", "flag_mine", "shrine"]:
					pace["events"] += 1


const BUILD_ORDER := ["dwelling_3", "town_hall", "caravan", "dwelling_4", "well", "market", "dwelling_5", "upgrade_4",
	"upgrade_3", "city_hall", "upgrade_5", "citadel", "upgrade_2", "smithy", "mage_guild", "upgrade_1"]
## Gold kept back for next week's recruits before shopping (none in the last week).
const SHOP_RESERVE := 5000

## Builds the first affordable building in BUILD_ORDER (once a day); buys a missing rare
## resource for the top dwelling at the market.
func _build_something(run: RunState) -> void:
	if run.built_today():
		return
	if run.is_built("market") and not run.is_built("dwelling_5") and run.is_built("dwelling_4"):
		var rare := Buildings.rare_for(run.faction)
		var need: int = Buildings.cost_for("dwelling_5", run.faction)[rare] - run.resources[rare]
		if need > 0 and run.resources["gold"] >= need * 400 + 3500:
			run.market_buy(rare, need)
	for b in BUILD_ORDER:
		if not _worth_building(run, b):
			continue
		if run.build(b):
			pace["builds"] += 1
			return


## Skips buildings that can't pay off before the run ends.
func _worth_building(run: RunState, b: String) -> bool:
	var d := Buildings.get_def(b)
	if d.has("income"):
		var cost := Buildings.cost_for(b, run.faction)
		return int(d["income"]["gold"]) * (run.days_left() - 1) > int(cost["gold"]) * 1.3
	if d.has("growth"):
		return run.days_left() > 8  # at least one more week's growth
	if b == "market":
		return not run.is_built("dwelling_5") and run.resources[Buildings.rare_for(run.faction)] < 3
	return true


func _recruit_here(run: RunState) -> void:
	for o: MapObject in run.map.objects.values():
		var near := maxi(absi(o.pos.x - run.hero.pos.x), absi(o.pos.y - run.hero.pos.y)) <= 1
		if (o.kind == "town" or o.kind == "dwelling") and (near or (o.kind == "town" and run.by_caravan(o.id))):
			var units := run.recruit_pool(o.id).keys()
			units.sort_custom(func(a, b): return UnitDB.get_type(a).tier > UnitDB.get_type(b).tier)
			var bought := false
			for u in units:
				bought = run.recruit(o.id, u, run.max_recruitable(o.id, u)) or bought
			if o.kind == "town" and near:
				var slots := range(run.hero.army.size())
				slots.sort_custom(func(a, b): return _slot_tier(run, a) > _slot_tier(run, b))
				for i in slots:
					bought = run.upgrade_slot(i) or bought
			if bought:
				pace["visits"] += 1


static func _slot_tier(run: RunState, i: int) -> int:
	var e = run.hero.army[i]
	return 0 if e == null else UnitDB.get_type(e["unit"]).tier


## Spends gold above the reserve (all of it in the last week) at the shops: the cheapest lesson,
## battle artifacts, then spells, while anything is affordable.
func _shop(run: RunState) -> void:
	if not run.can_act():
		return
	var reserve := 0 if run.days_left() <= 7 else SHOP_RESERVE
	for guard in 20:
		var options := []  # [price, callable]
		for stat in ["attack", "defense", "power", "knowledge"]:
			if run.shop_block("train", stat) == "":
				options.append([run.train_price(stat), run.shop_train.bind(stat)])
		for id in run.shop_artifacts():
			if run.shop_block("artifact", id) == "":
				options.append([run.artifact_price(id), run.shop_buy_artifact.bind(id)])
		for id in run.shop_spells():
			if run.shop_block("spell", id) == "":
				options.append([run.spell_price(id), run.shop_buy_spell.bind(id)])
		options = options.filter(func(o): return run.resources["gold"] - int(o[0]) >= reserve)
		if options.is_empty():
			return
		options.sort_custom(func(a, b): return a[0] < b[0])
		options[0][1].call()


## Swap the least valuable carried artifact if the new one is worth more, else leave it.
static func _artifact_choice(run: RunState, id: String) -> int:
	var worst := -1
	for i in run.hero.artifacts.size():
		if worst < 0 or Artifacts.get_def(run.hero.artifacts[i])["value"] < Artifacts.get_def(run.hero.artifacts[worst])["value"]:
			worst = i
	if worst >= 0 and Artifacts.get_def(id)["value"] > Artifacts.get_def(run.hero.artifacts[worst])["value"]:
		return worst
	return run.hero.artifacts.size()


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
			"artifact":
				want = run.hero.has_free_artifact_slot() or _artifact_choice(run, o.data["artifact"]) < run.hero.artifacts.size()
			"mine":
				want = o.data["owner"] != 0
			"shrine", "mage_tower":
				want = not run.hero.visited.has(o.id)
			"dwelling":
				want = o.data["available"] > 0 and run.max_recruitable(o.id, o.data["unit"]) > 0
			"town":
				want = town_has and run.day_of_week() <= 2 and not run.is_built("caravan")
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
