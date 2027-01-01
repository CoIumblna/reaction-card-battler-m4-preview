extends SceneTree
## P0 数据修复自检：把「卡面写的」和「实际结算的」用可执行断言钉死。
##
## 覆盖 8 类 P0 数据 bug（A1~A8 + D2）：
##   A1 召唤物血量：19 张 order 卡的 desc 写 1/2，effect.unit.hp 却是 3
##   A2 断抽方向：o043/o044 的 scope 写 self → 断的是玩家自己
##   A3 穿透语义：g026「穿透伤害」走 damage 分支，被护盾全吃
##   A4 压制丢失：主动技里挂的 suppress 没生效（原用 g011，2026-12-13 换 g023）；
##      g069 用 extra（单位卡路径不读）
##   A5 单体变全体：ao155/ao163/ao311 scope 写 all_friendly → 全体 +1
##   A6 隐藏效果：g060/g038 卡面没写的那段效果（选 (b) 删掉）
##   A7 指令卡双路径：_play_order_for 没有 extra 处理 → AI 打牌少一段
##   A8 o011 带目标打出不再崩（Lead 已修，这里只是回归钉）
##   D2 死数据：passive 的 taunt / no_counter 从不进单位字段
##
## 【写法约定】所有断言都是「可观测结果」，不读实现细节：
##   血量/护盾/攻击力/压制 buff/断抽计数/手牌数/弃牌堆 —— 都是玩家看得见的东西。
##   唯一读源码的地方是 A6 的静态检查（abilities 列表），因为「卡面即事实」本身就是数据断言。
##
## 用法：godot --headless --path . --script res://tools/p0_data_check.gd

const EXPECTED_CHECKS := 82

## A1：desc 写「召唤 1 个 1/2 的召唤物」但 effect.unit.hp = 3 的 19 张。
const A1_IDS := [
	"ao031", "ao036", "ao062", "ao069", "ao083", "ao115", "ao116", "ao208",
	"ao220", "ao221", "ao287", "ao290", "ao293", "ao322", "ao356", "ao385",
	"ao400", "ao401", "ao413",
]

## D2：6 条 passive taunt（卡面写「守域」）
const D2_TAUNT := ["a002", "a032", "a043", "a051", "footman", "ret"]
## D2：4 条 passive no_counter（卡面写「不触发反击」）
const D2_NO_COUNTER := ["a004", "a035", "a062", "dog"]

var checks := 0
var fails := 0
var _table: ReactionTable
var _cards: Dictionary = {}
var _effects: Dictionary = {}


func _initialize() -> void:
	print("========== P0 数据修复自检 ==========")
	_table = ReactionTable.new()
	_table.load_from_file("res://data/tables/reactions.json")
	var cj := DataLoader.load_json("res://data/tables/cards.json")
	for c in cj.get("cards", []):
		if typeof(c) == TYPE_DICTIONARY:
			_cards[str(c.get("id", ""))] = c
	var ej := DataLoader.load_json("res://data/tables/effects.json")
	for e in ej.get("effects", []):
		if typeof(e) == TYPE_DICTIONARY:
			_effects[str(e.get("id", ""))] = e

	_section("A1 召唤物血量与卡面一致", _a1)
	_section("A2 断抽方向（断对手，不断自己）", _a2)
	_section("A3 g026 穿透伤害不被护盾吃掉", _a3)
	_section("A4 压制真的挂上（g023 主动技 / g069 部署）", _a4)
	_section("A5 单体 +1 不变成全体 +1", _a5)
	_section("A6 隐藏效果已删除（卡面即事实）", _a6)
	_section("A7 指令卡双路径一致（_play_order_for 也要结算 extra）", _a7)
	_section("A8 o011 带目标打出不崩", _a8)
	_section("D2 passive 的 taunt / no_counter 生效", _d2)

	print("---------------------------------------")
	if checks != EXPECTED_CHECKS:
		fails += 1
		printerr("断言条数与 EXPECTED_CHECKS 不符：实际 %d，预期 %d" % [checks, EXPECTED_CHECKS])
	print("共 %d 项检查，失败 %d 项" % [checks, fails])
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, EXPECTED_CHECKS])
	print("PASS" if fails == 0 else "FAIL")
	quit(0 if fails == 0 else 1)


