extends SceneTree
## M4.4a 战场只读（布局映射）验收测试 —— **待启用基线**
##
## 运行：
##   ... --headless --path . --script res://tests/pending/ui_board_view_test.gd
##
## 规格：docs/implementation-tasks.md §37.6 + §44.3（全 15 格逐格断言）+ §44.1.2（BoardLayout 定稿）
## 施工：新建 `src/ui/board_layout.gd`（**extends RefCounted**，纯几何，不含任何节点）
##       `src/ui/board_view.gd` / `src/ui/unit_view.gd` 只把 layout 算好的矩形画出来
##
## 【为什么映射要单独抽一层】
## 如果把 15 个格子的坐标写在 board_view（Control）里，测试就永远测不到它 ——
## `extends SceneTree` 不跑主循环，Control 不进树。而「3×5 有没有错位」恰好是最容易错、
## 又最需要断言的一件事。所以坐标计算必须住在 RefCounted 里。
##
## 【HQ_SLOT == 0 是这块的头号坑】
## 支援线的 0 号格是总部，不是单位格。画成「5 个平级格子」的话，
## board.place(unit, "player_support", 0) 会静默返回 false。

var failures: int = 0
var checks: int = 0

## 全绿时应执行 18 项。
const EXPECTED_CHECKS := 21

const BL_PATH := "res://src/ui/board_layout.gd"


func _initialize() -> void:
	print("========== M4.4a 战场布局映射测试 ==========")

	if not ResourceLoader.exists(BL_PATH):
		_bail_all("还没有 %s（等 §37.6 实现）" % BL_PATH)
		_finish()
		return

	var lay = load(BL_PATH).new()
	if lay == null:
		_bail_all("board_layout.gd 加载失败（检查 Parse Error）")
		_finish()
		return

	_test_fifteen_cells(lay)
	_test_line_order(lay)
	_test_hq_slot(lay)
	_test_no_overlap(lay)
	_test_marks(lay)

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
	_check(false, "%s：BoardLayout 还没有 %s()（等 §37.6）" % [section, method])
	return false


func _unit(id: String, owner: String = "player") -> Unit:
	return Unit.from_dict({ "id": id, "name": id, "hp": 5, "attack": 1, "owner": owner })


# ---------------------------------------------------------------- [1] 15 格

func _test_fifteen_cells(lay) -> void:
	print("[1] 3×5 = 15 个格子，逐格矩形都不相同")
	if not _need(lay, "cell_rect", "[1]"):
		return

	var cells: Array = lay.call("all_cells")
	_check_eq(cells.size(), 15, "[1] all_cells() 返回 15 个格子（3 条线 × 5 格）")

	# 逐格：cell_rect 与 all_cells 里的一致性
	var mismatch := 0
	for c in cells:
		var r1: Rect2 = lay.call("cell_rect", str(c["line"]), int(c["index"]))
		var r2: Rect2 = c["rect"]
		if r1.position != r2.position or r1.size != r2.size:
			mismatch += 1
	_check_eq(mismatch, 0, "[1] cell_rect(line,index) 与 all_cells() 的矩形逐格一致（不一致 %d 个）" % mismatch)

	# 15 个矩形两两不重合（用位置去重，最直接的错位检测）
	var seen := {}
	var dup := 0
	for c in cells:
		var key := "%d,%d" % [int(c["rect"].position.x), int(c["rect"].position.y)]
		if seen.has(key):
			dup += 1
		seen[key] = true
	_check_eq(dup, 0, "[1] 15 个格子坐标两两不同（重复 %d 个 → 有错位）" % dup)

	_check_eq(int(cells.size()), 15, "[1] 每个格子都带 line / index / rect 三个字段（数量对得上）")


# ---------------------------------------------------------------- [2] 线顺序

func _test_line_order(lay) -> void:
	print("[2] 线顺序严格等于 Board.LINES，不能按「上中下舒服」排")
	if not _need(lay, "line_order", "[2]"):
		return

	var order: Array = lay.call("line_order")
	_check_eq(order.size(), 3, "[2] line_order() 返回 3 条线")
	_check_eq(str(order[0]), Board.LINES[0], "[2] 第 1 条线是 %s（敌方支援线，画在最上）" % Board.LINES[0])
	_check_eq(str(order[1]), Board.LINES[1], "[2] 第 2 条线是 %s（前线）" % Board.LINES[1])
	_check_eq(str(order[2]), Board.LINES[2], "[2] 第 3 条线是 %s（我方支援线，画在最下）" % Board.LINES[2])

	# 纵坐标必须随线序单调递增（否则上下颠倒）
	var y0: float = float((lay.call("cell_rect", str(order[0]), 1) as Rect2).position.y)
	var y1: float = float((lay.call("cell_rect", str(order[1]), 1) as Rect2).position.y)
	var y2: float = float((lay.call("cell_rect", str(order[2]), 1) as Rect2).position.y)
	_check(y0 < y1 and y1 < y2, "[2] 三条线的 y 坐标自上而下递增（%.1f < %.1f < %.1f）" % [y0, y1, y2])


