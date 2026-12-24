class_name BattleAI
extends RefCounted
## Greedy one-ply battle AI. Scores every legal action of the current stack
## in gold-equivalent value traded, and picks the best.

## Weight of expected losses from retaliation relative to damage dealt.
const RETALIATION_WEIGHT := 0.9
## Bonus multiplier for wiping out a stack entirely.
const KILL_BONUS := 1.25


static func choose_action(b: Battle) -> Dictionary:
	var s := b.current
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
			var t: BattleStack = b.stacks[a["target"]]
			var v := _attack_value(b, s, t, false)
			if t.can_retaliate() and not s.type.has("no_retaliation"):
				v -= RETALIATION_WEIGHT * _retaliation_value(b, s, t)
			# Shooters prefer not to melee if they could shoot instead.
			if s.type.is_ranged() and b.can_shoot(s):
				v *= 0.5
			# Small preference for not moving away from where we stand.
			v -= 0.01 * Hex.distance(s.pos, a["dest"])
			return maxf(v, 0.1)
		Battle.Act.MOVE:
			return _position_score(b, s, a["dest"], 1.0)
		Battle.Act.WAIT:
			# Waiting lets the enemy come to us, so we strike first next.
			return _position_score(b, s, s.pos, 1.0) + 0.005
		Battle.Act.DEFEND:
			return _position_score(b, s, s.pos, 0.85)
	return -INF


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
	var nearest := INF
	for e in b.enemies_of(s):
		nearest = minf(nearest, Hex.distance(pos, e.pos))
	var approach := 0.0 if shooting else -0.01 * nearest
	return approach - threat_mult * caution(b, s.side) * threat_at(b, s, pos)


## How much a side cares about being hit first (0 = charge, 1 = careful).
## Outgunned sides must close in; otherwise caution fades over rounds to avoid stalemates.
static func caution(b: Battle, side: int) -> float:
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


## Net value we expect to lose next round from enemy melee stacks that can reach `pos`.
static func threat_at(b: Battle, s: BattleStack, pos: Vector2i) -> float:
	var total := 0.0
	for e in b.enemies_of(s):
		if e.type.is_ranged() and e.shots_left > 0:
			continue  # shooters hit us anywhere: position doesn't matter
		if Hex.distance(e.pos, pos) > e.type.speed + 1:
			continue
		var dmg := minf(b.expected_damage(e, s, false), s.total_hp())
		var lost := dmg / s.type.hp * s.type.value
		var back := 0.0
		if not e.type.has("no_retaliation") and dmg < s.total_hp():
			var our_dmg := b.expected_damage(s, e, false) * (s.total_hp() - dmg) / s.total_hp()
			back = minf(our_dmg, e.total_hp()) / e.type.hp * e.type.value
		total += maxf(lost - back, 0.0)
	return total
