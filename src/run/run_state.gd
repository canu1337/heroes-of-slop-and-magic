class_name RunState
extends RefCounted
## One roguelite run: map, hero, clock, resources, encounters, score.
## Pure logic; UI calls the public methods and reads `events` (appended, never cleared here).
##
## Encounter flow: moving into a monster's zone (or the fortress, or the day limit expiring)
## sets `pending`. The UI runs the battle (BattleScreen or quick_combat) and calls resolve_battle().

var seed_value := 0
## Random id for this run, so a profile can tell whether it already banked it.
var run_id := 0
var rng := RandomNumberGenerator.new()
var map: AdventureMap
var hero: Hero
var faction := "bastion"
var day := 1
var day_limit := 21
## Dragon Egg: battles won while carrying it; -1 once it has hatched.
var egg_wins := 0
var resources: Dictionary = {}
var town_id := -1
var fortress_id := -1
## Encounter waiting for a battle:
## {kind: "monster"|"fortress"|"warlord_march", object_id, army: [...], hero: {...} or null}
var pending: Dictionary = {}
## Decisions waiting for the player, oldest first (block other actions):
##   {kind: "level_up", level, options: ["attack", "defense", perk?]}
##   {kind: "chest", gold, xp}
var choices: Array = []
## Every player action, in order: [[op, args], ...]. Replaying it on RunState.create(seed_value,
## faction, mods) rebuilds the run exactly (tools/replay.gd). Battle results carry the battle's
## own action list, so fights can be replayed too. Only public entry points append (see _j).
var journal: Array = []
## Artifact ids ever gained this run (each scores once).
var found_artifacts: Array = []
var over := false
var won := false
var stats := {"gathered_value": 0, "kills_value": 0, "battles_won": 0, "retreats": 0}
var events: Array[Dictionary] = []
## Meta progression + difficulty modifiers (see Meta.DEFAULT_MODS).
var mods: Dictionary = Meta.default_mods()
## Set once the Profile has banked this run's Renown.
var recorded := false
## Game build that started the run (project.godot config/version), to match archived runs to builds.
var game_version := ""
## Wall-clock seconds the player spent in this run (the UI adds to it; stops when the run ends).
var play_seconds := 0.0


static func create(p_seed: int, p_faction := "bastion", p_mods := {}) -> RunState:
	var run := RunState.new()
	run.seed_value = p_seed
	run.game_version = str(ProjectSettings.get_setting("application/config/version", ""))
	run.run_id = randi()
	run.rng.seed = p_seed
	run.faction = p_faction
	if not p_mods.is_empty():
		run.mods = p_mods.duplicate(true)
	var m := run.mods
	run.day_limit = int(Economy.get_value("day_limit")) + int(m["day_delta"])
	for r in Economy.resources():
		run.resources[r] = int(Economy.get_value("start_resources").get(r, 0))
	run.resources["gold"] += int(m["start_gold"])
	run.hero = Hero.new()
	run.hero.max_move_points = roundi(int(Economy.get_value("hero_move_points")) * float(m["move_mult"]))
	run.hero.move_points = run.hero.max_move_points
	run.hero.attack += int(m["hero_attack"])
	run.hero.defense += int(m["hero_defense"])
	MapGenerator.generate(run)
	run.hero.spells = run.starting_spells()
	run.hero.artifacts = run.starting_artifacts()
	run.found_artifacts = run.hero.artifacts.duplicate()
	run.hero.move_points = run.hero.daily_move()
	run.hero.mana = run.hero.max_mana()
	run.map.reveal(run.hero.pos, run.sight())
	run.sync_stealth()
	return run


## Schools this run's hero can learn from (base + unlocked + faction affinity).
func schools() -> Array:
	return Spells.available_schools(faction, mods.get("schools", []))


## Seeded on its own so it doesn't change the map for a given seed.
func starting_spells() -> Array:
	var r := RandomNumberGenerator.new()
	r.seed = hash([seed_value, "spells"])
	var pool := Spells.pool(schools(), 1)
	var out := []
	var n := int(Spells.data()["starting_spells"]) + int(mods.get("extra_spells", 0))
	while out.size() < n and not pool.is_empty():
		out.append(pool.pop_at(r.randi() % pool.size()))
	return out


## Heirloom upgrade: random minor artifacts (seeded on their own).
func starting_artifacts() -> Array:
	var r := RandomNumberGenerator.new()
	r.seed = hash([seed_value, "artifacts"])
	var pool := Artifacts.pool("minor")
	var out := []
	while out.size() < int(mods.get("start_artifacts", 0)) and not pool.is_empty():
		out.append(pool.pop_at(r.randi() % pool.size()))
	return out


## A spell the hero doesn't know yet, up to `max_level`, or "" (seeded by `salt`).
func learnable_spell(max_level: int, salt: Variant) -> String:
	var pool := Spells.pool(schools(), max_level, hero.all_spells())
	if pool.is_empty():
		return ""
	var r := RandomNumberGenerator.new()
	r.seed = hash([seed_value, salt])
	return pool[r.randi() % pool.size()]


func sight() -> int:
	return int(Economy.get_value("hero_sight")) + int(mods["sight"]) \
		+ hero.perk_level("eagle_eye") * int(Hero.data()["eagle_eye_sight"]) + int(hero.art("sight"))


func mine_income(res: String) -> int:
	return roundi(int(Economy.get_value("mine_income")[res]) * float(mods["mine_mult"]))


func week() -> int:
	return (day - 1) / 7 + 1


func day_of_week() -> int:
	return (day - 1) % 7 + 1


func days_left() -> int:
	return day_limit - day + 1


func can_act() -> bool:
	return not over and pending.is_empty() and choices.is_empty()


# --- Movement --------------------------------------------------------------------

func path_to(dest: Vector2i) -> Dictionary:
	sync_stealth()
	return map.find_path(hero.pos, dest)


## The map's guard zones follow the Cloak of Shadows (call after the hero's artifacts change).
func sync_stealth() -> void:
	map.stealth = hero.art("stealth") > 0.0


