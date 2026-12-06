extends SceneTree
## 界面：无目标指令卡能不能真的打出去（走真实拖拽回调）。
##
## 【为什么必须单独验】core 修好「无目标指令可结算」之后，UI 还有第二道门：
## `_on_card_drag_released()` 里只认「拖到单位上」，于是抽牌卡在界面上
## 永远打不出去 —— core 绿、测试绿、玩家打不了牌。
##
## 用法：godot --path . --script res://tools/ui_order_check.gd（不能 headless 才能截图，
## 但断言本身 headless 也成立，preflight 用 headless 跑）

const EXPECTED_CHECKS := 8
var checks := 0
var fails := 0
var _scene = null
var _battle = null


func _initialize() -> void:
	print("========== 界面：无目标指令卡 ==========")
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
	_battle.set("energy", Battle.KREDIT_CAP)
	_battle.set("max_energy", Battle.KREDIT_CAP)

	var cards: Array = DataLoader.load_cards()
	var draw_card: Card = null
	for c in cards:
		if str(c.type) == "order" and str(c.effect) != "":
			var e: Dictionary = _battle.effect_engine.get_effect(str(c.effect))
			if str(e.get("scope", "")) not in ["enemy_unit", "friendly_unit", "ally_unit"]:
				draw_card = c
				break
	_ok(draw_card != null, "[2] 找到一张不需要目标的指令卡")
	if draw_card == null:
		_finish()
		return

	# 塞进手牌（走真实路径：手牌 → 拖拽 → 松手在桌面空白处）
	_battle.hand.append(draw_card)
	_scene.call("_refresh")
	await process_frame
	var idx: int = (_battle.hand as Array).size() - 1
	var hand0: int = (_battle.hand as Array).size()
	var e0: int = int(_battle.energy)
	var log0: int = (_battle.log_lines as Array).size()

	_scene.call("_on_card_drag_started", idx, Vector2(640, 700), MOUSE_BUTTON_LEFT)
	await process_frame
	# 松手在棋盘中央（不在任何单位上）
	_scene.call("_on_card_drag_released", idx, Vector2(640, 300), MOUSE_BUTTON_LEFT)
	await process_frame

	_ok((_battle.hand as Array).size() == hand0 - 1, "[3] 无目标指令真的离开手牌（%d → %d）" % [
		hand0, (_battle.hand as Array).size()])
	_ok(int(_battle.energy) < e0, "[4] 真的扣了指挥点（%d → %d）" % [e0, int(_battle.energy)])
	_ok((_battle.log_lines as Array).size() > log0, "[5] 战报真的增加了（特效结算了）")
	# 弃牌堆里应该是**同一张卡对象**（Card 是按引用比较的），
	# 写成 `not has` 会一直绿 —— 那样这条断言就什么都没验。
	var in_discard: bool = false
	for d in (_battle.discard as Array):
		if d == draw_card:
			in_discard = true
	_ok(in_discard, "[6] 这张卡进了弃牌堆")

	# 反例：需要目标的指令卡拖到空白处必须打不出去
	var need: Card = null
	for c in cards:
		if str(c.type) == "order" and str(c.effect) != "":
			var e2: Dictionary = _battle.effect_engine.get_effect(str(c.effect))
			if str(e2.get("scope", "")) == "enemy_unit":
				need = c
				break
	if need != null:
		_battle.hand.append(need)
		_scene.call("_refresh")
		await process_frame
		var i2: int = (_battle.hand as Array).size() - 1
		var n2: int = (_battle.hand as Array).size()
		_scene.call("_on_card_drag_started", i2, Vector2(640, 700), MOUSE_BUTTON_LEFT)
		await process_frame
		_scene.call("_on_card_drag_released", i2, Vector2(640, 300), MOUSE_BUTTON_LEFT)
		await process_frame
		_ok((_battle.hand as Array).size() == n2, "[7] 需要目标的指令卡拖到空白处打不出去（反例）")
	else:
		_ok(false, "[7] 找不到需要目标的指令卡")

	# 棋盘卫生
	var ghosts := 0
	for line in Board.LINES:
		for u in _battle.board.units_in(line):
			if u != null and u.hp <= 0 and not u.is_hq:
				ghosts += 1
	_ok(ghosts == 0, "[8] 抽检后棋盘没有幽灵单位（%d）" % ghosts)
	_finish()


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
	if checks != EXPECTED_CHECKS:
		fails += 1
		print("[FAIL] 覆盖不完整：实际 %d 项，EXPECTED_CHECKS = %d" % [checks, EXPECTED_CHECKS])
	print("PASS" if fails == 0 else "FAIL")
	quit(0 if fails == 0 else 1)
