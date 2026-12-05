extends Control
## 一个单位的显示块（KARDS 战场上的那张「小卡」）。
##
## 【这一版的核心变化：不再自绘 UI，直接显示成品卡面的微缩版】
## 用户：「场上的卡面展示应当是像这样的微缩版，而不是你自己写的 ui」。
## 所以这里把 `assets/cards_full/<id>.webp`（400×600，KARDS 卡框 + 立绘 + 名字
## + 费用 + 攻/防/兵种 + 技能名）整张贴满，只在必要的地方覆盖**动态数值**：
##   · 左上行动花费圆牌（黄 = 这回合还能动 / 灰 = 动过了）
##   · 左下攻击、右下血量（数值会被 buff / 掉血改变，必须盖住卡面印着的原始值）
##   · 底部血条
##   · 右侧一列状态图标（词条 / 护盾 / 元素附着 / buff / 主动技能）
##
## 卡面自己已经印了「部署花费、攻、防、兵种」，所以这里一个都不要重画 ——
## 重画就会跟卡面打架，看起来像两套 UI 叠在一起（上一版就是这么糊的）。
##
## 只做显示：不接受点击（点击由 board_view 统一处理），
## 不认识 Battle / Board，只吃 Unit 和一小撮标记字符串。

## 卡面成品图（400×600，2:3）
const FULL_DIR := "res://assets/cards_full/"
## 立绘横条（368×300，上半身特写）—— 成品图缺失时的退路
const BAND_DIR := "res://assets/cards/"

## 行动花费圆牌直径（按 112px 宽的卡算）
const COST_BADGE := 18.0
## 角落数值块
const STAT_W := 30.0
const STAT_H := 22.0
## 侧面图标
const ICON := 15.0
const ICON_GAP := 2.0

## 卡面里各窗口的相对位置（由 tools/gen_card_art.py 的 MOLDS 换算：
## 卡框 1000×1404，卡面 400×600，所以 dx = x/1000、dy = y/1404）。
## 攻 (190,952)-(330,1100) / 防 (672,960)-(810,1110) / 费 (26,28)-(178,180)
const R_ATK := Rect2(0.190, 0.678, 0.140, 0.105)
const R_DEF := Rect2(0.672, 0.684, 0.138, 0.107)
const R_COST := Rect2(0.026, 0.020, 0.152, 0.108)

var unit: Unit = null
## 被选中 / 是攻击目标 —— 由 board_view 用 set() 写入
var selected: bool = false
var danger: bool = false

