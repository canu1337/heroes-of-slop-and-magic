extends SceneTree
## Idle-cost probe: starts a throwaway run (seed 7), sits on the map for a few seconds with no
## input and reports frames, script time and draw calls. Rendering must be on (run with a display /
## xvfb-run, not --headless).
##   godot --path . --script res://tools/perf_idle.gd -- [secs=6] [lowcpu]

var _t := 0.0
var _secs := 6.0
var _frames0 := 0
var _proc := 0.0
var _draws := 0
var _n := 0
var _cpu0 := 0.0
var _draw_counts := {}
var _hooked := false
var _off := ""  # dev: switch a part off after settling: scripts | map | side | all


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("secs="):
			_secs = float(a.substr(5))
		if a.begins_with("off="):
			_off = a.substr(4)
		if a == "lowcpu":
			OS.low_processor_usage_mode = true
	var game: Node = load("res://scenes/game.tscn").instantiate()
	game.set("_args", {"seed": "7"})
	root.add_child(game)


func _process(delta: float) -> bool:
	_t += delta
	if _t < 2.0:  # let it settle
		if _t > 1.5 and not _hooked:
			_hooked = true
			var scr: Node = root.find_children("*", "MapScreen", true, false)[0]
			match _off:
				"scripts": root.get_child(root.get_child_count() - 1).process_mode = Node.PROCESS_MODE_DISABLED
				"map": scr.view.visible = false
				"side": scr.get_node("Side").visible = false
				"all": scr.visible = false
			for n in root.find_children("*", "CanvasItem", true, false):
				var key := "%s (%s)" % [n.name, n.get_script().resource_path.get_file() if n.get_script() else n.get_class()]
				n.draw.connect(func() -> void: _draw_counts[key] = _draw_counts.get(key, 0) + 1)
		_frames0 = Engine.get_frames_drawn()
		_cpu0 = Time.get_ticks_usec()
		return false
	_proc += Performance.get_monitor(Performance.TIME_PROCESS)
	_draws += int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	_n += 1
	if _t >= 2.0 + _secs:
		var frames := Engine.get_frames_drawn() - _frames0
		print("PERF frames_drawn/s=%.1f process_ms/frame=%.3f draw_calls/frame=%.0f" % [
			frames / _secs, _proc / maxi(_n, 1) * 1000.0, float(_draws) / maxi(_n, 1)])
		for k in _draw_counts:
			print("PERF redraws in %.0fs: %s x%d" % [_secs, k, _draw_counts[k]])
		return true
	return false
