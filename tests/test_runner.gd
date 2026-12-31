extends RefCounted

## Minimal headless test runner. No engine dependencies.

var passed := 0
var failed := 0
var failures: Array[String] = []

var _suite := ""
var _test := ""
var _test_failed := false

func suite(name: String) -> void:
	_suite = name
	print("\n== %s ==" % name)

func test(name: String, fn: Callable) -> void:
	_test = name
	_test_failed = false
	fn.call(self)
	if _test_failed:
		failed += 1
		print("  [FAIL] %s" % name)
	else:
		passed += 1
		print("  [PASS] %s" % name)

func fail(message: String) -> void:
	_test_failed = true
	failures.append("%s / %s: %s" % [_suite, _test, message])
	print("      -> %s" % message)

func assert_true(condition: bool, message: String = "") -> void:
	if not condition:
		fail("expected true. %s" % message)

func assert_false(condition: bool, message: String = "") -> void:
	if condition:
		fail("expected false. %s" % message)

func assert_eq(actual, expected, message: String = "") -> void:
	if typeof(actual) != typeof(expected) or actual != expected:
		fail("%s expected <%s> (%s), got <%s> (%s)" % [
			message, str(expected), type_string(typeof(expected)),
			str(actual), type_string(typeof(actual)),
		])

func assert_ne(actual, unexpected, message: String = "") -> void:
	if typeof(actual) == typeof(unexpected) and actual == unexpected:
		fail("%s expected != <%s>" % [message, str(unexpected)])

func assert_between(value: int, lo: int, hi: int, message: String = "") -> void:
	if value < lo or value > hi:
		fail("%s expected %d in [%d, %d]" % [message, value, lo, hi])

func assert_has(haystack, needle, message: String = "") -> void:
	if not haystack.has(needle):
		fail("%s expected to contain <%s>, got <%s>" % [message, str(needle), str(haystack)])

func assert_contains(text: String, part: String, message: String = "") -> void:
	if text.find(part) < 0:
		fail("%s expected <%s> to contain <%s>" % [message, text, part])