var _flat: StyleBoxFlat
var _art: TextureRect
var _art_ph: Control
var _art_hint: Label
var _atk: Label
var _def: Label
var _atk_box: PanelContainer
var _def_box: PanelContainer
var _cost: PanelContainer
var _cost_label: Label
var _hp_bar: ColorRect
var _hp_bg: ColorRect
var _side: VBoxContainer        # 右侧图标列
var _icons: Array = []
var _chips: Array = []
var _tips: Array = []
var _aura_row: HBoxContainer    # 元素附着色块（单独一行，比通用图标更直观）


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true

	# 卡面自己带卡框，这里只留一个很淡的描边给「选中/可攻击」用。
	_flat = StyleBoxFlat.new()
	_flat.set_corner_radius_all(2)
	_flat.set_border_width_all(1)
	_flat.bg_color = Color(0.06, 0.055, 0.05, 1.0)
	_flat.border_color = Color(0.09, 0.08, 0.07, 1.0)
	_flat.shadow_color = Color(0, 0, 0, 0.55)
	_flat.shadow_size = 5
	_flat.shadow_offset = Vector2(0, 2)
	add_theme_stylebox_override("panel", _flat)

	# ---- 成品卡面铺满（这是整块的主视觉）
	_art = TextureRect.new()
	_art.set_anchors_preset(Control.PRESET_FULL_RECT)
	_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_art)

	# ---- 没有卡面时的占位（名字首字）
	_art_ph = Control.new()
	_art_ph.set_anchors_preset(Control.PRESET_FULL_RECT)
	_art_ph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_art_ph)
	var ph_bg := ColorRect.new()
	ph_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	ph_bg.color = Color(0.16, 0.14, 0.12, 1.0)
	ph_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art_ph.add_child(ph_bg)
	_art_hint = UiTheme.label("", UiTheme.FONT_LG, UiTheme.TEXT_DIM)
	_art_hint.set_anchors_preset(Control.PRESET_FULL_RECT)
	_art_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_art_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_art_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art_ph.add_child(_art_hint)

	# ---- 底部血条
	_hp_bg = ColorRect.new()
	_hp_bg.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_hp_bg.offset_top = -2
	_hp_bg.offset_bottom = 0
	_hp_bg.color = Color(0, 0, 0, 0.62)
	_hp_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hp_bg)
	_hp_bar = ColorRect.new()
	_hp_bar.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_hp_bar.offset_top = -2
	_hp_bar.offset_bottom = 0
	_hp_bar.color = UiTheme.OK
	_hp_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hp_bar)

	# ---- 左上行动花费
	_cost = PanelContainer.new()
	_cost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_cost)
	_cost_label = UiTheme.label("1", UiTheme.FONT_SM, Color.BLACK)
	_cost_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_cost_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_cost_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cost.add_child(_cost_label)

	# ---- 左下攻击 / 右下血量（盖住卡面印的原始值）
	_atk_box = PanelContainer.new()
	_atk = _corner_stat(_atk_box, true)
	_def_box = PanelContainer.new()
	_def = _corner_stat(_def_box, false)

	# ---- 右侧图标列
	_side = VBoxContainer.new()
	_side.add_theme_constant_override("separation", int(ICON_GAP))
	_side.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_side)
	for i in range(6):
		var chip := PanelContainer.new()
		var csb := StyleBoxFlat.new()
		csb.bg_color = Color(0.03, 0.03, 0.04, 0.72)
		csb.set_corner_radius_all(3)
		csb.set_border_width_all(1)
		csb.border_color = Color(1, 1, 1, 0.16)
		csb.set_content_margin_all(1)
		chip.add_theme_stylebox_override("panel", csb)
		chip.custom_minimum_size = Vector2(ICON, ICON)
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chip.visible = false
		_side.add_child(chip)
		var t := TextureRect.new()
		t.custom_minimum_size = Vector2(ICON - 4.0, ICON - 4.0)
		t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		t.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chip.add_child(t)
		_icons.append(t)
		_chips.append(chip)

	# ---- 元素附着色块（底部居中偏上，一眼看出身上挂了什么元素）
	_aura_row = HBoxContainer.new()
	_aura_row.add_theme_constant_override("separation", 2)
	_aura_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_aura_row)


## 一个「深色圆角块 + 数字」的角落数值
func _corner_stat(box: PanelContainer, left: bool) -> Label:
	var tint := UiTheme.ERR if left else UiTheme.OK
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.03, 0.04, 0.86)
	sb.set_corner_radius_all(3)
	sb.set_border_width_all(1)
	sb.border_color = tint
	sb.content_margin_left = 2
	sb.content_margin_right = 2
	sb.content_margin_top = 0
	sb.content_margin_bottom = 0
	box.add_theme_stylebox_override("panel", sb)
	add_child(box)
	var n := UiTheme.label("0", UiTheme.FONT_MD, tint)
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	n.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	n.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(n)
	return n


