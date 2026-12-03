extends Control
## 悬停放大卡（KARDS 的「鼠标移上去，右侧浮出一张放大的卡」）。
##
## 【为什么不做成左键弹出】
## 左键在手牌上已经绑了「选中准备出牌」、在场上绑了「选中单位」，
## 再抢左键会让「想出牌却弹出详情」变成最常见的误操作。
## KARDS 本体也是悬停/右键看大图，所以这里跟随悬停。
##
## 只吃 Card 的字段与 CardInfo 的数据，不碰 core。

const PANEL_W := 250.0
const PANEL_H := 372.0

var _panel: PanelContainer
var _art: TextureRect
var _name: Label
var _cost: Label
var _meta: Label
var _kw: Label
var _desc: Label
var _abs: Label
var _info = null
var _card_id: String = ""
## 供 battle_screen 用 set() 记录「当前悬停的是哪张手牌 / 哪个单位」，
## 刷新时据此原地更新浮层内容。
var _hover_unit: Unit = null
var _hover_index: int = -1


func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_info = load("res://src/ui/card_info.gd").new()
	_build()


func _build() -> void:
	_panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.09, 0.10, 0.13, 0.97)
	sb.set_corner_radius_all(10)
	sb.set_border_width_all(2)
	sb.border_color = UiTheme.ACCENT
	sb.set_content_margin_all(8)
	_panel.add_theme_stylebox_override("panel", sb)
	_panel.custom_minimum_size = Vector2(PANEL_W, PANEL_H)
	_panel.size = Vector2(PANEL_W, PANEL_H)
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 5)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(col)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(head)

	_cost = UiTheme.label("", UiTheme.FONT_LG, UiTheme.ACCENT)
	head.add_child(_cost)
	_name = UiTheme.label("", UiTheme.FONT_LG, UiTheme.TEXT)
	_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	head.add_child(_name)

	var frame := Control.new()
	frame.custom_minimum_size = Vector2(PANEL_W - 20.0, 168.0)
	frame.clip_contents = true
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(frame)

	_art = TextureRect.new()
	_art.set_anchors_preset(Control.PRESET_FULL_RECT)
	_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(_art)

	_meta = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	col.add_child(_meta)

	_kw = UiTheme.label("", UiTheme.FONT_SM, UiTheme.WARN)
	_kw.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	col.add_child(_kw)

	_desc = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT)
	_desc.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_desc.custom_minimum_size = Vector2(PANEL_W - 20.0, 0)
	col.add_child(_desc)

	_abs = UiTheme.label("", UiTheme.FONT_SM, UiTheme.ACCENT)
	_abs.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_abs.custom_minimum_size = Vector2(PANEL_W - 20.0, 0)
	col.add_child(_abs)


## 用一张 Card 打开（手牌用）。
func show_card(card: Card) -> void:
	if card == null:
		hide_card()
		return
	_card_id = str(card.id)
	_name.text = str(card.display_name)
	_cost.text = str(card.cost)
	var tint := UiTheme.element_color(str(card.element))
	_panel.add_theme_stylebox_override("panel", _panel_style(tint))
	_art.texture = _tex_of(_card_id)
	var meta_bits: Array[String] = []
	if str(card.element) != "none":
		meta_bits.append(Element.display_name(str(card.element)))
	if str(card.type) == "unit":
		meta_bits.append(str(CardLib.UNIT_CLASS_NAMES.get(str(card.unit_class), str(card.unit_class))))
		meta_bits.append("%d / %d" % [card.attack, card.defense])
	else:
		meta_bits.append(UiText.t("card_kind_order"))
	_meta.text = "  ".join(meta_bits)
	_fill_extra(_card_id, card.keywords, card.desc, card.abilities)
	visible = true


## 用一个场上单位打开（单位没有 Card 对象，用 id 去 cards.json 找说明）。
func show_unit(u: Unit) -> void:
	if u == null or u.is_hq:
		hide_card()
		return
	_card_id = str(u.id)
	_name.text = str(u.display_name)
	_cost.text = str(u.operation_cost)
	var tint := UiTheme.element_color(str(u.element))
	_panel.add_theme_stylebox_override("panel", _panel_style(tint))
	_art.texture = _tex_of(_card_id)
	_meta.text = "%s  %d / %d" % [Element.display_name(str(u.element)), u.attack, u.hp]
	_fill_extra(_card_id, u.keywords, "", u.abilities)
	visible = true


func hide_card() -> void:
	visible = false


func _panel_style(tint: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.09, 0.10, 0.13, 0.97)
	sb.set_corner_radius_all(10)
	sb.set_border_width_all(2)
	sb.border_color = tint if tint != Color(0, 0, 0) else UiTheme.ACCENT
	sb.set_content_margin_all(8)
	return sb


func _tex_of(card_id: String) -> Texture2D:
	var path := CardView.ART_DIR + card_id + ".png"
	if not ResourceLoader.exists(path):
		return null
	var res := load(path)
	return res if res is Texture2D else null


## 词条 / 规则文字 / 技能名。desc 为空时从 cards.json 查（场上单位走这条路）。
func _fill_extra(card_id: String, keywords: Array, desc: String, abilities: Array) -> void:
	var d: Dictionary = _info.call("info_of", card_id)
	var kws: Array[String] = []
	for k in keywords:
		kws.append(CardLib.keyword_name(str(k)))
	if kws.is_empty():
		for k in (d.get("keywords", []) as Array):
			kws.append(CardLib.keyword_name(str(k)))
	_kw.text = "、".join(kws)
	_kw.visible = not kws.is_empty()

	var body := desc.strip_edges()
	if body == "":
		body = str(d.get("desc", ""))
	_desc.text = body
	_desc.visible = body != ""

	var names: Array[String] = []
	var src_abs: Array = abilities if not abilities.is_empty() else d.get("abilities", [])
	for a in src_abs:
		var nm := CardLib.effect_name(str(a))
		names.append(nm if nm != str(a) else str(a))
	_abs.text = ("%s：%s" % [UiText.t("battle_detail_abilities"), "、".join(names)]) if not names.is_empty() else ""
	_abs.visible = not names.is_empty()


## 摆到屏幕右侧（盖在战报上方，鼠标不动时能看清）。
func place_at_right(vp: Vector2, top_y: float) -> void:
	_panel.position = Vector2(vp.x - PANEL_W - 18.0, top_y)
