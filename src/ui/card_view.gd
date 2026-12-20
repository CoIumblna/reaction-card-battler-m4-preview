class_name CardView
extends PanelContainer
## 一张卡牌的外观（可复用组件）。
##
## 【本轮改动：整张卡就是一张成品图】
## 之前是在 Godot 里用 Label / Panel 拼出「KARDS 风格」的版式 —— 拼得再像也是拼的，
## 换字体、换卡框、改窗口位置都要动代码。现在改成：
##   tools/gen_card_art.py 把七圣召唤立绘合成进 KARDS 官方卡框（Cards_mold），
##   卡名、费用、攻防、规则文字全部由 Python 画进卡框对应的窗口，
##   存成 assets/cards_full/<id>.webp（400x600，2:3）。
##   本控件只做一件事：把这张图铺满 200x300 并等比显示。
##
## 这样做的好处：
##   · 视觉 100% 是 KARDS 的卡框（素材来自 KARDS DIY 工具，demo 不商用）
##   · 卡面细节（字体、花纹、角标位置）不需要在 GDScript 里复刻
##   · 手牌 / 详情 / 牌堆三处显示同一张图，天然一致
##
## 保底：图不存在时回落到「读卡数据画个大概」，不会白屏 ——
## 生成器还没跑过的时候（比如刚 clone 下来）界面仍然可用。
##
## 它只做「显示」，不认识 Battle / Board / DataLoader，也不改任何数据。

const CARD_W := 200
const CARD_H := 300

## 成品卡面目录（由 tools/gen_card_art.py 生成，400x600）
const FULL_DIR := "res://assets/cards_full/"
const FULL_DIR_EN := "res://assets/cards_full_en/"
## 老的单张立绘图（战场横条也在这），保留给「重跑生成器前」的保底路径
const ART_DIR := "res://assets/cards/"

const BADGE := 38          # 保底版式的部署花费徽标
const OP_BADGE := 24
const ART_H := 126.0
const NAME_H := 24.0
const KW_ICON := 18.0

var _card: Dictionary = {}

var _art: TextureRect
var _art_ph: Control
var _art_hint: Label
var _badge: PanelContainer
var _badge_label: Label
var _op_badge: PanelContainer
var _op_label: Label
var _name: Label
var _meta: Label
var _keywords: Label
var _kw_icons: HBoxContainer
var _rule: Label
var _rule_bg: PanelContainer
var _atk_value: Label
var _def_value: Label
var _atk_title: Label
var _def_title: Label

var _flat: StyleBoxFlat
## 保底版式的容器。有成品卡面时整块隐藏，只剩 _art。
var _root: Control


func _init() -> void:
	custom_minimum_size = Vector2(CARD_W, CARD_H)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	_build()


