extends SceneTree
## 居中排布自检：验证「1 个单位居中、3 个单位对称铺开、两个都一样宽」。
## 规则来自用户要求：单位不按卡槽显示，一队人整体居中，相邻在图上也相邻。

var checks: int = 0
var fails: int = 0
const EXPECTED_CHECKS := 10


func _initialize() -> void:
	print("========== 战线居中排布自检 ==========")
	var lay = load("res://src/ui/board_layout.gd").new()
	if lay == null:
		print("FAIL")
		quit(1)
		return

	var g: Rect2 = lay.call("grid_rect")
	var hq_w: float = float(lay.call("hq_reserve", "player_support"))

	# [1] 1 个单位：中心与「HQ 右边剩余区域的中心」重合
	var r1: Array = lay.call("centered_rects", "player_support", 1)
	_ok(r1.size() == 1, "[1] 1 个单位返回 1 个矩形")
	var c1: float = (r1[0] as Rect2).position.x + (r1[0] as Rect2).size.x * 0.5
	var want1: float = hq_w + (g.size.x - hq_w) * 0.5
	_ok(absf(c1 - want1) < 1.0, "[1] 唯一的单位居中（实际 %.1f vs 期望 %.1f）" % [c1, want1])

	# [2] 3 个单位：左右对称、中间那个在正中
	var r3: Array = lay.call("centered_rects", "player_support", 3)
	_ok(r3.size() == 3, "[2] 3 个单位返回 3 个矩形")
	var a: Rect2 = r3[0]
	var b: Rect2 = r3[1]
	var c: Rect2 = r3[2]
	var left_gap: float = a.position.x - hq_w
	var right_gap: float = g.size.x - (c.position.x + c.size.x)
	_ok(absf(left_gap - right_gap) < 1.0, "[2] 整体左右对称（左 %.1f / 右 %.1f）" % [left_gap, right_gap])
	var bmid: float = b.position.x + b.size.x * 0.5
	_ok(absf(bmid - (hq_w + (g.size.x - hq_w) * 0.5)) < 1.0, "[2] 中间那个落在区域正中")
	_ok(a.size.x > 0.0 and absf(a.size.x - b.size.x) < 0.01, "[2] 同线单位牌等宽")

	# [3] 5 个单位：等距、不重叠、不溢出
	var r5: Array = lay.call("centered_rects", "front", 5)
	_ok(r5.size() == 5, "[3] 5 个单位返回 5 个矩形")
	var overlaps := 0
	for i in range(4):
		var x1: Rect2 = r5[i]
		var x2: Rect2 = r5[i + 1]
		if x1.position.x + x1.size.x > x2.position.x + 0.01:
			overlaps += 1
	_ok(overlaps == 0, "[3] 相邻单位牌不重叠（重叠 %d 处）" % overlaps)
	var last: Rect2 = r5[4]
	_ok(last.position.x + last.size.x <= g.size.x + 1.0, "[3] 不超出棋盘右边界")

	# [4] 0 个单位：空数组（那条线什么都不画）
	_ok((lay.call("centered_rects", "front", 0) as Array).is_empty(), "[4] 0 个单位返回空数组")

	print("---------------------------------------")
	print("共 %d 项检查，失败 %d 项" % [checks, fails])
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, EXPECTED_CHECKS])
	if checks != EXPECTED_CHECKS:
		fails += 1
	print("PASS" if fails == 0 else "FAIL")
	quit(0 if fails == 0 else 1)


func _ok(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  [ok]   %s" % msg)
	else:
		fails += 1
		printerr("  [FAIL] %s" % msg)
