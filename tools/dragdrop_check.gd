extends SceneTree
## 真实拖拽链路自检：模拟「按下 → 拖动 → 松手」，专门盯用户报过的三条：
##   [A] 指向性指令：松手在目标上 → 立刻打出（不需要再点一次）
##   [B] 指向性部署：单位先上场、进入待选目标态，红色箭头层是「可见 + 激活」的
##   [C] 待选目标态下松手在合法目标上 → 特效结算、等待态清空
##
## 为什么不用真实鼠标事件：headless 拿不到指针，所以直接调 battle_screen 的
## 三件套（_on_card_drag_started / _on_drag_moved / _on_card_drag_released），
## 这是「界面 → core」之间唯一的那条链（与 tools/drag_check.gd 同一套做法）。

const EXPECTED_CHECKS := 12

var checks: int = 0
var fails: int = 0
var _scene: Control = null


func _initialize() -> void:
	print("========== 拖拽落点链路自检 ==========")
	_run()


func _run() -> void:
	var packed := load("res://scenes/battle.tscn")
	if packed == null:
		_bail("battle.tscn 加载失败")
		return
	_scene = packed.instantiate()
	root.add_child(_scene)
	await process_frame

	var bt = _scene.get("battle")
	_ok(bt != null, "[1] 战斗场景就绪")
	if bt == null:
		_finish()
		return
	# 跳过换牌
	if bool(bt.call("is_opening")):
		bt.call("begin_first_turn")
	await process_frame
	bt.set("energy", 40)
	bt.set("max_energy", 40)
	# 敌方开局是空的（真实对局第一回合也空），但这两个用例都需要一个靶子：
	# 直接在敌方前线放一个测试单位（3 攻 20 血，够吃两次打击不死）。
	var foe_seed := Unit.from_dict({"id": "probe_foe", "name": "训练靶",
		"hp": 20, "attack": 3, "owner": "enemy", "unit_class": "infantry",
		"element": "none"})
	bt.get("board").call("place", foe_seed, "front", 1)
	_scene.call("_refresh")
	await process_frame
	await process_frame

	# ---------- [A] 指向性指令：松手即选中目标 ----------
	var order_idx := _hand_index_of_targeted_order(bt)
	_ok(order_idx >= 0, "[2] 手牌里有指向性指令（下标 %d）" % order_idx)
	if order_idx >= 0:
		var foe := _first_enemy(bt)
		_ok(foe != null, "[3] 敌方场上有单位")
		if foe != null:
			var hand_before: int = (bt.get("hand") as Array).size()
			var hp_before: int = foe.hp
			_scene.call("_on_card_drag_started", order_idx, Vector2(640, 620), MOUSE_BUTTON_LEFT)
			await process_frame
			_scene.call("_on_drag_moved", _unit_screen_pos(foe), MOUSE_BUTTON_LEFT)
			await process_frame
			# 松手在目标上 —— 这一步就应当打出（不需要再点）
			_scene.call("_on_card_drag_released", order_idx, _unit_screen_pos(foe), MOUSE_BUTTON_LEFT)
			await process_frame
			await process_frame
			var hand_after: int = (bt.get("hand") as Array).size()
			_ok(hand_after == hand_before - 1, "[4] 松手即打出：手牌 %d → %d" % [hand_before, hand_after])
			_ok(foe.hp < hp_before or foe.hp <= 0, "[5] 目标掉血（%d → %d）" % [hp_before, foe.hp])

	# ---------- [B][C] 指向性部署：先上场、箭头可见、再松手结算 ----------
	var dep_idx := _hand_index_of_deploy_target(bt)
	_ok(dep_idx >= 0, "[6] 手牌里有指向性部署单位（下标 %d）" % dep_idx)
	if dep_idx >= 0:
		var foe2 := _first_enemy(bt)
		_ok(foe2 != null, "[7] 部署前敌方场上有单位")
		if foe2 != null:
			var hp2: int = foe2.hp
			var n_before: int = _player_unit_count(bt)
			_scene.call("_on_card_drag_started", dep_idx, Vector2(640, 620), MOUSE_BUTTON_LEFT)
			await process_frame
			_scene.call("_on_drag_moved", Vector2(640, 380), MOUSE_BUTTON_LEFT)
			await process_frame
			_scene.call("_on_card_drag_released", dep_idx, Vector2(640, 380), MOUSE_BUTTON_LEFT)
			await process_frame
			await process_frame
			_ok(_player_unit_count(bt) == n_before + 1, "[8] 单位已上场（%d → %d）" % [n_before, _player_unit_count(bt)])
			_ok(bool(_scene.get("_deploy_pending")), "[9] 进入待选目标态")
			var dl = _scene.get("_drag_layer")
			_ok(dl != null and bool(dl.visible) and bool(dl.call("is_active")),
				"[10] 待选目标态的箭头层可见且激活（用户报的「看不到红色箭头」）")
			# 等待态下「点目标」走的是 _on_unit_clicked（真实玩家操作），不是再拖一次
			_scene.call("_on_unit_clicked", foe2)
			await process_frame
			await process_frame
			_ok(not bool(_scene.get("_deploy_pending")), "[11] 点合法目标后等待态清空")
			_ok(foe2.hp < hp2 or foe2.hp <= 0, "[12] 目标吃到特效伤害（%d → %d）" % [hp2, foe2.hp])
	_finish()


