extends Control
## 一个单位的显示块（KARDS **战场上的那张小卡**）。
##
## 【为什么和手牌的 card_view 是两套版式】
## KARDS 的手牌卡和场上单位长得**不一样**：
##   · 手牌卡：费用徽标 + 名字横条 + 卡图 + 兵种 + 攻/防 + 一整块效果文字（要读）
##   · 场上单位：**只有卡图 + 底部一行「攻击 / 兵种 / 防御」三个方块**，
##     没有名字条、没有费用徽标、没有文字区（扫一眼阵型即可）
##
## 之前这里直接把 400×600 的手牌卡缩到 112×152 贴上去，结果名字和效果文字糊成
## 一团、攻/防数字还被格子裁掉一半 —— 用户原话：「场上卡面不要偷懒用手牌展示
## 卡面的微缩版」。所以现在用 `assets/mini/<id>.webp`（224×304，由
## `tools/gen_mini_art.py` 专门排的战场版式），比例和格子完全一致（0.737），
## 贴上去不裁不缩放变形。
##
## 动态数值仍然由这里覆盖（卡面印的是**原始**攻/防，实际值会变）：
##   · 左上行动花费圆牌（黄 = 这回合还能动 / 灰 = 动过了）
##   · 底部攻 / 防（盖在卡面印数字的位置上）
##   · 底部血条、元素附着色块、右侧状态图标列
##
## 只做显示：不接受点击（点击由 board_view 统一处理），
## 不认识 Battle / Board，只吃 Unit 和一小撮标记字符串。

## 战场版式的成品图（224×304，比例与格子一致）
const MINI_DIR := "res://assets/mini/"
## 老的单张立绘（战场版缺失时的退路，会是方图，尽量别走到）
const BAND_DIR := "res://assets/cards/"

## 行动花费圆牌直径
const COST_BADGE := 20.0
## 角落数值块的尺寸
const STAT_W := 34.0
const STAT_H := 26.0
## 侧面图标
## 元素附着图标尺寸与间距（原神图标，卡面下沿居中排布）
const AURA_ICON := 18.0
const AURA_GAP := 3.0

const ICON := 15.0
const ICON_GAP := 2.0

# ---- 战场版式里各块的位置（归一化到格子尺寸）
# 生成器 gen_mini_art.py 的算法：W=224 H=304 ART_H=208 pad=6 gap=5 side_w=56
#   攻块 x 6..62   y 216..296
#   兵种块 x 67..157
#   防块 x 162..218
# 换成比例就是下面这几个常量（改生成器的话这里要跟着改）。
const R_ATK := Rect2(6.0 / 224.0, 216.0 / 304.0, 56.0 / 224.0, 80.0 / 304.0)
const R_DEF := Rect2(162.0 / 224.0, 216.0 / 304.0, 56.0 / 224.0, 80.0 / 304.0)

# 总部是**两格**版式（国家徽记 104 宽 / 防御 103 宽），和单位的三格不同。
# 数值必须与 gen_mini_art.py 的 HQ_R_EMBLEM / HQ_R_DEF 一致，
# 否则覆盖框会和卡面印的块错位（防御力看起来像写了两遍）。
const R_HQ_EMBLEM := Rect2(6.0 / 224.0, 216.0 / 304.0, 104.0 / 224.0, 80.0 / 304.0)
const R_HQ_DEF := Rect2(115.0 / 224.0, 216.0 / 304.0, 103.0 / 224.0, 80.0 / 304.0)
## 卡图区（0..ART_H），覆盖层只应该摆在这一块里
const R_ART := Rect2(0.0, 0.0, 1.0, 208.0 / 304.0)

