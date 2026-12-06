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
## 手牌绘制宽度上限（参考图 1280 宽屏下约 140px）
const HAND_CARD_W := 146.0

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
## 拖动时的缩放：**直接铺到「手牌卡标准宽」的相对大小之上再放大一点**。
## 手牌里每张卡按 HAND_CARD_W(146) 缩着画（≈0.73），拖动时如果只乘 1.18
## 得到 0.86 —— 还是比手牌看着小，用户原话「像没从手牌里拿出来」。
## KARDS 拖出去的那张是接近满尺寸的，所以这里按「卡片本真尺寸」的比例放大：
## 146/200 = 0.73 的手牌态 → 拖拽态取 0.95（接近 400×600 的原始大小，
## 又不至于顶到屏幕边上）。
const DRAG_SCALE_REL := 0.95    # 相对 CardView.CARD_W 的绝对缩放
const HOVER_SCALE_STEP := 1.06  # 悬停放大的倍数（相对手牌态）
var _press_index: int = -1
var _press_pos: Vector2 = Vector2.ZERO
var _drag_index: int = -1
var _drag_pos: Vector2 = Vector2.ZERO
## 指向型指令：卡从手牌里「弹出一点」后保持不动，只让箭头跟随鼠标。
## 由 battle_screen 在 card_drag_started 之后回设（因为只有它知道卡是不是指向型）。
var _drag_anchored: bool = false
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
		# 【KARDS 手牌尺寸】参考图里手牌宽约占屏幕 11%（1280 上约 140px），
		# 而且**整张卡要完整可见**（之前按 controller 的 200px 铺开，卡底攻防被
		# 窗口下沿切掉了）。所以这里把绘制宽度夹到 HAND_CARD_W，再按高兜底。
		var draw_w: float = minf(w, HAND_CARD_W)
		var scale: float = draw_w / float(CardView.CARD_W)
		var avail_h: float = maxf(1.0, size.y - 10.0)
		scale = minf(scale, avail_h / float(CardView.CARD_H))

		# 扇形角与抬升
		var t: float = 0.0 if n <= 1 else (float(i) - mid) / mid   # -1..1
		var deg: float = t * FAN_MAX_DEG
		var fan_lift: float = absf(t) * FAN_LIFT * 0.35

		# 底下留 6px：扇形绕底边旋转，贴死窗口下沿会让卡底边框被切掉。
		var base_y: float = maxf(0.0, size.y - CardView.CARD_H * scale - 6.0) + fan_lift
		# 【缩放锚点补偿】Godot 的 scale 绕 pivot_offset（底边中心）缩放，
		# 于是 position.y 并不等于可见顶边：可见顶边 = position.y + 300*(1-scale)。
		# 不补偿卡会被往下推约 86px，底部攻/防被窗口切掉 —— 用户报的「手牌被裁」。
		# 补偿后的值直接存进 _base_y，_apply_hover_only() 才不会把它覆盖掉。
		base_y = base_y - CardView.CARD_H * (1.0 - scale)
		_base_scale.append(scale)
		_base_y.append(base_y)
		_base_deg.append(deg)

		# 【拖动中的卡不受重排管辖】它的位置由 _follow_mouse() 每帧决定。
		# 不跳过的话，拖拽期间任何一次 _refresh()（出牌后、AI 行动后、悬停进出）
		# 都会把它瞬间拽回手牌槽位，手感就是「卡闪烁、没跟手」。
		if i == _drag_index:
			v.size = Vector2(CardView.CARD_W, CardView.CARD_H)
			v.custom_minimum_size = Vector2(CardView.CARD_W, CardView.CARD_H)
			v.pivot_offset = Vector2(CardView.CARD_W * 0.5, CardView.CARD_H)
			continue

		v.size = Vector2(CardView.CARD_W, CardView.CARD_H)
		v.custom_minimum_size = Vector2(CardView.CARD_W, CardView.CARD_H)
		# 绕底边中心旋转：像卡片立在一个支点上往前倒/后仰
		v.pivot_offset = Vector2(CardView.CARD_W * 0.5, CardView.CARD_H)
		# 在 controller 给的「槽位」里水平居中（槽宽仍是 w，卡画得比槽窄一点）
		# 水平同理：绕底边中心缩放，横向可见左边缘 = position.x + 100*(1-scale)
		var vis_x: float = x + (w - CardView.CARD_W * scale) * 0.5
		v.position = Vector2(vis_x - CardView.CARD_W * 0.5 * (1.0 - scale), base_y)
		# 换牌勾选的牌压暗并加一圈警示色
		var is_picked: bool = _picked.has(i)
		v.modulate = Color(1, 0.75, 0.75) if is_picked else Color.WHITE
		v.mouse_filter = Control.MOUSE_FILTER_STOP

	# 基准算完再统一叠加「选中 / 悬停」的抬升，避免两处公式各写一遍
	_apply_hover_only()

	# 【不要再用 CARD_H 兜底下界】卡是按 HAND_CARD_W 缩着画的（约 0.73 倍），
	# 如果这里还写 300，custom_minimum_size 会把父节点给的 224 高顶回去，
	# 手牌区于是从 576 一路长到 876 —— 超出 800 的窗口下沿，
	# 卡底的攻/防数字就被切掉了（用户截图反馈的那一处）。
	custom_minimum_size = Vector2(1280, 48)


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
		if i == _drag_index:
			# 拖拽中：位置归 _follow_mouse()，这里只管层级。
			v.z_index = 60
			continue
		var deg: float = float(_base_deg[i])
		var y: float = float(_base_y[i])
		var s: float = float(_base_scale[i])
		if i == _selected:
			y -= SELECT_LIFT
		if i == _hover:
			# 悬停的那张抬得最高，并且放大一点（KARDS 的手感）
			y -= HOVER_LIFT
			s *= HOVER_SCALE_STEP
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
		# 【拖拽中的那张必须留在最上层】_refresh() 会重跑这里，
		# 之前无条件写 20/10/0，把 _lift_for_drag() 设的 60 抹掉 ——
		# 结果拖动时卡被后画的手牌盖住，看起来像「卡没跟手」。
		if i == _drag_index:
			v.z_index = 60
		elif i == _hover:
			v.z_index = 20
		elif i == _selected:
			v.z_index = 10
		else:
			v.z_index = 0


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
	_drag_anchored = false


