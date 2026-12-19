extends RefCounted
## 棋盘交互的纯状态机：选中单位 → 高亮可走格 / 可打目标 → 产出 action。
##
## 规格：docs/implementation-tasks.md §37.7 + §44.1.2
##
## 三条与 core 完全一致的规则，注意这里**不重复实现**：
##   · 能走哪些格 = sheet["legal_moves"][unit]
##   · 能打哪些目标 = sheet["legal_attacks"][unit]
## 我方单位即使召唤失调（block_actions）也允许选中——那是「看信息」，
## 高亮集合自然为空即可，不需要额外分支。

const STATE_IDLE := "idle"
const STATE_UNIT_SELECTED := "unit_selected"

var selected: Unit = null

## 【部署多目标】和 play_controller 的多目标记账同一套：默认 1 = 老行为。
## 部署要指几个目标由外部传入（core 目前只有单目标接口，见 battle_screen 的注释）。
var deploy_need: int = 1
var deploy_got: Array = []

## 部署目标也必须「只认 core 给的集合」：界面把 pending_deploy_targets() 塞进
## sheet["legal_deploy_targets"]，controller 只读它，不自己推规则。
const KEY_DEPLOY_LEGAL := "legal_deploy_targets"


func state() -> String:
	return STATE_UNIT_SELECTED if selected != null else STATE_IDLE


## 选中己方单位。敌方单位一律拒绝且状态不变。
func select(sheet: Dictionary, unit: Unit) -> bool:
	if unit == null:
		return false
	if unit.owner != "player":
		return false
	selected = unit
	return true


func highlight_cells(sheet: Dictionary) -> Array:
	if selected == null:
		return []
	var moves := _moves_of(sheet, selected)
	var out: Array = []
	for m in moves:
		if typeof(m) == TYPE_ARRAY and m.size() == 2:
			out.append([str(m[0]), int(m[1])])
	return out


func highlight_units(sheet: Dictionary) -> Array:
	if selected == null:
		return []
	var attacks := _attacks_of(sheet, selected)
	var out: Array = []
	for t in attacks:
		out.append(t)
	return out


## 点格子：只有 legal_moves 里有的才产出 move_unit。
func click_cell(sheet: Dictionary, line: String, index: int) -> Dictionary:
	if selected == null:
		return {"action": "none"}
	for m in _moves_of(sheet, selected):
		if typeof(m) == TYPE_ARRAY and m.size() == 2 and str(m[0]) == line and int(m[1]) == index:
			return {
				"action": "move_unit",
				"unit": selected,
				"to_line": line,
				"to_index": index,
			}
	return {"action": "none"}


## 点单位：只有 legal_attacks 里有的才产出 attack_unit（含敌方总部）。
func click_unit(sheet: Dictionary, target: Unit) -> Dictionary:
	if selected == null or target == null:
		return {"action": "none"}
	if not _attacks_of(sheet, selected).has(target):
		return {"action": "none"}
	return {"action": "attack_unit", "attacker": selected, "target": target}


func click_blank() -> void:
	selected = null
	clear_deploy_targets()


func cancel() -> void:
	selected = null
	clear_deploy_targets()


func _moves_of(sheet: Dictionary, unit: Unit) -> Array:
	var table: Dictionary = sheet.get("legal_moves", {})
	if not table.has(unit):
		return []
	var arr = table[unit]
	return arr if typeof(arr) == TYPE_ARRAY else []


func _attacks_of(sheet: Dictionary, unit: Unit) -> Array:
	var table: Dictionary = sheet.get("legal_attacks", {})
	if not table.has(unit):
		return []
	var arr = table[unit]
	return arr if typeof(arr) == TYPE_ARRAY else []


# ---------------------------------------------------------------- 部署多目标（逐个指定）
#
# 部署的指向和指令不同：卡已经落到桌面上了，玩家只是「挑目标」。
# 所以这里不用 selected（那是场上单位），而是另记一份 deploy_got。

func begin_deploy_targets(count: int = 1) -> void:
	deploy_need = maxi(1, count)
	deploy_got = []


func deploy_progress() -> Dictionary:
	var total: int = maxi(1, deploy_need)
	return {"index": deploy_got.size(), "total": total,
		"remaining": maxi(0, total - deploy_got.size())}


## 收一个部署目标。返回照抄 play_controller.accept_target 的三种形状：
## none / target_collected / resolve_deploy（凑齐了，界面再去调 core）。
func accept_deploy_target(sheet: Dictionary, target: Unit) -> Dictionary:
	if target == null:
		return {"action": "none"}
	var legal: Array = sheet.get(KEY_DEPLOY_LEGAL, [])
	if typeof(legal) != TYPE_ARRAY or not legal.has(target):
		return {"action": "none"}
	if deploy_got.has(target):
		return {"action": "none"}
	deploy_got.append(target)
	var total: int = maxi(1, deploy_need)
	if deploy_got.size() < total:
		return {
			"action": "target_collected",
			"target": target,
			"index": deploy_got.size(),
			"total": total,
			"remaining": total - deploy_got.size(),
		}
	return {
		"action": "resolve_deploy",
		"target": deploy_got[0],
		"targets": deploy_got.duplicate(),
		"index": deploy_got.size(),
		"total": total,
	}


func clear_deploy_targets() -> void:
	deploy_need = 1
	deploy_got = []