var unit: Unit = null
## 被选中 / 是攻击目标 —— 由 board_view 用 set() 写入
var selected: bool = false
var danger: bool = false
## 实际攻击力（含 buff / 光环 / 常态特效 / 国家加成）。
## 由 board_view 在刷新时用 battle.stat_of(u,"attack") 算好写进来；
## 0 表示「没给」，此时回落到 u.attack（原生值）。
var display_attack: int = 0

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
var _aura_row: HBoxContainer    # 元素附着色块
var _mark_moved: Label          # 「已移动」角标
var _mark_attacked: Label       # 「已攻击」角标


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true

	_flat = StyleBoxFlat.new()
	_flat.set_corner_radius_all(3)
	_flat.set_border_width_all(1)
	_flat.bg_color = Color(0.06, 0.055, 0.05, 1.0)
	_flat.border_color = Color(0.09, 0.08, 0.07, 1.0)
	_flat.shadow_color = Color(0, 0, 0, 0.6)
	_flat.shadow_size = 6
	_flat.shadow_offset = Vector2(0, 3)
	add_theme_stylebox_override("panel", _flat)

	# ---- 战场版式卡面铺满（整块的主视觉，比例和格子一致所以不会裁）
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

	# ---- 底部血条（压在卡面最下沿）
	_hp_bg = ColorRect.new()
	_hp_bg.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_hp_bg.offset_top = -3
	_hp_bg.offset_bottom = 0
	_hp_bg.color = Color(0, 0, 0, 0.68)
	_hp_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hp_bg)
	_hp_bar = ColorRect.new()
	_hp_bar.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_hp_bar.offset_top = -3
	_hp_bar.offset_bottom = 0
	_hp_bar.color = UiTheme.OK
	_hp_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hp_bar)

	# ---- 左上行动花费（叠在卡图右上角）
	_cost = PanelContainer.new()
	_cost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_cost)
	_cost_label = UiTheme.label("1", UiTheme.FONT_SM, Color.BLACK)
	_cost_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_cost_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_cost_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cost.add_child(_cost_label)

	# ---- 底部攻 / 防（盖住卡面印的原始值）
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
		csb.bg_color = Color(0.03, 0.03, 0.04, 0.74)
		csb.set_corner_radius_all(3)
		csb.set_border_width_all(1)
		csb.border_color = Color(1, 1, 1, 0.18)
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

	# ---- 元素附着色块
	_aura_row = HBoxContainer.new()
	_aura_row.add_theme_constant_override("separation", int(AURA_GAP))
	_aura_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_aura_row)

	# ---- 行动标记（已移动 / 已攻击），卡图区内左下角两个小方块
	_mark_moved = _mark_badge(UiText.t("mark_moved_short"), Color(0.42, 0.56, 0.82))
	_mark_attacked = _mark_badge(UiText.t("mark_attacked_short"), Color(0.86, 0.36, 0.30))


## 行动标记小方块
func _mark_badge(text: String, tint: Color) -> Label:
	var l := UiTheme.label(text, UiTheme.FONT_SM, Color(1, 1, 1, 0.92))
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(tint.r * 0.55, tint.g * 0.55, tint.b * 0.55, 0.92)
	sb.set_corner_radius_all(3)
	sb.set_border_width_all(1)
	sb.border_color = Color(tint.r, tint.g, tint.b, 0.9)
	sb.content_margin_left = 3
	sb.content_margin_right = 3
	sb.content_margin_top = 0
	sb.content_margin_bottom = 0
	l.add_theme_stylebox_override("normal", sb)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.visible = false
	add_child(l)
	return l


