class_name CardView
extends PanelContainer
## 一张卡牌的外观（可复用组件）—— 按 KARDS 的卡面结构重画。
##
## KARDS 的卡长这样（这里抄的是**信息布局**，不抄素材）：
##   - 整张卡的上半部分被原画铺满（画框到边，不留白边）
##   - 左上角一个显眼的**部署花费**大数字
##   - 右上角一个小的**行动花费**数字（KARDS 单位牌就是两个数字）
##   - 原画下沿压一条深色名字带
##   - 名字带下面是**词条图标**（小图形，不是文字）
##   - 再下面是效果说明（KARDS 语言风格，一两行）
##   - 底部左攻 / 右御（KARDS 就是攻在左下、防在右下）
##
## 为什么这样排：手牌区一排 9 张时每张只有 96~200px 宽，
## 文字多了必然挤成一团。所以「能一眼看懂的」放卡面（费用/攻防/词条图标），
## 「要细看的」放悬停浮层和点击详情（battle_screen 负责）。
##
## 卡图怎么来（约定优于配置）：
##   默认按 id 找 res://assets/cards/<id>.png；
##   卡字典里写了 "image" 字段则优先用它（相对 res:// 的完整路径）。
##   找不到图就显示占位框并把期望路径写出来 —— 作者一眼知道该往哪放。
##
## 它只做「显示」，不认识 Battle / Board / DataLoader，也不改任何数据。

const CARD_W := 200
const CARD_H := 300

## 卡图目录（相对 res://）
const ART_DIR := "res://assets/cards/"

## 部署花费徽标直径（左上角大字）
const BADGE := 38
## 行动花费徽标直径（右上角小字）
const OP_BADGE := 24
## 原画区高度（200 宽的卡，176 高正好把 368x300 的画带铺满而不切脸）
const ART_H := 126.0
## 名字带高度
const NAME_H := 24.0
## 词条图标边长
const KW_ICON := 18.0

var _card: Dictionary = {}

var _art: TextureRect
var _art_ph: Control          # 占位框（没图时显示）
var _art_hint: Label
var _badge: PanelContainer
var _badge_label: Label
var _op_badge: PanelContainer
var _op_label: Label
var _name: Label
var _meta: Label
var _keywords: Label
var _kw_icons: HBoxContainer
var _rule: Label           # 效果说明（KARDS 语言风格，最多两行）
var _rule_bg: PanelContainer  # 说明文字的深色底
var _atk_value: Label
var _def_value: Label
var _atk_title: Label
var _def_title: Label
var _foot: Label

var _flat: StyleBoxFlat       # 本实例私有的卡面样式（不碰主题共享资源）
## 所有内容挂在一个铺满的 Control 上。
## 【必须这样】PanelContainer 会把直接子节点强行拉伸铺满自身，
## 于是「卡图区 176 高、下面再排文字」这种绝对布局会被压平成一整块，
## 表现就是卡图糊满整张卡、名字跑到最底下、效果文字压在脸上。
var _root: Control


func _init() -> void:
	custom_minimum_size = Vector2(CARD_W, CARD_H)
	# 只显示，不吃鼠标事件：放进列表/网格里不会挡住点击
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 卡面内容严格裁在 200x300 里：手牌扇形倾斜时边缘也会互相压，
	# 不裁的话页脚/规则文字会漏到隔壁卡上。
	clip_contents = true
	_build()


# ================================================================ 构建

