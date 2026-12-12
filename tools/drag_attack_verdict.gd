extends SceneTree
## 决定性验证：**用真实鼠标事件**把单位拖到敌方单位上，看 _attack 和特效有没有真的发生。
##
## 为什么要把局面「摆好」再测：
##   用户的核心质疑是「拖动这个手势本身触发不了特效」。
##   如果连局面都要靠打若干回合攒出来，噪音太多（AI 会把单位解掉、能量不够、
##   单位当回合不能攻击……），结论就永远说不清。
##   所以这里用 core 的公开接口摆好一个「双方各有一个能攻击的单位」的局面，
##   然后**唯一用真实鼠标做的事就是拖动** —— 这正是要验证的那一环。
##
## 用法：Godot --path . --script res://tools/drag_attack_verdict.gd
## 末行 CHECKS=n FAILS=m EXPECTED=n

const EXPECTED_CHECKS := 8

var checks := 0
var fails := 0


func _initialize() -> void:
	print("========== 真实鼠标拖拽攻击 · 决定性验证 ==========")
	GameState.selected_deck = "res://data/decks/player_deck.json"
	GameState.seed_value = 20260101
	change_scene_to_file("res://scenes/battle.tscn")
	await _f(8)
	await _run()
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, EXPECTED_CHECKS])
	quit(0 if fails == 0 else 1)