# ================================================================ A1
func _a1() -> void:
	for cid in A1_IDS:
		var c: Dictionary = _cards.get(cid, {})
		var e: Dictionary = _effects.get(str(c.get("effect", "")), {})
		var u: Dictionary = e.get("unit", {})
		var want := _desc_token_hp(str(c.get("desc", "")))
		_ok(want > 0 and int(u.get("hp", -1)) == want,
			"[A1] %s 卡面写 1/%d，实际召唤 %d/%d" % [
				cid, want, int(u.get("attack", -1)), int(u.get("hp", -1))])
	# 全量兜底：所有 order 召唤卡都必须和卡面数字一致，防止同类漏网
	var bad: Array = []
	for cid2 in _cards.keys():
		var c2: Dictionary = _cards[cid2]
		if str(c2.get("type", "")) != "order":
			continue
		var e2: Dictionary = _effects.get(str(c2.get("effect", "")), {})
		if str(e2.get("kind", "")) != "summon":
			continue
		var w2 := _desc_token_hp(str(c2.get("desc", "")))
		var u2: Dictionary = e2.get("unit", {})
		if w2 <= 0:
			continue
		if int(u2.get("attack", -1)) != _desc_token_atk(str(c2.get("desc", ""))) \
				or int(u2.get("hp", -1)) != w2:
			bad.append(cid2)
	_ok(bad.is_empty(), "[A1] 全量扫描：%d 张召唤卡与卡面不一致 %s（应为 0 张 / 空）" % [
		bad.size(), str(bad)])


func _desc_token_atk(desc: String) -> int:
	var re := RegEx.new()
	re.compile("(\\d+)\\s*/\\s*(\\d+)")
	var m := re.search(desc)
	return -1 if m == null else int(m.get_string(1))


func _desc_token_hp(desc: String) -> int:
	var re := RegEx.new()
	re.compile("(\\d+)\\s*/\\s*(\\d+)")
	var m := re.search(desc)
	return -1 if m == null else int(m.get_string(2))


# ================================================================ A2
func _a2() -> void:
	for pair in [["o043", 2], ["o044", 2]]:		# 第四十二轮：o043 断抽 1→2
		var cid := str(pair[0])
		var want := int(pair[1])
		var b := _battle(31)
		var card := _card_obj(cid)
		b.hand.append(card)
		b.energy = Battle.KREDIT_CAP
		var played: bool = b.play_card(card, null)
		_ok(played, "[A2] %s 打不出去（费用 %d / 能量 %d）" % [
			cid, int(card.cost), int(b.energy)])
		_ok(int(b.draw_blocked.get("enemy", 0)) == want,
			"[A2] %s 应断对手 %d 次抽牌，实际 enemy=%d" % [
				cid, want, int(b.draw_blocked.get("enemy", 0))])
		_ok(int(b.draw_blocked.get("player", 0)) == 0,
			"[A2] %s 不能断自己（player=%d，应 0）" % [
				cid, int(b.draw_blocked.get("player", 0))])


# ================================================================ A3
func _a3() -> void:
	var b := _battle(41)
	var foe := _unit("shielded_foe", 10, 1, "enemy")
	_place(b, foe, "front", 1)
	foe.shield = 10
	var deployed: bool = b._deploy_unit(_card_obj("g026"), "player")
	_ok(deployed, "[A3] g026 部署成功")
	_ok(foe.hp == 8, "[A3] 对 10 护盾的敌人造成 2 点穿透伤害（hp 10 → %d，应 8）" % foe.hp)
	_ok(foe.shield == 10, "[A3] 穿透不吃护盾（护盾应保持 10，实际 %d）" % foe.shield)


# ================================================================ A4

## 从 cards.json 里读某张卡的**主动技** effect id（trigger == "active"）。
## 写死 id 会让测试在数据重构后静默失效（g011 就是这么坏的），所以按 trigger 查。
func _active_id_of(cid: String) -> String:
	var raw: Dictionary = load("res://src/core/data_loader.gd").load_json(
		"res://data/tables/cards.json")
	var eng := EffectEngine.new()
	eng.load_from_file()
	for c in raw.get("cards", []):
		if str(c.get("id", "")) != cid:
			continue
		for a in (c.get("abilities", []) as Array):
			var e: Dictionary = eng.get_effect(str(a))
			if str(e.get("trigger", "")) == EffectEngine.TRIGGER_ACTIVE:
				return str(a)
	return ""

