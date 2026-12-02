extends SceneTree
## M4.9a 存档：结构 + 读写 + 校验 验收测试 —— **待启用基线**
##
## 运行：
##   ... --headless --path . --script res://tests/pending/save_test.gd
##
## 规格：docs/implementation-tasks.md §37.12（本节为正典）+ §44.3 末行
## 施工：新建 `src/core/save_system.gd`
##
## 【为什么这段一定要跑真文件】
## 存档的唯一价值是「关掉再打开还在」。只测内存里的 Dictionary 深比较，
## 测不到 `user://` 路径拼错、编码错、目录不存在、写了一半就返回 true 这些真实故障。
## 所以本文件用**测试名当槽位号**，落盘到真 `user://saves/`，测完删干净。
##
## 【为什么不能序列化整个 Battle】
## Battle 里有 Card / Unit / Board 三层引用，直接序列化等于把 core 的内部结构钉死成文件格式，
## 以后改任何字段都要写迁移。存档内容必须是 `snapshot()` 的子集 + 关卡/牌组 id。

var failures: int = 0
var checks: int = 0
var table: ReactionTable

## 全绿时应执行 20 项。
const EXPECTED_CHECKS := 16

const SAVE_PATH_PREFIX := "user://saves/"


func _initialize() -> void:
	print("========== M4.9a 存档读写测试 ==========")
	table = ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")

	# 文件级探测：SaveSystem 这个类都不存在时，整批记红后干净退出
	if not ResourceLoader.exists("res://src/core/save_system.gd"):
		_bail_all("还没有 src/core/save_system.gd（等 §37.12 实现）")
		_finish()
		return

	_test_roundtrip()
	_test_version()
	_test_reject_bad()
	_test_path_is_user()
	_test_has_save()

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
	_check(false, "%s：SaveSystem 还没有 %s()（等 §37.12）" % [section, method])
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


## 一份最小合法存档内容（§37.12：snapshot 的子集 + 关卡/牌组 id）
func _state(turn_value: int = 3) -> Dictionary:
	return {
		"turn": turn_value,
		"energy": 4,
		"player_hq_hp": 18,
		"enemy_hq_hp": 12,
		"hand": ["footman", "archer", "fire_mage"],
		"deck": ["tank", "footman"],
		"level_id": "slime",
		"deck_id": "player_deck",
	}


## 用测试名当槽位，避免多份测试互相踩存档
func _slot() -> int:
	return 9001


func _cleanup() -> void:
	var p := SAVE_PATH_PREFIX + "slot%d.json" % _slot()
	if FileAccess.file_exists(p):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	var bad := SAVE_PATH_PREFIX + "slot%d.json.bad" % _slot()
	if FileAccess.file_exists(bad):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(bad))


# ---------------------------------------------------------------- [1] 存读一致

func _test_roundtrip() -> void:
	print("[1] 存 → 读，内容深比较一致")
	if not _need(_ss(), "save_game", "[1]"):
		return
	if not _need(_ss(), "load_game", "[1]"):
		return

	_cleanup()
	var src := _state(3)
	var ok: bool = bool(_ss_call("save_game", [src, _slot()]))
	_check(ok, "[1] save_game() 返回 true")

	var back: Dictionary = _ss_call("load_game", [_slot()])
	_check(not back.is_empty(), "[1] load_game() 读回非空字典")

	# 深比较：逐键比，数组也逐项比（不依赖 == 对嵌套结构的细节）
	var diffs: Array[String] = []
	for k in src.keys():
		if not back.has(k):
			diffs.append("缺键 %s" % k)
			continue
		var a = src[k]
		var b = back[k]
		if typeof(a) == TYPE_ARRAY and typeof(b) == TYPE_ARRAY:
			if (a as Array).size() != (b as Array).size():
				diffs.append("%s 长度 %d≠%d" % [k, (a as Array).size(), (b as Array).size()])
			else:
				for i in range((a as Array).size()):
					if str((a as Array)[i]) != str((b as Array)[i]):
						diffs.append("%s[%d] %s≠%s" % [k, i, str((a as Array)[i]), str((b as Array)[i])])
		elif str(a) != str(b):
			diffs.append("%s %s≠%s" % [k, str(a), str(b)])
	_check(diffs.is_empty(), "[1] 读回内容与原内容深比较一致（差异：%s）" % "；".join(diffs))

	# 再存一次再读一次：证明不是「第一次写对了、覆盖写坏了」
	var src2 := _state(7)
	_ss_call("save_game", [src2, _slot()])
	var back2: Dictionary = _ss_call("load_game", [_slot()])
	_check_eq(int(back2.get("turn", -1)), 7, "[1] 覆盖同一槽位后读到的是新内容（turn 3 → 7）")


