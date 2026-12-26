class_name RunReplay
extends RefCounted
## Rebuilds a run from its journal (RunState.journal): same seed, faction and mods, then every
## recorded action in order. Used by tools/replay.gd to debug archived runs (user://runs/*.save).


## A fresh run with `src`'s setup, after the first `upto` journal entries (-1 = all).
## `on_step(i: int, entry: Array, run: RunState)` is called after each entry.
static func replay(src: RunState, upto := -1, on_step := Callable()) -> RunState:
	var run := RunState.create(src.seed_value, src.faction, src.mods)
	run.run_id = src.run_id
	var n := src.journal.size() if upto < 0 else mini(upto, src.journal.size())
	for i in n:
		var e: Array = src.journal[i]
		run.callv(e[0], e[1])
		if on_step.is_valid():
			on_step.call(i, e, run)
	return run


## Battle request + recorded actions -> the replayed Battle (events in b.events).
static func replay_battle(request: Dictionary, actions: Array) -> Battle:
	var b := Battle.new()
	b.setup(request["armies"], request["heroes"], request["seed"])
	for a in actions:
		if b.is_over() or not b.perform(a):
			break
	return b


## Comparable form of a run's state (no clock, no journal).
static func snapshot(run: RunState) -> String:
	var d := RunSave.to_dict(run)
	d.erase("play_seconds")
	d.erase("journal")
	d.erase("recorded")  # set when the profile banks the run, after the journal ends
	d.erase("recorded")  # set when the profile banks the run, after the journal ends
	return var_to_str(d)
