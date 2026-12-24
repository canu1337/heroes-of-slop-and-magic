extends "res://tests/framework/test_case.gd"
## Loads every script under res://src so parse errors in UI code fail the suite.


func _collect(dir: String, out: Array) -> void:
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		_collect(dir.path_join(d), out)


func test_all_scripts_compile() -> void:
	var files := []
	_collect("res://src", files)
	check(files.size() > 5, "found scripts")
	for f in files:
		var s: GDScript = load(f)
		check(s != null and s.can_instantiate(), "compiles: %s" % f)


func test_scenes_load() -> void:
	for f in DirAccess.get_files_at("res://scenes"):
		if f.ends_with(".tscn"):
			var ps: PackedScene = load("res://scenes/" + f)
			check(ps != null and ps.can_instantiate(), "scene loads: %s" % f)
