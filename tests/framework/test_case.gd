extends RefCounted
## Base class for tests. Methods named test_* are run by run_tests.gd.

var failures: Array[String] = []


func check(cond: bool, msg := "check failed") -> void:
	if not cond:
		failures.append(msg)


func check_eq(actual, expected, msg := "") -> void:
	if typeof(actual) != typeof(expected) or actual != expected:
		failures.append("%sexpected %s, got %s" % [msg + ": " if msg else "", str(expected), str(actual)])
