extends SceneTree
## 逼退规则自检（用户定稿的两条）：
##   · 对**前线**单位使用 → 退回其支援阵线；支援阵线已满 → 退回所有者手牌
##   · 对**支援阵线**单位使用 → 直接退回所有者手牌

var checks: int = 0
var fails: int = 0
const EXPECTED_CHECKS := 6
var _table: ReactionTable

func _initialize() -> void:
	print("========== 逼退规则自检 ==========")
	_table = ReactionTable.new()
	_table.load_from_file("res://data/tables/reactions.json")
	_t1()
	_t2()
	_t3()
	print("---------------------------------------")
	print("共 %d 项检查，失败 %d 项" % [checks, fails])
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, EXPECTED_CHECKS])
	if checks != EXPECTED_CHECKS:
		fails += 1
	print("PASS" if fails == 0 else "FAIL")
	quit(0 if fails == 0 else 1)


## 前线单位 → 回支援阵线
func _t1() -> void:
	var b := _battle()
	var u := _u("u1", "enemy")
	b.board.place(u, "front", 1)
	b.board.place(b.board.ENEMY_HQ, "enemy_support", 0)
	_cast_bounce(b, u)
	var p: Array = b.board.position_of(u)
	_ok(not p.is_empty() and str(p[0]) == "enemy_support", "[1] 前线单位被退回支援阵线")
	_ok(b.enemy_hand.size() == 0, "[1] 没有回手牌（支援阵线有空位）")


## 前线单位但支援阵线已满 → 回手牌
func _t2() -> void:
	var b := _battle()
	var u := _u("u2", "enemy")
	b.board.place(u, "front", 1)
	# 塞满敌方支援线（0 号格是 HQ，1..4 四个单位）
	for i in range(4):
		b.board.place(_u("x%d" % i, "enemy"), "enemy_support", i + 1)
	b.board.place(b.board.ENEMY_HQ, "enemy_support", 0)
	var hand0: int = b.enemy_hand.size()
	_cast_bounce(b, u)
	var p: Array = b.board.position_of(u)
	_ok(p.is_empty(), "[2] 支援阵线满 → 单位离场")
	_ok(b.enemy_hand.size() == hand0 + 1, "[2] 单位回到手牌（%d → %d）" % [hand0, b.enemy_hand.size()])


## 支援阵线单位 → 直接回手牌
func _t3() -> void:
	var b := _battle()
	var u := _u("u3", "enemy")
	b.board.place(u, "enemy_support", 2)
	b.board.place(b.board.ENEMY_HQ, "enemy_support", 0)
	# 前线留空，确认「本来在支援线」就直接回手而不是挪位置
	var hand0: int = b.enemy_hand.size()
	_cast_bounce(b, u)
	var p: Array = b.board.position_of(u)
	_ok(p.is_empty(), "[3] 支援阵线单位离场")
	_ok(b.enemy_hand.size() == hand0 + 1, "[3] 直接回到所有者手牌")


## 走真实的特效引擎路径，不直接改数据。
func _cast_bounce(b: Battle, target: Unit) -> void:
	var hq := b._hq_of("player")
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
