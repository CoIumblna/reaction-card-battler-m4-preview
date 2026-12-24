extends "res://tests/lib/test_base.gd"
## 第三十轮：终极兵器「强机制」重做 —— 验收测试
##
## 背景：用户 m54805「终极兵器强度不一定非要体现在数值上，也可以是强机制，
## 举个例子，kards中的豹式坦克D型（金卡）攻击时会对敌方总部造成等量伤害」。
## 7 张 res_*_3b 白值降回同费中位（攻击 2~5），强度改由 7 条专属强机制承担：
##   蒙德·守誓骑士  不羁之风 → 攻击后「其他」友军重新蓄势（skip_self，不能无限再动）
##   璃月·磐岳重卫  磐石之誓 → 全体友军防御 +1
##   稻妻·雷羽武士  雷罚 → 攻击时对敌方总部造成等同攻击力的雷伤（豹式 D 型）
##   须弥·虚识守卫  智慧之环 → 回合开始 3 层洞察（本回合指令 -3）+ 抽 1 张
##   枫丹·潮律骑士  谕示立案 → 为「所有」敌方单位立案
##   纳塔·炽魂战士  焚灭 → 攻击后对所有敌方单位造成等同攻击力的火伤
##   至冬·凛冬近卫  凛冬威压 → 攻击后压制「所有」敌方单位
## 同时修了 _dispatch_turn_start 只认 6 种 kind 的旧账（turn_start verdict / tutor_type /
## insight 以前静默失效，导致「终审」一直是死技能）。

const EXPECTED_CHECKS := 28


func _initialize() -> void:
	print("========== 终极兵器·强机制（第三十轮） ==========")
	_test_data()
	_test_inazuma_echo_hq()
	_test_inazuma_echo_hq_with_buff()
	_test_natlan_echo_all()
	_test_mondstadt_rally()
	_test_snezhnaya_suppress_all()
	_test_fontaine_mark_all()
	_test_liyue_defense_aura()
	_test_sumeru_insight()
	_finish()


# ---------------------------------------------------------------- 夹具

func _new_battle() -> Battle:
	var t := ReactionTable.new()
	t.load_from_file("res://data/tables/reactions.json")
	var b := Battle.new()
	var p := Unit.from_dict({"id": "player", "name": "旅行者", "hp": 60})
	var e := Unit.from_dict({"id": "enemy", "name": "训练假人", "hp": 200})
	var foes: Array[Unit] = [e]
	var deck: Array = DataLoader.load_deck("res://data/decks/player_deck.json")
	b.setup(p, foes, deck, t, 42)
	b.ai_sides = {"player": false, "enemy": false}
	b.first_move = "player"
	b.start_battle()
	b.begin_first_turn()
	b.energy = Battle.KREDIT_CAP
	b.max_energy = Battle.KREDIT_CAP
	return b


## 按卡表造一个单位直接摆上场（绕开能量/部署），用于测 on_attack / passive。
func _place_card_unit(b: Battle, cid: String, line: String, idx: int) -> Unit:
	var c: Card = b._card_by_id(cid)
	var u := Unit.from_dict({
		"id": c.id, "name": c.display_name, "hp": c.defense, "attack": c.attack,
		"element": c.element, "owner": "player", "operation_cost": c.operation_cost,
		"keywords": c.keywords, "abilities": c.abilities, "unit_class": c.unit_class,
	})
	u.reset_actions()
	b.board.place(u, line, idx)
	return u


func _plain(b: Battle, id_s: String, line: String, idx: int, owner: String, hp: int = 20, atk: int = 0) -> Unit:
	var u := Unit.from_dict({
		"id": id_s, "name": "靶子", "hp": hp, "attack": atk,
		"element": Element.NONE, "owner": owner, "operation_cost": 0,
	})
	u.reset_actions()
	b.board.place(u, line, idx)
	return u