## 松手与拖动都在这里轮询（松手可能发生在 hand_view 之外，靠事件流拿不到）
func _process(_delta: float) -> void:
	if _press_index < 0:
		return
	var gp := get_global_mouse_position() if is_inside_tree() else _press_pos
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		if _drag_index < 0 and (_press_pos - gp).length() > DRAG_THRESHOLD:
			_drag_index = _press_index
			# 【起点给卡的底边中点，而不是鼠标按下的点】
			# 箭头如果从卡面内部出发，就会垂直穿过卡图（看着像卡被划了一刀）。
			# KARDS 的箭头是从卡底伸出去的，所以这里换算一次。
			card_drag_started.emit(_press_index, _card_bottom_global(_press_index), MOUSE_BUTTON_LEFT)
			_lift_for_drag(_drag_index)
		if _drag_index >= 0:
			_drag_pos = gp
			_follow_mouse(_drag_index, gp)
			card_drag_moved.emit(gp, MOUSE_BUTTON_LEFT)
		return
	# 松手
	var idx := _press_index
	var was_drag := _drag_index
	_press_index = -1
	_drag_index = -1
	if was_drag >= 0:
		_release_from_drag(idx)
		card_drag_released.emit(idx, gp, MOUSE_BUTTON_LEFT)
	else:
		card_clicked.emit(idx)


