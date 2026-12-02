extends SceneTree
## M4.4b 战场交互（controller 层）验收测试 —— **待启用基线**
##
## 运行：
##   ... --headless --path . --script res://tests/pending/ui_board_flow_test.gd
##
## 规格：docs/implementation-tasks.md §37.7 + §44.3（集合相等）+ §44.1.2（BoardController 定稿）
## 施工：`src/ui/board_controller.gd`（**extends RefCounted**）
##
## 【「不多不少」是双向断言】
## 只断言「legal_moves 里每个都高亮了」会漏掉「多高亮了非法格」——
## 而多高亮才是真 bug：玩家点了被打回来，还会以为是自己操作错了。
## 所以本文件第 1 段和第 3 段都做集合相等（两边排序后逐项比）。
##
## 【调用参数必须被捕获】
## 「点格 → move_unit 被调用一次，参数是 (unit, to_line, to_index)」只能靠记录桩验证。
## 所以约定 controller 绝不自己调 core，只返回 {"action": ..., 参数}。

var failures: int = 0
var checks: int = 0
var table: ReactionTable

## 全绿时应执行 20 项。
const EXPECTED_CHECKS := 19

const BC_PATH := "res://src/ui/board_controller.gd"


func _initialize() -> void:
	print("========== M4.4b 战场交互 controller 测试 ==========")
	table = ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")

	if not ResourceLoader.exists(BC_PATH):
		_bail_all("还没有 %s（等 §37.7 实现）" % BC_PATH)
		_finish()
		return

	var ctl = load(BC_PATH).new()
	if ctl == null:
		_bail_all("board_controller.gd 加载失败（检查 Parse Error）")
		_finish()
		return

	_test_move_highlight(ctl)
	_test_move_action(ctl)
	_test_attack_highlight(ctl)
	_test_summon_sickness(ctl)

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
	_check(false, "%s：BoardController 还没有 %s()（等 §37.7）" % [section, method])
	return false


# ---------------------------------------------------------------- 造物

func _unit(id: String, hp: int = 10, attack: int = 1, owner: String = "player") -> Unit:
	return Unit.from_dict({ "id": id, "name": id, "hp": hp, "attack": attack, "owner": owner })


## 快照：合法动作按 §44.1 由 battle 预先算好塞进来（controller 不自己算规则）
func _sheet(moves: Dictionary, attacks: Dictionary) -> Dictionary:
	return {
		"hand": [],
		"energy": 5, "turn": 2,
		"player_hq_hp": 20, "enemy_hq_hp": 20,
		"opening_phase": false, "is_over": false, "outcome": "RUNNING",
		"legal_moves": moves,
		"legal_attacks": attacks,
	}


func _sorted_cells(arr: Array) -> Array:
	var out: Array = []
	for m in arr:
		if typeof(m) == TYPE_ARRAY and m.size() == 2:
			out.append("%s:%d" % [str(m[0]), int(m[1])])
	out.sort()
	return out


func _sorted_units(arr: Array) -> Array:
	var out: Array = []
	for u in arr:
		out.append(str(u.id))
	out.sort()
	return out


# ---------------------------------------------------------------- [1] 移动高亮

func _test_move_highlight(ctl) -> void:
	print("[1] 选中己方单位 → 高亮格集合 == legal_moves（不多不少）")
	if not _need(ctl, "select", "[1]"):
		return
	if not _need(ctl, "highlight_cells", "[1]"):
		return

	var u := _unit("u1")
	var legal_moves: Array = [["front", 1], ["front", 2]]
	var sheet := _sheet({ u: legal_moves }, { u: [] })

	ctl.call("select", sheet, u)
	var hi: Array = ctl.call("highlight_cells", sheet)
	_check_eq(_sorted_cells(hi), _sorted_cells(legal_moves), "[1] 高亮集合与 legal_moves 集合完全相等（双向）")

	# 多高亮非法格必须被抓出来：塞一个不在 legal_moves 里的格进返回，断言会红（这里换成验证边界）
	var empty_sheet := _sheet({ u: [] }, { u: [] })
	ctl.call("cancel")
	ctl.call("select", empty_sheet, u)
	var hi2: Array = ctl.call("highlight_cells", empty_sheet)
	_check_eq(hi2.size(), 0, "[1] legal_moves 为空时高亮也为空（不能凭自己猜格子在哪儿）")

	var state: String = str(ctl.call("state"))
	_check_eq(state, "unit_selected", "[1] 选中后状态是 unit_selected")


