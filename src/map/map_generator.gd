class_name MapGenerator
extends RefCounted
## Procedural adventure map for one run.
##  0. A biome (terrain mix, local monsters, one twist), a layout and a landmark (data/biomes.json).
##  1. Noise terrain + blocking decorations (forests, mountains, lakes) from the biome.
##  2. Player start and Warlord fortress per the layout (canonical: start west / south-west), its
##     feature (river with fords, mountain ring), cleared areas.
##  3. Road network: minimum spanning tree over start, fortress and a few hubs, carved with A*.
##  4. Unreachable pockets are filled in.
##  5. Objects placed by difficulty = path distance from start: mines, piles, chests, shrines,
##     dwellings, guards on the main road, guards next to valuable objects, wandering monsters,
##     the biome's twist and the landmark.
##  6. The whole map is rotated / mirrored at random (8 ways), so the start can be in any corner or side.

const SIZE := 36
## Warlord army = this x (weeks of full faction growth).
static var warlord_strength := 0.77
## Unit factions never placed as map monsters.
const NOT_MONSTERS := ["summon", "warlord"]
static var warlord_power := 2
static var warlord_knowledge := 2
const HUBS := 5
const MONSTER_VALUE_MIN := 300.0
const MONSTER_VALUE_MAX := 9500.0
const MONSTER_CURVE := 2.2
const MIXED_MIN_D := 0.3
const MIXED_CHANCE := 0.35

static var _neutral_pool: Array = []


static func generate(run: RunState, size := SIZE) -> void:
	var rng := run.rng
	var m := AdventureMap.new(size, size)
	run.map = m
	var bd := biome_data()
	m.biome = _pick_weighted(rng, bd["biomes"])
	m.layout = _pick_weighted(rng, bd["layouts"])
	var landmark := _pick_weighted(rng, bd["landmarks"])
	var biome: Dictionary = bd["biomes"][m.biome]
	_terrain(m, rng, biome)
	var start := Vector2i(3, size - 4)
	var fort := Vector2i(size - 4, 3)
	var protect := {}  # tiles roads and clearings must leave alone (the ring's peaks, the river)
	match m.layout:
		"center":
			fort = Vector2i(size / 2, size / 2)
		"river":
			start = Vector2i(3, size / 2 + rng.randi_range(-8, 8))
			fort = Vector2i(size - 4, size / 2 + rng.randi_range(-8, 8))
			protect = _river(m, rng)
		"ring":
			start = Vector2i(3, size / 2 + rng.randi_range(-3, 3))
			fort = Vector2i(size - 4, size / 2 + rng.randi_range(-3, 3))
			protect = _peaks(m, rng)
	_clear_area(m, start, 2)
	_clear_area(m, fort, 2)
	var hubs := _pick_hubs(m, rng, [start, fort], protect)
	var main_road := _roads(m, rng, start, fort, hubs, protect)
	_fill_pockets(m, start)
	var dist := _distance_field(m, start)
	var max_d := 1
	for d in dist.values():
		max_d = maxi(max_d, d)

	# Town, hero, fortress
	var built := Buildings.start_built()
	for b in run.mods["prebuilt"]:
		if not built.has(b):
			built.append(b)
	var town := m.add_object("town", start, {"faction": run.faction, "built": built,
		"built_day": 0, "pool": _starting_pool(run.faction, built)})
	run.town_id = town.id
	run.hero.pos = start + Vector2i(1, 0)
	run.hero.set_army(_starting_army(run.faction, float(run.mods["army_mult"])))
	var warlord_army := _warlord_army(run)
	var fortress := m.add_object("fortress", fort, {"army": warlord_army, "hero": _warlord_hero(run, warlord_army)})
	run.fortress_id = fortress.id

	var ctx := {"m": m, "rng": rng, "dist": dist, "max_d": float(max_d), "start": start, "fort": fort,
		"main_road": main_road, "faction": run.faction, "run": run, "monster_mult": float(run.mods["monster_mult"]),
		"biome_monsters": biome["monsters"]}
	_place_road_guards(ctx)
	# Mines: the first wood and ore mines are close and unguarded.
	_place(ctx, "mine", {"res": "wood", "owner": -1}, 0.08, 0.25, false)
	_place(ctx, "mine", {"res": "ore", "owner": -1}, 0.08, 0.25, false)
	_place(ctx, "mine", {"res": "wood", "owner": -1}, 0.35, 0.7, true)
	_place(ctx, "mine", {"res": "ore", "owner": -1}, 0.35, 0.7, true)
	_place(ctx, "mine", {"res": "crystal", "owner": -1}, 0.3, 0.65, true)
	_place(ctx, "mine", {"res": "ichor", "owner": -1}, 0.3, 0.65, true)
	_place(ctx, "mine", {"res": "gold", "owner": -1}, 0.25, 0.5, true)
	_place(ctx, "mine", {"res": "gold", "owner": -1}, 0.55, 0.9, true)
	for stat in ["attack", "defense", "attack", "defense"]:
		_place(ctx, "shrine", {"stat": stat, "amount": 1}, 0.2, 0.85, true)
	_place(ctx, "mage_tower", {"max_level": 1}, 0.1, 0.35, false)
	_place(ctx, "mage_tower", {"max_level": 2}, 0.35, 0.65, true)
	_place(ctx, "mage_tower", {"max_level": 3}, 0.6, 0.9, true)
	for i in 2:
		var unit: String = ["harpy", "wolf", "bandit", "ogre"][rng.randi_range(0, 3)]
		_place(ctx, "dwelling", {"unit": unit, "available": UnitDB.get_type(unit).growth}, 0.2, 0.7, true)
	for i in 6:
		var d := rng.randf_range(0.15, 0.95)
		_place(ctx, "chest", {"gold": int(snappedf(800 + 1200 * d, 50))}, d - 0.1, d + 0.1, rng.randf() < 0.5)
	for i in 24:
		var d := rng.randf_range(0.03, 0.95)
		var roll := rng.randf()
		var res: String
		var amount: int
		if roll < 0.4:
			res = "gold"
			amount = int(snappedf(rng.randf_range(300, 700) * (1.0 + d), 50))
		elif roll < 0.75:
			res = ["wood", "ore"][rng.randi_range(0, 1)]
			amount = rng.randi_range(3, 6)
		else:
			res = ["crystal", "ichor"][rng.randi_range(0, 1)]
			amount = rng.randi_range(2, 4)
		_place(ctx, "resource", {"res": res, "amount": amount}, d - 0.08, d + 0.08, false)
	var lean: bool = biome["twist"] == "lean_winter"
	for i in (3 if lean else 6):
		var d := rng.randf_range(0.25, 0.95)
		var spot := _free_spot(ctx, d - 0.1, d + 0.1, false)
		if spot.x >= 0:
			_add_monster(ctx, spot, 0.15 if lean else 0.0)
	_apply_twist(ctx, biome["twist"])
	_place_landmark(ctx, landmark)
	_place_artifacts(ctx)
	_transform(run, rng.randi_range(0, 7))


