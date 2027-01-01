extends "res://tests/lib/test_base.gd"
## 第四十一轮：6 种新 effect kind + 12 条新关键词 验收测试
##
## 运行：
##   ... --headless --path . --script res://tests/mech41_test.gd
##
## 覆盖：
##   kind   pull / silence / copy_card / steal_card / swap_attack / swap_hp
##   通用词条 thorns 荆棘 / lifesteal 汲血 / last_word 遗言 / sniper 狙击 / berserk 狂血
##   国专属   tailwind 顺风(蒙德) bounty 悬赏(璃月) iai 居合(稻妻)
##            growth 生长(须弥) detain 关押(枫丹) relentless 战魂(纳塔) winter_veil 冬幕(至冬)

const EXPECTED_CHECKS := 29
const NEW_KINDS := ["pull", "silence", "copy_card", "steal_card", "swap_attack", "swap_hp"]
const NEW_KWS := ["thorns", "lifesteal", "last_word", "sniper", "berserk",
	"tailwind", "bounty", "iai", "growth", "detain", "relentless", "winter_veil"]
var table: ReactionTable


func _initialize() -> void:
	print("========== 第四十一轮 · 6 种新机制 + 12 条新关键词 ==========")
	table = ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")
	_test_data()
	_test_pull()
	_test_silence()
	_test_copy_card()
	_test_steal_card()
	_test_swap_attack()
	_test_swap_hp()
	_test_thorns_lifesteal()
	_test_last_word()
	_test_sniper()
	_test_berserk_iai()
	_test_tailwind()
	_test_bounty()
	_test_growth()
	_test_detain()
	_test_relentless()
	_test_winter_veil()
	_finish()


# ---------------------------------------------------------------- 夹具

func _new_battle() -> Battle:
	var b := Battle.new()
	var player := Unit.from_dict({"id": "player", "name": "旅行者", "hp": 60})
	var enemy := Unit.from_dict({"id": "enemy", "name": "训练假人", "hp": 9999})
	var cards: Array = DataLoader.load_cards()
	var deck: Array = []
	for i in range(20):
		deck.append(cards[i % cards.size()])
	var foes: Array[Unit] = [enemy]
	b.setup(player, foes, deck, table, 20270102)
	b.start_battle()
	b.energy = 10
	return b


func _u(b: Battle, id: String, owner: String, hp: int, attack: int, line: String, idx: int, kws: Array = []) -> Unit:
	var u := Unit.from_dict({
		"id": id, "name": id, "hp": hp, "attack": attack,
		"owner": owner, "unit_class": "infantry", "keywords": kws,
	})
	b.board.place(u, line, idx)
	return u


func _apply(b: Battle, e: Dictionary, extra: Dictionary = {}) -> bool:
	return b._apply_one_effect(b._hq_of("player"), e, extra)


# ---------------------------------------------------------------- [0] 数据

