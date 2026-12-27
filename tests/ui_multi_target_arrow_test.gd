extends "res://tests/lib/test_base.gd"
## 多目标箭头（「第 2 个起：悬停画箭头 + 左键点击」）的 UI 级检查 —— 覆盖巡检缺口「多目标箭头」。
##
## 两段真实链路：
##   A. 部署多目标：a021「愚人众·冰萤术士」（友军染色 + 敌军压制 两条指向特效）
##      → 点第 1 个目标 → 箭头仍在（悬停模式）、提示变 2/2 → 点第 2 个 → 两条特效都结算
##   B. 指令多目标：set_order_target_count(2) 的指向性指令
##      → 按住拖到第 1 个目标松手 → 进 hover 模式、提示 2/2 → 左键点第 2 个 → 出牌
##
## 运行：godot --headless --path . --script res://tests/ui_multi_target_arrow_test.gd

const EXPECTED_CHECKS := 33

var _scene: Control = null
var _battle = null


func _initialize() -> void:
	GameState.story_chapter = ""
	GameState.tutorial_deck = ""
	GameState.selected_deck = "res://data/decks/deck_01.json"
	GameState.selected_level = 0
	GameState.seed_value = 20261227
	GameState.seed_locked = true
	GameState.deck_locked = true
	_scene = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_scene)
	await process_frame
	await process_frame
	_battle = _scene.get("battle")
	_check(_battle != null, "[1] battle.tscn 就绪")
	if _battle == null:
		_finish()
		return
	if bool(_battle.call("is_opening")):
		_scene.call("_confirm_mulligan")
	await process_frame
	_battle.set("energy", 99)
	_battle.set("max_energy", 99)

	# 摆靶：1 个友军（特效 1 的合法目标）+ 2 个敌军（特效 2 的合法目标）
	var friend_u := Unit.from_dict({"id": "t_mt_ally", "name": "友军靶", "hp": 30, "attack": 1,
		"owner": "player", "unit_class": "infantry", "element": "none"})
	_battle.get("board").call("place", friend_u, "player_support", 1)
	var foe_a := Unit.from_dict({"id": "t_mt_foe_a", "name": "敌军靶甲", "hp": 30, "attack": 1,
		"owner": "enemy", "unit_class": "infantry", "element": "none"})
	_battle.get("board").call("place", foe_a, "enemy_support", 1)
	var foe_b := Unit.from_dict({"id": "t_mt_foe_b", "name": "敌军靶乙", "hp": 30, "attack": 1,
		"owner": "enemy", "unit_class": "infantry", "element": "none"})
	_battle.get("board").call("place", foe_b, "enemy_support", 2)
	_scene.call("_refresh")
	await process_frame

	var card: Card = null
	for c in DataLoader.load_cards():
		if str(c.id) == "a021":
			card = c
			break
	_check(card != null, "[2] 找到双指向部署卡 a021（%s）" % ("a021" if card != null else "NONE"))
	if card == null:
		_finish()
		return
	_battle.get("hand").append(card)
	_scene.call("_refresh")
	await process_frame

	# =============== A. 部署多目标 ===============
	_scene.call("_play", card, null)
	await process_frame
	var dl = _scene.get("_drag_layer")
	_check(bool(_scene.get("_deploy_pending")), "[3] 部署后进入「点目标」状态")
	_check(bool(_battle.call("has_pending_deploy")), "[4] core 有 pending")
	_check(int(_scene.call("_deploy_target_n")) == 2, "[5] 这次部署要指定 2 个目标")
	var want1: String = UiText.tf("multi_target_pick", [str(_scene.call("_deploy_effect_name", 1)), 1, 2])
	_check(str(_scene.get("_target_hint")) == want1, "[6] 提示：正在指定第 1/2 个（%s）" % str(_scene.get("_target_hint")))
	_check(str(_scene.get("_hint").text) == want1, "[7] 提示行显示的就是它")
	_check(str(_scene.get("_hint").tooltip_text) == UiText.t("multi_target_hover_tip"),
		"[8] 手势 tooltip = 悬停点击说明")
	_check(dl != null and bool(dl.visible) and bool(dl.call("is_active")) and bool(dl.call("is_hover_mode")),
		"[9] 箭头层可见 + 激活 + 悬停模式")
	var legal1: Array = _scene.call("_deploy_legal_targets")
	_check(legal1.has(friend_u), "[10] 第 1 个目标的合法集含友军靶")
	_check(not legal1.has(foe_a), "[11] 第 1 个目标的合法集不含敌军靶")

	# 点第 1 个目标（友军）→ 还没完，箭头继续
	_scene.call("_on_unit_clicked", friend_u)
	await process_frame
	var want2: String = UiText.tf("multi_target_pick", [str(_scene.call("_deploy_effect_name", 2)), 2, 2])
	_check(bool(_scene.get("_deploy_pending")), "[12] 点完第 1 个仍留在等待态")
	_check(str(_scene.get("_target_hint")) == want2, "[13] 提示切到第 2/2 个（%s）" % str(_scene.get("_target_hint")))
	_check(str(_scene.get("_hint").text) == want2, "[14] 提示行同步到 2/2")
	_check(dl != null and bool(dl.call("is_active")) and bool(dl.call("is_hover_mode")),
		"[15] 第 2 个目标时箭头仍在（悬停模式）")
	var legal2: Array = _scene.call("_deploy_legal_targets")
	_check(legal2.has(foe_a) and not legal2.has(friend_u),
		"[16] 第 2 个目标的合法集换成敌军（已选的友军不可再点）")

	# 点第 2 个目标（敌军）→ 收摊，两条特效都结算
	_scene.call("_on_unit_clicked", foe_a)
	await process_frame
	_check(not bool(_scene.get("_deploy_pending")), "[17] 点完第 2 个 → 等待态结束")
	_check(not bool(_battle.call("has_pending_deploy")), "[18] core pending 已清空")
	_check(str(_scene.get("_target_hint")) == "", "[19] 目标提示清空")
	_check(dl == null or not bool(dl.call("is_active")) or not bool(dl.visible), "[20] 箭头收起")
	_check(str(friend_u.element) == "ice", "[21] 第 1 条特效生效：友军靶被染成冰（实际 %s）" % str(friend_u.element))
	var had_suppress := false
	for b in foe_a.buffs:
		if str(b.kind) == "suppressed":
			had_suppress = true
	_check(had_suppress, "[22] 第 2 条特效生效：敌军靶甲被压制")

	# =============== B. 指令多目标（第 2 个起点击） ===============
	var card2: Card = null
	var eng = _battle.get("effect_engine")
	for c in DataLoader.load_cards():
		if c.type != "order" or str(c.effect) == "":
			continue
		var e: Dictionary = eng.call("get_effect", str(c.effect))
		if str(e.get("scope", "")) not in ["enemy_unit", "friendly_unit", "ally_unit"]:
			continue
		if str(e.get("kind", "")) != "damage":
			continue
		if int(c.cost) > 50:
			continue
		card2 = c
		break
	_check(card2 != null, "[23] 找到一张指向性伤害指令（%s）" % (card2.display_name if card2 != null else "NONE"))
	if card2 == null:
		_finish()
		return
	_battle.get("hand").append(card2)
	_scene.call("_refresh")
	await process_frame
	var idx2: int = (_battle.get("hand") as Array).size() - 1
	_scene.call("set_order_target_count", 2)
	_scene.call("_on_card_drag_started", idx2, Vector2(640.0, 620.0), MOUSE_BUTTON_LEFT)
	await process_frame
	var legal_o: Array = _battle.call("legal_targets", card2)
	_check(legal_o.size() >= 2, "[24] 这张指令有 ≥2 个合法目标（%d）" % legal_o.size())
	if legal_o.size() < 2:
		_finish()
		return
	# legal_targets 里含总部（西风大教堂），这里只要非总部的敌军单位当靶
	var atk_targets: Array = []
	for u in legal_o:
		if u is Unit and not (u as Unit).is_hq and (u as Unit).owner == "enemy":
			atk_targets.append(u)
	if atk_targets.size() < 2:
		_check(false, "[24b] 非总部敌军合法目标不足 2 个（%d）" % atk_targets.size())
		_finish()
		return
	var t1: Unit = atk_targets[0]
	var t2: Unit = atk_targets[1]
	_scene.call("_on_drag_moved", _unit_pos(t1), MOUSE_BUTTON_LEFT)
	await process_frame
	_scene.call("_on_card_drag_released", idx2, _unit_pos(t1), MOUSE_BUTTON_LEFT)
	await process_frame
	_check(_scene.get("_multi_card") == card2, "[25] 松手选定第 1 个 → 进入「指令多目标」等待态")
	_check((_battle.get("hand") as Array).has(card2), "[26] 还没出牌：卡仍在手牌")
	var want_o: String = UiText.tf("multi_target_pick", [str(_scene.call("_order_effect_name", card2, 2)), 2, 2])
	_check(str(_scene.get("_target_hint")) == want_o,
		"[27] 指令多目标提示 2/2（%s）" % str(_scene.get("_target_hint")))
	_check(dl != null and bool(dl.call("is_active")) and bool(dl.call("is_hover_mode")),
		"[28] 指令第 2 个目标：箭头悬停模式激活")
	_check(str(_scene.get("_hint").tooltip_text) == UiText.t("multi_target_hover_tip"),
		"[29] 指令手势 tooltip = 悬停点击说明")
	# 点第 2 个目标 → 出牌
	_scene.call("_on_unit_clicked", t2)
	await process_frame
	_check(_scene.get("_multi_card") == null, "[30] 点完第 2 个 → 多目标等待态清空")
	_check(not (_battle.get("hand") as Array).has(card2), "[31] 指令已打出（离开手牌）")
	_check(str(_scene.get("_target_hint")) == "", "[32] 目标提示清空")
	_check(dl == null or not bool(dl.call("is_active")) or not bool(dl.visible), "[33] 箭头收起")

	_scene.call("set_order_target_count", 1)
	_finish()


func _unit_pos(u: Unit) -> Vector2:
	var bv = _scene.get("_board_view")
	return bv.call("unit_center", u, _battle.snapshot().get("lines", {}))