# --- Terrain ----------------------------------------------------------------------

static func _terrain(m: AdventureMap, rng: RandomNumberGenerator, biome: Dictionary) -> void:
	var bands: Array = []
	for b: Array in biome["terrain"]:
		bands.append([float(b[0]), terrain_id(b[1])])
	var mountains_on := {}
	for t: String in biome["mountains_on"]:
		mountains_on[terrain_id(t)] = true
	var threshold := float(biome["obstacle"])
	var n_ter := FastNoiseLite.new()
	n_ter.seed = rng.randi()
	n_ter.frequency = 0.07
	var n_obs := FastNoiseLite.new()
	n_obs.seed = rng.randi()
	n_obs.frequency = 0.11
	n_obs.fractal_octaves = 2
	for y in m.height:
		for x in m.width:
			var p := Vector2i(x, y)
			var i := m.idx(p)
			var v := n_ter.get_noise_2d(x, y)
			var t: int = bands[-1][1]
			for b: Array in bands:
				if v < b[0]:
					t = b[1]
					break
			m.terrain[i] = t
			if t == AdventureMap.Terrain.WATER:
				continue
			var o := n_obs.get_noise_2d(x, y)
			if o > threshold:
				m.deco[i] = AdventureMap.Deco.MOUNTAIN if mountains_on.has(t) else AdventureMap.Deco.TREE
			elif rng.randf() < 0.04:
				m.deco[i] = AdventureMap.Deco.ROCK
			# Map border is impassable.
			if x == 0 or y == 0 or x == m.width - 1 or y == m.height - 1:
				m.deco[i] = AdventureMap.Deco.MOUNTAIN