func _a4() -> void:
	# 【2026-12-13 换人】原来用 g011 菲谢尔的主动技验「主动技里的压制」，
	# 但她在原神背景故事重构里被改成了 bounce（逼退），不再带压制 ——
	# 断言自然失效。换 g023 重云：主动技 kind=suppress，是真的压制型主动技。
	# （判据不变：验「主动技的 suppress 到底有没有挂上 buff」，不是验某张卡。）
	var b := _battle(51)
	var foe := _unit("g023_foe", 20, 1, "enemy")
	_place(b, foe, "front", 1)
	b._deploy_unit(_card_obj("g023"), "player")
	var gu := _find(b, "g023", "player")
	b.energy = Battle.KREDIT_CAP
	var eid := _active_id_of("g023")
	_ok(eid != "", "[A4] g023 有主动技（id=%s）" % eid)
	var okc: bool = b.use_unit_active(gu, eid, foe)
	_ok(okc, "[A4] g023 主动技「%s」能开出来" % eid)
	_ok(_has_buff(foe, "suppressed"), "[A4] g023 主动技后目标应被压制（suppressed）")

	# g069 on_deploy：damage 之外还要压制（原来写 extra:"suppress"，单位卡路径不读）
	var b2 := _battle(53)
	var foe2 := _unit("g069_foe", 20, 1, "enemy")
	_place(b2, foe2, "front", 1)
	var d2: bool = b2._deploy_unit(_card_obj("g069"), "player")
	_ok(d2, "[A4] g069 部署成功")
	_ok(_has_buff(foe2, "suppressed"), "[A4] g069 部署后目标应被压制（suppressed）")


# ================================================================ A5
func _a5() -> void:
	for cid in ["ao155", "ao163", "ao311"]:
		var b := _battle(61)
		var a1 := _unit("ally1", 8, 2, "player")
		var a2 := _unit("ally2", 8, 2, "player")
		var a3 := _unit("ally3", 8, 2, "player")
		_place(b, a1, "player_support", 1)
		_place(b, a2, "player_support", 2)
		_place(b, a3, "player_support", 3)
		var card := _card_obj(cid)
		b.hand.append(card)
		b.energy = Battle.KREDIT_CAP
		var played: bool = b.play_card(card, a2)
		_ok(played, "[A5] %s 打不出去（需要指 1 个友军）" % cid)
		_ok(a2.attack == 3, "[A5] %s 指定目标应 +1 攻（2 → %d，应 3）" % [cid, a2.attack])
		_ok(a1.attack == 2 and a3.attack == 2,
			"[A5] %s 不能波及其它友军（应为 2/2，实际 %d/%d）" % [cid, a1.attack, a3.attack])