func _test_data() -> void:
	var K: Array = EffectKinds.KINDS
	var ok := true
	for k in NEW_KINDS:
		if not K.has(k):
			ok = false
	_check(ok and K.size() == 60, "[0] EffectKinds.KINDS 含 6 个新 kind 且共 60 种（%d）" % K.size())

	var kd: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/tables/keywords.json"))
	var kmap := {}
	for k in kd.get("keywords", []):
		kmap[str(k.get("id", ""))] = k
	var ok2 := true
	for k in NEW_KWS:
		if not kmap.has(k) or not bool(kmap[k].get("implemented", false)) or str(kmap[k].get("name_en", "")) == "":
			ok2 = false
	_check(ok2, "[0] keywords.json 含 12 条新词条、implemented=true、name_en 非空")

	var cards: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/tables/cards.json")).get("cards", [])
	var cnt := {}
	for c in cards:
		var kws: Array = c.get("keywords", [])
		for k in kws:
			var kb := str(k).split(":")[0]
			cnt[kb] = int(cnt.get(kb, 0)) + 1
	var ok3 := true
	for k in NEW_KWS:
		if int(cnt.get(k, 0)) < 10:
			ok3 = false
	_check(ok3, "[0] 每条新词条都 ≥10 张牌")

	var decks_dir := DirAccess.open("res://data/decks")
	var indeck := {}
	for f in decks_dir.get_files():
		if not f.ends_with(".json"):
			continue
		var dd = JSON.parse_string(FileAccess.get_file_as_string("res://data/decks/%s" % f))
		if typeof(dd) != TYPE_DICTIONARY:
			continue
		for it in dd.get("cards", []):
			indeck[str(it.get("id", ""))] = true
	var ok4 := true
	for k in NEW_KWS:
		var found := false
		for c in cards:
			var ck: Array = c.get("keywords", [])
			if ck.has(k) and indeck.has(str(c.get("id", ""))):
				found = true
				break
		if not found:
			ok4 = false
	_check(ok4, "[0] 每条新词条都至少落进了 1 副当前卡组")

	var ef: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/tables/effects.json")).get("effects", [])
	var r41n := 0
	var ok5 := true
	for e in ef:
		if str(e.get("id", "")).begins_with("r41_"):
			r41n += 1
			if not bool(e.get("implemented", false)):
				ok5 = false
	_check(ok5 and r41n == 12, "[0] effects.json 的 12 条 r41_* 新特效都在且 implemented（%d）" % r41n)


# ---------------------------------------------------------------- [1] pull

func _test_pull() -> void:
	var b := _new_battle()
	var foe := _u(b, "pl_foe", "enemy", 10, 3, "front", 1)
	_apply(b, {"kind": "pull", "value": 1, "scope": "enemy_unit", "name": "漩涡"}, {"target": foe})
	var pos: Array = b.board.position_of(foe)
	_check(not pos.is_empty() and str(pos[0]) == "enemy_support",
		"[1] pull：前线敌人被卷回敌方支援阵线（现在 %s）" % (str(pos[0]) if not pos.is_empty() else "?"))
	_check(foe.has_attacked and foe.has_moved, "[1] pull：被拉回的敌人本回合无法行动")


# ---------------------------------------------------------------- [2] silence

func _test_silence() -> void:
	var b := _new_battle()
	var foe := _u(b, "si_foe", "enemy", 10, 2, "front", 1, ["guard", "shock"])
	foe.smoke = true
	_apply(b, {"kind": "silence", "value": 1, "scope": "enemy_unit", "name": "缄默"}, {"target": foe})
	_check(foe.keywords.is_empty(), "[2] silence：目标词条被清空（剩 %d 条）" % foe.keywords.size())
	_check(not foe.smoke, "[2] silence：smoke 标记一并熄灭")


# ---------------------------------------------------------------- [3] copy_card

func _test_copy_card() -> void:
	var b := _new_battle()
	var top_id: String = str(b.enemy_deck[0].id)
	var d0: int = b.enemy_deck.size()
	var h0: int = b.hand.size()
	var ok := _apply(b, {"kind": "copy_card", "value": 1, "scope": "self", "name": "拓印"})
	_check(ok and b.hand.size() == h0 + 1 and str(b.hand[b.hand.size() - 1].id) == top_id,
		"[3] copy_card：手牌 %d → %d，复制的是对手牌库顶「%s」" % [h0, b.hand.size(), top_id])
	_check(b.enemy_deck.size() == d0, "[3] copy_card：对手牌库张数不变（%d）" % b.enemy_deck.size())


# ---------------------------------------------------------------- [4] steal_card

func _test_steal_card() -> void:
	var b := _new_battle()
	while b.enemy_hand.is_empty() and b.enemy_deck.size() > 0:
		b.enemy_hand.append(b.enemy_deck.pop_front())
	var e0: int = b.enemy_hand.size()
	var h0: int = b.hand.size()
	var ok := _apply(b, {"kind": "steal_card", "value": 1, "scope": "self", "name": "勒索"})
	_check(ok and b.enemy_hand.size() == e0 - 1, "[4] steal_card：对手手牌 %d → %d" % [e0, b.enemy_hand.size()])
	_check(b.hand.size() == h0 + 1, "[4] steal_card：己方手牌 %d → %d" % [h0, b.hand.size()])


