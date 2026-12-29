# 任务卡：docs/implementation-tasks.md 第 11 节（要写什么 / 用什么手段 / 怎么验收）
class_name Board
extends RefCounted
## 【你的任务】棋盘：三条战线、每线 5 格、支援线 0 号格是 HQ
##
## 位置只存在这里（单一真相源），Unit 不存 line —— 存两份状态必然不同步。
##
## 实现顺序：
##   1. setup()        —— 建空格 + 放双方 HQ
##   2. unit_at()      —— 读格子（越界要返回 null，不能崩）
##   3. place()        —— 占格（线合法 + 下标合法 + 该格为空）
##   4. capacity_of() / first_empty_unit_slot() / units_in()
## 每写完一步跑一次：--script res://tests/board_test.gd

const LINES := ["enemy_support", "front", "player_support"]
const SLOT_COUNT := 5
const HQ_SLOT := 0                    # 支援线 0 号格是 HQ
const UNIT_SLOTS_PER_SUPPORT := 4     # 5 格 - 1 个 HQ
const HQ_DEFENSE := 20

## 线名 -> Array（长度 SLOT_COUNT，空位为 null）
##
## 【slots 只是「座位」，不是显示顺序】
## 单位死亡会在座位里留下空洞，新单位又总是填进第一个空洞 ——
## 于是「后出的兵插到了老兵的左边」，用户看到的就是「回合开始时顺序被换了」。
## 所以另外维护一份 order：每线一个**有序表**，入列追加到末尾、阵亡从中删除，
## 这份顺序就是场上的**显示顺序**，也是「相邻」的判定依据。
## 两个结构用 Unit 引用对齐，插/删 O(n) 但 n ≤ 5，不需要更复杂的东西。
var slots: Dictionary = {}
var order: Dictionary = {}
var ENEMY_HQ := Unit.new()
var PLAYER_HQ := Unit.new()
 
## 总部部署：参数是 data/tables/hqs.json 里的一条（§45.8 第 2 步）。
## 传空字典 = 用默认总部（20 防、无特效），这样既有测试和 run_auto 路径一个字都不用改。
##
## 注意：**必须在 setup() 里就换成目标总部，不能先 setup() 再 place()**。
## 0 号格已经被默认 HQ 占住，再 place() 只会返回 false，而 _hq_of() 仍读旧的，
## 结果是棋盘上出现两个总部（§45.7 坑 6）。
func setup(p_player_hq: Dictionary = {}, p_enemy_hq: Dictionary = {}) -> void:
	ENEMY_HQ = _make_hq(p_enemy_hq, "enemy")
	PLAYER_HQ = _make_hq(p_player_hq, "player")
	for ids in LINES:
		slots[ids] = []
		for i in range(5):
			slots[ids].append(null)
		if ids == "enemy_support":
			slots[ids][HQ_SLOT] = ENEMY_HQ
		elif ids == "player_support":
			slots[ids][HQ_SLOT] = PLAYER_HQ
		order[ids] = []


## 从 hqs.json 的一条造 HQ 单位；空字典 / 缺 defense 时回落 HQ_DEFENSE。
func _make_hq(d: Dictionary, owner: String) -> Unit:
	if d.is_empty():
		return Unit.from_dict({
			"id": "e_hq" if owner == "enemy" else "p_hq",
			"name": "敌方总部" if owner == "enemy" else "友方总部",
			"hp": HQ_DEFENSE, "is_hq": true, "owner": owner,
		})
	var hp := int(d.get("defense", HQ_DEFENSE))
	if hp <= 0:
		hp = HQ_DEFENSE
	return Unit.from_dict({
		"id": str(d.get("id", "e_hq" if owner == "enemy" else "p_hq")),
		"name": str(d.get("name", "敌方总部" if owner == "enemy" else "友方总部")),
		"hp": hp,
		"is_hq": true,
		"owner": owner,
		"element": str(d.get("element", Element.NONE)),
		"abilities": d.get("abilities", []),
		# 【第三十七轮】总部也可以带 innate 元素盾（§42 的 enemies.auras）。
		# 以前这里只读 abilities → enemy 的 12U 水盾永远挂不上（数据有、真对局没有）。
		"auras": d.get("auras", []),
	})


