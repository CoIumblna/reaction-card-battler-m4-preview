extends Control
## 悬停放大卡 —— 直接复用 CardView，按 1.6 倍放大后浮在鼠标旁边。
##
## 为什么不自己再画一套：
##   之前这里是一份「手搓的小卡片」（自己排头像/名字/攻防），
##   和手牌里的 CardView 长得不一样，改一次版式要改两个地方，很快就漂了。
##   现在统一成「把 CardView 放大」，手牌、悬停、详情看到的是同一张卡。
##
## 只吃 Card 的字段，不碰 core。

## 放大的倍数（200x300 → 320x480，看得清费用与攻防）
const ZOOM := 1.6
## 浮层与鼠标/屏幕边缘留的空隙
const MARGIN := 14.0

var _view: CardView
var _card_id: String = ""
## 供 battle_screen 用 set() 记录「当前悬停的是哪张手牌 / 哪个单位」
var _hover_unit: Unit = null
var _hover_index: int = -1


func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view = CardView.new()
	_view.scale = Vector2.ONE * ZOOM
	add_child(_view)


func _build_if_needed() -> void:
	pass


## 用一张 Card 打开（手牌用）。
func show_card(card: Card) -> void:
	if card == null:
		hide_card()
		return
	_card_id = str(card.id)
	_view.set_card({
		"id": card.id, "name": card.display_name, "type": card.type,
		"cost": card.cost, "element": card.element, "attack": card.attack,
		"defense": card.defense, "keywords": card.keywords,
		"unit_class": card.unit_class, "kind": card.kind, "power": card.power,
		"target": card.target, "count": 1, "desc": card.desc,
		"abilities": card.abilities, "operation_cost": card.operation_cost,
	})
	visible = true


## 用一个场上单位打开（单位没有 Card 对象，用 id 去 cards.json 补说明）。
func show_unit(u: Unit) -> void:
	if u == null or u.is_hq:
		hide_card()
		return
	_card_id = str(u.id)
	var d: Dictionary = {}
	var info = load("res://src/ui/card_info.gd").new()
	if info != null:
		d = info.call("info_of", _card_id)
	_view.set_card({
		"id": _card_id, "name": u.display_name, "type": "unit",
		"cost": int(d.get("cost", 1)), "element": u.element,
		"attack": u.attack, "defense": u.max_hp, "keywords": u.keywords,
		"unit_class": u.unit_class, "count": 1,
		"desc": str(d.get("desc", "")), "abilities": u.abilities,
		"operation_cost": u.operation_cost,
	})
	visible = true


func hide_card() -> void:
	visible = false


## 摆在屏幕右侧固定一列，纵向跟着鼠标走。
##
## 为什么不做「贴着鼠标漂」：手牌就贴在屏幕底边，跟着鼠标右移会立刻出屏、
## 跟着上移又会盖住棋盘；KARDS 本体也是固定在侧边出一张放大的卡。
func place_near(mouse: Vector2, area: Vector2) -> void:
	var w: float = CardView.CARD_W * ZOOM
	var h: float = CardView.CARD_H * ZOOM
	var x: float = maxf(MARGIN, area.x - w - MARGIN)
	var y: float = clampf(mouse.y - h * 0.5, MARGIN, maxf(MARGIN, area.y - h - MARGIN))
	position = Vector2(x, y)


## 兼容旧调用点（固定在屏幕右侧顶端）。
func place_at_right(vp: Vector2, top_y: float) -> void:
	var w: float = CardView.CARD_W * ZOOM
	position = Vector2(maxf(MARGIN, vp.x - w - MARGIN), top_y)
