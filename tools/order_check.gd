extends SceneTree
## 战线顺序自检：单位死亡后再出兵，显示顺序不能被「填空洞」打乱。
##
## 用户报的 bug：「回合开始时同一阵线单位顺序被交换」。
## 根因：slots 是**座位**，死亡会留洞、新兵填第一个洞 → 新兵插到老兵左边。
## 修法：Board 另外维护一份 order 有序表（入列追加、阵亡移除），
## 显示顺序与相邻判定都读它。

var checks: int = 0
var fails: int = 0
const EXPECTED_CHECKS := 11


func _initialize() -> void:
	print("========== 战线顺序自检 ==========")
	_run()
	print("---------------------------------------")
	print("共 %d 项检查，失败 %d 项" % [checks, fails])
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, EXPECTED_CHECKS])
	if checks != EXPECTED_CHECKS:
		fails += 1
	print("PASS" if fails == 0 else "FAIL")
	quit(0 if fails == 0 else 1)


func _run() -> void:
	var b := Board.new()
	b.setup()
	var a := _u("a")
	var c := _u("c")
	var d := _u("d")

	# [1] 三个单位依次入场，顺序 = 入场顺序
	b.place(a, "front", 0)
	b.place(c, "front", 1)
	b.place(d, "front", 2)
	var o1 := b.ordered_units_in("front")
	_ok(o1.size() == 3, "[1] 前线 3 个单位")
	_ok(o1[0] == a and o1[1] == c and o1[2] == d, "[1] 顺序 == 入场顺序 a,c,d")

	# [2] 中间那个阵亡 → 剩下的相对顺序不变
	b.remove(c)
	var o2 := b.ordered_units_in("front")
	_ok(o2.size() == 2 and o2[0] == a and o2[1] == d, "[2] 中间单位阵亡后顺序仍是 a,d")

	# [3] 【2026-12-10 改判据：显示顺序 == 座位顺序】
	# 旧期望是「新兵一律排到最右、不填空洞」，但 board.gd 已在 12-10 按用户要求
	# 改成「顺序 = 座位顺序」（place 走 _rebuild_order）：填进 c 留下的洞时，
	# 显示就该显示在洞的位置，否则玩家会看到「同一阵线单位顺序被交换」。
	# 所以这里改为断言新兵落在**座位顺序**该在的位置。
	var e := _u("e")
	var slot := b.first_empty_unit_slot("front")
	_ok(slot == 1, "[3] c 阵亡后第一个空座位是 1（洞在中间）")
	b.place(e, "front", slot)
	var o3 := b.ordered_units_in("front")
	_ok(o3.size() == 3, "[3] 新兵入场后 3 个单位")
	_ok(o3[0] == a and o3[1] == e and o3[2] == d,
		"[3] 显示顺序 = 座位顺序 a,e,d（新兵填进洞、老兵相对顺序不变）")

	# [4] 相邻按显示顺序算：a 与 e 相邻、e 与 d 相邻、a 与 d 不相邻
	_ok(b.are_adjacent(a, e), "[4] a 与 e 相邻（显示顺序上挨着）")
	_ok(b.are_adjacent(e, d), "[4] e 与 d 相邻")
	_ok(not b.are_adjacent(a, d), "[4] a 与 d 不相邻（中间隔了 e）")

	# [5] 跨线移动要跟着挪顺序
	b.move("front", 0, "player_support", 1)
	var o4 := b.ordered_units_in("player_support")
	_ok(o4.size() == 1 and o4[0] == a, "[5] 跨线移动后目标线顺序含该单位")
	_ok(not b.ordered_units_in("front").has(a), "[5] 原线顺序里已移除")


func _u(id: String) -> Unit:
	return Unit.from_dict({"id": id, "name": id, "hp": 10, "attack": 2, "owner": "player"})


func _ok(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  [ok]   %s" % msg)
	else:
		fails += 1
		printerr("  [FAIL] %s" % msg)
