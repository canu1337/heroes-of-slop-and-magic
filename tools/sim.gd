extends SceneTree
## AI-vs-AI battle simulator for balance checks.
## godot --headless --path . --script res://tools/sim.gd -- levy:30,crossbowman:10 vs bog_imp:30 [n=200]
## Prints win rate and average losses (gold value) for each side.


func _parse_army(spec: String) -> Array:
	var army := []
	for part in spec.split(",", false):
		var kv := part.split(":")
		army.append({"unit": kv[0], "count": int(kv[1])})
	return army


func _army_value(army: Array) -> int:
	var v := 0
	for e in army:
		v += UnitDB.get_type(e["unit"]).value * e["count"]
	return v


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var vs := args.find("vs")
	if vs != 1 or args.size() < 3:
		print("usage: -- <army> vs <army> [n=200]")
		quit(2)
		return
	var a0 := _parse_army(args[0])
	var a1 := _parse_army(args[2])
	var n := 200
	for a in args:
		if a.begins_with("n="):
			n = int(a.substr(2))
	var wins := [0, 0]
	var losses := [0, 0]
	var rounds := 0
	for i in n:
		var b := Battle.new()
		b.setup([a0, a1], [null, null], i)
		while not b.is_over():
			b.perform(BattleAI.choose_action(b))
		wins[b.winner] += 1
		losses[0] += b.losses_value(0)
		losses[1] += b.losses_value(1)
		rounds += b.round_num
	print("army A value %d  vs  army B value %d" % [_army_value(a0), _army_value(a1)])
	print("A wins %.1f%%  |  B wins %.1f%%  |  avg rounds %.1f" % [
		100.0 * wins[0] / n, 100.0 * wins[1] / n, float(rounds) / n])
	print("avg losses: A %d  B %d" % [losses[0] / n, losses[1] / n])
	quit(0)
