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
var _gained: Label          # 运行时获得的特效列表（buff / status / aura），KARDS 左键查看
var _gained_box: PanelContainer
## 供 battle_screen 用 set() 记录「当前悬停的是哪张手牌 / 哪个单位」
var _hover_unit: Unit = null
var _hover_index: int = -1


func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view = CardView.new()
	_view.scale = Vector2.ONE * ZOOM
	add_child(_view)

	# 运行时获得特效浮窗：放大卡下方一块深色面板，列出当前 buffs / auras。
	# KARDS 左键点单位就是这个 —— 看的不是卡面印的，是它此刻实际挂着的。
	_gained_box = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.05, 0.06, 0.95)
	sb.set_corner_radius_all(6)
	sb.set_border_width_all(1)
	sb.border_color = UiTheme.ACCENT
	sb.set_content_margin_all(8)
	_gained_box.add_theme_stylebox_override("panel", sb)
	_gained_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_gained_box.visible = false
	add_child(_gained_box)
	_gained = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT)
	_gained.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_gained.custom_minimum_size = Vector2(CardView.CARD_W * ZOOM - 20.0, 0)
	_gained.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_gained_box.add_child(_gained)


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
	_update_gained(u)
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
	if _gained_box != null:
		_gained_box.visible = false


## 汇总单位此刻「额外获得」的特效：buffs（状态表）+ auras（元素附着）+ 临时护盾。
## 只读 Unit，不碰 core。
func _update_gained(u: Unit) -> void:
	var parts: Array[String] = []
	# 【词条】用户要求：关键词也要在浮窗里展示（亮/暗与战场图标一致）
	for k in u.keywords:
		var kid := str(k)
		var nm := CardLib.keyword_name(kid)
		var ds := CardLib.keyword_desc(kid.split(":")[0])
		parts.append(nm if ds == "" else (nm + "：" + ds))
	# 【主动技能】名字 + 花费 + 是否可用（本回合已用 / 指挥点不够会显示暗态）
	# readiness 只是锦上添花：列技能名与花费即可，亮暗看战场图标。
	if not u.abilities.is_empty():
		var eng := EffectEngine.new()
		eng.load_from_file()
		for e in eng.actives_of(u):
			parts.append(UiText.tf("gained_skill_fmt", [str(e.get("name", "")), int(e.get("cost", 0))]))
	# 【被动特效】trigger=passive 的常驻加成也列出来
	if not u.abilities.is_empty():
		var eng2 := EffectEngine.new()
		eng2.load_from_file()
		for e2 in eng2.passives_of(u):
			parts.append(str(e2.get("name", "")))
	# 状态表只加载一次：之前每次循环都 new 一个 StatusTable + 读文件，
	# 而且**根本没调 load_from_file**，于是 get_status() 恒返回 {}，
	# 浮窗里显示的是原始 id（"burn×1（剩2回合）" 而不是「燃烧」）。
	if not u.buffs.is_empty():
		var st := StatusTable.new()
		st.load_from_file("res://data/tables/statuses.json")
		for b in u.buffs:
			var sd: Dictionary = st.get_status(str(b.kind))
			var sname := str(sd.get("name", str(b.kind)))
			parts.append(UiText.tf("gained_buff_fmt", [sname, int(b.stacks), int(b.duration)]))
	for a in u.auras:
		var el := str(a.get("element", ""))
		if el == "" or el == "none":
			continue
		parts.append(UiText.tf("gained_aura_fmt", [Element.display_name(el), float(a.get("amount", 0.0))]))
	if u.shield > 0:
		parts.append(UiText.tf("tile_shield", [u.shield]))
	var smoke: bool = bool(u.get("smoke"))
	if smoke:
		parts.append(UiText.t("tile_smoke"))
	if parts.is_empty():
		_gained_box.visible = false
		return
	_gained.text = UiText.t("tile_gained") + "：" + "；".join(parts)
	_gained_box.visible = true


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
	_layout_gained(w, h)
	# 「已获得特效」框贴在放大卡正下方，高度以前没算进 clamp：
	# 鼠标靠下时它会被屏幕底边裁掉（ops-audit F5）。这里整体上移，保证整块可见。
	if _gained_box != null and _gained_box.visible:
		var box_h: float = maxf(_gained_box.size.y, _gained_box.get_combined_minimum_size().y)
		var bottom: float = position.y + h + 6.0 + box_h
		var limit: float = area.y - MARGIN
		if bottom > limit:
			position.y = maxf(MARGIN, position.y - (bottom - limit))


## 兼容旧调用点（固定在屏幕右侧顶端）。
func place_at_right(vp: Vector2, top_y: float) -> void:
	var w: float = CardView.CARD_W * ZOOM
	position = Vector2(maxf(MARGIN, vp.x - w - MARGIN), top_y)
	_layout_gained(w, CardView.CARD_H * ZOOM)


## 把「已获得特效」面板贴在放大卡正下方（同宽）。
func _layout_gained(w: float, h: float) -> void:
	if _gained_box == null or not _gained_box.visible:
		return
	_gained_box.position = Vector2(0.0, h + 6.0)
	_gained_box.size = Vector2(w, 0.0)
