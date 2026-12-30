extends "res://tests/lib/test_base.gd"
## 第三十七轮·动画遗留 的回归测试（新）。
##
## 覆盖三条遗留：
##   1) card_fly 接进真对局出牌路径：静态接线 + 运行时（手牌中心 → 单位落点 / 指令展示窗中心；
##      出牌失败、动画关闭都不播；一次出牌只播一次）
##   2) special_damage 的致命一击飘字改读 UiText：fx_crit_fmt 中英各一份，不再写死 "!%d"
##   3) board_view._motion：tile 被复用给另一个单位时旧动作作废并归位（不把偏移带给新单位）；
##      同一 tile 重入动作不累计漂移；线变短回收 tile 时动作账一并清掉
##
## 运行：godot --headless --path . --script res://tests/fx_leftover_test.gd

const EXPECTED_CHECKS := 43
const ANIM_PATH := "res://src/ui/battle_anim.gd"
const FX_EFFECTS_PATH := "res://src/ui/fx_effects.gd"
const FX_LAYER_PATH := "res://src/ui/fx_layer.gd"
const BOARD_VIEW_PATH := "res://src/ui/board_view.gd"
const UI_TEXT_PATH := "res://data/tables/ui_text.json"

var _scene: Control = null
var _battle = null
var _layer: Control = null
var _hand_view: Control = null
var _bv = null
var _fx_obj = null


func _initialize() -> void:
	print("========== 第三十七轮·动画遗留（fx_leftover）测试 ==========")
	_static_checks()
	await _setup_scene()
	if _battle == null:
		_bail("battle.tscn 未就绪（_battle == null）")
		return
	await _test_unit_card_fly()
	await _test_order_card_fly()
	await _test_failed_play_no_fly()
	await _test_fx_disabled_no_fly()
	await _test_motion_reuse_and_reentry()
	await _test_special_damage_text_i18n()
	_finish()


## 场景起不来时把剩余应执行项全部记失败（保证 COVERAGE 账目清楚）。
func _bail(reason: String) -> void:
	printerr("  [FAIL] %s" % reason)
	var expected := _expected_checks()
	while checks < expected:
		checks += 1
		failures += 1
	_finish()


# ================================================================ 静态接线 / 文案表
func _static_checks() -> void:
	var anim_src: String = FileAccess.get_file_as_string(ANIM_PATH)
	var fx_src: String = FileAccess.get_file_as_string(FX_EFFECTS_PATH)
	var layer_src: String = FileAccess.get_file_as_string(FX_LAYER_PATH)
	var board_src: String = FileAccess.get_file_as_string(BOARD_VIEW_PATH)

	_check(anim_src.contains("func _play_card_fly("), "[1] battle_anim 新增 _play_card_fly")
	_check(anim_src.contains("_play_card_fly(card, before, after, fly_from)"),
		"[2] _play 在 core 结算 / 动画对账之后调 _play_card_fly")
	_check(anim_src.contains("call(\"card_fly\""), "[3] battle_anim 真对局路径 call(\"card_fly\")")
	_check(anim_src.contains("func _hand_card_fx_pos("), "[4] battle_anim 从手牌节点取起点（_hand_card_fx_pos）")
	_check(layer_src.contains("func card_fly(from: Vector2, to: Vector2, color: Color) -> void:")
		and layer_src.contains("super.card_fly(from, to, color)"),
		"[5] fx_layer.card_fly 的 thin delegate 签名 / 转发保持原样")

	_check(fx_src.contains("UiText.tf(\"fx_crit_fmt\""), "[6] special_damage 飘字改读 UiText.tf(\"fx_crit_fmt\", ...)")
	_check(not fx_src.contains("\"!%d\" % amount"), "[7] fx_effects 不再写死 \"!%d\" % amount")

	var ut: Dictionary = DataLoader.load_json(UI_TEXT_PATH)
	var zh: Dictionary = ut.get("texts", {})
	var en: Dictionary = ut.get("texts_en", {})
	_check(str(zh.get("fx_crit_fmt", "")) == "暴击 %d", "[8] ui_text.texts.fx_crit_fmt = 暴击 %%d（实际 %s）" % str(zh.get("fx_crit_fmt", "")))
	_check(str(en.get("fx_crit_fmt", "")) == "CRIT %d" and str(en.get("fx_crit_fmt", "")) != str(zh.get("fx_crit_fmt", "")),
		"[9] ui_text.texts_en.fx_crit_fmt = CRIT %%d 且与中文不同（实际 %s）" % str(en.get("fx_crit_fmt", "")))
	_check(int(ut.get("schema_version", 0)) >= 16, "[10] ui_text.schema_version 已 bump（%s）" % str(ut.get("schema_version", "")))

	_check(board_src.contains("func _clear_motion(") and board_src.contains("_motion_tw"),
		"[11] board_view 有 _clear_motion / _motion_tw 动作补间账")
	var s0 := board_src.find("func _slide_to(")
	var s1 := board_src.find("func _stop_slide(")
	var slide_body: String = board_src.substr(s0, maxi(s1 - s0, 0))
	_check(slide_body.contains("if was_known:") and slide_body.contains("_clear_motion(t)"),
		"[12] _slide_to：让路只让给同一单位（was_known），换人时先 _clear_motion(t) 再落位")
	var r0 := board_src.find("func _render_line(")
	var r1 := board_src.find("func _hq_of_line(")
	var render_body: String = board_src.substr(r0, maxi(r1 - r0, 0))
	_check(render_body.contains("_clear_motion(t)"), "[13] _render_line 回收 tile（线变短）时清掉动作账")