## Moves the hero along the cheapest path toward `dest` as far as move points allow.
## Stops on encounters and on blocking objects (town, dwelling). Returns the number of steps taken.
## A hero without an army (after a retreat) can't start a fight: it stops before the tile
## ("no_army" event) instead of losing the run in an empty battle.
func move_hero(dest: Vector2i) -> int:
	if not can_act():
		return 0
	_j("move_hero", [dest])
	var res := path_to(dest)
	if res.is_empty():
		return 0
	var path: Array[Vector2i] = res["path"]
	var steps := 0
	for i in range(1, path.size()):
		var cost := map.step_cost(path[i - 1], path[i])
		if hero.move_points < cost:
			events.append({"type": "no_move_points"})
			break
		if hero.army_size() == 0 and _would_fight(path[i]):
			events.append({"type": "no_army"})
			break
		hero.move_points -= cost
		hero.pos = path[i]
		steps += 1
		map.reveal(hero.pos, sight())
		events.append({"type": "step", "pos": hero.pos})
		var o := map.object_at(hero.pos)
		if o != null and o.kind != "monster" and _visit(o):
			if not pending.is_empty():
				pending["from"] = path[i - 1]
			break
		var guard := map.guard_of(hero.pos)
		if guard >= 0:
			_start_encounter("monster", map.objects[guard])
			pending["from"] = path[i - 1]
			break
	return steps


## True if stepping onto `p` starts a battle: a guard zone or the Warlord's fortress.
func _would_fight(p: Vector2i) -> bool:
	sync_stealth()
	if map.guard_of(p) >= 0:
		return true
	var o := map.object_at(p)
	return o != null and o.kind == "fortress"


## Declines the pending fight (monsters or storming the fortress): the hero steps back to the
## tile it came from. Move points already spent stay spent. Not possible for the Warlord's march.
func can_back_off() -> bool:
	return not over and pending.has("from") and pending["kind"] != "warlord_march"


func back_off() -> bool:
	if not can_back_off():
		return false
	_j("back_off", [])
	hero.pos = pending["from"]
	pending = {}
	events.append({"type": "backed_off", "pos": hero.pos})
	return true


## How dangerous a monster stack is for the hero's current army: AI-vs-AI trial fights (seeded,
## the run's RNG is untouched). {rating: Trivial|Easy|Fair|Hard|Deadly, win: 0..1,
## loss: expected fraction of the army's value lost}. Cached until army / stats / count change.
const THREAT_TRIALS := 4
var _threat_cache := {}


func threat(object_id: int) -> Dictionary:
	var o: MapObject = map.objects.get(object_id)
	if o == null or o.kind != "monster":
		return {}
	var stats := hero.battle_stats(faction)
	var key := var_to_str([object_id, o.data["count"], o.data.get("extra", []), hero.army, stats])
	if _threat_cache.has(key):
		return _threat_cache[key]
	var enemy := monster_army(o.data)
	var army_value := 0
	for e in hero.army:
		if e != null:
			army_value += UnitDB.get_type(e["unit"]).value * int(e["count"])
	var wins := 0
	var lost := 0.0
	for k in THREAT_TRIALS:
		var b := Battle.new()
		b.setup([hero.army, enemy], [stats, null], hash([seed_value, object_id, k, "threat"]))
		var guard := 0
		while not b.is_over() and guard < 2000:
			b.perform(BattleAI.choose_action(b))
			guard += 1
		if b.winner == 0:
			wins += 1
			lost += b.losses_value(0)
		else:
			lost += army_value
	var win := float(wins) / THREAT_TRIALS
	var loss := lost / THREAT_TRIALS / maxf(1.0, army_value)
	var rating := "Trivial"
	if win < 0.25:
		rating = "Deadly"
	elif win < 0.75 or loss > 0.5:
		rating = "Hard"
	elif loss > 0.2:
		rating = "Fair"
	elif loss > 0.05:
		rating = "Easy"
	var out := {"rating": rating, "win": win, "loss": loss}
	if _threat_cache.size() > 200:
		_threat_cache.clear()
	_threat_cache[key] = out
	return out


## Visits an object the hero stepped on. Returns true if movement should stop.
func _visit(o: MapObject) -> bool:
	match o.kind:
		"resource":
			_gain(o.data["res"], o.data["amount"], true)
			events.append({"type": "pickup", "res": o.data["res"], "amount": o.data["amount"]})
			map.remove_object(o.id)
		"chest":
			# Either way it counts as gathered (the choice shouldn't cost score).
			stats["gathered_value"] += int(o.data["gold"])
			var xp := int(o.data["gold"] * float(Hero.data()["chest_xp_ratio"]))
			_add_choice({"kind": "chest", "gold": int(o.data["gold"]), "xp": xp})
			map.remove_object(o.id)
			return true
		"mine":
			if o.data["owner"] != 0:
				o.data["owner"] = 0
				events.append({"type": "flag_mine", "res": o.data["res"], "object": o.id})
		"artifact":
			var id: String = o.data["artifact"]
			if hero.has_free_artifact_slot():
				map.remove_object(o.id)
				_take_artifact(id)
			else:
				_add_choice({"kind": "artifact", "artifact": id, "object": o.id})
				return true
		"mage_tower":
			if not hero.visited.has(o.id):
				hero.visited[o.id] = true
				var sp := learnable_spell(int(o.data["max_level"]), ["tower", o.id])
				if sp != "":
					hero.spells.append(sp)
				hero.mana = maxi(hero.mana, hero.max_mana())
				events.append({"type": "learn_spell", "spell": sp, "source": "tower"})
		"shrine":
			if not hero.visited.has(o.id):
				hero.visited[o.id] = true
				if o.data["stat"] == "attack":
					hero.attack += o.data["amount"]
				else:
					hero.defense += o.data["amount"]
				events.append({"type": "shrine", "stat": o.data["stat"], "amount": o.data["amount"]})
		"dwelling":
			events.append({"type": "visit_dwelling", "object": o.id})
			return true
		"town":
			events.append({"type": "visit_town", "object": o.id})
			return true
		"fortress":
			_start_encounter("fortress", o)
			return true
		"portal":
			var other: MapObject = map.objects.get(int(o.data.get("to", -1)))
			if other != null:
				var from := hero.pos
				hero.pos = other.pos
				map.reveal(hero.pos, sight())
				events.append({"type": "teleport", "from": from, "pos": hero.pos})
			return true
		"oasis":
			if int(o.data.get("day", -1)) != day:
				o.data["day"] = day
				hero.move_points += int(o.data["move"])
				events.append({"type": "oasis", "amount": int(o.data["move"])})
		"observatory":
			if not hero.visited.has(o.id):
				hero.visited[o.id] = true
				map.reveal(o.pos, int(o.data.get("radius", 14)))
				events.append({"type": "observatory", "object": o.id})
	return false


