extends SceneTree
## 界面长局抽检：完全走 UI 回调，连打 10 个回合，看会不会崩 / 状态会不会坏。
##
## 【为什么需要它】play_smoke 只推 3 个回合，覆盖不到「打到后期」才会出的事：
## 场地槽堆满、反制席堆满、手牌到上限、牌库抽空开始疲劳、AI 一回合出很多张牌。
## 这些在真实游玩里都会遇到，但单测和短冒烟都摸不到。
##
## 用法：godot --headless --path . --script res://tools/ui_long_play.gd
##       （可选 -- --turns 10）

const DEFAULT_TURNS := 10
var checks := 0
var fails := 0
var _scene = null
var _battle = null


func _initialize() -> void:
	var turns := DEFAULT_TURNS
	var args := OS.get_cmdline_user_args()
	for i in range(args.size()):
		if str(args[i]) == "--turns" and i + 1 < args.size():
			turns = int(args[i + 1])
	print("========== 界面长局抽检：%d 回合 ==========" % turns)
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

	var played := 0
	var attacks := 0
	for t in range(turns):
		if _battle.call("is_over"):
			break
		# 玩家回合：能出的牌全出（走真实拖拽回调），出一张就刷新一次
		var state_before := str((_scene.get("turn_ctl")).call("state"))
		if state_before != "player_turn":
			print("  · 第 %d 回合开始时状态是 %s（跳过出牌）" % [t + 1, state_before])
		played += await _play_all_legal()
		# 能打的单位全打一遍
		attacks += await _attack_all()
		# 结束回合 → 把 AI 推完
		_scene.call("_on_end_turn")
		await process_frame
		var guard := 0
		while str((_scene.get("turn_ctl")).call("state")) == "ai_busy" and guard < 400:
			# 必须给正的 delta：_process 里 AI 是按 AI_STEP_INTERVAL 累积推进的，
			# 传 0.0 的话累积器永远不涨，看起来像"AI 卡死"，其实是测试自己的错。
			_scene.call("_process", 1.0)
			await process_frame
			guard += 1
		if guard >= 400:
			_ok(false, "[AI] 第 %d 回合 AI 推不完（卡死）" % (t + 1))
			break
		_check_state("第 %d 回合结束" % (t + 1))

	_ok(played > 0, "[2] 全程至少打出一张牌（%d 张）" % played)
	_ok(attacks > 0, "[3] 全程至少完成一次攻击（%d 次）" % attacks)
	print("  · 出牌 %d 张、攻击 %d 次、最终回合 %d、结果 %s" % [
		played, attacks, int(_battle.get("turn")), str(_battle.call("outcome"))])
	_finish()


## 把当前手牌里所有「打得出去」的都打一遍（真实拖拽路径）。
func _play_all_legal() -> int:
	var count := 0
	var guard := 0
	while guard < 40:
		guard += 1
		var sheet: Dictionary = _battle.call("snapshot")
		var hand: Array = sheet.get("hand", [])
		var done := true
		var before_n: int = hand.size()
		for i in range(hand.size()):
			var card: Card = hand[i]
			if card == null:
				continue
			var target: Unit = null
			if str(card.type) == "order":
				var e: Dictionary = _battle.effect_engine.get_effect(str(card.effect))
				var sc := str(e.get("scope", ""))
				if sc in ["enemy_unit", "friendly_unit", "ally_unit"]:
					var cands: Array = _battle.call("legal_targets", card)
					if cands.is_empty():
						continue
					target = cands[0]
				elif str(card.effect) == "":
					continue
			# 真实的落点：单位/场地拖到我方支援线，指令拖到目标或桌面
			var drop := Vector2(640, 300)
			if card.type == "unit" or card.type == "field":
				drop = _board_center("player_support")
			elif target != null:
				drop = _board_center(_line_of(target))
			_scene.call("_on_card_drag_started", i, Vector2(640, 700), MOUSE_BUTTON_LEFT)
			await process_frame
			_scene.call("_on_card_drag_released", i, drop, MOUSE_BUTTON_LEFT)
			await process_frame
			# 只有手牌真的少了才算「打出去了」——不然这张卡没打出去，
			# 下一轮循环还会看到它，guard 跑满 40 次就把计数刷成假的。
			if (_battle.hand as Array).size() < before_n:
				count += 1
				done = false
			break
		if done:
			break
	return count


func _line_of(u: Unit) -> String:
	var p: Array = _battle.board.position_of(u)
	return str(p[0]) if p.size() == 2 else "front"


func _board_center(line: String) -> Vector2:
	# 用真实布局算落点：cell_rect 给的是 lane 内的局部矩形，
	# 要加上 lane 的 global_position 才是屏幕坐标（_drag_valid 收的是全局坐标）。
	var bv = _scene.get("_board_view")
	if bv != null:
		var lanes: Dictionary = bv.get("_lanes")
		var lane: Control = lanes.get(line)
		if lane != null:
			return lane.global_position + lane.size * 0.5
	return Vector2(640, 300)


func _attack_all() -> int:
	var n := 0
	# 先把支援线的单位推去前线：地面单位只有相邻线能打，不推过去永远攻击 0 次。
	for u in _battle.board.units_in("player_support"):
		if u == null or u.is_hq or not u.can_move():
			continue
		_scene.call("_on_unit_clicked", u)
		await process_frame
		_scene.call("_on_lane_clicked", "front")
		await process_frame
	for line in Board.LINES:
		for u in _battle.board.units_in(line):
			if u == null or u.owner != "player" or u.is_hq:
				continue
			var tgts: Array = _battle.call("legal_attacks", u)
			if tgts.is_empty():
				continue
			_scene.call("_on_unit_clicked", u)
			await process_frame
			_scene.call("_on_unit_clicked", tgts[0])
			await process_frame
			n += 1
	return n


func _check_state(tag: String) -> void:
	var ghosts := 0
	var bad := 0
	for line in Board.LINES:
		for u in _battle.board.units_in(line):
			if u == null:
				continue
			if u.hp <= 0 and not u.is_hq:
				ghosts += 1
			if is_nan(float(u.hp)) or is_nan(float(u.attack)):
				bad += 1
	_ok(ghosts == 0, "%s：棋盘无幽灵单位（%d）" % [tag, ghosts])
	_ok(bad == 0, "%s：无数值 NaN（%d）" % [tag, bad])
	_ok((_battle.hand as Array).size() <= Battle.MAX_HAND, "%s：手牌不超上限（%d/%d）" % [
		tag, (_battle.hand as Array).size(), Battle.MAX_HAND])
	_ok(int(_battle.energy) >= 0 and int(_battle.energy) <= Battle.KREDIT_CAP,
		"%s：指挥点在 0~%d（%d）" % [tag, Battle.KREDIT_CAP, int(_battle.energy)])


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
	print("CHECKS=%d FAILS=%d" % [checks, fails])
	print("PASS" if fails == 0 else "FAIL")
	quit(0 if fails == 0 else 1)
