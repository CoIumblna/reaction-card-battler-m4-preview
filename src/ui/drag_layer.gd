extends Control
## 拖拽指示层 —— KARDS 那根红色箭头。
##
## KARDS 的操作全靠拖：从手牌往场上拖是部署、从单位往对面拖是攻击、
## 往自己前线拖是移动、拖到目标上是选目标。拖的时候屏幕上会跟着一根
## **红色箭头**，箭头指向当前落点。
##
## 这一层只画，不判合法性（合法与否由 battle_screen 问 core）。
## 不吃鼠标：全屏但 MOUSE_FILTER_IGNORE，否则拖拽过程中的 motion 会被它截走。

## 箭头颜色（KARDS 的红）。技能用琥珀色，和「移动/攻击」区分开。
const ARROW_COLOR := Color(0.92, 0.20, 0.16, 0.92)
const SKILL_COLOR := Color(0.98, 0.72, 0.22, 0.94)
const ARROW_SHADOW := Color(0.0, 0.0, 0.0, 0.42)
## 箭头头部长度与宽度
const HEAD_LEN := 26.0
const HEAD_W := 22.0
const SHAFT_W := 7.0
## 起点那个小圆环
const RING_R := 13.0

var _active: bool = false
var _from: Vector2 = Vector2.ZERO
var _to: Vector2 = Vector2.ZERO
var _valid: bool = true
var _pulse: float = 0.0
var _tint: Color = ARROW_COLOR
## 【悬停模式】部署 / 第 2 个以后的指令目标：用户原话「箭头绘画应当是在鼠标悬空的
## 时候就开始绘画，左键点击选定，因为部署需要松开鼠标」。这时根本没有按住状态，
## 箭头只能由外部每帧喂 update_to()。这一位只影响绘制细节（呼吸慢一点、圆环亮一点），
## 好让玩家一眼看出「现在不用按住，点一下就行」。
var _hover_mode: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 层级：压过棋盘和手牌，但**低于被拖动的那张卡**（hand_view 里给它 60）。
	# 用 z_index 而不是调整 add_child 顺序：树序只能整体压过 hand_view，
	# 那样箭头会盖住正在拖的卡（看着像卡被划了一刀）。
	# 层级：比正在拖的那张卡（hand_view 给 60）更高，箭头头部才不会被卡盖住。
	# 起点已经改成卡的下沿（见 hand_view._card_bottom_global），不会穿过卡面。
	z_index = 70
	# 【锚点故意四边全 0（相等），尺寸由 _fit_size() 显式给】——和 fx_layer 同一套做法。
	# 之前是 set_anchors_preset(PRESET_FULL_RECT) + set_deferred("size", ...)：
	#   1) _ready 跑的时候父节点还没定尺寸，anchors 不会把 size 拉回来 → 曾停在 (0,0)，
	#      箭头照画但全被裁在 0x0 里，屏幕上什么都看不见；
	#   2) 「四边锚点不等 + 再写 size」正是引擎那句 WARNING 的触发条件
	#      （Nodes with non-equal opposite anchors will have their size overridden after _ready()），
	#      fx_smoke 里一直刷。
	# 锚点全 0 + 显式写 size 两者都不会发生，尺寸靠 viewport.size_changed 跟随改分辨率。
	anchor_left = 0.0
	anchor_top = 0.0
	anchor_right = 0.0
	anchor_bottom = 0.0
	offset_left = 0.0
	offset_top = 0.0
	offset_right = 0.0
	offset_bottom = 0.0
	# 推迟到 idle：_ready 里父节点可能还没布局完，get_parent_area_size() 会拿到 0。
	set_deferred("size", _target_size())
	if not get_viewport().size_changed.is_connected(_fit_size):
		get_viewport().size_changed.connect(_fit_size)


