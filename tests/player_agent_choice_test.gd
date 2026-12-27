extends "res://tests/lib/test_base.gd"
## 回归测试：PlayerAgent（PvP / 统一动作接口）必须能处理「抉择（pending_choice）」。
##
## 【怎么发现的】第三十四轮 lead 自己和自己下（tools/self_play.gd，不走 AI）：
##   第 1 局蓝方打出「研发·自由风纪」、第 2 局蓝方打出「研发·天领奉行」之后，
##   下一步 legal_actions 还在报别的牌「合法」→ do_action 被 core 拒（core_rejected）；
##   接着还照样「结束回合」，把 owner=player 的 pending_choice 带到敌方回合 →
##   敌方连 hq_sumeru 都被 _choice_blocks() 拒 → 对局卡死（RUNNING）。
##   根因：PlayerAgent.legal_actions()/do_action() 里完全没有 resolve_choice 这条动作。
##
## 修了：legal_actions 开头先判 choice_pending → owner==自己只给 resolve_choice（每选项一条），
##       owner==对方 → 空；do_action 加 resolve_choice；_same_request 加 index 比对；
##       NetLink action_to_wire/from_wire 带上 index/label；pvp_screen 有对应按钮文案。
##
## 运行：godot --headless --path . --script res://tests/player_agent_choice_test.gd

const EXPECTED_CHECKS := 25

var _b = null


