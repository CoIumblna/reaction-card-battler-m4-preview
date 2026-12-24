extends "res://tests/lib/test_base.gd"
## 抉择 / 三阶研发链测试。
## 覆盖：pending_choice 生成、pending 期间禁止其它动作、选项 0/1 分别给什么、
## 越界不清空、三阶链路能走到终极单位、7 国各跑一遍、AI 侧能自动选完。

const EXPECTED_CHECKS := 98

func _new_battle(deck_path: String = "res://data/decks/deck_01.json") -> Battle:
	var t := ReactionTable.new()
	t.load_from_file("res://data/tables/reactions.json")
	var b := Battle.new()
	var deck: Array = DataLoader.load_deck(deck_path)
	var hq := DataLoader.load_deck_hq(deck_path)
	var p := Unit.from_dict({"id": "player", "name": "旅行者", "hp": 60})
	var e := Unit.from_dict({"id": "enemy", "name": "假人", "hp": 9999})
	var es: Array[Unit] = [e]
	b.setup(p, es, deck, t, 42, hq, hq, deck)
	b.start_battle()
	b.begin_first_turn()
	return b

func _hand_has(b: Battle, cid: String) -> bool:
	for c in b.hand:
		if c.id == cid:
			return true
	return false

func _give(b: Battle, cid: String) -> Card:
	var proto = b._card_by_id(cid)
	b.hand.append(proto)
	return proto

