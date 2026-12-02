extends SceneTree
## M4.3 出牌交互（controller 层）验收测试 —— **待启用基线**
##
## 运行：
##   ... --headless --path . --script res://tests/pending/ui_play_flow_test.gd
##
## 规格：docs/implementation-tasks.md §37.5 + §44.1.1（PlayController 接口定稿）
## 施工：`src/ui/play_controller.gd`（**extends RefCounted**）
##
## 【这段最关键的断言是「非法目标被拒时 play_card 一次都没被调用」】
## 如果控制器自己调 play_card 再判断返回值，那么「拒绝」和「成功但目标已死」看起来一样。
## 所以约定：**controller 只算「该做什么」，绝不自己调 core**；
## 它返回 {"action": "play_card" | "none", "card":..., "target":...}，
## 由 battle_screen 去执行。这样测试才能数「action 是不是 none」。

var failures: int = 0
var checks: int = 0
var table: ReactionTable

## 全绿时应执行 20 项。
const EXPECTED_CHECKS := 15

const PC_PATH := "res://src/ui/play_controller.gd"


func _initialize() -> void:
	print("========== M4.3 出牌 controller 测试 ==========")
	table = ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")

	if not ResourceLoader.exists(PC_PATH):
		_bail_all("还没有 %s（等 §37.5 实现）" % PC_PATH)
		_finish()
		return

	var ctl = load(PC_PATH).new()
	if ctl == null:
		_bail_all("play_controller.gd 加载失败（检查 Parse Error）")
		_finish()
		return

	_test_happy_path(ctl)
	_test_illegal_target(ctl)
	_test_cancel(ctl)
	_test_after_success(ctl)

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
	_check(false, "%s：PlayController 还没有 %s()（等 §37.5）" % [section, method])
	return false


# ---------------------------------------------------------------- 造物

## 真 Battle 当「假快照源」：本段需要 legal_targets 的真实结果，
## 而 §44.1.1 约定 controller 直接读 sheet 里由 battle 给好的合法目标集。
func _new_battle() -> Battle:
	var b := Battle.new()
	var player := Unit.from_dict({ "id": "player", "name": "旅行者", "hp": 60 })
	var enemy := Unit.from_dict({ "id": "enemy", "name": "训练假人", "hp": 9999 })
	var enemies: Array[Unit] = [enemy]
	b.setup(player, enemies, _unit_only_cards(), table, 20261204)
	b.first_move = "player"
	b.start_battle()
	b.begin_first_turn()
	b.energy = 10
	return b


func _unit_only_cards() -> Array[Card]:
	var out: Array[Card] = []
	for c in DataLoader.load_cards():
		if c.type == "unit":
			out.append(c)
	return out


func _bolt() -> Card:
	return Card.from_dict({
		"id": "bolt", "name": "火矢", "type": "order", "cost": 1,
		"element": Element.FIRE, "kind": "damage", "power": 3, "target": "enemy",
	})


## 快照必须带 legal 字段：hand → 每张卡 → 合法目标数组（§44.1.1 定稿）
func _sheet(b: Battle, focus: Card) -> Dictionary:
	var hand: Array[Card] = []
	for c in b.hand:
		hand.append(c)
	return {
		"hand": hand,
		"energy": b.energy,
		"turn": b.turn,
		"player_hq_hp": 20, "enemy_hq_hp": 20,
		"opening_phase": false, "is_over": false, "outcome": "RUNNING",
		"legal_targets": { focus: b.call("legal_targets", focus) },
	}


func _apply(b: Battle, resp: Dictionary) -> int:
	## 只有 action == "play_card" 才真的调一次，返回调用次数
	if str(resp.get("action", "none")) != "play_card":
		return 0
	var card = resp.get("card", null)
	var target = resp.get("target", null)
	if card == null or target == null:
		return 1          # 记一次「想调但参数不全」的失败调用，交给断言去抓
	b.play_card(card, target)
	return 1


# ---------------------------------------------------------------- [1] 合法路径 4 步