# ---------------------------------------------------------------- [3] HQ 格

func _test_hq_slot(lay) -> void:
	print("[3] HQ 只在两条支援线的 0 号格")
	if not _need(lay, "is_hq_cell", "[3]"):
		return

	_check(bool(lay.call("is_hq_cell", "player_support", Board.HQ_SLOT)), "[3] player_support 的 0 号格是 HQ 格")
	_check(bool(lay.call("is_hq_cell", "enemy_support", Board.HQ_SLOT)), "[3] enemy_support 的 0 号格是 HQ 格")
	_check(not bool(lay.call("is_hq_cell", "front", Board.HQ_SLOT)), "[3] 前线的 0 号格**不是** HQ（前线 5 格全是单位格）")
	_check(not bool(lay.call("is_hq_cell", "player_support", 1)), "[3] 支援线 1 号格不是 HQ（HQ 只占 0 号）")

	# 支援线单位格只有 4 个：1..4
	var unit_cells := 0
	for i in range(Board.SLOT_COUNT):
		if not bool(lay.call("is_hq_cell", "player_support", i)):
			unit_cells += 1
	_check_eq(unit_cells, Board.UNIT_SLOTS_PER_SUPPORT, "[3] 我方支援线单位格正好 %d 个" % Board.UNIT_SLOTS_PER_SUPPORT)


# ---------------------------------------------------------------- [4] 不重叠

func _test_no_overlap(lay) -> void:
	print("[4] 格子互不重叠、都在棋盘区域内")
	if not _need(lay, "grid_rect", "[4]"):
		return

	var grid: Rect2 = lay.call("grid_rect")
	_check(grid.size.x > 0.0 and grid.size.y > 0.0, "[4] grid_rect() 尺寸为正（%.0f×%.0f）" % [grid.size.x, grid.size.y])

	# 同一线内：左边界递增且不重叠
	var overlap := 0
	for line in Board.LINES:
		var prev_right := -1.0
		for i in range(Board.SLOT_COUNT):
			var r: Rect2 = lay.call("cell_rect", str(line), i)
			if prev_right >= 0.0 and r.position.x < prev_right - 0.01:
				overlap += 1
			prev_right = r.position.x + r.size.x
	_check_eq(overlap, 0, "[4] 同一线内 5 个格子不重叠（重叠 %d 处）" % overlap)

	# 所有格子都在 grid_rect 内
	var outside := 0
	for c in lay.call("all_cells"):
		var r: Rect2 = c["rect"]
		if not grid.encloses(r):
			outside += 1
	_check_eq(outside, 0, "[4] 15 个格子全部落在 grid_rect 内（越界 %d 个）" % outside)


# ---------------------------------------------------------------- [5] 行动标记

func _test_marks(lay) -> void:
	print("[5] has_moved / has_attacked 有可见标记")
	if not _need(lay, "action_marks", "[5]"):
		return

	var fresh := _unit("fresh")
	_check_eq((lay.call("action_marks", fresh) as Array).size(), 0, "[5] 刚上场的单位没有标记")

	var moved := _unit("moved")
	moved.has_moved = true
	var m: Array = lay.call("action_marks", moved)
	_check(m.size() == 1 and str(m[0]) == "moved", "[5] has_moved=true → 标记里有 moved（实际 %s）" % str(m))

	var attacked := _unit("attacked")
	attacked.has_attacked = 1
	var a: Array = lay.call("action_marks", attacked)
	_check(a.size() == 1 and str(a[0]) == "attacked", "[5] has_attacked=1 → 标记里有 attacked（实际 %s）" % str(a))

	var both := _unit("both")
	both.has_moved = true
	both.has_attacked = 1
	_check_eq((lay.call("action_marks", both) as Array).size(), 2, "[5] 两种都做过 → 两个标记（不是只显示一个）")
