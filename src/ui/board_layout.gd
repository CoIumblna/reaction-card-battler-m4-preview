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
