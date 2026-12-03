extends Control
## 手牌区。卡宽与位置全部向 HandController 要，这里只负责把 CardView 摆上去。
##
## 规格：docs/implementation-tasks.md §37.4 + §44.3
##
## 【为什么位置要问 controller】
## 「9 张时每张多宽、从哪开始」是有测试判据的（ui_hand_flow_test）。
## 如果这里自己再算一遍，两份公式迟早漂移，界面显示的和你以为的就对不上了。

signal card_clicked(index: int)
signal card_right_clicked(index: int)
signal card_hovered(index: int)
signal card_unhovered()

const CARD_H := 300.0
## CardView 里 VBox 的实际内容高度会略超 300（名字条 + 卡图 + 元素 + 关键词 + 分隔 + 攻御 + 页脚），
## 缩放时按这个「真实占用高度」算，否则底部攻御数字会被切掉。
# 实测（tools 里量过 get_combined_minimum_size）= 351：名字 24 + 卡图 150 +
# 元素行 23 + 词条 23 + 规则带 26 + 分隔 4 + 攻御 50 + 页脚 23，再加上 VBox 的间距。
# 写小了底部「攻/御」就被窗口边缘切掉。
const CARD_FULL_H := 352.0

var _ctl = null
var _cards: Array = []      # CardView 数组
var _selected: int = -1
var _picked: Array = []


func _ready() -> void:
	theme = UiTheme.make_theme()
	mouse_filter = Control.MOUSE_FILTER_PASS
	_ctl = load("res://src/ui/hand_controller.gd").new()


## 刷新整排手牌。selected 是 HandController.selected，picked 是换牌勾选集合。
func refresh(sheet: Dictionary, selected: int = -1, picked: Array = []) -> void:
	_selected = selected
	_picked = picked
	var hand: Array = sheet.get("hand", [])

	# 数量变化就重建，数量没变就只换内容（避免每帧 new 一堆节点）
	if _cards.size() != hand.size():
		for c in _cards:
			if is_instance_valid(c):
				c.queue_free()
		_cards.clear()
		for i in range(hand.size()):
			var v := CardView.new()
			add_child(v)
			var idx: int = i
			v.gui_input.connect(_on_card_input.bind(idx))
			v.mouse_entered.connect(_on_card_hover.bind(idx))
			v.mouse_exited.connect(_on_card_unhover)
			_cards.append(v)

	var l: Dictionary = _ctl.call("layout", sheet)
	var w: float = float(l.get("card_w", CardView.CARD_W))
	var xs: Array = l.get("positions", [])
	for i in range(hand.size()):
		var v: CardView = _cards[i]
		var card: Card = hand[i]
		v.set_card({
			"id": card.id, "name": card.display_name, "type": card.type,
			"cost": card.cost, "element": card.element, "attack": card.attack,
			"defense": card.defense, "keywords": card.keywords,
			"unit_class": card.unit_class, "kind": card.kind, "power": card.power,
			"target": card.target, "count": 1,
			"desc": card.desc, "abilities": card.abilities,
		})
		var x: float = float(xs[i]) if i < xs.size() else 0.0
		# 宽度按 controller 给的卡宽缩放；高度按「这张卡的真实内容高度」再兜一次底。
		# 不再用写死的 CARD_FULL_H：卡面版式一改（多一行说明、名字折行）常量就过期，
		# 结果是底部的攻/御被窗口边缘切掉。get_combined_minimum_size() 每帧都是实测值。
		var content_h: float = maxf(CARD_FULL_H, v.get_combined_minimum_size().y)
		var scale: float = w / float(CardView.CARD_W)
		var avail_h: float = maxf(1.0, size.y - 8.0)
		scale = minf(scale, avail_h / content_h)
		var drawn_h: float = content_h * scale
		var y: float = maxf(0.0, size.y - drawn_h)
		if i == _selected:
			y -= 14.0    # 选中的那张抬起来一点
		v.scale = Vector2.ONE * scale
		v.size = Vector2(CardView.CARD_W, CARD_H)
		v.custom_minimum_size = Vector2(CardView.CARD_W, CARD_H)
		v.pivot_offset = Vector2.ZERO
		v.position = Vector2(x + (w - CardView.CARD_W * scale) * 0.5, y)
		# 换牌勾选的牌压暗并加一圈警示色
		var is_picked: bool = _picked.has(i)
		v.modulate = Color(1, 0.75, 0.75) if is_picked else Color.WHITE
		v.mouse_filter = Control.MOUSE_FILTER_STOP

	# 容器高度按最长的那张算，父节点据此留位
	custom_minimum_size = Vector2(1280, CARD_H)


## 悬停：把「看大图」交给 battle_screen（它手上有完整的 Card 数据，这里只有 CardView）。
func _on_card_hover(index: int) -> void:
	card_hovered.emit(index)


func _on_card_unhover() -> void:
	card_unhovered.emit()


func _on_card_input(event: InputEvent, index: int) -> void:
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if not mb.pressed:
		return
	if mb.button_index == MOUSE_BUTTON_RIGHT:
		card_right_clicked.emit(index)
		return
	if mb.button_index != MOUSE_BUTTON_LEFT:
		return
	card_clicked.emit(index)


## 当前选中下标（给 battle_screen 判断要不要重画）
func selected() -> int:
	return _selected
