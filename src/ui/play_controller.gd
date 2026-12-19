extends RefCounted
## 出牌（指令卡 / 指向型）的纯状态机。不碰 core，只产出 action 字典。
##
## 规格：docs/implementation-tasks.md §37.5 + §44.1.1
##
## 【为什么 controller 不自己判能量】
## 能量、目标合法性这些「能不能」全由 Battle 算出后塞进快照的 legal_targets。
## controller 若自己再判一遍，两处规则一漂移就会出现「UI 说能打、Battle 说不能」的死角。
## 唯一真相在 core，UI 只读 sheet。

const STATE_IDLE := "idle"
const STATE_CARD_SELECTED := "card_selected"

var selected_card: Card = null

## 【多目标】N 个目标要一个个收：_need 个才凑齐，_got 是已经收下的。
## 默认 _need = 1 —— 此时 accept_target() 与 click_target() 完全等价，
## 老的单目标行为一个字节都没变（测试锁着这条）。
var _need: int = 1
var _got: Array = []


func state() -> String:
	return STATE_CARD_SELECTED if selected_card != null else STATE_IDLE


## 点手牌：只有 legal_targets 里给了非空目标集合才进入选中态。
func click_card(sheet: Dictionary, card: Card) -> void:
	if card == null:
		return
	var targets := _targets_of(sheet, card)
	if targets.is_empty():
		# 不能打（能量不够 / 目标为空）→ 不进入选中态，保持原状态
		selected_card = null
		return
	selected_card = card


## 点目标：合法就产出 play_card 动作，否则 none。
func click_target(sheet: Dictionary, target: Unit) -> Dictionary:
	if selected_card == null or target == null:
		return {"action": "none"}
	var targets := _targets_of(sheet, selected_card)
	if not targets.has(target):
		return {"action": "none"}
	return {"action": "play_card", "card": selected_card, "target": target}


## 出牌成功后由界面调，清空选中。
func notify_played() -> void:
	selected_card = null
	_need = 1
	_got = []


func cancel() -> void:
	selected_card = null
	_need = 1
	_got = []


## 当前该高亮的合法目标集合（就是 sheet 里那份，原样返回，不自己造）。
func highlight(sheet: Dictionary) -> Array:
	if selected_card == null:
		return []
	return _targets_of(sheet, selected_card)


func _targets_of(sheet: Dictionary, card: Card) -> Array:
	var table: Dictionary = sheet.get("legal_targets", {})
	if not table.has(card):
		return []
	var arr = table[card]
	if typeof(arr) != TYPE_ARRAY:
		return []
	return arr


# ---------------------------------------------------------------- 多目标（逐个指定）
#
# 用户原话：「有些单位部署时需要指向两个目标，但是你只做了一次判定」。
# core 目前只有单目标接口，所以「收 N 个」这件事由 controller 记账：
#   begin_targets() 开一次会话 → accept_target() 每收一个返回 target_collected
#   → 凑够 _need 个时返回 play_card（带 targets 数组，界面再交给 core）。
# N = 1 时走的是同一套代码，但第一次 accept 就返回 play_card，与旧路径完全一致。

func begin_targets(sheet: Dictionary, card: Card, count: int = 1) -> bool:
	if card == null:
		return false
	# 合法集合仍只认 sheet 里 core 给的那份；空集说明这张牌现在打不出去。
	if _targets_of(sheet, card).is_empty():
		selected_card = null
		_need = 1
		_got = []
		return false
	selected_card = card
	_need = maxi(1, count)
	_got = []
	return true


func targets_needed() -> int:
	return _need


func targets_collected() -> Array:
	return _got.duplicate()


## 进度：{index: 已收几个, total: 共几个, remaining: 还差几个}
func progress() -> Dictionary:
	var total: int = maxi(1, _need)
	return {"index": _got.size(), "total": total,
		"remaining": maxi(0, total - _got.size())}


## 收一个目标。三种返回：
##   {"action": "none"}                       非法（不在 sheet 的合法集里 / 重复）
##   {"action": "target_collected", ...}      收下了，还不够
##   {"action": "play_card", "targets": [...]} 凑齐了，界面可以交给 core
func accept_target(sheet: Dictionary, target: Unit) -> Dictionary:
	if selected_card == null or target == null:
		return {"action": "none"}
	var targets := _targets_of(sheet, selected_card)
	if not targets.has(target) or _got.has(target):
		return {"action": "none"}
	_got.append(target)
	var total: int = maxi(1, _need)
	if _got.size() < total:
		return {
			"action": "target_collected",
			"card": selected_card,
			"target": target,
			"index": _got.size(),
			"total": total,
			"remaining": total - _got.size(),
		}
	return {
		"action": "play_card",
		"card": selected_card,
		"target": _got[0],
		"targets": _got.duplicate(),
		"index": _got.size(),
		"total": total,
	}
