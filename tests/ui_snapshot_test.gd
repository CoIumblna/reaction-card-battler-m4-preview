extends SceneTree
## M4.1a 只读快照 + 合法动作查询 验收测试 —— **待启用基线**
##
## 运行：
##   ... --headless --path . --script res://tests/pending/ui_snapshot_test.gd
##
## 规格：docs/implementation-tasks.md §37.2（本节为本块正典）+ §44.1（快照键名定稿）
## 施工：`src/core/battle.gd` 新增四个方法，不改任何已有方法的行为（§44.4 RED LINE 1）
##
## 【为什么整段先探测 snapshot()】
## 实测（§28.4 / §45 的红基线经验）：Godot 4.7 里调不存在的方法会抛 SCRIPT ERROR 并中断
## _initialize，quit() 不执行 → 进程挂到 90 s 超时，run_tests.bat 报 [HUNG] 而不是 [PENDING]。
## 所以文件级先 `has_method("snapshot")`；不存在就整批记红后干净退出。
##
## 【这一段的核心是第 5 条断言（纯读）】
## `snapshot()` 里绝不能有副作用。UI 每次刷新都调它，任何「顺手 tick buff / 顺手抽牌」
## 都会变成「看一眼就改变游戏」。其它断言都只证明「返回的数据对」，
## 只有第 5 条能证明「看了一眼之后游戏没变」。

var failures: int = 0
var checks: int = 0
var table: ReactionTable

## 全绿时应执行 22 项。
const EXPECTED_CHECKS := 29

const SNAPSHOT_KEYS := [
	"hand", "lines", "player_hq_hp", "enemy_hq_hp",
	"energy", "turn", "opening_phase", "is_over", "outcome", "log",
]


func _initialize() -> void:
	print("========== M4.1a 只读快照 + 合法动作测试 ==========")
	table = ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")

	var probe := Battle.new()
	if not probe.has_method("snapshot"):
		_bail_all("Battle 还没有 snapshot()（等 §37.2 实现）")
		_finish()
		return

	_test_keys()
	_test_hand_and_lines()
	_test_state_fields()
	_test_pure_read()
	_test_legal_targets()
	_test_legal_moves()
	_test_legal_attacks()

	_finish()


func _finish() -> void:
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


# ---------------------------------------------------------------- 断言 / 门卫

func _check(condition: bool, message: String) -> void:
	checks += 1
	if condition:
		print("  [ok]   %s" % message)
	else:
		failures += 1
		printerr("  [FAIL] %s" % message)


func _check_eq(actual, expected, message: String) -> void:
	_check(actual == expected, "%s（期望 %s，实际 %s）" % [message, str(expected), str(actual)])


## 整文件作废：把 EXPECTED_CHECKS 条全部记成失败，只打一行（不打 N 行噪音）。
func _bail_all(reason: String) -> void:
	printerr("  [FAIL] %s ——本文件 %d 项全记失败" % [reason, EXPECTED_CHECKS])
	checks += EXPECTED_CHECKS
	failures += EXPECTED_CHECKS


## 成功时不计数（EXPECTED_CHECKS = 真实断言条数），失败时记 1 条红。
func _need(obj: Object, method: String, section: String) -> bool:
	if obj != null and obj.has_method(method):
		return true
	_check(false, "%s：Battle 还没有 %s()（等 §37.2）" % [section, method])
	return false


# ---------------------------------------------------------------- 造物

func _new_battle() -> Battle:
	var b := Battle.new()
	var player := Unit.from_dict({ "id": "player", "name": "旅行者", "hp": 60 })
	var enemy := Unit.from_dict({ "id": "enemy", "name": "训练假人", "hp": 9999 })
	var enemies: Array[Unit] = [enemy]
	b.setup(player, enemies, _unit_only_cards(), table, 20261203)
	b.first_move = "player"
	b.start_battle()
	b.begin_first_turn()
	b.energy = 10
	return b


## 只用单位卡（含指令卡的话 AI 会把木桩打死，见 §42/§43 的既有教训）
func _unit_only_cards() -> Array[Card]:
	var out: Array[Card] = []
	for c in DataLoader.load_cards():
		if c.type == "unit":
			out.append(c)
	return out


func _unit(id: String, hp: int, attack: int = 1, owner: String = "player") -> Unit:
	return Unit.from_dict({ "id": id, "name": id, "hp": hp, "attack": attack, "owner": owner })


func _order(id: String, cost: int, kind: String, power: int, element: String = Element.NONE) -> Card:
	var d := {
		"id": id, "name": id, "type": "order", "cost": cost,
		"element": element, "kind": kind, "power": power,
	}
	d["target"] = "enemy" if kind == "damage" else "self"
	return Card.from_dict(d)