## 一个「深色圆角块 + 数字」的角落数值
func _corner_stat(box: PanelContainer, left: bool) -> Label:
	var tint := UiTheme.ERR if left else UiTheme.OK
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	# 【必须不透明】卡面（gen_mini_art）已经把原始攻/防印在图上了，
	# 这层是盖在它上面的动态值。用 0.88 半透明时底层数字会透出来，
	# 看起来就是「同一个数字写了两遍还错位」（用户截图里的重影）。
	sb.bg_color = Color(0.03, 0.03, 0.04, 1.0)
	sb.set_corner_radius_all(4)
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

	# 卡面：战场版式（没有就用立绘横条占位）
	var tex: Texture2D = null
	var mini := MINI_DIR + str(u.id) + ".webp"
	if ResourceLoader.exists(mini):
		var r0 := load(mini)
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

	# 敌方单位压暗一点，一眼分清敌我
	_art.modulate = Color(0.76, 0.76, 0.79) if dimmed else Color.WHITE

	# 行动花费：黄 = 还能做任意行动（移动**或**攻击），灰 = 两个都不行。
	var can_act: bool = u.can_move() or u.can_attack()
	_cost.visible = not u.is_hq
	_cost_label.text = str(int(u.operation_cost))
	var csb := StyleBoxFlat.new()
	csb.bg_color = Color(1.0, 0.82, 0.18) if can_act else Color(0.82, 0.82, 0.80)
	csb.set_corner_radius_all(int(COST_BADGE / 2))
	csb.set_border_width_all(1)
	csb.border_color = Color(0, 0, 0, 0.66)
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
		# 【显示实际攻击力】u.attack 是「卡面原生值」，真正结算走 battle.stat_of()
		# （buff / 光环 / 常态特效 / 国家加成都在那里累加）。之前这里显示原生值，
		# 于是「场上写着 3 攻、打出去是 5 点」—— 用户报的数值不符。
		# display_attack 由 battle 在刷新时写入（0 表示未知，回退原生值）。
		var shown_atk: int = u.attack if display_attack <= 0 else display_attack
		_atk.text = "%d" % shown_atk
		_def.text = "%d" % u.hp
	# 掉血/被 buff 时数字变色，提醒「这不是卡面印的原始值」
	var shown: int = u.attack if display_attack <= 0 else display_attack
	var atk_changed: bool = _base_attack(u) != shown
	var hp_lost: bool = u.hp < u.max_hp
	_atk.add_theme_color_override("font_color", UiTheme.WARN if atk_changed else UiTheme.ERR)
	_def.add_theme_color_override("font_color", UiTheme.WARN if hp_lost else UiTheme.OK)

	# 血条
	var ratio := 1.0
	if u.max_hp > 0:
		ratio = clampf(float(u.hp) / float(u.max_hp), 0.0, 1.0)
	_hp_bar.anchor_right = ratio
	_hp_bar.color = UiTheme.OK if ratio > 0.5 else (UiTheme.WARN if ratio > 0.25 else UiTheme.ERR)

	# 行动标记
	_mark_moved.visible = marks.has("moved")
	_mark_attacked.visible = marks.has("attacked")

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


## 边框三态：可攻击目标 = 红；选中 = 金；其余 = 极淡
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


## 元素附着：卡面**下方居中**排一排原神元素图标（每槽一个）。
##
## 用户原话：「元素附着要有对应元素的图标……放置在卡牌下方中间位置」。
## 之前是 7x7 的纯色小方块，贴在卡图区左下角 —— 既看不出是哪个元素，
## 位置又和左下角的「已移动/已攻击」角标挤在一起。
## 现在改成 18px 的原神风格图标（assets/ui/elem/，见 tools/gen_element_icons.py），
## 横向居中、贴在卡图区的下沿。图标带描边阴影，浅色卡面上也看得清。
func _draw_aura_row(u: Unit) -> void:
	for c in _aura_row.get_children():
		c.queue_free()
	if u.auras.is_empty():
		_aura_row.visible = false
		return
	var shown := 0
	for a in u.auras:
		var el := str(a.get("element", ""))
		if el == "" or el == "none":
			continue
		var tex := IconLib.element_icon(el)
		var node: Control
		if tex != null:
			var tr := TextureRect.new()
			tr.texture = tex
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			tr.custom_minimum_size = Vector2(AURA_ICON, AURA_ICON)
			tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
			node = tr
		else:
			# 图标缺失时的保底：还是色块，但做成圆点（不至于变成方角方块）
			var dot := Panel.new()
			var sb := StyleBoxFlat.new()
			sb.bg_color = UiTheme.element_color(el)
			sb.set_corner_radius_all(int(AURA_ICON * 0.5))
			sb.set_border_width_all(1)
			sb.border_color = Color(0, 0, 0, 0.65)
			dot.add_theme_stylebox_override("panel", sb)
			dot.custom_minimum_size = Vector2(AURA_ICON, AURA_ICON)
			dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
			node = dot
		# 附着量 > 1 表示强附着：多画一圈亮边，和普通附着区分开
		if float(a.get("amount", 0.0)) > 1.0:
			node.modulate = Color(1.22, 1.22, 1.22, 1.0)
		node.tooltip_text = "%s %.1f" % [Element.display_name(el), float(a.get("amount", 0.0))]
		_aura_row.add_child(node)
		shown += 1
	_aura_row.visible = shown > 0
	# 居中：HBoxContainer 的宽度由子节点决定，手动摆到中间
	if shown > 0:
		var w := float(shown) * AURA_ICON + float(maxi(0, shown - 1)) * AURA_GAP
		_aura_row.position = Vector2((size.x - w) * 0.5, R_ART.size.y * size.y - AURA_ICON - 3.0)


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

	tooltip_text = "" if _tips.is_empty() else "\\n".join(_tips)


