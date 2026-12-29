class_name Battle
extends RefCounted
## Deterministic tactical battle state machine.
##
## Usage:
##   var b := Battle.new()
##   b.setup([army0, army1], [hero0, hero1], seed)
##   while not b.is_over(): b.perform(action)   # actions from get_legal_actions() or BattleAI
## Armies: Array of up to ARMY_SLOTS entries, each {"unit": String, "count": int} or null.
## Heroes: {"attack": int, "defense": int} or null.
## Every state change is appended to `events` for the UI to play back.

const COLS := 11
const ROWS := 9
const ARMY_SLOTS := 5
const DEPLOY_ROWS: Array[int] = [0, 2, 4, 6, 8]
const MAX_ROUNDS := 100
const SHOOTER_MELEE_PENALTY := 0.5

enum Act { MOVE, MELEE, SHOOT, WAIT, DEFEND, CAST }

## Every performed action, in order (with the setup and seed this replays the battle).
var actions: Array = []
var rng := RandomNumberGenerator.new()
var stacks: Array[BattleStack] = []
var obstacles: Dictionary = {}  # Vector2i -> true
var round_num := 0
var current: BattleStack = null
var winner := -1
## Side that retreated, or -1.
var retreated := -1
## Per side: whether it has a hero (only hero armies can retreat).
var has_hero: Array[bool] = [false, false]
## Hero magic per side (no hero / no knowledge = no casting).
var mana: Array[int] = [0, 0]
var max_mana: Array[int] = [0, 0]
var mana_regen: Array[int] = [0, 0]
var hero_power: Array[int] = [0, 0]
var spells: Array = [[], []]
var factions: Array[String] = ["", ""]
var spell_discount: Array[int] = [0, 0]
var school_power: Array = [{}, {}]
## Battle traits per side, from the hero's "traits" (artifacts; Artifacts.TRAIT_KEYS). Elite stacks add their own.
var traits: Array = [{}, {}]
var _phoenix_used: Array[bool] = [false, false]
var _cast_round: Array[int] = [-1, -1]
var events: Array[Dictionary] = []
## The Warlord on the field (hero dict "boss", see Warlords / MapGenerator.warlord_boss), or null.
var boss: BattleStack = null
var boss_info: Dictionary = {}
var boss_next := -1  # round of the next ability

var _queue: Array[BattleStack] = []
var _wait_queue: Array[BattleStack] = []


# --- Setup -------------------------------------------------------------------

func setup(armies: Array, heroes: Array, seed_value: int, obstacle_count := -1) -> void:
	rng.seed = seed_value
	for side in 2:
		var army: Array = armies[side]
		var hero = heroes[side] if side < heroes.size() else null
		has_hero[side] = hero != null
		if hero != null:
			var k := int(hero.get("knowledge", 0))
			max_mana[side] = Spells.max_mana(k)
			mana[side] = clampi(int(hero.get("mana", max_mana[side])), 0, max_mana[side])
			mana_regen[side] = Spells.round_regen(k) if k > 0 else 0
			hero_power[side] = int(hero.get("power", 0))
			spells[side] = hero.get("spells", []).duplicate()
			factions[side] = str(hero.get("faction", ""))
			if k > 0:
				mana_regen[side] += int(hero.get("mana_regen", 0))
			spell_discount[side] = int(hero.get("spell_discount", 0))
			school_power[side] = hero.get("school_power", {})
			traits[side] = (hero.get("traits", {}) as Dictionary).duplicate()
		for slot in mini(army.size(), ARMY_SLOTS):
			var entry = army[slot]
			if entry == null or int(entry.get("count", 0)) <= 0:
				continue
			var s := BattleStack.new(UnitDB.get_type(entry["unit"]), int(entry["count"]), side, slot)
			s.id = stacks.size()
			s.pos = Vector2i(0 if side == 0 else COLS - 1, DEPLOY_ROWS[slot])
			if hero != null:
				s.attack_bonus = int(hero.get("attack", 0))
				s.defense_bonus = int(hero.get("defense", 0))
				s.speed_bonus = int(hero.get("unit_speed", 0))
			if str(entry.get("elite", "")) != "":
				_make_elite(s, str(entry["elite"]))
			stacks.append(s)
			var haste := int(trait_of(s, "start_haste"))
			if haste > 0:
				s.effects["haste"] = haste
		if hero != null and hero.get("boss") is Dictionary and not (hero["boss"] as Dictionary).is_empty():
			_add_boss(side, hero["boss"], hero)
	if boss != null and bool(boss_info.get("walls", false)):
		_fortress_walls()
	else:
		_place_obstacles(rng.randi_range(2, 6) if obstacle_count < 0 else obstacle_count)
	_update_formations()
	_check_winner()
	if winner < 0:
		_start_round()
		_next_turn()


func _place_obstacles(n: int) -> void:
	for attempt in 50:
		obstacles.clear()
		while obstacles.size() < n:
			obstacles[Vector2i(rng.randi_range(2, COLS - 3), rng.randi_range(0, ROWS - 1))] = true
		if _field_connected():
			return
	obstacles.clear()