## 第 4 参 skill_ready：这个单位的主动技能这回合能不能放（由 battle_screen 提供）。
func set_unit(u: Unit, marks: Array, dimmed: bool = false, skill_ready: bool = true) -> void:
	unit = u
	if u == null:
		return

	# 卡面：优先成品卡面（微缩版 = 和手牌同一张卡，只是小）
	var tex: Texture2D = null
	var full := FULL_DIR + str(u.id) + ".webp"
	if ResourceLoader.exists(full):
		var r0 := load(full)
		if r0 is Texture2D:
			tex = r0
	if tex == null:
		var band := BAND_DIR + str(u.id) + ".png"
		if ResourceLoader.exists(band):
			var r1 := load(band)
			if r1 is Texture2D:
				tex = r1
	_art.texture = tex
	_art.visible = tex != null
	_art_ph.visible = tex == null
	if tex == null:
		_art_hint.text = str(u.display_name).substr(0, 1)

	# 敌方单位压暗一点，一眼分清敌我（KARDS 也靠明度区分）
	_art.modulate = Color(0.78, 0.78, 0.80) if dimmed else Color.WHITE

	# 行动花费：黄 = 还能做任意行动（移动**或**攻击），灰 = 两个都不行。
	# 不能只看 has_moved：坦克移动后仍可攻击，那时必须是黄的。
	var can_act: bool = u.can_move() or u.can_attack()
	_cost.visible = not u.is_hq
	_cost_label.text = str(int(u.operation_cost))
	var csb := StyleBoxFlat.new()
	csb.bg_color = Color(1.0, 0.82, 0.18) if can_act else Color(0.84, 0.84, 0.82)
	csb.set_corner_radius_all(int(COST_BADGE / 2))
	csb.set_border_width_all(1)
	csb.border_color = Color(0, 0, 0, 0.62)
	csb.set_content_margin_all(0)
	_cost.add_theme_stylebox_override("panel", csb)
	_cost_label.add_theme_color_override("font_color",
		Color(0.10, 0.07, 0.0) if can_act else Color(0.36, 0.36, 0.36))

	# 攻 / 血：总部没有攻击力
	if u.is_hq:
		_atk_box.visible = false
		_def_box.visible = true
		_def.text = "%d" % u.hp
	else:
		_atk_box.visible = true
		_def_box.visible = true
		_atk.text = "%d" % u.attack
		_def.text = "%d" % u.hp
	# 掉血/被 buff 时数字变色，提醒「这不是卡面印的原始值」
	var atk_changed: bool = _base_attack(u) != u.attack
	var hp_lost: bool = u.hp < u.max_hp
	_atk.add_theme_color_override("font_color", UiTheme.WARN if atk_changed else UiTheme.ERR)
	_def.add_theme_color_override("font_color", UiTheme.WARN if hp_lost else UiTheme.OK)

	# 血条
	var ratio := 1.0
	if u.max_hp > 0:
		ratio = clampf(float(u.hp) / float(u.max_hp), 0.0, 1.0)
	_hp_bar.anchor_right = ratio
	_hp_bar.color = UiTheme.OK if ratio > 0.5 else (UiTheme.WARN if ratio > 0.25 else UiTheme.ERR)

	_draw_aura_row(u)
	_draw_side_icons(u, skill_ready)
	_apply_frame(u)
	_layout_overlays()


## 卡面印的攻击力（用来判断有没有被 buff）。读不到就返回当前值（视为没变）。
func _base_attack(u: Unit) -> int:
	if u == null:
		return 0
	if u.base_attack > 0:
		return u.base_attack
	return u.attack


## 边框三态：可攻击目标 = 红；选中 = 金；其余 = 极淡（卡面自己有框）
func _apply_frame(u: Unit) -> void:
	if u == null:
		return
	if danger:
		_flat.border_color = UiTheme.ERR
		_flat.set_border_width_all(3)
	elif selected:
		_flat.border_color = UiTheme.ACCENT
		_flat.set_border_width_all(3)
	else:
		_flat.border_color = Color(0.07, 0.06, 0.05, 1.0)
		_flat.set_border_width_all(1)


## 元素附着：底部一排元素色小方块（每槽一个），比通用「附着」图标直观得多。
func _draw_aura_row(u: Unit) -> void:
	for c in _aura_row.get_children():
		c.queue_free()
	if u.auras.is_empty():
		_aura_row.visible = false
		return
	_aura_row.visible = true
	for a in u.auras:
		var el := str(a.get("element", ""))
		var dot := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = UiTheme.element_color(el)
		sb.set_corner_radius_all(2)
		sb.set_border_width_all(1)
		sb.border_color = Color(0, 0, 0, 0.65)
		dot.add_theme_stylebox_override("panel", sb)
		dot.custom_minimum_size = Vector2(7, 7)
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		dot.tooltip_text = "%s %.1f" % [Element.display_name(el), float(a.get("amount", 0.0))]
		_aura_row.add_child(dot)


