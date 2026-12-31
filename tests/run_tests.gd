extends SceneTree

## Headless test entry point.
## Run: Godot_v4.8-stable_win64_console.exe --headless --path D:/six/script -s tests/run_tests.gd

const TestRunner = preload("res://tests/test_runner.gd")

const TEST_SCRIPTS := [
	"res://tests/test_rules.gd",
	"res://tests/test_game.gd",
	"res://tests/test_controller.gd",
	"res://tests/test_ai.gd",
	"res://tests/test_ui.gd",
]

func _initialize() -> void:
	var runner = TestRunner.new()
	for path in TEST_SCRIPTS:
		var script = load(path)
		if script == null or not script.can_instantiate():
			runner.failed += 1
			runner.fail("could not load " + path)
			continue
		script.new().run(runner)
	print("\n========================================")
	print("TOTAL: %d passed, %d failed" % [runner.passed, runner.failed])
	if runner.failed > 0:
		print("FAILURES:")
		for failure in runner.failures:
			print(" - " + failure)
	print("========================================")
	quit(0 if runner.failed == 0 else 1)
