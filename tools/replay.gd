extends SceneTree
## Replays an archived run (user://runs/*.save, or a run.save) from its journal and prints it.
## godot --headless --path . --script res://tools/replay.gd -- /abs/run.save [upto=N] [battle=K] [quiet]
##   upto=N    stop after N journal entries      battle=K  print the K-th fight (1-based) blow by blow
##   quiet     only the summary and the battles
## Checks that the replay ends in the same state as the save ("REPLAY OK" / "REPLAY DIFFERS").


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		print("usage: replay.gd -- /abs/run.save [upto=N] [battle=K] [quiet]")
		quit(1)
		return
	var src := RunSave.load_run(args[0])
	if src == null:
		print("can't read ", args[0])
		quit(1)
		return
	var upto := -1
	var want_battle := -1
	var quiet := false
	for a in args.slice(1):
		if a.begins_with("upto="):
			upto = int(a.substr(5))
		elif a.begins_with("battle="):
			want_battle = int(a.substr(7))
		elif a == "quiet":
			quiet = true
	print("Build %s" % (src.game_version if src.game_version != "" else "unknown (before 0.1.0)"))
	print("Run seed %d, %s, heat %d, %d actions, %s on day %d, play time %s" % [src.seed_value, src.faction,
		int(src.mods.get("heat", 0)), src.journal.size(), ("won" if src.won else "lost") if src.over else "in progress",
		src.day, RunState.format_time(src.play_seconds)])
	var fights := [0]
	var last_request := [{}]
	var run := RunReplay.replay(src, upto, func(i: int, e: Array, r: RunState) -> void:
		var op: String = e[0]
		if op == "resolve_battle" or op == "quick_combat":
			fights[0] += 1
			var res: Dictionary = e[1][0] if op == "resolve_battle" else {}
			print("  [%d] day %d  FIGHT #%d (%s): %s" % [i, r.day, fights[0], "manual" if op == "resolve_battle" else "quick",
				_last_fight(r)])
			if fights[0] == want_battle and op == "resolve_battle":
				_print_battle(last_request[0], res["actions"])
			return
		if op == "pending_battle_request":
			# The request the UI received; rebuild it from the state before this entry.
			last_request[0] = _request_before(src, i)
			return
		if not quiet:
			print("  [%d] day %d  %s %s   | %s | army %s" % [i, r.day, op, str(e[1]), UiKit.cost_text(r.resources), _army(r.hero.army)]))
	print("Final: day %d, over=%s, won=%s, renown %d" % [run.day, run.over, run.won, run.renown()])
	if upto < 0:
		print("REPLAY OK" if RunReplay.snapshot(run) == RunReplay.snapshot(src) else "REPLAY DIFFERS (journal incomplete?)")
	quit()


static func _request_before(src: RunState, i: int) -> Dictionary:
	return RunReplay.replay(src, i)._battle_request()


static func _army(army: Array) -> String:
	var parts := []
	for e in army:
		if e != null:
			parts.append("%s×%d" % [e["unit"], e["count"]])
	return ", ".join(parts)


static func _last_fight(r: RunState) -> String:
	for k in range(r.events.size() - 1, -1, -1):
		var e: Dictionary = r.events[k]
		if e["type"] in ["battle_won", "battle_lost", "retreated", "run_over"]:
			return "%s  -> army %s" % [e["type"], _army(r.hero.army)]
	return "?"


static func _print_battle(req: Dictionary, actions: Array) -> void:
	print("    armies: you %s  vs  %s" % [_army(req["armies"][0]), _army(req["armies"][1])])
	print("    heroes: ", req["heroes"])
	var b := RunReplay.replay_battle(req, actions)
	for e in b.events:
		match e["type"]:
			"attack":
				var a: BattleStack = b.stacks[e["attacker"]]
				var d: BattleStack = b.stacks[e["defender"]]
				print("    %s(side %d) %s %s: %d dmg, %d killed" % [a.type.name, a.side,
					"retaliates on" if e["retaliation"] else ("free hit on" if e.get("free", false) else ("shoots" if e["ranged"] else "hits")),
					d.type.name, e["damage"], e["kills"]])
			"round":
				print("    -- round %d" % e["round"])
			"move":
				var m: BattleStack = b.stacks[e["stack"]]
				var path: Array = e["path"]
				print("    %s(side %d) moves %s -> %s (%d steps)" % [m.type.name, m.side, path[0], path[-1], path.size() - 1])
			"wait", "defend":
				var w: BattleStack = b.stacks[e["stack"]]
				print("    %s(side %d) %ss" % [w.type.name, w.side, e["type"]])
			"cast":
				print("    side %d casts %s" % [e["side"], e["spell"]])
			"death":
				print("    %s (side %d) dies" % [b.stacks[e["stack"]].type.name, b.stacks[e["stack"]].side])
	print("    winner: side %d" % b.winner)
