extends Control
## 一个单位的显示块（棋盘格子里的那张「小卡」）。
##
## 版式参考 KARDS 的**战场单位**（不是抄素材，是抄信息布局）：
##   - 中间是卡面图（一眼认出是谁）
##   - 左上角是行动花费（黄色 = 这回合还能动，白色 = 已经动过了）
##   - 左下角是攻击力，右下角是防御力/当前血量（KARDS 就是攻左下、防右下）
##   - 顶部一条深色名字带，压在图上
##   - 底部一行状态标记（护盾 / 附着 / 关键词 / 已移动·已攻击）
##
## 只做显示：不接受点击（点击由 board_view 统一处理，避免每个小块装一遍规则）。
## 不认识 Battle / Board，只吃 Unit 和一小撮标记字符串。

const ART_DIR := "res://assets/cards/"

## 名字带高度 / 数值角标高度（格子只有 150x110，再大就挤了）
const NAME_H := 22.0
const STAT_H := 26.0
const COST_BADGE := 20.0

var unit: Unit = null

var _flat: StyleBoxFlat
var _art: TextureRect
var _art_ph: Control
var _art_hint: Label
var _name: Label
var _atk: Label
var _def: Label
var _atk_box: PanelContainer
var _def_box: PanelContainer
var _cost: PanelContainer
var _cost_label: Label
var _marks: Label
var _kw: Label            # 词条带（名字带下面一行小字）
var _kw_bg: ColorRect
var _hp_bar: ColorRect
var _hp_bg: ColorRect


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true

	_flat = StyleBoxFlat.new()
	_flat.set_corner_radius_all(7)
	_flat.set_border_width_all(2)
	_flat.bg_color = UiTheme.PANEL
	_flat.border_color = UiTheme.LINE
	add_theme_stylebox_override("panel", _flat)

	# ---- 卡面图铺满整块
	_art = TextureRect.new()
	_art.set_anchors_preset(Control.PRESET_FULL_RECT)
	_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_art.texture = null
	_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_art)

	# ---- 没有卡图时的占位（深色底 + 名字首字）
	_art_ph = Control.new()
	_art_ph.set_anchors_preset(Control.PRESET_FULL_RECT)
	_art_ph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_art_ph)
	var ph_bg := ColorRect.new()
	ph_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	ph_bg.color = Color(0, 0, 0, 0.30)
	ph_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art_ph.add_child(ph_bg)
	_art_hint = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	_art_hint.set_anchors_preset(Control.PRESET_FULL_RECT)
	_art_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_art_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_art_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art_ph.add_child(_art_hint)

	# ---- 血条（贴着底部，防御值下降时一眼能看出来）
	_hp_bg = ColorRect.new()
	_hp_bg.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_hp_bg.offset_top = -4
	_hp_bg.offset_bottom = 0
	_hp_bg.color = Color(0, 0, 0, 0.55)
	_hp_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hp_bg)
	_hp_bar = ColorRect.new()
	_hp_bar.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_hp_bar.offset_top = -4
	_hp_bar.offset_bottom = 0
	_hp_bar.color = UiTheme.OK
	_hp_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hp_bar)

	# ---- 顶部名字带
	var name_bar := ColorRect.new()
	name_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	name_bar.offset_bottom = NAME_H
	name_bar.color = Color(0, 0, 0, 0.62)
	name_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(name_bar)

	_name = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT)
	_name.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_name.offset_left = 4
	_name.offset_right = -4
	_name.offset_bottom = NAME_H
	_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_name.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_name)

	# ---- 词条带：名字带下面一行，斜体小字（KARDS 单位牌左下也是这个位置）
	# 词条带同样压在卡图上，先铺一条深底
	_kw_bg = ColorRect.new()
	_kw_bg.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_kw_bg.offset_top = NAME_H
	_kw_bg.offset_bottom = NAME_H + 16
	_kw_bg.color = Color(0.04, 0.05, 0.07, 0.62)
	_kw_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_kw_bg)

	_kw = UiTheme.label("", UiTheme.FONT_SM, UiTheme.WARN)
	_kw.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_kw.offset_left = 3
	_kw.offset_right = -3
	_kw.offset_top = NAME_H + 1
	_kw.offset_bottom = NAME_H + 15
	_kw.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_kw.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_kw.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_kw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_kw)

	# ---- 左上角行动花费（KARDS 的「行动点数」小圆牌）
	_cost = PanelContainer.new()
	_cost.position = Vector2(3, NAME_H + 3)
	_cost.custom_minimum_size = Vector2(COST_BADGE, COST_BADGE)
	_cost.size = Vector2(COST_BADGE, COST_BADGE)
	_cost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_cost)
	_cost_label = UiTheme.label("1", UiTheme.FONT_SM, Color.BLACK)
	_cost_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_cost_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_cost_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cost.add_child(_cost_label)

	# ---- 左下角攻击力（深色底 + 大字 + 小标签）
	_atk_box = PanelContainer.new()
	_atk = _corner_stat(_atk_box, HORIZONTAL_ALIGNMENT_LEFT, UiTheme.ERR)

	# ---- 右下角防御力
	_def_box = PanelContainer.new()
	_def = _corner_stat(_def_box, HORIZONTAL_ALIGNMENT_RIGHT, UiTheme.OK)

	# ---- 底部中间：状态标记
	_marks = UiTheme.label("", UiTheme.FONT_SM, UiTheme.WARN)
	_marks.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_marks.offset_left = 40
	_marks.offset_right = -40
	_marks.offset_top = -STAT_H - 2
	_marks.offset_bottom = -6
	_marks.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_marks.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_marks.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_marks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_marks)


