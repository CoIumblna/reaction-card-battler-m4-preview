extends Control
## 手牌区 —— 按 KARDS 的手牌排布重做。
##
## KARDS 的手牌是这样的：
##   - 一排卡**扇形**铺开，越靠边越倾斜，中间那张几乎不斜
##   - 鼠标停在某张上，那张就**抬起来**并稍微放大（并且盖住邻居）
##   - 点击选中后卡再抬高一点，同时 battle_screen 弹「这张牌能打谁」的提示
##
## 卡宽与横向位置仍然向 HandController 要（那是被测试锁定的几何契约，
## 见 tests/ui_hand_flow_test.gd）。本文件只负责把「已经算好的 x」加上**扇形角度**
## 和**悬停抬升**，属于纯表现层，不改变任何可被测试的数值。
##
## 规格：docs/implementation-tasks.md §37.4 + §44.3

signal card_clicked(index: int)
signal card_right_clicked(index: int)
signal card_hovered(index: int)
signal card_unhovered()
## 拖拽打出手牌（KARDS 的操作方式：把手牌拖到场上）。
## 与棋盘共用同一套拖拽语义，button 恒为左键（右键在手牌上是看详情）。
signal card_drag_started(index: int, global_pos: Vector2, button: int)
signal card_drag_moved(global_pos: Vector2, button: int)
signal card_drag_released(index: int, global_pos: Vector2, button: int)

const CARD_H := 300.0
## CardView 里 VBox 的实际内容高度会略超 300，缩放时按这个「真实占用高度」算，
## 否则底部攻御数字会被切掉。get_combined_minimum_size() 每帧都是实测值，
## 这里只是给一个不小于实际值的兜底下界。
const CARD_FULL_H := 316.0

## 扇形：最边上一张的最大倾角（度），以及每张相对中心的最大抬升量
const FAN_MAX_DEG := 7.0
const FAN_LIFT := 16.0
## 悬停那一张的抬升量（KARDS 是明显抬起来，盖住邻居）
const HOVER_LIFT := 34.0
## 选中那一张的抬升量
const SELECT_LIFT := 16.0

var _ctl = null
var _cards: Array = []      # CardView 数组
var _selected: int = -1
var _picked: Array = []
var _hover := -1
## 按下待判定：按下时不动手，等松手时再决定是「点」还是「拖」
const DRAG_THRESHOLD := 10.0
var _press_index: int = -1
var _press_pos: Vector2 = Vector2.ZERO
var _drag_index: int = -1
var _drag_pos: Vector2 = Vector2.ZERO
## 上次 refresh 算好的「基准」几何。悬停进出时只在这上面加减，
## 不做「先乘 1.06 再除回来」这种会累积漂移的反推。
var _base_scale: Array = []
var _base_y: Array = []
var _base_deg: Array = []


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
		_hover = -1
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
	var n: int = hand.size()

	# 悬停下标越界（手牌变少）就复位，否则会一直有一张被抬起
	if _hover >= n:
		_hover = -1

	# 扇形：以整排中心为轴，越靠外倾角越大；倾斜后底部会互相交叉，
	# 所以同时按 |i - 中心| 给一点纵向抬升，视觉上才是「摊成一片」。
	var mid: float = (n - 1) * 0.5
	_base_scale.clear()
	_base_y.clear()
	_base_deg.clear()
	for i in range(n):
		var v: CardView = _cards[i]
		var card: Card = hand[i]
		v.set_card({
			"id": card.id, "name": card.display_name, "type": card.type,
			"cost": card.cost, "element": card.element, "attack": card.attack,
			"defense": card.defense, "keywords": card.keywords,
			"unit_class": card.unit_class, "kind": card.kind, "power": card.power,
			"target": card.target, "count": 1,
			"desc": card.desc, "abilities": card.abilities,
			"operation_cost": card.operation_cost,
		})
		var x: float = float(xs[i]) if i < xs.size() else 0.0
		# 宽度按 controller 给的卡宽缩放；高度按「这张卡的真实内容高度」再兜一次底。
		var content_h: float = maxf(CARD_FULL_H, v.get_combined_minimum_size().y)
		var scale: float = w / float(CardView.CARD_W)
		var avail_h: float = maxf(1.0, size.y - 8.0)
		scale = minf(scale, avail_h / content_h)
		var drawn_h: float = content_h * scale

		# 扇形角与抬升
		var t: float = 0.0 if n <= 1 else (float(i) - mid) / mid   # -1..1
		var deg: float = t * FAN_MAX_DEG
		var fan_lift: float = absf(t) * FAN_LIFT * 0.35

		# 底下留 8px：扇形绕底边旋转，贴死窗口下沿会让卡底边框被切掉。
		var base_y: float = maxf(0.0, size.y - drawn_h - 14.0) + fan_lift
		_base_scale.append(scale)
		_base_y.append(base_y)
		_base_deg.append(deg)

		v.size = Vector2(CardView.CARD_W, CardView.CARD_H)
		v.custom_minimum_size = Vector2(CardView.CARD_W, CardView.CARD_H)
		# 绕底边中心旋转：像卡片立在一个支点上往前倒/后仰
		v.pivot_offset = Vector2(CardView.CARD_W * 0.5, CardView.CARD_H)
		v.position = Vector2(x + (w - CardView.CARD_W * scale) * 0.5, base_y)
		# 换牌勾选的牌压暗并加一圈警示色
		var is_picked: bool = _picked.has(i)
		v.modulate = Color(1, 0.75, 0.75) if is_picked else Color.WHITE
		v.mouse_filter = Control.MOUSE_FILTER_STOP

	# 基准算完再统一叠加「选中 / 悬停」的抬升，避免两处公式各写一遍
	_apply_hover_only()

	# 容器高度按最长的那张算，父节点据此留位
	custom_minimum_size = Vector2(1280, CARD_H)