func _initialize() -> void:
	var table := ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")
	_b = Battle.new()
	var p := Unit.from_dict({"id": "player", "name": "蓝方", "hp": 60, "attack": 0, "owner": "player"})
	var e := Unit.from_dict({"id": "enemy", "name": "红方", "hp": 60, "attack": 0, "owner": "enemy"})
	var foes: Array[Unit] = [e]
	var d1: Array = DataLoader.load_deck("res://data/decks/deck_01.json")
	var d2: Array = DataLoader.load_deck("res://data/decks/deck_02.json")
	var h1: Dictionary = DataLoader.load_deck_hq("res://data/decks/deck_01.json")
	var h2: Dictionary = DataLoader.load_deck_hq("res://data/decks/deck_02.json")
	_b.setup(p, foes, d1, table, 1001, h1, h2, d2)
	_b.set_nation("player", "mondstadt")
	_b.set_nation("enemy", "liyue")
	_b.ai_sides = {"player": false, "enemy": false}
	_b.start_battle()
	var blue := PlayerAgent.new(_b, "player")
	var red := PlayerAgent.new(_b, "enemy")
	blue.begin_pvp()
	_check(not bool(_b.call("is_opening")), "[1] 开局换牌已结束（begin_pvp）")
	_check(not bool(_b.call("choice_pending")), "[2] 开局没有待抉择")

	var side := "player" if blue.is_my_turn() else "enemy"
	var me: PlayerAgent = blue if side == "player" else red
	var foe_agent: PlayerAgent = red if side == "player" else blue
	_check(me.is_my_turn(), "[3] 当前行动方 = %s" % side)

	# 把一张抉择牌塞进当前行动方的手牌，并把能量拉满
	var card: Card = null
	for c in DataLoader.load_cards():
		if str(c.id) == "res_mondstadt":
			card = c
			break
	_check(card != null and not card.choice.is_empty(), "[4] 找到抉择牌 res_mondstadt（%d 个选项）" %
		((card.choice as Array).size() if card != null else 0))
	if card == null:
		_finish()
		return
	var hand: Array = _b.get("hand") if side == "player" else _b.get("enemy_hand")
	hand.append(card)
	if side == "player":
		_b.set("energy", 50)
	else:
		_b.set("enemy_energy", 50)

	var acts: Array = me.legal_actions()
	var pick: Dictionary = {}
	for a in acts:
		if str(a.get("action", "")) == "play_card" and str(a.get("card_id", "")) == "res_mondstadt":
			pick = a
			break
	_check(not pick.is_empty(), "[5] legal_actions 里有这张抉择牌的 play_card")
	if pick.is_empty():
		_finish()
		return
	var r1: Dictionary = me.do_action(pick)
	_check(bool(r1.get("ok", false)), "[6] 打出抉择牌 ok（%s）" % str(r1.get("reason", "")))
	_check(bool(_b.call("choice_pending")), "[7] 打出后有待抉择")
	_check(str(_b.call("choice_owner")) == side, "[8] 待抉择的 owner 是行动方（%s）" % str(_b.call("choice_owner")))

	var ca: Array = me.legal_actions()
	var all_choice := not ca.is_empty()
	for a in ca:
		if str(a.get("action", "")) != "resolve_choice":
			all_choice = false
	_check(all_choice, "[9] 有待抉择时 legal_actions 只给 resolve_choice（%d 条）" % ca.size())
	var opts_n: int = (_b.call("choice_options") as Array).size()
	_check(ca.size() == opts_n, "[10] resolve_choice 条数 = 选项数（%d == %d）" % [ca.size(), opts_n])
	var labels_ok := true
	for a in ca:
		if str(a.get("label", "")) == "":
			labels_ok = false
	_check(labels_ok, "[11] 每条 resolve_choice 都带选项 label")
	_check(foe_agent.legal_actions().is_empty(), "[12] 待抉择期间对手没有合法动作")

	var idx0: int = int(ca[0].get("index", -1)) if not ca.is_empty() else -1
	var r2: Dictionary = me.do_action(ca[0]) if not ca.is_empty() else {"ok": false, "reason": "no_choice"}
	_check(bool(r2.get("ok", false)), "[13] do_action(resolve_choice) ok（%s）" % str(r2.get("reason", "")))
	_check(not bool(_b.call("choice_pending")), "[14] 抉择结算后 pending 清空")
	_check(hand.size() >= 0 and hand.has(card) == false, "[15] 抉择牌已离开手牌")
	var after: Array = me.legal_actions()
	var has_normal := false
	for a in after:
		if str(a.get("action", "")) != "resolve_choice":
			has_normal = true
	_check(has_normal, "[16] 抉择结束后 legal_actions 恢复正常（%d 条）" % after.size())

	# NetLink 过线：index / label 必须带上（否则客户端选了也没用）
	var wire: Dictionary = NetLink.action_to_wire({"action": "resolve_choice", "index": idx0, "label": "x"}, func(_u) -> Array: return [])
	_check(int(wire.get("index", -9)) == idx0 and str(wire.get("label", "")) == "x",
		"[17] action_to_wire 带上 index 与 label")
	var back: Dictionary = NetLink.action_from_wire(wire, func(_l, _i): return null)
	_check(int(back.get("index", -9)) == idx0 and str(back.get("label", "")) == "x",
		"[18] action_from_wire 还原 index 与 label")

	# ui_text 中英 key + pvp_screen 接线
	var ut: Dictionary = DataLoader.load_json("res://data/tables/ui_text.json")
	var zh: Dictionary = ut.get("texts", {})
	var en: Dictionary = ut.get("texts_en", {})
	_check(zh.has("pvp_action_resolve_choice") and str(zh.get("pvp_action_resolve_choice", "")) != ""
		and en.has("pvp_action_resolve_choice") and str(en.get("pvp_action_resolve_choice", "")) != "",
		"[19] ui_text 有 pvp_action_resolve_choice 中英（%s / %s）" % [
			str(zh.get("pvp_action_resolve_choice", "")), str(en.get("pvp_action_resolve_choice", ""))])
	var src := FileAccess.get_file_as_string("res://src/ui/pvp_screen.gd")
	_check(src.find("resolve_choice") >= 0, "[20] pvp_screen 对 resolve_choice 有按钮文案")

	# ---- 同批发现的第二条缺口：装备槽满时 legal_actions 仍把「制式装备」牌列出来 ----
	# 第三十四轮第 4 局实测：红方回合 14 连挑「制式装备·步兵」(o_snez_equip) 被 core 拒
	# （stat_rules.add_equip 槽满返回 false）→ 代理每一步都挑它 → 对局 RUNNING 卡死。
	var eq_card: Card = null
	for c2 in DataLoader.load_cards():
		if str(c2.id) == "o_snez_equip":
			eq_card = c2
			break
	_check(eq_card != null, "[21] 找到装备指令牌 o_snez_equip")
	if eq_card != null:
		hand.append(eq_card)
		var eq_list: Array = _b.equips.get(side, [])
		eq_list.clear()
		eq_list.append({"name": "测试A", "unit_class": "infantry", "attack": 1, "defense": 0})
		eq_list.append({"name": "测试B", "unit_class": "infantry", "attack": 1, "defense": 0})
		_b.equips[side] = eq_list
		var acts_full: Array = me.legal_actions()
		var has_eq_full := false
		for a2 in acts_full:
			if str(a2.get("action", "")) == "play_card" and str(a2.get("card_id", "")) == "o_snez_equip":
				has_eq_full = true
		_check(not has_eq_full, "[22] 装备槽满（2/2）时 legal_actions 不列 o_snez_equip")
		eq_list.pop_back()
		_b.equips[side] = eq_list
		var acts_one_free: Array = me.legal_actions()
		var has_eq_free := false
		for a3 in acts_one_free:
			if str(a3.get("action", "")) == "play_card" and str(a3.get("card_id", "")) == "o_snez_equip":
				has_eq_free = true
		_check(has_eq_free, "[23] 装备槽有空位（1/2）时 o_snez_equip 回到 legal_actions")
		# ai_brain 的 equip 评分也要在槽满时归零（否则 AI 同样挑中 → 被拒）
		# 先给该方放一个非总部单位（_effect_score 的 equip 分支要求 _friendly_count > 0）
		var probe_u := Unit.from_dict({"id": "probe_unit", "name": "probe", "hp": 5, "attack": 1, "owner": side, "unit_class": "infantry"})
		_b.board.place(probe_u, "front", 1)
		var brain := AIBrain.new(1)
		var sc_full: float = brain._effect_score(_b, side, "combo", {"kind": "equip", "value": 1})
		_check(sc_full > 0.0, "[24] 装备槽没满时 AI equip 评分 > 0（%.2f）" % sc_full)
		eq_list.append({"name": "测试B", "unit_class": "infantry", "attack": 1, "defense": 0})
		_b.equips[side] = eq_list
		var sc_filled: float = brain._effect_score(_b, side, "combo", {"kind": "equip", "value": 1})
		_check(sc_filled == 0.0, "[25] 装备槽满（2/2）时 AI equip 评分 == 0（%.2f）" % sc_filled)

	_finish()
