extends SceneTree
## 拖拽自检：左键拖 = 部署 / 移动 / 攻击，右键拖 = 放技能，**同一套机制**。
##
## 不走真实鼠标事件（headless 下拿不到指针），而是直接调 battle_screen 的
## 拖拽三件套（_on_*_drag_started / _on_drag_moved / _on_*_drag_released），
## 模拟「按在 X 上、松在 Y 上」。这是「界面 → core」之间唯一的那条链。

const EXPECTED_CHECKS := 10

var checks: int = 0
var fails: int = 0
var _scene: Control = null
var _root: Window = null


func _initialize() -> void:
	print("========== 拖拽机制自检 ==========")
	_root = root
	_run()


func _run() -> void:
	var packed := load("res://scenes/battle.tscn")
	if packed == null:
		_bail("battle.tscn 加载失败")
		return
	_scene = packed.instantiate()
	_root.add_child(_scene)
	await process_frame

	var bt = _scene.get("battle")
	_ok(bt != null, "[1] 战斗场景实例化成功")
	if bt == null:
		_finish()
		return

	# 跳过换牌阶段
	_scene.call("_on_end_turn")
	await process_frame
	_ok(not bool(bt.is_opening()), "[2] 点「结束回合」能跳过换牌阶段")

	bt.set("energy", 20)
	bt.set("max_energy", 20)

	# ---- [3][4] 手牌左键拖到我方支援线 = 部署
	var idx := -1
	for i in range(bt.hand.size()):
		if (bt.hand[i] as Card).type == "unit":
			idx = i
			break
	if idx < 0:
		var proto: Card = _find_unit_card()
		if proto != null:
			bt.hand.append(proto)
			idx = bt.hand.size() - 1
	_ok(idx >= 0, "[3] 手牌里有单位卡可拖")
	if idx < 0:
		_finish()
		return

	var before_units: int = bt.units_on_board("player").size()
	var support_pos: Vector2 = _lane_center("player_support")
	_scene.call("_on_card_drag_started", idx, Vector2(400, 700), MOUSE_BUTTON_LEFT)
	_scene.call("_on_drag_moved", support_pos, MOUSE_BUTTON_LEFT)
	_scene.call("_on_card_drag_released", idx, support_pos, MOUSE_BUTTON_LEFT)
	await process_frame
	_ok(bt.units_on_board("player").size() == before_units + 1,
		"[4] 拖到我方支援线 → 单位上场（%d → %d）" % [before_units, bt.units_on_board("player").size()])

	# ---- [5] 拖到敌方线 = 非法，不产生效果
	var idx2 := -1
	for i in range(bt.hand.size()):
		if (bt.hand[i] as Card).type == "unit":
			idx2 = i
			break
	if idx2 >= 0:
		var n0: int = bt.units_on_board("player").size()
		var enemy_pos: Vector2 = _lane_center("enemy_support")
		_scene.call("_on_card_drag_started", idx2, Vector2(500, 700), MOUSE_BUTTON_LEFT)
		_scene.call("_on_card_drag_released", idx2, enemy_pos, MOUSE_BUTTON_LEFT)
		await process_frame
		_ok(bt.units_on_board("player").size() == n0, "[5] 拖到敌方线不部署（非法落点无效）")
	else:
		_ok(true, "[5] 手牌已无单位卡，跳过非法落点用例")

	# ---- [6][7] 场上左键拖到前线 = 推进
	var mine: Unit = _first_player_unit(bt)
	_ok(mine != null, "[6] 场上有我方单位")
	if mine != null:
		# 刚部署的单位有召唤失调（block_actions），legal_moves 会是空、拖不动。
		# 卡池扩到 690 张后 [4] 随机部署到的单位不一定带闪击，
		# 所以这里显式「过一回合」：清掉行动标记再测移动。
		mine.reset_actions()
		bt.set("energy", 20)
		var line0: String = str(bt.board.position_of(mine)[0])
		var front_pos: Vector2 = _lane_center("front")
		_scene.call("_on_drag_started", mine, _unit_screen(mine), MOUSE_BUTTON_LEFT)
		_scene.call("_on_drag_released", front_pos, MOUSE_BUTTON_LEFT)
		await process_frame
		var pos1: Array = bt.board.position_of(mine)
		var line1: String = str(pos1[0]) if not pos1.is_empty() else ""
		_ok(line1 == "front", "[7] 左键拖到前线 → 单位推进（%s → %s）" % [line0, line1])

	# ---- [8][9] 右键拖 = 放技能
	var caster: Unit = _unit_with_skill(bt)
	if caster == null:
		_ok(true, "[8] 没有带主动技能的单位，跳过技能用例")
		_ok(true, "[9] 同上")
	else:
		bt.set("energy", 20)
		var target: Unit = _first_enemy_unit(bt)
		if target == null:
			# 敌方还没铺场时手动放个靶子，只为了验证「拖到敌人身上」这条路
			target = Unit.from_dict({"id": "dummy", "name": "靶子", "hp": 20,
				"attack": 1, "owner": "enemy"})
			bt.board.place(target, "enemy_support", 1)
			_scene.call("_refresh")
			await process_frame
		var e0: int = int(bt.energy)
		var hp0: int = target.hp
		_scene.call("_on_drag_started", caster, _unit_screen(caster), MOUSE_BUTTON_RIGHT)
		_scene.call("_on_drag_released", _unit_screen(target), MOUSE_BUTTON_RIGHT)
		await process_frame
		_ok(int(bt.energy) < e0 or target.hp < hp0,
			"[8] 右键拖技能真的消耗了资源（指挥点 %d → %d，靶子 %d → %d）"
			% [e0, int(bt.energy), hp0, target.hp])
		_ok(str(bt.get_log()).find("发动") >= 0, "[9] 战报里出现「发动」，技能真的执行了")

	# ---- [10] 拖拽状态复位
	_ok(not bool(_scene.get("_board_view").call("is_dragging")), "[10] 拖拽结束后内部状态已复位")

	_finish()