func _field_connected() -> bool:
	var free := 0
	var start := Vector2i(0, 0)
	for c in COLS:
		for r in ROWS:
			if not obstacles.has(Vector2i(c, r)):
				free += 1
				start = Vector2i(c, r)
	var seen := {start: true}
	var frontier: Array[Vector2i] = [start]
	while not frontier.is_empty():
		var p: Vector2i = frontier.pop_back()
		for n in Hex.neighbors(p):
			if in_bounds(n) and not obstacles.has(n) and not seen.has(n):
				seen[n] = true
				frontier.append(n)
	return seen.size() == free


# --- Queries -----------------------------------------------------------------

func is_over() -> bool:
	return winner >= 0


func in_bounds(p: Vector2i) -> bool:
	return p.x >= 0 and p.x < COLS and p.y >= 0 and p.y < ROWS


func stack_at(p: Vector2i) -> BattleStack:
	for s in stacks:
		if s.is_alive() and s.pos == p:
			return s
	return null


func is_free(p: Vector2i) -> bool:
	return in_bounds(p) and not obstacles.has(p) and stack_at(p) == null


func living(side: int) -> Array[BattleStack]:
	var out: Array[BattleStack] = []
	for s in stacks:
		if s.is_alive() and s.side == side:
			out.append(s)
	return out


func enemies_of(s: BattleStack) -> Array[BattleStack]:
	return living(1 - s.side)


func has_adjacent_enemy(s: BattleStack) -> bool:
	for e in enemies_of(s):
		if Hex.is_adjacent(s.pos, e.pos):
			return true
	return false


func can_shoot(s: BattleStack) -> bool:
	return s.type.is_ranged() and s.shots_left > 0 and not has_adjacent_enemy(s)


## Reachable hexes for a stack this turn: Dictionary dest -> parent (start maps to itself).
func reachable(s: BattleStack) -> Dictionary:
	var parents := {s.pos: s.pos}
	if s.type.is_flying():
		for c in COLS:
			for r in ROWS:
				var p := Vector2i(c, r)
				if p != s.pos and is_free(p) and Hex.distance(s.pos, p) <= s.get_speed():
					parents[p] = s.pos
		return parents
	var frontier: Array[Vector2i] = [s.pos]
	for step in s.get_speed():
		var next: Array[Vector2i] = []
		for p in frontier:
			for n in Hex.neighbors(p):
				if not parents.has(n) and is_free(n):
					parents[n] = p
					next.append(n)
		frontier = next
	return parents


func path_to(s: BattleStack, dest: Vector2i, parents: Dictionary) -> Array[Vector2i]:
	var path: Array[Vector2i] = []
	var p := dest
	while p != s.pos:
		path.push_front(p)
		p = parents[p]
	path.push_front(s.pos)
	return path


## All legal actions for the current stack.
## Each is {"type": Act, "dest": Vector2i, "target": int (stack id or -1)}.
func get_legal_actions() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if is_over() or current == null:
		return out
	var s := current
	var reach := reachable(s)
	for p in reach:
		if p != s.pos:
			out.append(_action(Act.MOVE, p))
	for e in enemies_of(s):
		for n in Hex.neighbors(e.pos):
			if reach.has(n):
				out.append(_action(Act.MELEE, n, e.id))
	if can_shoot(s):
		for e in enemies_of(s):
			out.append(_action(Act.SHOOT, s.pos, e.id))
	if not s.waited:
		out.append(_action(Act.WAIT, s.pos))
	out.append(_action(Act.DEFEND, s.pos))
	return out


static func _action(t: Act, dest: Vector2i, target := -1) -> Dictionary:
	return {"type": t, "dest": dest, "target": target}


func is_legal(action: Dictionary) -> bool:
	if action.get("type", -1) == Act.CAST:
		return current != null and spell_targets(current.side, action.get("spell", "")).has(action.get("dest", Vector2i(-1, -1)))
	for a in get_legal_actions():
		if a["type"] == action["type"] and a["dest"] == action.get("dest", a["dest"]) \
				and a["target"] == action.get("target", -1):
			return true
	return false


## Upcoming turns: the current stack first, then the rest of this round
## (waiting stacks last, slowest first), then following rounds by speed.
func turn_order_preview(n: int) -> Array[BattleStack]:
	var out: Array[BattleStack] = []
	if is_over():
		return out
	if current != null:
		out.append(current)
	for s in _queue:
		if s.is_alive() and s != current:
			out.append(s)
	var waiting := _wait_queue.filter(func(s: BattleStack) -> bool: return s.is_alive() and s != current)
	waiting.sort_custom(func(a: BattleStack, b: BattleStack) -> bool: return a.get_speed() < b.get_speed())
	for s in waiting:
		out.append(s)
	var alive := stacks.filter(func(s: BattleStack) -> bool: return s.is_alive())
	alive.sort_custom(func(a: BattleStack, b: BattleStack) -> bool:
		if a.get_speed() != b.get_speed():
			return a.get_speed() > b.get_speed()
		return a.id < b.id)
	while out.size() < n and not alive.is_empty():
		for s in alive:
			out.append(s)
	return out.slice(0, n)


# --- Damage ------------------------------------------------------------------