## 这一层该多大：优先父区域，拿不到（父节点还没布局 / 本身 0×0）再退回视口矩形。
func _target_size() -> Vector2:
	var want := get_parent_area_size()
	if want.x <= 1.0 or want.y <= 1.0:
		want = get_viewport_rect().size
	return want


## 铺满父区域。锚点全 0，所以 offset 写多少 size 就是多少；
## 同时显式写一版 size，保证 headless / 父节点未布局时调用完立刻是目标尺寸。
func _fit_size() -> void:
	var want := _target_size()
	offset_left = 0.0
	offset_top = 0.0
	offset_right = want.x
	offset_bottom = want.y
	size = want


func begin(from: Vector2, skill: bool = false) -> void:
	_hover_mode = false
	_tint = SKILL_COLOR if skill else ARROW_COLOR
	_active = true
	_from = from
	_to = from
	_valid = true
	_pulse = 0.0
	visible = true
	queue_redraw()


## 悬停模式：没有「按住」这个状态，箭头一出现就亮着，终点由外部每帧更新。
## 和 begin() 的唯一区别是 _hover_mode 那一位 —— 箭头长得一样，手感不同。
func begin_hover(from: Vector2) -> void:
	begin(from, false)
	_hover_mode = true
	queue_redraw()


func is_hover_mode() -> bool:
	return _hover_mode


## 当前起点（外部要在「松手后接着画」时用它接上，别去读私有 _from）。
func from_point() -> Vector2:
	return _from


## 拖动中实时更新起点（手牌拖拽时，卡跟着鼠标走，箭头也得从卡底跟着走）。
func set_from(from: Vector2) -> void:
	if not _active:
		return
	_from = from
	queue_redraw()


func update_to(to: Vector2, valid: bool = true) -> void:
	if not _active:
		return
	_to = to
	_valid = valid
	queue_redraw()


func end() -> void:
	_active = false
	_hover_mode = false
	visible = false
	queue_redraw()


func is_active() -> bool:
	return _active


func _process(delta: float) -> void:
	if not _active:
		return
	_pulse += delta
	queue_redraw()


func _draw() -> void:
	if not _active:
		return
	var col := _tint if _valid else Color(0.55, 0.55, 0.58, 0.75)
	var d := _to - _from
	var len := d.length()
	# 起点圆环：呼吸一点，表明「你是从这里拎起来的」。
	# 悬停模式压慢一倍 + 抬高底噪：不用按住键，圆环要更「亮着」，别让人误以为是拖拽残留。
	var ring_a := 0.55 + 0.25 * sin(_pulse * 6.0)
	if _hover_mode:
		ring_a = 0.72 + 0.18 * sin(_pulse * 3.0)
	draw_arc(_from, RING_R, 0.0, TAU, 28, Color(col.r, col.g, col.b, ring_a), 2.5, true)
	if len < HEAD_LEN + 6.0:
		return
	var dir := d / len
	var perp := Vector2(-dir.y, dir.x)
	var tip := _to
	var neck := tip - dir * HEAD_LEN

	# 阴影（先画粗一档的黑色，再压彩色上去，深色背景上也能看清）
	draw_line(_from, neck, ARROW_SHADOW, SHAFT_W + 5.0, true)
	draw_colored_polygon(PackedVector2Array([
		tip + dir * 3.0,
		neck + perp * (HEAD_W * 0.5 + 2.5),
		neck - perp * (HEAD_W * 0.5 + 2.5),
	]), ARROW_SHADOW)

	# 箭杆（略带锥度的两段，KARDS 的箭头是粗细变化的）
	var mid := _from.lerp(neck, 0.5)
	draw_line(_from, mid, col, SHAFT_W * 0.62, true)
	draw_line(mid, neck, col, SHAFT_W, true)

	# 箭头
	draw_colored_polygon(PackedVector2Array([
		tip,
		neck + perp * (HEAD_W * 0.5),
		neck - perp * (HEAD_W * 0.5),
	]), col)
