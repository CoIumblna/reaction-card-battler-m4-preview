extends SceneTree
## 居中排布自检：验证「单位不按卡槽、整体居中、两侧同兵数位置一致」。
##
## 规则来自用户要求：
##   「阵线只有一个单位时默认居中，有单位加入或者移动的时候可能会到该单位的左侧或者右侧，
##    然后二者居中显示。总的来说就是所有单位居中显示，不要按照卡槽位置来显示。」
##   「敌人的单位并没有遵循居中的原则。」← 这一条促成了本次重写：
##   旧版是「在 HQ 右边剩下的那块区域里居中」，HQ 白白吃掉左侧 162px，
##   于是我方支援线的兵看着偏右、敌方支援线因为没有 clamp 看着又不一样。
##   现在改成**在整条线上居中**，只有最左边那张会压到 HQ 时才整体右移让开。

var checks: int = 0
var fails: int = 0
const EXPECTED_CHECKS := 13


func _initialize() -> void:
	print("========== 战线居中排布自检 ==========")
	var lay = load("res://src/ui/board_layout.gd").new()
	if lay == null:
		print("FAIL")
		quit(1)
		return

	var g: Rect2 = lay.call("grid_rect")
	var lane_w: float = g.size.x
	var hq_w: float = float(lay.call("hq_reserve", "player_support"))

	# [1] 1 个单位：落在整条线的正中（不是「HQ 右边那块」的正中）
	var r1: Array = lay.call("centered_rects", "player_support", 1)
	_ok(r1.size() == 1, "[1] 1 个单位返回 1 个矩形")
	var c1: float = (r1[0] as Rect2).position.x + (r1[0] as Rect2).size.x * 0.5
	_ok(absf(c1 - lane_w * 0.5) < 1.0,
		"[1] 唯一的单位在整条线正中（实际 %.1f vs 期望 %.1f）" % [c1, lane_w * 0.5])

	# [2] 3 个单位：关于整条线中线对称
	var r3: Array = lay.call("centered_rects", "player_support", 3)
	_ok(r3.size() == 3, "[2] 3 个单位返回 3 个矩形")
	var a: Rect2 = r3[0]
	var b: Rect2 = r3[1]
	var c: Rect2 = r3[2]
	var left_gap: float = a.position.x
	var right_gap: float = lane_w - (c.position.x + c.size.x)
	_ok(absf(left_gap - right_gap) < 1.0,
		"[2] 整体左右对称（左 %.1f / 右 %.1f）" % [left_gap, right_gap])
	var bmid: float = b.position.x + b.size.x * 0.5
	_ok(absf(bmid - lane_w * 0.5) < 1.0, "[2] 中间那个落在整条线正中")
	_ok(a.size.x > 0.0 and absf(a.size.x - b.size.x) < 0.01, "[2] 同线单位牌等宽")

	# [3] 两侧同兵数必须得到**完全相同**的矩形（用户报的「敌人不居中」）
	var rp: Array = lay.call("centered_rects", "player_support", 3)
	var re: Array = lay.call("centered_rects", "enemy_support", 3)
	var same := rp.size() == re.size()
	if same:
		for i in range(rp.size()):
			if absf((rp[i] as Rect2).position.x - (re[i] as Rect2).position.x) > 0.01:
				same = false
	_ok(same, "[3] 我方支援线与敌方支援线同兵数时位置完全一致")

	# [4] 支援线的单位不能压在 HQ 上
	var overlap_hq := false
	for i in range(r3.size()):
		if (r3[i] as Rect2).position.x < hq_w - 0.01:
			overlap_hq = true
	_ok(not overlap_hq, "[4] 支援线的单位牌不压 HQ（HQ 保留 %.0fpx）" % hq_w)

	# [5] 5 个单位：不重叠、不溢出
	var r5: Array = lay.call("centered_rects", "front", 5)
	_ok(r5.size() == 5, "[5] 5 个单位返回 5 个矩形")
	var overlaps := 0
	for i in range(4):
		var x1: Rect2 = r5[i]
		var x2: Rect2 = r5[i + 1]
		if x1.position.x + x1.size.x > x2.position.x + 0.01:
			overlaps += 1
	_ok(overlaps == 0, "[5] 相邻单位牌不重叠（重叠 %d 处）" % overlaps)
	var last: Rect2 = r5[4]
	_ok(last.position.x + last.size.x <= lane_w + 1.0, "[5] 不超出右边界")

	# [6] 支援线塞满 5 个：绝不溢出，也绝不压 HQ
	var r5s: Array = lay.call("centered_rects", "player_support", 5)
	var ok5s := r5s.size() == 5
	if ok5s:
		var l0: Rect2 = r5s[0]
		var l4: Rect2 = r5s[4]
		ok5s = l0.position.x >= hq_w - 0.01 and (l4.position.x + l4.size.x) <= lane_w + 1.0
	_ok(ok5s, "[6] 支援线 5 个单位仍不压 HQ、不溢出（会自动缩窄）")

	# [7] 0 个单位：空数组
	_ok((lay.call("centered_rects", "front", 0) as Array).is_empty(), "[7] 0 个单位返回空数组")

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