# ================================================================ A6
func _a6() -> void:
	var g060: Dictionary = _cards.get("g060", {})
	_ok(not _arr(g060.get("abilities")).has("sk_g060"),
		"[A6] g060 身上已没有卡面没写的 sk_g060（部署打 3）")
	var g038: Dictionary = _cards.get("g038", {})
	_ok(not _arr(g038.get("abilities")).has("sk_g038"),
		"[A6] g038 身上已没有卡面没写的 sk_g038（攻击后相邻友军 +3）")
	# 第三十八轮孤儿清理：这两个旧定义已删（target_check 的夹具已改挂 hc8 / ks1）
	_ok(_effects.get("sk_g060", {}).is_empty()
		and _effects.get("sk_g038", {}).is_empty(),
		"[A6] effects.json 里 sk_g060 / sk_g038 的旧定义已清掉（孤儿清理）")

	# 行为：g060 部署不再对敌方造成隐藏的 3 点伤害
	var b := _battle(71)
	var foe := _unit("g060_foe", 20, 1, "enemy")
	_place(b, foe, "front", 1)
	var hp0 := foe.hp
	var d1: bool = b._deploy_unit(_card_obj("g060"), "player")
	_ok(d1, "[A6] g060 部署成功")
	_ok(foe.hp == hp0, "[A6] g060 部署不该再打敌方（hp %d → %d）" % [hp0, foe.hp])

	# 行为：g038 攻击后不再给相邻友军 +3
	var b2 := _battle(73)
	var d2: bool = b2._deploy_unit(_card_obj("g038"), "player")
	var gi := _find(b2, "g038", "player")
	var ally := _unit("g038_ally", 8, 2, "player")
	_place(b2, ally, "player_support", 2)
	var foe2 := _unit("g038_foe", 20, 1, "enemy")
	_place(b2, foe2, "front", 2)
	b2.energy = Battle.KREDIT_CAP
	gi.reset_actions()
	var atk0 := ally.attack
	var atk_ok: bool = b2.attack_unit(gi, foe2)
	_ok(atk_ok, "[A6] g038 攻击失败（前置部署=%s）" % str(d2))
	_ok(ally.attack == atk0,
		"[A6] g038 攻击不该给相邻友军 +3（攻击力 %d → %d）" % [atk0, ally.attack])


# ================================================================ A7
## 敌方（AI / PlayerAgent）走的是 _play_order_for，第二段效果必须和玩家路径一致。
func _a7() -> void:
	# o015：治疗 4 + 攻击力 +1
	var b := _battle(81)
	var ally := _unit("o015_ally", 8, 2, "enemy")
	ally.hp = 4
	_place(b, ally, "enemy_support", 2)
	var played := _play_enemy(b, "o015", ally)
	_ok(played, "[A7] o015 经 _play_order_for 打不出去")
	_ok(ally.attack == 3, "[A7] o015 第二段「攻击力 +1」丢失（2 → %d，应 3）" % ally.attack)
	_ok(ally.hp == 8, "[A7] o015 第一段治疗 4 点失效（4 → %d，应 8）" % ally.hp)

	# o034：抽 2 + 弃对手牌库顶 1
	var b2 := _battle(83)
	var h0: int = b2.enemy_hand.size()
	var d0: int = (b2._discard_of("player") as Array).size()
	var played2 := _play_enemy(b2, "o034", null)
	_ok(played2, "[A7] o034 经 _play_order_for 打不出去")
	# 注意：mill 弃的是**对手牌库顶**（我方牌库），施法方手牌净 +2，不是 +1。
	_ok((b2.enemy_hand as Array).size() == h0 + 2,
		"[A7] o034 抽 2 张失效（手牌 %d → %d，应 +2）" % [
			h0, (b2.enemy_hand as Array).size()])
	_ok((b2._discard_of("player") as Array).size() == d0 + 1,
		"[A7] o034 第二段「弃对手牌库顶」丢失（弃牌堆 %d → %d，应 +1）" % [
			d0, (b2._discard_of("player") as Array).size()])

	# o054：治疗 2 + 护盾 1
	var b3 := _battle(85)
	var ally3 := _unit("o054_ally", 8, 2, "enemy")
	ally3.hp = 5
	_place(b3, ally3, "enemy_support", 2)
	var played3 := _play_enemy(b3, "o054", ally3)
	_ok(played3, "[A7] o054 经 _play_order_for 打不出去")
	_ok(ally3.hp == 7, "[A7] o054 治疗 2 失效（5 → %d，应 7）" % ally3.hp)
	_ok(ally3.shield == 1, "[A7] o054 第二段「护盾 +1」丢失（护盾 %d，应 1）" % ally3.shield)

	# o055：攻击力 +2 且护盾 +1（第三十六轮去重：原 extra shield2 改为 also shield 1，
	# 描述同步改成「获得 1 点护盾」—— 跟着数据改，判的是「写的就是结算的」）
	var b4 := _battle(87)
	var ally4 := _unit("o055_ally", 8, 2, "enemy")
	_place(b4, ally4, "enemy_support", 2)
	var played4 := _play_enemy(b4, "o055", ally4)
	_ok(played4, "[A7] o055 经 _play_order_for 打不出去")
	_ok(ally4.attack == 4, "[A7] o055 攻击力 +2 失效（2 → %d，应 4）" % ally4.attack)
	_ok(ally4.shield == 1, "[A7] o055 第二段「护盾 +1」丢失（护盾 %d，应 1）" % ally4.shield)

	# o059：全体友军治疗 3 且各 +1 护盾
	var b5 := _battle(89)
	var e1 := _unit("o059_a", 8, 2, "enemy")
	e1.hp = 5
	var e2 := _unit("o059_b", 6, 2, "enemy")
	e2.hp = 1
	_place(b5, e1, "enemy_support", 2)
	_place(b5, e2, "enemy_support", 3)
	var played5 := _play_enemy(b5, "o059", null)
	_ok(played5, "[A7] o059 经 _play_order_for 打不出去")
	_ok(e1.hp == 8, "[A7] o059 治疗 3 失效（5 → %d，应 8）" % e1.hp)
	_ok(e2.hp == 4, "[A7] o059 治疗 3 失效（1 → %d，应 4）" % e2.hp)
	_ok(e1.shield == 1 and e2.shield == 1,
		"[A7] o059 第二段「全体 +1 护盾」丢失（%d / %d，应 1/1）" % [e1.shield, e2.shield])

	# 两条路径必须逐项一致：同一张 o054 分别走玩家路径与 _play_order_for
	var bp := _battle(91)
	var pa := _unit("eq_a", 8, 2, "player")
	pa.hp = 5
	_place(bp, pa, "player_support", 2)
	var cp := _card_obj("o054")
	bp.hand.append(cp)
	bp.energy = Battle.KREDIT_CAP
	var okp: bool = bp.play_card(cp, pa)
	var be := _battle(91)
	var ea := _unit("eq_a", 8, 2, "enemy")
	ea.hp = 5
	_place(be, ea, "enemy_support", 2)
	var oke := _play_enemy(be, "o054", ea)
	_ok(okp and oke and pa.hp == ea.hp and pa.shield == ea.shield,
		"[A7] 玩家路径与 _play_order_for 结果不一致（hp %d/%d，护盾 %d/%d）" % [
			pa.hp, ea.hp, pa.shield, ea.shield])


