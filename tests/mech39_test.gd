extends "res://tests/lib/test_base.gd"
## 第三十九轮：6 种新 effect kind + 12 条新关键词 验收测试
##
## 运行：
##   ... --headless --path . --script res://tests/mech39_test.gd
##
## 覆盖：
##   kind   grant_keyword / set_stat / discard_random / credit_freeze / clone_unit / amplify
##   通用词条 trample 踏碎 / undying 不屈 / zeal 狂热 / regen 再生 / sunder 穿甲
##   国专属   ballad 诗篇(蒙德) contract 契约(璃月) static 静电(稻妻)
##            erudition 博识(须弥) condemn 定罪(枫丹) bloodlust 嗜战(纳塔) frostbite 霜噬(至冬)

const EXPECTED_CHECKS := 33
var table: ReactionTable


func _initialize() -> void:
	print("========== 第三十九轮 · 6 种新机制 + 12 条新关键词 ==========")
	table = ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")
	_test_data()
	_test_grant_keyword()
	_test_set_stat()
	_test_discard_random()
	_test_credit_freeze()
	_test_clone_unit()
	_test_amplify()
	_test_trample_undying()
	_test_attack_keywords()
	_test_regen_ballad()
	_test_sunder()
	_test_contract()
	_test_erudition_bloodlust_frostbite()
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
	b.setup(player, foes, deck, table, 20261230)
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


func _last_log(b: Battle) -> String:
	var ll: Array = b.log_lines
	return str(ll[ll.size() - 1]) if not ll.is_empty() else ""


# ---------------------------------------------------------------- [0] 数据

func _test_data() -> void:
	var K: Array = EffectKinds.KINDS
	var ok := true
	for k in ["grant_keyword", "set_stat", "discard_random", "credit_freeze", "clone_unit", "amplify"]:
		if not K.has(k):
			ok = false
	_check(ok and K.size() == 60, "[0] EffectKinds.KINDS 含第三十九轮 6 个新 kind（现共 %d 种）" % K.size())

	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/tables/keywords.json"))
	var kws := {}
	for e in raw.get("keywords", []):
		if typeof(e) == TYPE_DICTIONARY:
			kws[str(e.get("id", ""))] = e
	var nk := ["trample", "undying", "zeal", "regen", "sunder",
		"ballad", "contract", "static", "erudition", "condemn", "bloodlust", "frostbite"]
	var allok := true
	for k in nk:
		if not kws.has(k) or not bool(kws[k].get("implemented", false)) \
				or str(kws[k].get("desc_en", "")) == "" or str(kws[k].get("name_en", "")) == "":
			allok = false
	_check(allok, "[0] keywords.json 有 12 条新词条（implemented / 中英齐全）")

	var ed: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/tables/effects.json"))
	var r39: Array = []
	for e in ed.get("effects", []):
		if typeof(e) == TYPE_DICTIONARY and str(e.get("id", "")).begins_with("r39_"):
			r39.append(e)
	_check(r39.size() == 15, "[0] effects.json 新增 15 条 r39_* 特效（实际 %d）" % r39.size())

	var jc: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/tables/cards.json"))
	var referenced := {}
	var kwused := {}
	for c in jc.get("cards", []):
		if typeof(c) != TYPE_DICTIONARY:
			continue
		var ab: Variant = c.get("abilities", [])
		if ab != null:
			for a in ab:
				referenced[str(a)] = true
		var kk: Variant = c.get("keywords", [])
		if kk != null:
			for k in kk:
				kwused[str(k)] = true
	var missing: Array = []
	for e in r39:
		if not referenced.has(str(e.get("id", ""))):
			missing.append(str(e.get("id", "")))
	_check(missing.is_empty(), "[0] 15 条 r39_* 特效都被卡牌 abilities 引用（缺 %s）" % str(missing))
	var kmissing: Array = []
	for k in nk:
		if not kwused.has(k):
			kmissing.append(k)
	_check(kmissing.is_empty(), "[0] 12 条新词条都至少被 1 张单位卡使用（缺 %s）" % str(kmissing))


# ---------------------------------------------------------------- [1] grant_keyword