# ---------------------------------------------------------------- [2] 版本号

func _test_version() -> void:
	print("[2] 版本号写入正确")
	if not _need(_ss(), "save_game", "[2]"):
		return

	_cleanup()
	_ss_call("save_game", [_state(), _slot()])
	var back: Dictionary = _ss_call("load_game", [_slot()])
	_check(back.has("version"), "[2] 读回的存档里有 version 键")
	_check_eq(int(back.get("version", -1)), 1, "[2] version == 1（§37.12 SAVE_VERSION）")

	# 磁盘上的原始 JSON 里也必须有（防止「读的时候现编一个 1」）
	var raw: String = FileAccess.get_file_as_string(SAVE_PATH_PREFIX + "slot%d.json" % _slot())
	var parsed = JSON.parse_string(raw)
	var raw_version := -1
	if typeof(parsed) == TYPE_DICTIONARY:
		raw_version = int((parsed as Dictionary).get("version", -1))
	_check_eq(raw_version, 1, "[2] 磁盘文件里的 version 也是 1（不是读的时候现编的）")


# ---------------------------------------------------------------- [3] 缺字段被拒

func _test_reject_bad() -> void:
	print("[3] 缺字段被拒（返回空 / false，不崩）")
	if not _need(_ss(), "save_game", "[3]"):
		return

	_cleanup()
	var empty_state: Dictionary = {}
	var ok_empty: bool = bool(_ss_call("save_game", [empty_state, _slot()]))
	_check(not ok_empty, "[3] 空字典存档被拒（save_game 返回 false）")

	# 缺关键字段（turn）
	var partial := _state()
	partial.erase("turn")
	_ss_call("save_game", [partial, _slot()])
	var back: Dictionary = _ss_call("load_game", [_slot()])
	_check(back.is_empty(), "[3] 缺 turn 的档读回空字典（不崩、不当成合法档）")

	# 槽位不存在
	var nope: Dictionary = _ss_call("load_game", [9999])
	_check(nope.is_empty(), "[3] 不存在的槽位读回空字典（不崩）")


# ---------------------------------------------------------------- [4] 落盘位置

func _test_path_is_user() -> void:
	print("[4] 落盘在 user://，不是 res://")
	if not _need(_ss(), "save_game", "[4]"):
		return

	_cleanup()
	_ss_call("save_game", [_state(), _slot()])
	var p := SAVE_PATH_PREFIX + "slot%d.json" % _slot()
	_check(FileAccess.file_exists(p), "[4] 文件真的落在 %s" % p)
	_check(p.begins_with("user://"), "[4] 路径以 user:// 开头（导出后 res:// 只读，写 res:// 会在玩家机器上失败）")

	# 打印真实绝对路径，人工看一眼（不算断言，只是留证据）
	print("      实际绝对路径：%s" % ProjectSettings.globalize_path(p))

	var globalized := ProjectSettings.globalize_path(p)
	_check(not globalized.is_empty() and not globalized.begins_with("res://"),
		"[4] globalize_path() 得到的是真实磁盘路径（%s）" % globalized)


# ---------------------------------------------------------------- [5] has_save

func _test_has_save() -> void:
	print("[5] has_save 与真实文件一致")
	if not _need(_ss(), "has_save", "[5]"):
		return

	_cleanup()
	_check(not bool(_ss_call("has_save", [_slot()])), "[5] 没存过时 has_save() 为 false")

	_ss_call("save_game", [_state(), _slot()])
	_check(bool(_ss_call("has_save", [_slot()])), "[5] 存过之后 has_save() 为 true")

	_cleanup()
	_check(not bool(_ss_call("has_save", [_slot()])), "[5] 删掉文件后 has_save() 回到 false（不是缓存了一个 true）")
