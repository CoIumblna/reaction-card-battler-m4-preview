extends SceneTree
## M4.5 回合流转（controller 层）验收测试 —— **待启用基线**
##
## 运行：
##   ... --headless --path . --script res://tests/pending/ui_turn_flow_test.gd
##
## 规格：docs/implementation-tasks.md §37.8 + §44.3（手动推进）+ §44.1.3（TurnController 定稿）
## 施工：`src/ui/turn_controller.gd`（**extends RefCounted**）
##
## 【为什么测试里不用 await / 分帧】
## `extends SceneTree` 的主循环不跑，await 永远不会恢复 —— 测试会挂到 90s 超时。
## 所以 controller 必须提供**手动推进**的步进接口（`next_action()`），
## 真实 UI 里由 `_process` 或 timer 反复调它；测试里用 while 循环。
##
## 【AI 回合必须真的把控制权交还主循环】
## 在一个 `_on_pressed` 里同步跑完整个 AI 回合 → 窗口假死，玩家看不到任何 AI 动作。
## 这是那块唯一真正会「看起来能用、实际体验崩掉」的坑。

var failures: int = 0
var checks: int = 0
var table: ReactionTable

## 全绿时应执行 19 项。
const EXPECTED_CHECKS := 16

const TC_PATH := "res://src/ui/turn_controller.gd"


func _initialize() -> void:
	print("========== M4.5 回合流转 controller 测试 ==========")
	table = ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")

	if not ResourceLoader.exists(TC_PATH):
		_bail_all("还没有 %s（等 §37.8 实现）" % TC_PATH)
		_finish()
		return

	var ctl = load(TC_PATH).new()
	if ctl == null:
		_bail_all("turn_controller.gd 加载失败（检查 Parse Error）")
		_finish()
		return

	_test_end_turn_flow(ctl)
	_test_ai_mask(ctl)
	_test_result_panel(ctl)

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


func _check(condition: bool, message: String) -> void:
	checks += 1
	if condition:
		print("  [ok]   %s" % message)
	else:
		failures += 1
		printerr("  [FAIL] %s" % message)


func _check_eq(actual, expected, message: String) -> void:
	_check(actual == expected, "%s（期望 %s，实际 %s）" % [message, str(expected), str(actual)])


func _bail_all(reason: String) -> void:
	printerr("  [FAIL] %s ——本文件 %d 项全记失败" % [reason, EXPECTED_CHECKS])
	checks += EXPECTED_CHECKS
	failures += EXPECTED_CHECKS


func _need(obj: Object, method: String, section: String) -> bool:
	if obj != null and obj.has_method(method):
		return true
	_check(false, "%s：TurnController 还没有 %s()（等 §37.8）" % [section, method])
	return false


# ---------------------------------------------------------------- 造物

func _unit_card(id: String, cost: int, attack: int, defense: int) -> Card:
	return Card.from_dict({
		"id": id, "name": id, "type": "unit", "cost": cost,
		"element": Element.NONE, "attack": attack, "defense": defense,
	})


func _unit_deck() -> Array[Card]:
	var out: Array[Card] = []
	for i in range(4):
		out.append(_unit_card("footman", 1, 1, 2))
		out.append(_unit_card("archer", 2, 2, 1))
		out.append(_unit_card("fire_mage", 3, 2, 3))
		out.append(_unit_card("tank", 4, 4, 5))
	return out


func _new_battle(seed_value: int = 20261205) -> Battle:
	var b := Battle.new()
	var player := Unit.from_dict({ "id": "player", "name": "旅行者", "hp": 60 })
	var enemy := Unit.from_dict({ "id": "enemy", "name": "训练假人", "hp": 9999 })
	var enemies: Array[Unit] = [enemy]
	b.setup(player, enemies, _unit_deck(), table, seed_value)
	b.first_move = "player"
	b.start_battle()
	b.begin_first_turn()
	return b


func _sheet(b: Battle) -> Dictionary:
	return {
		"hand": [], "energy": b.energy, "turn": b.turn,
		"player_hq_hp": b.board.PLAYER_HQ.hp, "enemy_hq_hp": b.board.ENEMY_HQ.hp,
		"opening_phase": b.opening_phase, "is_over": b.is_over(), "outcome": b.outcome(),
	}


# ---------------------------------------------------------------- [1] 结束回合 → AI 循环 → 回玩家

