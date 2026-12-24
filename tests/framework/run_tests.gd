extends SceneTree
## Headless test runner. Runs every test_* method in res://tests/test_*.gd.
## Optional user arg (after --) filters test files/methods by substring.

func _initialize() -> void:
	# Run on the first frame so nodes added to root get _ready() and a live tree.
	process_frame.connect(_run, CONNECT_ONE_SHOT)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var filter: String = args[0] if args.size() > 0 else ""
	var passed := 0
	var failed := 0
	var files := Array(DirAccess.get_files_at("res://tests"))
	files.sort()
	for f: String in files:
		if not (f.begins_with("test_") and f.ends_with(".gd")):
			continue
		var script: GDScript = load("res://tests/" + f)
		if script == null:
			print("FAIL  could not load ", f)
			failed += 1
			continue
		for m in script.get_script_method_list():
			var name: String = m["name"]
			if not name.begins_with("test_"):
				continue
			if filter and not (f + "::" + name).contains(filter):
				continue
			var inst = script.new()
			await inst.call(name)  # tests may be coroutines (await frames)
			if inst.failures.is_empty():
				passed += 1
			else:
				failed += 1
				print("FAIL  %s::%s" % [f, name])
				for msg in inst.failures:
					print("        ", msg)
	print("\n%d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