# ================================================================ 运行时 setup
func _setup_scene() -> void:
	GameState.story_chapter = ""
	GameState.tutorial_deck = ""
	GameState.selected_deck = "res://data/decks/deck_01.json"
	GameState.selected_level = 0
	GameState.deck_locked = true
	GameState.seed_locked = true
	GameState.seed_value = 20261229
	_scene = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_scene)
	await process_frame
	await process_frame
	_battle = _scene.get("battle")
	if _battle == null:
		return
	if bool(_battle.call("is_opening")):
		_scene.call("_confirm_mulligan")
	await process_frame
	_scene.call("_refresh")
	await process_frame
	_battle.set("energy", 99)
	_battle.set("max_energy", 99)
	_scene.call("_refresh")
	await process_frame
	_layer = _scene.get("_fx_layer")
	_hand_view = _scene.get("_hand_view")
	_bv = _scene.get("_board_view")
	_fx_obj = _scene.get("fx")
	_fx_obj.call("set_enabled", true)
	_layer.call("set_enabled", true)


# ================================================================ 小工具
func _make_unit(id: String) -> Card:
	return Card.from_dict({
		"id": id, "name": "测试兵", "type": "unit", "cost": 1,
		"element": "none", "attack": 2, "defense": 3, "unit_class": "infantry",
	})


func _append_to_hand(card: Card) -> void:
	var hand: Array = _battle.get("hand")
	hand.append(card)
	_scene.call("_refresh")


## 测试侧独立算一遍「那张手牌此刻的可见中心」（演出层坐标）。
## 与实现同口径：把手的全局变换乘本地中心（含缩放/扇形旋转/悬停抬升）。
func _card_center_fx(card: Card) -> Vector2:
	var hand: Array = _battle.get("hand")
	var idx: int = hand.find(card)
	var nodes: Array = _hand_view.get("_cards")
	if idx < 0 or idx >= nodes.size():
		return Vector2(-99999.0, -99999.0)
	var v: Control = nodes[idx]
	var g: Vector2 = v.get_global_transform() * Vector2(CardView.CARD_W * 0.5, CardView.CARD_H * 0.5)
	return _scene.call("_to_fx", g)


func _find_unit_by_id(uid: String) -> Unit:
	var sheet: Dictionary = _battle.call("snapshot")
	var lines: Dictionary = sheet.get("lines", {})
	for line in lines.keys():
		for u in (lines[line] as Array):
			if u is Unit and not (u as Unit).is_hq and str((u as Unit).id) == uid:
				return u as Unit
	return null


## fx 层里有没有 card_fly 的实体卡影节点（84×122 的 Panel）—— 证明演出真的挂上去了。
func _has_fly_ghost() -> bool:
	for ch in _layer.get_children():
		if ch is Panel and not ch.is_queued_for_deletion():
			var c := ch as Control
			if absf(c.size.x - 84.0) < 0.5 and absf(c.size.y - 122.0) < 0.5:
				return true
	return false


func _fx_to_screen(p: Vector2) -> Vector2:
	return p + (_layer.get_global_position() as Vector2)