func _test_grant_keyword() -> void:
	var b := _new_battle()
	var u := _u(b, "ally", "player", 5, 2, "player_support", 1)
	var e := {"kind": "grant_keyword", "keyword": "blitz", "scope": "friendly_unit", "name": "风之诗"}
	var ok := _apply(b, e, {"target": u})
	_check(ok and u.has_keyword("blitz"), "[1] grant_keyword：友军获得「闪击」")
	var n0: int = u.keywords.size()
	_apply(b, e, {"target": u})
	_check(u.keywords.size() == n0, "[1] grant_keyword：重复施加不重复追加（%d 条）" % u.keywords.size())


# ---------------------------------------------------------------- [2] set_stat

func _test_set_stat() -> void:
	var b := _new_battle()
	var foe := _u(b, "foe", "enemy", 10, 4, "front", 1)
	_apply(b, {"kind": "set_stat", "stat": "attack", "value": 0, "scope": "enemy_unit", "name": "缴械"}, {"target": foe})
	_check(foe.attack == 0, "[2] set_stat：敌方攻击力被设为 0（缴械）")
	_apply(b, {"kind": "set_stat", "stat": "hp", "value": 3, "scope": "enemy_unit", "name": "沉溺"}, {"target": foe})
	_check(foe.max_hp == 3 and foe.hp <= 3, "[2] set_stat：敌方最大生命被设为 3（%d/%d）" % [foe.hp, foe.max_hp])


# ---------------------------------------------------------------- [3] discard_random

func _test_discard_random() -> void:
	var b := _new_battle()
	while b.enemy_hand.size() < 3 and b.enemy_deck.size() > 0:
		var c: Card = b.enemy_deck[b.enemy_deck.size() - 1]
		b.enemy_deck.remove_at(b.enemy_deck.size() - 1)
		b.enemy_hand.append(c)
	var h0: int = b.enemy_hand.size()
	var d0: int = b.enemy_discard.size()
	var ok := _apply(b, {"kind": "discard_random", "value": 1, "scope": "self", "name": "夜袭"})
	_check(ok and b.enemy_hand.size() == h0 - 1 and b.enemy_discard.size() == d0 + 1,
		"[3] discard_random：对手手牌 %d → %d、弃牌堆 %d → %d" % [h0, b.enemy_hand.size(), d0, b.enemy_discard.size()])
	b.enemy_hand.clear()
	var ok2 := _apply(b, {"kind": "discard_random", "value": 1, "scope": "self", "name": "夜袭"})
	_check(not ok2, "[3] discard_random：对手没手牌时返回 false（不报错）")


# ---------------------------------------------------------------- [4] credit_freeze

func _test_credit_freeze() -> void:
	var b := _new_battle()
	var ok := _apply(b, {"kind": "credit_freeze", "value": 1, "scope": "self", "name": "寒潮"})
	_check(ok and int(b.credit_freeze.get("enemy", 0)) == 1, "[4] credit_freeze：给敌方挂上 1 点冻结")
	b.enemy_max_energy = 2
	b._enemy_turn(false)
	_check(b.enemy_energy == b.enemy_max_energy - 1 and int(b.credit_freeze.get("enemy", 0)) == 0,
		"[4] credit_freeze：敌方回合开始只能用作 %d 点（满 %d）并清零" % [b.enemy_energy, b.enemy_max_energy])


# ---------------------------------------------------------------- [5] clone_unit

func _test_clone_unit() -> void:
	var b := _new_battle()
	var t := _u(b, "cl", "player", 6, 3, "player_support", 1, ["guard"])
	t.abilities.append("sk_g001")
	t.auras.append({"element": "fire", "amount": 1.0, "duration": 0, "innate": false})
	var n0: int = b.units_on_board("player").size()
	var ok := _apply(b, {"kind": "clone_unit", "value": 1, "scope": "friendly_unit", "name": "镜影分身"}, {"target": t})
	_check(ok and b.units_on_board("player").size() == n0 + 1, "[5] clone_unit：支援线多了一个复制体")
	var dup: Unit = null
	var phq: Unit = b._hq_of("player")
	for u in b.units_on_board("player"):
		if u != t and u != phq:
			dup = u
	_check(dup != null and dup.attack == 3 and dup.max_hp == 6 and dup.has_keyword("guard"),
		"[5] clone_unit：复制体继承攻击/生命/关键词（%s）" % (str(dup.attack) + "/" + str(dup.max_hp) if dup != null else "-"))
	_check(dup != null and dup.abilities.is_empty() and (dup.auras as Array).size() == 1,
		"[5] clone_unit：复制体不复制技能（abilities=%d），继承当前元素附着（auras=%d）" % [
			dup.abilities.size() if dup != null else -1, (dup.auras as Array).size() if dup != null else -1])