static func _clear_area(m: AdventureMap, c: Vector2i, r: int) -> void:
	for y in range(c.y - r, c.y + r + 1):
		for x in range(c.x - r, c.x + r + 1):
			var p := Vector2i(x, y)
			if m.in_bounds(p) and x > 0 and y > 0 and x < m.width - 1 and y < m.height - 1:
				m.terrain[m.idx(p)] = AdventureMap.Terrain.GRASS
				m.deco[m.idx(p)] = AdventureMap.Deco.NONE


static func _pick_hubs(m: AdventureMap, rng: RandomNumberGenerator, fixed: Array, protect := {}) -> Array[Vector2i]:
	var hubs: Array[Vector2i] = []
	for attempt in 400:
		if hubs.size() >= HUBS:
			break
		var p := Vector2i(rng.randi_range(4, m.width - 5), rng.randi_range(4, m.height - 5))
		var ok := true
		for d in [Vector2i.ZERO] + AdventureMap.DIRS:
			if protect.has(p + d):
				ok = false
		for q in fixed + hubs:
			if (p - q).length() < 9.0:
				ok = false
				break
		if ok:
			hubs.append(p)
			_clear_area(m, p, 1)
	return hubs


## Carves roads; returns the main road (start -> fortress) as a tile list.
static func _roads(m: AdventureMap, rng: RandomNumberGenerator, start: Vector2i, fort: Vector2i, hubs: Array[Vector2i],
		protect := {}) -> Array[Vector2i]:
	var nodes: Array[Vector2i] = [start, fort]
	nodes.append_array(hubs)
	# Prim's MST on euclidean distance.
	var in_tree := {0: true}
	var edges: Array = []
	while in_tree.size() < nodes.size():
		var best := [-1, -1, INF]
		for a in in_tree:
			for b in nodes.size():
				if in_tree.has(b):
					continue
				var d := (nodes[a] - nodes[b]).length()
				if d < best[2]:
					best = [a, b, d]
		in_tree[best[1]] = true
		edges.append([best[0], best[1]])
	# One extra loop edge so there is sometimes a way around a guard.
	if hubs.size() >= 2:
		edges.append([rng.randi_range(2, nodes.size() - 1), rng.randi_range(2, nodes.size() - 1)])
	for e in edges:
		if e[0] != e[1]:
			_carve(m, nodes[e[0]], nodes[e[1]], protect)
	# The main road is the road path from start to the fortress.
	return _road_path(m, start, fort)


## A* that prefers existing roads and open ground; clears whatever it crosses.
static func _carve(m: AdventureMap, a: Vector2i, b: Vector2i, protect := {}) -> void:
	var dist := {a: 0.0}
	var parent := {}
	var open := [[0.0, a]]
	while not open.is_empty():
		var top: Array = AdventureMap._heap_pop(open)
		var p: Vector2i = top[1]
		if p == b:
			break
		for d in AdventureMap.DIRS:
			var n := p + d
			if n.x < 1 or n.y < 1 or n.x >= m.width - 1 or n.y >= m.height - 1 or protect.has(n):
				continue
			var step := 1.0 if d.x == 0 or d.y == 0 else 1.45
			if m.is_road(n):
				step *= 0.4
			elif m.terrain_at(n) == AdventureMap.Terrain.WATER:
				step *= 8.0
			elif m.deco[m.idx(n)] != AdventureMap.Deco.NONE:
				step *= 4.0
			var nc: float = dist[p] + step
			if nc < dist.get(n, INF):
				dist[n] = nc
				parent[n] = p
				AdventureMap._heap_push(open, [nc + (b - n).length(), n])
	if not parent.has(b) and a != b:
		return  # walled off (a protected feature in the way): no road
	var p := b
	while true:
		var i := m.idx(p)
		m.road[i] = 1
		m.deco[i] = AdventureMap.Deco.NONE
		if m.terrain[i] == AdventureMap.Terrain.WATER:
			m.terrain[i] = AdventureMap.Terrain.DIRT
		if p == a:
			break
		p = parent[p]


