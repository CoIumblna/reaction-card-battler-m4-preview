extends SceneTree
## 总部保护自检（bug B 回归测试）。
##
## bug B 原状：指向总部的 `bounce` 会把总部从棋盘摘掉 ——
##   use_unit_active() 判目标只查「活着 / 在场上 / owner 对」，总部三条全满足
##   → board.remove(t) 摘掉 slots["player_support"][0]
##   → _hq_dead() 拿到 null → is_over() 永远 false、总部技能全被拒、
##     outcome() 永远 RUNNING，而总部血量仍显示 20（**静默死局**）。
##
## 本脚本用四条真实入口（特效引擎 / 单位主动技能 / 总部主动技能 / 自动选靶）
## 分别打总部，断言：总部仍在原位、血量不变、局不会因此变成「永远打不完」。
##
## 跑法：godot --headless --script res://tools/hq_guard_check.gd

var checks: int = 0
var fails: int = 0
const EXPECTED_CHECKS := 13
var _table: ReactionTable


func _initialize() -> void:
	print("========== 总部保护自检（bug B 回归） ==========")
	_table = ReactionTable.new()
	_table.load_from_file("res://data/tables/reactions.json")
	_t1_enemy_hq_bounce()
	_t2_player_hq_bounce()
	_t3_use_unit_active_rejects_hq()
	_t4_use_hq_active_rejects_hq()
	_t5_auto_target_never_picks_hq()
	print("---------------------------------------")
	print("共 %d 项检查，失败 %d 项" % [checks, fails])
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, EXPECTED_CHECKS])
	if checks != EXPECTED_CHECKS:
		fails += 1
	print("PASS" if fails == 0 else "FAIL")
	quit(0 if fails == 0 else 1)


## ① 特效引擎直接打敌方总部：总部必须留在 enemy_support#0。
func _t1_enemy_hq_bounce() -> void:
	var b := _battle()
	var hq: Unit = b.board.ENEMY_HQ
	var hp0: int = hq.hp
	_cast_bounce(b, hq)
	var p: Array = b.board.position_of(hq)
	_ok(not p.is_empty(), "[1] 敌方总部仍在棋盘上（没被摘掉）")
	_ok(not p.is_empty() and str(p[0]) == "enemy_support" and int(p[1]) == 0,
		"[1] 敌方总部仍在 enemy_support#0")
	_ok(hq.hp == hp0, "[1] 敌方总部血量不变（%d）" % hp0)
	_ok(b.board.unit_at("enemy_support", 0) != null, "[1] _hq_dead 不会拿到 null")


## ② 同一路径打我方总部。
func _t2_player_hq_bounce() -> void:
	var b := _battle()
	var hq: Unit = b.board.PLAYER_HQ
	_cast_bounce(b, hq)
	var p: Array = b.board.position_of(hq)
	_ok(not p.is_empty(), "[2] 我方总部仍在棋盘上")
	_ok(not p.is_empty() and str(p[0]) == "player_support" and int(p[1]) == 0,
		"[2] 我方总部仍在 player_support#0")
	_ok(not b.hand.has(hq) and not b.enemy_hand.has(hq), "[2] 总部没有混进任何一方手牌")


## ③ 单位主动技能（真实路径 use_unit_active）指总部应被拒。
func _t3_use_unit_active_rejects_hq() -> void:
	var b := _battle()
	var hq: Unit = b.board.ENEMY_HQ
	var u := _u("caster", "player")
	u.abilities.append("test_bounce_active")
	b.board.place(u, "player_support", 1)
	_inject(b, {
		"id": "test_bounce_active", "name": "驱逐", "kind": "bounce",
		"scope": "enemy_unit", "value": 1, "trigger": "active", "cost": 0,
	})
	var ok := b.use_unit_active(u, "test_bounce_active", hq)
	_ok(not ok, "[3] use_unit_active 拒绝把敌方总部当逼退目标")
	_ok(not b.board.position_of(hq).is_empty(), "[3] 敌方总部仍在棋盘上")


## ④ 总部主动技能（真实路径 use_hq_active）指总部应被拒。
func _t4_use_hq_active_rejects_hq() -> void:
	var b := _battle()
	var hq: Unit = b.board.ENEMY_HQ
	var my_hq: Unit = b.board.PLAYER_HQ
	my_hq.abilities.append("test_bounce_hq")
	_inject(b, {
		"id": "test_bounce_hq", "name": "驱逐", "kind": "bounce",
		"scope": "enemy_unit", "value": 1, "trigger": "active", "cost": 0,
	})
	var ok := b.use_hq_active("player", "test_bounce_hq", hq)
	_ok(not ok, "[4] use_hq_active 拒绝把敌方总部当逼退目标")
	_ok(not b.board.position_of(hq).is_empty(), "[4] 敌方总部仍在棋盘上")


## ⑤ 不指目标（走 _auto_target）时也不能选中总部。
func _t5_auto_target_never_picks_hq() -> void:
	var b := _battle()
	var e := {
		"id": "test_bounce_auto", "name": "逼退", "kind": "bounce",
		"scope": "enemy_unit", "value": 1, "trigger": "on_deploy",
	}
	var hq: Unit = b._hq_of("player")
	b._apply_effect_on_targets(hq, e, {}, "测试")
	_ok(not b.board.position_of(b.board.ENEMY_HQ).is_empty(), "[5] 自动选靶不会把敌方总部摘掉")
	_ok(b.board.unit_at("enemy_support", 0) != null, "[5] enemy_support#0 仍是总部")


# ---------------------------------------------------------------- helpers
func _inject(b: Battle, e: Dictionary) -> void:
	b.effect_engine.effects.append(e)
	b.effect_engine._by_id[str(e["id"])] = e


func _cast_bounce(b: Battle, target: Unit) -> void:
	var hq: Unit = b._hq_of("player")
	var e := {
		"id": "test_bounce", "name": "逼退", "kind": "bounce",
		"scope": "enemy_unit", "value": 1, "trigger": "on_deploy",
	}
	b._apply_effect_on_targets(hq, e, {"target": target}, "测试")


func _battle() -> Battle:
	var b := Battle.new()
	var me := _u("p", "player")
	var foes: Array[Unit] = []
	b.setup(me, foes, [], _table, 3)
	b.ai_sides = {"player": false, "enemy": false}
	b.turn = 2
	b.energy = 20
	b.enemy_energy = 20
	b.board.setup()
	b.board.place(me, "player_support", 1)
	return b


func _u(id: String, owner: String) -> Unit:
	return Unit.from_dict({"id": id, "name": id, "hp": 8, "attack": 2, "owner": owner})


func _ok(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  [ok]   %s" % msg)
	else:
		fails += 1
		printerr("  [FAIL] %s" % msg)