func damage_multiplier(attacker: BattleStack, defender: BattleStack, ranged: bool) -> float:
	var diff := attacker.get_attack() - defender.get_defense()
	var mult := 1.0
	if diff > 0:
		mult += minf(0.05 * diff, 3.0)
	else:
		mult += maxf(0.025 * diff, -0.7)
	if defender.boss:
		mult *= 1.0 + trait_of(attacker, "boss_damage")
	mult *= 1.0 + trait_of(attacker, "ranged_damage" if ranged else "melee_damage")
	mult *= maxf(0.2, 1.0 - trait_of(defender, "damage_taken"))
	if not ranged and attacker.type.is_ranged():
		mult *= SHOOTER_MELEE_PENALTY
	return mult


## Min / max damage the attacker can deal (ignoring the cap at the defender's HP).
func damage_range(attacker: BattleStack, defender: BattleStack, ranged: bool, count := -1) -> Vector2i:
	var n := attacker.count if count < 0 else count
	var m := damage_multiplier(attacker, defender, ranged)
	var lo := attacker.type.dmg_max if attacker.deals_max_damage() else attacker.type.dmg_min
	var f := spread_of(attacker)
	return Vector2i(
		maxi(1, floori(lo * n * m * f.x)),
		maxi(1, floori(attacker.type.dmg_max * n * m * f.y)))


## Gambler's Dice: the random factor on each hit, Vector2(lo, hi); (1, 1) without the dice.
## Bless removes the bad rolls (1x-2x), so "maximum damage" still means something with the dice.
func spread_of(attacker: BattleStack) -> Vector2:
	if trait_of(attacker, "damage_spread") <= 0.0:
		return Vector2.ONE
	return Vector2(1.0 if attacker.deals_max_damage() else 0.5, 2.0)


static func _kills_for(target: BattleStack, dmg: int) -> int:
	var remaining := target.total_hp() - dmg
	if remaining <= 0:
		return target.count
	return target.count - ceili(float(remaining) / target.type.hp)


## What the UI shows before an attack. Retaliation numbers assume our average damage lands.
## Returns {dmg: Vector2i, kills: Vector2i, strikes: int, ret_dmg: Vector2i, ret_kills: Vector2i}.
func preview_attack(attacker: BattleStack, target: BattleStack, ranged: bool) -> Dictionary:
	var dmg := damage_range(attacker, target, ranged)
	var out := {
		"dmg": dmg,
		"kills": Vector2i(_kills_for(target, dmg.x), _kills_for(target, dmg.y)),
		"strikes": 2 if attacker.type.has("double_strike") else 1,
		"ret_dmg": Vector2i.ZERO,
		"ret_kills": Vector2i.ZERO,
	}
	if ranged or attacker.type.has("no_retaliation") or not target.can_retaliate():
		return out
	var avg := (dmg.x + dmg.y) / 2
	var survivors := target.count - _kills_for(target, avg)
	if survivors <= 0:
		return out
	var ret := damage_range(target, attacker, false, survivors)
	out["ret_dmg"] = ret
	out["ret_kills"] = Vector2i(_kills_for(attacker, ret.x), _kills_for(attacker, ret.y))
	return out


func expected_damage(attacker: BattleStack, defender: BattleStack, ranged: bool) -> float:
	var r := damage_range(attacker, defender, ranged)
	return (r.x + r.y) / 2.0


func roll_damage(attacker: BattleStack, defender: BattleStack, ranged: bool) -> int:
	var t := attacker.type
	var lo := t.dmg_max if attacker.deals_max_damage() else t.dmg_min
	var base := 0.0
	if attacker.count <= 10:
		for i in attacker.count:
			base += rng.randi_range(lo, t.dmg_max)
	else:
		for i in 10:
			base += rng.randi_range(lo, t.dmg_max)
		base *= attacker.count / 10.0
	var f := spread_of(attacker)
	if f != Vector2.ONE:  # Gambler's Dice (RNG only drawn with the trait)
		base *= rng.randf_range(f.x, f.y)
	return maxi(1, floori(base * damage_multiplier(attacker, defender, ranged)))


# --- Actions -----------------------------------------------------------------

## Performs an action for the current stack. Returns false (and does nothing) if illegal.
## CAST ({type, spell, dest}) is the hero's spell for this round: the stack keeps its turn.
func perform(action: Dictionary) -> bool:
	if not is_legal(action):
		return false
	actions.append(action.duplicate(true))
	if action["type"] == Act.CAST:
		_cast(current.side, action["spell"], action["dest"])
		_check_winner()
		return true
	var s := current
	var t: Act = action["type"]
	match t:
		Act.MOVE:
			_move(s, action["dest"])
		Act.MELEE:
			_move(s, action["dest"])
			if s.is_alive():
				_melee(s, stacks[action["target"]])
		Act.SHOOT:
			_shoot(s, stacks[action["target"]])
		Act.WAIT:
			s.waited = true
			_wait_queue.append(s)
			events.append({"type": "wait", "stack": s.id})
		Act.DEFEND:
			s.defending = true
			events.append({"type": "defend", "stack": s.id})
	_check_winner()
	if not is_over():
		_next_turn()
	return true


## Enemies next to `s` that `dest` is not next to: moving there lets each strike once
## (a free hit, no retaliation) before the stack leaves.
func free_strikers(s: BattleStack, dest: Vector2i) -> Array[BattleStack]:
	var out: Array[BattleStack] = []
	if dest == s.pos:
		return out
	for e in enemies_of(s):
		if Hex.is_adjacent(s.pos, e.pos) and not Hex.is_adjacent(dest, e.pos):
			out.append(e)
	return out


