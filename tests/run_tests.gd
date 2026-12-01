extends SceneTree
## Headless unit & differential lockstep test runner for Streets of Rage 2 (Godot 4.7).
## Usage: GODOT_MCP_DISABLE_SERVER=1 godot --headless --path . -s res://tests/run_tests.gd

var total_passed: int = 0
var total_failed: int = 0
var failure_messages: Array[String] = []


func _initialize() -> void:
	print("=== Streets of Rage 2 Test Suite (Unit + Differential) ===")
	var test_files: Array[String] = []
	for subdir in ["res://tests/unit", "res://tests/differential"]:
		var dir := DirAccess.open(subdir)
		if dir == null:
			continue
		dir.list_dir_begin()
		var fname := dir.get_next()
		while fname != "":
			if not dir.current_is_dir() and fname.begins_with("test_") and fname.ends_with(".gd"):
				test_files.append(subdir + "/" + fname)
			fname = dir.get_next()
		dir.list_dir_end()
	test_files.sort()

	for path in test_files:
		_run_test_file(path)

	print("====================================")
	print("Passed: %d | Failed: %d" % [total_passed, total_failed])
	if total_failed > 0:
		for msg in failure_messages:
			printerr("  FAIL: " + msg)
		quit(1)
	else:
		quit(0)


func _run_test_file(path: String) -> void:
	var script := load(path) as Script
	if script == null:
		total_failed += 1
		failure_messages.append("%s: failed to load script" % path)
		return

	var instance: Object = script.new()
	if instance is Node:
		root.add_child(instance)

	var methods := script.get_script_method_list()
	for m in methods:
		var mname: String = m["name"]
		if mname.begins_with("test_"):
			var ok: Variant = instance.call(mname)
			if ok == false:
				total_failed += 1
				failure_messages.append("%s::%s returned false" % [path.get_file(), mname])
				print("  [FAIL] %s::%s" % [path.get_file(), mname])
			else:
				total_passed += 1
				print("  [PASS] %s::%s" % [path.get_file(), mname])

	if instance is Node:
		instance.free()