## `scores` = false for bought ones (gold spent in a shop mustn't turn into Renown).
func _take_artifact(id: String, scores := true) -> void:
	hero.artifacts.append(id)
	var days := int(Artifacts.get_def(id)["mods"].get("days", 0))
	if days > 0 and not found_artifacts.has(id):  # Hourglass: once, the first time it is taken
		day_limit += days
		events.append({"type": "days_gained", "days": days, "artifact": id})
	if not scores:
		if not found_artifacts.has(id):
			found_artifacts.append(id)
	elif not found_artifacts.has(id):  # score each artifact once (no swap farming)
		found_artifacts.append(id)
		stats["gathered_value"] += int(Artifacts.get_def(id)["value"])
	events.append({"type": "artifact", "artifact": id})


## Mana can't exceed the maximum after losing a Knowledge artifact.
func _clamp_mana() -> void:
	hero.mana = mini(hero.mana, hero.max_mana())


func _gain(res: String, amount: int, counts_for_score: bool) -> void:
	resources[res] = resources.get(res, 0) + amount
	if counts_for_score:
		stats["gathered_value"] += Economy.resource_value(res, amount)


# --- Choices (level-ups, chests) ----------------------------------------------------

func _add_choice(c: Dictionary) -> void:
	choices.append(c)
	events.append({"type": "choice", "kind": c["kind"]})


func _gain_xp(amount: int) -> void:
	var before := hero.level
	var gained := hero.gain_xp(amount)
	for i in gained:
		var lvl := before + i + 1
		var stat := level_stat(lvl)
		hero.apply_level_reward(stat)
		events.append({"type": "level_up", "level": lvl, "stat": stat})
		_add_choice({"kind": "level_up", "level": lvl, "options": level_up_options(lvl)})


## The primary stat every level gives by itself (seeded per run and level; attack / defense more often).
func level_stat(lvl: int) -> String:
	var r := RandomNumberGenerator.new()
	r.seed = hash([seed_value, lvl, "level_stat"])
	var pool := ["attack", "attack", "attack", "defense", "defense", "defense", "power", "power", "knowledge", "knowledge"]
	return pool[r.randi() % pool.size()]


## Three skills (new, or the next rank of one you have) and sometimes a new spell ("spell:<id>")
## in place of the last. Short of skills (all maxed), primary stats fill in. Seeded per run and level.
func level_up_options(lvl: int) -> Array:
	var r := RandomNumberGenerator.new()
	r.seed = hash([seed_value, lvl, "level_up"])
	var skills := []
	for p in Hero.data()["perks"]:
		if hero.perk_level(p["id"]) < int(p["max"]):
			skills.append(p["id"])
	var opts := []
	while opts.size() < 3 and not skills.is_empty():
		opts.append(skills.pop_at(r.randi() % skills.size()))
	var primaries := ["attack", "defense", "power", "knowledge"]
	while opts.size() < 3:
		opts.append(primaries.pop_at(r.randi() % primaries.size()))
	var sp := learnable_spell(clampi(1 + lvl / 3, 1, 3), ["level", lvl])
	if sp != "" and r.randf() < float(Hero.data()["level_up_spell_chance"]):
		opts[2] = "spell:" + sp
	return opts


## Resolves the oldest choice: for a level-up, the index into its options;
## for a chest, 0 = gold, 1 = XP; for an artifact found with full slots, the index of the
## carried artifact to swap for it (the old one is left on that tile), or slots = leave it.
## Returns false if there is nothing to choose.
func choose(index: int) -> bool:
	if choices.is_empty() or over:
		return false
	_j("choose", [index])
	var c: Dictionary = choices[0]
	if c["kind"] == "level_up":
		if index < 0 or index >= c["options"].size():
			return false
		choices.pop_front()
		hero.apply_level_reward(c["options"][index])
		events.append({"type": "level_reward", "reward": c["options"][index]})
	elif c["kind"] == "artifact":
		if index < 0 or index > hero.artifacts.size():
			return false
		choices.pop_front()
		if index == hero.artifacts.size():
			events.append({"type": "artifact_left", "artifact": c["artifact"]})
			return true
		var old: String = hero.artifacts[index]
		hero.artifacts.remove_at(index)
		var o: MapObject = map.objects.get(c["object"])
		if o != null:
			o.data["artifact"] = old
		_take_artifact(c["artifact"])
		_clamp_mana()
	else:
		if index != 0 and index != 1:
			return false
		choices.pop_front()
		if index == 0:
			resources["gold"] += c["gold"]
			events.append({"type": "pickup", "res": "gold", "amount": c["gold"], "chest": true})
		else:
			events.append({"type": "chest_xp", "amount": c["xp"]})
			_gain_xp(c["xp"])
	return true


# --- Army management (Army screen) --------------------------------------------------
# Thin wrappers over Hero so that changes produce an event (autosave) and respect can_act().

func army_move(a: int, b: int) -> bool:
	if not can_act():
		return false
	_j("army_move", [a, b])
	return _army_event(hero.move_slot(a, b))


func army_split(a: int, n: int) -> int:
	if not can_act():
		return -1
	_j("army_split", [a, n])
	var at := hero.split_slot(a, n)
	_army_event(at >= 0)
	return at


func army_dismiss(a: int) -> bool:
	if not can_act():
		return false
	_j("army_dismiss", [a])
	return _army_event(hero.dismiss_slot(a))


## Records a player action (see `journal`). Internal calls use the _-prefixed versions.
func _j(op: String, args: Array) -> void:
	journal.append([op, args.duplicate(true)])


func _army_event(ok: bool) -> bool:
	if ok:
		events.append({"type": "army"})
	return ok


# --- Encounters -----------------------------------------------------------------

func _start_encounter(kind: String, o: MapObject) -> void:
	var enemy_army: Array
	var enemy_hero = null
	if o.kind == "monster":
		enemy_army = monster_army(o.data)
	else:
		enemy_army = o.data["army"]
		enemy_hero = o.data["hero"]
	if enemy_hero != null and enemy_hero.has("boss"):
		# The Warlord fights in person; behind the fortress walls when assaulted there.
		enemy_hero = enemy_hero.duplicate(true)
		enemy_hero["boss"]["walls"] = kind == "fortress"
	var relic := warlord_relic() if o.kind == "fortress" else ""
	if relic != "" and enemy_hero != null:
		enemy_hero = Artifacts.apply_to_battle_hero(enemy_hero, relic)
		if enemy_hero.has("knowledge"):
			enemy_hero.erase("mana")  # starts full with the extra knowledge
	pending = {"kind": kind, "object_id": o.id, "army": enemy_army, "hero": enemy_hero, "relic": relic}
	events.append({"type": "encounter", "kind": kind, "object": o.id})


