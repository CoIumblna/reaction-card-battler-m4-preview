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


func cancel() -> void:
	selected_card = null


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