func _snap(b: Battle) -> Dictionary:
	return b.call("snapshot")


# ---------------------------------------------------------------- [1] 键名

func _test_keys() -> void:
	print("[1] 快照键名齐全（§44.1 定稿：10 个键）")
	var b := _new_battle()
	var s := _snap(b)
	var missing: Array[String] = []
	for k in SNAPSHOT_KEYS:
		if not s.has(k):
			missing.append(k)
	_check(missing.is_empty(), "[1] 快照含全部 10 个定稿键（缺：%s）" % "、".join(missing))
	_check(typeof(s.get("lines")) == TYPE_DICTIONARY, "[1] lines 是字典（线名 → 5 格数组）")
	_check(typeof(s.get("hand")) == TYPE_ARRAY, "[1] hand 是数组")


# ---------------------------------------------------------------- [2][3][4] 内容

func _test_hand_and_lines() -> void:
	print("[2] 手牌张数与三条线 15 格逐格一致")
	var b := _new_battle()
	var s := _snap(b)
	_check_eq((s["hand"] as Array).size(), b.hand.size(), "[2] 快照手牌张数 == hand.size()")

	# 摆几个单位，覆盖三条线，逐格比对
	var a := _unit("a", 10)
	var c := _unit("c", 10, 1, "enemy")
	b.board.place(a, "player_support", 2)
	b.board.place(c, "front", 3)
	var s2 := _snap(b)
	var lines: Dictionary = s2["lines"]
	var mismatch := 0
	for line in Board.LINES:
		var arr: Array = lines.get(line, [])
		if arr.size() != Board.SLOT_COUNT:
			mismatch += 1
			continue
		for i in range(Board.SLOT_COUNT):
			if arr[i] != b.board.unit_at(line, i):
				mismatch += 1
	_check_eq(mismatch, 0, "[2] 3×5=15 格逐格与 board.unit_at() 一致（不一致 %d 格）" % mismatch)
	_check_eq(lines.get("player_support", [])[2], a, "[2] 我方支援线 2 号格就是刚放的单位 a")
	_check_eq(lines.get("front", [])[3], c, "[2] 前线 3 号格就是刚放的敌方单位 c")


func _test_state_fields() -> void:
	print("[3] 双方 HQ 血量 / 能量 / 回合数 / 标志位")
	var b := _new_battle()
	b.board.PLAYER_HQ.hp = 17
	b.board.ENEMY_HQ.hp = 13
	var s := _snap(b)
	_check_eq(int(s["player_hq_hp"]), 17, "[3] 我方 HQ 血量")
	_check_eq(int(s["enemy_hq_hp"]), 13, "[3] 敌方 HQ 血量")
	_check_eq(int(s["energy"]), b.energy, "[3] 能量")
	_check_eq(int(s["turn"]), b.turn, "[3] 回合数")
	_check(bool(s["opening_phase"]) == b.opening_phase, "[3] opening_phase")
	_check(bool(s["is_over"]) == b.is_over(), "[3] is_over")
	_check_eq(str(s["outcome"]), b.outcome(), "[3] outcome")
	_check(typeof(s["log"]) != TYPE_NIL, "[3] log 字段存在（最近 N 条日志）")


# ---------------------------------------------------------------- [5] 纯读

func _test_pure_read() -> void:
	print("[5] 纯读：连续调 100 次后局面一点没变")
	var b := _new_battle()
	b.energy = 5
	var foe := _unit("foe", 8, 2, "enemy")
	b.board.place(foe, "enemy_support", 1)
	var mine := _unit("mine", 9, 3)
	b.board.place(mine, "player_support", 2)

	var log_before: String = b.get_log()
	var hand_before: int = b.hand.size()
	var units_before: int = _count_units(b)
	var energy_before: int = b.energy
	var turn_before: int = b.turn
	var hp_before: int = mine.hp
	var buffs_before: int = mine.buffs.size()
	var auras_before: int = mine.auras.size()

	for i in range(100):
		b.call("snapshot")

	_check_eq(b.get_log(), log_before, "[5] 调 100 次后日志完全不变")
	_check_eq(b.hand.size(), hand_before, "[5] 调 100 次后手牌数不变")
	_check_eq(_count_units(b), units_before, "[5] 调 100 次后场上单位数不变")
	_check_eq(b.energy, energy_before, "[5] 调 100 次后能量不变")
	_check_eq(b.turn, turn_before, "[5] 调 100 次后回合数不变")
	_check(mine.hp == hp_before and mine.buffs.size() == buffs_before and mine.auras.size() == auras_before,
		"[5] 调 100 次后单位血量 / buff / 附着都没动（最容易被「顺手 tick」破坏的地方）")


