extends RefCounted
## 棋盘的纯几何层：只算矩形，不碰任何节点。
##
## 规格：docs/implementation-tasks.md §44.1.1（BoardLayout）
##
## 【为什么不直接 extends Control】
## ui_board_view_test 要 new() 一个实例逐格比对坐标，如果它是 Control，测试里每格
## 都得先 add_child 进场景树才有 size；纯 RefCounted 让「布局」和「渲染」彻底分开，
## 改视觉不会动到布局判据。

const BattleViewScript := preload("res://src/core/battle_view.gd")

## 场上单位牌的尺寸。KARDS 的战场牌是**纵向**的（宽:高 ≈ 2:3），
## 参考图实测约 0.65 —— 之前这里是 150x110 的横牌，所以整张桌面显得又扁又挤。
## 现在 112x170（0.66），三条线 534px 高，正好铺满顶栏与手牌之间的桌面。
const SLOT_W := 112.0
## 【阵线间距】用户要求「阵线之间的间距可以拉宽一些」。
## 棋盘总高被「顶栏下沿 58 → 手牌上沿 538」锁死在 480px，所以只能从卡高里让出空间：
##   旧：3*152 + 2*12 = 480（阵线之间只有 12px，视觉上三条带子糊成一块）
##   新：3*144 + 2*24 = 480（间隙翻倍到 24px，卡略矮 8px，宽高比仍在 2:2.57，不显扁）
const SLOT_H := 144.0
const GAP := 24.0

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

## 支援线（有总部的那两条）。
func is_support(line: String) -> bool:
	return line == "player_support" or line == "enemy_support"


## HQ 现在**参与居中**：它和单位一起构成一条紧凑的行，整行居中。
## （用户：「总部也要居中」。KARDS 里总部就是支援阵线上的一张牌，
##   单位会排在它左右，整排一起居中，而不是被钉死在最左。）
func hq_reserve(_line: String) -> float:
	return 0.0


## n 张牌在一行里紧凑等距、整体居中的矩形（相对棋盘原点，从左到右）。
## 放不下时等比缩窄，绝不横向溢出。
func _compact_rects(line: String, total: int) -> Array:
	var out: Array = []
	if total <= 0:
		return out
	var g := grid_rect()
	var area_w := maxf(1.0, g.size.x)
	var unit_w := SLOT_W
	var gap := GAP
	if total > 1:
		var need := float(total) * SLOT_W + float(total - 1) * GAP
		if need > area_w:
			gap = maxf(4.0, GAP * (area_w / need))
			unit_w = maxf(56.0, (area_w - float(total - 1) * gap) / float(total))
	var tw := float(total) * unit_w + float(total - 1) * gap
	var x0 := maxf(0.0, (area_w - tw) * 0.5)
	if x0 + tw > area_w:
		x0 = maxf(0.0, area_w - tw)
	var y := float(LINE_ORDER.find(line)) * (SLOT_H + GAP)
	for i in range(total):
		out.append(Rect2(
			Vector2(x0 + float(i) * (unit_w + gap), y),
			Vector2(unit_w, SLOT_H)))
	return out


## 一条线整排（支援线 = HQ + 单位，前线 = 只有单位）居中后的矩形列表。
## 支援线**第 0 张恒为 HQ**，其后依次是单位。
func row_rects(line: String, unit_count: int) -> Array:
	var total := unit_count + (1 if is_support(line) else 0)
	return _compact_rects(line, total)


## 只算单位（不含 HQ）的居中矩形 —— 保留给「只想知道单位在哪」的场景。
func centered_rects(line: String, count: int) -> Array:
	return _compact_rects(line, count)


## 从快照的 order 表取该线显示顺序（core 维护，入列追加、阵亡移除）。
## 【为什么不用 seats】死亡会在座位里留洞，新兵填第一个洞 → 老兵被挤到右边，
## 用户看到的就是「回合开始时同线单位顺序被交换」。
func order_of(sheet: Dictionary, line: String) -> Array:
	var v := BattleViewScript.of(sheet)
	var od: Dictionary = v.order()
	var lst = od.get(line, [])
	if lst is Array:
		return lst
	return ordered_units(v.lines(), line)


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


## HQ 的矩形：它是整排的第 0 张，所以位置随整排一起居中。
## 必须传入这条线上的单位数（HQ 的 x 会随整排宽度变化而移动）。
func hq_rect(line: String, unit_count: int = 0) -> Rect2:
	var rects := row_rects(line, unit_count)
	if rects.is_empty():
		return Rect2()
	return rects[0]
