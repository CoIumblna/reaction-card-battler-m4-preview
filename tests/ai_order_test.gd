extends SceneTree
## M3.8a 验收测试（待实现）：AI 会打指令卡
##
## 运行：
##   ... --headless --path . --script res://tests/pending/ai_order_test.gd
##
## 规格：docs/implementation-tasks.md §43.A
## 目标行为：`_ai(owner)` 每回合的出牌顺序 = ①指令卡（能量内可多张）→ ②出兵 → ③前压 → ④攻击。
##   评估函数 `_score_order(card, target) -> int`，≥1 分才打；选目标 `_pick_order_target(card, owner) -> Unit`。
##   ⚠ owner 参数是必需的：`_ai(owner)` 两侧都会跑，选目标要知道给谁选（§43.A.2 已修正）。
##
## 【启用方式】实现全绿后：Move-Item tests\pending\ai_order_test.gd tests\ 然后 git add。
##
## ⚠ 写本文件时踩过的硬约束（别重犯）：
##   1. 未实现的函数**不能裸调**，连 `obj.call("xxx")` 都会抛 SCRIPT ERROR 并中断 `_initialize`
##      → 进程挂到 run_tests.bat 的 90 s 超时，结果是 [HUNG] 而不是 [PENDING]。必须 has_method 门卫。
##   2. `has_method()` 看不到 static func，但 `_score_order` / `_pick_order_target` 是实例方法，没问题。
##   3. `_ai` 是私有方法，但 GDScript 不做访问控制，`b._ai("player")` 可以直接调。

var failures: int = 0
var checks: int = 0
var table: ReactionTable

## 全绿时应执行的检查项数（少执行一条也算红，防「静默跳过」）。
const EXPECTED_CHECKS := 20


func _initialize() -> void:
	print("========== AI 打指令卡测试（M3.8a） ==========")
	table = ReactionTable.new()
	if not table.load_from_file("res://data/tables/reactions.json"):
		printerr("[FATAL] 反应表加载失败")
		quit(2)
		return

	_test_can_play()
	_test_score_order()
	_test_pick_target()
	_test_economy()
	_test_reproducible()

	if checks != EXPECTED_CHECKS:
		printerr("  [FAIL] [COVERAGE] 覆盖不完整：本文件应执行 %d 项检查，实际 %d 项（有测试段被跳过 / 运行期脚本报错打断）" % [EXPECTED_CHECKS, checks])
		failures += 1

	print("---------------------------------------")
	print("共 %d 项检查，失败 %d 项" % [checks, failures])
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, failures, EXPECTED_CHECKS])
	if failures == 0:
		print("PASS")
		quit(0)
	else:
		print("FAIL")
		quit(1)


# ---------------------------------------------------------------- 辅助

func _check(condition: bool, message: String) -> void:
	checks += 1
	if condition:
		print("  [ok]   %s" % message)
	else:
		failures += 1
		printerr("  [FAIL] %s" % message)


func _check_eq(actual, expected, message: String) -> void:
	_check(actual == expected, "%s（期望 %s，实际 %s）" % [message, str(expected), str(actual)])


## 门卫：方法不存在就直接记一条红并跳过本段（绝不能裸调，见文件头坑 1）。
func _require(obj: Object, method: String, section: String) -> bool:
	checks += 1
	if obj.has_method(method):
		print("  [ok]   %s 已有 %s()" % [section, method])
		return true
	failures += 1
	printerr("  [FAIL] %s：还没有 %s()（等 §43.A 实现）" % [section, method])
	return false


func _new_battle() -> Battle:
	var b := Battle.new()
	var player := Unit.from_dict({ "id": "player", "name": "旅行者", "hp": 60 })
	var enemy := Unit.from_dict({ "id": "enemy", "name": "训练假人", "hp": 9999 })
	var enemies: Array[Unit] = [enemy]
	b.setup(player, enemies, [], table, 20261201)
	b.first_move = "player"
	b.start_battle()
	# start_battle() 只建好开局状态（opening_phase=true），必须再走一次
	# begin_first_turn() 才真正进入第一回合 —— 真实对局由 battle_screen 调它。
	# 漏掉这一步时 PlayerAgent._can_act() 会因 is_opening() 为真而返回空动作表，
	# 表现为「AI 一张牌都不打」，而 core 本身是对的。
	b.begin_first_turn()
	return b


func _order(id: String, cost: int, kind: String, power: int, element: String = Element.NONE) -> Card:
	var d := {
		"id": id, "name": id, "type": "order", "cost": cost,
		"element": element, "kind": kind, "power": power,
	}
	var default_target := "enemy" if kind == "damage" else "self"
	d["target"] = default_target
	return Card.from_dict(d)


func _unit(id: String, hp: int, attack: int = 1, owner: String = "player") -> Unit:
	return Unit.from_dict({ "id": id, "name": id, "hp": hp, "attack": attack, "owner": owner })


# ---------------------------------------------------------------- [1] 能打

func _test_can_play() -> void:
	print("[1] 能打：AI 回合结束后手牌里的伤害指令卡被打出去了")
	var b := _new_battle()
	b.board.ENEMY_HQ.hp = 24
	b.energy = 5
	var bolt := _order("fire_bolt_ai", 1, "damage", 5, Element.FIRE)
	b.hand.append(bolt)
	var hand_before := b.hand.size()

	b._ai("player")

	_check(not b.hand.has(bolt), "[1] 打出的指令卡离开 AI 手牌")
	_check_eq(b.hand.size(), hand_before - 1, "[1] 手牌少一张")
	_check(b.board.ENEMY_HQ.hp <= 19, "[1] 敌方 HQ 掉了 ≥5 血（实际 %d，起始 24）" % b.board.ENEMY_HQ.hp)