func _test_happy_path(ctl) -> void:
	print("[1] 合法路径 4 步：点牌 → 点目标 → 出牌 → 回 idle")
	for m in ["click_card", "click_target", "state"]:
		if not _need(ctl, m, "[1]"):
			return

	var b := _new_battle()
	var foe := Unit.from_dict({ "id": "foe", "name": "假人", "hp": 8, "owner": "enemy" })
	b.board.place(foe, "enemy_support", 1)
	var bolt := _bolt()
	b.hand.append(bolt)
	var sheet := _sheet(b, bolt)

	ctl.call("click_card", sheet, bolt)
	_check_eq(str(ctl.call("state")), "card_selected", "[1] 第 1 步：点牌后状态是 card_selected")

	var hi: Array = ctl.call("highlight", sheet)
	_check(hi.has(foe), "[1] 第 2 步：高亮集合里含合法目标 foe（高亮必须来自 legal_targets）")

	var resp: Dictionary = ctl.call("click_target", sheet, foe)
	_check_eq(str(resp.get("action", "")), "play_card", "[1] 第 3 步：点合法目标 → action 是 play_card")
	_check_eq(int(_apply(b, resp)), 1, "[1] 第 3 步：确实只调了 1 次 play_card")

	ctl.call("notify_played")
	_check_eq(str(ctl.call("state")), "idle", "[1] 第 4 步：出牌成功后状态回到 idle")


# ---------------------------------------------------------------- [2] 非法目标

func _test_illegal_target(ctl) -> void:
	print("[2] 非法目标被拒，且 play_card 一次都没被调用")
	for m in ["click_card", "click_target"]:
		if not _need(ctl, m, "[2]"):
			return

	var b := _new_battle()
	var mate := Unit.from_dict({ "id": "mate", "name": "自己人", "hp": 8, "owner": "player" })
	b.board.place(mate, "player_support", 2)
	var bolt := _bolt()
	b.hand.append(bolt)
	var sheet := _sheet(b, bolt)

	ctl.call("click_card", sheet, bolt)
	var resp: Dictionary = ctl.call("click_target", sheet, mate)
	_check_eq(str(resp.get("action", "")), "none", "[2] 点自方单位（伤害卡的非法目标）→ action 是 none")
	_check_eq(int(_apply(b, resp)), 0, "[2] play_card 一次都没被调用")
	_check_eq(b.energy, sheet["energy"], "[2] 能量没被扣（说明真没调用）")
	_check(b.hand.has(bolt), "[2] 手牌里那张卡还在（说明真没调用）")


# ---------------------------------------------------------------- [3] 取消

func _test_cancel(ctl) -> void:
	print("[3] ESC / 右键回 idle 且中间态清空")
	if not _need(ctl, "cancel", "[3]"):
		return

	var b := _new_battle()
	var foe := Unit.from_dict({ "id": "foe", "name": "假人", "hp": 8, "owner": "enemy" })
	b.board.place(foe, "enemy_support", 1)
	var bolt := _bolt()
	b.hand.append(bolt)
	var sheet := _sheet(b, bolt)

	ctl.call("click_card", sheet, bolt)
	ctl.call("cancel")
	_check_eq(str(ctl.call("state")), "idle", "[3] 取消后状态回 idle")
	_check(ctl.get("selected_card") == null, "[3] 取消后 selected_card 被清空（null）")

	# 取消后紧接着点目标，不该还能出牌（脏状态）
	var resp: Dictionary = ctl.call("click_target", sheet, foe)
	_check_eq(str(resp.get("action", "")), "none", "[3] 取消后再点目标 → action 仍是 none（没有残留选中态）")

	# cancel 在 idle 时调用也要安全
	ctl.call("cancel")
	_check_eq(str(ctl.call("state")), "idle", "[3] 在 idle 状态下再 cancel() 仍安全地停在 idle")


# ---------------------------------------------------------------- [4] 能量不够

func _test_after_success(ctl) -> void:
	print("[4] 能量不够的牌点不动")
	if not _need(ctl, "click_card", "[4]"):
		return

	var b := _new_battle()
	b.energy = 0
	var bolt := _bolt()
	b.hand.append(bolt)
	var sheet := _sheet(b, bolt)
	sheet["energy"] = 0

	ctl.call("cancel")
	ctl.call("click_card", sheet, bolt)
	_check_eq(str(ctl.call("state")), "idle", "[4] 能量 0 时点 1 费牌，状态停在 idle（进不了 card_selected）")

	# 补一条：controller 不该自己去判断能量，而应信 sheet["legal_targets"] 给的空集
	var empty_sheet := _sheet(b, bolt)
	empty_sheet["legal_targets"] = { bolt: [] }
	ctl.call("click_card", empty_sheet, bolt)
	_check_eq(str(ctl.call("state")), "idle", "[4] legal_targets 为空时同样进不了 card_selected（规则只认 core 给的集合）")
