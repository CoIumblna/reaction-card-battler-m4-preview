extends RefCounted
## 手牌的纯计算层：卡宽、位置、选中、换牌。不碰任何节点。
##
## 规格：docs/implementation-tasks.md §37.4 + §44.3（卡宽公式）+ §44.1.1
##
## 【为什么不 extends Control】
## 卡宽和位置必须能被无头测试直接算出来比对。Control 的 size 要等布局系统跑一轮，
## `extends SceneTree` 的测试脚本根本不跑主循环，测 Control 只会得到 0。
## 所以「算」全在这里，「画」在 hand_view 里照做。

const CARD_W := 200.0      # 与 card_view.gd 一致
const CARD_H := 300.0
const MIN_CARD_W := 96.0   # 9 张时的下限：再窄就看不清费用角标
const GAP := 11.0
const SCREEN_W := 1280.0

var selected: int = -1
var mulligan_picked: Array = []


## 计算整排手牌的几何。返回 {card_w, visible, total_w, positions}。
func layout(sheet: Dictionary) -> Dictionary:
	var hand: Array = sheet.get("hand", [])
	var n: int = hand.size()
	if n <= 0:
		return {"card_w": CARD_W, "visible": 0, "total_w": 0.0, "positions": []}

	var w: float = _card_w_for(n)
	var total: float = n * w + (n - 1) * GAP
	# 极小概率下公式被 GAP 拖到下限以下（n 极大），此时宁可溢出也不压到不可读。
	if total > SCREEN_W:
		w = maxf(MIN_CARD_W, (SCREEN_W - (n - 1) * GAP) / float(n))
		total = n * w + (n - 1) * GAP

	var x0: float = (SCREEN_W - total) * 0.5
	var positions: Array = []
	for i in range(n):
		positions.append(x0 + i * (w + GAP))

	return {
		"card_w": w,
		"visible": n,
		"total_w": total,
		"positions": positions,
	}


func _card_w_for(n: int) -> float:
	if n <= 1:
		return CARD_W
	var fit: float = (SCREEN_W - (n - 1) * GAP) / float(n)
	return minf(CARD_W, fit)


## 点第 index 张：同一张点第二次 = 取消。返回新的选中下标（-1 = 没有选中）。
func click_card(index: int) -> int:
	if selected == index:
		selected = -1
	else:
		selected = index
	return selected


func clear_selection() -> void:
	selected = -1


## 起手换牌阶段才显示「换牌」按钮。
func is_mulligan_visible(sheet: Dictionary) -> bool:
	return bool(sheet.get("opening_phase", false))


## 勾选 / 取消勾选第 index 张要换掉的牌。
func toggle_mulligan(index: int) -> void:
	if mulligan_picked.has(index):
		mulligan_picked.erase(index)
	else:
		mulligan_picked.append(index)


## 换牌的 payload：真实的 Card 对象数组，直接喂给 battle.mulligan(owner, cards)。
func mulligan_payload(sheet: Dictionary) -> Array:
	var hand: Array = sheet.get("hand", [])
	var out: Array = []
	for idx in mulligan_picked:
		var i: int = int(idx)
		if i >= 0 and i < hand.size():
			out.append(hand[i])
	return out


func clear_mulligan() -> void:
	mulligan_picked.clear()


## 手牌区高度（给 view 算纵向位置用）。
func hand_height() -> float:
	return CARD_H