func _initialize() -> void:
	var nations := ["mondstadt", "liyue", "inazuma", "sumeru", "fontaine", "natlan", "snezhnaya"]
	# --- [1] 打出研发牌 → 进入抉择
	print("[1] 打出 res_<nation> → pending_choice 生成，两个选项")
	for nid in nations:
		var b := _new_battle()
		b.energy = 12
		var card := _give(b, "res_" + nid)
		var ok: bool = b.play_card(card, null)
		_check(ok, "%s：研发牌能打出" % nid)
		_check(b.choice_pending(), "%s：进入待抉择" % nid)
		_check_eq(b.choice_options().size(), 2, "%s：两个选项" % nid)
		_check_eq(b.choice_owner(), "player", "%s：抉择属于玩家" % nid)
	# --- [2] 抉择期间其它动作非法
	print("[2] 抉择期间出别的牌 / 结束回合都被拦")
	var b2 := _new_battle()
	b2.energy = 12
	var c2 := _give(b2, "res_mondstadt")
	b2.play_card(c2, null)
	var other := _give(b2, "o001")
	_check(not b2.play_card(other, b2._hq_of("enemy")), "抉择期间不能再出牌")
	var before_turn: int = b2.turn
	b2.end_turn()
	_check_eq(b2.turn, before_turn, "抉择期间结束回合被拦")
	# --- [3] 选 0 → 手牌多 res_<nation>_1
	print("[3] resolve_choice(0) → 手牌 +1 张一阶衍生，pending 清空")
	var b3 := _new_battle()
	b3.energy = 12
	var c3 := _give(b3, "res_liyue")
	b3.play_card(c3, null)
	var hand_before: int = b3.hand.size()
	_check(b3.resolve_choice(0), "选 0 成功")
	_check_eq(b3.hand.size(), hand_before + 1, "手牌 +1")
	_check(_hand_has(b3, "res_liyue_1"), "拿到了 res_liyue_1")
	_check(not b3.choice_pending(), "pending 已清空")
	# --- [4] 选 1 → 手牌多 res2_<nation>
	print("[4] resolve_choice(1) → 手牌 +1 张二阶研发")
	var b4 := _new_battle()
	b4.energy = 12
	var c4 := _give(b4, "res_inazuma")
	b4.play_card(c4, null)
	_check(b4.resolve_choice(1), "选 1 成功")
	_check(_hand_has(b4, "res2_inazuma"), "拿到了 res2_inazuma")
	# --- [5] 越界 index
	print("[5] 越界 index 返回 false 且不清空")
	var b5 := _new_battle()
	b5.energy = 12
	var c5 := _give(b5, "res_sumeru")
	b5.play_card(c5, null)
	_check(not b5.resolve_choice(5), "越界返回 false")
	_check(not b5.resolve_choice(-1), "负数返回 false")
	_check(b5.choice_pending(), "越界后 pending 仍在")
	_check(b5.resolve_choice(0), "随后正常选项仍可用")
	# --- [6] 三阶链路走到底（指令分支）
	print("[6] 研发 → 进阶 → 决战 → 终极指令（指令分支）")
	var b6 := _new_battle()
	b6.energy = 30
	var c6 := _give(b6, "res_fontaine")
	b6.play_card(c6, null)
	b6.resolve_choice(1)                       # -> res2_fontaine
	_check(_hand_has(b6, "res2_fontaine"), "拿到二阶")
	var c6b := _hand_card(b6, "res2_fontaine")
	b6.play_card(c6b, null)
	b6.resolve_choice(1)                       # -> res3_fontaine
	_check(_hand_has(b6, "res3_fontaine"), "拿到三阶")
	var c6c := _hand_card(b6, "res3_fontaine")
	b6.play_card(c6c, null)
	b6.resolve_choice(0)                       # -> res_fontaine_3a
	_check(_hand_has(b6, "res_fontaine_3a"), "拿到终极指令")
	# --- [7] 三阶链路走到底（单位分支）
	print("[7] 三阶 → 终极单位（单位分支），且是能部署的单位卡")
	var c7c := _hand_card(b6, "res_fontaine_3b")
	_check(c7c == null, "这条分支此时还没拿到单位卡（上面选了指令）")
	var b7 := _new_battle()
	b7.energy = 30
	var c7 := _give(b7, "res_natlan")
	b7.play_card(c7, null)
	b7.resolve_choice(1)
	b7.play_card(_hand_card(b7, "res2_natlan"), null)
	b7.resolve_choice(1)
	b7.play_card(_hand_card(b7, "res3_natlan"), null)
	b7.resolve_choice(1)                       # 选单位
	_check(_hand_has(b7, "res_natlan_3b"), "拿到终极单位")
	var un := _hand_card(b7, "res_natlan_3b")
	_check(un != null and un.type == "unit", "终极兵器是单位卡")
	# 【第三十轮】终极兵器不再靠白值：攻击降到 3~5，强度改由「强机制」承担（第三十轮机制重做）。
	# 断言从「攻击 >= 10（大件）」改为「攻击 < 10 且带 ≥2 条专属技能」——正是本轮的设计变更。
	_check(un != null and un.attack < 10 and un.abilities.size() >= 2,
		"终极单位不再是大数值单位：攻击 %d、专属技能 %d 条（强度靠机制）" % [
			un.attack if un != null else 0, un.abilities.size() if un != null else 0])
	# --- [8] AI 侧能自动选完
	print("[8] AI 打出抉择牌后 ai_step 会自动 resolve")
	var b8 := _new_battle()
	b8.energy = 20
	b8.ai_sides = {"player": false, "enemy": true}
	var c8 := _give(b8, "res_mondstadt")
	b8.play_card(c8, null)
	b8.turn_owner = "enemy"
	# 把 pending 的所有者改成 enemy，模拟敌方打出
	b8.pending_choice["owner"] = "enemy"
	var stepped: bool = b8.ai_step()
	_check(stepped, "ai_step 处理了抉择")
	_check(not b8.choice_pending(), "AI 的抉择已清空")
	# --- [9] 数据完整性
	print("[9] 7 国 × 全部研发链卡都在卡表里")
	for nid in nations:
		for cid in ["res_" + nid, "res2_" + nid, "res3_" + nid,
				"res_" + nid + "_1", "res_" + nid + "_2",
				"res_" + nid + "_3a", "res_" + nid + "_3b"]:
			_check(b8._card_by_id(cid) != null, "卡存在：" + cid)
	_finish()

func _hand_card(b: Battle, cid: String) -> Card:
	for c in b.hand:
		if c.id == cid:
			b.hand.erase(c)
			return c
	return null