## Who the Warlord is this run (archetype, name and boss stats; {} on runs made before bosses).
func warlord() -> Dictionary:
	var f: MapObject = map.objects.get(fortress_id) if map != null else null
	if f == null or not (f.data.get("hero") is Dictionary):
		return {}
	return f.data["hero"].get("boss", {})


## The relic the Warlord will carry into the final battle: any relic still lying on the map
## (never picked up, or swapped out and left behind). "" if the hero has taken it.
func warlord_relic() -> String:
	var ids := []
	for o in map.objects_of_kind("artifact"):
		if Artifacts.get_def(o.data["artifact"])["rarity"] == "relic":
			ids.append(o.data["artifact"])
	ids.sort()
	return ids[0] if not ids.is_empty() else ""


## Neutral monsters split into several stacks spread over the deployment rows.
static func split_monster(unit: String, count: int) -> Array:
	var k := clampi(count / 6 + 1, 1, 4) if count >= 2 else 1
	k = mini(k, count)
	var slots: Array = {1: [2], 2: [1, 3], 3: [0, 2, 4], 4: [0, 1, 3, 4]}[k]
	var army := []
	army.resize(Battle.ARMY_SLOTS)
	for i in k:
		var n := count / k + (1 if i < count % k else 0)
		army[slots[i]] = {"unit": unit, "count": n}
	return army


## A map monster guard's battle army: the main unit split into stacks, plus one stack per extra unit
## (mixed guards: data "extra" [{unit, count}]); every stack carries the guard's elite modifier.
static func monster_army(data: Dictionary) -> Array:
	var extra: Array = data.get("extra", [])
	var groups := []
	var count := int(data["count"])
	var k := clampi(count / 6 + 1, 1, maxi(1, 4 - extra.size())) if count >= 2 else 1
	k = mini(k, count)
	for i in k:
		groups.append({"unit": data["unit"], "count": count / k + (1 if i < count % k else 0)})
	for e: Dictionary in extra:
		if int(e["count"]) > 0:
			groups.append({"unit": e["unit"], "count": int(e["count"])})
	if extra.is_empty() and str(data.get("elite", "")) == "":
		return split_monster(data["unit"], count)  # the classic spread
	var order := [2, 1, 3, 0, 4]
	var army := []
	army.resize(Battle.ARMY_SLOTS)
	for i in mini(groups.size(), order.size()):
		var g: Dictionary = groups[i]
		if str(data.get("elite", "")) != "":
			g["elite"] = data["elite"]
		army[order[i]] = g
	return army


## Battle setup for the pending encounter: {armies, heroes, seed}.
func pending_battle_request() -> Dictionary:
	_j("pending_battle_request", [])
	return _battle_request()


func _battle_request() -> Dictionary:
	return {
		"armies": [hero.army, pending["army"]],
		"heroes": [hero.battle_stats(faction), pending["hero"]],
		"seed": rng.randi(),
		"terrain": _battle_terrain(),  # look only (BattlefieldArt); the fight ignores it
	}


## Terrain name ("grass", "swamp", ...) under the encounter, for the battlefield's look.
func _battle_terrain() -> String:
	if pending.get("kind", "") == "fortress":
		return "fortress"
	var o: MapObject = map.objects.get(pending.get("object_id", -1))
	var p: Vector2i = o.pos if o != null else hero.pos
	if not map.in_bounds(p):
		return ""
	return str(AdventureMap.Terrain.keys()[map.terrain_at(p)]).to_lower()


## Resolves the pending encounter with AI on both sides. Returns the battle result.
func quick_combat() -> Dictionary:
	_j("quick_combat", [])
	var req := _battle_request()
	var b := Battle.new()
	b.setup(req["armies"], req["heroes"], req["seed"])
	while not b.is_over():
		b.perform(BattleAI.choose_action(b))
	var result := battle_result(b)
	_resolve_battle(result)
	return result


static func battle_result(b: Battle) -> Dictionary:
	return {
		"winner": b.winner,
		"retreated": b.retreated,
		"survivors": [b.surviving_army(0), b.surviving_army(1)],
		"losses_value": [b.losses_value(0), b.losses_value(1)],
		"rounds": b.round_num,
		"mana": [b.mana[0], b.mana[1]],
		"actions": b.actions.duplicate(true),  # for replaying / debugging the fight
	}


## Applies a finished battle (result as from battle_result / BattleScreen.finished).
func resolve_battle(result: Dictionary) -> void:
	if pending.is_empty():
		return
	_j("resolve_battle", [result])
	_resolve_battle(result)


func _resolve_battle(result: Dictionary) -> void:
	if pending.is_empty():
		return
	var enc := pending
	pending = {}
	var kills: int = result["losses_value"][1]
	stats["kills_value"] += kills
	_gain_xp(int(kills * float(Economy.get_value("xp_per_kill_value")) * (1.0 + hero.art("xp_bonus"))))
	if result.has("mana"):
		hero.mana = clampi(int(result["mana"][0]), 0, hero.max_mana())
	var o: MapObject = map.objects.get(enc["object_id"])
	if result["winner"] == 0:
		var before_army := hero.army.duplicate(true)
		hero.set_army(result["survivors"][0])
		_first_aid(before_army)
		stats["battles_won"] += 1
		events.append({"type": "battle_won", "kind": enc["kind"]})
		if enc["kind"] == "monster":
			if o != null and str(o.data.get("elite", "")) != "":
				var loot := roundi(_army_value_of(monster_army(o.data)) * float(Elites.data()["loot_share"]) / 50.0) * 50
				_gain("gold", loot, true)
				events.append({"type": "elite_loot", "elite": o.data["elite"], "gold": loot})
			map.remove_object(enc["object_id"])
			_bog_feeds(kills)
			_gravedigger(kills)
			_bleed()
			_egg_win()
		else:
			_finish(true)
		return
	# Lost or retreated: the enemy keeps its survivors.
	if o != null:
		if o.kind == "monster":
			var left := 0
			for e in result["survivors"][1]:
				if e != null:
					left += e["count"]
			o.data["count"] = left
		else:
			o.data["army"] = result["survivors"][1]
	if result["retreated"] == 0 and enc["kind"] != "warlord_march":
		stats["retreats"] += 1
		hero.set_army([])
		var town: MapObject = map.objects[town_id]
		hero.pos = _free_tile_near(town.pos)
		events.append({"type": "retreated", "pos": hero.pos})
		for i in int(Economy.get_value("retreat_days_lost")):
			if over or not pending.is_empty():
				break
			_pass_day()  # even with a level-up choice waiting (the fight may have levelled the hero)
	else:
		events.append({"type": "battle_lost", "kind": enc["kind"]})
		_finish(false)