func _build() -> void:
	# 关键：每个 CardView 自己一份 StyleBoxFlat。
	# 之前用 get_theme_stylebox("panel") 拿主题的共享对象再原地改颜色，
	# 单个预览看不出问题，但一手牌同时显示时，后一张会把前面全改掉。
	_flat = StyleBoxFlat.new()
	_flat.bg_color = UiTheme.PANEL
	_flat.set_corner_radius_all(8)
	_flat.set_border_width_all(2)
	_flat.border_color = UiTheme.LINE
	_flat.content_margin_left = 0
	_flat.content_margin_right = 0
	_flat.content_margin_top = 0
	_flat.content_margin_bottom = 0
	add_theme_stylebox_override("panel", _flat)

	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	# ---- 原画区（贴边铺满卡的上半部分）
	var frame := Control.new()
	frame.set_anchors_preset(Control.PRESET_TOP_WIDE)
	frame.offset_left = 1
	frame.offset_right = -1
	frame.offset_top = 1
	frame.offset_bottom = ART_H
	frame.clip_contents = true
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(frame)

	_art = TextureRect.new()
	_art.set_anchors_preset(Control.PRESET_FULL_RECT)
	_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_art.texture = null
	_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(_art)

	_art_ph = Control.new()
	_art_ph.set_anchors_preset(Control.PRESET_FULL_RECT)
	_art_ph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(_art_ph)

	var ph_bg := ColorRect.new()
	ph_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	ph_bg.color = Color(0, 0, 0, 0.28)
	ph_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art_ph.add_child(ph_bg)

	_art_hint = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	_art_hint.set_anchors_preset(Control.PRESET_FULL_RECT)
	_art_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_art_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_art_hint.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_art_ph.add_child(_art_hint)

	# ---- 部署花费徽标（压住原画左上角，KARDS 那个大数字）
	_badge = PanelContainer.new()
	_badge.position = Vector2(4, 4)
	_badge.custom_minimum_size = Vector2(BADGE, BADGE)
	_badge.size = Vector2(BADGE, BADGE)
	_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(_badge)

	_badge_label = UiTheme.label("1", UiTheme.FONT_XL, Color.WHITE)
	_badge_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_badge_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_badge.add_child(_badge_label)

	# ---- 行动花费徽标（右上角小数字）
	_op_badge = PanelContainer.new()
	_op_badge.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_op_badge.offset_right = -4
	_op_badge.offset_left = -4 - OP_BADGE
	_op_badge.offset_top = 4
	_op_badge.offset_bottom = 4 + OP_BADGE
	_op_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(_op_badge)

	_op_label = UiTheme.label("1", UiTheme.FONT_SM, Color.WHITE)
	_op_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_op_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_op_badge.add_child(_op_label)

	# ---- 名字带（压在原画下沿，KARDS 也是把名字压在画上）
	var name_bg := ColorRect.new()
	name_bg.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	name_bg.offset_top = -NAME_H
	name_bg.color = Color(0.03, 0.035, 0.045, 0.78)
	name_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(name_bg)

	_name = UiTheme.label("", UiTheme.FONT_LG, UiTheme.TEXT)
	_name.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_name.offset_top = -NAME_H
	_name.offset_left = 6
	_name.offset_right = -6
	_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_name.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(_name)

	# ---- 下半部分（原画下面的一块深色面板）
	var body := VBoxContainer.new()
	body.set_anchors_preset(Control.PRESET_TOP_WIDE)
	# 右边多留一点：右下角「御 4」的「御」会被卡框裁掉半个字。
	body.offset_left = 8
	body.offset_right = -10
	body.offset_top = ART_H + 3
	body.offset_bottom = -4
	body.add_theme_constant_override("separation", 2)
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(body)

	# 元素 · 兵科（一行小字）
	_meta = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	_meta.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# 显式给高度：VBox 在空间不够时会把这个 label 压扁，
	# 表现就是「元素：雷 步兵」下半截被裁掉（截图里踩过）。
	_meta.custom_minimum_size = Vector2(0, 18)
	_meta.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	body.add_child(_meta)

	# 词条图标行（KARDS 的侧面小图形；这里横向排一行）
	_kw_icons = HBoxContainer.new()
	_kw_icons.alignment = BoxContainer.ALIGNMENT_CENTER
	_kw_icons.add_theme_constant_override("separation", 3)
	_kw_icons.custom_minimum_size = Vector2(0, KW_ICON)
	_kw_icons.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_kw_icons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(_kw_icons)

	# 词条纯文字行（没有图标的老词条才用得上；有图标时隐藏）
	_keywords = UiTheme.label("", UiTheme.FONT_SM, UiTheme.WARN)
	_keywords.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_keywords.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	body.add_child(_keywords)

	# 效果说明（KARDS 语言风格，最多两行；完整版在详情浮层）
	_rule_bg = PanelContainer.new()
	var rsb := StyleBoxFlat.new()
	rsb.bg_color = Color(0.04, 0.05, 0.07, 0.55)
	rsb.set_corner_radius_all(4)
	rsb.set_content_margin_all(3)
	_rule_bg.add_theme_stylebox_override("panel", rsb)
	_rule_bg.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# 说明文字长了会溢出到下面「攻/御」那一行（截图里就压在一起了）。
	# VBox 只保证 panel 的高度，文字本身不会自动截断，所以这里显式裁掉。
	_rule_bg.clip_contents = true
	_rule_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(_rule_bg)

	_rule = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT)
	_rule.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	# 卡面只有 300 高，说明必须硬截断成 3 行 + 省略号；
	# 完整规则在悬停/右键的详情浮层里，卡面上只需要「知道个大概」。
	_rule.max_lines_visible = 3
	_rule.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_rule.custom_minimum_size = Vector2(0, 0)
	_rule.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_rule.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_rule_bg.add_child(_rule)

	# ---- 底部：左攻 右御（KARDS 就是攻在左下、防在右下）
	# 【横排不竖排】标签压在数字上方会多吃 18px，200x300 的卡本来就紧。
	# 横排「攻 5 …… 御 4」只要一行，省下来的高度留给效果说明。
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

	# ---- 页脚 id × 张数（做数据核对时有用，正常游玩基本不看）
	_foot = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	_foot.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_foot.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_foot.custom_minimum_size = Vector2(0, 14)
	_foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 【不上卡面】id × 张数 是数据核对用的，正常游玩没人看，
	# 但它会吃掉 14px + 一行间距，卡面就正好塞不进 300 高。
	# 需要看的时候走详情浮层（那里有完整的 id 与出处）。