func _move(s: BattleStack, dest: Vector2i) -> void:
	if dest == s.pos:
		return
	var path := path_to(s, dest, reachable(s))
	for e in free_strikers(s, dest):
		if not s.is_alive():
			return
		_strike(e, s, false, false, true)
	if not s.is_alive():
		return
	s.pos = dest
	events.append({"type": "move", "stack": s.id, "path": path, "flying": s.type.is_flying()})
	_update_formations()


func _melee(s: BattleStack, target: BattleStack) -> void:
	_strike(s, target, false, false)
	if target.can_retaliate() and not s.type.has("no_retaliation"):
		target.retaliated = true
		_strike(target, s, false, true)
	if s.type.has("double_strike") and s.is_alive() and target.is_alive():
		_strike(s, target, false, false)


func _shoot(s: BattleStack, target: BattleStack) -> void:
	_strike(s, target, true, false)
	s.shots_left -= 1
	if trait_of(s, "double_shot") > 0.0 and target.is_alive() and s.is_alive() and s.shots_left > 0:
		_strike(s, target, true, false)  # Twin Quiver
		s.shots_left -= 1
	if s.type.has("double_strike") and target.is_alive() and s.shots_left > 0:
		_strike(s, target, true, false)
		s.shots_left -= 1


func _strike(attacker: BattleStack, defender: BattleStack, ranged: bool, retaliation: bool, free := false) -> void:
	var dmg := roll_damage(attacker, defender, ranged)
	var dealt := mini(dmg, defender.total_hp())
	var kills := defender.take_damage(dmg)
	events.append({
		"type": "attack", "attacker": attacker.id, "defender": defender.id,
		"damage": dmg, "kills": kills, "ranged": ranged, "retaliation": retaliation, "free": free,
	})
	if not defender.is_alive():
		events.append({"type": "death", "stack": defender.id})
		_on_death(defender)
	elif not ranged and Factions.has_trait(attacker.type.faction, "rot"):
		var f := Factions.get_def(attacker.type.faction)
		defender.rot_dmg = maxi(defender.rot_dmg, ceili(dmg * float(f["rot_share"])))
		defender.rot_rounds = int(f["rot_rounds"])
		events.append({"type": "rot", "stack": defender.id, "damage": defender.rot_dmg, "rounds": defender.rot_rounds})
	if not attacker.type.on_hit.is_empty() and defender.is_alive() and not defender.boss \
			and not spell_immune(defender):  # a web, a hex: on any hit
		var oh := attacker.type.on_hit
		var sp: String = oh["spell"]
		defender.effects[sp] = maxi(int(defender.effects.get(sp, 0)), int(oh["rounds"]))
		events.append({"type": "buff", "stack": defender.id, "spell": sp, "rounds": defender.effects[sp]})
	if not ranged and attacker.is_alive():
		var ls := trait_of(attacker, "lifesteal")
		if ls > 0.0 and attacker.rot_rounds <= 0:
			var healed := attacker.heal(roundi(dealt * ls), true)
			if healed > 0:
				events.append({"type": "heal", "stack": attacker.id, "amount": healed, "revived": 0, "lifesteal": true})
		var stun := trait_of(attacker, "stun_chance")
		if stun > 0.0 and not retaliation and defender.is_alive() and not defender.boss and rng.randf() < stun:
			defender.stunned = true
			events.append({"type": "stun", "stack": defender.id})
	if not ranged and not retaliation and trait_of(attacker, "breath") > 0.0 and attacker.is_alive():
		var behind := stack_at(hex_behind(attacker.pos, defender.pos))
		if behind != null and behind.is_alive() and behind != attacker:
			_spell_damage(behind, roll_damage(attacker, behind, false), "breath")
	_update_formations()


## Retreat: the side's army is lost, the battle ends. Only on that side's turn, only with a hero.
func can_retreat(side: int) -> bool:
	return not is_over() and current != null and current.side == side and has_hero[side]


func retreat(side: int) -> bool:
	if not can_retreat(side):
		return false
	retreated = side
	events.append({"type": "retreat", "side": side})
	for s in stacks:
		if s.side == side and s.is_alive():
			s.count = 0
			s.top_hp = 0
	_finish(1 - side)
	return true


# --- Turn flow ---------------------------------------------------------------

func _start_round() -> void:
	round_num += 1
	if round_num > 1:
		for side in 2:
			mana[side] = mini(max_mana[side], mana[side] + mana_regen[side])
		for st in stacks:
			for id in st.effects.keys():
				st.effects[id] -= 1
				if st.effects[id] <= 0:
					st.effects.erase(id)
					events.append({"type": "expire", "stack": st.id, "spell": id})
		_regen_tick()
		_rot_tick()
		if is_over():
			return
	_queue.clear()
	_wait_queue.clear()
	# Speed ties between sides are broken by a seeded coin flip each round.
	var first_side := rng.randi_range(0, 1)
	for s in stacks:
		if s.is_alive():
			s.retaliated = false
			s.waited = false
			_queue.append(s)
	_queue.sort_custom(func(a: BattleStack, b: BattleStack) -> bool:
		if a.get_speed() != b.get_speed():
			return a.get_speed() > b.get_speed()
		if a.side != b.side:
			return a.side == first_side
		return a.slot < b.slot)
	events.append({"type": "round", "round": round_num})
	_boss_round()


