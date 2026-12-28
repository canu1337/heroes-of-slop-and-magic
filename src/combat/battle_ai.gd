class_name BattleAI
extends RefCounted
## Greedy one-ply battle AI. Scores every legal action of the current stack
## in gold-equivalent value traded, and picks the best.

## Weight of expected losses from retaliation relative to damage dealt.
const RETALIATION_WEIGHT := 0.9
## Bonus multiplier for wiping out a stack entirely.
const KILL_BONUS := 1.25
## An army this many times the enemy's value charges instead of holding back.
const STRONGER := 1.3


## Gold value a point of mana must buy before the AI spends it (mana carries over on the map).
const MANA_VALUE := 8.0


static func choose_action(b: Battle) -> Dictionary:
	var s := b.current
	var cast := choose_cast(b)
	if not cast.is_empty():
		return cast
	var actions := b.get_legal_actions()
	var best: Dictionary = {}
	var best_score := -INF
	for a in actions:
		var score := _score(b, s, a)
		if score > best_score:
			best_score = score
			best = a
	return best


static func _score(b: Battle, s: BattleStack, a: Dictionary) -> float:
	match a["type"]:
		Battle.Act.SHOOT:
			return _attack_value(b, s, b.stacks[a["target"]], true)
		Battle.Act.MELEE:
			if _boss_holds(b, s) and a["dest"] != s.pos:
				return -1000.0
			var t: BattleStack = b.stacks[a["target"]]
			# Walking away from adjacent enemies: their free hits land first, so fewer of us arrive.
			var free_hp := _free_strike_hp(b, s, a["dest"])
			var arrive := clampf(1.0 - free_hp / float(s.total_hp()), 0.0, 1.0)
			var v := _attack_value(b, s, t, false) * arrive
			if t.can_retaliate() and not s.type.has("no_retaliation"):
				v -= RETALIATION_WEIGHT * _retaliation_value(b, s, t)
			# Shooters prefer not to melee if they could shoot instead.
			if s.type.is_ranged() and b.can_shoot(s):
				v *= 0.5
			# Small preference for not moving away from where we stand.
			v -= 0.01 * Hex.distance(s.pos, a["dest"])
			# Attacking is always worth a little (no stalling), but the free hits count in full:
			# clamping after subtracting them made leaving a fight to hit someone else tie with staying.
			return maxf(v, 0.1) - _free_strike_value(b, s, a["dest"])
		Battle.Act.MOVE:
			if _boss_holds(b, s):
				return -1000.0  # the Warlord holds the back line (attacking from there is still fine)
			return _position_score(b, s, a["dest"], 1.0) - _free_strike_value(b, s, a["dest"])
		Battle.Act.WAIT:
			# Waiting lets the enemy come to us, so we strike first next.
			return _position_score(b, s, s.pos, 1.0) + 0.005
		Battle.Act.DEFEND:
			return _position_score(b, s, s.pos, 0.85)
	return -INF


## Expected HP we'd lose to free strikes from enemies we move away from.
static func _free_strike_hp(b: Battle, s: BattleStack, dest: Vector2i) -> float:
	var hp := 0.0
	for e in b.free_strikers(s, dest):
		hp += b.expected_damage(e, s, false)
	return minf(hp, s.total_hp())


## Expected value we'd lose to free strikes from enemies we move away from.
static func _free_strike_value(b: Battle, s: BattleStack, dest: Vector2i) -> float:
	return _free_strike_hp(b, s, dest) / s.type.hp * s.type.value


## Value (in gold) of the creatures we'd expect to kill, capped by the target's HP.
static func _attack_value(b: Battle, s: BattleStack, t: BattleStack, ranged: bool) -> float:
	var dmg := minf(b.expected_damage(s, t, ranged), t.total_hp())
	if s.type.has("double_strike") and dmg < t.total_hp():
		dmg = minf(dmg * 2.0, t.total_hp())
	var v := dmg / t.type.hp * t.type.value
	if dmg >= t.total_hp():
		v *= KILL_BONUS
	return v


## Expected value we'd lose to the target's retaliation, after our hit lands.
static func _retaliation_value(b: Battle, s: BattleStack, t: BattleStack) -> float:
	var dmg := b.expected_damage(s, t, false)
	var remaining_hp := t.total_hp() - dmg
	if remaining_hp <= 0:
		return 0.0
	var survivors := ceili(remaining_hp / t.type.hp)
	var full := b.expected_damage(t, s, false)
	var ret := minf(full * float(survivors) / t.count, s.total_hp())
	return ret / s.type.hp * s.type.value


## How good it is to end the turn at `pos` without attacking (always <= 0).
## Combines staying out of enemy reach with closing the distance.
## `threat_mult` < 1 models defending.
static func _position_score(b: Battle, s: BattleStack, pos: Vector2i, threat_mult: float) -> float:
	var shooting := b.can_shoot(s) and pos == s.pos
	# Close in on the nearest enemy and on their army as a whole (value-weighted): heading for the
	# nearest alone sent stacks drifting sideways into corners while they held back.
	var nearest := INF
	var sum := 0.0
	var weight := 0.0
	for e in b.enemies_of(s):
		var d := float(Hex.distance(pos, e.pos))
		nearest = minf(nearest, d)
		var v := e.total_hp() / float(e.type.hp) * e.type.value
		sum += d * v
		weight += v
	var spread := sum / weight if weight > 0.0 else 0.0
	var approach := 0.0 if shooting else -0.01 * (0.5 * nearest + 0.5 * spread)
	return approach - threat_mult * caution(b, s.side) * threat_at(b, s, pos)