# ---------------------------------------------------------------- [6] amplify

func _test_amplify() -> void:
	var b := _new_battle()
	var u := _u(b, "amp", "player", 5, 3, "player_support", 1)
	var ok := _apply(b, {"kind": "amplify", "value": 2, "multiplier": 2, "scope": "friendly_unit", "name": "战意高昂"}, {"target": u})
	_check(ok and u.attack == 6, "[6] amplify：攻击力 3 → %d（翻倍）" % u.attack)


# ---------------------------------------------------------------- [7] trample / undying

func _test_trample_undying() -> void:
	var b := _new_battle()
	var atk := _u(b, "tr_atk", "player", 10, 5, "player_support", 1, ["trample"])
	var foe := _u(b, "tr_foe", "enemy", 3, 1, "front", 1)
	var ehq: Unit = b._hq_of("enemy")
	var hq0: int = ehq.hp
	var killed: bool = b.attack_unit(atk, foe) and foe.hp <= 0
	_check(killed, "[7] 踏碎：攻击击杀目标")
	_check(ehq.hp == hq0 - 2, "[7] 踏碎：溢出 2 点伤害打到敌方总部（%d → %d）" % [hq0, ehq.hp])

	var b2 := _new_battle()
	var atk2 := _u(b2, "tr2_atk", "player", 10, 5, "player_support", 1)
	var foe2 := _u(b2, "tr2_foe", "enemy", 3, 1, "front", 1)
	var ehq2: Unit = b2._hq_of("enemy")
	var hq2: int = ehq2.hp
	b2.attack_unit(atk2, foe2)
	_check(ehq2.hp == hq2, "[7] 对照：无踏碎时敌方总部不掉血（%d）" % ehq2.hp)

	var b3 := _new_battle()
	var imm := _u(b3, "imm", "player", 2, 1, "player_support", 1, ["undying"])
	imm.take_damage(9)
	_check(imm.hp == 1, "[7] 不屈：首次致命伤害后保留 1 点生命（hp=%d）" % imm.hp)
	imm.take_damage(9)
	_check(imm.hp == 0, "[7] 不屈：第二次致命伤害正常阵亡（hp=%d）" % imm.hp)


# ---------------------------------------------------------------- [8] zeal / condemn / static

func _test_attack_keywords() -> void:
	var b := _new_battle()
	var atk := _u(b, "zeal_atk", "player", 10, 2, "front", 1, ["zeal"])
	var ehq: Unit = b._hq_of("enemy")
	var h0: int = ehq.hp
	var ok := b.attack_unit(atk, ehq)
	_check(ok and ehq.hp == h0 - 4, "[8] 狂热：攻击敌方总部 +2 伤害（%d → %d，期望 4）" % [h0, ehq.hp])

	var b2 := _new_battle()
	var a2 := _u(b2, "cond_atk", "player", 10, 2, "player_support", 1, ["condemn"])
	var f2 := _u(b2, "cond_foe", "enemy", 10, 1, "front", 1)
	f2.marked = 2
	b2.attack_unit(a2, f2)
	_check(f2.hp == 6, "[8] 定罪：攻击已立案敌人 +2 伤害（hp %d，期望 6）" % f2.hp)

	var b3 := _new_battle()
	var a3 := _u(b3, "sta_atk", "player", 10, 2, "player_support", 1, ["static"])
	var f3 := _u(b3, "sta_foe", "enemy", 10, 1, "front", 1)
	b3._apply_aura(f3, "fire", 1.0, a3)
	b3.attack_unit(a3, f3)
	_check(f3.hp == 7, "[8] 静电：目标带元素附着时 +1 伤害（hp %d，期望 7）" % f3.hp)