func _ok(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		fails += 1
		print("  FAIL  ", msg)
	else:
		print("  ok    ", msg)


func _f(n: int) -> void:
	for i in range(n):
		await process_frame


func _btn(pos: Vector2, pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = pressed
	e.position = pos
	e.global_position = pos
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func _move(pos: Vector2, held: bool = true) -> void:
	var e := InputEventMouseMotion.new()
	e.position = pos
	e.global_position = pos
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	e.relative = Vector2.ZERO
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func _shot(name: String) -> void:
	var img: Image = root.get_texture().get_image()
	if img != null:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://logs/port"))
		img.save_png("logs/port/%s.png" % name)


func _run() -> void:
	var sc := current_scene
	var battle = sc.get("battle")
	var lay = sc.get("_fx_layer")
	var bv = sc.get("_board_view")
	var tc = sc.get("turn_ctl")
	_ok(battle != null and lay != null and bv != null, "[0] 组件就绪")
	if battle == null:
		return
	if bool(battle.call("is_opening")):
		battle.call("begin_first_turn")
	# 关掉 AI：本测试只验证「拖动 → 结算 → 特效」这条 UI 链路，
	# 不希望 AI 在测量窗口里插进来打乱单位位置。
	battle.set("ai_sides", {"player": false, "enemy": false})
	# 等玩家回合（AI 关掉后 state 会稳定在 player_turn）
	var t_end := Time.get_ticks_msec() + 15000
	while Time.get_ticks_msec() < t_end and str(tc.call("state")) != "player_turn":
		await _f(2)
	_ok(str(tc.call("state")) == "player_turn", "[1] 处于玩家回合")

	# ---- 摆局面：我方 1 个可攻击单位、敌方 1 个靶子。
	# 用 core 的公开接口（board.place），不碰任何 UI 内部结构。
	battle.set("energy", 30)
	battle.set("max_energy", 30)
	_ok(true, "[2] 局面准备就绪")

	# 直接 Unit.from_dict 造两个真实单位（和所有单测同一套构造方式，
	# 字段齐全、不会在结算里因为缺字段崩）。兵种用 fighter 保证能跨越阵线攻击。
	var mine: Unit = Unit.from_dict({
		"id": "test_atk", "name": "测试攻击者", "hp": 200, "attack": 12,
		"owner": "player", "unit_class": "fighter", "element": "fire",
	})
	var foe: Unit = Unit.from_dict({
		"id": "test_def", "name": "测试靶子", "hp": 200, "attack": 1,
		"owner": "enemy", "unit_class": "fighter", "element": "water",
	})
	_ok(mine != null and foe != null, "[3] 造出测试单位")

	var board = battle.get("board")
	# 【0 号格是总部】支援线的 HQ 固定占 0 号格，place(…,0) 会因为「格子被占」失败。
	# 单位要从 1 号格开始放（这就是之前 place 静默返回 false、单位没上场的原因）。
	_ok(board.place(mine, "player_support", 1), "[3b] 我方单位放上 support 1 号格")
	# 敌方支援线 1 号格可能已经被 AI 先手放的兵占了 —— 那就直接用那个兵当靶子，
	# 不新放。这更贴近真实局面（AI 真的会在场上放兵）。
	var foe_placed: bool = board.place(foe, "enemy_support", 2)
	if not foe_placed:
		var existing: Array = board.units_in("enemy_support")
		for u in existing:
			if u != null and not u.is_hq:
				foe = u
				foe.hp = 200
				foe.max_hp = 200
				foe_placed = true
				print("  敌方 1 号格已被占，改用场上已有的 %s 当靶子" % foe.display_name)
				break
	_ok(foe_placed, "[3c] 敌方靶子就位（%s）" % foe.display_name)
	# 新上场的单位有召唤失调（block_actions 会被打），这里恢复成「本回合就能打」
	mine.has_attacked = false
	mine.has_moved = false
	mine.attack_count = 0
	sc.call("_refresh")
	await _f(4)
	_shot("20_posed")

	var lines: Dictionary = battle.call("snapshot").get("lines", {})
	var from: Vector2 = bv.call("unit_center", mine, lines)
	var to: Vector2 = bv.call("unit_center", foe, lines)
	print("  我方 %s @ %s   敌方 %s @ %s" % [mine.display_name, str(from), foe.display_name, str(to)])
	_ok(from != Vector2.ZERO and to != Vector2.ZERO, "[4] 双方坐标可取")

	var legal: Array = battle.call("legal_attacks", mine)
	_ok(legal.has(foe), "[5] core 认定这一对合法（legal_attacks 含目标，共 %d 个）" % legal.size())
	if not legal.has(foe):
		for u in legal:
			print("    合法目标: ", u.display_name)
		return

	# ---- 真实鼠标拖拽
	var fx0 := (lay as Node).get_child_count()
	var hp0 := int(foe.hp)
	_move(from, false)
	await _f(1)
	_btn(from, true)
	await _f(3)
	print("  按下后 _drag_kind='%s'" % str(sc.get("_drag_kind")))
	for i in range(1, 13):
		_move(from.lerp(to, float(i) / 12.0), true)
		await _f(1)
	await _f(3)
	_shot("21_attack_dragging")
	print("  拖到目标后 _drag_kind='%s' 箭头可见=%s" % [
		str(sc.get("_drag_kind")), str((sc.get("_drag_layer") as Control).visible)])
	_btn(to, false)
	await _f(2)
	var fx1 := (lay as Node).get_child_count()
	_shot("22_attack_hit")
	print("  松手：fx %d → %d，目标 hp %d → %d" % [fx0, fx1, hp0, int(foe.hp)])
	_ok(int(foe.hp) < hp0, "[6] 攻击真的结算了（目标 hp %d → %d）" % [hp0, int(foe.hp)])
	_ok(fx1 > fx0, "[7] 松手瞬间出现特效节点（%d → %d）" % [fx0, fx1])

	var left := await _settle(lay)
	_ok(left == 0, "[8] 攻击演出收干净（残留 %d）" % left)


func _make_unit_card(tbl, cls: String):
	# 直接从 cards.json 里捞一张该兵种的单位卡，保证字段齐全
	if tbl == null:
		return null
	for c in tbl.values() if tbl is Dictionary else []:
		if c is Card and str(c.type) == "unit" and str(c.unit_class) == cls:
			return (c as Card).duplicate_card() if (c as Card).has_method("duplicate_card") else c
	# 退路：随便一张单位卡
	if tbl is Dictionary:
		for c in tbl.values():
			if c is Card and str(c.type) == "unit":
				return c
	return null


func _settle(lay) -> int:
	var t0 := Time.get_ticks_msec()
	var zero := 0
	while true:
		await _f(1)
		if (lay as Node).get_child_count() <= 0:
			zero += 1
			if zero >= 4:
				return 0
		else:
			zero = 0
		if Time.get_ticks_msec() - t0 > 6000:
			return (lay as Node).get_child_count()
	return 0