# ================================================================ 运行时：单位卡 card_fly
func _test_unit_card_fly() -> void:
	print("[14] 单位卡出牌：card_fly 从被点的那张手牌中心飞向部署落点")
	var card := _make_unit("t_fx_unit_a")
	_append_to_hand(card)
	await process_frame
	var nodes: Array = _hand_view.get("_cards")
	var hand: Array = _battle.get("hand")
	_check(nodes.size() == hand.size() and nodes.size() > 0,
		"[14] 手牌节点与手牌一一对应（%d == %d）" % [nodes.size(), hand.size()])
	var from_expected := _card_center_fx(card)
	var calls0 := int(_layer.get("card_fly_calls"))
	_scene.call("_play", card, null, -1)
	var calls1 := int(_layer.get("card_fly_calls"))
	var got_from: Vector2 = _layer.get("last_card_fly_from")
	var got_to: Vector2 = _layer.get("last_card_fly_to")
	_check(calls1 == calls0 + 1, "[15] 出牌一次 → card_fly 恰好被播 1 次（%d → %d）" % [calls0, calls1])
	_check(got_from.distance_to(from_expected) < 1.0,
		"[16] 飞卡起点 = 被点手牌的可见中心（偏差 %.2fpx，from=%s）" % [got_from.distance_to(from_expected), str(got_from)])
	var from_screen := _fx_to_screen(got_from)
	var hv_top: float = _hand_view.get_global_position().y
	var hv_bottom: float = hv_top + _hand_view.size.y
	_check(from_screen.y >= hv_top - 0.5 and from_screen.y <= hv_bottom + 0.5,
		"[17] 飞卡起点落在手牌区里（y=%.1f，手牌区 %.1f..%.1f）" % [from_screen.y, hv_top, hv_bottom])
	_check(_has_fly_ghost(), "[18] fx 层里挂出了 card_fly 的实体卡影节点（Panel 84×122）")
	await process_frame
	var nu: Unit = _find_unit_by_id("t_fx_unit_a")
	_check(nu != null and not (hand as Array).has(card), "[19] core 已把单位部署上场、卡离开手牌")
	if nu != null:
		var now_lines: Dictionary = (_battle.call("snapshot") as Dictionary).get("lines", {})
		var actual_center: Vector2 = _bv.call("unit_center", nu, now_lines)
		var expect_to: Vector2 = _scene.call("_to_fx", actual_center)
		_check(got_to.distance_to(expect_to) < 1.0,
			"[20] 飞卡落点 = 新单位在棋盘上的实际中心（偏差 %.2fpx，to=%s）" % [got_to.distance_to(expect_to), str(got_to)])
		_check(_fx_to_screen(got_to).y < hv_top, "[21] 飞卡落点在棋盘区（y=%.1f < 手牌上沿 %.1f）" % [_fx_to_screen(got_to).y, hv_top])
	else:
		_check(false, "[20] 找不到新部署的单位，无法核对落点")
		_check(false, "[21] 找不到新部署的单位，无法核对落点在棋盘区")


# ================================================================ 运行时：指令卡 card_fly
func _test_order_card_fly() -> void:
	print("[22] 指令卡出牌：card_fly 从手牌中心飞向指令展示窗中心（不飞战场）")
	var cast_panel: Control = _scene.get("_cast_panel")
	var home: Vector2 = cast_panel.position
	var cast_center_screen: Vector2 = home + cast_panel.size * 0.5
	var order_card := Card.from_dict({
		"id": "t_fx_order_draw", "name": "测试抽牌", "type": "order", "cost": 1,
		"element": "none", "kind": "draw", "power": 1,
	})
	_append_to_hand(order_card)
	await process_frame
	var from_expected := _card_center_fx(order_card)
	var calls0 := int(_layer.get("card_fly_calls"))
	_scene.call("_play", order_card, null, -1)
	var calls1 := int(_layer.get("card_fly_calls"))
	var got_from: Vector2 = _layer.get("last_card_fly_from")
	var got_to: Vector2 = _layer.get("last_card_fly_to")
	_check(calls1 == calls0 + 1, "[22] 指令卡出牌一次 → card_fly 恰好被播 1 次（%d → %d）" % [calls0, calls1])
	_check(got_from.distance_to(from_expected) < 1.0,
		"[23] 指令卡飞影起点 = 那张手牌的可见中心（偏差 %.2fpx）" % got_from.distance_to(from_expected))
	var expect_to: Vector2 = _scene.call("_to_fx", cast_center_screen)
	_check(got_to.distance_to(expect_to) < 1.0,
		"[24] 指令卡飞影落点 = 指令展示窗中心 %s（偏差 %.2fpx，实际 %s）" % [str(expect_to), got_to.distance_to(expect_to), str(got_to)])
	_check(bool(cast_panel.visible), "[25] 指令展示窗确实弹出（_cast_panel.visible）")
	_check(not (_battle.get("hand") as Array).has(order_card), "[26] 指令卡已离开手牌（core 正常结算）")
	await process_frame


