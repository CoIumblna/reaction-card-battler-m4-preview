extends RefCounted
## 棋盘的纯几何层：只算矩形，不碰任何节点。
##
## 规格：docs/implementation-tasks.md §44.1.1（BoardLayout）
##
## 【为什么不直接 extends Control】
## ui_board_view_test 要 new() 一个实例逐格比对坐标，如果它是 Control，测试里每格
## 都得先 add_child 进场景树才有 size；纯 RefCounted 让「布局」和「渲染」彻底分开，
## 改视觉不会动到布局判据。

const SLOT_W := 150.0
const SLOT_H := 110.0
const GAP := 12.0

## 与 Board.LINES 同序（敌方支援线在上，我方支援线在下）。
const LINE_ORDER := ["enemy_support", "front", "player_support"]

const MARK_MOVED := "moved"
const MARK_ATTACKED := "attacked"


func line_order() -> Array:
	return LINE_ORDER.duplicate()


## 单格矩形。line 未知时返回空矩形（调用方据此判非法，不抛错）。
func cell_rect(line: String, index: int) -> Rect2:
	var row := LINE_ORDER.find(line)
	if row == -1 or index < 0 or index >= 5:
		return Rect2()
	return Rect2(
		Vector2(index * (SLOT_W + GAP), row * (SLOT_H + GAP)),
		Vector2(SLOT_W, SLOT_H))


## 15 个格子，顺序 = 线序 × 格序。
func all_cells() -> Array:
	var out: Array = []
	for line in LINE_ORDER:
		for i in range(5):
			out.append({
				"line": line,
				"index": i,
				"rect": cell_rect(line, i),
			})
	return out


## 只有两条支援线的 0 号格是总部格；前线 5 格都是普通单位格。
func is_hq_cell(line: String, index: int) -> bool:
	if line != "player_support" and line != "enemy_support":
		return false
	return index == 0


## 棋盘包围盒。
func grid_rect() -> Rect2:
	var w := 5.0 * SLOT_W + 4.0 * GAP
	var h := 3.0 * SLOT_H + 2.0 * GAP
	return Rect2(Vector2.ZERO, Vector2(w, h))


## 单位的行动状态标记，供棋盘画「已移动 / 已攻击」的小角标。
## 两个都发生过就必须两个都返回，不能只显示一个。
func action_marks(unit: Unit) -> Array:
	var out: Array = []
	if unit == null:
		return out
	if unit.has_moved:
		out.append(MARK_MOVED)
	if int(unit.has_attacked) != 0:
		out.append(MARK_ATTACKED)
	return out


## 棋盘坐标系 -> 画布坐标的偏移，方便视图把 grid_rect 居中摆放。
func centered_offset(area: Vector2) -> Vector2:
	var g := grid_rect().size
	return Vector2(maxf(0.0, (area.x - g.x) * 0.5), maxf(0.0, (area.y - g.y) * 0.5))


# ================================================================ 居中排布（KARDS 式）
#
# KARDS 的战线不是「按格子放」，而是「有多少单位就紧凑摆成一排并居中」：
# 只有 1 个单位就摆正中间，两个就左右各一个，三个就中间 + 两边。
# 所以**视觉位置与座位下标无关**，只与该线上单位的相对顺序有关。
#
# 这里只提供几何：给定「这条线上有几个单位」，算出 n 个矩形。
# 一个单位都不放的时候返回空数组（那条线就只剩一条淡底带）。
#
# 【为什么保留 cell_rect】
# tests/ui_board_view_test.gd 锁定了 15 格的逻辑坐标（那是「座位」的地图，
# 拖拽落点判定要用），居中是**另一套**只给渲染用的坐标，两套并存互不影响。

## 支援线 HQ 固定占掉的宽度（HQ 不参与居中，它像 KARDS 的总部一样钉在一侧）。
func hq_reserve(line: String) -> float:
	if line == "player_support" or line == "enemy_support":
		return SLOT_W + GAP
	return 0.0


## n 个单位在一条线上的紧凑矩形（相对棋盘原点，从左到右）。
## 单位太多、一行放不下时会等比缩窄，绝不横向溢出。
func centered_rects(line: String, count: int) -> Array:
	# 【为什么按整条线居中，而不是「HQ 右边剩下的那块」居中】
	# 按剩余区域居中时，支援线的 HQ 会凭空吃掉左侧 162px，两侧同样的兵数
	# 看起来却都往右偏 —— 用户报的「敌人单位不居中」就是这个。
	# 正确做法：先在**整条线**上居中，只有当最左边那张会压到 HQ 时，才整体右移让开。
	var out: Array = []
	if count <= 0:
		return out
	var g := grid_rect()
	var hq_w := hq_reserve(line)
	var area_w := maxf(1.0, g.size.x)
	var unit_w := SLOT_W
	var gap := GAP
	if count > 1:
		var need := float(count) * SLOT_W + float(count - 1) * GAP
		if need > area_w - hq_w:
			# 放不下（连 HQ 的位置都让不出来）→ 等比缩窄，绝不横向溢出
			var room := maxf(1.0, area_w - hq_w)
			gap = maxf(4.0, GAP * (room / need))
			unit_w = maxf(56.0, (room - float(count - 1) * gap) / float(count))
	var total := float(count) * unit_w + float(count - 1) * gap
	var x0 := maxf(0.0, (area_w - total) * 0.5)
	# 压到 HQ 就整体右移；右移后还溢出就把 x0 夹回能放下的范围
	if x0 < hq_w:
		x0 = hq_w
	if x0 + total > area_w:
		x0 = maxf(0.0, area_w - total)
	var row := LINE_ORDER.find(line)
	var y := float(row) * (SLOT_H + GAP)
	for i in range(count):
		out.append(Rect2(
			Vector2(x0 + float(i) * (unit_w + gap), y),
			Vector2(unit_w, SLOT_H)))
	return out


## 某条线上的单位列（按座位升序，**不含 HQ**）—— 渲染顺序的唯一依据。
func ordered_units(sheet_lines: Dictionary, line: String) -> Array:
	var arr = sheet_lines.get(line, [])
	if typeof(arr) != TYPE_ARRAY:
		return []
	var out: Array = []
	for i in range(arr.size()):
		var u = arr[i]
		if not (u is Unit) or u.is_hq:
			continue
		out.append(u)
	return out


## 逻辑座位矩形（HQ 用）：支援线的 HQ 固定钉在最左。
func hq_rect(line: String) -> Rect2:
	var row := LINE_ORDER.find(line)
	var y := float(row) * (SLOT_H + GAP)
	return Rect2(Vector2(0.0, y), Vector2(SLOT_W, SLOT_H))