func in_board(x: int) -> bool:
	return x>=0 and x<SLOT_COUNT


func unit_at(line: String, index: int) -> Unit:
	if LINES.find(line) == -1 or not in_board(index):
		return null
	return slots[line][index]


func place(unit: Unit, line: String, index: int) -> bool:
	if LINES.find(line) == -1 or not in_board(index) or unit_at(line,index) != null:
		return false
	slots[line][index] = unit
	# 【顺序 = 座位顺序，不再「追加到末尾」】
	# 以前这里是 append，于是：中间有单位阵亡留下空洞，新单位填进那个洞，
	# 显示却排到最右边 —— 用户看到的就是「同一阵线单位顺序被交换」。
	# 更明显的例子是「逼退回支援阵线」：它落回第一个空座位，
	# 但显示跳到了最右端。现在直接把顺序表按座位重建，
	# 存储顺序就是场上展示顺序（用户要求的那条）。
	_rebuild_order(line)
	return true


## 按座位顺序重建该线的显示顺序（跳过空格与总部）。
## 座位只有 5 个，O(n) 重建比维护「插入位置」简单得多，也不会漏掉任何路径。
func _rebuild_order(line: String) -> void:
	if not order.has(line):
		order[line] = []
	var out: Array = []
	for u in slots[line]:
		if u != null and not u.is_hq:
			out.append(u)
	order[line] = out


## 把单位追加到该线的显示顺序末尾（已存在就不重复加）。
## 保留给「不关心座位、只想排到最后」的场景；常规入列请走 place()。
func _push_order(line: String, unit: Unit) -> void:
	if not order.has(line):
		order[line] = []
	var lst: Array = order[line]
	if lst.has(unit):
		return
	lst.append(unit)


## 把单位插入到某条线的「显示位置 pos」（0 = 最左/最前）。
## 显示顺序 = 座位顺序（见 _rebuild_order），所以这里要么找空座位，
## 要么把 pos 及其右侧的单位整体右移一格 —— 这样新兵就真的落在玩家松手的那个位置，
## 而不是永远跑去第一个空格（用户明确要求「拖到 AB 中间就部署到 AB 中间」）。
## 支援线的 0 号格是 HQ，永不参与移动；满员时返回 false，调用方回落普通部署。
func insert_at(unit: Unit, line: String, pos: int) -> bool:
	if LINES.find(line) == -1 or unit == null:
		return false
	var seats: Array[int] = []
	for i in range(SLOT_COUNT):
		var u: Unit = slots[line][i]
		if u != null and not u.is_hq:
			seats.append(i)
	var n: int = seats.size()
	var k: int = clampi(pos, 0, n)
	var first_seat: int = 1 if (line != "front") else 0
	var target: int = -1
	if k < n:
		var s_k: int = seats[k]
		var lo: int = first_seat if k == 0 else seats[k - 1] + 1
		if lo <= s_k - 1:
			target = lo
		else:
			# 没有空隙：把第 k 个及其右侧的单位整体右移一格
			if seats[n - 1] + 1 >= SLOT_COUNT:
				return false
			for j in range(n - 1, k - 1, -1):
				slots[line][seats[j] + 1] = slots[line][seats[j]]
				slots[line][seats[j]] = null
			target = s_k
	else:
		var lo2: int = first_seat if n == 0 else seats[n - 1] + 1
		if lo2 >= SLOT_COUNT:
			return false
		target = lo2
	slots[line][target] = unit
	_rebuild_order(line)
	return true


func first_empty_unit_slot(line: String) -> int:
	if LINES.find(line) == -1:
		return -1
	for i in range(SLOT_COUNT):
		if slots[line][i] == null:
			return i
	return -1


func units_in(line: String) -> Array[Unit]:
	var out: Array[Unit] = []
	if LINES.find(line) == -1: 
		return out
	for u in slots[line]:
		if u != null: 
			out.append(u)
	return out


func capacity_of(line: String) -> int:
	if LINES.find(line) == -1:
		return 0
	elif line == "front":
		return SLOT_COUNT
	else :
		return UNIT_SLOTS_PER_SUPPORT


func position_of(unit: Unit) -> Array:
	for l in LINES:
		var index = slots[l].find(unit) 
		if index != -1:
			return [l,index]
	return []


