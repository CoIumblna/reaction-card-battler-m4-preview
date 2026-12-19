extends SceneTree
## 界面：每个单位技能的「右键拖动」路径能不能真的放出来。
##
## 用户报「有些角色技能不能释放」。core 侧 unit_audit 已经证明 97 个主动技能
## 调 use_unit_active 全都能成功 —— 所以问题只可能在界面这一层。
## 这里就模拟真实手势：右键按住单位 → 拖到合法目标上 → 松手，
## 然后检查 active_used 里有没有记上、能量有没有扣。
##
## 用法：godot --path . --script res://tools/ui_skill_check.gd
## 输出每个失败的卡 id + 原因，方便一次性修完。

const EXPECTED_CHECKS := 3
var checks := 0
var fails := 0
var _scene = null
var _battle = null
var _bad: Array = []


func _initialize() -> void:
	print("========== 界面：单位技能释放路径 ==========")
	_scene = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_scene)
	await process_frame
	await process_frame
	_battle = _scene.get("battle")
	_ok(_battle != null, "[1] battle 就绪")
	if _battle == null:
		_finish()
		return
	if bool(_battle.call("is_opening")):
		_battle.call("begin_first_turn")

	var cards: Array = DataLoader.load_cards()
	var total := 0
	var ok_n := 0
	var no_skill := 0
	for c in cards:
		if str(c.type) != "unit":
			continue
		var ids: Array = []
		for a in (c.abilities as Array):
			var e: Dictionary = _battle.effect_engine.get_effect(str(a))
			if str(e.get("trigger", "")) == "active":
				ids.append(str(a))
		if ids.is_empty():
			no_skill += 1
			continue
		total += 1
		var why := await _try_one(c, ids[0])
		if why == "":
			ok_n += 1
		else:
			_bad.append("%s「%s」：%s" % [str(c.id), str(c.display_name), why])

	print("  · 有主动技能的单位 %d 张，界面能放出 %d 张" % [total, ok_n])
	if not _bad.is_empty():
		print("  ---- 放不出来（最多 25 条）----")
		for i in range(mini(25, _bad.size())):
			print("    · ", _bad[i])
	_ok(ok_n == total, "[2] 每个单位技能都能通过右键拖动释放（%d/%d）" % [ok_n, total])
	_ok(true, "[3] 统计完成（无技能单位 %d 张）" % no_skill)
	_finish()