# ---------------------------------------------------------------- [5] swap_attack

func _test_swap_attack() -> void:
	var b := _new_battle()
	var a := _u(b, "swa_a", "player", 10, 3, "front", 1)
	var t := _u(b, "swa_t", "enemy", 10, 7, "front", 2)
	b._apply_one_effect(a, {"kind": "swap_attack", "value": 1, "scope": "enemy_unit", "name": "力量置换"}, {"target": t})
	_check(a.attack == 7 and t.attack == 3,
		"[5] swap_attack：攻 3/7 → %d/%d" % [a.attack, t.attack])


# ---------------------------------------------------------------- [6] swap_hp

func _test_swap_hp() -> void:
	var b := _new_battle()
	var a := _u(b, "swh_a", "player", 20, 2, "front", 1)
	a.hp = 18
	var t := _u(b, "swh_t", "enemy", 20, 2, "front", 2)
	t.hp = 5
	b._apply_one_effect(a, {"kind": "swap_hp", "value": 1, "scope": "enemy_unit", "name": "换命"}, {"target": t})
	_check(a.hp == 5 and t.hp == 18, "[6] swap_hp：生命 18/5 → %d/%d" % [a.hp, t.hp])


# ---------------------------------------------------------------- [7] thorns / lifesteal

func _test_thorns_lifesteal() -> void:
	var b := _new_battle()
	var a := _u(b, "th_a", "player", 10, 3, "player_support", 1)
	var t := _u(b, "th_t", "enemy", 10, 1, "front", 2, ["thorns"])
	b.attack_unit(a, t)
	_check(a.hp == 8, "[7] thorns：攻击者挨 1 点荆棘反伤 + 1 反击后 hp=8（实际 %d）" % a.hp)

	var b2 := _new_battle()
	var a2 := _u(b2, "ls_a", "player", 10, 3, "player_support", 1, ["lifesteal"])
	a2.hp = 5
	var t2 := _u(b2, "ls_t", "enemy", 20, 1, "front", 2)
	b2.attack_unit(a2, t2)
	_check(a2.hp == 5 and t2.hp == 17, "[7] lifesteal：先回 1（5→6）再吃 1 反击回到 5（实际 %d，目标 20→%d）" % [a2.hp, t2.hp])


# ---------------------------------------------------------------- [8] last_word

func _test_last_word() -> void:
	var b := _new_battle()
	var ehq: Unit = b._hq_of("enemy")
	var hp0: int = ehq.hp
	var u := _u(b, "lw_u", "player", 1, 1, "front", 1, ["last_word"])
	u.hp = 0
	b._remove_unit(u)
	_check(ehq.hp == hp0 - 2, "[8] last_word：阵亡时敌方总部 %d → %d" % [hp0, ehq.hp])


# ---------------------------------------------------------------- [9] sniper

func _test_sniper() -> void:
	var b := _new_battle()
	var a := _u(b, "sn_a", "player", 10, 3, "player_support", 1, ["sniper"])
	var t := _u(b, "sn_t", "enemy", 10, 1, "enemy_support", 1)
	_check(b.legal_attacks(a).has(t), "[9] sniper：跨两阵线（支援→敌方支援）也能打到")

	var b2 := _new_battle()
	var a2 := _u(b2, "sn_a2", "player", 10, 3, "player_support", 1)
	var t2 := _u(b2, "sn_t2", "enemy", 10, 1, "enemy_support", 1)
	_check(not b2.legal_attacks(a2).has(t2), "[9] 对照：没有 sniper 打不到")


# ---------------------------------------------------------------- [10] berserk / iai