# ---------------------------------------------------------------- [9] regen / ballad

func _test_regen_ballad() -> void:
	var b := _new_battle()
	b.turn = 5
	var rg := _u(b, "rg", "player", 4, 1, "player_support", 1, ["regen"])
	rg.max_hp = 10
	rg.hp = 4
	b._kw_turn_extras("player")
	_check(rg.hp == 5, "[9] 再生：己方回合开始回复 1 点生命（4 → %d）" % rg.hp)

	var h0: int = b.hand.size()
	_u(b, "ballad_u", "player", 5, 1, "front", 1, ["ballad"])
	b._kw_turn_extras("player")
	_check(b.hand.size() == h0 + 1, "[9] 诗篇：前线单位在场时回合开始抽 1 张（%d → %d）" % [h0, b.hand.size()])


# ---------------------------------------------------------------- [10] sunder

func _test_sunder() -> void:
	var b := _new_battle()
	var a := _u(b, "su_atk", "player", 10, 3, "player_support", 1, ["sunder"])
	var f := _u(b, "su_foe", "enemy", 10, 1, "front", 1, ["heavy_armor:1"])
	b.attack_unit(a, f)
	_check(f.hp == 7, "[10] 穿甲：无视重甲减伤（hp %d，期望 7）" % f.hp)

	var b2 := _new_battle()
	var a2 := _u(b2, "su2_atk", "player", 10, 3, "player_support", 1)
	var f2 := _u(b2, "su2_foe", "enemy", 10, 1, "front", 1, ["heavy_armor:1"])
	b2.attack_unit(a2, f2)
	_check(f2.hp == 8, "[10] 对照：无穿甲时重甲减 1（hp %d，期望 8）" % f2.hp)


# ---------------------------------------------------------------- [11] contract

func _test_contract() -> void:
	var b := _new_battle()
	var c := _u(b, "con", "player", 3, 1, "player_support", 1, ["contract"])
	var ally := _u(b, "con_ally", "player", 5, 2, "player_support", 2)
	c.hp = 0
	b._remove_unit(c)
	_check(ally.attack == 3, "[11] 契约：阵亡时己方全体攻击力 +1（2 → %d）" % ally.attack)


# ---------------------------------------------------------------- [12] erudition / bloodlust / frostbite

func _test_erudition_bloodlust_frostbite() -> void:
	var b := _new_battle()
	var a := _u(b, "eru", "player", 10, 2, "player_support", 1, ["erudition"])
	_u(b, "eru_f", "enemy", 10, 1, "front", 1)
	var h0: int = b.hand.size()
	b.attack_unit(a, _unit_at(b, "front", 1, "enemy"))
	_check(b.hand.size() == h0 + 1, "[12] 博识：攻击后抽 1 张（%d → %d）" % [h0, b.hand.size()])

	var b2 := _new_battle()
	var a2 := _u(b2, "bl", "player", 10, 2, "player_support", 1, ["bloodlust"])
	var f2 := _u(b2, "bl_f", "enemy", 2, 1, "front", 1)
	b2.attack_unit(a2, f2)
	_check(f2.hp <= 0 and a2.attack == 3, "[12] 嗜战：击杀后永久攻击力 +1（2 → %d）" % a2.attack)

	var b3 := _new_battle()
	var a3 := _u(b3, "fr", "player", 10, 2, "player_support", 1, ["frostbite"])
	_u(b3, "fr_f", "enemy", 10, 1, "front", 1)
	b3.attack_unit(a3, _unit_at(b3, "front", 1, "enemy"))
	_check(int(b3.credit_freeze.get("enemy", 0)) == 1,
		"[12] 霜噬：攻击后敌方下回合指挥点 -1（freeze=%d）" % int(b3.credit_freeze.get("enemy", 0)))


func _unit_at(b: Battle, line: String, idx: int, owner: String) -> Unit:
	for u in b.board.units_in(line):
		if u != null and u.owner == owner:
			var pos: Array = b.board.position_of(u)
			if not pos.is_empty() and int(pos[1]) == idx:
				return u
	return null