func _has_buff(u: Unit, kind: String) -> bool:
	for bb in u.buffs:
		if str(bb.kind) == kind:
			return true
	return false


# ---------------------------------------------------------------- [1] 数据口径

func _test_data() -> void:
	print("[1] 数据：7 张 _3b 白值降下来、机制换上去")
	var cards: Array = (DataLoader.load_json("res://data/tables/cards.json").get("cards", []) as Array)
	var effs: Array = (DataLoader.load_json("res://data/tables/effects.json").get("effects", []) as Array)
	var c_by := {}
	for c in cards:
		c_by[str(c.get("id", ""))] = c
	var e_by := {}
	for e in effs:
		e_by[str(e.get("id", ""))] = e
	var ids := ["res_mondstadt_3b", "res_liyue_3b", "res_inazuma_3b", "res_sumeru_3b",
		"res_fontaine_3b", "res_natlan_3b", "res_snezhnaya_3b"]
	var bad_atk: Array = []
	for cid in ids:
		var c: Dictionary = c_by.get(cid, {})
		if int(c.get("attack", 99)) > 5:
			bad_atk.append("%s:%d" % [cid, int(c.get("attack", 99))])
	_check(bad_atk.is_empty(), "7 张终极单位攻击力都 ≤ 5（不再是大数值大件；越界 %s）" % str(bad_atk))

	var m1: Dictionary = e_by.get("res_mondstadt_3b_1", {})
	_check(str(m1.get("trigger", "")) == "on_attack" and str(m1.get("kind", "")) == "reset_action" \
		and bool(m1.get("skip_self", false)), "蒙德·不羁之风 = on_attack reset_action + skip_self")

	var i1: Dictionary = e_by.get("res_inazuma_3b_1", {})
	_check(str(i1.get("value_from", "")) == "attack" and str(i1.get("scope", "")) == "enemy_hq",
		"稻妻·雷罚 = 对敌方总部造成等同于攻击力的伤害（value_from=attack）")

	var n1: Dictionary = e_by.get("res_natlan_3b_1", {})
	_check(str(n1.get("value_from", "")) == "attack" and str(n1.get("scope", "")) == "all_enemy",
		"纳塔·焚灭 = 对全体敌方单位造成等同于攻击力的伤害（value_from=attack）")

	var s1: Dictionary = e_by.get("res_sumeru_3b_1", {})
	var s_also: Array = s1.get("also", []) if typeof(s1.get("also", [])) == TYPE_ARRAY else []
	var s_insight_sum := 0
	var s_draw := 0
	for a in s_also:
		if typeof(a) == TYPE_DICTIONARY and str(a.get("kind", "")) == "insight":
			s_insight_sum += int(a.get("value", 0))
		if typeof(a) == TYPE_DICTIONARY and str(a.get("kind", "")) == "draw":
			s_draw += int(a.get("value", 0))
	_check(str(s1.get("kind", "")) == "insight" and int(s1.get("value", 0)) + s_insight_sum == 3 and s_draw == 1,
		"须弥·智慧之环 = 3 层洞察（%d+%d）+ 抽 %d 张" % [int(s1.get("value", 0)), s_insight_sum, s_draw])

	var f0: Dictionary = e_by.get("res_fontaine_3b_0", {})
	var f_has_verdict := false
	for a in (f0.get("also", []) as Array):
		if typeof(a) == TYPE_DICTIONARY and str(a.get("kind", "")) == "verdict":
			f_has_verdict = true
	_check(str(f0.get("kind", "")) == "mark" and str(f0.get("scope", "")) == "all_enemy" and f_has_verdict,
		"枫丹·谕示立案 = 全体立案（all_enemy）+ 仍对 1 个目标判决")

	var z1: Dictionary = e_by.get("res_snezhnaya_3b_1", {})
	_check(str(z1.get("kind", "")) == "suppress" and str(z1.get("scope", "")) == "all_enemy",
		"至冬·凛冬威压 = 压制全体敌方单位（all_enemy）")

	var l2: Dictionary = e_by.get("res_liyue_3b_2", {})
	var l_ab: Array = (c_by.get("res_liyue_3b", {}) as Dictionary).get("abilities", [])
	_check(str(l2.get("kind", "")) == "stat_mod" and str(l2.get("stat", "")) == "defense" \
		and str(l2.get("scope", "")) == "all_friendly" and l_ab.has("res_liyue_3b_2"),
		"璃月·磐石之誓 = 全体友军防御 +1（且在 abilities 里）")


