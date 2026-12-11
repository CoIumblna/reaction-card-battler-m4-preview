extends SceneTree
## 回归：一条阵线上「单位一多就叠在一起」。
##
## 用法（必须真渲染，靠 tween/布局都要跑，不要 --headless）：
##   godot --path . --script res://tools/overlap_check.gd
## 末行固定输出 `CHECKS=n FAILS=m EXPECTED=k`，FAILS=0 才算过。
##
## 【为什么不复用 tests/ui_board_view_test.gd 的纯几何断言】
## 那个测试只 new() 一个 board_layout 比对 cell_rect，**碰不到 _render_line**。
## 而用户看到的「叠在一起」是**渲染层**的位置：tile 的 position 由
## _slide_to / 让位提示 / 复用池共同决定，任何一个写错都会让两张牌落在同一处。
## 所以这里必须真的把 battle.tscn 实例化、真的调 board_view.refresh()，
## 再读 `_tiles[line]` 里每个 tile 的**真实全局矩形** —— 和玩家眼睛看到的是同一份数据。
##
## 【为什么用「伪造 sheet」而不是 board.place()】
## board 每条线只有 5 格（支援线 1 格被 HQ 占掉，只剩 4 个位置），
## 根本走不到 6..8 张。但「units 多」正是用户报的场景，而且只要 core 有一条
## 路径能塞进超出容量的单位（insert_at / move / 复活），view 就必须自证扛得住。
## 所以直接构造 sheet 灌给 board_view，专门压它的容量上限之外的边界。
##
## 【容差】
## 允许 0 像素重叠。KARDS 的阵线牌是并排平铺的，卡面凹进去一点点会看不出来，
## 但一旦重叠就必然挡住角标（攻/血/费用），这就是玩家报的「叠在一起」，
## 所以这里按 0 容差卡死，不给「轻微压边」留口子。

const TOL := 0.0
## 一条线最多压到几张。core 的容量上限是 5（前线 5 格 / 支援线 4 单位 + HQ），
## 8 是刻意超出上限的越界压测。
const MAX_UNITS := 8
## 每个用例 5 项断言：数量 / 不重叠 / 横向在框内 / 纵向对齐底带 / 幂等。
const PER_CASE := 5
const LINES := ["front", "player_support"]
## 两阶段：
##   A 阶段「静态规模」——每次灌一批**全新**单位（was_known=false，直接落位）。
##   B 阶段「同一批单位改数量」——**复用同一批 Unit 实例**，只改条数。
##     这是真正复现用户 bug 的场景：单位对象没变 → was_known=true → 走 _slide_to
##     缓动；而条数变化会改变「HQ 排在第几个」「每个单位的目标 x」。
##     旧代码里 HQ 借用 pool[count]，条数一变，同一个节点的身份就在「第 i 个单位」
##     和「总部」之间翻转，_slide_target 里残留的旧意图让 _slide_to 直接早退，
##     牌永久停在原处 —— 静态 A 阶段永远撞不到（每批都是新单位、都直接落位），
##     所以 A 阶段全绿而玩家照样看见叠卡。
## 【必须是这个顺序，不能随便挑】
## 真正让牌卡死的是「同一张 tile 先当单位 → 再当总部 → 再当回同一个单位」：
##   n=2：pool[1] 是单位，目标 x=720，_slide_target[pool[1]] = 720
##   n=1：pool[1] 变成总部，HQ 分支直接写 position = 516，**不更新 _slide_target**
##   n=2：pool[1] 又是那个单位，目标仍是 720，而 _slide_target 里还是 720
##        → 旧代码 `absf(_slide_target - target) < 0.5` 早退 → 实际位置停在 516
##        → 压住左边的 pool[0]（584 起）整整 44px，且之后永远不回来。
## 这组数字 516 / 720 / 584 / 44px 与真实对局里抓到的完全一致。
const FLIP_COUNTS := [2, 1, 2, 3, 1]
const FLIP_LINES := ["player_support", "front"]
## A 阶段：两条线 × 8 个规模 × 5 项 = 80。
## B 阶段：两条线 × 5 个数量 × 5 项 = 50。
const EXPECTED := 130

var checks := 0
var fails := 0

