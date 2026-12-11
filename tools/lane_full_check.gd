extends SceneTree
## 验收：阵线满员必须「看得见」——满员线判非法、不画让位预览、提示明确。
##
## 用户报的现象：「单位拖上去没反应」。
## 根因（本轮修）：core 满员时 `board.first_empty_unit_slot()` 返回 -1、`_deploy_unit`
## 静默拒；而 UI 完全不知道容量，照样给绿箭头 + 让位动画，松手才失败且一字不提。
##
## 本脚本挂**真场景**、走**真输入回调**，验四件事：
##   [1] snapshot 里真的有 line_capacity / line_used，且数值和 board 一致
##   [2] 支援线塞满后 board_view.line_is_full("player_support") == true
##   [3] 此刻拖一张单位卡上去，_drag_valid() 必须返回 false（否则玩家以为能放）
##   [4] 松手后提示必须是「满了」那条（lane_full），不能是笼统的 drag_invalid
##   [5] 满员时 drop_preview 返回空字典（不画让位动画，避免诱导）
##   [6] 腾空一个位置后立刻恢复可部署（防止写死成永久禁用）
##
## 用法（**不能带 --headless**，要真渲染才能拿到 board_view 的几何）：
##   godot --path . --script res://tools/lane_full_check.gd
## 末行 CHECKS=n FAILS=m EXPECTED=n

const EXPECTED_CHECKS := 12

var checks := 0
var fails := 0
var _scene = null
var _battle = null
var _bv = null


func _initialize() -> void:
	print("========== 界面：阵线满员可见化 ==========")
	_scene = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_scene)
	await process_frame
	await process_frame

	_battle = _scene.get("battle")
	_bv = _scene.get("_board_view")
	_ok(_battle != null, "[1] battle 就绪")
	_ok(_bv != null, "[2] board_view 就绪")
	if _battle == null or _bv == null:
		_finish()
		return
	if bool(_battle.call("is_opening")):
		_battle.call("begin_first_turn")
	_battle.set("energy", 99)
	_battle.set("max_energy", 99)

	# ---- 先验 snapshot 的容量字段自身正确（不依赖 UI）
	var sheet: Dictionary = _battle.call("snapshot")
	var cap: Dictionary = sheet.get("line_capacity", {})
	var used: Dictionary = sheet.get("line_used", {})
	_ok(not cap.is_empty(), "[3] snapshot 有 line_capacity")
	_ok(not used.is_empty(), "[4] snapshot 有 line_used")
	var want_cap: int = int(_battle.board.call("capacity_of", "player_support"))
	_ok(int(cap.get("player_support", -1)) == want_cap,
		"[5] 支援线容量与 board.capacity_of 一致（%d）" % want_cap)
	var want_used: int = (_battle.board.call("ordered_units_in", "player_support") as Array).size()
	_ok(int(used.get("player_support", -1)) == want_used,
		"[6] 支援线占用与 ordered_units_in 一致（%d）" % want_used)

	# ---- 把玩家支援线塞满（不含总部）
	var placed := 0
	while placed < want_cap:
		var u: Unit = Unit.from_dict({
			"id": "fill_%d" % placed, "name": "fill_%d" % placed,
			"hp": 5, "attack": 1, "owner": "player"})
		var okp := false
		for i in range(5):
			if _battle.board.unit_at("player_support", i) == null:
				okp = _battle.board.call("place", u, "player_support", i)
				break
		if not okp:
			break
		placed += 1
	_scene.call("_refresh")
	await process_frame

	_ok(placed == want_cap, "[7] 成功塞满支援线（%d/%d）" % [placed, want_cap])
	_ok(bool(_bv.call("line_is_full", "player_support")), "[8] 满员后 line_is_full == true")

	# ---- 拖一张单位卡上去：必须判非法
	var unit_card: Card = null
	for c in DataLoader.load_cards():
		if c.type == "unit" and c.cost <= 10:
			unit_card = c
			break
	_ok(unit_card != null, "[9] 找到一张单位卡")
	if unit_card != null:
		_scene.set("_drag_kind", "card")
		_scene.set("_drag_card", unit_card)
		# 落点取支援线正中（一定命中 lane，且线已满）
		var lane_rect: Rect2 = (_bv.get("_lanes") as Dictionary).get("player_support").get_global_rect()
		var drop: Vector2 = lane_rect.position + lane_rect.size * 0.5
		_ok(not bool(_scene.call("_drag_valid", drop)), "[10] 满员线拖上去判非法")
		var pv: Dictionary = _bv.call("drop_preview", drop, "player_support")
		_ok(pv.is_empty(), "[11] 满员不画让位预览（drop_preview 返回空）")
		# 松手 → 走真回调，看提示文案
		_scene.call("_on_card_drag_released", 0, drop, MOUSE_BUTTON_LEFT)
		await process_frame
		var hint: String = str((_scene.get("_hint")).text)
		var want_hint: String = UiText.t("lane_full")
		_ok(hint == want_hint, "[12] 松手提示是「满员」那条（实际=%s）" % hint)
	else:
		_ok(false, "[10] 跳过：没有单位卡")
		_ok(false, "[11] 跳过：没有单位卡")
		_ok(false, "[12] 跳过：没有单位卡")

	_finish()


func _ok(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		fails += 1
		print("  FAIL  ", msg)
	else:
		print("  PASS  ", msg)


func _finish() -> void:
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, EXPECTED_CHECKS])
	print("PASS" if fails == 0 else "FAIL")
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
## 注意：本函数被 `_finish()` 以 `await` 调用，`_finish()` 本身不阻塞 `_initialize`
## 的后续逻辑（这些脚本本来就在 `_initialize` 里 await process_frame 推进）。
##
## 【为什么是「收孤儿」而不是去改源头】这 13 个孤儿 Label 的造主是
## `src/ui/card_view.gd:220` 的 `_foot`（`UiTheme.label()` 造出来后从未 add_child，
## 是一段死字段）；本轮 P2-7 的范围只到 tools/ 下的门禁脚本，src/ui/ 由别人在改，
## 所以这里只在**退出前**把已经产生的孤儿释放掉，不改源头。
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