func _next_turn() -> void:
	while true:
		var s: BattleStack = null
		while not _queue.is_empty() and s == null:
			var c: BattleStack = _queue.pop_front()
			if c.is_alive():
				s = c
		if s == null and not _wait_queue.is_empty():
			# Waiting stacks act slowest first.
			_wait_queue.sort_custom(func(a: BattleStack, b: BattleStack) -> bool:
				return a.get_speed() < b.get_speed())
			while not _wait_queue.is_empty() and s == null:
				var c: BattleStack = _wait_queue.pop_front()
				if c.is_alive():
					s = c
		if s != null and s.stunned:
			s.stunned = false
			events.append({"type": "stunned", "stack": s.id})
			continue
		if s != null:
			current = s
			s.defending = false
			_update_formations()
			events.append({"type": "turn", "stack": s.id, "round": round_num})
			return
		if round_num >= MAX_ROUNDS:
			_finish(1)
			return
		_start_round()
		if is_over():
			return


func _check_winner() -> void:
	if boss != null and winner < 0:
		if not boss.is_alive():
			events.append({"type": "boss_down", "stack": boss.id})
			_finish(1 - boss.side)
			return
		if not boss.enraged and boss.total_hp() * 2 < boss.type.hp:
			_enrage()
	var alive0 := not living(0).is_empty()
	var alive1 := not living(1).is_empty()
	if not alive0:
		_finish(1)
	elif not alive1:
		_finish(0)


func _finish(side: int) -> void:
	if winner >= 0:
		return
	winner = side
	current = null
	events.append({"type": "end", "winner": side})


# --- Results -----------------------------------------------------------------

## Surviving army for a side, in the same slot layout as the input army.
func surviving_army(side: int) -> Array:
	var army := []
	army.resize(ARMY_SLOTS)
	for s in stacks:
		if s.side == side and s.is_alive() and not s.summoned:
			army[s.slot] = {"unit": s.type.id, "count": s.count}
	return army


## Total gold-equivalent value of creatures a side lost.
func losses_value(side: int) -> int:
	var v := 0
	for s in stacks:
		if s.side == side and not s.summoned:
			v += maxi(0, s.casualties()) * s.type.value
	return v


# --- Magic -------------------------------------------------------------------

## Can `side`'s hero cast now? (on one of its stacks' turns, once per round)
func can_cast(side: int) -> bool:
	return not is_over() and current != null and current.side == side and has_hero[side] \
		and _cast_round[side] != round_num and max_mana[side] > 0


func spell_power(side: int, id: String) -> int:
	return Spells.power_for(id, hero_power[side], factions[side]) \
		+ int(school_power[side].get(Spells.get_def(id)["school"], 0))


func spell_cost(side: int, id: String) -> int:
	return maxi(1, int(Spells.get_def(id)["cost"]) - spell_discount[side])


## Valid target hexes for a spell right now ([] = can't cast). Untargeted spells: [(-1, -1)].
func spell_targets(side: int, id: String) -> Array[Vector2i]:
	if not can_cast(side) or not spells[side].has(id) or not Spells.has(id):
		return []
	if mana[side] < spell_cost(side, id):
		return []
	return targets_for(side, id)


## Where a spell could land for `side`, ignoring mana and turns (the Warlord's abilities use it).
func targets_for(side: int, id: String) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var sp := Spells.get_def(id)
	match sp["target"]:
		"enemy":
			for st in living(1 - side):
				if not spell_immune(st):
					out.append(st.pos)
		"ally":
			for st in living(side):
				if not spell_immune(st):
					out.append(st.pos)
		"ally_wounded":
			for st in living(side):
				if st.total_hp() < st.initial_count * st.type.hp and not spell_immune(st):
					out.append(st.pos)
		"hex":
			for y in ROWS:
				for x in COLS:
					out.append(Vector2i(x, y))
		"corpse":
			for st in stacks:
				if st.side != side and not st.is_alive() and not st.animated and not st.summoned \
						and _free_near(st.pos).x >= 0:
					out.append(st.pos)
		"none":
			if sp["effect"] != "summon" or _summon_hex(side, sp["unit"]).x >= 0:
				out.append(Vector2i(-1, -1))
	return out


## Stacks a spell aimed at `target` would affect, for previews and the AI.
func spell_affected(side: int, id: String, target: Vector2i) -> Array[BattleStack]:
	var sp := Spells.get_def(id)
	var out: Array[BattleStack] = []
	match sp["effect"]:
		"damage":
			if sp["target"] == "hex":
				for st in stacks:
					if st.is_alive() and Hex.distance(st.pos, target) <= int(sp.get("radius", 0)) and not spell_immune(st):
						out.append(st)
			elif stack_at(target) != null and not spell_immune(stack_at(target)):
				out.append(stack_at(target))
		"chain":
			var first := stack_at(target)
			if first != null:
				out.append(first)
				var cur := first
				for j in int(sp["jumps"]):
					var best: BattleStack = null
					for e in living(1 - side):
						if out.has(e) or spell_immune(e):
							continue
						if best == null or Hex.distance(cur.pos, e.pos) < Hex.distance(cur.pos, best.pos) \
								or (Hex.distance(cur.pos, e.pos) == Hex.distance(cur.pos, best.pos) and e.id < best.id):
							best = e
					if best == null:
						break
					out.append(best)
					cur = best
		"buff", "drain", "resurrect":
			if stack_at(target) != null and not spell_immune(stack_at(target)):
				out.append(stack_at(target))
	return out


