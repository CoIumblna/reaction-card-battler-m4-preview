extends SceneTree
## 攻击判据一致性自检（bug A 回归测试）。
##
## bug A 原状：`legal_attacks()` 和 `attack_unit()` 各写一份判据，漂移出三条 ——
##   ① 目标带烟幕 smoke（除非攻击者有 pierce_smoke）
##   ② 目标隐蔽 is_covert()（除非攻击者有 ignores_target()）
##   ③ 守域 taunt 的强制拦截
## 于是调用方反复挑中 core 必然拒绝的目标：`pvp_check --seed 5` 实测 3845 次空转卡在 turn 14。
##
## 本脚本是**对拍测试（parity test）**：对同一批攻击者 × 目标组合，
##   · 用 legal_attacks() 问「能不能打」（UI / AI / PlayerAgent 的视角）
##   · 用 attack_unit() 真打一次（core 结算的视角）
## 两者结论必须**逐对完全一致**。任何一条判据再漂移，这里立刻红。
##
## 跑法：godot --headless --script res://tools/attack_parity_check.gd

var checks: int = 0
var fails: int = 0
const EXPECTED_CHECKS := 20
var _table: ReactionTable


func _initialize() -> void:
	print("========== 攻击判据一致性自检（bug A 回归） ==========")
	_table = ReactionTable.new()
	_table.load_from_file("res://data/tables/reactions.json")
	_parity_smoke()
	_parity_covert()
	_parity_taunt()
	_parity_plain()
	print("---------------------------------------")
	print("共 %d 项检查，失败 %d 项" % [checks, fails])
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, EXPECTED_CHECKS])
	if checks != EXPECTED_CHECKS:
		fails += 1
	print("PASS" if fails == 0 else "FAIL")
	quit(0 if fails == 0 else 1)


## 烟幕：不能被普通单位攻击，但 pierce_smoke 能。
func _parity_smoke() -> void:
	var plain := _u("plain", "player", 3, 3)
	var smokey := _u("smoke", "enemy", 2, 2)
	smokey.smoke = true
	var piercer := _u("piercer", "player", 3, 3)
	piercer.keywords.append("pierce_smoke")
	_case("[烟幕] 普通单位 vs 烟幕单位", plain, smokey, false)
	_case("[烟幕] 穿烟单位 vs 烟幕单位", piercer, smokey, true)


## 隐蔽：不能被主动指定为目标，但 ignores_target（炮兵/轰炸机）能。
func _parity_covert() -> void:
	var plain := _u("plain2", "player", 3, 3)
	var covert := _u("covert", "enemy", 2, 2)
	covert.keywords.append("covert")
	var arty := _u("arty", "player", 3, 3)
	arty.unit_class = "artillery"
	_case("[隐蔽] 普通单位 vs 隐蔽单位", plain, covert, false)
	_case("[隐蔽] 炮兵 vs 隐蔽单位", arty, covert, true)


## 守域：敌方场上有守域单位时，不能越过它打别人（含总部）。
func _parity_taunt() -> void:
	# 目标不是守域，但同阵营有守域单位 → 被拦
	var atk := _u("atk", "player", 4, 4)
	var other := _u("other", "enemy", 2, 2)
	var guard := _u("guard", "enemy", 2, 2)
	guard.taunt = 1
	_case("[守域] 越过守域打非守域单位", atk, other, false, guard)
	# 直接打守域单位本身 → 可以
	_case("[守域] 直接打守域单位本身", atk, guard, true)
	# 没有守域时打同一个目标 → 可以
	_case("[守域] 无敌方守域时打同一目标", atk, other, true)