func move(from_line: String,from_index: int,to_line: String,to_index: int) -> bool:
	if LINES.find(from_line) == -1 or LINES.find(to_line) == -1 or not in_board(from_index) or not in_board(to_index) or slots[from_line][from_index] == null or slots[to_line][to_index] != null:
		return false 
	var moved: Unit = slots[from_line][from_index]
	slots[to_line][to_index] = moved
	slots[from_line][from_index] = null
	if from_line != to_line:
		# 同样按座位重建两侧：单位移动后落在哪个座位，就显示在那个位置。
		# 原来 drop + append 会把它甩到该线最右端（推进/逼退都受影响）。
		_rebuild_order(from_line)
		_rebuild_order(to_line)
	# 这是「带外」位移（测试里用来清场 / 退回支援线），不是一次行动，所以清掉移动标记。
	# 正常的推进走 Battle.move_unit()，它自己不调这里以外的路径，行为不受影响。
	moved.has_moved = false
	return true


func remove(unit: Unit) -> bool:
	var tar = position_of(unit)
	if tar.is_empty():
		return false
	slots[tar[0]][tar[1]] = null
	_rebuild_order(str(tar[0]))
	return true


## 从该线的显示顺序里摘掉一个单位。
func _drop_order(line: String, unit: Unit) -> void:
	if not order.has(line):
		return
	var lst: Array = order[line]
	var i := lst.find(unit)
	if i != -1:
		lst.remove_at(i)


func find_first_unit(line:String) -> Unit:
	for u in units_in(line):
		if u != null:
			return u
	return null


func find_first_attackable(line:String, owner:String) -> Unit:
	for u in units_in(line):
		if u != null && not u.is_guard() && u.owner != owner:
			return u
	return null


func has_unit_of(line:String) -> String:
	for u in units_in(line):
		return u.owner
	return "empty"


func has_fighter(line:String) -> bool:
	for u in units_in(line):
		if u.is_hq: continue
		if u.unit_class == "fighter":
			return true
	return false

# ================================================================ 相邻（KARDS 式：按**图上顺序**）
#
# 旧规则是「座位下标相差 1 才算相邻」，那是把棋盘当格子看的结果：
# 单位摆在 1 号和 4 号就永远不相邻，哪怕屏幕上它们挨在一起。
#
# KARDS 的战线是**紧凑居中**的 —— 单位之间没有空档，所以「相邻」只能按
# 屏幕上从左到右的顺序算：排在第 i 个的和第 i±1 个相邻。
# 座位下标从此只用于「先来后到」的排序，不再直接参与相邻判定。
#
# HQ 例外：总部永远钉在支援线最左，所以 HQ 的唯一邻居就是该线第一个单位。

## 该线上所有非 HQ 单位，按**显示顺序**（= 场上从左到右，= 相邻判定依据）。
##
## 【为什么不再按座位下标排】
## 座位会留空洞，新兵填第一个空洞 → 数据显示顺序和新兵出场顺序不一致，
## 用户看到的就是「回合开始时同一阵线的单位顺序被交换了」。
## 现在直接返回维护好的有序表，存进去的顺序就是看到的顺序。
func ordered_units_in(line: String) -> Array[Unit]:
	var out: Array[Unit] = []
	if LINES.find(line) == -1:
		return out
	var lst: Array = order.get(line, [])
	for u in lst:
		if u is Unit and u.hp > 0 and not u.is_hq:
			out.append(u)
	return out


## 两个单位在**图上**是否相邻。跨线一律 false。
func are_adjacent(a: Unit, b: Unit) -> bool:
	if a == null or b == null or a == b:
		return false
	var pa := position_of(a)
	var pb := position_of(b)
	if pa.is_empty() or pb.is_empty():
		return false
	if str(pa[0]) != str(pb[0]):
		return false
	var line := str(pa[0])
	var list := ordered_units_in(line)
	if a.is_hq or b.is_hq:
		# HQ 钉在最左：它只与第一个单位相邻
		if list.is_empty():
			return false
		var other := b if a.is_hq else a
		return other == list[0]
	var ia := list.find(a)
	var ib := list.find(b)
	if ia == -1 or ib == -1:
		return false
	return absi(ia - ib) == 1