## Shortest path along road tiles only.
static func _road_path(m: AdventureMap, a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var parent := {a: a}
	var queue: Array[Vector2i] = [a]
	var head := 0
	while head < queue.size():
		var p := queue[head]
		head += 1
		if p == b:
			break
		for d in AdventureMap.DIRS:
			var n := p + d
			if m.in_bounds(n) and m.is_road(n) and not parent.has(n):
				parent[n] = p
				queue.append(n)
	var path: Array[Vector2i] = []
	if not parent.has(b):
		return path
	var p := b
	while p != a:
		path.push_front(p)
		p = parent[p]
	path.push_front(a)
	return path


static func _fill_pockets(m: AdventureMap, start: Vector2i) -> void:
	var reach := m.reachable_from(start, true)
	for y in m.height:
		for x in m.width:
			var p := Vector2i(x, y)
			if m.is_passable(p) and not reach.has(p):
				m.deco[m.idx(p)] = AdventureMap.Deco.TREE


static func _distance_field(m: AdventureMap, start: Vector2i) -> Dictionary:
	var dist := {start: 0}
	var queue: Array[Vector2i] = [start]
	var head := 0
	while head < queue.size():
		var p := queue[head]
		head += 1
		for d in AdventureMap.DIRS:
			var n := p + d
			if m.is_passable(n) and not dist.has(n):
				dist[n] = dist[p] + 1
				queue.append(n)
	return dist


# --- Objects --------------------------------------------------------------------------

static func _difficulty(ctx: Dictionary, p: Vector2i) -> float:
	return clampf(ctx["dist"].get(p, 0) / ctx["max_d"], 0.0, 1.0)


## A random free tile with difficulty in [dmin, dmax], not on a road, away from other objects.
static func _free_spot(ctx: Dictionary, dmin: float, dmax: float, allow_road: bool) -> Vector2i:
	var m: AdventureMap = ctx["m"]
	var rng: RandomNumberGenerator = ctx["rng"]
	for widen in 4:
		var lo := dmin - 0.08 * widen
		var hi := dmax + 0.08 * widen
		for attempt in 120:
			var p := Vector2i(rng.randi_range(1, m.width - 2), rng.randi_range(1, m.height - 2))
			if not m.is_passable(p) or (m.is_road(p) and not allow_road):
				continue
			var d := _difficulty(ctx, p)
			if d < lo or d > hi or not ctx["dist"].has(p):
				continue
			if (p - ctx["start"]).length() < 3.5 or (p - ctx["fort"]).length() < 3.0:
				continue
			if _crowded(m, p):
				continue
			return p
	return Vector2i(-1, -1)


static func _crowded(m: AdventureMap, p: Vector2i) -> bool:
	if m.object_at(p) != null or m.guard_of(p) >= 0:
		return true
	for d in AdventureMap.DIRS:
		if m.object_at(p + d) != null:
			return true
	return false


## Minor artifacts near the start (unguarded), majors mid-map, the relic near the Warlord.
## Seeded on their own RNG so adding artifacts doesn't reshuffle which ones appear.
static func _place_artifacts(ctx: Dictionary) -> void:
	var run: RunState = ctx["run"]
	var r := RandomNumberGenerator.new()
	r.seed = hash([run.seed_value, "map_artifacts"])
	var counts: Dictionary = Artifacts.data()["placement"]
	var ranges := {"minor": [0.08, 0.4, false], "major": [0.35, 0.7, true], "relic": [0.65, 0.92, true]}
	for rarity in Artifacts.RARITIES:
		var pool := Artifacts.pool(rarity)
		for i in int(counts.get(rarity, 0)):
			if pool.is_empty():
				break
			var id: String = pool.pop_at(r.randi() % pool.size())
			var rg: Array = ranges[rarity]
			_place(ctx, "artifact", {"artifact": id}, rg[0], rg[1], rg[2])


static func _place(ctx: Dictionary, kind: String, data: Dictionary, dmin: float, dmax: float, guarded: bool) -> MapObject:
	var spot := _free_spot(ctx, dmin, dmax, false)
	if spot.x < 0:
		return null
	var m: AdventureMap = ctx["m"]
	var o := m.add_object(kind, spot, data)
	if guarded:
		# Guard on the neighbour closest to the start, so the approach is covered.
		var best := Vector2i(-1, -1)
		var best_d := 1 << 30
		for d in AdventureMap.DIRS:
			var n := spot + d
			if m.is_passable(n) and m.object_at(n) == null and ctx["dist"].get(n, 1 << 30) < best_d:
				best = n
				best_d = ctx["dist"][n]
		if best.x >= 0:
			_add_monster(ctx, best, 0.1)
	return o


static func _place_road_guards(ctx: Dictionary) -> void:
	var road: Array[Vector2i] = ctx["main_road"]
	var i := 9
	while i < road.size() - 4:
		var p := road[i]
		var m: AdventureMap = ctx["m"]
		if m.object_at(p) == null:
			_add_monster(ctx, p, 0.05)
		i += ctx["rng"].randi_range(6, 9)


## Neutral monster scaled to the difficulty at `p` (+ bonus).
static func _add_monster(ctx: Dictionary, p: Vector2i, bonus := 0.0) -> MapObject:
	var rng: RandomNumberGenerator = ctx["rng"]
	var d := clampf(_difficulty(ctx, p) + bonus, 0.0, 1.0)
	var value := lerpf(MONSTER_VALUE_MIN, MONSTER_VALUE_MAX, pow(d, MONSTER_CURVE)) * rng.randf_range(0.8, 1.2) \
		* float(ctx.get("monster_mult", 1.0))
	var unit := _pick_monster_unit(rng, d, ctx["faction"], ctx.get("biome_monsters", []))
	var data := {}
	# Mixed guards: from mid-map on, a share of the value comes as a second, weaker creature.
	if d >= MIXED_MIN_D and rng.randf() < MIXED_CHANCE:
		var second := _pick_monster_unit(rng, d * 0.55, ctx["faction"], ctx.get("biome_monsters", []))
		if second != unit:
			var share := rng.randf_range(0.25, 0.4)
			data["extra"] = [{"unit": second, "count": maxi(1, roundi(value * share / UnitDB.get_type(second).value))}]
			value *= 1.0 - share
	data["unit"] = unit
	data["count"] = maxi(1, roundi(value / UnitDB.get_type(unit).value))
	var ed := Elites.data()
	if d >= float(ed["min_difficulty"]) and rng.randf() < float(ed["chance"]):
		var ids := Elites.ids()
		data["elite"] = ids[rng.randi() % ids.size()]
	return (ctx["m"] as AdventureMap).add_object("monster", p, data)


static func _pick_monster_unit(rng: RandomNumberGenerator, d: float, player_faction: String, local: Array = []) -> String:
	var target_tier := clampi(1 + roundi(d * 4.0 + rng.randf_range(-1.0, 1.0)), 1, 5)
	var options := []
	# The biome's own creatures (within a tier) come up 3x as often.
	for id: String in local:
		if absi(UnitDB.get_type(id).tier - target_tier) <= 1:
			options.append_array([id, id, id])
	for id in UnitDB.all_ids():
		var t := UnitDB.get_type(id)
		if t.faction != player_faction and not NOT_MONSTERS.has(t.faction) and t.upgrade_of == "" and absi(t.tier - target_tier) <= 0:
			options.append(id)
	if options.is_empty():
		for id in UnitDB.all_ids():
			var f := UnitDB.get_type(id).faction
			if f != player_faction and not NOT_MONSTERS.has(f) and UnitDB.get_type(id).upgrade_of == "" \
					and absi(UnitDB.get_type(id).tier - target_tier) <= 1:
				options.append(id)
	options.sort()
	return options[rng.randi_range(0, options.size() - 1)]


# --- Armies ------------------------------------------------------------------------------

static func _other_faction(f: String) -> String:
	return "mire" if f == "bastion" else "bastion"


## One week of growth from the dwellings the town starts with.
static func _starting_pool(faction: String, built: Array) -> Dictionary:
	var pool := {}
	for b in built:
		var u := Buildings.dwelling_unit(b, faction)
		if u != "":
			pool[u] = UnitDB.get_type(u).growth
	return pool


static func _starting_army(faction: String, mult := 1.0) -> Array:
	var ids := UnitDB.ids_for_faction(faction)
	return [{"unit": ids[0], "count": maxi(1, roundi(18 * mult))}, {"unit": ids[1], "count": maxi(1, roundi(6 * mult))},
		null, null, null]


## The Warlord: attack/defense 4, power 3, knowledge 3, three spells (any school, one of
## each level), rival faction affinity. Seeded separately so maps don't change.
static func _warlord_hero(run: RunState, army: Array) -> Dictionary:
	var boss := warlord_boss(run, army)
	return {"attack": 4, "defense": 4, "power": warlord_power, "knowledge": warlord_knowledge,
		"spells": Warlords.archetype(boss["archetype"])["spells"].duplicate(),
		"faction": _other_faction(run.faction), "boss": boss}


## Who the Warlord is this run (archetype and name, seeded) and the boss figure's stats, scaled to the
## army (data/warlords.json hp_share / dmg_share). "walls" is set when the fortress is assaulted.
static func warlord_boss(run: RunState, army: Array) -> Dictionary:
	var r := RandomNumberGenerator.new()
	r.seed = hash([run.seed_value, "warlord"])
	var ids := Warlords.archetype_ids()
	ids.sort()
	var arch: String = ids[r.randi() % ids.size()]
	var names: Array = Warlords.archetype(arch)["names"]
	return boss_stats(arch, names[r.randi() % names.size()], army)


## The boss figure's stats for an archetype, scaled to `army` (hp_share / dmg_share of it).
static func boss_stats(arch: String, boss_name: String, army: Array) -> Dictionary:
	var hp := 0.0
	var dmg := 0.0
	for e in army:
		if e != null:
			var t := UnitDB.get_type(e["unit"])
			hp += t.hp * int(e["count"])
			dmg += (t.dmg_min + t.dmg_max) / 2.0 * int(e["count"])
	var d := Warlords.data()
	var avg := maxf(4.0, dmg * float(d["dmg_share"]))
	return {"archetype": arch, "name": boss_name,
		"hp": maxi(100, roundi(hp * float(d["hp_share"]))),
		"dmg_min": roundi(avg * 0.8), "dmg_max": roundi(avg * 1.2),
		"value": _army_value_of(army), "power": int(d["power"])}


static func _army_value_of(army: Array) -> int:
	var v := 0
	for e in army:
		if e != null:
			v += UnitDB.get_type(e["unit"]).value * e["count"]
	return v


## The Warlord's army: the rival faction, warlord_strength x (difficulty) x weeks of full growth.
## Uses the base day limit, so a shorter clock (difficulty) doesn't shrink him.
static func _warlord_army(run: RunState) -> Array:
	var weeks := int(Economy.get_value("day_limit")) / 7.0
	var strength := warlord_strength * float(run.mods["warlord_mult"])
	var army := []
	for id in UnitDB.ids_for_faction(_other_faction(run.faction)):
		army.append({"unit": id, "count": maxi(1, roundi(UnitDB.get_type(id).growth * weeks * strength))})
	return army


# --- Biomes, layouts, landmarks ---------------------------------------------------

static var _biomes: Dictionary = {}


static func biome_data() -> Dictionary:
	if _biomes.is_empty():
		_biomes = JSON.parse_string(FileAccess.get_file_as_string("res://data/biomes.json"))
	return _biomes


static func terrain_id(name: String) -> int:
	return AdventureMap.Terrain[name.to_upper()]


## A key of `table` (id -> {weight}), weighted, in sorted key order (stable across runs).
static func _pick_weighted(rng: RandomNumberGenerator, table: Dictionary) -> String:
	var ids := table.keys()
	ids.sort()
	var total := 0.0
	for id in ids:
		total += float(table[id].get("weight", 1))
	var r := rng.randf() * total
	for id in ids:
		r -= float(table[id].get("weight", 1))
		if r < 0.0:
			return id
	return ids[-1]


## A river from north to south through the middle (wobbling), crossable at 3 fords. Returns the
## water tiles (protected: roads use the fords).
static func _river(m: AdventureMap, rng: RandomNumberGenerator) -> Dictionary:
	var water := {}
	var x := float(m.width / 2)
	var fords := {}
	for k in 3:
		fords[roundi(m.height * (k + 1) / 4.0) + rng.randi_range(-2, 2)] = true
	for y in range(1, m.height - 1):
		x = clampf(x + rng.randf_range(-0.7, 0.7), m.width / 2 - 4, m.width / 2 + 4)
		for dx in [-1, 0, 1]:
			var p := Vector2i(roundi(x) + dx, y)
			var i := m.idx(p)
			if fords.has(y):
				m.terrain[i] = AdventureMap.Terrain.DIRT
				m.deco[i] = AdventureMap.Deco.NONE
			else:
				m.terrain[i] = AdventureMap.Terrain.WATER
				m.deco[i] = AdventureMap.Deco.NONE
				water[p] = true
	return water


## A ring of peaks in the middle: the fortress lies past it, two ways round. Returns the peaks.
static func _peaks(m: AdventureMap, rng: RandomNumberGenerator) -> Dictionary:
	var core := {}
	var c := Vector2(m.width / 2.0, m.height / 2.0)
	var r := 5.5 + rng.randf_range(0.0, 1.5)
	for y in m.height:
		for x in m.width:
			var p := Vector2i(x, y)
			if Vector2(p).distance_to(c) <= r:
				m.deco[m.idx(p)] = AdventureMap.Deco.MOUNTAIN
				if m.terrain[m.idx(p)] == AdventureMap.Terrain.WATER:
					m.terrain[m.idx(p)] = AdventureMap.Terrain.DIRT
				core[p] = true
	return core


## The biome's rule (data/biomes.json "twist").
static func _apply_twist(ctx: Dictionary, twist: String) -> void:
	var rng: RandomNumberGenerator = ctx["rng"]
	match twist:
		"sunken_treasure":
			for i in 3:
				var d := rng.randf_range(0.2, 0.9)
				_place(ctx, "chest", {"gold": int(snappedf(900 + 1300 * d, 50))}, d - 0.1, d + 0.1, rng.randf() < 0.6)
		"rich_veins":
			_place(ctx, "mine", {"res": "gold", "owner": -1}, 0.35, 0.75, true)
			_place(ctx, "mine", {"res": "ore", "owner": -1}, 0.15, 0.4, false)
		"oases":
			for i in 4:
				var d := rng.randf_range(0.1, 0.85)
				_place(ctx, "oasis", {"move": 600, "day": -1}, d - 0.1, d + 0.1, false)
		"lean_winter":
			_place(ctx, "mine", {"res": "crystal", "owner": -1}, 0.3, 0.7, true)
		"wild_dens":
			_place(ctx, "dwelling", {"unit": "wolf", "available": UnitDB.get_type("wolf").growth}, 0.4, 0.8, true)


static func _place_landmark(ctx: Dictionary, id: String) -> void:
	var m: AdventureMap = ctx["m"]
	match id:
		"portals":
			var a := _place(ctx, "portal", {}, 0.12, 0.3, false)
			var b := _place(ctx, "portal", {}, 0.65, 0.85, false)
			if a == null or b == null:
				for o in [a, b]:
					if o != null:
						m.remove_object(o.id)
				return
			a.data["to"] = b.id
			b.data["to"] = a.id
		"hoard":
			var o := _place(ctx, "chest", {"gold": 5000, "hoard": true}, 0.55, 0.8, false)
			if o != null:
				# A big guard right in front of it.
				for d in AdventureMap.DIRS:
					var n := o.pos + d
					if m.is_passable(n) and m.object_at(n) == null:
						_add_monster(ctx, n, 0.35)
						break
		"observatory":
			_place(ctx, "observatory", {"radius": 14}, 0.3, 0.5, false)


## Rotates / mirrors the finished map (t = 0..7, the square's symmetries): terrain, roads, decorations,
## objects and the hero.
static func _transform(run: RunState, t: int) -> void:
	var m := run.map
	if t == 0 or m.width != m.height:
		return
	var n := m.width
	var f := func(p: Vector2i) -> Vector2i:
		var q := p
		if t & 1:
			q = Vector2i(n - 1 - q.x, q.y)
		if t & 2:
			q = Vector2i(q.x, n - 1 - q.y)
		if t & 4:
			q = Vector2i(q.y, q.x)
		return q
	for arr_name in ["terrain", "road", "deco", "explored"]:
		var src: PackedByteArray = m.get(arr_name)
		var dst := PackedByteArray()
		dst.resize(src.size())
		for y in n:
			for x in n:
				dst[m.idx(f.call(Vector2i(x, y)))] = src[m.idx(Vector2i(x, y))]
		m.set(arr_name, dst)
	m.obj_at.clear()
	for o: MapObject in m.objects.values():
		o.pos = f.call(o.pos)
		m.obj_at[o.pos] = o.id
	m._rebuild_guards()
	run.hero.pos = f.call(run.hero.pos)