## 底部一个数值块：小标签 + 大数字，横着排（省高度）。
func _stat_block(parent: Control, t: Label, align: int) -> Label:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 4)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(h)

	t.horizontal_alignment = align
	# 两个都居中对齐：一个沉底一个居中会让「御」比数字高出一截。
	t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(t)

	var n := UiTheme.label("0", UiTheme.FONT_XL, UiTheme.TEXT)
	n.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	n.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if align == HORIZONTAL_ALIGNMENT_RIGHT:
		# 右对齐那一侧整体靠右：标签在前、数字在后，读起来仍是「御 4」
		h.alignment = BoxContainer.ALIGNMENT_END
	else:
		h.alignment = BoxContainer.ALIGNMENT_BEGIN
	h.add_child(n)
	return n


# ================================================================ 数据 → 外观

## 换一张卡显示
func set_card(card: Dictionary) -> void:
	_card = card
	var element := str(card.get("element", "none"))
	var tint := UiTheme.element_color(element)

	# 卡面底色随元素走：一眼能分出火/水/雷
	_flat.bg_color = UiTheme.PANEL.lerp(tint, 0.10)
	_flat.border_color = tint

	# 部署花费徽标：元素色实心 + 白字（KARDS 左上那个大数字）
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

	# 行动花费：只对单位卡有意义（指令卡没有「动」的概念，整块隐藏）
	var is_unit := str(card.get("type", "unit")) == "unit"
	_op_badge.visible = is_unit
	if is_unit:
		var op := int(card.get("operation_cost", 1))
		_op_label.text = str(op)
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

	var etext := Element.display_name(element)
	_meta.text = ("元素：%s  " % etext if element != "none" else "元素：无  ") + _class_text(card)
	_meta.add_theme_color_override("font_color", tint if element != "none" else UiTheme.TEXT_DIM)

	# 卡图
	var art_path := art_path_of(card)
	var tex: Texture2D = null
	if ResourceLoader.exists(art_path):
		var res := load(art_path)
		if res is Texture2D:
			tex = res
	_art.texture = tex
	_art_ph.visible = tex == null
	_art.visible = tex != null
	if tex == null:
		_art_hint.text = art_path.get_file()
		_art_hint.tooltip_text = art_path

	# 词条：先试图标（KARDS 那种小图形），一个都认不出来时回落成文字。
	var kws: Array[String] = []
	var icon_cnt := 0
	for kw in card.get("keywords", []):
		var kid := str(kw)
		var ic := IconLib.keyword_icon(kid)
		if ic != null:
			icon_cnt += 1
		kws.append(CardLib.keyword_name(kid))
	_fill_kw_icons(card.get("keywords", []))
	_keywords.text = "、".join(kws) if not kws.is_empty() else " "
	_keywords.visible = icon_cnt == 0 and not kws.is_empty()
	_kw_icons.visible = icon_cnt > 0

	# 效果说明（KARDS 的卡面都有一行规则文字）
	var rule := str(card.get("desc", "")).strip_edges()
	if rule == "":
		var ab_ids: Array = card.get("abilities", [])
		if not ab_ids.is_empty():
			rule = str(ab_ids[0])
	if _rule != null:
		_rule.text = rule
		_rule.visible = rule != ""
	if _rule_bg != null:
		_rule_bg.visible = rule != ""

	# 单位卡：左攻右御。指令卡没有攻防，改成「效果 / 指向」。
	if not is_unit:
		_atk_title.text = "效果"
		_def_title.text = "指向"
		_atk_value.text = str(int(card.get("power", 0)))
		_def_value.text = "敌" if str(card.get("target", "")) == "enemy" else "己"
	else:
		_atk_title.text = "攻"
		_def_title.text = "御"
		_atk_value.text = str(int(card.get("attack", 0)))
		_def_value.text = str(int(card.get("defense", 0)))

	if _foot != null:
		_foot.text = "%s  ×%d" % [str(card.get("id", "")), int(card.get("count", 1))]


## 词条图标行：按 key 建/复用 TextureRect，并把说明挂到 tooltip
func _fill_kw_icons(kw_ids: Array) -> void:
	# 先清空（词条数量不多，直接重建比维护池子简单）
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


## 这张卡该去哪找图：卡里写了 "image" 就用它，否则按 id 约定
static func art_path_of(card: Dictionary) -> String:
	var custom := str(card.get("image", "")).strip_edges()
	if custom != "":
		return custom if custom.begins_with("res://") else "res://" + custom
	var id := str(card.get("id", "")).strip_edges()
	if id == "":
		return ""
	return ART_DIR + id + ".png"


func _class_text(card: Dictionary) -> String:
	# 指令卡没有兵科，显示指令种类（伤害/护盾/治疗/抽牌/强化/充能）。
	if str(card.get("type", "unit")) == "order":
		var k := str(card.get("kind", ""))
		return str(CardLib.CARD_KIND_NAMES.get(k, k if k != "" else UiText.t("card_unnamed")))
	var cls := str(card.get("unit_class", ""))
	var cn := str(CardLib.UNIT_CLASS_NAMES.get(cls, cls if cls != "" else UiText.t("card_unnamed")))
	return cn


## 自检/测试用：底部两个数字的文本
func stats_text() -> String:
	return "攻 %s   御 %s" % [_atk_value.text, _def_value.text]