## 经「敌方 / AI」那条路径打一张指令卡（与 PlayAgent 用的是同一个入口）。
func _play_enemy(b: Battle, cid: String, target: Unit) -> bool:
	var card := _card_obj(cid)
	b.enemy_hand.append(card)
	b.enemy_energy = Battle.KREDIT_CAP
	b.enemy_max_energy = Battle.KREDIT_CAP
	return bool(b._play_order_for("enemy", card, target))


# ================================================================ A8
func _a8() -> void:
	var b := _battle(101)
	var foe := _unit("o011_foe", 8, 1, "enemy")
	_place(b, foe, "front", 1)
	var card := _card_obj("o011")
	b.hand.append(card)
	b.energy = Battle.KREDIT_CAP
	var hq0: int = b.board.ENEMY_HQ.hp
	var played: bool = b.play_card(card, foe)
	_ok(played, "[A8] o011 带目标打出返回 false（原来会抛 Card.owner 崩溃）")
	_ok(b.board.ENEMY_HQ.hp == hq0 - 2,
		"[A8] o011 应对敌方总部造成 2 点伤害（%d → %d）" % [hq0, b.board.ENEMY_HQ.hp])
	_ok(_has_buff(foe, "suppressed"), "[A8] o011 的 extra「压制」应挂在目标身上")


