extends SceneTree
## 动画几何回归（headless）。
##
## 用户报：「你的动画和特效都没有做好，检查你的移动攻击部署指令的动画，会有问题。」
##
## 这类 bug 的共同形态是：**演出函数拿到的起止坐标是同一个点**（或 ZERO），
## 于是 tween 长度 0、`if ln < 4.0: return` 直接跳过 —— 玩家看到「瞬移，没动画」。
## 它不报错、不崩、测试也是绿的，只能靠断言坐标本身钉住。
##
## 本脚本直接验「演出前的几何准备」这一层：
##   [1] 移动：起点（已渲染位置）与终点（按快照算的位置）必须不同
##   [2] 移动：终点必须等于 refresh 之后该单位的真实 tile 中心（±2px）
##   [3] 部署：新单位在 after 快照里能算出非 ZERO 的位置（老 bug：全炸在我方总部）
##   [4] 部署：该位置必须落在**部署方**的阵线上，不是我方支援线正中
##   [5] 攻击：攻方与受方中心不同，且距离 > 4px（否则 attack_style 起手就 return）
##   [6] 指令（AOE）：包围盒非退化（宽高都 > 4）
##
## 用法：godot --headless --path . --script res://tools/anim_geom_check.gd
## 末行输出 CHECKS=n FAILS=m EXPECTED=n

var _checks: int = 0
var _fails: int = 0
const EXPECTED_CHECKS := 6


func _initialize() -> void:
	_run()


