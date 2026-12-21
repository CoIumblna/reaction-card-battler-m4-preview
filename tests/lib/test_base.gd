extends SceneTree
## 测试基类（R5）：把 45 份 *_test.gd 里各抄一份的检查样板收敛到一处。
##
## 老写法（每份测试自带）：
##     extends SceneTree
##     var failures: int = 0
##     var checks: int = 0
##     const EXPECTED_CHECKS := 21
##     func _check(...) / func _check_eq(...) / func _finish()...
## 新写法：
##     extends "res://tests/lib/test_base.gd"
##     const EXPECTED_CHECKS := 21            # 照旧写；_finish() 从脚本常量里读它
##     func _initialize() -> void:
##         ... _check(...) / _check_eq(...) ...
##         _finish()
##
## 行为契约（与老样板逐字等价）：
##   · `_check` 每项打一行 `  [ok]   ...` 或 printerr `  [FAIL] ...`；
##   · `_finish()` 先查「实际执行数 == EXPECTED_CHECKS」，不等就 printerr [FAIL] [COVERAGE] 并 failures += 1；
##   · 打 `CHECKS=n FAILS=m EXPECTED=e` + `PASS` / `FAIL`，然后 quit(0/1)；
##   · run_tests.bat 只认「输出里有 PASS 且没有 [FAIL] / SCRIPT ERROR」。
##
## 迁移方式：`extends SceneTree` → `extends "res://tests/lib/test_base.gd"`，
## 删掉本文件已提供的 checks/failures 声明、_check/_check_eq/_finish 定义，
## 把 `_initialize` 尾部那段「if checks != EXPECTED_CHECKS ... quit(1)」换成一行 `_finish()` 即可。
## 没迁移的老测试照样能跑（自洽），新写测试请直接用基类。

var checks: int = 0
var failures: int = 0


func _check(condition: bool, message: String) -> void:
	checks += 1
	if condition:
		print("  [ok]   %s" % message)
	else:
		failures += 1
		printerr("  [FAIL] %s" % message)


func _check_eq(actual, expected, message: String) -> void:
	_check(actual == expected, "%s（期望 %s，实际 %s）" % [message, str(expected), str(actual)])


## 读子类脚本里的 `const EXPECTED_CHECKS := N`（没写就返回 -1 = 不查覆盖数）。
## 用 Script.get_script_constant_map() 而不是把 N 传参，是为了让迁移「只删不加」。
func _expected_checks() -> int:
	var scr = get_script()
	if scr == null:
		return -1
	var cm: Dictionary = scr.get_script_constant_map()
	if cm.has("EXPECTED_CHECKS"):
		return int(cm["EXPECTED_CHECKS"])
	return -1


func _finish() -> void:
	var expected := _expected_checks()
	if expected >= 0 and checks != expected:
		printerr("  [FAIL] [COVERAGE] 覆盖不完整：应执行 %d 项，实际 %d 项" % [expected, checks])
		failures += 1
	print("---------------------------------------")
	print("共 %d 项检查，失败 %d 项" % [checks, failures])
	if expected >= 0:
		print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, failures, expected])
	if failures == 0:
		print("PASS")
		quit(0)
	else:
		print("FAIL")
		quit(1)
