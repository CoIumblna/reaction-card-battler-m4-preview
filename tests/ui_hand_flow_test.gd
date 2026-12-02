extends SceneTree
## M4.2 手牌 UI（controller 层）验收测试 —— **待启用基线**
##
## 运行：
##   ... --headless --path . --script res://tests/pending/ui_hand_flow_test.gd
##
## 规格：docs/implementation-tasks.md §37.4 + §44.3（卡宽公式）+ §44.1.1（HandController 接口定稿）
## 施工：`src/ui/hand_controller.gd`（**必须 extends RefCounted，不能 extends Control**）
##
## 【为什么只测 controller】
## `extends SceneTree` 的脚本主循环不跑，`Control._ready()` 与布局完全不执行。
## 对 Control 写断言必然测不到东西（要么全空，要么 is_inside_tree() 假）。
## 所以卡宽/位置这些「算出来的数」必须由 controller 返回，view 只负责照画。
##
## 【CARD_W 定稿 200，不是文档旧写的 168】
## 实际 `src/ui/card_view.gd:29` 是 `const CARD_W := 200` / `CARD_H := 300`。
## §37.4 里写的 168/228 是早期值，已过时 —— 以代码为准，本文件按 200 断言。

var failures: int = 0
var checks: int = 0

## 全绿时应执行 21 项。
const EXPECTED_CHECKS := 22

const HC_PATH := "res://src/ui/hand_controller.gd"
const CARD_W := 200.0          # 与 card_view.gd:29 一致
const MIN_CARD_W := 96.0       # §44.3：9 张时每张 ≥96px（能看清费用角标）


func _initialize() -> void:
	print("========== M4.2 手牌 controller 测试 ==========")

	if not ResourceLoader.exists(HC_PATH):
		_bail_all("还没有 %s（等 §37.4 实现）" % HC_PATH)
		_finish()
		return

	var ctl = _new_ctl()
	if ctl == null:
		_bail_all("hand_controller.gd 加载失败（检查是否有 Parse Error）")
		_finish()
		return

	_test_layout_1_4_9(ctl)
	_test_no_overflow(ctl)
	_test_selection(ctl)
	_test_mulligan(ctl)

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


func _bail_all(reason: String) -> void:
	printerr("  [FAIL] %s ——本文件 %d 项全记失败" % [reason, EXPECTED_CHECKS])
	checks += EXPECTED_CHECKS
	failures += EXPECTED_CHECKS


func _need(obj: Object, method: String, section: String) -> bool:
	if obj != null and obj.has_method(method):
		return true
	_check(false, "%s：HandController 还没有 %s()（等 §37.4）" % [section, method])
	return false


# ---------------------------------------------------------------- 造物

func _new_ctl():
	var scr = load(HC_PATH)
	if scr == null:
		return null
	return scr.new()


func _card(i: int) -> Card:
	return Card.from_dict({
		"id": "c%d" % i, "name": "卡%d" % i, "type": "unit", "cost": (i % 4) + 1,
		"element": Element.NONE, "attack": 1, "defense": 1,
	})


## 假快照：sheet["hand"] 必须是 Array[Card]（§44.1.1：UI 要拿真 Card 去调 play_card）
func _snap(n: int) -> Dictionary:
	var hand: Array[Card] = []
	for i in range(n):
		hand.append(_card(i))
	return {
		"hand": hand,
		"lines": {},
		"player_hq_hp": 20, "enemy_hq_hp": 20,
		"energy": 3, "turn": 1, "opening_phase": false,
		"is_over": false, "outcome": "RUNNING", "log": [],
	}


func _layout(ctl, n: int) -> Dictionary:
	return ctl.call("layout", _snap(n))


# ---------------------------------------------------------------- [1] 1/4/9 张布局

func _test_layout_1_4_9(ctl) -> void:
	print("[1] 注入 1 / 4 / 9 张：卡宽与可见张数")
	if not _need(ctl, "layout", "[1]"):
		return

	var l1: Dictionary = _layout(ctl, 1)
	var l4: Dictionary = _layout(ctl, 4)
	var l9: Dictionary = _layout(ctl, 9)

	_check_eq(int(l1.get("visible", -1)), 1, "[1] 1 张时 visible == 1")
	_check_eq(int(l4.get("visible", -1)), 4, "[1] 4 张时 visible == 4")
	_check_eq(int(l9.get("visible", -1)), 9, "[1] 9 张时 visible == 9（Battle.MAX_HAND 全可见，不隐藏）")

	var w1: float = float(l1.get("card_w", 0.0))
	var w4: float = float(l4.get("card_w", 0.0))
	var w9: float = float(l9.get("card_w", 0.0))
	_check(absf(w1 - CARD_W) < 0.01, "[1] 1 张时卡宽 == CARD_W 200（实际 %.2f）" % w1)
	_check(absf(w4 - CARD_W) < 0.01, "[1] 4 张时卡宽 == CARD_W 200（放得下就不缩，实际 %.2f）" % w4)
	_check(w9 < CARD_W, "[1] 9 张时卡宽被压缩（%.2f < 200）" % w9)
	_check(w9 >= MIN_CARD_W, "[1] 9 张时卡宽 ≥ %d（实际 %.2f，再小就看不清费用角标）" % [int(MIN_CARD_W), w9])