static func _army_value_of(army: Array) -> int:
	var v := 0
	for e in army:
		if e != null:
			v += UnitDB.get_type(e["unit"]).value * int(e["count"])
	return v


## The carried egg's {unit, wins, count, weekly} ({} without one).
func _egg() -> Dictionary:
	for id in hero.artifacts:
		var g: Dictionary = Artifacts.get_def(id)["mods"].get("egg", {})
		if not g.is_empty():
			return g
	return {}


## Dragon Egg: a won battle brings it closer to hatching.
func _egg_win() -> void:
	var g := _egg()
	if g.is_empty() or egg_wins < 0:
		return
	egg_wins += 1
	_egg_hatch(g)


## Hatches once enough battles are won and the army has room; otherwise says why it waits.
func _egg_hatch(g: Dictionary) -> void:
	if egg_wins < int(g["wins"]):
		events.append({"type": "egg_warm", "left": int(g["wins"]) - egg_wins})
		return
	if not hero.can_add(g["unit"]):
		events.append({"type": "egg_full", "unit": g["unit"]})
		return
	egg_wins = -1
	hero.add_units(g["unit"], int(g["count"]))
	events.append({"type": "egg_hatched", "unit": g["unit"], "count": int(g["count"])})


## Dragon Egg, each new week: a waiting egg tries to hatch again; a hatched one's brood grows.
func _egg_week() -> void:
	var g := _egg()
	if g.is_empty() or egg_wins == 0:
		return
	if egg_wins > 0:
		if egg_wins >= int(g["wins"]):
			_egg_hatch(g)
		return
	var joined := hero.can_add(g["unit"])
	if joined:
		hero.add_units(g["unit"], int(g["weekly"]))
	events.append({"type": "egg_grew", "unit": g["unit"], "count": int(g["weekly"]), "joined": joined})


## Gravedigger's Ring: Skeletons rise from the slain and join the army.
func _gravedigger(kills_value: int) -> void:
	var share := hero.bonus("raise_share")  # Gravedigger's Ring + Necromancy
	if share <= 0.0:
		return
	var unit := "skeleton"
	var n := mini(15, floori(kills_value * share / UnitDB.get_type(unit).value))
	if n <= 0:
		return
	var joined := hero.can_add(unit)
	if joined:
		hero.add_units(unit, n)
	events.append({"type": "gravedigger", "unit": unit, "count": n, "joined": joined})


## First Aid: a share of each stack's fallen comes back after a won battle (by army slot).
func _first_aid(before_army: Array) -> void:
	var share := hero.bonus("recover")
	if share <= 0.0:
		return
	var back := 0
	for i in mini(before_army.size(), hero.army.size()):
		var was = before_army[i]
		if was == null:
			continue
		var now = hero.army[i]
		if now != null and now["unit"] != was["unit"]:
			continue
		var left := 0 if now == null else int(now["count"])
		var n := floori((int(was["count"]) - left) * share)
		if n <= 0:
			continue
		if now == null:
			hero.army[i] = {"unit": was["unit"], "count": n}
		else:
			now["count"] = left + n
		back += n
	if back > 0:
		events.append({"type": "first_aid", "count": back})


## Bloodblade: the army loses a share of each stack after every won battle (at least 1, never the last).
func _bleed() -> void:
	var share := hero.art("bleed")
	if share <= 0.0:
		return
	var lost := 0
	for e in hero.army:
		if e != null and int(e["count"]) > 1:
			var n := clampi(ceili(int(e["count"]) * share), 1, int(e["count"]) - 1)
			e["count"] = int(e["count"]) - n
			lost += n
	if lost > 0:
		events.append({"type": "bleed", "count": lost})


## Mire: Bog Imps rise from the slain after a won battle (data/factions.json "bog_feeds").
func _bog_feeds(kills_value: int) -> void:
	if not Factions.has_trait(faction, "bog_feeds"):
		return
	var f := Factions.get_def(faction)
	var unit: String = f["bog_unit"]
	var n := mini(int(f["bog_max"]), floori(kills_value * float(f["bog_share"]) / UnitDB.get_type(unit).value))
	if n <= 0:
		return
	unit = own_unit(unit)
	var joined := hero.can_add(unit)
	if joined:
		hero.add_units(unit, n)
	events.append({"type": "bog_feeds", "unit": unit, "count": n, "joined": joined})


## Bastion: each held mine sends Levies to the town every week (data/factions.json "garrisons").
func _garrisons() -> void:
	if not Factions.has_trait(faction, "garrisons"):
		return
	var f := Factions.get_def(faction)
	var mines := 0
	for o in map.objects_of_kind("mine"):
		if o.data["owner"] == 0:
			mines += 1
	var n := mines * int(f["garrison_per_mine"])
	if n <= 0:
		return
	var unit := own_unit(f["garrison_unit"])
	var t := town()
	t.data["pool"][unit] = t.data["pool"].get(unit, 0) + n
	events.append({"type": "garrison", "unit": unit, "count": n, "mines": mines})


func _free_tile_near(p: Vector2i) -> Vector2i:
	for d in AdventureMap.DIRS:
		var n := p + d
		if map.is_passable(n) and map.object_at(n) == null and map.guard_of(n) < 0:
			return n
	return p


## The player gives up: counts as a defeat.
func abandon() -> void:
	if not over:
		_j("abandon", [])
		_finish(false)


func _finish(p_won: bool) -> void:
	over = true
	won = p_won
	events.append({"type": "run_over", "won": p_won, "renown": renown()})


# --- Days -------------------------------------------------------------------------

func end_day() -> void:
	if not can_act():
		return
	_j("end_day", [])
	_end_day()


func _end_day() -> void:
	if not can_act():
		return
	_pass_day()


func _pass_day() -> void:
	day += 1
	hero.move_points = hero.daily_move()
	var income := daily_income()
	hero.mana = mini(hero.max_mana(), hero.mana + Spells.day_regen(hero.total_knowledge()))
	for r in income:
		_gain(r, income[r], false)
	events.append({"type": "new_day", "day": day, "income": income})
	if day_of_week() == 1:
		_new_week()
	_deliver_caravans()
	if day > day_limit:
		var f: MapObject = map.objects[fortress_id]
		_start_encounter("warlord_march", f)


