extends SceneTree
## 蒙德「站位奖励」验收测试（2026-12-12）
##
## 运行：
##   ... --headless --path . --script res://tests/stance_test.gd
##
## 背景：`stat_of()` 里那段「alpine/pincer ≥1 全体 +1 攻」的注释写着「蒙德专属」，
## 代码却**没有任何国家判断**，而且把加成发给了场上每一个人 ——
## 于是任何国家只要场上有一个山地兵，全军每个单位白拿 +1 攻（≥3 个时 +2）。
## 这是 deck_01 在牌组矩阵打出 86%、蒙德 92% 的主因。
##
## 现在的口径（与 docs/七国流派设计.md §1「站位奖励」一致）：
##   - 只有 **蒙德** 的牌桌才结算这条
##   - 只有 **本人带 alpine 或 pincer** 的单位才吃加成
##   - ≥1 个同类 +1 攻；≥3 个同类 +2 攻

var failures: int = 0
var checks: int = 0
var table: ReactionTable

const EXPECTED_CHECKS := 5


func _initialize() -> void:
	print("========== 蒙德站位奖励测试 ==========")
	table = ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")

	_test_mondstadt_only_self()
	_test_other_nation_gets_nothing()
	_test_threshold_three()
	_test_plain_unit_unaffected()

	if checks != EXPECTED_CHECKS:
		printerr("  [FAIL] 覆盖不完整：本文件应执行 %d 项检查，实际 %d 项（有测试段被跳过 / 运行期脚本报错打断）" % [EXPECTED_CHECKS, checks])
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


# ---------------------------------------------------------------- 夹具

func _new_battle(nation: String) -> Battle:
	var b := Battle.new()
	var player := Unit.from_dict({ "id": "player", "name": "旅行者", "hp": 60 })
	var enemy := Unit.from_dict({ "id": "enemy", "name": "训练假人", "hp": 9999 })
	var enemies: Array[Unit] = [enemy]
	b.setup(player, enemies, [], table, 20261212)
	b.set_nation("player", nation)
	return b


## 摆一个带指定关键词的单位（keywords 直接写进 Unit）。
func _place(b: Battle, line: String, index: int, attack: int, keywords: Array) -> Unit:
	var u := Unit.from_dict({
		"id": "stance_%s_%d_%d" % [line, index, attack], "name": "测试单位",
		"hp": 10, "attack": attack, "owner": "player", "element": Element.NONE,
	})
	for k in keywords:
		if not u.keywords.has(str(k)):
			u.keywords.append(str(k))
	b.board.place(u, line, index)
	return u


func _check(condition: bool, message: String) -> void:
	checks += 1
	if condition:
		print("  [ok]   %s" % message)
	else:
		failures += 1
		printerr("  [FAIL] %s" % message)


func _check_eq(actual, expected, message: String) -> void:
	_check(actual == expected, "%s（期望 %s，实际 %s）" % [message, str(expected), str(actual)])


# ---------------------------------------------------------------- 用例

func _test_mondstadt_only_self() -> void:
	print("[1] 蒙德：山地兵自己 +1，普通兵不加")
	var b := _new_battle("mondstadt")
	var alpine := _place(b, "front", 0, 3, ["alpine"])
	var plain := _place(b, "front", 1, 3, [])
	# 3（原生）+ 2（山地在前线）+ 1（站位奖励，场上只有它 1 个山地兵）= 6
	_check_eq(b.stat_of(alpine, "attack"), 6, "山地兵吃到站位奖励（3+2 山地+1 站位 = 6）")
	_check_eq(b.stat_of(plain, "attack"), 3, "普通兵没有白拿站位奖励（3）")


func _test_other_nation_gets_nothing() -> void:
	print("[2] 非蒙德国家不结算站位奖励")
	var b := _new_battle("liyue")
	var alpine := _place(b, "front", 0, 3, ["alpine"])
	# 璃月没有 alpine 单位；这里造一个假山地兵，验证「国家门禁」而不是「卡池」。
	# 关键词本身（山地在前线 +2）仍然生效，但蒙德专属的站位奖励不该叠加。
	_check_eq(b.stat_of(alpine, "attack"), 5,
		"璃月的山地兵只有关键词本身的 +2（3 → 5），没有额外的站位奖励")


func _test_threshold_three() -> void:
	print("[3] 蒙德：同类 ≥3 个时升到 +2")
	var b := _new_battle("mondstadt")
	var a1 := _place(b, "front", 0, 2, ["alpine"])
	_place(b, "front", 1, 2, ["alpine"])
	_place(b, "front", 2, 2, ["alpine"])
	# 3 个 alpine：关键词 +2（在山地/前线）×1 + 站位奖励 +2
	_check_eq(b.stat_of(a1, "attack"), 6,
		"3 个山地兵 → 每人 2 + 2（关键词）+ 2（站位）= 6")


func _test_plain_unit_unaffected() -> void:
	print("[4] 蒙德：场上有 3 个山地兵时，普通兵依然不加")
	var b := _new_battle("mondstadt")
	_place(b, "front", 0, 2, ["alpine"])
	_place(b, "front", 1, 2, ["alpine"])
	_place(b, "front", 2, 2, ["alpine"])
	var plain := _place(b, "front", 3, 2, [])
	_check_eq(b.stat_of(plain, "attack"), 2,
		"普通兵不吃别人攒出来的站位奖励（2）")