# ---------------------------------------------------------------- [2] 稻妻·雷罚

func _test_inazuma_echo_hq() -> void:
	print("[2] 稻妻·雷羽武士：攻击时对敌方总部造成等同于其攻击力的雷伤")
	var b := _new_battle()
	var u := _place_card_unit(b, "res_inazuma_3b", "front", 1)
	var foe_hq: Unit = b._hq_of("enemy")
	var hq_before: int = foe_hq.hp
	var d := _plain(b, "dummy_inazuma", "enemy_support", 1, "enemy", 50, 0)
	var ok: bool = b.attack_unit(u, d)
	_check(ok, "雷羽武士能攻击")
	var atk: int = b.stat_of(u, "attack")
	_check_eq(hq_before - foe_hq.hp, atk, "敌方总部掉了等同于其攻击力的血（雷罚）")


func _test_inazuma_echo_hq_with_buff() -> void:
	print("[2b] 雷罚的「等量」取的是当前攻击力（含增益）")
	var b := _new_battle()
	var u := _place_card_unit(b, "res_inazuma_3b", "front", 1)
	u.attack += 2          # 3 → 5
	var foe_hq: Unit = b._hq_of("enemy")
	var hq_before: int = foe_hq.hp
	var d := _plain(b, "dummy_inazuma2", "enemy_support", 1, "enemy", 50, 0)
	b.attack_unit(u, d)
	_check_eq(hq_before - foe_hq.hp, 5, "攻击力被 buff 到 5 后，雷罚也是 5（不是写死的 value）")


# ---------------------------------------------------------------- [3] 纳塔·焚灭

func _test_natlan_echo_all() -> void:
	print("[3] 纳塔·炽魂战士：攻击后对全体敌方单位造成等同于其攻击力的火伤")
	var b := _new_battle()
	var u := _place_card_unit(b, "res_natlan_3b", "front", 1)
	var foe_hq: Unit = b._hq_of("enemy")
	var hq_before: int = foe_hq.hp
	var d1 := _plain(b, "dummy_n1", "enemy_support", 1, "enemy", 50, 0)
	var d2 := _plain(b, "dummy_n2", "enemy_support", 2, "enemy", 50, 0)
	var ok: bool = b.attack_unit(u, d1)
	_check(ok, "炽魂战士能攻击")
	var atk: int = b.stat_of(u, "attack")
	_check_eq(50 - d2.hp, atk, "没被攻击的那个敌人也吃了等同于攻击力的火伤（全体）")
	_check_eq(hq_before - foe_hq.hp, atk, "敌方总部也吃了等同于攻击力的火伤（all_enemy 含总部）")


# ---------------------------------------------------------------- [4] 蒙德·不羁之风

func _test_mondstadt_rally() -> void:
	print("[4] 蒙德·守誓骑士：攻击后『其他』友军重新蓄势（自己不能无限再动）")
	var b := _new_battle()
	var u := _place_card_unit(b, "res_mondstadt_3b", "front", 1)
	var ally := _plain(b, "ally_mond", "front", 2, "player", 20, 1)
	ally.has_attacked = true
	ally.has_moved = true
	var d := _plain(b, "dummy_mond", "enemy_support", 1, "enemy", 50, 0)
	var ok: bool = b.attack_unit(u, d)
	_check(ok, "守誓骑士能攻击")
	_check(ally.has_attacked == false, "其他友军已行动也被重新蓄势（has_attacked 归零）")
	_check(ally.has_moved == false, "其他友军移动也重新可用（has_moved 归零）")
	_check(u.has_attacked == true, "攻击者自己没有被重置（skip_self：不会无限再动）")


