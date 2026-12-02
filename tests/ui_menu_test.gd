extends SceneTree
## M4.7 主菜单 / 关卡选择 验收测试 —— **待启用基线**
##
## 运行：
##   ... --headless --path . --script res://tests/pending/ui_menu_test.gd
##
## 规格：docs/implementation-tasks.md §37.10 + §44.3（关卡条目 = DataLoader.load_enemies() 条数）
## 施工：`src/ui/main_menu.gd` / `src/ui/level_select.gd`（controller 部分抽成 RefCounted）
##
## 【这块唯一值得自动测的是「关卡列表不是写死的」】
## 界面好看不好看测不了，但「改了 enemies.json 之后重启界面跟不跟着变」是可以机器验证的，
## 而且这正是 §37.10 坑 1 明令禁止的事（UI 里不许出现中文卡名 / 关卡名字面量）。
##
## 【三个按钮的状态】
## 「继续」在有存档时才亮 —— 这条接 SaveSystem.has_save(1)，是可以断言的。

var failures: int = 0
var checks: int = 0

## 全绿时应执行 16 项。
const EXPECTED_CHECKS := 16

const MS_PATH := "res://src/ui/main_menu.gd"


func _initialize() -> void:
	print("========== M4.7 主菜单 / 关卡选择测试 ==========")

	if not ResourceLoader.exists(MS_PATH):
		_bail_all("还没有 %s（等 §37.10 实现）" % MS_PATH)
		_finish()
		return

	var ctl = load(MS_PATH).new()
	if ctl == null:
		_bail_all("main_menu.gd 加载失败（检查 Parse Error）")
		_finish()
		return

	_test_level_list(ctl)
	_test_button_states(ctl)
	_test_no_hardcoded_names(ctl)

	_finish()


func _finish() -> void:
	if checks != EXPECTED_CHECKS:
		printerr("  [FAIL] [COVERAGE] 覆盖不完整：本文件应执行 %d 项检查，实际 %d 项（有测试段被跳过 / 运行期脚本报错打断）" % [EXPECTED_CHECKS, checks])
		failures += 1
	print("---------------------------------------")
	print("共 %d 项检查，失败 %d 项" % [checks, failures])
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, failures, EXPECTED_CHECKS])
	if failures == 0:
		print("PASS")
		quit(0)
	else:
		print("FAIL")
		quit(1)


func _check(condition: bool, message: String) -> void:
	checks += 1
	if condition:
		print("  [ok]   %s" % message)
	else:
		failures += 1
		printerr("  [FAIL] %s" % message)


func _check_eq(actual, expected, message: String) -> void:
	_check(actual == expected, "%s（期望 %s，实际 %s）" % [message, str(expected), str(actual)])


func _bail_all(reason: String) -> void:
	printerr("  [FAIL] %s ——本文件 %d 项全记失败" % [reason, EXPECTED_CHECKS])
	checks += EXPECTED_CHECKS
	failures += EXPECTED_CHECKS


func _need(obj: Object, method: String, section: String) -> bool:
	if obj != null and obj.has_method(method):
		return true
	_check(false, "%s：MainMenu 还没有 %s()（等 §37.10）" % [section, method])
	return false


# ---------------------------------------------------------------- [1] 关卡列表

func _test_level_list(ctl) -> void:
	print("[1] 关卡条目数 == DataLoader.load_enemies() 条数（不写死）")
	if not _need(ctl, "level_entries", "[1]"):
		return

	var entries: Array = ctl.call("level_entries")
	var enemies: Array = DataLoader.load_enemies()
	_check_eq(entries.size(), enemies.size(), "[1] 条目数 %d == enemies.json 条数 %d" % [entries.size(), enemies.size()])
	_check(entries.size() > 0, "[1] 至少有一个关卡（实际 %d）" % entries.size())

	# 每个条目的 id 必须能在 enemies.json 里找到
	var unknown := 0
	var ids: Array = []
	for e in entries:
		if typeof(e) != TYPE_DICTIONARY:
			unknown += 1
			continue
		ids.append(str(e.get("id", "")))
	for id in ids:
		var found := false
		for u in enemies:
			if str(u.id) == str(id):
				found = true
				break
		if not found:
			unknown += 1
	_check_eq(unknown, 0, "[1] 每个条目的 id 都能在 enemies.json 里找到（找不到 %d 个）" % unknown)

	# 条目必须带显示名（从数据里来，不是 UI 里写死）
	var no_name := 0
	for e in entries:
		if typeof(e) == TYPE_DICTIONARY and str(e.get("display_name", "")) == "":
			no_name += 1
	_check_eq(no_name, 0, "[1] 每个条目都有 display_name（从数据读，%d 个缺）" % no_name)


# ---------------------------------------------------------------- [2] 按钮状态

func _test_button_states(ctl) -> void:
	print("[2] 四个按钮状态：继续按钮跟存档走")
	if not _need(ctl, "button_states", "[2]"):
		return

	var states: Dictionary = ctl.call("button_states")
	for k in ["new_game", "continue", "settings", "quit"]:
		_check(states.has(k), "[2] button_states 含 %s" % k)

	# 「继续」必须等于「有存档」（接 SaveSystem.has_save(1)）
	var has_save := false
	if ResourceLoader.exists("res://src/core/save_system.gd"):
		var scr = load("res://src/core/save_system.gd")
		if scr != null and scr.has_method("has_save"):
			has_save = bool(scr.call("has_save", 1))
	var continue_on: bool = bool(states.get("continue", not has_save))
	_check_eq(continue_on, has_save, "[2] continue 按钮可用性 == SaveSystem.has_save(1)（%s）" % str(has_save))

	# 另外三个永远可用
	_check(bool(states.get("new_game", false)), "[2] new_game 按钮永远可用")
	_check(bool(states.get("settings", false)), "[2] settings 按钮永远可用")
	_check(bool(states.get("quit", false)), "[2] quit 按钮永远可用")


# ---------------------------------------------------------------- [3] 无中文字面量

func _test_no_hardcoded_names(ctl) -> void:
	print("[3] 关卡名 / 卡名不出现在 UI 源码里（§37.10 坑 1）")
	var src := FileAccess.get_file_as_string(MS_PATH)
	_check(src != "", "[3] 能读到 main_menu.gd 源码")

	# 拿数据里真实的中文名去 grep：出现即违规
	var enemies: Array = DataLoader.load_enemies()
	var leaked: Array[String] = []
	for u in enemies:
		var nm := str(u.display_name)
		if nm.length() >= 2 and src.contains(nm):
			leaked.append(nm)
	_check(leaked.is_empty(), "[3] 敌人中文名没有硬编码在 UI 源码里（泄漏：%s）" % "、".join(leaked))

	# 卡池里的中文卡名同样不许出现
	var cards: Array = DataLoader.load_cards()
	var card_leaked: Array[String] = []
	for c in cards:
		var nm := str(c.display_name)
		if nm.length() >= 2 and src.contains(nm):
			card_leaked.append(nm)
	_check(card_leaked.is_empty(), "[3] 卡牌中文名没有硬编码在 UI 源码里（泄漏：%s）" % "、".join(card_leaked))

	# 反过来：必须真的从 DataLoader 取（否则上面两条靠「什么都不做」也能过）
	var uses_loader := src.contains("DataLoader") or src.contains("load_enemies")
	_check(uses_loader, "[3] 源码里确实调用了 DataLoader（不是靠读空列表蒙过关卡数）")