# ---------------------------------------------------------------- [2] 不溢出 / 不重叠

func _test_no_overflow(ctl) -> void:
	print("[2] 9 张不重叠、不溢出屏（§44.3 卡宽公式）")
	if not _need(ctl, "layout", "[2]"):
		return

	var l9: Dictionary = _layout(ctl, 9)
	var w: float = float(l9.get("card_w", 0.0))
	var total: float = float(l9.get("total_w", 0.0))

	_check(total <= 1280.0 + 0.01, "[2] 9 张总宽 %.2f 不超过窗口 1280" % total)
	_check(total >= 9.0 * MIN_CARD_W, "[2] 9 张总宽 %.2f ≥ 9×96（没有为了塞进去而压到不可读）" % total)

	# 位置数组：首尾相接、不重叠
	var xs: Array = l9.get("positions", [])
	_check_eq(xs.size(), 9, "[2] positions 有 9 个（每张卡一个）")
	var overlap := 0
	var prev_right := -1.0
	for x in xs:
		var fx: float = float(x)
		if prev_right >= 0.0 and fx < prev_right - 0.01:
			overlap += 1
		prev_right = fx + w
	_check_eq(overlap, 0, "[2] 相邻卡不重叠（重叠 %d 处）" % overlap)

	# 居中：第一张的左边界 ≈ (1280 - total)/2
	var expect_x0: float = (1280.0 - total) / 2.0
	var got_x0: float = float(xs[0]) if xs.size() > 0 else -1.0
	_check(absf(got_x0 - expect_x0) < 0.5, "[2] 手牌横向居中（首卡 x 期望 %.2f，实际 %.2f）" % [expect_x0, got_x0])


# ---------------------------------------------------------------- [3] 选中切换

func _test_selection(ctl) -> void:
	print("[3] 选中切换：同一次点击两次 = 取消")
	if not _need(ctl, "click_card", "[3]"):
		return

	ctl.call("layout", _snap(4))
	var a: int = int(ctl.call("click_card", 2))
	_check_eq(a, 2, "[3] 点第 3 张（下标 2）→ 返回选中下标 2")

	var b: int = int(ctl.call("click_card", 2))
	_check_eq(b, -1, "[3] 再点同一张 → 返回 -1（取消选中）")

	var c: int = int(ctl.call("click_card", 0))
	_check_eq(c, 0, "[3] 换一张 → 选中切到 0")

	# 出牌/换牌成功后要能清空
	ctl.call("clear_selection")
	var state_after: int = int(ctl.get("selected"))
	_check_eq(state_after, -1, "[3] clear_selection() 之后 selected == -1")


# ---------------------------------------------------------------- [4] 起手换牌

func _test_mulligan(ctl) -> void:
	print("[4] opening_phase 时的换牌按钮与选中上限")
	if not _need(ctl, "is_mulligan_visible", "[4]"):
		return

	var normal := _snap(4)
	_check(not bool(ctl.call("is_mulligan_visible", normal)), "[4] opening_phase=false 时不显示换牌按钮")

	var opening := _snap(4)
	opening["opening_phase"] = true
	_check(bool(ctl.call("is_mulligan_visible", opening)), "[4] opening_phase=true 时显示换牌按钮")

	if not _need(ctl, "toggle_mulligan", "[4]"):
		return
	ctl.call("toggle_mulligan", 1)
	var picked1: Array = ctl.get("mulligan_picked")
	_check_eq(picked1.size(), 1, "[4] 选中 1 张后 mulligan_picked 有 1 个")
	ctl.call("toggle_mulligan", 1)
	var picked0: Array = ctl.get("mulligan_picked")
	_check_eq(picked0.size(), 0, "[4] 再点同一张 → 取消，mulligan_picked 清空")

	if not _need(ctl, "mulligan_payload", "[4]"):
		return
	ctl.call("toggle_mulligan", 0)
	ctl.call("toggle_mulligan", 2)
	var payload: Array = ctl.call("mulligan_payload", opening)
	_check_eq(payload.size(), 2, "[4] 选 2 张 → payload 是 2 个 Card 对象（直接喂给 battle.mulligan）")
	var is_card := payload.size() == 2 and payload[0] is Card and payload[1] is Card
	_check(is_card, "[4] payload 里是 Card 实例，不是下标数字（mulligan 的第二个参数要卡对象）")