## 右侧图标列：词条（亮/暗看是否生效）+ 护盾 + buff + 主动技能。
func _draw_side_icons(u: Unit, skill_ready: bool = true) -> void:
	_tips.clear()
	var entries: Array = []

	for k in u.keywords:
		var kid := str(k)
		var t := IconLib.keyword_icon(kid)
		if t == null:
			continue
		var on := IconLib.is_active(u, kid)
		var nm := CardLib.keyword_name(kid)
		var ds := CardLib.keyword_desc(kid.split(":")[0])
		entries.append([t, on, (nm if ds == "" else (nm + "：" + ds))])

	if u.shield > 0:
		entries.append([IconLib.status_icon("shield"), true,
			UiText.tf("tile_shield", [u.shield])])

	for b in u.buffs:
		var bid := str(b.kind)
		var t3 := IconLib.status_icon(bid)
		if t3 == null:
			continue
		entries.append([t3, true, bid])

	# 主动技能：亮 = 这回合还能放，暗 = 已放过 / 指挥点不够。
	# 没有技能按钮了，这个图标就是右键拖拽的唯一可见入口。
	if not u.is_hq and not u.abilities.is_empty():
		entries.append([IconLib.status_icon("skill"), skill_ready,
			UiText.t("tile_skill_ready") if skill_ready else UiText.t("tile_skill_used")])

	var n: int = mini(entries.size(), _icons.size())
	for i in range(_icons.size()):
		var node: TextureRect = _icons[i]
		var chip: PanelContainer = _chips[i]
		if i >= n:
			node.visible = false
			chip.visible = false
			continue
		chip.visible = true
		var e: Array = entries[i]
		node.texture = e[0]
		node.visible = true
		node.modulate = Color(1, 1, 1, 1) if bool(e[1]) else Color(0.55, 0.55, 0.55, 0.5)
		_tips.append(str(e[2]))

	tooltip_text = "" if _tips.is_empty() else "\n".join(_tips)


## 卡面在当前格子里的**实际绘制矩形**（STRETCH_KEEP_ASPECT_COVERED 下，
## 图会被放大到刚好铺满、超出部分被裁掉）。覆盖层必须按这个矩形换算，
## 直接用格子尺寸会算偏 —— 卡面是 400×600（0.667），格子是 112×152（0.737），
## 两者比例不同，卡面实际被横向铺满、纵向裁掉一小截。
func _art_rect() -> Rect2:
	var w: float = size.x
	var h: float = size.y
	if w <= 1.0 or h <= 1.0:
		return Rect2()
	var tw: float = float(CardView.CARD_W) * 2.0   # 400
	var th: float = float(CardView.CARD_H) * 2.0   # 600
	var sc: float = maxf(w / tw, h / th)
	var dw: float = tw * sc
	var dh: float = th * sc
	return Rect2((w - dw) * 0.5, (h - dh) * 0.5, dw, dh)


## 按卡面里各窗口的相对位置摆覆盖层（尺寸一帧后才准，所以要能重复调）。
func _layout_overlays() -> void:
	var w: float = size.x
	var h: float = size.y
	if w <= 1.0 or h <= 1.0:
		return
	var ar := _art_rect()

	# 行动花费：压在卡面印着部署花费的那块上方一点（部署花费留原样，不盖）
	var cw: float = R_COST.size.x * w
	_cost.custom_minimum_size = Vector2(minf(COST_BADGE, cw), minf(COST_BADGE, cw))
	_cost.size = _cost.custom_minimum_size
	_cost.position = Vector2(w - COST_BADGE - 3.0, 3.0)

	# 攻 / 血：正好压在卡面印数字的位置上（盖住原始值）
	_atk_box.custom_minimum_size = Vector2(STAT_W, STAT_H)
	_atk_box.size = Vector2(STAT_W, STAT_H)
	_atk_box.position = Vector2(
		ar.position.x + R_ATK.position.x * ar.size.x,
		ar.position.y + R_ATK.position.y * ar.size.y)

	_def_box.custom_minimum_size = Vector2(STAT_W, STAT_H)
	_def_box.size = Vector2(STAT_W, STAT_H)
	_def_box.position = Vector2(
		ar.position.x + (R_DEF.position.x + R_DEF.size.x) * ar.size.x - STAT_W,
		ar.position.y + R_DEF.position.y * ar.size.y)

	# 右侧图标列贴着右边缘、从花费牌下面开始
	_side.position = Vector2(maxf(0.0, w - ICON - 2.0), COST_BADGE + 5.0)

	# 元素色块贴着底部左侧（避开左下攻击块）
	_aura_row.position = Vector2(STAT_W + 6.0, h - 11.0)


func _process(_delta: float) -> void:
	if size.x > 1.0 and size.y > 1.0:
		_layout_overlays()


## 自检用：四角数值 + 图标数
func stats_text() -> String:
	return UiText.tf("tile_stats_debug",
		[_atk.text, _def.text, _cost_label.text, str(_tips.size())])