func _hand_index_of_targeted_order(bt) -> int:
	var hand: Array = bt.get("hand")
	var eng = bt.get("effect_engine")
	for i in range(hand.size()):
		var c: Card = hand[i]
		if c == null or c.type != "order":
			continue
		if str(c.effect) == "":
			continue
		var e: Dictionary = eng.call("get_effect", str(c.effect))
		if str(e.get("scope", "")) not in ["enemy_unit", "friendly_unit", "ally_unit"]:
			continue
		# [12] 判的是「目标真的掉血了」，所以只能挑**伤害类**的指向卡；
		# 压制/净化/夺取/逼退这些指向卡打出去目标血量不变，会假红。
		if str(e.get("kind", "")) not in ["damage", "drain", "chain", "push_back"]:
			continue
		if int(c.cost) <= int(bt.get("energy")):
			return i
	return -1


func _hand_index_of_deploy_target(bt) -> int:
	var hand: Array = bt.get("hand")
	var eng = bt.get("effect_engine")
	for i in range(hand.size()):
		var c: Card = hand[i]
		if c == null or c.type != "unit":
			continue
		for aid in c.abilities:
			var e: Dictionary = eng.call("get_effect", str(aid))
			if str(e.get("trigger", "")) != "on_deploy":
				continue
			if str(e.get("scope", "")) not in ["enemy_unit", "all_enemy"]:
				continue
			# [12] 判「目标真的掉血」，所以只能挑伤害类部署；
			# 压制/净化/封印/逼退这类指向性部署打出去目标血量不变，会假红。
			if str(e.get("kind", "")) not in ["damage", "drain", "chain", "push_back"]:
				continue
			if int(c.cost) <= int(bt.get("energy")):
				return i
	return -1


func _first_enemy(bt) -> Unit:
	for u in bt.call("units_on_board", "enemy"):
		if u != null and not u.is_hq and u.hp > 0:
			return u
	return null


func _player_unit_count(bt) -> int:
	var n := 0
	for u in bt.call("units_on_board", "player"):
		if u != null and not u.is_hq:
			n += 1
	return n


func _unit_screen_pos(u: Unit) -> Vector2:
	var bv = _scene.get("_board_view")
	var p: Vector2 = bv.call("unit_center", u, ( _scene.get("battle") ).snapshot().get("lines", {}))
	return p


func _ok(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  [ok] %s" % msg)
	else:
		fails += 1
		print("  [FAIL] %s" % msg)


func _bail(reason: String) -> void:
	checks += EXPECTED_CHECKS
	fails += EXPECTED_CHECKS
	print("  [FAIL] %s" % reason)
	_finish()


func _finish() -> void:
	print("----------------------------------------")
	print("共 %d 项检查，失败 %d 项" % [checks, fails])
	if checks != EXPECTED_CHECKS:
		fails += 1
		print("  [COVERAGE] 实际 %d 项，期望 %d 项" % [checks, EXPECTED_CHECKS])
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, EXPECTED_CHECKS])
	if fails == 0:
		print("DRAG DROP PASS")
	else:
		print("DRAG DROP FAIL")
	quit(0 if fails == 0 else 1)