# ---------------------------------------------------------------- [2] 移动调用

func _test_move_action(ctl) -> void:
	print("[2] 点格 → 返回 move_unit 且参数是 (unit, to_line, to_index)")
	if not _need(ctl, "click_cell", "[2]"):
		return

	var u := _unit("u1")
	var sheet := _sheet({ u: [["front", 3]] }, { u: [] })
	ctl.call("cancel")
	ctl.call("select", sheet, u)

	var resp: Dictionary = ctl.call("click_cell", sheet, "front", 3)
	_check_eq(str(resp.get("action", "")), "move_unit", "[2] 点合法格 → action 是 move_unit")
	_check(resp.get("unit", null) == u, "[2] 参数 unit 就是选中的那个单位")
	_check_eq(str(resp.get("to_line", "")), "front", "[2] 参数 to_line == front")
	_check_eq(int(resp.get("to_index", -1)), 3, "[2] 参数 to_index == 3")

	# 点非法格：action 必须是 none（不能调 move_unit 再靠 core 拒）
	var resp2: Dictionary = ctl.call("click_cell", sheet, "front", 4)
	_check_eq(str(resp2.get("action", "")), "none", "[2] 点不在合法集合里的格 → action 是 none（不调 core）")
	_check(not resp2.has("unit") or resp2.get("unit") == null, "[2] 非法点击的返回里没有带 unit 参数")


# ---------------------------------------------------------------- [3] 攻击高亮

func _test_attack_highlight(ctl) -> void:
	print("[3] 攻击：目标集 == legal_attacks，打 HQ 也能选中")
	if not _need(ctl, "highlight_units", "[3]"):
		return

	var atk := _unit("atk", 20, 3)
	var foe := _unit("foe", 6, 1, "enemy")
	var foe_hq := _unit("e_hq", 20, 0, "enemy")
	foe_hq.is_hq = true
	var legal_attacks: Array = [foe, foe_hq]
	var sheet := _sheet({ atk: [] }, { atk: legal_attacks })

	ctl.call("cancel")
	ctl.call("select", sheet, atk)
	var hi: Array = ctl.call("highlight_units", sheet)
	_check_eq(_sorted_units(hi), _sorted_units(legal_attacks), "[3] 高亮目标集合与 legal_attacks 集合完全相等")

	var has_hq := false
	for t in hi:
		if t == foe_hq:
			has_hq = true
	_check(has_hq, "[3] 敌方总部出现在高亮里（打 HQ 走 legal_attacks，不在 UI 里特判）")

	var resp: Dictionary = ctl.call("click_unit", sheet, foe)
	_check_eq(str(resp.get("action", "")), "attack_unit", "[3] 点合法目标 → action 是 attack_unit")
	_check(resp.get("attacker", null) == atk, "[3] 参数 attacker 正确")
	_check(resp.get("target", null) == foe, "[3] 参数 target 正确")


# ---------------------------------------------------------------- [4] 召唤失调

func _test_summon_sickness(ctl) -> void:
	print("[4] 召唤失调：能选中看信息，但无高亮；点空白取消")
	if not _need(ctl, "select", "[4]"):
		return

	var sick := _unit("sick", 5, 1)
	sick.block_actions()          # 模拟召唤失调：不能移动也不能攻击
	var sheet := _sheet({ sick: [] }, { sick: [] })

	ctl.call("cancel")
	var ok: bool = bool(ctl.call("select", sheet, sick))
	_check(ok, "[4] 召唤失调的单位仍能被选中（要看信息）")
	_check_eq(str(ctl.call("state")), "unit_selected", "[4] 状态仍然是 unit_selected")

	var hi: Array = ctl.call("highlight_cells", sheet)
	var hi2: Array = ctl.call("highlight_units", sheet)
	_check(hi.size() == 0 and hi2.size() == 0, "[4] 但移动和攻击都没有高亮（%d / %d）" % [hi.size(), hi2.size()])

	# 点空白处取消
	if _need(ctl, "click_blank", "[4]"):
		ctl.call("click_blank")
		_check_eq(str(ctl.call("state")), "idle", "[4] 点空白处 → 回到 idle")

	# 敌方单位不能被我方选中
	if _need(ctl, "select", "[4]"):
		var foe := _unit("foe2", 5, 1, "enemy")
		ctl.call("select", sheet, foe)
		_check_eq(str(ctl.call("state")), "idle", "[4] 点敌方单位不会进入 unit_selected（只能选自己的）")