## 某张手牌**可见矩形的底边中点**（全局坐标）—— 拖拽箭头从这里出发。
## 卡是按 scale 缩着画的，可见顶边 = position.y + CARD_H*(1-scale)，
## 所以底边 = 那个值 + CARD_H*scale。
func _card_bottom_global(index: int) -> Vector2:
	if index < 0 or index >= _cards.size():
		return Vector2.ZERO
	var v: CardView = _cards[index]
	if not is_instance_valid(v):
		return Vector2.ZERO
	var s: float = v.scale.y
	var top_y: float = v.position.y + CardView.CARD_H * (1.0 - s)
	var cx: float = v.position.x + CardView.CARD_W * 0.5
	return Vector2(cx, top_y + CardView.CARD_H * s) + global_position


## 开始拖：把这张卡从手牌里「拎起来」—— 放大、摆正、压在最上层。
## 用户要求：「拖动出牌时，卡牌完整离开原位，跟随鼠标」。
func _lift_for_drag(index: int) -> void:
	if index < 0 or index >= _cards.size():
		return
	var v: CardView = _cards[index]
	if not is_instance_valid(v):
		return
	v.z_index = 60
	v.rotation_degrees = 0.0
	if v.has_meta("tween") and is_instance_valid(v.get_meta("tween")):
		(v.get_meta("tween") as Tween).kill()
	# 【绝对缩放，不乘手牌基准】手牌基准是 0.73，再乘 1.18 只有 0.86，
	# 拖出去反而比手牌里看着小（用户报的「像没拎起来」）。
	v.scale = Vector2.ONE * DRAG_SCALE_REL


## 拖动中：卡的中心跟着鼠标走（坐标换算到本容器的局部空间）。
func _follow_mouse(index: int, global_pos: Vector2) -> void:
	if _drag_anchored:
		return
	if index < 0 or index >= _cards.size():
		return
	var v: CardView = _cards[index]
	if not is_instance_valid(v):
		return
	var local: Vector2 = global_pos - global_position
	var sc: float = v.scale.x
	# 可见中心 = position + pivot*(1-scale) + (CARD_W,CARD_H)/2*scale
	v.position = Vector2(
		local.x - CardView.CARD_W * 0.5 * sc - CardView.CARD_W * 0.5 * (1.0 - sc),
		local.y - CardView.CARD_H * 0.5 * sc - CardView.CARD_H * (1.0 - sc))


## 松手（无论成不成功）：把卡放回手牌里的样子，几何由下一次 refresh 重算。
func _release_from_drag(index: int) -> void:
	_drag_anchored = false
	if index < 0 or index >= _cards.size():
		return
	var v: CardView = _cards[index]
	if not is_instance_valid(v):
		return
	v.z_index = 0
	v.rotation_degrees = 0.0
	if index < _base_scale.size():
		v.scale = Vector2.ONE * float(_base_scale[index])
	if index < _base_y.size():
		v.position = Vector2(v.position.x, float(_base_y[index]))


## 被拖那张卡的**当前**底边中点（全局坐标）。卡会跟着鼠标走，所以这个值每帧都变，
## 拖拽箭头要用它当起点，否则箭头会穿过卡面。
func dragged_card_bottom() -> Vector2:
	return _card_bottom_global(_drag_index)


## 当前正在拖的手牌下标（-1 = 没在拖）
func dragging_card() -> int:
	return _drag_index


## 当前选中下标（给 battle_screen 判断要不要重画）
func selected() -> int:
	return _selected


## 当前悬停下标（-1 = 没有）。给自检脚本断言用。
func hovered() -> int:
	return _hover


## battle_screen 调：指向型指令卡 drag 开始后把它「钉」在手牌上方一点，不再跟鼠标。
func pin_drag_anchored(index: int) -> void:
	if index < 0 or index >= _cards.size():
		return
	_drag_anchored = true
	var v: CardView = _cards[index]
	# 只弹出一点点（KARDS：卡面稍微抬起，箭头从卡底指向目标），不跟手。
	v.z_index = 60
	v.scale = Vector2.ONE * DRAG_SCALE_REL
	v.rotation_degrees = 0.0
	if index < _base_y.size():
		v.position = Vector2(v.position.x, float(_base_y[index]) - 26.0)
