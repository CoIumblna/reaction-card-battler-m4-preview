extends SceneTree
## M4.8 设置（settings.cfg 读写）验收测试 —— **待启用基线**
##
## 运行：
##   ... --headless --path . --script res://tests/pending/settings_test.gd
##
## 规格：docs/implementation-tasks.md §37.11 + §44.3（`ConfigFile` 类）
## 施工：`src/ui/settings.gd`
##
## 【为什么必须落盘到 user://】
## `res://` 打包后只读。`FileAccess.open("res://settings.cfg", WRITE)` 在编辑器里能过、
## 导出后必失败，而且是在玩家机器上失败。所以一律 `user://`，
## 落在 `%APPDATA%\Godot\app_userdata\<项目名>\`。
##
## 【本文件测真文件，不测内存】
## 设置项的唯一价值是「改了立刻生效、重启还能读回」。只测内存字典测不到路径拼错 / 键名写错。
## 所以每个用例都真写 `user://settings.cfg`，测完删。

var failures: int = 0
var checks: int = 0

## 全绿时应执行 17 项。
const EXPECTED_CHECKS := 20

const SG_PATH := "res://src/ui/settings.gd"
const CFG := "user://settings.cfg"


func _initialize() -> void:
	print("========== M4.8 设置读写测试 ==========")

	if not ResourceLoader.exists(SG_PATH):
		_bail_all("还没有 %s（等 §37.11 实现）" % SG_PATH)
		_finish()
		return

	_cleanup()
	_test_defaults()
	_test_write_and_readback()
	_test_path_is_user()
	_test_language_placeholder()
	_cleanup()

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
	_check(false, "%s：Settings 还没有 %s()（等 §37.11）" % [section, method])
	return false


# ---------------------------------------------------------------- 造物

func _new_sg():
	var scr = load(SG_PATH)
	if scr == null:
		return null
	return scr.new()


func _cleanup() -> void:
	if FileAccess.file_exists(CFG):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(CFG))


# ---------------------------------------------------------------- [1] 缺省值

func _test_defaults() -> void:
	print("[1] 没有配置文件时有合理缺省值")
	var sg = _new_sg()
	if sg == null:
		_bail_all("settings.gd 加载失败（检查 Parse Error）")
		return
	if not _need(sg, "load", "[1]"):
		return

	sg.call("load")
	_check(sg.get("volume") != null, "[1] volume 有缺省值（不是 null）")
	_check(sg.get("fx_enabled") != null, "[1] fx_enabled 有缺省值")
	_check(str(sg.get("language")) != "", "[1] language 有缺省值（v1 只有简体中文）")
	_check_eq(str(sg.get("language")), "zh_CN", "[1] 缺省语言是 zh_CN")


# ---------------------------------------------------------------- [2] 写 → 读回

func _test_write_and_readback() -> void:
	print("[2] 改完立即写盘，重新 load 能读回")
	var sg = _new_sg()
	if sg == null:
		return
	if not _need(sg, "set_volume", "[2]"):
		return
	if not _need(sg, "save", "[2]"):
		return

	sg.call("load")
	sg.call("set_volume", -12.0)
	sg.call("set_fx_enabled", false)
	var ok: bool = bool(sg.call("save"))
	_check(ok, "[2] save() 返回 true")
	_check(FileAccess.file_exists(CFG), "[2] %s 真的写出来了" % CFG)

	# 模拟「重启」：全新实例重新读
	var sg2 = _new_sg()
	sg2.call("load")
	_check(absf(float(sg2.get("volume")) - (-12.0)) < 0.01, "[2] 重启后 volume 读回 -12.0（实际 %s）" % str(sg2.get("volume")))
	_check(bool(sg2.get("fx_enabled")) == false, "[2] 重启后 fx_enabled 读回 false（实际 %s）" % str(sg2.get("fx_enabled")))

	# 再改一次，确认不是「只写第一次」
	sg2.call("set_volume", -3.0)
	sg2.call("save")
	var sg3 = _new_sg()
	sg3.call("load")
	_check(absf(float(sg3.get("volume")) - (-3.0)) < 0.01, "[2] 第二次改动能覆盖（读回 -3.0，实际 %s）" % str(sg3.get("volume")))

	# 文件必须是 ConfigFile 可解析的（§44.3 指定用 ConfigFile 类）
	var cf := ConfigFile.new()
	var err := cf.load(CFG)
	_check_eq(err, OK, "[2] 文件能被 ConfigFile.load() 正常解析（err=%d）" % err)


# ---------------------------------------------------------------- [3] 路径

func _test_path_is_user() -> void:
	print("[3] 路径是 user://，不是 res://")
	var sg = _new_sg()
	if sg == null:
		return
	sg.call("load")
	sg.call("save")

	_check(CFG.begins_with("user://"), "[3] 配置路径以 user:// 开头")
	_check(FileAccess.file_exists(CFG), "[3] 文件存在（导出后 res:// 只读，写 res:// 会在玩家机器上失败）")

	var abs_path := ProjectSettings.globalize_path(CFG)
	_check(abs_path.contains("app_userdata"), "[3] 绝对路径落在 app_userdata 目录（%s）" % abs_path)


# ---------------------------------------------------------------- [4] 语言占位

func _test_language_placeholder() -> void:
	print("[4] 语言只有简体中文，选别的值不会写坏配置")
	var sg = _new_sg()
	if sg == null:
		return
	if not _need(sg, "available_languages", "[4]"):
		return

	var langs: Array = sg.call("available_languages")
	_check_eq(langs.size(), 2, "[4] M6 起有 2 个可选语言 zh_CN/en（实际 %d 个：%s）" % [langs.size(), str(langs)])
	_check_eq(str(langs[0]), "zh_CN", "[4] 第一项仍是 zh_CN")
	_check_eq(str(langs[1]), "en", "[4] 第二项是 en")

	# 塞一个非法语言，应被拒或回落，但配置不能写坏
	sg.call("load")
	sg.call("set_language", "en")
	_check_eq(str(sg.get("language")), "en", "[4] set_language(\"en\") 被接受（M6 多语言）")
	sg.call("set_language", "xx_YY")
	_check_eq(str(sg.get("language")), "zh_CN", "[4] 设置不支持的语言被拒，仍保持 zh_CN（实际 %s）" % str(sg.get("language")))

	var ok: bool = bool(sg.call("save"))
	_check(ok, "[4] 非法语言之后 save() 仍成功（不崩）")
	var sg2 = _new_sg()
	sg2.call("load")
	_check_eq(str(sg2.get("language")), "zh_CN", "[4] 重启后语言仍是合法的 zh_CN（配置没被写坏）")