var _scene: Node = null
var _bv: Control = null
var _t := 0
## 当前用例：[线名, 单位数]
var _case: Array = []
## 用例的相位：0 = 还没灌 sheet，1 = 已灌、等 tween 落位
var _phase := 0
## 用例序号（把 (line, n) 的顺序摊平）
var _ci := 0
var _wait := 0

## 用来验证「10 次 refresh 位置不变」
var _snap_a: Array = []
var _snap_b: Array = []
## 【P2-7】收尾只做一次（`_process_flip` 每帧都会被调到）。
var _finishing := false


func _initialize() -> void:
	_scene = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_scene)


func _process(_d: float) -> bool:
	_t += 1
	if _t == 3:
		var bt = _scene.get("battle")
		if bool(bt.call("is_opening")):
			bt.call("begin_first_turn")
		_bv = _scene.get("_board_view")
		# 断开「实际攻击力查询」：本脚本只关心几何，一旦注入的 Callable 去查
		# battle，伪造的 unit 不在 board 上会让 stat_of 抛错，噪声盖住真问题。
		# （board_view 里有 `if _atk_of.is_valid()` 的守卫，清空是合法状态。）
		_bv.set("_atk_of", Callable())
		return false
	if _t < 5:
		return false

	if _ci >= MAX_UNITS * LINES.size():
		return _process_flip()

	if _case.is_empty():
		_case = [LINES[_ci % LINES.size()], int(_ci / LINES.size()) + 1]
		_phase = 0
		_wait = 0

	if _phase == 0:
		_feed(str(_case[0]), int(_case[1]))
		_phase = 1
		_wait = 0
		return false

	# 等 14 帧：_slide_to 的补位 tween 是 0.18s（≈11 帧 @60fps），
	# 必须等它跑完再量，否则量到的是「正在滑动的中间帧」，那不是 bug。
	_wait += 1
	if _wait < 14:
		return false

	_audit(str(_case[0]), int(_case[1]))
	_ci += 1
	_case = []
	return false


## B 阶段：同一批 Unit 实例，数量在 1..5 之间来回改。
## 单元数变化会同时改变「HQ 的池下标」与「每个单位的目标 x」——
## 这正是把牌永久钉死在旧位置的那条路径。
## 【为什么写成逐帧状态机】SceneTree 脚本的 _process 每帧只跑一次，
## 同步循环里没法「推进帧」等 tween 跑完；必须让出控制权。
var _flip_line := ""
var _flip_batch: Array = []
var _flip_ci := 0
var _flip_wait := 0
var _flip_started := false


func _process_flip() -> bool:
	if not _flip_started:
		_flip_started = true
		_flip_line = str(FLIP_LINES[0])
		_flip_batch = []
		for i in range(MAX_UNITS):
			_flip_batch.append(_make_unit(_flip_line, i))
		_flip_ci = 0
		_flip_wait = 0
		return false

	var total: int = FLIP_COUNTS.size() * FLIP_LINES.size()
	if _flip_ci >= total:
		# 【P2-7】不能在这里 `return true` —— SceneTree._process 返回 true 的含义是
		# 「立刻退出主循环」，那样 `_finish()` 里 await 的收尾帧一帧都跑不到，
		# 泄漏告警照旧。改成「只触发一次收尾，之后继续 return false」，
		# 由 `_finish()` 在释放完成后自己调 quit()。
		if not _finishing:
			_finishing = true
			_finish()
		return false

	if _flip_wait == 0:
		var li: int = int(_flip_ci / FLIP_COUNTS.size())
		var ni: int = int(_flip_ci % FLIP_COUNTS.size())
		var line: String = str(FLIP_LINES[li])
		if line != _flip_line:
			# 换线：这条线的 HQ 也要存在（支援线），换一批新单位实例
			_flip_line = line
			_flip_batch = []
			for i in range(MAX_UNITS):
				_flip_batch.append(_make_unit(line, i))
		var n: int = int(FLIP_COUNTS[ni])
		_feed_units(line, _flip_batch.slice(0, n))
		_flip_wait = 16
		return false

	_flip_wait -= 1
	if _flip_wait > 0:
		return false

	var li2: int = int(_flip_ci / FLIP_COUNTS.size())
	var ni2: int = int(_flip_ci % FLIP_COUNTS.size())
	_audit(str(FLIP_LINES[li2]), int(FLIP_COUNTS[ni2]))
	_flip_ci += 1
	_flip_wait = 0
	return false