## 按战场版式的比例摆覆盖层（尺寸一帧后才准，所以要能重复调）。
##
## 战场版式和格子同比例（224:304 = 112:152），所以**不存在拉伸**，
## 直接按归一化坐标乘格子尺寸即可，不需要像上一版那样先算卡面的实际绘制矩形。
func _layout_overlays() -> void:
	var w: float = size.x
	var h: float = size.y
	if w <= 1.0 or h <= 1.0:
		return

	# 行动花费：卡图区右上角
	_cost.custom_minimum_size = Vector2(COST_BADGE, COST_BADGE)
	_cost.size = Vector2(COST_BADGE, COST_BADGE)
	_cost.position = Vector2(w - COST_BADGE - 3.0, 3.0)

	# 攻 / 防：**必须严丝合缝盖住卡面印的那两个数字块**。
	# 之前这里用的是固定 STAT_W×STAT_H(34×26)，而卡面印的块按 224×304 是
	# 56×80 —— 换算到 112 宽的格子上只有 28×40。两个尺寸不一致，
	# 覆盖框比印的块窄一圈，卡面原来的「20」从边上露出来，
	# 看起来就是防御力写了两遍（用户截图里那个重影）。
	# 所以这里一律用 R_ATK / R_DEF 的**宽高**，不再用固定常量。
	_atk_box.custom_minimum_size = Vector2(R_ATK.size.x * w, R_ATK.size.y * h)
	_atk_box.size = _atk_box.custom_minimum_size
	_atk_box.position = Vector2(R_ATK.position.x * w, R_ATK.position.y * h)

	# 总部是两格版式：左块是国家徽记（卡面已画好，不再叠东西），
	# 右块才是防御力，而且比单位那块宽一倍。
	var is_hq: bool = unit != null and unit.is_hq
	if is_hq:
		_def_box.custom_minimum_size = Vector2(R_HQ_DEF.size.x * w, R_HQ_DEF.size.y * h)
		_def_box.size = _def_box.custom_minimum_size
		_def_box.position = Vector2(R_HQ_DEF.position.x * w, R_HQ_DEF.position.y * h)
	else:
		_def_box.custom_minimum_size = Vector2(R_DEF.size.x * w, R_DEF.size.y * h)
		_def_box.size = _def_box.custom_minimum_size
		_def_box.position = Vector2(R_DEF.position.x * w, R_DEF.position.y * h)

	# 数字字号跟着块高走：卡面印的是 0.72×块高 的大字，
	# 覆盖层如果还用固定的 FONT_MD(15)，会和底下的印字一大一小对不上。
	var fsz: int = int(clampf(_def_box.size.y * 0.62, 11.0, 64.0))
	_atk.add_theme_font_size_override("font_size", fsz)
	_def.add_theme_font_size_override("font_size", fsz)

	# 右侧图标列贴着卡图区右边缘
	_side.position = Vector2(maxf(0.0, w - ICON - 3.0), COST_BADGE + 6.0)

	# 元素附着图标的位置由 _draw_aura_row 自己算（要横向居中），这里不再钉死。

	# 行动标记：卡图区左下角，纵向并排
	var my: float = R_ART.size.y * h - 20.0
	_mark_moved.position = Vector2(5.0, my - 17.0)
	_mark_attacked.position = Vector2(5.0, my)


func _process(_delta: float) -> void:
	if size.x > 1.0 and size.y > 1.0:
		_layout_overlays()


## 自检用：四角数值 + 图标数
func stats_text() -> String:
	return UiText.tf("tile_stats_debug",
		[_atk.text, _def.text, _cost_label.text, str(_tips.size())])