# ---------------------------------------------------------------- [2] 评估

func _test_score_order() -> void:
	print("[2] 评估函数 _score_order：能击杀 / 过量 / 白打")
	var b := _new_battle()
	if not _require(b, "_score_order", "[2]"):
		return

	var bolt := _order("fire_bolt_ai", 1, "damage", 5, Element.FIRE)
	var five := _unit("five", 5, 1, "enemy")
	var one := _unit("one", 1, 1, "enemy")
	b.board.place(five, "enemy_support", 1)
	b.board.place(one, "enemy_support", 2)

	var s_five: int = int(b.call("_score_order", bolt, five))
	var s_one: int = int(b.call("_score_order", bolt, one))
	_check(s_five > 0, "[2] 打 5 血目标评分 > 0（实际 %d）" % s_five)
	_check(s_one < s_five, "[2] 打 1 血目标（过量 4）评分低于打 5 血（%d < %d）" % [s_one, s_five])

	# 满血清盾、场上没人缺盾 → 不该打
	var guard := _order("guard_ai", 1, "shield", 6)
	var full := _unit("full", 20, 1, "player")
	full.shield = 8
	b.board.place(full, "player_support", 1)
	var s_shield: int = int(b.call("_score_order", guard, full))
	_check(s_shield <= 0, "[2] 没人缺盾时护盾卡评分 ≤ 0（实际 %d）" % s_shield)


# ---------------------------------------------------------------- [3] 选目标

func _test_pick_target() -> void:
	print("[3] 选目标：能击杀的最便宜目标优先 / 没目标就不打")
	var b := _new_battle()
	if not _require(b, "_pick_order_target", "[3]"):
		return

	var bolt := _order("fire_bolt_ai", 1, "damage", 5, Element.FIRE)
	var fat := _unit("fat", 8, 1, "enemy")
	var thin := _unit("thin", 2, 1, "enemy")
	b.board.place(fat, "enemy_support", 1)
	b.board.place(thin, "enemy_support", 2)
	var picked: Unit = b.call("_pick_order_target", bolt, "player")
	_check(picked != null and picked.id == "thin", "[3] 一 8 血一 2 血 → 选 2 血（能击杀优先），实际选 %s" % ("null" if picked == null else picked.id))

	# heal 卡：己方只有 HQ（HQ 不吃 heal）→ 没有合法目标 → 返回 null，且 _ai 不报错
	b.board.remove(fat)
	b.board.remove(thin)
	var mend := _order("mend_ai", 2, "heal", 6)
	b.hand.append(mend)
	var no_target: Unit = b.call("_pick_order_target", mend, "player")
	_check(no_target == null, "[3] heal 卡没有非 HQ 目标时返回 null（实际 %s）" % ("null" if no_target == null else no_target.id))
	b._ai("player")
	_check(b.hand.has(mend), "[3] 没有合法目标时不硬打，卡留在手里")


# ---------------------------------------------------------------- [4] 经济

func _test_economy() -> void:
	print("[4] 经济：能量不够不打 / 连打两张扣费正确 / 用的是自己那一方的能量")
	var b := _new_battle()
	b.board.ENEMY_HQ.hp = 24
	b.energy = 1
	var dear := _order("heavy_ai", 2, "damage", 10, Element.FIRE)
	b.hand.append(dear)
	b._ai("player")
	_check(b.hand.has(dear), "[4] 能量 1、卡费 2 → 不打")
	_check_eq(b.energy, 1, "[4] 打不起的卡不扣费")

	var b2 := _new_battle()
	b2.board.ENEMY_HQ.hp = 30
	b2.energy = 4
	b2.hand.append(_order("bolt_a", 1, "damage", 5, Element.FIRE))
	b2.hand.append(_order("bolt_b", 1, "damage", 5, Element.FIRE))
	b2._ai("player")
	_check_eq(b2.energy, 2, "[4] 连打两张各 1 费 → 能量 4 → 2")

	# AI 打牌必须用自己那一方的能量（enemy 侧不能花玩家的 energy）
	var b3 := _new_battle()
	b3.board.PLAYER_HQ.hp = 30
	b3.energy = 5
	b3.enemy_energy = 5
	b3.enemy_hand.append(_order("bolt_enemy", 1, "damage", 5, Element.FIRE))
	b3._ai("enemy")
	_check_eq(b3.energy, 5, "[4] 敌方 AI 打牌不花玩家的能量")

	_check(true, "[4] _ai 在敌方侧跑完没有报错")


# ---------------------------------------------------------------- [5] 可复现

func _test_reproducible() -> void:
	print("[5] 回归：run_auto 能正常打完，同一 seed 两次结果一致")
	var all_cards: Array = DataLoader.load_cards()
	var deck: Array = []
	for c in all_cards:
		if c.type == "unit":
			deck.append(c)
	if deck.is_empty():
		_check(false, "[5] 单位卡池为空，无法跑 run_auto")
		return

	var turns: Array[int] = []
	for i in range(3):
		var b := _new_battle()
		b.setup(b.player, b.enemies, deck, table, 20261201)
		b.first_move = "player"
		var res := b.run_auto(40)
		_check(res == "WIN" or res == "LOSE" or res == "RUNNING", "[5] 第 %d 局跑完，outcome=%s" % [i + 1, res])
		turns.append(b.turn)

	var b2 := _new_battle()
	b2.setup(b2.player, b2.enemies, deck, table, 20261201)
	b2.first_move = "player"
	b2.run_auto(40)
	_check_eq(b2.turn, turns[0], "[5] 同一 seed 两次跑，回合数逐位一致")