func _build() -> void:
	_flat = StyleBoxFlat.new()
	_flat.bg_color = UiTheme.PANEL
	_flat.set_corner_radius_all(6)
	_flat.set_border_width_all(0)
	_flat.content_margin_left = 0
	_flat.content_margin_right = 0
	_flat.content_margin_top = 0
	_flat.content_margin_bottom = 0
	add_theme_stylebox_override("panel", _flat)

	# ---- 成品卡面：铺满整块，等比缩放到 200x300（源图就是 2:3，不会留边）
	_art = TextureRect.new()
	_art.set_anchors_preset(Control.PRESET_FULL_RECT)
	_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_art.texture = null
	_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_art)

	# ---- 以下全是「没有成品卡面时」的保底版式
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.visible = false
	add_child(_root)

	_art_ph = Control.new()
	_art_ph.set_anchors_preset(Control.PRESET_FULL_RECT)
	_art_ph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_art_ph)

	var ph_bg := ColorRect.new()
	ph_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	ph_bg.color = Color(0, 0, 0, 0.30)
	ph_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art_ph.add_child(ph_bg)

	_art_hint = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	_art_hint.set_anchors_preset(Control.PRESET_FULL_RECT)
	_art_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_art_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_art_hint.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_art_ph.add_child(_art_hint)

	_badge = PanelContainer.new()
	_badge.position = Vector2(4, 4)
	_badge.custom_minimum_size = Vector2(BADGE, BADGE)
	_badge.size = Vector2(BADGE, BADGE)
	_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_badge)
	_badge_label = UiTheme.label("1", UiTheme.FONT_XL, Color.WHITE)
	_badge_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_badge_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_badge.add_child(_badge_label)

	_op_badge = PanelContainer.new()
	_op_badge.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_op_badge.offset_right = -4
	_op_badge.offset_left = -4 - OP_BADGE
	_op_badge.offset_top = 4
	_op_badge.offset_bottom = 4 + OP_BADGE
	_op_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_op_badge)
	_op_label = UiTheme.label("1", UiTheme.FONT_SM, Color.WHITE)
	_op_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_op_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_op_badge.add_child(_op_label)

	var name_bg := ColorRect.new()
	name_bg.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	name_bg.offset_top = -NAME_H
	name_bg.offset_bottom = 0
	name_bg.color = Color(0.03, 0.035, 0.045, 0.78)
	name_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(name_bg)

	_name = UiTheme.label("", UiTheme.FONT_LG, UiTheme.TEXT)
	_name.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_name.offset_top = -NAME_H
	_name.offset_bottom = 0
	_name.offset_left = 6
	_name.offset_right = -6
	_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_name.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_name)

	var body := VBoxContainer.new()
	body.set_anchors_preset(Control.PRESET_TOP_WIDE)
	body.offset_left = 8
	body.offset_right = -10
	body.offset_top = ART_H + 3
	body.offset_bottom = -4
	body.add_theme_constant_override("separation", 2)
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(body)

	_meta = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	_meta.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_meta.custom_minimum_size = Vector2(0, 18)
	_meta.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	body.add_child(_meta)

	_kw_icons = HBoxContainer.new()
	_kw_icons.alignment = BoxContainer.ALIGNMENT_CENTER
	_kw_icons.add_theme_constant_override("separation", 3)
	_kw_icons.custom_minimum_size = Vector2(0, KW_ICON)
	_kw_icons.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_kw_icons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(_kw_icons)

	_keywords = UiTheme.label("", UiTheme.FONT_SM, UiTheme.WARN)
	_keywords.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_keywords.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	body.add_child(_keywords)

	_rule_bg = PanelContainer.new()
	var rsb := StyleBoxFlat.new()
	rsb.bg_color = Color(0.04, 0.05, 0.07, 0.55)
	rsb.set_corner_radius_all(4)
	rsb.set_content_margin_all(3)
	_rule_bg.add_theme_stylebox_override("panel", rsb)
	_rule_bg.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_rule_bg.clip_contents = true
	_rule_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(_rule_bg)

	_rule = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT)
	_rule.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_rule.max_lines_visible = 3
	_rule.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_rule.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_rule.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_rule_bg.add_child(_rule)

	var stats := HBoxContainer.new()
	stats.custom_minimum_size = Vector2(0, 28)
	stats.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(stats)

	_atk_title = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	_atk_value = _stat_block(stats, _atk_title, HORIZONTAL_ALIGNMENT_LEFT)
	var mid := Control.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stats.add_child(mid)
	_def_title = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	_def_value = _stat_block(stats, _def_title, HORIZONTAL_ALIGNMENT_RIGHT)

	# 【P2-7 根因修复】这里原来有一个 `_foot` 标签：创建了、设了三条属性，
	# 然后**从来没有 add_child 到任何父节点**。它是「卡面底部小字」那个
	# 已废弃版式留下的死字段，唯一作用就是每次实例化 CardView 都漏一个
	# 孤儿 Label 在内存里（`Node.get_orphan_node_ids()` 实测能抓到 7 个）。
	# 门禁脚本退出时的 `13 RIDs / 30 ObjectDB leaked` 就是它。
	# 直接删掉；以后要恢复「底部小字」请走已经接线的 `_rule` 那一套控件。


func _stat_block(parent: Control, t: Label, align: int) -> Label:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 4)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(h)
	t.horizontal_alignment = align
	t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(t)
	var n := UiTheme.label("0", UiTheme.FONT_XL, UiTheme.TEXT)
	n.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	n.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.alignment = BoxContainer.ALIGNMENT_END if align == HORIZONTAL_ALIGNMENT_RIGHT else BoxContainer.ALIGNMENT_BEGIN
	h.add_child(n)
	return n


# ================================================================ 数据 → 外观