## 灌一批**已存在**的单位实例（对象不变 → was_known=true → 走缓动）。
func _feed_units(line: String, units: Array) -> void:
	var support: bool = line != "front"
	var sheet := {"lines": {}, "order": {}}
	var slots: Array = [null, null, null, null, null]
	if support:
		slots[0] = _make_hq()
	var start: int = 1 if support else 0
	for i in range(units.size()):
		if start + i < slots.size():
			slots[start + i] = units[i]
	for ln in ["enemy_support", "front", "player_support"]:
		sheet["lines"][ln] = slots.duplicate() if ln == line else [null, null, null, null, null]
		sheet["order"][ln] = units.duplicate() if ln == line else []
	_sheet_cache = sheet
	_bv.call("refresh", sheet, {}, {}, null)


## 构造一条线的假快照并灌进 board_view。
## 支援线第 0 位必须是 HQ（_render_line 的 off 口径靠它），单位从第 1 位起算，
## 但 order 表里**只有单位**（order_of 返回的就是不含 HQ 的显示顺序）。
func _feed(line: String, n: int) -> void:
	var support: bool = line != "front"
	var sheet := {"lines": {}, "order": {}}
	var unit_list: Array = []
	var slots: Array = [null, null, null, null, null]
	if support:
		slots[0] = _make_hq()
	var start: int = 1 if support else 0
	for i in range(n):
		var u: Unit = _make_unit(line, i)
		unit_list.append(u)
		# 座位只是「放得下就放」，放不下的压测单位不进 slots —— view 只读 order。
		if start + i < slots.size():
			slots[start + i] = u
	for ln in ["enemy_support", "front", "player_support"]:
		sheet["lines"][ln] = slots.duplicate() if ln == line else [null, null, null, null, null]
		sheet["order"][ln] = unit_list if ln == line else []
	_sheet_cache = sheet
	_bv.call("refresh", sheet, {}, {}, null)


func _make_unit(line: String, i: int) -> Unit:
	return Unit.from_dict({
		"id": "ovl_%s_%d" % [line, i],
		"name": "u%d" % i,
		"hp": 10,
		"attack": 2,
		"owner": "player",
		"unit_class": "infantry",
		"element": "fire",
	})


func _make_hq() -> Unit:
	return Unit.from_dict({
		"id": "ovl_hq", "name": "hq", "hp": 20, "is_hq": true, "owner": "player",
	})


## 量一条线：池里所有**可见且不是 HQ** 的 tile。
func _tiles_of(line: String) -> Array:
	var out: Array = []
	for t in (_bv.get("_tiles").get(line, []) as Array):
		if not t.visible:
			continue
		var u = t.get("unit")
		if u is Unit and u.is_hq:
			continue
		out.append(t)
	out.sort_custom(func(a, b): return a.position.x < b.position.x)
	return out