func _count_units(b: Battle) -> int:
	var n := 0
	for line in Board.LINES:
		n += b.board.units_in(line).size()
	return n


# ---------------------------------------------------------------- [6][7] legal_targets

func _test_legal_targets() -> void:
	print("[6] legal_targets：返回的都能打、会拒的都不返回")
	if not _need(Battle.new(), "legal_targets", "[6]"):
		return

	var b := _new_battle()
	b.energy = 10
	var foe := _unit("foe", 8, 1, "enemy")
	var mate := _unit("mate", 8, 1, "player")
	b.board.place(foe, "enemy_support", 1)
	b.board.place(mate, "player_support", 1)

	var bolt := _order("bolt", 1, "damage", 3)
	b.hand.append(bolt)
	var targets: Array = b.call("legal_targets", bolt)

	# 每条返回的目标都必须真的能打（不被「非法目标」拒）
	var bad := 0
	for t in targets:
		var copy := _order("bolt2", 1, "damage", 3)
		b.hand.append(copy)
		b.energy = 10
		if not b.play_card(copy, t):
			bad += 1
		else:
			b.energy = 10
	_check_eq(bad, 0, "[6] legal_targets 返回的每个目标 play_card 都成功（失败 %d 个）" % bad)

	# 会拒的目标不能出现在返回里：自方单位不该是「敌方目标」伤害卡的目标
	var contains_mate := false
	for t in targets:
		if t == mate:
			contains_mate = true
	_check(not contains_mate, "[7] play_card 会拒的目标（自方单位）不在 legal_targets 里")

	# 单位卡：没有任何目标（部署不需要目标），但也不能崩
	var unit_card := Card.from_dict({
		"id": "u1", "name": "u1", "type": "unit", "cost": 1,
		"element": Element.NONE, "attack": 1, "defense": 1,
	})
	var u_targets: Array = b.call("legal_targets", unit_card)
	_check_eq(u_targets.size(), 0, "[7] 单位卡没有可选目标（返回空数组，不是 null）")


# ---------------------------------------------------------------- [8] legal_moves

func _test_legal_moves() -> void:
	print("[8] legal_moves：不含当前格、都是空位、与 move_unit 一致")
	if not _need(Battle.new(), "legal_moves", "[8]"):
		return

	var b := _new_battle()
	var mover := _unit("mover", 10, 2)
	b.board.place(mover, "player_support", 1)
	var moves: Array = b.call("legal_moves", mover)

	var has_self := false
	for m in moves:
		if typeof(m) != TYPE_ARRAY or m.size() != 2:
			continue
		if str(m[0]) == "player_support" and int(m[1]) == 1:
			has_self = true
	_check(not has_self, "[8] legal_moves 不含该单位当前所在格 (player_support, 1)")

	# 每个返回的格子都必须真的是空的
	var occupied := 0
	for m in moves:
		if typeof(m) != TYPE_ARRAY or m.size() != 2:
			continue
		if b.board.unit_at(str(m[0]), int(m[1])) != null:
			occupied += 1
	_check_eq(occupied, 0, "[8] legal_moves 返回的格全是空位（被占的 %d 个）" % occupied)

	# 反向：非法格不在里面。支援线 0 号格是 HQ，永远不能移过去
	var has_hq_slot := false
	for m in moves:
		if typeof(m) == TYPE_ARRAY and m.size() == 2 and str(m[0]) == "player_support" and int(m[1]) == Board.HQ_SLOT:
			has_hq_slot = true
	_check(not has_hq_slot, "[8] legal_moves 不含 HQ 格 (player_support, 0)")


# ---------------------------------------------------------------- [9] legal_attacks

func _test_legal_attacks() -> void:
	print("[9] legal_attacks：与 attack_unit 的接受集合一致")
	if not _need(Battle.new(), "legal_attacks", "[9]"):
		return

	var b := _new_battle()
	var atk := _unit("atk", 20, 3)
	b.board.place(atk, "front", 1)
	atk.reset_actions()
	var foe := _unit("foe", 6, 1, "enemy")
	b.board.place(foe, "enemy_support", 1)

	var targets: Array = b.call("legal_attacks", atk)
	var has_foe := false
	for t in targets:
		if t == foe:
			has_foe = true
	_check(has_foe, "[9] 能打到的前线可达目标出现在 legal_attacks 里")

	# 反向：己方单位不能出现在攻击目标里
	var mate := _unit("mate", 6, 1, "player")
	b.board.place(mate, "front", 2)
	var targets2: Array = b.call("legal_attacks", atk)
	var has_mate := false
	for t in targets2:
		if t == mate:
			has_mate = true
	_check(not has_mate, "[9] 己方单位不在 legal_attacks 里")