func _find_unit_card() -> Card:
	for c in DataLoader.load_cards():
		if c.type == "unit":
			return c
	return null


func _first_player_unit(bt) -> Unit:
	for u in bt.units_on_board("player"):
		if not u.is_hq:
			return u
	return null


func _first_enemy_unit(bt) -> Unit:
	for u in bt.units_on_board("enemy"):
		if not u.is_hq:
			return u
	return null


func _unit_with_skill(bt) -> Unit:
	for u in bt.units_on_board("player"):
		if u.is_hq:
			continue
		if not (bt.active_skills_of(u) as Array).is_empty():
			return u
	return null


func _lane_center(line: String) -> Vector2:
	var bv = _scene.get("_board_view")
	return bv.call("cell_center", line, 2)


func _unit_screen(u: Unit) -> Vector2:
	var bv = _scene.get("_board_view")
	var p: Vector2 = bv.call("unit_center", u, (_scene.get("battle") as Battle).snapshot().get("lines", {}))
	if p == Vector2.ZERO:
		return _lane_center("front")
	return p


func _ok(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  [ok]   %s" % msg)
	else:
		fails += 1
		printerr("  [FAIL] %s" % msg)


func _bail(msg: String) -> void:
	printerr("  [FAIL] %s —— 本文件 %d 项全记失败" % [msg, EXPECTED_CHECKS])
	checks += EXPECTED_CHECKS
	fails += EXPECTED_CHECKS
	_finish()


func _finish() -> void:
	print("---------------------------------------")
	print("共 %d 项检查，失败 %d 项" % [checks, fails])
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, EXPECTED_CHECKS])
	if checks != EXPECTED_CHECKS:
		fails += 1
	print("PASS" if fails == 0 else "FAIL")
	quit(0 if fails == 0 else 1)