## 画一个「深色圆角块 + 数字」的角落数值（攻/防共用）
func _corner_stat(box: PanelContainer, align: int, tint: Color) -> Label:
	box.custom_minimum_size = Vector2(38, STAT_H)
	box.size = Vector2(38, STAT_H)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0.72)
	sb.set_corner_radius_all(5)
	sb.set_border_width_all(1)
	sb.border_color = tint
	sb.content_margin_left = 2
	sb.content_margin_right = 2
	sb.content_margin_top = 0
	sb.content_margin_bottom = 0
	box.add_theme_stylebox_override("panel", sb)
	add_child(box)
	if align == HORIZONTAL_ALIGNMENT_LEFT:
		box.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
		box.offset_left = 3
		box.offset_top = -STAT_H - 6
		box.offset_bottom = -6
	else:
		box.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		box.offset_right = -3
		box.offset_left = -41
		box.offset_top = -STAT_H - 6
		box.offset_bottom = -6

	var n := UiTheme.label("0", UiTheme.FONT_LG, tint)
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	n.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	n.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(n)
	return n


func set_unit(u: Unit, marks: Array, dimmed: bool = false) -> void:
	unit = u
	if u == null:
		return
	var tint := UiTheme.element_color(str(u.element))
	_flat.bg_color = UiTheme.PANEL.lerp(tint, 0.20)
	if dimmed:
		_flat.bg_color = _flat.bg_color.darkened(0.35)
	_flat.border_color = UiTheme.ACCENT if u.is_hq else tint

	# 卡图
	var path := ART_DIR + str(u.id) + ".png"
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		var res := load(path)
		if res is Texture2D:
			tex = res
	_art.texture = tex
	_art.visible = tex != null
	_art_ph.visible = tex == null
	if tex == null:
		_art_hint.text = str(u.display_name).substr(0, 1)

	_name.text = str(u.display_name)

	# 词条：用 CardLib.keyword_name 转中文（重甲 1 而不是 heavy_armor:1）
	var kws: Array[String] = []
	for k in u.keywords:
		kws.append(CardLib.keyword_name(str(k)))
	_kw.text = "、".join(kws)
	_kw.visible = not kws.is_empty()
	_kw_bg.visible = _kw.visible

	# 悬停显示完整规则（词条说明 + 每个技能的说明），打仗时不用翻手册
	var tips: Array[String] = []
	for k in u.keywords:
		var kd := CardLib.keyword_desc(str(k).split(":")[0])
		if kd != "":
			tips.append(kd)
	for a in u.abilities:
		var e := CardLib.effect_by_id(str(a))
		if e.is_empty():
			continue
		var nm := str(e.get("name", a))
		var ds := str(e.get("desc", ""))
		tips.append(nm if ds == "" else (nm + "：" + ds))
	if tips.is_empty() and not u.abilities.is_empty():
		tips.append(UiText.tf("tile_abilities", [u.abilities.size()]))
	tooltip_text = "\n".join(tips)

	# 行动花费：还要花几点行动点才能动（KARDS 黄色=可动 / 白色=动过了）
	var op := int(u.operation_cost)
	_cost_label.text = str(op)
	var can_act := true
	if u.is_hq:
		_cost.visible = false
	elif int(u.has_attacked) != 0 and not u.is_tank():
		can_act = false
	elif u.has_moved and not u.is_tank():
		can_act = false
	_cost.visible = not u.is_hq
	var csb := StyleBoxFlat.new()
	csb.bg_color = Color(1.0, 0.82, 0.18) if can_act else Color(0.92, 0.92, 0.92)
	csb.set_corner_radius_all(int(COST_BADGE / 2))
	csb.set_border_width_all(1)
	csb.border_color = Color(0, 0, 0, 0.55)
	csb.content_margin_left = 0
	csb.content_margin_right = 0
	csb.content_margin_top = 0
	csb.content_margin_bottom = 0
	_cost.add_theme_stylebox_override("panel", csb)
	_cost_label.add_theme_color_override("font_color", Color.BLACK if can_act else Color(0.35, 0.35, 0.35))

	# 攻/防。总部没有攻击力，只显示血量（攻击力角标整块隐藏，别留个空框）
	if u.is_hq:
		_atk_box.visible = false
		_def_box.visible = true
		_def.text = "%d" % u.hp
	else:
		_atk_box.visible = true
		_def_box.visible = true
		_atk.text = "%d" % u.attack
		_def.text = "%d" % u.hp

	# 血条
	var ratio := 1.0
	if u.max_hp > 0:
		ratio = clampf(float(u.hp) / float(u.max_hp), 0.0, 1.0)
	_hp_bar.anchor_right = ratio
	_hp_bar.color = UiTheme.OK if ratio > 0.5 else (UiTheme.WARN if ratio > 0.25 else UiTheme.ERR)

	# 状态标记：护盾 / 附着 / 关键词 / 行动状态
	var extra: Array = []
	if u.shield > 0:
		extra.append(UiText.tf("tile_shield", [u.shield]))
	if not u.auras.is_empty():
		var els: Array = []
		for a in u.auras:
			els.append(Element.display_name(str(a.get("element", ""))))
		extra.append("·".join(els))
	if u.is_hq and not u.abilities.is_empty():
		extra.append(UiText.t("tile_hq_skill"))
	# 【已移动 / 已攻击 不再写文字】格子只有 150px 宽，中路塞两个字会盖住左右两侧的攻/防。
	# KARDS 的做法就是靠左上角行动花费牌的颜色表达「这回合还能不能动」：
	# 黄色=能，灰白=已用。所以这里只留真正有信息量的状态（盾/附着/总部技能）。
	# marks 参数仍然收，留作将来加图标用，不再拼文字。
	_marks.text = " ".join(extra)
	_marks.add_theme_color_override("font_color", UiTheme.TEXT if dimmed else UiTheme.WARN)


## 自检用：把当前显示的四角数值拼成一行
func stats_text() -> String:
	return UiText.tf("tile_stats_debug", [_atk.text, _def.text, _cost_label.text])