func _new_week() -> void:
	var t := town()
	for b in t.data.get("built", []):
		var u := town_unit(b)
		if u != "":
			t.data["pool"][u] = t.data["pool"].get(u, 0) + growth_of(u)
	for o in map.objects_of_kind("dwelling"):
		o.data["available"] += UnitDB.get_type(o.data["unit"]).growth
	for o in map.objects_of_kind("monster"):
		o.data["count"] += maxi(1, int(ceil(o.data["count"] * float(mods["monster_growth"]))))
		for e: Dictionary in o.data.get("extra", []):
			e["count"] = int(e["count"]) + maxi(1, int(ceil(int(e["count"]) * float(mods["monster_growth"]))))
	events.append({"type": "new_week", "week": week()})
	_garrisons()
	_egg_week()
	for id in hero.artifacts:
		var w: Dictionary = Artifacts.get_def(id)["mods"].get("weekly_units", {})
		if w.is_empty():
			continue
		var joined := hero.can_add(own_unit(w["unit"]))
		if joined:
			hero.add_units(own_unit(w["unit"]), int(w["count"]))
		events.append({"type": "units_joined", "unit": w["unit"], "count": int(w["count"]), "joined": joined, "artifact": id})


# --- Town -----------------------------------------------------------------------

func town() -> MapObject:
	return map.objects[town_id]


func is_built(id: String) -> bool:
	return town().data.get("built", []).has(id)


func built_today() -> bool:
	return int(town().data.get("built_day", 0)) == day


## Why `id` can't be built right now ("" when it can):
## "built", "today" (one build per day), "requires" (missing prerequisite), "cost", "busy".
func build_block_reason(id: String) -> String:
	if is_built(id):
		return "built"
	if not can_act():
		return "busy"
	if built_today():
		return "today"
	for r in Buildings.get_def(id)["requires"]:
		if not is_built(r):
			return "requires"
	if not Economy.can_afford(resources, Buildings.cost_for(id, faction)):
		return "cost"
	return ""


## Builds in the town (the hero can be anywhere). A new dwelling's first week of growth
## is available at once. Returns true on success.
func build(id: String) -> bool:
	if build_block_reason(id) != "":
		return false
	_j("build", [id])
	var cost := Buildings.cost_for(id, faction)
	for r in cost:
		resources[r] -= cost[r]
	var t := town()
	t.data["built"].append(id)
	t.data["built_day"] = day
	var u := Buildings.dwelling_unit(id, faction)
	if u != "":
		t.data["pool"][u] = t.data["pool"].get(u, 0) + growth_of(u)
	var up := Buildings.upgraded_unit(id, faction)
	events.append({"type": "build", "id": id})
	if up != "":
		_apply_upgrade(UnitDB.get_type(up).upgrade_of, up)
	return true


## The creature a town dwelling produces now: its upgrade once that is built ("" for non-dwellings).
func town_unit(dwelling_id: String) -> String:
	var u := Buildings.dwelling_unit(dwelling_id, faction)
	if u != "" and is_built("upgrade_%d" % Buildings.tier(dwelling_id)):
		return UnitDB.upgrade_for(u)
	return u


## The creature as it joins the hero: a faction creature whose dwelling upgrade is built comes upgraded
## (building an upgrade upgrades every creature of that kind the player owns, now and later).
func own_unit(unit: String) -> String:
	var t := UnitDB.get_type(unit)
	if t == null or t.faction != faction or t.upgrade_of != "":
		return unit
	var up := UnitDB.upgrade_for(unit)
	return up if up != "" and is_built("upgrade_%d" % t.tier) else unit


## An upgrade was just built: the army's, the town's and the caravans' creatures of that kind change.
func _apply_upgrade(base: String, up: String) -> void:
	var t := town()
	t.data["pool"][up] = int(t.data["pool"].get(up, 0)) + int(t.data["pool"].get(base, 0))
	t.data["pool"].erase(base)
	var n := 0
	for e in hero.army:
		if e != null and e["unit"] == base:
			e["unit"] = up
			n += int(e["count"])
	for c: Dictionary in t.data.get("caravans", []):
		if c["units"].has(base):
			c["units"][up] = int(c["units"].get(up, 0)) + int(c["units"][base])
			c["units"].erase(base)
	if n > 0:
		events.append({"type": "upgraded", "from": base, "unit": up, "count": n})


## Weekly growth of a town unit, with growth buildings (Well, Citadel) applied.
func growth_of(unit: String) -> int:
	var bonus := 0.0
	for b in town().data.get("built", []):
		bonus += float(Buildings.get_def(b).get("growth", 0.0))
	return int(ceil(UnitDB.get_type(unit).growth * (1.0 + bonus) - 0.0001))


## What the next new day brings, by source: [{"source": "Town", "income": {...}}, ...] (only sources that
## give something: town, the Estates perk, artifacts, each kind of owned mine).
func income_sources() -> Array:
	var parts := [{"source": "Town", "income": town_income()}]
	var estates := hero.perk_level("estates") * int(Hero.data()["estates_gold"])
	if estates > 0:
		parts.append({"source": "Estates", "income": {"gold": estates}})
	var art: Dictionary = Artifacts.total_dict(hero.artifacts, "income")
	if not art.is_empty():
		parts.append({"source": "Artifacts", "income": art})
	var mines := {}  # res -> count
	for o in map.objects_of_kind("mine"):
		if o.data["owner"] == 0:
			mines[o.data["res"]] = mines.get(o.data["res"], 0) + 1
	for r in mines:
		parts.append({"source": "%d %s mine%s" % [mines[r], r, "s" if mines[r] > 1 else ""],
			"income": {r: mines[r] * mine_income(r)}})
	return parts


## The resources the next new day adds (income_sources summed).
func daily_income() -> Dictionary:
	var total := {}
	for p in income_sources():
		for r in p["income"]:
			total[r] = total.get(r, 0) + int(p["income"][r])
	return total


func town_income() -> Dictionary:
	var income := {"gold": roundi(int(Economy.get_value("town_income")) * float(mods["town_income_mult"]))}
	for b in town().data.get("built", []):
		var extra: Dictionary = Buildings.get_def(b).get("income", {})
		for r in extra:
			income[r] = income.get(r, 0) + int(extra[r])
	return income


func can_trade() -> bool:
	return is_built("market") and can_act()