func _cast(side: int, id: String, target: Vector2i) -> void:
	var power := spell_power(side, id)
	var amount := cast_amount(side, id, power)
	mana[side] -= spell_cost(side, id)
	_cast_round[side] = round_num
	events.append({"type": "cast", "side": side, "spell": id, "target": target, "mana": mana[side]})
	_spell_effect(side, id, target, power, amount)


## A hero spell's amount for `side`: Spells.amount, plus Sorcery on damage spells.
func cast_amount(side: int, id: String, power := -1) -> int:
	if power < 0:
		power = spell_power(side, id)
	var amount := Spells.amount(id, power)
	if Spells.get_def(id)["effect"] in ["damage", "chain", "drain"]:
		amount = roundi(amount * (1.0 + float((traits[side] as Dictionary).get("spell_damage", 0.0))))
	return amount


## What a spell does (shared by hero casts and the Warlord's free abilities).
func _spell_effect(side: int, id: String, target: Vector2i, power: int, amount: int) -> void:
	var sp := Spells.get_def(id)
	match sp["effect"]:
		"damage":
			for st in spell_affected(side, id, target):
				_spell_damage(st, amount, id)
		"chain":
			var dmg := amount
			for st in spell_affected(side, id, target):
				_spell_damage(st, dmg, id)
				dmg = maxi(1, dmg / 2)
		"buff":
			var st := stack_at(target)
			st.effects[id] = Spells.rounds(power)
			events.append({"type": "buff", "stack": st.id, "spell": id, "rounds": st.effects[id]})
		"drain":
			var st := stack_at(target)
			var before := st.total_hp()
			_spell_damage(st, amount, id)
			var drained := before - st.total_hp()
			var best: BattleStack = null
			for a in living(side):
				var missing := a.count * a.type.hp - a.total_hp()
				if missing > 0 and (best == null or missing > best.count * best.type.hp - best.total_hp()):
					best = a
			if best != null:
				var healed := best.heal(drained, false)
				events.append({"type": "heal", "stack": best.id, "amount": healed, "revived": 0})
		"resurrect":
			var st := stack_at(target)
			var before_count := st.count
			var healed := st.heal(amount, true)
			events.append({"type": "heal", "stack": st.id, "amount": healed, "revived": st.count - before_count})
		"summon":
			var n := amount
			var existing: BattleStack = null
			for st in living(side):
				if st.summoned and st.type.id == sp["unit"]:
					existing = st
			if existing != null:
				existing.count += n
				existing.initial_count += n
				events.append({"type": "reinforce", "stack": existing.id, "count": n})
			else:
				_add_summoned(side, sp["unit"], n, _summon_hex(side, sp["unit"]))
		"animate":
			var corpse := _corpse_at(target, side)
			corpse.animated = true
			var unit := UnitDB.get_type(sp["unit"])
			var n := mini(amount / unit.hp, corpse.initial_count * corpse.type.hp / unit.hp)
			_add_summoned(side, sp["unit"], maxi(1, n), _free_near(corpse.pos))


func _spell_damage(st: BattleStack, dmg: int, id: String) -> void:
	var kills := st.take_damage(dmg)
	events.append({"type": "spell_damage", "stack": st.id, "spell": id, "damage": dmg, "kills": kills})
	if not st.is_alive():
		events.append({"type": "death", "stack": st.id})
		_on_death(st)


func _corpse_at(p: Vector2i, caster_side: int) -> BattleStack:
	for st in stacks:
		if st.pos == p and not st.is_alive() and st.side != caster_side and not st.animated and not st.summoned:
			return st
	return null


func _add_summoned(side: int, unit: String, n: int, at: Vector2i) -> BattleStack:
	var st := BattleStack.new(UnitDB.get_type(unit), n, side, ARMY_SLOTS + stacks.size())
	st.id = stacks.size()
	st.summoned = true
	st.pos = at
	stacks.append(st)
	events.append({"type": "summon", "stack": st.id, "unit": unit, "count": n, "pos": at})
	return st


## Where a summoned stack appears: the free hex nearest the middle of the side's deploy column.
func _summon_hex(side: int, _unit: String) -> Vector2i:
	return _free_near(Vector2i(0 if side == 0 else COLS - 1, ROWS / 2))


## Nearest free hex to `p` (p itself if free), or (-1, -1).
func _free_near(p: Vector2i) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_d := 1 << 30
	for y in ROWS:
		for x in COLS:
			var q := Vector2i(x, y)
			if is_free(q):
				var d := Hex.distance(p, q) * 100 + q.y * COLS + q.x
				if d < best_d:
					best_d = d
					best = q
	return best


# --- The Warlord (boss) ----------------------------------------------------------

## Field positions of the fortress walls (column 7, gates at rows 2, 4 and 6).
const FORTRESS_WALLS: Array[Vector2i] = [Vector2i(7, 0), Vector2i(7, 1), Vector2i(7, 3), Vector2i(7, 5),
	Vector2i(7, 7), Vector2i(7, 8)]
