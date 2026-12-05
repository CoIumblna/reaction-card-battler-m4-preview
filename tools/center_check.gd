extends SceneTree
## 居中排布自检：验证「单位不按卡槽、整体居中、两侧同兵数位置一致、总部也居中」。
##
## 规则来自用户要求：
##   「阵线只有一个单位时默认居中……总的来说就是所有单位居中显示，不要按照卡槽位置来显示。」
##   「敌人的单位并没有遵循居中的原则。」
##   「总部也要居中。」← 最新一条：HQ 不再钉死在最左，而是作为支援线整排的第 0 张一起居中。

var checks: int = 0
var fails: int = 0
const EXPECTED_CHECKS := 17


func _initialize() -> void:
	print("========== 战线居中排布自检 ==========")
	var lay = load("res://src/ui/board_layout.gd").new()
	if lay == null:
		print("FAIL")
		quit(1)
		return

	var g: Rect2 = lay.call("grid_rect")
	var lane_w: float = g.size.x

	# [1] 前线 1 个单位：落在整条线的正中
	var r1: Array = lay.call("centered_rects", "front", 1)
	_ok(r1.size() == 1, "[1] 前线 1 个单位返回 1 个矩形")
	var c1: float = (r1[0] as Rect2).position.x + (r1[0] as Rect2).size.x * 0.5
	_ok(absf(c1 - lane_w * 0.5) < 1.0,
		"[1] 唯一的单位在整条线正中（实际 %.1f vs 期望 %.1f）" % [c1, lane_w * 0.5])

	# [2] 前线 3 个单位：关于整条线中线对称
	var r3: Array = lay.call("centered_rects", "front", 3)
	_ok(r3.size() == 3, "[2] 前线 3 个单位返回 3 个矩形")
	var a: Rect2 = r3[0]
	var b: Rect2 = r3[1]
	var c: Rect2 = r3[2]
	var left_gap: float = a.position.x
	var right_gap: float = lane_w - (c.position.x + c.size.x)
	_ok(absf(left_gap - right_gap) < 1.0,
		"[2] 整体左右对称（左 %.1f / 右 %.1f）" % [left_gap, right_gap])
	var bmid: float = b.position.x + b.size.x * 0.5
	_ok(absf(bmid - lane_w * 0.5) < 1.0, "[2] 中间那个落在整条线正中")

	# [3] 两侧同兵数必须得到**完全相同**的矩形（用户报的「敌人不居中」）
	var rp: Array = lay.call("centered_rects", "player_support", 3)
	var re: Array = lay.call("centered_rects", "enemy_support", 3)
	var same := rp.size() == re.size()
	if same:
		for i in range(rp.size()):
			if absf((rp[i] as Rect2).position.x - (re[i] as Rect2).position.x) > 0.01:
				same = false
	_ok(same, "[3] 我方支援线与敌方支援线同兵数时位置完全一致")

	# [4] 总部参与居中：0 个单位时 HQ 自己就落在整条线正中
	var hp0: Array = lay.call("row_rects", "player_support", 0)
	_ok(hp0.size() == 1, "[4] 支援线 0 个单位时整排只有 HQ 一张")
	var hc: Rect2 = lay.call("hq_rect", "player_support", 0)
	var hx: float = hc.position.x + hc.size.x * 0.5
	_ok(absf(hx - lane_w * 0.5) < 1.0,
		"[4] 总部自己也在整条线正中（实际 %.1f vs 期望 %.1f）" % [hx, lane_w * 0.5])

	# [5] 支援线 2 个单位：整排 3 张（HQ + 2）一起居中，HQ 是第 0 张
	var row2: Array = lay.call("row_rects", "player_support", 2)
	_ok(row2.size() == 3, "[5] 支援线 2 个单位 → 整排 3 张")
	var l0: Rect2 = row2[0]
	var l2: Rect2 = row2[2]
	_ok(absf(l0.position.x - (lane_w - (l2.position.x + l2.size.x))) < 1.0,
		"[5] HQ + 单位整排左右对称")
	_ok(absf((row2[1] as Rect2).position.x + (row2[1] as Rect2).size.x * 0.5 - lane_w * 0.5) < 1.0,
		"[5] 整排中间那张落在正中")
	# HQ 就是第 0 张
	var hr: Rect2 = lay.call("hq_rect", "player_support", 2)
	_ok(absf(hr.position.x - l0.position.x) < 0.01, "[5] hq_rect 就是整排的第 0 张")

	# [6] 支援线 5 个单位 → 整排 6 张，不重叠不溢出
	var row5: Array = lay.call("row_rects", "player_support", 5)
	_ok(row5.size() == 6, "[6] 支援线 5 个单位 → 整排 6 张")
	var overlaps := 0
	for i in range(row5.size() - 1):
		var x1: Rect2 = row5[i]
		var x2: Rect2 = row5[i + 1]
		if x1.position.x + x1.size.x > x2.position.x + 0.01:
			overlaps += 1
	_ok(overlaps == 0, "[6] 整排不重叠（重叠 %d 处）" % overlaps)
	var last: Rect2 = row5[row5.size() - 1]
	_ok(last.position.x + last.size.x <= lane_w + 1.0, "[6] 不超出右边界")

	# [7] 前线 5 个：不重叠、不溢出
	var f5: Array = lay.call("centered_rects", "front", 5)
	var fover := 0
	for i in range(f5.size() - 1):
		var y1: Rect2 = f5[i]
		var y2: Rect2 = f5[i + 1]
		if y1.position.x + y1.size.x > y2.position.x + 0.01:
			fover += 1
	_ok(fover == 0 and (f5[4] as Rect2).position.x + (f5[4] as Rect2).size.x <= lane_w + 1.0,
		"[7] 前线 5 个不重叠不溢出")

	# [8] 0 个单位：空数组
	_ok((lay.call("centered_rects", "front", 0) as Array).is_empty(), "[8] 0 个单位返回空数组")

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