## Marketplace: sell `amount` of a non-gold resource for gold.
func market_sell(res: String, amount: int) -> bool:
	if not can_trade() or res == "gold" or amount <= 0 or resources.get(res, 0) < amount:
		return false
	_j("market_sell", [res, amount])
	resources[res] -= amount
	resources["gold"] += amount * int(Buildings.market_rates()["sell"])
	events.append({"type": "trade", "res": res, "amount": -amount})
	return true


## Marketplace: buy `amount` of a non-gold resource with gold.
func market_buy(res: String, amount: int) -> bool:
	var price := amount * int(Buildings.market_rates()["buy"])
	if not can_trade() or res == "gold" or amount <= 0 or resources["gold"] < price:
		return false
	_j("market_buy", [res, amount])
	resources["gold"] -= price
	resources[res] += amount
	events.append({"type": "trade", "res": res, "amount": amount})
	return true


# --- Shops (Blacksmith / Mage Guild) --------------------------------------------------
# Bought from anywhere, like building. Stock is seeded per run, shop and week (no rng drawn), and
# what was sold is kept in the town's data ("shop_sold": ["<week>:<id>"], "lessons": {shop: n}).

## This week's artifacts at the Blacksmith (ids; [] if it isn't built).
func shop_artifacts() -> Array:
	if not is_built("smithy"):
		return []
	var r := RandomNumberGenerator.new()
	r.seed = hash([seed_value, "smithy", week()])
	var out := []
	var counts: Dictionary = Buildings.shops()["smithy"]["artifacts"]
	for rarity in ["minor", "major"]:
		var pool := Artifacts.pool(rarity)
		for i in int(counts.get(rarity, 0)):
			if pool.is_empty():
				break
			out.append(pool.pop_at(r.randi() % pool.size()))
	return out


## This week's spells at the Mage Guild: up to the week's level (1, 2, then 3), from the hero's schools.
func shop_spells() -> Array:
	if not is_built("mage_guild"):
		return []
	var r := RandomNumberGenerator.new()
	r.seed = hash([seed_value, "mage_guild", week()])
	var pool := Spells.pool(schools(), clampi(week(), 1, 3))
	var out := []
	while out.size() < int(Buildings.shops()["mage_guild"]["spells"]) and not pool.is_empty():
		out.append(pool.pop_at(r.randi() % pool.size()))
	return out


func artifact_price(id: String) -> int:
	var v := float(Artifacts.get_def(id)["value"]) * float(Buildings.shops()["smithy"]["price_mult"])
	return roundi(v / 50.0) * 50


func spell_price(id: String) -> int:
	return int(Buildings.shops()["mage_guild"]["spell_price"][str(int(Spells.get_def(id)["level"]))])


## The shop that trains a stat ("" if none does).
static func trainer_of(stat: String) -> String:
	for shop in ["smithy", "mage_guild"]:
		if Buildings.shops()[shop]["train"].has(stat):
			return shop
	return ""


## Price of the next lesson in `stat` (lessons at one shop get dearer, both of its stats together).
func train_price(stat: String) -> int:
	var cfg: Dictionary = Buildings.shops()["train_price"]
	var n := int(town().data.get("lessons", {}).get(trainer_of(stat), 0))
	return int(cfg["base"]) + int(cfg["step"]) * n


func _sold(id: String) -> bool:
	return town().data.get("shop_sold", []).has("%d:%s" % [week(), id])


## Why a shop item can't be bought now ("" when it can): "busy", "closed" (shop not built / not in stock),
## "sold" (bought this week), "slots" (no free artifact slot), "known" (spell already known), "cost".
func shop_block(kind: String, id: String) -> String:
	if not can_act():
		return "busy"
	var price := 0
	match kind:
		"artifact":
			if not shop_artifacts().has(id):
				return "closed"
			if _sold(id):
				return "sold"
			if not hero.has_free_artifact_slot():
				return "slots"
			price = artifact_price(id)
		"spell":
			if not shop_spells().has(id):
				return "closed"
			if hero.all_spells().has(id):
				return "known"
			price = spell_price(id)
		"train":
			var shop := trainer_of(id)
			if shop == "" or not is_built(shop):
				return "closed"
			price = train_price(id)
		_:
			return "closed"
	return "cost" if resources["gold"] < price else ""


func shop_buy_artifact(id: String) -> bool:
	if shop_block("artifact", id) != "":
		return false
	_j("shop_buy_artifact", [id])
	resources["gold"] -= artifact_price(id)
	var t := town()
	if not t.data.has("shop_sold"):
		t.data["shop_sold"] = []
	t.data["shop_sold"].append("%d:%s" % [week(), id])
	_take_artifact(id, false)
	events.append({"type": "shop", "kind": "artifact", "id": id})
	return true


func shop_buy_spell(id: String) -> bool:
	if shop_block("spell", id) != "":
		return false
	_j("shop_buy_spell", [id])
	resources["gold"] -= spell_price(id)
	hero.spells.append(id)
	events.append({"type": "shop", "kind": "spell", "id": id})
	events.append({"type": "learn_spell", "spell": id, "source": "guild"})
	return true


## +1 attack / defense (Blacksmith) or power / knowledge (Mage Guild) on the hero's base stats.
func shop_train(stat: String) -> bool:
	if shop_block("train", stat) != "":
		return false
	_j("shop_train", [stat])
	resources["gold"] -= train_price(stat)
	var t := town()
	if not t.data.has("lessons"):
		t.data["lessons"] = {}
	var shop := trainer_of(stat)
	t.data["lessons"][shop] = int(t.data["lessons"].get(shop, 0)) + 1
	hero.set(stat, int(hero.get(stat)) + 1)
	events.append({"type": "shop", "kind": "train", "id": stat})
	return true


# --- Recruiting -------------------------------------------------------------------

## Units available to recruit at a town or dwelling: {unit: count}.
func recruit_pool(object_id: int) -> Dictionary:
	var o: MapObject = map.objects.get(object_id)
	if o == null:
		return {}
	if o.kind == "town":
		return o.data["pool"]
	if o.kind == "dwelling":
		return {o.data["unit"]: o.data["available"]}
	return {}


## True if recruiting at `object_id` goes by caravan: the town, a Caravan Post, the hero away.
func by_caravan(object_id: int) -> bool:
	var o: MapObject = map.objects.get(object_id)
	return o != null and o.kind == "town" and is_built("caravan") and not _next_to(o)


func _next_to(o: MapObject) -> bool:
	return maxi(absi(o.pos.x - hero.pos.x), absi(o.pos.y - hero.pos.y)) <= 1


