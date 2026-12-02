extends SceneTree
## M4.9b 存档：版本迁移 + 损坏兜底 验收测试 —— **待启用基线**
##
## 运行：
##   ... --headless --path . --script res://tests/pending/save_migrate_test.gd
##
## 规格：docs/implementation-tasks.md §37.13
## 施工：`src/core/save_system.gd` 加 `_migrate(from, data)` + 读失败兜底链路
##
## 【本段的旧档必须是「测试内构造的」】
## 往仓库里提交一份 slot1.v0.json 当夹具会过时，而且没人知道它对应哪个字段版本。
## 所以 v0 假档在 `_write_raw()` 里当场拼 JSON 写进 user://，测完删。
##
## 【损坏兜底的完整链路】（§37.13，本文件按它断言）
##   读到坏 JSON → 不崩 → 原始文件改名成 `<槽位>.bad`（保留证据）→ 返回空字典 →
##   界面层根据空字典提示「存档损坏已重置」。本文件只测 core 侧那三步（改名 / 空字典 / 不崩）。

var failures: int = 0
var checks: int = 0
var table: ReactionTable

## 全绿时应执行 16 项。
const EXPECTED_CHECKS := 14

const SAVE_DIR := "user://saves/"


func _initialize() -> void:
	print("========== M4.9b 存档迁移与兜底测试 ==========")
	table = ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")

	if not ResourceLoader.exists("res://src/core/save_system.gd"):
		_bail_all("还没有 src/core/save_system.gd（等 §37.13 实现）")
		_finish()
		return

	_test_migrate_v0_to_v1()
	_test_reject_high_version()
	_test_corrupt_json()

	_finish()


func _finish() -> void:
	_cleanup()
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


# ---------------------------------------------------------------- 断言 / 门卫

func _check(condition: bool, message: String) -> void:
	checks += 1
	if condition:
		print("  [ok]   %s" % message)
	else:
		failures += 1
		printerr("  [FAIL] %s" % message)


func _check_eq(actual, expected, message: String) -> void:
	_check(actual == expected, "%s（期望 %s，实际 %s）" % [message, str(expected), str(actual)])


## 整文件作废：把 EXPECTED_CHECKS 条全部记成失败，只打一行（不打 N 行噪音）。
func _bail_all(reason: String) -> void:
	printerr("  [FAIL] %s ——本文件 %d 项全记失败" % [reason, EXPECTED_CHECKS])
	checks += EXPECTED_CHECKS
	failures += EXPECTED_CHECKS


func _need(obj: Object, method: String, section: String) -> bool:
	if obj != null and obj.has_method(method):
		return true
	_check(false, "%s：SaveSystem 还没有 %s()（等 §37.13）" % [section, method])
	return false


# ---------------------------------------------------------------- 造物

func _ss():
	var scr = load("res://src/core/save_system.gd")
	if scr == null:
		return null
	return scr


func _ss_call(method: String, args: Array = []):
	var scr = _ss()
	if scr == null or not scr.has_method(method):
		return null
	return scr.callv(method, args)


func _slot() -> int:
	return 9002


func _path() -> String:
	return SAVE_DIR + "slot%d.json" % _slot()


func _bad_path() -> String:
	return SAVE_DIR + "slot%d.json.bad" % _slot()


## 直接把原始文本写进存档位置（用来伪造旧版本 / 坏档）
func _write_raw(text: String) -> void:
	var dir := DirAccess.open("user://")
	if dir != null and not dir.dir_exists("saves"):
		dir.make_dir("saves")
	var f := FileAccess.open(_path(), FileAccess.WRITE)
	if f != null:
		f.store_string(text)
		f.close()


func _cleanup() -> void:
	for p in [_path(), _bad_path()]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))


# ---------------------------------------------------------------- [1] v0 → v1

func _test_migrate_v0_to_v1() -> void:
	print("[1] v0 假档能升到 v1")
	if not _need(_ss(), "load_game", "[1]"):
		return

	_cleanup()
	# 测试内构造的 v0：没有 version 键（或 version=0），字段名用旧写法
	var v0 := {
		"turn": 5,
		"energy": 3,
		"player_hq_hp": 20,
		"enemy_hq_hp": 9,
		"hand": ["footman"],
		"deck": ["archer"],
		"level_id": "slime",
		"deck_id": "player_deck",
	}
	_write_raw(JSON.stringify(v0))
	_check(FileAccess.file_exists(_path()), "[1] v0 假档已写入 %s" % _path())

	var back: Dictionary = _ss_call("load_game", [_slot()])
	_check(not back.is_empty(), "[1] v0 档能读出来（不是被当成坏档丢掉）")
	_check_eq(int(back.get("version", -1)), 1, "[1] 迁移后 version 升到 1")
	_check_eq(int(back.get("turn", -1)), 5, "[1] 迁移保留原数据（turn 5 还在）")
	_check_eq(str(back.get("level_id", "")), "slime", "[1] 迁移保留关卡 id")


# ---------------------------------------------------------------- [2] 高版本被拒

func _test_reject_high_version() -> void:
	print("[2] 未知高版本被拒（返回空，不是崩溃，也不许把档改坏）")
	if not _need(_ss(), "load_game", "[2]"):
		return

	_cleanup()
	var future := {
		"version": 99,
		"turn": 5,
		"energy": 3,
		"player_hq_hp": 20,
		"enemy_hq_hp": 9,
		"hand": [],
		"deck": [],
		"level_id": "slime",
		"deck_id": "player_deck",
	}
	_write_raw(JSON.stringify(future))
	var back: Dictionary = _ss_call("load_game", [_slot()])
	_check(back.is_empty(), "[2] version 99 读回空字典（拒绝而不是崩溃）")

	# 高版本档不该被当成坏档删掉/改掉：原始文件必须还在且内容不变
	_check(FileAccess.file_exists(_path()), "[2] 高版本档的原始文件仍在（没被删除）")
	var raw: String = FileAccess.get_file_as_string(_path())
	_check(raw.contains("99"), "[2] 原始文件内容没被改写（version 99 还在）")

	# 也不该产生 .bad（那是坏档专用的，高版本是「不认识」不是「损坏」）
	_check(not FileAccess.file_exists(_bad_path()), "[2] 高版本档没有产生 .bad 备份（它没坏，只是太新）")


# ---------------------------------------------------------------- [3] 坏档兜底

func _test_corrupt_json() -> void:
	print("[3] 乱码档：不崩、自动备份 .bad、返回空")
	if not _need(_ss(), "load_game", "[3]"):
		return

	_cleanup()
	_write_raw("{ this is not valid json ]]]")
	_check(FileAccess.file_exists(_path()), "[3] 乱码档已就位")

	var back: Dictionary = _ss_call("load_game", [_slot()])
	_check(back.is_empty(), "[3] 乱码档读回空字典（不崩）")
	_check(FileAccess.file_exists(_bad_path()), "[3] 坏档被备份成 %s" % _bad_path())
	_check(not FileAccess.file_exists(_path()), "[3] 原存档位置已被清出（好让界面提示后能重新开始）")

	# 再调一次也不能崩（第二次已经没有文件了）
	var again: Dictionary = _ss_call("load_game", [_slot()])
	_check(again.is_empty(), "[3] 坏档被清掉后再读一次仍是空字典，不崩")