## 常规判据（回归保护：别把正常攻击也拦掉了）。
func _parity_plain() -> void:
	var atk := _u("atk2", "player", 4, 4)
	var tgt := _u("tgt", "enemy", 3, 3)
	_case("[常规] 相邻线普通攻击", atk, tgt, true)
	# 钱不够
	var poor := _u("poor", "player", 4, 4)
	poor.operation_cost = 99
	_case("[常规] 指挥点不足", poor, tgt, false)
	# 不同阵营但不在射程内（未移动的普通单位只能打相邻线；这里跨两线）
	var far := _u("far", "player", 3, 3)
	var far_tgt := _u("far_tgt", "enemy", 3, 3)
	_case("[常规] 跨两条线（近战够不到）", far, far_tgt, false, null, true)


## 核心对拍：同一组棋盘上，legal_attacks() 的结论和 attack_unit() 的结论必须一致。
## 做法是造两个**完全等价**的 Battle：一个只问，一个真打。
func _case(label: String, attacker: Unit, target: Unit, expect: bool,
		extra_friend: Unit = null, attacker_in_front: bool = false) -> void:
	var ask := _battle(attacker, target, extra_friend, attacker_in_front)
	var act := _battle(attacker, target, extra_friend, attacker_in_front)

	var a_atk: Unit = _find(ask, str(attacker.id))
	var a_tgt: Unit = _find(ask, str(target.id))
	var legal: bool = ask.legal_attacks(a_atk).has(a_tgt)

	var d_atk: Unit = _find(act, str(attacker.id))
	var d_tgt: Unit = _find(act, str(target.id))
	var accepted: bool = act.attack_unit(d_atk, d_tgt)

	_ok(legal == accepted, "%s：legal_attacks() 与 attack_unit() 结论一致（%s）" % [
		label, str(legal)])
	_ok(legal == expect, "%s：期望 %s，实际 %s" % [label, str(expect), str(legal)])


func _battle(attacker: Unit, target: Unit, extra_friend: Unit, attacker_in_front: bool) -> Battle:
	var b := Battle.new()
	var me := _u("me", "player", 1, 20)
	b.setup(me, [] as Array[Unit], [], _table, 11)
	b.ai_sides = {"player": false, "enemy": false}
	b.turn = 2
	b.energy = 30
	b.enemy_energy = 30
	b.board.setup()
	b.board.place(me, "player_support", 1)
	var line := "front" if attacker_in_front else "player_support"
	# 【必须用克隆】attack_unit() 会改单位状态（has_attacked / 掉血），
	# 同一个 Unit 对象被多个用例复用的话，第二个用例会带着 has_attacked=true 进场，
	# 于是「能不能打」永远为 false —— 用例之间必须完全隔离。
	b.board.place(_clone(attacker), line, 2)
	# 目标默认放敌方前线（与攻击者相邻线）
	b.board.place(_clone(target), "front", 3)
	if extra_friend != null:
		b.board.place(_clone(extra_friend), "enemy_support", 2)
	return b


## 深拷贝一个 Unit（走 Unit 自己的字段，避免用例之间互相污染）。
func _clone(u: Unit) -> Unit:
	var d := {
		"id": u.id, "name": u.display_name, "owner": u.owner,
		"attack": u.attack, "hp": u.hp, "max_hp": u.max_hp,
		"cost": u.operation_cost, "operation_cost": u.operation_cost,
		"unit_class": u.unit_class, "element": u.element,
		"keywords": u.keywords.duplicate(),
		"abilities": u.abilities.duplicate(),
	}
	var c := Unit.from_dict(d)
	c.smoke = u.smoke
	c.taunt = u.taunt
	return c


func _find(b: Battle, id: String) -> Unit:
	for line in Board.LINES:
		for u in b.board.units_in(line):
			if u != null and str(u.id) == id:
				return u
	return null


func _u(id: String, owner: String, atk: int, hp: int) -> Unit:
	return Unit.from_dict({
		"id": id, "name": id, "owner": owner,
		"attack": atk, "hp": hp,
		"cost": 1, "operation_cost": 1,
	})


func _ok(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  [ok]   %s" % msg)
	else:
		fails += 1
		printerr("  [FAIL] %s" % msg)
