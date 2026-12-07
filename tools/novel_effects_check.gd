extends SceneTree

const EXPECTED_CHECKS := 14
var _ok := 0
var _bad := 0
func _ck(c: bool, msg: String) -> void:
	if c: _ok += 1; print("  [ok] ", msg)
	else: _bad += 1; print("  [FAIL] ", msg)

func _mkb() -> Object:
	var b = load("res://src/core/battle.gd").new()
	var deck: Array = []
	var cards = DataLoader.load_cards()
	for i in range(8): deck.append(cards[i])
	var me := Unit.from_dict({"id":"p","name":"我方","hp":30,"attack":2,"owner":"player"})
	var foes: Array[Unit] = []
	b.setup(me, foes, deck, ReactionTable.new(), 5)
	b.start_battle()
	if bool(b.get("opening_phase")): b.begin_first_turn()
	return b

func _u(id: String, owner: String, hp: int = 20) -> Unit:
	return Unit.from_dict({"id":id,"name":id,"hp":hp,"attack":4,"owner":owner,"unit_class":"infantry","element":"fire"})

func _initialize() -> void:
	print("=== drain 汲取 ===")
	var b = _mkb()
	var src := _u("src","player"); b.get("board").call("place", src, "player_support", 1)
	src.hp = 10
	var t1 := _u("t1","enemy"); b.get("board").call("place", t1, "front", 1)
	b.call("_apply_one_effect", src, {"kind":"drain","scope":"enemy_unit","value":3,"name":"汲取","element":"fire"}, {"target":t1})
	_ck(src.hp > 10, "drain 按伤害回血（10→%d）" % src.hp)

	print("=== taunt 守域 ===")
	var b2 = _mkb()
	var g := _u("g","enemy"); b2.get("board").call("place", g, "front", 1)
	g.taunt = 2
	var atk := _u("a","player"); b2.get("board").call("place", atk, "player_support", 1)
	var other := _u("o","enemy"); b2.get("board").call("place", other, "front", 2)
	var blocked: bool = not bool(b2.call("attack_unit", atk, other))
	_ck(blocked, "守域拦住对其它敌人的攻击")
	_ck(bool(b2.call("attack_unit", atk, g)), "但可以直接打守域单位本身")

	print("=== element_shift 染色 ===")
	var b3 = _mkb()
	var u3 := _u("u3","player"); b3.get("board").call("place", u3, "player_support", 1)
	b3.call("_apply_one_effect", u3, {"kind":"element_shift","scope":"self","value":0,"name":"染色","element":"ice"}, {})
	_ck(u3.element == "ice", "攻击元素被染成 ice（现 %s）" % u3.element)

	print("=== aura_drain 元素汲取 ===")
	var b4 = _mkb()
	var s4 := _u("s4","player"); b4.get("board").call("place", s4, "player_support", 1)
	var t4 := _u("t4","enemy"); b4.get("board").call("place", t4, "front", 1)
	t4.auras.append({"element":"water","amount":1.0,"duration":2})
	var sh0: int = s4.shield
	b4.call("_apply_one_effect", s4, {"kind":"aura_drain","scope":"enemy_unit","value":2,"name":"吸取"}, {"target":t4})
	_ck((t4.auras as Array).is_empty() and s4.shield > sh0, "抽走附着 + 获得护盾（%d→%d）" % [sh0, s4.shield])

	print("=== mirror 镜像 ===")
	var b5 = _mkb()
	var s5 := _u("s5","player"); b5.get("board").call("place", s5, "player_support", 1)
	b5.set("_last_order_card", {"id":"o001","name":"送你一程","type":"order","cost":2,
		"element":"none","kind":"damage","target":"enemy","power":4,"effect":"ord_o001","count":1})
	var hand0: int = (b5.get("hand") as Array).size()
	b5.call("_apply_one_effect", s5, {"kind":"mirror","scope":"self","value":0,"name":"镜像"}, {})
	_ck((b5.get("hand") as Array).size() == hand0 + 1, "复制一张指令卡进手牌（%d→%d）" % [hand0, (b5.get("hand") as Array).size()])

	print("=== purge 净化 ===")
	var b6 = _mkb()
	var s6 := _u("s6","player"); b6.get("board").call("place", s6, "player_support", 1)
	var t6 := _u("t6","enemy"); b6.get("board").call("place", t6, "front", 1)
	t6.auras.append({"element":"water","amount":1.0,"duration":2})
	t6.add_buff(Buff.make("burn", 2, 1))
	b6.call("_apply_one_effect", s6, {"kind":"purge","scope":"enemy_unit","value":0,"name":"净化"}, {"target":t6})
	_ck((t6.auras as Array).is_empty() and (t6.buffs as Array).is_empty(), "净化清空附着与增益")

	print("=== siphon 抽能 ===")
	var b7 = _mkb()
	var s7 := _u("s7","player"); b7.get("board").call("place", s7, "player_support", 1)
	var t7 := _u("t7","enemy"); b7.get("board").call("place", t7, "front", 1)
	b7.set("enemy_energy", 3)
	var pe0: int = int(b7.get("energy"))
	b7.call("_apply_one_effect", s7, {"kind":"siphon","scope":"enemy_unit","value":1,"name":"抽能"}, {"target":t7})
	_ck(int(b7.get("enemy_energy")) == 2 and int(b7.get("energy")) == pe0 + 1,
		"敌方 -1 我方 +1（敌 3→%d，我 %d→%d）" % [int(b7.get("enemy_energy")), pe0, int(b7.get("energy"))])

	print("=== blood_pact 血契 ===")
	var b8 = _mkb()
	var s8 := _u("s8","player"); b8.get("board").call("place", s8, "player_support", 1)
	s8.hp = 20
	var t8 := _u("t8","player"); b8.get("board").call("place", t8, "player_support", 2)
	var a0: int = t8.attack
	b8.call("_apply_one_effect", s8, {"kind":"blood_pact","scope":"friendly_unit","value":2,"name":"血契"}, {"target":t8})
	_ck(s8.hp == 18 and t8.attack == a0 + 4, "自身 -2 血、友军 +4 攻（自 %d，攻 %d→%d）" % [s8.hp, a0, t8.attack])

	print("=== chain 连锁 ===")
	var b9 = _mkb()
	var s9 := _u("s9","player"); b9.get("board").call("place", s9, "player_support", 1)
	var t9 := _u("t9","enemy",30); b9.get("board").call("place", t9, "front", 1)
	var tA := _u("tA","enemy",30); b9.get("board").call("place", tA, "front", 2)
	t9.auras.append({"element":"fire","amount":1.0,"duration":2})
	tA.auras.append({"element":"fire","amount":1.0,"duration":2})
	b9.call("_apply_one_effect", s9, {"kind":"chain","scope":"enemy_unit","value":3,"name":"连锁","element":"lightning"}, {"target":t9})
	_ck(tA.hp < 30, "同元素其它敌人被连锁（30→%d）" % tA.hp)


	print("=== steal_buff 夺取 ===")
	var b10 = _mkb()
	var s10 := _u("s10","player"); b10.get("board").call("place", s10, "player_support", 1)
	var t10 := _u("t10","enemy",30); b10.get("board").call("place", t10, "front", 1)
	t10.add_buff(Buff.make("guard_up", 2, 3))          # 给目标一个增益
	var n_before: int = s10.buffs.size()
	b10.call("_apply_one_effect", s10, {"kind":"steal_buff","scope":"enemy_unit","value":1,"name":"夺取"}, {"target":t10})
	_ck(s10.buffs.size() == n_before + 1 and t10.buffs.is_empty(), "夺取把增益搬到自己身上（自 %d→%d，敌 %d）" % [
		n_before, s10.buffs.size(), t10.buffs.size()])

	print("=== push_back 爆裂击退 ===")
	var b11 = _mkb()
	var s11 := _u("s11","player"); b11.get("board").call("place", s11, "player_support", 1)
	var t11 := _u("t11","enemy",30); b11.get("board").call("place", t11, "front", 2)
	var hp11: int = t11.hp
	b11.call("_apply_one_effect", s11, {"kind":"push_back","scope":"enemy_unit","value":3,"name":"击退","element":"fire"}, {"target":t11})
	var pos11: Array = b11.get("board").call("position_of", t11)
	_ck(t11.hp == hp11 - 3 and not pos11.is_empty() and str(pos11[0]) == "enemy_support",
		"击退：掉 3 血且被逼回敌方支援线（线 %s，hp %d→%d）" % [
			"无" if pos11.is_empty() else str(pos11[0]), hp11, t11.hp])

	print("=== reflect 镜反 ===")
	var b12 = _mkb()
	var s12 := _u("s12","player"); b12.get("board").call("place", s12, "player_support", 1)
	# 攻击必须跨线（同线不相邻），所以靶子放敌方支援线、攻击者放前线。
	var t12 := _u("t12","enemy",30); b12.get("board").call("place", t12, "enemy_support", 2)
	t12.reflect = 1
	t12.reflect_used = false
	var atk12 := _u("a12","player"); b12.get("board").call("place", atk12, "front", 2)
	atk12.has_attacked = 0
	var ahp: int = atk12.hp
	b12.set("energy", 12)
	b12.call("attack_unit", atk12, t12)
	_ck(atk12.hp < ahp, "镜反把伤害弹回攻击者（攻 %d→%d）" % [ahp, atk12.hp])

	print("=== seal 封印 ===")
	var b13 = _mkb()
	var s13 := _u("s13","player"); b13.get("board").call("place", s13, "player_support", 1)
	var t13 := _u("t13","enemy",30); b13.get("board").call("place", t13, "front", 1)
	b13.call("_apply_one_effect", s13, {"kind":"seal","scope":"enemy_unit","value":1,"name":"封印","duration":1}, {"target":t13})
	var sealed := false
	for bf in t13.buffs:
		if str(bf.kind) == "sealed":
			sealed = true
	_ck(sealed, "封印给目标挂上 sealed 状态")
	print("---------------------------------------")
	print("共 %d 项，失败 %d 项" % [_ok + _bad, _bad])
	print("PASS" if _bad == 0 else "FAIL")
	if _ok + _bad != EXPECTED_CHECKS:
		print("[COVERAGE] 实际 %d 项，期望 %d 项" % [_ok + _bad, EXPECTED_CHECKS])
		_bad += 1
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [_ok + _bad, _bad, EXPECTED_CHECKS])
	quit(0 if _bad == 0 else 1)