## 悬停：先把「哪一张被抬起」记下来，再通知 battle_screen 弹大图。
func _on_card_hover(index: int) -> void:
	if _hover != index:
		_hover = index
		_apply_hover_only()
	card_hovered.emit(index)


func _on_card_unhover() -> void:
	if _hover != -1:
		_hover = -1
		_apply_hover_only()
	card_unhovered.emit()


## 只重排（不重新 set_card）：悬停进出时每帧重设全部卡面很浪费，
## 而且会把正在播的卡面动画打断。这里只动位置/缩放/层级。
func _apply_hover_only() -> void:
	var n := _cards.size()
	if n <= 0 or _base_scale.size() != n:
		return
	for i in range(n):
		var v: CardView = _cards[i]
		if not is_instance_valid(v):
			continue
		var deg: float = float(_base_deg[i])
		var y: float = float(_base_y[i])
		var s: float = float(_base_scale[i])
		if i == _selected:
			y -= SELECT_LIFT
		if i == _hover:
			# 悬停的那张抬得最高，并且放大一点（KARDS 的手感）
			y -= HOVER_LIFT
			s *= 1.06
		# 悬停抬起用 Tween 补间，手感才像「卡被拎起来」；
		# 其它情况（首次布局、选中变化）直接到位，避免开场二十张卡一起缓动。
		var target_scale := Vector2.ONE * s
		if i == _hover or _hover == -1:
			if v.has_meta("tween") and is_instance_valid(v.get_meta("tween")):
				(v.get_meta("tween") as Tween).kill()
			var tw := create_tween()
			tw.set_parallel(true)
			tw.tween_property(v, "scale", target_scale, 0.10)
			tw.tween_property(v, "position", Vector2(v.position.x, y), 0.10)
			v.set_meta("tween", tw)
		else:
			v.scale = target_scale
			v.position = Vector2(v.position.x, y)
		v.rotation_degrees = deg
		v.z_index = 20 if i == _hover else (10 if i == _selected else 0)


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
	# 左键：先记下来，等松手 / 拖动超过阈值再决定
	_press_index = index
	_press_pos = mb.global_position
	_drag_index = -1


## 松手与拖动都在这里轮询（松手可能发生在 hand_view 之外，靠事件流拿不到）
func _process(_delta: float) -> void:
	if _press_index < 0:
		return
	var gp := get_global_mouse_position() if is_inside_tree() else _press_pos
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		if _drag_index < 0 and (_press_pos - gp).length() > DRAG_THRESHOLD:
			_drag_index = _press_index
			card_drag_started.emit(_press_index, gp, MOUSE_BUTTON_LEFT)
		if _drag_index >= 0:
			_drag_pos = gp
			card_drag_moved.emit(gp, MOUSE_BUTTON_LEFT)
		return
	# 松手
	var idx := _press_index
	var was_drag := _drag_index
	_press_index = -1
	_drag_index = -1
	if was_drag >= 0:
		card_drag_released.emit(idx, gp, MOUSE_BUTTON_LEFT)
	else:
		card_clicked.emit(idx)


## 当前正在拖的手牌下标（-1 = 没在拖）
func dragging_card() -> int:
	return _drag_index


## 当前选中下标（给 battle_screen 判断要不要重画）
func selected() -> int:
	return _selected


## 当前悬停下标（-1 = 没有）。给自检脚本断言用。
func hovered() -> int:
	return _hover