const BOSS_POS := Vector2i(COLS - 1, 5)


func _add_boss(side: int, info: Dictionary, hero: Dictionary) -> void:
	var arch := Warlords.archetype(str(info.get("archetype", "")))
	if arch.is_empty():
		return
	boss_info = info.duplicate(true)
	# His own unit type: the archetype's figure with the stats the map generator scaled to his army.
	var base := UnitDB.get_type(arch["unit"])
	var t := UnitType.new()
	for prop in ["id", "faction", "voice", "tier", "attack", "defense", "dmg_min", "dmg_max", "hp", "speed",
			"shots", "growth", "cost", "abilities", "value"]:
		t.set(prop, base.get(prop))
	t.name = str(info.get("name", base.name))
	t.hp = maxi(1, int(info.get("hp", base.hp)))
	t.dmg_min = maxi(1, int(info.get("dmg_min", base.dmg_min)))
	t.dmg_max = maxi(t.dmg_min, int(info.get("dmg_max", base.dmg_max)))
	t.value = maxi(1, int(info.get("value", base.value)))
	var st := BattleStack.new(t, 1, side, ARMY_SLOTS + 50)
	st.id = stacks.size()
	st.summoned = true
	st.boss = true
	st.pos = BOSS_POS if side == 1 else Vector2i(0, 5)
	st.attack_bonus = int(hero.get("attack", 0))
	st.defense_bonus = int(hero.get("defense", 0))
	stacks.append(st)
	boss = st
	boss_next = int(arch["first"])


func _fortress_walls() -> void:
	obstacles.clear()
	for p in FORTRESS_WALLS:
		obstacles[p] = true


func boss_archetype() -> Dictionary:
	return Warlords.archetype(str(boss_info.get("archetype", ""))) if boss != null else {}


func boss_ability() -> Dictionary:
	var a := boss_archetype()
	return Warlords.ability(a["ability"]) if not a.is_empty() else {}


## At each round start: use the ability when due, and announce it a round ahead.
func _boss_round() -> void:
	if boss == null or not boss.is_alive() or winner >= 0:
		return
	var arch := boss_archetype()
	if round_num >= boss_next:
		_boss_use(arch["ability"])
		boss_next = round_num + int(arch["enraged_every"] if boss.enraged else arch["every"])
		_check_winner()
	if winner < 0 and boss_next == round_num + 1:
		events.append({"type": "boss_warn", "stack": boss.id, "ability": arch["ability"], "round": boss_next})


func _boss_use(ability_id: String) -> void:
	var ab := Warlords.ability(ability_id)
	var side := boss.side
	var power := int(boss_info.get("power", Warlords.data()["power"]))
	match ab["kind"]:
		"buff_all":
			events.append({"type": "boss_ability", "stack": boss.id, "ability": ability_id, "spell": ab["spell"]})
			for st in living(side):
				st.effects[ab["spell"]] = Spells.rounds(power)
				events.append({"type": "buff", "stack": st.id, "spell": ab["spell"], "rounds": st.effects[ab["spell"]]})
		"cast", "cast_best":
			var ids: Array = ab["spells"] if ab.has("spells") else [ab["spell"]]
			var best_id := ""
			var best_t := Vector2i(-1, -1)
			var best_v := 0.0
			for id: String in ids:
				for t in targets_for(side, id):
					var v := BattleAI.spell_value(self, side, id, t, power)
					if v > best_v:
						best_v = v
						best_id = id
						best_t = t
			if best_id == "":
				return  # nothing worth it (no corpse, nobody hurt)
			events.append({"type": "boss_ability", "stack": boss.id, "ability": ability_id, "spell": best_id, "target": best_t})
			_spell_effect(side, best_id, best_t, power, Spells.amount(best_id, power))
		"raise":
			_boss_raise(ab, power)


## Raise the Fallen: HP worth `share` of the Warlord's army goes to the stack that lost the most value,
## a wiped-out one included (it stands up on its hex if that is free). Nothing lost: the fallback
## spell (Animate Dead on the player's dead) with the same amount.
func _boss_raise(ab: Dictionary, power: int) -> void:
	var side := boss.side
	var army_hp := 0
	for st in stacks:
		if st.side == side and not st.summoned:
			army_hp += st.initial_count * st.type.hp
	var amount := maxi(1, roundi(army_hp * float(ab["share"])))
	var best: BattleStack = null
	var best_v := 0.0
	for st in stacks:
		if st.side != side or st.summoned or st.animated:
			continue
		var lost := st.initial_count * st.type.hp - st.total_hp()
		if lost <= 0 or (st.is_alive() and st.rot_rounds > 0):  # rotting: can't be healed
			continue
		if not st.is_alive():
			var other := stack_at(st.pos)
			if other != null and other != st:
				continue  # its hex is taken: it can't stand up there
		var v := minf(lost, amount) * float(st.type.value) / st.type.hp
		if v > best_v:
			best_v = v
			best = st
	if best == null:
		var fb := str(ab.get("fallback", ""))
		var t := Vector2i(-1, -1)
		var tv := 0.0
		for c in (targets_for(side, fb) if fb != "" else []):
			var v := BattleAI.spell_value(self, side, fb, c, power)
			if v > tv:
				tv = v
				t = c
		if t.x >= 0:
			events.append({"type": "boss_ability", "stack": boss.id, "ability": "raise_fallen", "spell": fb, "target": t})
			_spell_effect(side, fb, t, power, amount)
		return
	events.append({"type": "boss_ability", "stack": boss.id, "ability": "raise_fallen", "target": best.pos})
	var was_dead := not best.is_alive()
	var before := best.count
	if was_dead:  # a fresh start: no rot, can strike back
		best.top_hp = 0
		best.rot_rounds = 0
		best.rot_dmg = 0
		best.retaliated = false
	var healed := best.heal(amount, true)
	events.append({"type": "heal", "stack": best.id, "amount": healed, "revived": best.count - before, "risen": was_dead})
	_update_formations()