# ================================================================ D2
func _d2() -> void:
	# taunt：卡面写「守域」，实战 has_taunt() 必须为真
	for cid in D2_TAUNT:
		var b := _battle(111)
		var card := _card_obj(cid)
		b.energy = Battle.KREDIT_CAP
		var okd: bool = b._deploy_unit(card, "player")
		var u := _find(b, cid, "player")
		_ok(okd and u != null and u.has_taunt(),
			"[D2] %s 卡面写「守域」，部署后 has_taunt() == true" % cid)
	# no_counter：卡面写「不触发反击」→ 攻击后自己不吃反击伤害
	var b2 := _battle(113)
	b2._deploy_unit(_card_obj("a004"), "player")
	var atk_unit := _find(b2, "a004", "player")
	_ok(atk_unit != null and _has_buff(atk_unit, "no_counter"),
		"[D2] a004 部署后拿到 no_counter 标记（卡面写「不触发反击」）")
	# 目标放在部署之后：避免 a004 的 on_deploy（处决）先把靶子打残
	var tough := _unit("a004_foe", 30, 8, "enemy")
	_place(b2, tough, "front", 2)
	b2.energy = Battle.KREDIT_CAP
	atk_unit.reset_actions()
	var hp_before: int = atk_unit.hp
	var atk_ok: bool = b2.attack_unit(atk_unit, tough)
	_ok(atk_ok and atk_unit.hp == hp_before,
		"[D2] a004 攻击后仍吃了反击伤害（hp %d → %d，应不变）" % [hp_before, atk_unit.hp])
	# no_counter 是一次性 buff，回合开始必须补回来（否则第二下就恢复反击）
	b2._dispatch_turn_start("player")
	_ok(_has_buff(atk_unit, "no_counter"),
		"[D2] a004 的 no_counter 用掉后回合开始会补回来")
	# 另外三条 no_counter 单位也要在部署时拿到标记
	for cid2 in ["a035", "a062", "dog"]:
		var b3 := _battle(115)
		b3.energy = Battle.KREDIT_CAP
		var okd3: bool = b3._deploy_unit(_card_obj(cid2), "player")
		var u3 := _find(b3, cid2, "player")
		_ok(okd3 and u3 != null and _has_buff(u3, "no_counter"),
			"[D2] %s 部署后拿到 no_counter 标记（卡面写「不触发反击」）" % cid2)


# ================================================================ 基础设施
func _section(title: String, fn: Callable) -> void:
	var c0 := checks
	var f0 := fails
	print("---- %s ----" % title)
	fn.call()
	print("   %s（%d 项，失败 %d）" % ["OK" if fails == f0 else "NG", checks - c0, fails - f0])


## 照抄 tools/bounce_check.gd / order_audit.gd 的建局法（Battle 是 RefCounted，不能 free）。
func _battle(seed_value: int = 1) -> Battle:
	var b := Battle.new()
	var p := Unit.from_dict({"id": "p", "name": "P", "hp": 60})
	var e := Unit.from_dict({"id": "e", "name": "E", "hp": 9999})
	var foes: Array[Unit] = [e]
	var deck: Array = DataLoader.load_deck("res://data/decks/player_deck.json")
	b.setup(p, foes, deck, _table, seed_value)
	b.ai_sides = {"player": false, "enemy": false}
	b.first_move = "player"
	b.start_battle()
	b.begin_first_turn()
	b.energy = Battle.KREDIT_CAP
	b.max_energy = Battle.KREDIT_CAP
	b.enemy_energy = Battle.KREDIT_CAP
	b.enemy_max_energy = Battle.KREDIT_CAP
	return b


func _card_obj(cid: String) -> Card:
	var d: Dictionary = (_cards.get(cid, {}) as Dictionary).duplicate(true)
	d["count"] = 1
	return Card.from_dict(d)


func _unit(id: String, hp: int, atk: int, owner: String, cls: String = "infantry") -> Unit:
	var u := Unit.new()
	u.id = id
	u.display_name = id
	u.max_hp = hp
	u.hp = hp
	u.attack = atk
	u.base_attack = atk
	u.owner = owner
	u.unit_class = cls
	return u


func _place(b: Battle, u: Unit, line: String, idx: int) -> void:
	b.board.place(u, line, idx)


func _find(b: Battle, cid: String, owner: String) -> Unit:
	for line in Board.LINES:
		for u in b.board.units_in(line):
			if u != null and str(u.id) == cid and u.owner == owner:
				return u
	return null


func _has_buff(u: Unit, kind: String) -> bool:
	if u == null:
		return false
	for b in u.buffs:
		if str(b.kind) == kind:
			return true
	return false


func _arr(v) -> Array:
	return v if typeof(v) == TYPE_ARRAY else []


func _ok(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  [ok]   %s" % msg)
	else:
		fails += 1
		printerr("  [FAIL] %s" % msg)
