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


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func begin(from: Vector2, skill: bool = false) -> void:
	_tint = SKILL_COLOR if skill else ARROW_COLOR
	_active = true
	_from = from
	_to = from
	_valid = true
	_pulse = 0.0
	visible = true
	queue_redraw()


func update_to(to: Vector2, valid: bool = true) -> void:
	if not _active:
		return
	_to = to
	_valid = valid
	queue_redraw()


func end() -> void:
	_active = false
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
	# 起点圆环：呼吸一点，表明「你是从这里拎起来的」
	var ring_a := 0.55 + 0.25 * sin(_pulse * 6.0)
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