func _test_end_turn_flow(ctl) -> void:
	print("[1] 点结束回合 → 推进 AI → 回到玩家回合")
	for m in ["request_end_turn", "next_action", "state"]:
		if not _need(ctl, m, "[1]"):
			return

	var b := _new_battle()
	# ai_sides 是 §37.3 引入的字段；此处只要求敌方归 AI
	var sides = b.get("ai_sides")
	if typeof(sides) == TYPE_DICTIONARY:
		sides["player"] = false
		sides["enemy"] = true

	var turn_before: int = b.turn
	ctl.call("request_end_turn", b)
	_check_eq(str(ctl.call("state")), "ai_busy", "[1] 点结束回合后进入 ai_busy（输入被遮罩）")

	# 手动推进：每一步调一次 ai_step，直到 controller 说「回玩家了」
	var steps := 0
	var cap := 500
	while str(ctl.call("state")) == "ai_busy" and steps < cap:
		ctl.call("next_action", b)
		steps += 1
	_check(steps < cap, "[1] 没有死循环（%d 步内完成 AI 回合）" % steps)
	_check_eq(str(ctl.call("state")), "player_turn", "[1] AI 跑完回到 player_turn 状态")
	_check(b.turn > turn_before, "[1] 回合数推进了（%d → %d）" % [turn_before, b.turn])

	# 每一步只前进一小步：不能一次 next_action 就把整个 AI 回合跑完
	var b2 := _new_battle()
	if typeof(b2.get("ai_sides")) == TYPE_DICTIONARY:
		b2.get("ai_sides")["enemy"] = true
	ctl.call("request_end_turn", b2)
	var t_before: int = b2.turn
	ctl.call("next_action", b2)
	var advanced_fully := str(ctl.call("state")) == "player_turn" and b2.turn > t_before + 1
	_check(not advanced_fully, "[1] 一次 next_action 不会吞掉整个 AI 回合（要么还在 ai_busy，要么最多推进 1 回合）")


# ---------------------------------------------------------------- [2] AI 遮罩

func _test_ai_mask(ctl) -> void:
	print("[2] AI 行动期间输入被遮罩")
	if not _need(ctl, "input_allowed", "[2]"):
		return

	var b := _new_battle()
	if typeof(b.get("ai_sides")) == TYPE_DICTIONARY:
		b.get("ai_sides")["enemy"] = true

	_check(bool(ctl.call("input_allowed", b)), "[2] 玩家回合 input_allowed 为 true")

	ctl.call("request_end_turn", b)
	_check(not bool(ctl.call("input_allowed", b)), "[2] ai_busy 期间 input_allowed 为 false（点牌无效）")

	# AI 期间调「选中牌」必须被吞掉，不改变状态
	var before: String = str(ctl.call("state"))
	ctl.call("try_select_card", b, null)
	var after: String = str(ctl.call("state"))
	_check_eq(after, before, "[2] AI 期间尝试选牌不改变状态（被遮罩吞掉）")


# ---------------------------------------------------------------- [3] 结算面板

func _test_result_panel(ctl) -> void:
	print("[3] 结束时弹结算面板，文字取 outcome()，WIN/LOSE 都要能显示")
	if not _need(ctl, "result_text", "[3]"):
		return

	# WIN
	var win := {"is_over": true, "outcome": "WIN", "turn": 12,
		"player_hq_hp": 14, "enemy_hq_hp": 0, "energy": 3,
		"opening_phase": false, "hand": []}
	_check(bool(ctl.call("should_show_result", win)), "[3] outcome=WIN 时显示结算面板")
	var text_win: String = str(ctl.call("result_text", win))
	_check(text_win.contains("胜") or text_win.to_upper().contains("WIN"),
		"[3] WIN 的文字里含胜利信息（实际「%s」）" % text_win)

	# LOSE
	var lose := {"is_over": true, "outcome": "LOSE", "turn": 9,
		"player_hq_hp": 0, "enemy_hq_hp": 11, "energy": 0,
		"opening_phase": false, "hand": []}
	_check(bool(ctl.call("should_show_result", lose)), "[3] outcome=LOSE 时同样显示结算面板")
	var text_lose: String = str(ctl.call("result_text", lose))
	_check(text_lose.contains("败") or text_lose.to_upper().contains("LOSE"),
		"[3] LOSE 的文字里含失败信息（实际「%s」）" % text_lose)
	_check(text_win != text_lose, "[3] WIN 和 LOSE 的文案不同（不是同一个常量）")

	# RUNNING 不弹
	var running := {"is_over": false, "outcome": "RUNNING", "turn": 3,
		"player_hq_hp": 20, "enemy_hq_hp": 20, "energy": 3,
		"opening_phase": false, "hand": []}
	_check(not bool(ctl.call("should_show_result", running)), "[3] RUNNING 时不弹结算面板")

	# 结算面板出现后要停掉输入
	if _need(ctl, "input_allowed", "[3]"):
		_check(not bool(ctl.call("input_allowed", win)), "[3] 结算面板出现后 input_allowed 为 false（玩家不能再点棋盘）")

	# 按钮动作可枚举
	if _need(ctl, "result_actions", "[3]"):
		var acts: Array = ctl.call("result_actions")
		var has_restart := false
		var has_menu := false
		for a in acts:
			if str(a) == "restart":
				has_restart = true
			if str(a) == "main_menu":
				has_menu = true
		_check(has_restart and has_menu, "[3] 结算按钮含 restart 与 main_menu（实际 %s）" % str(acts))