## 返回 "" 表示成功，否则返回失败原因。
func _try_one(c: Card, eid: String) -> String:
	# 每张卡都重开一局，避免互相污染（能量/已用表/场上单位）
	_scene.call("_new_battle", 1)
	await process_frame
	var b = _scene.get("battle")
	if bool(b.call("is_opening")):
		b.call("begin_first_turn")
	b.set("energy", Battle.KREDIT_CAP)
	b.set("max_energy", Battle.KREDIT_CAP)

	# 【靶子必须自己造】开局对面场上**只有总部**（`_new_battle` 不会预先给敌人上兵）。
	# 之前这里直接去找 enemy 的非总部单位，于是所有 scope=enemy_unit 的技能都报
	# 「找不到合法目标」——那是测试没摆靶，不是界面放不出技能（16/67 全假红）。
	# 靶子给高攻（9）+ 高防（99）：既不会被 execute（阈值 ≤2）秒掉，
	# 也不会被 bounce 送回手牌，还能扛住大部分指向伤害。
	var _dummy = Card.from_dict({"id": "t_skill_dummy", "name": "训练靶", "type": "unit",
		"cost": 0, "attack": 9, "defense": 99, "element": "none", "nation": "none"})
	_dummy.cost = 0
	b.set("enemy_energy", Battle.KREDIT_CAP)
	b.call("_deploy_unit", _dummy, "enemy", 0)

	var e: Dictionary = b.effect_engine.get_effect(eid)
	var scope := str(e.get("scope", ""))

	# 把这张单位卡直接放上场（不经过抽牌，免得牌库不够）
	var card: Card = Card.from_dict(_dict_of(c))
	b.hand.append(card)
	_scene.call("_refresh")
	# 找一个空位部署
	# 【签名变了】_deploy_unit 返回 bool（成功/失败），不再返回 Unit。
	# 老写法 `var u: Unit = b.call("_deploy_unit", ...)` 会把 true/false 塞进 Unit 变量，
	# 报 "Trying to assign a non-object value to a variable of type 'unit.gd'"。
	# 单位要从棋盘上按 id 找回来。
	var ok: bool = b.call("_deploy_unit", card, "player")
	if not ok:
		return "部署失败（费用 %d / 能量 %d）" % [int(card.cost), int(b.energy)]
	var u: Unit = null
	for line in Board.LINES:
		for x in b.board.units_in(line):
			if x != null and x.owner == "player" and not x.is_hq and str(x.id) == str(card.id):
				u = x
				break
		if u != null:
			break
	if u == null:
		return "部署成功但棋盘上找不到该单位"
	_scene.call("_refresh")
	await process_frame

	b.set("energy", Battle.KREDIT_CAP)
	var used0: int = ((b.get("active_used") as Dictionary).get("player", []) as Array).size()

	# 目标：需要指人的技能就找个合法目标，否则随便给 null
	var tgt: Unit = null
	if scope in ["enemy_unit", "friendly_unit", "ally_unit"]:
		if scope == "enemy_unit":
			for line in Board.LINES:
				for x in b.board.units_in(line):
					if x != null and x.owner == "enemy" and not x.is_hq and x.hp > 0:
						tgt = x
						break
				if tgt != null:
					break
		else:
			for line in Board.LINES:
				for x in b.board.units_in(line):
					if x != null and x.owner == "player" and not x.is_hq and x != u and x.hp > 0:
						tgt = x
						break
				if tgt != null:
					break
			# 【自己也是合法友方目标】core 的 _scope_ok("friendly_unit") 只判 owner，
			# 不排除施法者本人 —— 很多技能（刻晴/嘉明/基尼奇/魈）就是「强化自己」。
			# 旧测试强制找「别的友军」，场上只有自己时报「找不到合法目标」，
			# 误判成界面放不出技能。
			if tgt == null:
				tgt = u
		if tgt == null:
			return "找不到合法目标（scope=%s）" % scope

	# 真实手势：右键按住单位 → 拖到目标 → 松手
	var from := _center_of(u)
	var to := from + Vector2(140, -80) if tgt == null else _center_of(tgt)
	_scene.call("_on_drag_started", u, from, MOUSE_BUTTON_RIGHT)
	await process_frame
	if str(_scene.get("_drag_kind")) != "skill":
		return "右键拖动没进入技能模式（_drag_kind=%s，技能列表 %d 个）" % [
			str(_scene.get("_drag_kind")), (b.call("active_skills_of", u) as Array).size()]
	_scene.call("_on_drag_moved", to, MOUSE_BUTTON_RIGHT)
	await process_frame
	var valid: bool = bool(_scene.call("_drag_valid", to))
	_scene.call("_on_drag_released", to, MOUSE_BUTTON_RIGHT)
	await process_frame
	var used1: int = ((_scene.get("battle").get("active_used") as Dictionary).get("player", []) as Array).size()
	if used1 == used0:
		return "松手后技能没结算（%s / %s / 落点合法=%s，能量 %d，费用 %d）" % [
			str(card.id), str(card.display_name), str(valid), int(_scene.get("battle").get("energy")), int(e.get("cost", 0))]
	return ""


func _dict_of(c: Card) -> Dictionary:
	return {
		"id": c.id, "name": c.display_name, "type": c.type, "cost": c.cost,
		"operation_cost": c.operation_cost, "element": c.element,
		"unit_class": c.unit_class, "keywords": c.keywords, "abilities": c.abilities,
		"attack": c.attack, "defense": c.defense, "limit": c.limit, "count": 1,
	}


func _center_of(u: Unit) -> Vector2:
	var bv = _scene.get("_board_view")
	var p: Array = _scene.get("battle").board.position_of(u)
	if p.size() != 2 or bv == null:
		return Vector2(640, 400)
	var hit: Vector2 = bv.call("unit_center", u, (_scene.get("battle").call("snapshot")).get("lines", {}))
	if hit != Vector2.ZERO:
		return hit
	return Vector2(640, 400)


func _ok(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  [ok]   ", msg)
	else:
		fails += 1
		print("  [FAIL] ", msg)


func _finish() -> void:
	print("---------------------------------------")
	print("共 %d 项检查，失败 %d 项" % [checks, fails])
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, EXPECTED_CHECKS])
	print("PASS" if fails == 0 else "FAIL")
	quit(0 if fails == 0 else 1)
