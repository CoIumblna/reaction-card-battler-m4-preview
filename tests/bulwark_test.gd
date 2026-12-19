extends SceneTree
## 璃月「重嶂」验收测试（2026-12-12）
##
## 运行：
##   ... --headless --path . --script res://tests/bulwark_test.gd
##
## 为什么写这个：`Unit.take_damage()` 里那条「挨打攒重嶂」的循环有两个静默 bug——
## 条件写 `bulwark < 1` 导致第 2 层永远不可能出现（卡面写「上限 2 层」是假的），
## 且 `while progress >= 4` 却 `progress -= 3`，白送 1 点进度。
## 同时把门槛从 4 调到 5（璃月纯机制矩阵 74%，七国最高）。
##
## 这里锁住四条口径：
##   1. 非璃月阵营的单位永远不攒重嶂（bulwark_enabled = false）
##   2. 璃月单位挨够 4 点真伤 → 1 层，且减伤 1 生效
##   3. 上限 1 层（设计定稿：2 层把璃月顶到 74%，已砍）
##   4. 护盾吸收的伤害不记账（护盾先吃，没进 hp 就不该算「受伤」）

var failures: int = 0
var checks: int = 0

const EXPECTED_CHECKS := 6


func _initialize() -> void:
	print("========== 璃月重嶂测试 ==========")

	_test_non_liyue_never_gains()
	_test_four_damage_gives_one_stack()
	_test_cap_is_one_stack()
	_test_shield_absorbed_not_counted()

	if checks != EXPECTED_CHECKS:
		printerr("  [FAIL] 覆盖不完整：应执行 %d 项，实际 %d 项" % [EXPECTED_CHECKS, checks])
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

## 造一个可控制「是否吃重嶂」的单位。绕开 Battle 直接测 Unit.take_damage，
## 因为重嶂结算全部发生在 Unit 里（battle 的 6 个伤害入口都会走到这里）。
func _unit(hp: int, bulwark_enabled: bool) -> Unit:
	var u := Unit.from_dict({
		"id": "bw_probe", "name": "测试单位", "hp": hp, "attack": 1,
		"owner": "player", "element": Element.NONE,
	})
	u.bulwark_enabled = bulwark_enabled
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

func _test_non_liyue_never_gains() -> void:
	print("[1] 非璃月阵营不攒重嶂")
	var u := _unit(30, false)
	for i in range(4):
		u.take_damage(5)
	_check_eq(u.bulwark, 0, "挨 20 点伤也没有任何重嶂层数")


func _test_four_damage_gives_one_stack() -> void:
	print("[2] 璃月：挨 4 点 → 1 层，之后减伤生效")
	var u := _unit(30, true)
	u.take_damage(4)
	_check_eq(u.bulwark, 1, "4 点真伤 → 1 层重嶂")
	# 1 层重嶂 = -1 伤，所以第 2 次 5 点只掉 4 血。30 - 4 - 4 = 22
	u.take_damage(5)
	_check_eq(u.hp, 22, "第 2 次 5 点被重嶂削掉 1 点（只掉 4 血）")


func _test_cap_is_one_stack() -> void:
	print("[3] 璃月：上限 1 层，攒再多也不涨")
	var u := _unit(300, true)
	# 逐次小额打，避免一次打穿。累计 40 点也只该停在 1 层。
	for i in range(8):
		u.take_damage(5)
	_check_eq(u.bulwark, 1, "累计 40 点仍只有 1 层（设计定稿的上限）")
	_check(u.bulwark_bonus() == 1, "减伤恒为 -1，不随进度叠加")


func _test_shield_absorbed_not_counted() -> void:
	print("[4] 护盾吸收的伤害不进重嶂进度")
	var u := _unit(30, true)
	u.shield = 20
	u.take_damage(5)
	_check_eq(u.bulwark_progress, 0, "被护盾吃掉 5 点，重嶂进度仍是 0")