func _audit(line: String, n: int) -> void:
	var tiles := _tiles_of(line)
	var tag := "%s x%d" % [line, n]

	# [1] 数量：refresh 之后应该正好摆出 n 张（多一张 = 复用池没回收）
	_ok(tiles.size() == n, "[%s] 数量 = %d（实际 %d）" % [tag, n, tiles.size()])

	# [2] 任意两张不相交（0 容差）
	var worst := 0.0
	var pair := "-"
	for i in range(tiles.size()):
		for j in range(i + 1, tiles.size()):
			var a: Rect2 = Rect2(tiles[i].position, tiles[i].size)
			var b: Rect2 = Rect2(tiles[j].position, tiles[j].size)
			var hit: Rect2 = a.intersection(b)
			if hit.size.x > 0.0 and hit.size.y > 0.0:
				if hit.size.x > worst:
					worst = hit.size.x
					pair = "%d/%d" % [i, j]
	_ok(worst <= TOL, "[%s] 无重叠（最大横向压边 %.1fpx，%s）" % [tag, worst, pair])

	# [3] 横向在阵线可见区内：0 <= x 且 x+w <= 1280
	#     用**全局**坐标，因为 tile 的父 lane 有负偏移，局部 x 看不出越界。
	var bad_left := 0
	var bad_right := 0
	var minx := 99999.0
	var maxr := -99999.0
	for t in tiles:
		var gx: float = t.global_position.x
		minx = minf(minx, gx)
		maxr = maxf(maxr, gx + t.size.x)
		if gx < -0.5:
			bad_left += 1
		if gx + t.size.x > 1280.5:
			bad_right += 1
	_ok(bad_left == 0 and bad_right == 0,
		"[%s] 横向在 0..1280 内（左越界 %d，右越界 %d，实际 %.0f..%.0f）"
			% [tag, bad_left, bad_right, minx, maxr])

	# [4] 纵向与阵线底带对齐：卡面上沿应和底带上沿同一条 y
	var band: Control = _bv.get("_bands").get(line, null)
	var yok := true
	var ymax := 0.0
	if band != null:
		for t in tiles:
			var dy: float = absf(t.global_position.y - band.global_position.y)
			ymax = maxf(ymax, dy)
			if dy > 0.5:
				yok = false
	else:
		yok = false
	_ok(yok, "[%s] 卡面上沿与底带对齐（最大偏差 %.1fpx）" % [tag, ymax])

	# [5] 幂等：连刷 10 次，位置必须完全不变
	#     （鼠标每移动 1 像素就 refresh 一次，只要不是幂等就会一路漂）
	_snap_a = _snapshot(tiles)
	for i in range(10):
		_bv.call("refresh", _last_sheet(), {}, {}, null)
	_snap_b = _snapshot(_tiles_of(line))
	_ok(_snap_a == _snap_b, "[%s] 连刷 10 次位置不变" % tag)


## 缓存最近一次灌进去的 sheet，供幂等性复刷使用。
var _sheet_cache: Dictionary = {}


func _last_sheet() -> Dictionary:
	return _sheet_cache


func _snapshot(tiles: Array) -> Array:
	var out: Array = []
	for t in tiles:
		out.append(Vector2(snappedf(t.position.x, 0.01), snappedf(t.position.y, 0.01)))
	return out


func _ok(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  [ok]   ", msg)
	else:
		fails += 1
		print("  [FAIL] ", msg)


func _finish() -> void:
	if checks != EXPECTED:
		printerr("  [FAIL] [COVERAGE] 应执行 %d 项，实际 %d 项（有测试段被跳过）" % [EXPECTED, checks])
		fails += 1
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, EXPECTED])
	await _teardown()
	quit(0 if fails == 0 else 1)


## 【P2-7】quit 前彻底释放。分两步，缺一不可：
##   ① 根场景 `queue_free()` 只是**登记**删除、要到帧末才真落地，所以必须再空转
##      两帧，让「场景树里的东西」真的析构完；
##   ② 光 ① 还不够 —— 场景里有节点**从一开始就没挂进树**（`new()` 之后忘了
##      `add_child()`），它们既不在 root 下，`queue_free()` 也就登记不到。
##      这类节点只能靠 `Node.get_orphan_node_ids()` 揪出来逐个 `free()`。
## 不做 ② 的话，引擎退出时会打印
##   `WARNING: 13 RIDs of type "CanvasItem" were leaked at exit` /
##   `WARNING: 30 ObjectDB instances were leaked at exit`
## —— 那是「脚本收尾没做」的噪声，会把真实泄漏掩盖掉。
##
## 【为什么是「收孤儿」而不是去改源头】这些孤儿 Label 的造主在 `src/ui/` 里
## （本轮 P2-7 的范围只到 tools/ 下的门禁脚本，`src/ui/` 由别人在改），
## 所以这里只在**退出前**把已经产生的孤儿释放掉，不动源头。
## 源头修好后 ② 会自然变成空操作，本函数不需要再改。
func _teardown() -> void:
	for c in root.get_children():
		c.queue_free()
	await process_frame
	await process_frame
	for id in Node.get_orphan_node_ids():
		var n = instance_from_id(id)
		if n is Node and not (n as Node).is_inside_tree():
			n.free()
	await process_frame
	await process_frame