## The Warlord stays behind the walls until enraged or round BOSS_JOINS: walking out alone got
## the fight over in two rounds.
const BOSS_JOINS := 4


static func _boss_holds(b: Battle, s: BattleStack) -> bool:
	return s.boss and not s.enraged and b.round_num < BOSS_JOINS


## How much a side cares about being hit first (0 = charge, 1 = careful).
## Outgunned at range, or clearly the stronger army: charge. Otherwise careful, fading by a quarter a
## round (to avoid stalemates). Fading faster (half a round) made faster stacks walk into reach
## without striking: tier 1 went from 53% to 96% for the slower side.
static func caution(b: Battle, side: int) -> float:
	var mine := army_value(b, side)
	if mine >= STRONGER * army_value(b, 1 - side):
		return 0.0
	var ours := 0.0
	var theirs := 0.0
	for st in b.stacks:
		if st.is_alive() and st.type.is_ranged() and st.shots_left > 0:
			if st.side == side:
				ours += st.total_hp() / float(st.type.hp) * st.type.value
			else:
				theirs += st.total_hp() / float(st.type.hp) * st.type.value
	if theirs > ours:
		return 0.0
	return clampf(1.0 - (b.round_num - 1) * 0.25, 0.0, 1.0)


## Gold value of a side's living creatures.
static func army_value(b: Battle, side: int) -> float:
	var v := 0.0
	for st in b.stacks:
		if st.is_alive() and st.side == side:
			v += st.total_hp() / float(st.type.hp) * st.type.value
	return v


## Net value we expect to lose next round from enemy melee stacks that can reach `pos`.
static func threat_at(b: Battle, s: BattleStack, pos: Vector2i) -> float:
	var total := 0.0
	for e in b.enemies_of(s):
		if e.type.is_ranged() and e.shots_left > 0:
			continue  # shooters hit us anywhere: position doesn't matter
		if Hex.distance(e.pos, pos) > e.get_speed() + 1:
			continue
		var dmg := minf(b.expected_damage(e, s, false), s.total_hp())
		var lost := dmg / s.type.hp * s.type.value
		var back := 0.0
		if not e.type.has("no_retaliation") and dmg < s.total_hp():
			var our_dmg := b.expected_damage(s, e, false) * (s.total_hp() - dmg) / s.total_hp()
			back = minf(our_dmg, e.total_hp()) / e.type.hp * e.type.value
		total += maxf(lost - back, 0.0)
	return total


# --- Magic -------------------------------------------------------------------

## The best spell for the current side's hero, or {} if none is worth its mana.
static func choose_cast(b: Battle) -> Dictionary:
	if b.current == null or not b.can_cast(b.current.side):
		return {}
	var side := b.current.side
	var best: Dictionary = {}
	var best_score := 0.0
	for id in b.spells[side]:
		var cost := float(b.spell_cost(side, id))
		for t in b.spell_targets(side, id):
			var v := spell_value(b, side, id, t) - cost * MANA_VALUE
			if v > best_score:
				best_score = v
				best = {"type": Battle.Act.CAST, "spell": id, "dest": t}
	return best


## Rough gold value of casting `id` at `target` for `side`.
static func spell_value(b: Battle, side: int, id: String, target: Vector2i, power := -1) -> float:
	var sp := Spells.get_def(id)
	var own := power < 0  # the hero's own cast (Sorcery applies); the Warlord's abilities pass a power
	if power < 0:
		power = b.spell_power(side, id)
	var amount := float(b.cast_amount(side, id, power) if own else Spells.amount(id, power))
	var rounds := float(Spells.rounds(power))
	var v := 0.0
	match sp["effect"]:
		"damage", "chain":
			var dmg := amount
			for st in b.spell_affected(side, id, target):
				var hit := minf(dmg, st.total_hp())
				var val := hit / st.type.hp * st.type.value * (KILL_BONUS if hit >= st.total_hp() else 1.0)
				v += val if st.side != side else -val * 1.2
				if sp["effect"] == "chain":
					dmg = maxf(1.0, floorf(dmg / 2.0))
		"drain":
			var st := b.stack_at(target)
			var hit := minf(amount, st.total_hp())
			v = hit / st.type.hp * st.type.value * 1.5
		"buff":
			var st := b.stack_at(target)
			if st.effects.has(id):
				return 0.0
			var mods: Dictionary = sp["mods"]
			var factor := 0.0
			factor += absf(float(mods.get("attack", 0))) * 0.03
			factor += absf(float(mods.get("defense", 0))) * 0.03
			factor += float(mods.get("speed", 0)) * 0.04
			factor += 0.2 if mods.has("max_damage") else 0.0
			factor += 0.25 if mods.has("speed_mult") else 0.0
			# Debuffs on enemies, buffs on allies (anything else is worthless).
			var wants_enemy := float(mods.get("attack", 0)) < 0 or mods.has("speed_mult")
			if (st.side != side) != wants_enemy:
				return 0.0
			v = st.type.value * st.count * factor * minf(rounds, 3.0) / 2.0
		"resurrect":
			var st := b.stack_at(target)
			var missing := float(st.initial_count * st.type.hp - st.total_hp())
			v = minf(amount, missing) / st.type.hp * st.type.value
		"summon":
			var unit := UnitDB.get_type(sp["unit"])
			v = amount * unit.value * 0.8
		"animate":
			var unit := UnitDB.get_type(sp["unit"])
			v = floorf(amount / unit.hp) * unit.value * 0.8
	return v
