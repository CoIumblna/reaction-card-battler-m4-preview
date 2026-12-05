extends SceneTree
## 伤害数值自检：核对「主伤害 + 反应附加 − 减伤 − 护盾」这条链的实际结果。
##
## 用户反馈「伤害计算可能有问题」，这里逐项对账，把每一段都钉死。

var checks: int = 0
var fails: int = 0
const EXPECTED_CHECKS := 10
var _table: ReactionTable


func _initialize() -> void:
	print("========== 伤害数值自检 ==========")
	_table = ReactionTable.new()
	_table.load_from_file("res://data/tables/reactions.json")
	_t_plain()
	_t_reaction()
	_t_shield_and_armor()
	print("---------------------------------------")
	print("共 %d 项检查，失败 %d 项" % [checks, fails])
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, EXPECTED_CHECKS])
	if checks != EXPECTED_CHECKS:
		fails += 1
	print("PASS" if fails == 0 else "FAIL")
	quit(0 if fails == 0 else 1)


## 无附着、无减伤：打多少掉多少（攻击力 5）
func _t_plain() -> void:
	var b := _battle()
	var a := _u("a", "player", 5)
	var t := _u("t", "enemy", 1)
	b.board.place(a, "player_support", 1)
	b.board.place(t, "front", 1)
	b.energy = 20
	var hp0 := t.hp
	_check(b.attack_unit(a, t), "[1] 攻击成功")
	_check(t.hp == hp0 - 5, "[1] 攻击力 5 → 目标掉 5（%d → %d）" % [hp0, t.hp])


## 带附着触发反应：主伤害仍是攻击力，反应追加固定值
func _t_reaction() -> void:
	var b := _battle()
	var a := _u("a", "player", 5)
	a.element = "lightning"
	var t := _u("t", "enemy", 1)
	t.hp = 40
	t.max_hp = 40
	t.auras.append({"element": "fire", "amount": 1.0, "duration": 2})
	b.board.place(a, "player_support", 1)
	b.board.place(t, "front", 1)
	b.energy = 20
	var hp0 := t.hp
	b.attack_unit(a, t)
	# 雷打火 = 超载：主伤 5 + 追加 2 = 7
	_check(t.hp == hp0 - 7, "[2] 超载：5 + 2 = 掉 7（实际掉 %d）" % (hp0 - t.hp))
	_check(int(t.auras.size()) == 0, "[2] 超载吃掉附着（剩 %d 槽）" % t.auras.size())


## 护盾先吃伤害、重甲再减伤 —— 顺序必须是「减伤 → 护盾 → 血」
func _t_shield_and_armor() -> void:
	# 护盾吸收
	var b := _battle()
	var a := _u("a", "player", 5)
	var t := _u("t", "enemy", 1)
	t.shield = 3
	b.board.place(a, "player_support", 1)
	b.board.place(t, "front", 1)
	b.energy = 20
	var hp0 := t.hp
	b.attack_unit(a, t)
	_check(t.shield == 0, "[3] 护盾 3 被打空（剩 %d）" % t.shield)
	_check(t.hp == hp0 - 2, "[3] 溢出 2 点打到血（掉 %d）" % (hp0 - t.hp))

	# 重甲 2：5 点伤害只吃 3
	var b2 := _battle()
	var a2 := _u("a2", "player", 5)
	var t2 := _u("t2", "enemy", 1)
	t2.keywords.append("heavy_armor:2")
	t2.hp = 40
	t2.max_hp = 40
	b2.board.place(a2, "player_support", 1)
	b2.board.place(t2, "front", 1)
	b2.energy = 20
	var hp1 := t2.hp
	b2.attack_unit(a2, t2)
	_check(t2.hp == hp1 - 3, "[4] 重甲 2：5 点只吃 3（掉 %d）" % (hp1 - t2.hp))

	# 免疫：伤害 0
	var b3 := _battle()
	var a3 := _u("a3", "player", 5)
	a3.element = "fire"
	var t3 := _u("t3", "enemy", 1)
	t3.hp = 40
	t3.max_hp = 40
	t3.immunities.append("fire")
	b3.board.place(a3, "player_support", 1)
	b3.board.place(t3, "front", 1)
	b3.energy = 20
	var hp2 := t3.hp
	b3.attack_unit(a3, t3)
	_check(t3.hp == hp2, "[5] 静态免疫：火属性攻击 0 伤害")
	_check(int(t3.auras.size()) == 0, "[5] 免疫目标不挂附着")

	# 反击也要走同一套：防御方反击攻击方
	var b4 := _battle()
	var a4 := _u("a4", "player", 5)
	var t4 := _u("t4", "enemy", 3)
	t4.hp = 40
	t4.max_hp = 40
	a4.hp = 40
	a4.max_hp = 40
	b4.board.place(a4, "player_support", 1)
	b4.board.place(t4, "front", 1)
	b4.energy = 20
	var ahp0 := a4.hp
	b4.attack_unit(a4, t4)
	_check(a4.hp == ahp0 - 3, "[6] 反击：目标攻击力 3 → 我方掉 3（掉 %d）" % (ahp0 - a4.hp))


func _battle() -> Battle:
	var b := Battle.new()
	var me := _u("p", "player", 1)
	var foes: Array[Unit] = []
	b.setup(me, foes, [], _table, 5)
	b.ai_sides = {"player": false, "enemy": false}
	b.board.setup()
	b.board.place(me, "player_support", 2)
	b.turn = 2
	b.energy = 20
	return b


func _u(id: String, owner: String, atk: int) -> Unit:
	return Unit.from_dict({
		"id": id, "name": id, "hp": 10, "attack": atk,
		"owner": owner, "operation_cost": 1,
	})


func _check(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  [ok]   %s" % msg)
	else:
		fails += 1
		printerr("  [FAIL] %s" % msg)