## Below half health, once: stronger, faster, and the ability comes sooner.
func _enrage() -> void:
	boss.enraged = true
	var e: Dictionary = Warlords.data()["enrage"]
	boss.attack_bonus += int(e["attack"])
	boss.speed_bonus += int(e["speed"])
	var arch := boss_archetype()
	boss_next = mini(boss_next, round_num + int(arch["enraged_every"]))
	events.append({"type": "boss_enrage", "stack": boss.id})


# --- Faction traits (data/factions.json) ----------------------------------------

## Rot: each rotting stack takes its rot damage; the rot wears off after its rounds.
func _rot_tick() -> void:
	for st in stacks:
		if st.rot_rounds <= 0 or not st.is_alive():
			continue
		var kills := st.take_damage(st.rot_dmg)
		events.append({"type": "rot_damage", "stack": st.id, "damage": st.rot_dmg, "kills": kills})
		st.rot_rounds -= 1
		if st.rot_rounds <= 0:
			st.rot_dmg = 0
		if not st.is_alive():
			events.append({"type": "death", "stack": st.id})
			_on_death(st)
	_check_winner()
	_update_formations()


## Shield wall: +defense per living ally on a neighbouring hex (stacks of a faction with the trait).
func _update_formations() -> void:
	for st in stacks:
		st.formation_bonus = 0
		if not st.is_alive() or not Factions.has_trait(st.type.faction, "shield_wall"):
			continue
		var f := Factions.get_def(st.type.faction)
		var n := 0
		for o in stacks:
			if o != st and o.side == st.side and o.is_alive() and Hex.distance(o.pos, st.pos) == 1:
				n += 1
		st.formation_bonus = mini(int(f["shield_wall_max"]), n * int(f["shield_wall_per_ally"]))


# --- Battle traits (artifacts, elite monsters) -------------------------------------

## A trait's value for this stack: its side's (the hero's artifacts) plus its own (elite monsters).
func trait_of(st: BattleStack, key: String) -> float:
	return float((traits[st.side] as Dictionary).get(key, 0.0)) + float(st.elite_traits.get(key, 0.0)) \
		+ float(st.type.traits.get(key, 0.0))


## Stone Golems: no spell (hero's or Warlord's, friend or foe) can touch them.
static func spell_immune(st: BattleStack) -> bool:
	return st.type.has("spell_immune")


## The hex beyond `target` seen from `from` (a dragon's breath carries on in a straight line).
static func hex_behind(from: Vector2i, target: Vector2i) -> Vector2i:
	var a := Hex.to_cube(from)
	var b := Hex.to_cube(target)
	return Hex.from_cube(b + (b - a))


## Phoenix Feather: the side's first army stack to be wiped out rises at half strength, once.
func _on_death(st: BattleStack) -> void:
	var boom := trait_of(st, "explode")
	if boom > 0.0:
		var dmg := roundi(boom * st.initial_count)
		events.append({"type": "explode", "stack": st.id, "damage": dmg})
		for n in Hex.neighbors(st.pos):
			var victim := stack_at(n)
			if victim != null and victim.is_alive() and victim != st:
				_spell_damage(victim, dmg, "explode")
	if st.summoned or st.boss or _phoenix_used[st.side] or trait_of(st, "phoenix") <= 0.0:
		return
	_phoenix_used[st.side] = true
	st.top_hp = 0
	st.rot_rounds = 0
	st.rot_dmg = 0
	st.stunned = false
	var healed := st.heal(ceili(st.initial_count * st.type.hp / 2.0), true)
	events.append({"type": "rebirth", "stack": st.id})
	events.append({"type": "heal", "stack": st.id, "amount": healed, "revived": st.count, "risen": true})


## Elite monster stack (data/elites.json): stat bonuses and battle traits.
func _make_elite(s: BattleStack, id: String) -> void:
	var d: Dictionary = Elites.get_def(id)
	if d.is_empty():
		return
	s.elite = id
	s.attack_bonus += int(d.get("attack", 0))
	s.defense_bonus += int(d.get("defense", 0))
	s.speed_bonus += int(d.get("speed", 0))
	s.elite_traits = (d.get("traits", {}) as Dictionary).duplicate()


## Regenerating elites heal a share of their full health at each round start (no revive).
func _regen_tick() -> void:
	for st in stacks:
		var r := trait_of(st, "regen")
		if r <= 0.0 or not st.is_alive():
			continue
		var healed := st.heal(ceili(st.initial_count * st.type.hp * r), false)
		if healed > 0:
			events.append({"type": "heal", "stack": st.id, "amount": healed, "revived": 0})