# ================================================================ 运行时：失败出牌不播
func _test_failed_play_no_fly() -> void:
	print("[27] 出牌失败（能量不足）不播 card_fly、不耗牌")
	_battle.set("energy", 0)
	var card := _make_unit("t_fx_unit_fail")
	_append_to_hand(card)
	await process_frame
	var calls0 := int(_layer.get("card_fly_calls"))
	_scene.call("_play", card, null, -1)
	await process_frame
	_check(int(_layer.get("card_fly_calls")) == calls0, "[27] 出牌失败 → card_fly 调用次数不变（%d）" % calls0)
	_check((_battle.get("hand") as Array).has(card), "[28] core 拒绝出牌，牌仍留在手牌")
	_battle.set("energy", 99)
	_scene.call("_refresh")
	await process_frame


# ================================================================ 运行时：动画关闭不播
func _test_fx_disabled_no_fly() -> void:
	print("[29] 动画关闭时 card_fly 不播，但 core 照常部署")
	# 只拨总开关 fx（真实对局里各演出入口都先问它）；不去 set_enabled(false) 整层清场 ——
	# 那样会当场释放还在飞的前一张牌的 card_fly 节点，它的旧补间回调会碰到已释放节点（fx 层旧有行为）。
	_fx_obj.call("set_enabled", false)
	var card := _make_unit("t_fx_unit_off")
	_append_to_hand(card)
	await process_frame
	var calls0 := int(_layer.get("card_fly_calls"))
	_scene.call("_play", card, null, -1)
	await process_frame
	_check(int(_layer.get("card_fly_calls")) == calls0, "[29] fx 关闭 → card_fly 次数不变（%d）" % calls0)
	var nu: Unit = _find_unit_by_id("t_fx_unit_off")
	_check(nu != null and not (_battle.get("hand") as Array).has(card),
		"[30] fx 关闭不影响 core：单位照样上场、卡离开手牌")
	_fx_obj.call("set_enabled", true)
	_scene.call("_refresh")
	await process_frame


