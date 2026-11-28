extends SceneTree
## Minimal headless test runner. A test file extends this, overrides _tests() to
## list its test method names, and calls _check() inside them.
##   godot --headless --path . -s res://tests/test_x.gd             # all tests in file
##   godot --headless --path . -s res://tests/test_x.gd -- test_a   # only named tests
## Exit code is non-zero on any failed check (or if nothing ran).

var _failures := 0


func _tests() -> Array[String]:
	return []


func _init() -> void:
	var only := OS.get_cmdline_user_args()
	var ran := 0
	for t in _tests():
		if not only.is_empty() and t not in only:
			continue
		var before := _failures
		call(t)
		ran += 1
		print(("PASS  " if _failures == before else "FAIL  ") + t)
	print("%s: %d test(s), %d failed check(s)" % [get_script().resource_path.get_file(), ran, _failures])
	quit(1 if _failures > 0 or ran == 0 else 0)


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		printerr("    ", msg)