# ---------------------------------------------------------------- [5] 至冬·凛冬威压

func _test_snezhnaya_suppress_all() -> void:
	print("[5] 至冬·凛冬近卫：攻击后压制所有敌方单位")
	var b := _new_battle()
	var u := _place_card_unit(b, "res_snezhnaya_3b", "front", 1)
	var d1 := _plain(b, "dummy_z1", "enemy_support", 1, "enemy", 50, 0)
	var d2 := _plain(b, "dummy_z2", "enemy_support", 2, "enemy", 50, 0)
	var ok: bool = b.attack_unit(u, d1)
	_check(ok, "凛冬近卫能攻击")
	_check(_has_buff(d2, "suppressed"), "没被攻击的敌方单位也被压制（all_enemy）")
	_check(_has_buff(d1, "suppressed"), "被攻击的敌方单位被压制")


# ---------------------------------------------------------------- [6] 枫丹·谕示立案

func _test_fontaine_mark_all() -> void:
	print("[6] 枫丹·潮律骑士：部署时为所有敌方单位立案，并对 1 个目标造成 4 点水伤（无视护盾）")
	var b := _new_battle()
	var d1 := _plain(b, "dummy_f1", "enemy_support", 1, "enemy", 50, 0)
	var d2 := _plain(b, "dummy_f2", "enemy_support", 2, "enemy", 50, 0)
	d1.shield = 5
	var c: Card = b._card_by_id("res_fontaine_3b")
	b.hand.append(c)
	var ok: bool = b.play_card(c, null)
	_check(ok, "潮律骑士能部署")
	_check(d1.marked > 0 and d2.marked > 0, "所有敌方单位都被立案（d1=%d d2=%d）" % [d1.marked, d2.marked])
	_check(d1.hp == 46 or d2.hp == 46, "1 个目标被判决 4 点水伤（无视护盾：d1.shield 仍 %d）" % d1.shield)


# ---------------------------------------------------------------- [7] 璃月·磐石之誓

func _test_liyue_defense_aura() -> void:
	print("[7] 璃月·磐岳重卫：在场时全体友军防御 +1")
	var b := _new_battle()
	var ally := _plain(b, "ally_liyue", "front", 2, "player", 20, 1)
	var before: int = b.stat_of(ally, "defense")
	_place_card_unit(b, "res_liyue_3b", "front", 1)
	var after: int = b.stat_of(ally, "defense")
	_check_eq(after - before, 1, "磐石之誓让友军防御 +1")


# ---------------------------------------------------------------- [8] 须弥·智慧之环

func _test_sumeru_insight() -> void:
	print("[8] 须弥·虚识守卫：回合开始获得 3 层洞察（本回合指令 -3）并抽 1 张")
	var b := _new_battle()
	_place_card_unit(b, "res_sumeru_3b", "player_support", 1)
	b.insight["player"] = 0
	b.akasha_rare["player"] = false
	var hand_before: int = b.hand.size()
	# 首回合先手不抽牌（_draw_into 的既有规则），这里把回合推到 2 再派发回合开始，
	# 否则「并抽 1 张」会被那条规则吃掉，测的就不是 insight 的 draw 了。
	b.turn = 2
	b._dispatch_turn_start("player")
	_check_eq(int(b.insight.get("player", 0)), 3, "3 层洞察（本回合指令卡 -3）")
	_check_eq(b.hand.size(), hand_before + 1, "并抽 1 张牌")
	_check(bool(b.akasha_rare.get("player", false)), "洞察附带「下次虚空调取必出稀有」")