# ================================================================ 运行时：_motion 稳健性
func _test_motion_reuse_and_reentry() -> void:
	print("[31] board_view._motion：池位换人 / 重入动作 / 线变短回收 tile")
	var board = _battle.get("board")
	var layout = _bv.get("_layout")
	var ua := Unit.from_dict({"id": "t_fx_mv_a", "name": "甲", "hp": 20, "attack": 1,
		"owner": "player", "unit_class": "infantry", "element": "none"})
	board.call("place", ua, "front", 1)
	_scene.call("_refresh")
	await process_frame
	var t: Control = _bv.call("_tile_of", ua)
	_check(t != null, "[31] 单位甲拿到 front 线 pool[0] 的 tile")
	if t == null:
		return
	var r1: Rect2 = (layout.call("row_rects", "front", 1) as Array)[0]
	var base1 := Vector2(r1.position.x + float(_bv.call("_tile_x_off")), 0.0)
	_bv.call("hit_shake", ua)
	_check(bool((_bv.get("_motion") as Dictionary).get(t, false)), "[32] hit_shake 后该 tile 记入 _motion")
	# 逐帧采样取最大偏移：不能只看某一时刻（整机负载高时，0.06s 的定时器可能到 0.2s 动作结束后才恢复）。
	var dev1: float = await _poll_motion_deviation(t, base1, 0.5)
	_check(dev1 > 0.5,
		"[33] 动作中 tile 确实偏离了自己的格位（最大 %.2fpx）" % dev1)

	# 同一个池位换人：甲从 front 消失，乙、丙顶进来（pool[0] 节点 t 复用给乙；乙的格位与甲不同）。
	var ub := Unit.from_dict({"id": "t_fx_mv_b", "name": "乙", "hp": 20, "attack": 1,
		"owner": "player", "unit_class": "infantry", "element": "none"})
	var uc := Unit.from_dict({"id": "t_fx_mv_c", "name": "丙", "hp": 20, "attack": 1,
		"owner": "player", "unit_class": "infantry", "element": "none"})
	_bv.call("_render_line", "front", {"front": [ub, uc]}, {})
	var r2: Rect2 = (layout.call("row_rects", "front", 2) as Array)[0]
	var base2 := Vector2(r2.position.x + float(_bv.call("_tile_x_off")), 0.0)
	_check(_bv.get("_tile_unit").get(t) == ub and not (_bv.get("_motion") as Dictionary).has(t),
		"[34] pool[0] 换给新单位乙 → 旧动作账已清（_motion 不含该 tile）")
	_check(t.position.distance_to(base2) < 0.01,
		"[35] 新单位乙立刻落到自己的格位（偏差 %.2fpx；旧格位 x=%.1f → 新格位 x=%.1f）" % [
			t.position.distance_to(base2), base1.x, base2.x])
	await create_timer(0.4).timeout
	_check(t.position.distance_to(base2) < 0.05,
		"[36] 等旧动作时长过去，tile 仍在新单位格位（旧补间没把它拽回去，偏差 %.2fpx）" % t.position.distance_to(base2))

	# 同一张 tile 上重入动作：先 hit_shake，半路再 lunge —— 起点应回到格位，不能拿半路偏移叠着走。
	_bv.call("hit_shake", ub)
	var dev2: float = await _poll_motion_deviation(t, base2, 0.5)
	_check(dev2 > 0.3, "[37] 第一次抖动中 tile 偏离格位（最大 %.2fpx）" % dev2)
	_bv.call("lunge", ub, Vector2(18.0, 0.0))
	await create_timer(0.5).timeout
	_check(t.position.distance_to(base2) < 0.01,
		"[38] 中途重入 lunge：两条动作都结束后 tile 回到格位不漂移（偏差 %.2fpx）" % t.position.distance_to(base2))
	_check(not (_bv.get("_motion") as Dictionary).has(t), "[39] 重入动作结束后 _motion 无残留")

	# 线变短回收 tile：动作中被隐藏 —— 隐藏当帧就要清账并归位。
	_bv.call("hit_shake", ub)
	await create_timer(0.04).timeout
	_bv.call("_render_line", "front", {"front": []}, {})
	_check(not t.visible and not (_bv.get("_motion") as Dictionary).has(t) and t.position.distance_to(base2) < 0.01,
		"[40] 线变短回收 tile：隐藏时动作账已清 + 归位到起点（偏差 %.2fpx）" % t.position.distance_to(base2))
	await create_timer(0.3).timeout
	_check(t.position.distance_to(base2) < 0.01,
		"[41] 隐藏后等旧动作时长过去，tile 位置没再被旧补间改动（偏差 %.2fpx）" % t.position.distance_to(base2))


## 在一小段时间内逐帧采样 tile 相对格位的最大偏移（hit_shake 是 ~0.2s 的补间）。
## headless 下「await 定时器再采样」会抖动：整机忙时定时器到 0.2s 动作结束后才恢复，采样值变 0。
func _poll_motion_deviation(t: Control, base: Vector2, seconds: float) -> float:
	var deadline: int = Time.get_ticks_msec() + int(seconds * 1000.0)
	var worst: float = 0.0
	while Time.get_ticks_msec() < deadline:
		worst = maxf(worst, t.position.distance_to(base))
		await process_frame
	worst = maxf(worst, t.position.distance_to(base))
	return worst


# ================================================================ 运行时：致命一击飘字走 UiText
## fx 层里最新的那一个 Label 的文本（_float_text 的飘字是 Label，挂在 fx 层/舞台上）。
## 只在本测试主动调过 special_damage 后使用，取子节点里最后加的 Label。
func _latest_fx_label_text() -> String:
	var kids := _layer.get_children()
	for i in range(kids.size() - 1, -1, -1):
		if kids[i] is Label:
			return (kids[i] as Label).text
	return ""


func _test_special_damage_text_i18n() -> void:
	print("[42] special_damage 的致命一击飘字运行时读 UiText（zh 暴击 / en CRIT）")
	var pos := Vector2(640.0, 360.0)
	UiText.set_language("zh_CN")
	_layer.call("special_damage", pos, 9)
	var zh_text := _latest_fx_label_text()
	_check(zh_text == "暴击 9", "[42] zh_CN 下 special_damage 飘字 = 暴击 9（实际 %s）" % zh_text)
	UiText.set_language("en")
	_layer.call("special_damage", pos, 9)
	var en_text := _latest_fx_label_text()
	_check(en_text == "CRIT 9", "[43] en 下 special_damage 飘字 = CRIT 9（实际 %s）" % en_text)
	UiText.set_language("zh_CN")
