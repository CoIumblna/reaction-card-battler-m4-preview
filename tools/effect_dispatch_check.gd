extends SceneTree

const EXPECTED_CHECKS := 7
## 特效派发缺口回归（2026-12-08）：on_destroyed / 场地 summon / also / 特效减伤 / 附着 / 受击 / passive also
var _ok := 0
var _bad := 0
func _ck(c: bool, msg: String) -> void:
	if c: _ok += 1; print("  [ok] ", msg)
	else: _bad += 1; print("  [FAIL] ", msg)

func _mkb() -> Object:
	var b = load("res://src/core/battle.gd").new()
	var deck: Array = []
	var cards = DataLoader.load_cards()
	for i in range(6):
		deck.append(cards[0])
	var me := Unit.from_dict({"id":"p","name":"我方","hp":30,"attack":2,"owner":"player"})
	var foes: Array[Unit] = []
	b.setup(me, foes, deck, ReactionTable.new(), 3)
	b.start_battle()
	if bool(b.get("opening_phase")):
		b.begin_first_turn()
	return b

func _initialize() -> void:
	print("=== [1] on_destroyed 派发不再被 hp<=0 掐死 ===")
	var b = _mkb()
	var src := Unit.from_dict({"id":"g017","name":"优菈","hp":10,"attack":3,"owner":"player","unit_class":"infantry"})
	src.abilities.append("lk_g017_0")  # 阵亡时全体敌方 3 伤
	b.get("board").call("place", src, "player_support", 1)
	var foe := Unit.from_dict({"id":"f1","name":"靶子","hp":5,"attack":1,"owner":"enemy","unit_class":"infantry"})
	b.get("board").call("place", foe, "front", 1)
	src.hp = 0
	b.call("_dispatch_effects", src, "on_destroyed", {}, true)
	_ck(foe.hp <= 0 or foe.hp < 5, "优菈阵亡触发全体伤害（靶子 hp 5→%d）" % foe.hp)

	print("=== [2] 场地 summon ===")
	var b2 = _mkb()
	var units_before: int = b2.call("units_on_board", "player").size()
	var e := {"kind":"summon","scope":"self","value":1,"name":"群玉阁",
		"token_name":"雾气","token_attack":1,"token_hp":2}
	b2.call("_field_fire", "player", e)
	_ck(b2.call("units_on_board", "player").size() == units_before + 1,
		"场地 summon 真的召唤出一个单位（%d→%d）" % [units_before, b2.call("units_on_board","player").size()])

	print("=== [3] 场地 also（also 写成 Dictionary + Array 两种）===")
	var b3 = _mkb()
	# 用敌方测：玩家先手第 1 回合按规则不抽牌（_draw_into 的 first_move 规则），
	# 拿玩家测得先推进回合，会把这条断言变成测规则而不是测 also。
	var hand_before: int = (b3.get("enemy_hand") as Array).size()
	b3.call("_field_fire", "enemy", {"kind":"ramp","scope":"self","value":1,"name":"交织之火",
		"also":{"kind":"draw","value":1,"scope":"self"}})
	_ck((b3.get("enemy_hand") as Array).size() == hand_before + 1,
		"also=Dictionary 的抽 1 生效（敌方手牌 %d→%d）" % [hand_before, (b3.get("enemy_hand") as Array).size()])

	print("=== [4] 特效伤害吃减伤 ===")
	var b4 = _mkb()
	var tank := Unit.from_dict({"id":"g010","name":"诺艾尔","hp":20,"attack":2,"owner":"enemy","unit_class":"infantry"})
	tank.abilities.append("sk_g010_a")   # 受到伤害减 2
	b4.get("board").call("place", tank, "front", 1)
	b4.call("_effect_damage", tank, 5, "", null, "测试炮击", "测试")
	_ck(tank.hp == 20 - 3, "减 2 被动对特效伤害生效（20→%d，期望 17）" % tank.hp)

	print("=== [5] 特效元素伤害会附着 ===")
	var b5 = _mkb()
	var t5 := Unit.from_dict({"id":"x","name":"目标","hp":30,"attack":1,"owner":"enemy","unit_class":"infantry"})
	b5.get("board").call("place", t5, "front", 1)
	b5.call("_effect_damage", t5, 3, "ice", null, "冰伤", "测试")
	_ck(not (t5.auras as Array).is_empty(), "冰元素伤害挂上附着（auras=%d）" % (t5.auras as Array).size())

	print("=== [6] 特效伤害派发 on_damaged ===")
	var b6 = _mkb()
	var h := Unit.from_dict({"id":"g027","name":"胡桃","hp":20,"attack":3,"owner":"player","unit_class":"infantry"})
	h.abilities.append("sk_g027")
	b6.get("board").call("place", h, "player_support", 1)
	var atk_before: int = h.attack
	b6.call("_effect_damage", h, 2, "", null, "测试", "测试")
	_ck(h.attack > atk_before, "受击后攻击力提升（%d→%d）" % [atk_before, h.attack])

	print("=== [7] passive 的 also 在部署时结算 ===")
	var b7 = _mkb()
	var n := Unit.from_dict({"id":"g014","name":"迪奥娜","hp":15,"attack":2,"owner":"player","unit_class":"infantry"})
	n.abilities.append("sk_g014_a")
	n.hp = 10
	b7.get("board").call("place", n, "player_support", 2)
	b7.call("_settle_passive_also", n)
	_ck(n.hp > 10, "passive 的 also 治疗生效（10→%d）" % n.hp)

	print("---------------------------------------")
	print("共 %d 项，失败 %d 项" % [_ok + _bad, _bad])
	print("PASS" if _bad == 0 else "FAIL")
	if _ok + _bad != EXPECTED_CHECKS:
		print("[COVERAGE] 实际 %d 项，期望 %d 项" % [_ok + _bad, EXPECTED_CHECKS])
		_bad += 1
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [_ok + _bad, _bad, EXPECTED_CHECKS])
	quit(0 if _bad == 0 else 1)