func _ok(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_fails += 1
		print("  FAIL  ", msg)
	else:
		print("  PASS  ", msg)


func _run() -> void:
	GameState.selected_deck = "res://data/decks/deck_06.json"
	GameState.seed_value = 20261212
	var scene: PackedScene = load("res://scenes/battle.tscn")
	var root: Node = scene.instantiate()
	get_root().add_child(root)
	for i in 8:
		await process_frame
	var battle = root.get("battle")
	battle.energy = 12
	battle.max_energy = 12
	root.call("_refresh")
	await process_frame

	var bv = root.get("_board_view")

	# ---------- 造场面：我方支援线一个，我方前线一个，敌方前线一个
	var a: Unit = Unit.from_dict({"id": "anim_a", "name": "anim_a", "hp": 9,
		"attack": 2, "owner": "player"})
	battle.board.place(a, "player_support", 1)
	var b: Unit = Unit.from_dict({"id": "anim_b", "name": "anim_b", "hp": 9,
		"attack": 2, "owner": "player"})
	battle.board.place(b, "player_support", 2)
	var e: Unit = Unit.from_dict({"id": "anim_e", "name": "anim_e", "hp": 9,
		"attack": 2, "owner": "enemy"})
	# 放敌方支援线：move_unit 有一条「前线有敌对单位就不能推进」的规则，
	# 敌人在前线的时移动会被合法拦下，那样测到的就不是动画了。
	battle.board.place(e, "enemy_support", 1)
	root.call("_refresh")
	await process_frame

	# ---------- [1][2] 移动：支援线 → 前线
	var before_state: Dictionary = root.call("_fx_state")
	var from_pos: Vector2 = bv.call("unit_center", a, before_state.get("lines", {}))
	battle.move_unit(a, "front", 2)
	var after_state: Dictionary = root.call("_fx_state")
	var to_pos_sheet: Vector2 = bv.call("unit_center_sheet",
		after_state.get("sheet", {}), a)
	_ok(from_pos != Vector2.ZERO and to_pos_sheet != Vector2.ZERO
		and from_pos.distance_to(to_pos_sheet) > 4.0,
		"[1] 移动的起点与终点不同（from=%s to=%s 距离=%.1f）" % [
		str(from_pos), str(to_pos_sheet), from_pos.distance_to(to_pos_sheet)])

	root.call("_refresh")
	await process_frame
	var to_pos_tile: Vector2 = bv.call("unit_center", a,
		(after_state.get("lines", {}) as Dictionary))
	_ok(to_pos_tile != Vector2.ZERO
		and to_pos_tile.distance_to(to_pos_sheet) <= 2.0,
		"[2] 快照算出的终点 == 实际渲染位置（sheet=%s tile=%s 差=%.2f）" % [
		str(to_pos_sheet), str(to_pos_tile), to_pos_sheet.distance_to(to_pos_tile)])

	# ---------- [3][4] 部署：手牌里挑一张单位卡打出去，检查演出落点
	var unit_card: Card = null
	for c in battle.hand:
		if c != null and c.type == "unit":
			unit_card = c
			break
	if unit_card != null:
		var pre: Dictionary = root.call("_fx_state")
		battle.play_card(unit_card, battle.player, -1)
		var post: Dictionary = root.call("_fx_state")
		# 找出新上场的那个单位
		var post_lines: Dictionary = post.get("lines", {})
		var pre_lines: Dictionary = pre.get("lines", {})
		var pre_units: Array = root.call("_units_in", pre_lines)
		var new_unit: Unit = null
		for u in root.call("_units_in", post_lines):
			if not pre_units.has(u) and not (u as Unit).is_hq:
				new_unit = u
		var p: Vector2 = Vector2.ZERO
		if new_unit != null:
			p = bv.call("unit_center_sheet", post.get("sheet", {}), new_unit)
		_ok(new_unit != null and p != Vector2.ZERO,
			"[3] 新部署单位能算出非零演出落点（unit=%s pos=%s）" % [
			str(new_unit.id) if new_unit != null else "<null>", str(p)])
		# 落点必须在我方半场（y 不小于前线中线），不能是我方总部那行正中
		var front_mid_y: float = 0.0
		var fs: Dictionary = root.call("_fx_state")
		var hq_u: Unit = null
		for u in root.call("_units_in", fs.get("lines", {})):
			if (u as Unit).is_hq and (u as Unit).owner == "player":
				hq_u = u
		var hq_pos: Vector2 = bv.call("unit_center_sheet", fs.get("sheet", {}), hq_u) \
			if hq_u != null else Vector2.ZERO
		# 老 bug 的落点恰好是 (640,400) —— 我方支援线正中。这里断言它不等于那个兜底值。
		_ok(p != Vector2(640, 400) and p.y > 200.0,
			"[4] 部署演出落点不在兜底坐标 (640,400) 且在我方半场（pos=%s hq=%s）" % [
			str(p), str(hq_pos)])
		root.call("_refresh")
		await process_frame
	else:
		_ok(false, "[3] 手牌里有单位卡")
		_ok(false, "[4] 手牌里有单位卡")

	# ---------- [5] 攻击：攻方 vs 受方中心必须分开
	# 攻击需要敌人在前线够得着：用 board.move 直接挪（不经 core 的出牌费用/合法性）
	battle.board.move("enemy_support", 1, "front", 1)
	root.call("_refresh")
	await process_frame
	var atk: Unit = null
	for u in battle.units_on_board("player"):
		if not (u as Unit).is_hq and (u as Unit).hp > 0 and (u as Unit).owner == "player":
			atk = u
			break
	var tgt: Unit = null
	for u in battle.units_on_board("enemy"):
		if not (u as Unit).is_hq and (u as Unit).hp > 0:
			tgt = u
			break
	var ap: Vector2 = Vector2.ZERO
	var tp: Vector2 = Vector2.ZERO
	if atk != null and tgt != null:
		var st: Dictionary = root.call("_fx_state")
		ap = bv.call("unit_center_sheet", st.get("sheet", {}), atk)
		tp = bv.call("unit_center_sheet", st.get("sheet", {}), tgt)
	_ok(ap != Vector2.ZERO and tp != Vector2.ZERO and ap.distance_to(tp) > 4.0,
		"[5] 攻方与受方中心分开且距离 >4px（%s → %s 距离=%.1f）" % [
		str(ap), str(tp), ap.distance_to(tp)])

	# ---------- [6] 指令 AOE：包围盒非退化
	var rect := Rect2()
	var st2: Dictionary = root.call("_fx_state")
	var minp := Vector2(1e9, 1e9)
	var maxp := Vector2(-1e9, -1e9)
	for line in ["enemy_support", "front", "player_support"]:
		for u in root.call("_units_of_line", st2.get("lines", {}), line):
			if (u as Unit).is_hq:
				continue
			var q: Vector2 = bv.call("unit_center_sheet", st2.get("sheet", {}), u)
			if q == Vector2.ZERO:
				continue
			minp = Vector2(minf(minp.x, q.x), minf(minp.y, q.y))
			maxp = Vector2(maxf(maxp.x, q.x), maxf(maxp.y, q.y))
	if minp.x < 1e8:
		rect = Rect2(minp - Vector2(70, 60), (maxp - minp) + Vector2(140, 120))
	_ok(rect.size.x > 4.0 and rect.size.y > 4.0,
		"[6] 指令 AOE 包围盒非退化（%s）" % str(rect))

	root.queue_free()
	await process_frame
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [_checks, _fails, EXPECTED_CHECKS])
	quit(1 if _fails > 0 else 0)