## Price of one creature recruited at `object_id`: unit_cost, plus the caravan fee on gold when sent.
func recruit_cost(object_id: int, unit: String) -> Dictionary:
	var cost := unit_cost(unit)
	if by_caravan(object_id) and cost.has("gold"):
		cost["gold"] = roundi(int(cost["gold"]) * (1.0 + float(Buildings.caravan()["fee"])))
	return cost


## Days a caravan leaving town today needs to reach the hero (at least 1): the road's move cost
## (guards ignored) over the caravan's daily move.
func caravan_days() -> int:
	var res := map.find_path(town().pos, hero.pos, true)
	var cost := int(res["costs"][-1]) if not res.is_empty() else 100 * maxi(absi(town().pos.x - hero.pos.x), absi(town().pos.y - hero.pos.y))
	return maxi(1, ceili(cost / float(Buildings.caravan()["move_per_day"])))


## Where a caravan is today: along the road from town to the hero, by the share of its trip done.
func caravan_tile(c: Dictionary) -> Vector2i:
	var res := map.find_path(town().pos, hero.pos, true)
	if res.is_empty():
		return town().pos
	var trip := maxi(1, int(c["arrive"]) - int(c["left"]))
	var share := clampf(float(day - int(c["left"])) / trip, 0.0, 1.0)
	var costs: Array = res["costs"]
	var want := share * float(costs[-1])
	for i in costs.size():
		if float(costs[i]) >= want:
			return res["path"][maxi(1, i) if costs.size() > 1 else i]
	return res["path"][-1]


## Caravans on the road: [{units: {unit: count}, left: day, arrive: day}] (kept in the town's data).
func caravans() -> Array:
	return town().data.get("caravans", [])


## Caravans whose day has come join the hero (start of a day). One without room in the army waits
## for the next day (an event says so).
func _deliver_caravans() -> void:
	var t := town()
	if not t.data.has("caravans"):
		return
	var still := []
	for c: Dictionary in t.data["caravans"]:
		if int(c["arrive"]) > day:
			still.append(c)
			continue
		var joined := {}
		var left := {}
		for u in c["units"]:
			if hero.can_add(own_unit(u)):
				hero.add_units(own_unit(u), int(c["units"][u]))
				joined[own_unit(u)] = c["units"][u]
			else:
				left[u] = c["units"][u]
		if not joined.is_empty():
			events.append({"type": "caravan_arrived", "units": joined})
		if not left.is_empty():
			c["units"] = left
			still.append(c)
			events.append({"type": "caravan_waiting", "units": left})
	t.data["caravans"] = still


## Price of one creature after artifact discounts (gold only).
func unit_cost(unit: String) -> Dictionary:
	var cost := UnitDB.get_type(unit).cost.duplicate()
	var disc := hero.art("recruit_discount")
	if cost.has("gold") and disc > 0.0:
		cost["gold"] = roundi(int(cost["gold"]) * (1.0 - minf(disc, 0.9)))
	return cost


func max_recruitable(object_id: int, unit: String) -> int:
	var avail: int = recruit_pool(object_id).get(unit, 0)
	if not hero.can_add(own_unit(unit)):
		return 0
	return mini(avail, Economy.max_affordable(resources, recruit_cost(object_id, unit)))


## The hero must be standing on (or next to) the object, or, at the town with a Caravan Post, anywhere:
## then the creatures are paid now (with the fee) and join on the day the caravan arrives.
## Returns true on success.
func recruit(object_id: int, unit: String, count: int) -> bool:
	var o: MapObject = map.objects.get(object_id)
	if o == null or count <= 0 or count > max_recruitable(object_id, unit):
		return false
	var send := by_caravan(object_id)
	if not send and not _next_to(o):
		return false
	_j("recruit", [object_id, unit, count])
	var cost := recruit_cost(object_id, unit)
	for r in cost:
		resources[r] -= cost[r] * count
	if o.kind == "town":
		o.data["pool"][unit] -= count
	else:
		o.data["available"] -= count
	if send:
		var t := town()
		if not t.data.has("caravans"):
			t.data["caravans"] = []
		var arrive := day + caravan_days()
		# Same day, same arrival: one caravan carries them all.
		for c: Dictionary in t.data["caravans"]:
			if int(c["left"]) == day and int(c["arrive"]) == arrive:
				c["units"][unit] = int(c["units"].get(unit, 0)) + count
				events.append({"type": "caravan_sent", "unit": unit, "count": count, "arrive": arrive})
				return true
		t.data["caravans"].append({"units": {unit: count}, "left": day, "arrive": arrive})
		events.append({"type": "caravan_sent", "unit": unit, "count": count, "arrive": arrive})
		return true
	hero.add_units(own_unit(unit), count)
	events.append({"type": "recruit", "unit": own_unit(unit), "count": count})
	return true


# --- Score --------------------------------------------------------------------------

## Gold value of leftover resources per point of Renown (gathered loot and kills: 100).
const TREASURY_RATE := 500

## Meta currency earned by this run (so far).
func renown() -> int:
	var total := 0
	for p in renown_parts():
		total += int(p[1])
	return total


## Renown as labelled parts: [[label, amount], ...]; they sum to renown().
func renown_parts() -> Array:
	var parts := []
	var gathered := int(stats["gathered_value"] / 100.0)
	var kills := int(stats["kills_value"] / 100.0)
	parts.append(["Resources gathered", gathered])
	parts.append(["Enemies defeated", kills])
	# Whatever is left in the treasury still counts a little (1 per TREASURY_RATE of value).
	var left := 0
	for r in resources:
		left += Economy.resource_value(r, maxi(0, int(resources[r])))
	var treasury := left / TREASURY_RATE
	parts.append(["Treasury left", treasury])
	var sub := gathered + kills + treasury
	if won:
		var bonus := 100 + 5 * maxi(0, days_left())
		parts.append(["Victory (+5 per day to spare)", bonus])
		sub += bonus
	else:
		parts.append(["Defeat: half", -(sub - sub / 2)])
		sub = sub / 2
	var heat := int(mods.get("heat", 0))
	if heat > 0:
		parts.append(["Difficulty %d" % heat, roundi(sub * (float(mods["renown_mult"]) - 1.0))])
	return parts


## Adds real time spent playing (called by the UI every frame).
func add_play_time(delta: float) -> void:
	if not over:
		play_seconds += delta


static func format_time(seconds: float) -> String:
	var t := int(seconds)
	return "%d:%02d:%02d" % [t / 3600, (t / 60) % 60, t % 60] if t >= 3600 else "%d:%02d" % [t / 60, t % 60]