func _test_berserk_iai() -> void:
	var b := _new_battle()
	var a := _u(b, "be_a", "player", 10, 3, "player_support", 1, ["berserk"])
	a.hp = 5
	var t := _u(b, "be_t", "enemy", 20, 0, "front", 2)
	b.attack_unit(a, t)
	_check(t.hp == 15, "[10] berserk：受伤时 3+2=5 攻，目标 20 → %d" % t.hp)

	var b2 := _new_battle()
	var a2 := _u(b2, "ia_a", "player", 10, 3, "player_support", 1, ["iai"])
	var t2 := _u(b2, "ia_t", "enemy", 20, 0, "front", 2)
	b2.attack_unit(a2, t2)
	_check(t2.hp == 15, "[10] iai：打未受伤目标 3+2=5 攻，20 → %d" % t2.hp)


# ---------------------------------------------------------------- [11] tailwind

func _test_tailwind() -> void:
	var b := _new_battle()
	var u := _u(b, "tw_u", "player", 10, 2, "player_support", 1, ["tailwind"])
	b.move_unit(u, "front", 1)
	_check(not u.has_attacked and u.can_attack(),
		"[11] tailwind：上前线后行动刷新，可立即攻击（attacked=%s can_attack=%s）" % [str(u.has_attacked), str(u.can_attack())])


# ---------------------------------------------------------------- [12] bounty

func _test_bounty() -> void:
	var b := _new_battle()
	var a := _u(b, "bo_a", "player", 10, 3, "player_support", 1, ["bounty"])
	var t := _u(b, "bo_t", "enemy", 3, 0, "front", 2)
	var e0: int = b.energy
	b.attack_unit(a, t)
	_check(t.hp <= 0 and b.energy == e0 - 1 + 1,
		"[12] bounty：击杀后 +1 指挥点（能量 %d → %d）" % [e0, b.energy])


# ---------------------------------------------------------------- [13] growth

func _test_growth() -> void:
	var b := _new_battle()
	var g := _u(b, "gr_u", "player", 5, 2, "front", 1, ["growth"])
	for i in range(4):
		b._kw_turn_extras("player")
	_check(g.attack == 5 and g.max_hp == 8 and g.hp == 8,
		"[13] growth：4 次回合开始后攻 2→%d、血上限 5→%d（封顶 3 次）" % [g.attack, g.max_hp])
	_check(g.fired_effects.count("kw_growth") == 3, "[13] growth：计数停在第 3 次（%d）" % g.fired_effects.count("kw_growth"))


# ---------------------------------------------------------------- [14] detain

func _test_detain() -> void:
	var b := _new_battle()
	var a := _u(b, "dt_a", "player", 10, 2, "player_support", 1, ["detain"])
	var t := _u(b, "dt_t", "enemy", 20, 0, "front", 2)
	b.attack_unit(a, t)
	var found := false
	for bf in t.buffs:
		if str(bf.kind) == "forbid_move":
			found = true
	_check(found, "[14] detain：被攻击的敌人挂上 forbid_move（%d 个 buff）" % t.buffs.size())


# ---------------------------------------------------------------- [15] relentless

func _test_relentless() -> void:
	var b := _new_battle()
	var u := _u(b, "rl_u", "player", 10, 2, "front", 1, ["relentless"])
	b._note_damaged(u, 3)
	_check(u.attack == 3, "[15] relentless：受伤后攻击力 2 → %d" % u.attack)


# ---------------------------------------------------------------- [16] winter_veil

func _test_winter_veil() -> void:
	var b := _new_battle()
	var a := _u(b, "wv_a", "player", 10, 3, "player_support", 1)
	var t := _u(b, "wv_t", "enemy", 20, 0, "front", 2, ["winter_veil"])
	b.attack_unit(a, t)
	_check(int(b.credit_freeze.get("player", 0)) == 1,
		"[16] winter_veil：攻击者（player）下回合指挥点 -1（freeze=%d）" % int(b.credit_freeze.get("player", 0)))
