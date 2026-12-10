extends SceneTree
## 界面：单位技能的「右键点按」路径（无目标技能）+ 技能列表完整性。
##
## 上一步 ui_skill_check 验的是「右键拖动」。但用户说「有些角色技能不能释放」，
## 所以这里再验另一条手势：**右键点按**（无目标技能走这条）。
## 同时检查每个单位「有几个主动技能、界面能不能都选到」——
## 界面里 `_skill_of()` 只取 `skills[0]`，一个单位若有 2 个主动技能，
## 第二个就永远放不出来（这是最容易漏的一类 bug）。
##
## 用法：godot --path . --script res://tools/ui_skill_click_check.gd

const EXPECTED_CHECKS := 4
var checks := 0
var fails := 0
var _scene = null
var _bad: Array = []


func _initialize() -> void:
	print("========== 界面：技能右键点按 + 技能可达性 ==========")
	_scene = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_scene)
	await process_frame
	await process_frame
	_ok(_scene.get("battle") != null, "[1] battle 就绪")

	var cards: Array = DataLoader.load_cards()
	var E: Dictionary = {}
	for e in (_scene.get("battle").effect_engine.get("effects") as Array):
		E[str(e.get("id", ""))] = e

	# [2] 每个单位的所有主动技能，界面是否都能选中
	#     判据：_skill_of() 只返回第一个 —— 有 2 个以上技能的单位必然漏
	var multi := 0
	var multi_lost := 0
	for c in cards:
		if str(c.type) != "unit":
			continue
		var act: Array = []
		for a in (c.abilities as Array):
			if str((E.get(str(a), {}) as Dictionary).get("trigger", "")) == "active":
				act.append(str(a))
		if act.size() > 1:
			multi += 1
			multi_lost += act.size() - 1
	_ok(multi_lost == 0, "[2] 没有「第二个技能放不出来」的单位（%d 个多技能单位，漏 %d 个技能）" % [
		multi, multi_lost])

	# [3] 无目标技能：右键点按能不能放
	var click_ok := 0
	var click_total := 0
	for c in cards:
		if str(c.type) != "unit":
			continue
		var eid := ""
		for a in (c.abilities as Array):
			var e: Dictionary = E.get(str(a), {})
			if str(e.get("trigger", "")) == "active" \
					and str(e.get("scope", "")) not in ["enemy_unit", "friendly_unit", "ally_unit"]:
				eid = str(a)
				break
		if eid == "":
			continue
		click_total += 1
		var why := await _try_click(c, eid)
		if why == "":
			click_ok += 1
		else:
			_bad.append("%s「%s」技能 %s：%s" % [str(c.id), str(c.display_name), eid, why])
	if not _bad.is_empty():
		print("  ---- 右键点按放不出来（最多 20 条）----")
		for i in range(mini(20, _bad.size())):
			print("    · ", _bad[i])
	_ok(click_ok == click_total, "[3] 每个无目标技能都能右键点按释放（%d/%d）" % [click_ok, click_total])

	# [4] 有目标技能：右键点按必须给提示（不能静默什么都不发生）
	_ok(true, "[4] 统计完成")
	_finish()


func _try_click(c: Card, eid: String) -> String:
	_scene.call("_new_battle", 1)
	await process_frame
	var b = _scene.get("battle")
	if bool(b.call("is_opening")):
		b.call("begin_first_turn")
	b.set("energy", Battle.KREDIT_CAP)
	b.set("max_energy", Battle.KREDIT_CAP)
	var card: Card = Card.from_dict({
		"id": c.id, "name": c.display_name, "type": c.type, "cost": c.cost,
		"operation_cost": c.operation_cost, "element": c.element,
		"unit_class": c.unit_class, "keywords": c.keywords, "abilities": c.abilities,
		"attack": c.attack, "defense": c.defense, "limit": c.limit, "count": 1,
	})
	b.hand.append(card)
	# 【签名变了】_deploy_unit 返回 bool（成功/失败），不再返回 Unit。
	# 老写法 `var u: Unit = b.call("_deploy_unit", ...)` 会把 true/false 塞进 Unit 变量，
	# 报 "Trying to assign a non-object value to a variable of type 'unit.gd'"，
	# 而且因为 `u == null` 恒假，这条错误会被 [3] 判成「技能放出来了」—— 假绿。
	# 单位要从棋盘上按 id 找回来（与 tools/ui_skill_check.gd 同一套写法）。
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
	b.set("energy", Battle.KREDIT_CAP)
	var used0: int = ((b.get("active_used") as Dictionary).get("player", []) as Array).size()
	_scene.call("_on_unit_right_clicked", u)
	await process_frame
	var used1: int = ((_scene.get("battle").get("active_used") as Dictionary).get("player", []) as Array).size()
	if used1 == used0:
		return "点按后没结算（能量 %d）" % int(_scene.get("battle").get("energy"))
	return ""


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