func set_card(card: Dictionary) -> void:
	_card = card
	var element := str(card.get("element", "none"))
	var tint := UiTheme.element_color(element)
	_flat.bg_color = UiTheme.PANEL.lerp(tint, 0.10)

	# ---- 优先用成品卡面（KARDS 卡框 + 七圣立绘合成）
	var full := full_path_of(card)
	var tex: Texture2D = null
	if ResourceLoader.exists(full):
		var res := load(full)
		if res is Texture2D:
			tex = res

	if tex != null:
		_art.texture = tex
		_art.visible = true
		_root.visible = false
		tooltip_text = ""
		return

	# ---- 保底版式：没有成品卡面时用控件画一个大概
	_art.visible = false
	_root.visible = true
	var art_path := art_path_of(card)
	var tex2: Texture2D = null
	if ResourceLoader.exists(art_path):
		var res2 := load(art_path)
		if res2 is Texture2D:
			tex2 = res2
	if tex2 != null:
		_art.texture = tex2
		_art.visible = true
	_art_ph.visible = tex2 == null
	if tex2 == null:
		_art_hint.text = full.get_file()

	var badge_sb := StyleBoxFlat.new()
	badge_sb.bg_color = tint.darkened(0.12)
	badge_sb.set_corner_radius_all(int(BADGE / 2))
	badge_sb.set_border_width_all(2)
	badge_sb.border_color = Color(1, 1, 1, 0.55)
	badge_sb.content_margin_left = 0
	badge_sb.content_margin_right = 0
	badge_sb.content_margin_top = 0
	badge_sb.content_margin_bottom = 0
	_badge.add_theme_stylebox_override("panel", badge_sb)
	_badge_label.text = str(int(card.get("cost", 1)))

	var is_unit := str(card.get("type", "unit")) == "unit"
	_op_badge.visible = is_unit
	if is_unit:
		_op_label.text = str(int(card.get("operation_cost", 1)))
		var osb := StyleBoxFlat.new()
		osb.bg_color = Color(0.10, 0.10, 0.12, 0.88)
		osb.set_corner_radius_all(int(OP_BADGE / 2))
		osb.set_border_width_all(1)
		osb.border_color = Color(1.0, 0.82, 0.18, 0.95)
		osb.content_margin_left = 0
		osb.content_margin_right = 0
		osb.content_margin_top = 0
		osb.content_margin_bottom = 0
		_op_badge.add_theme_stylebox_override("panel", osb)
		_op_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.35))

	var nm := str(card.get("name", ""))
	_name.text = nm if nm != "" else UiText.t("card_unnamed")

	_meta.text = ("元素：%s  " % Element.display_name(element) if element != "none" else "元素：无  ") + _class_text(card)
	_meta.add_theme_color_override("font_color", tint if element != "none" else UiTheme.TEXT_DIM)

	var kws: Array[String] = []
	var icon_cnt := 0
	for kw in card.get("keywords", []):
		var kid := str(kw)
		if IconLib.keyword_icon(kid) != null:
			icon_cnt += 1
		kws.append(CardLib.keyword_name(kid))
	_fill_kw_icons(card.get("keywords", []))
	_keywords.text = "、".join(kws) if not kws.is_empty() else " "
	_keywords.visible = icon_cnt == 0 and not kws.is_empty()
	_kw_icons.visible = icon_cnt > 0

	var rule := str(card.get("desc", "")).strip_edges()
	if rule == "":
		var ab: Array = card.get("abilities", [])
		rule = str(ab[0]) if not ab.is_empty() else ""
	_rule.text = rule
	_rule_bg.visible = rule != ""

	var is_order := str(card.get("type", "unit")) == "order" or str(card.get("type", "unit")) == "counter"
	_atk_title.text = UiText.t("card_stats_effect") if is_order else UiText.t("card_stats_attack")
	_def_title.text = "" if is_order else UiText.t("card_stats_defense")
	_atk_value.text = str(int(card.get("power", 0))) if is_order else str(int(card.get("attack", 0)))
	_def_value.text = "" if is_order else str(int(card.get("defense", 0)))
	_def_value.visible = not is_order


## 成品卡面的路径（约定优于配置：card 里写了 "full" 就用它）。
static func full_path_of(card: Dictionary) -> String:
	var custom := str(card.get("full", "")).strip_edges()
	if custom != "":
		return custom if custom.begins_with("res://") else "res://" + custom
	if DataLoader.language == "en":
		var enp := FULL_DIR_EN + str(card.get("id", "")) + ".webp"
		if ResourceLoader.exists(enp):
			return enp
	return FULL_DIR + str(card.get("id", "")) + ".webp"


## 单张立绘路径（战场横条 / 保底用）。
static func art_path_of(card: Dictionary) -> String:
	var custom := str(card.get("image", "")).strip_edges()
	if custom != "":
		return custom if custom.begins_with("res://") else "res://" + custom
	return ART_DIR + str(card.get("id", "")) + ".png"


func stats_text() -> String:
	if _card.is_empty():
		return ""
	if str(_card.get("type", "unit")) == "order" or str(_card.get("type", "unit")) == "counter":
		return UiText.tf("card_stats_order", [int(_card.get("power", 0))])
	return UiText.tf("card_stats_unit", [
		int(_card.get("attack", 0)), int(_card.get("defense", 0)),
		int(_card.get("operation_cost", 1))])


## 词条图标行：按 key 建/复用 TextureRect，并把说明挂到 tooltip
func _fill_kw_icons(kw_ids: Array) -> void:
	for c in _kw_icons.get_children():
		c.queue_free()
	var tips: Array[String] = []
	for kw in kw_ids:
		var kid := str(kw)
		var tex := IconLib.keyword_icon(kid)
		if tex == null:
			continue
		var t := TextureRect.new()
		t.texture = tex
		t.custom_minimum_size = Vector2(KW_ICON, KW_ICON)
		t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		t.modulate = Color(1.0, 0.88, 0.45, 1.0)
		t.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_kw_icons.add_child(t)
		var nm := CardLib.keyword_name(kid)
		var ds := CardLib.keyword_desc(kid.split(":")[0])
		tips.append(nm if ds == "" else (nm + "：" + ds))
	tooltip_text = "\n".join(tips)


func _class_text(card: Dictionary) -> String:
	var cls := str(card.get("unit_class", ""))
	if str(card.get("type", "unit")) == "order" or str(card.get("type", "unit")) == "counter":
		return UiText.t("card_kind_order")
	return str(CardLib.UNIT_CLASS_NAMES.get(cls, cls))
