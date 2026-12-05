extends Control
## 一个单位的显示块（棋盘格子里的那张「小卡」）—— 按 KARDS 战场单位版式重画。
##
## KARDS 的战场单位长这样（这里只抄信息布局，不抄素材）：
##   - 整块被单位原画铺满，一眼认出是谁
##   - 左上角行动花费（黄色 = 这回合还能动，灰白 = 已经动过）
##   - 左下角攻击力、右下角防御力/当前血量（KARDS 就是攻左下、防右下）
##   - **不显示任何效果文字**（KARDS 战场上从不写规则，规则要点开来才看）
##   - 词条 / buff / 附着 全部缩成侧面一列小图标，
##     激活时亮、未激活时暗（KARDS 的「奋战」就是侧面一个小闪电）
##
## 所以本文件里：没有名字带、没有词条文字带、没有规则文字。
## 名字与完整规则由 battle_screen 的悬停浮层 / 右键详情负责。
##
## 只做显示：不接受点击（点击由 board_view 统一处理），
## 不认识 Battle / Board，只吃 Unit 和一小撮标记字符串。

const ART_DIR := "res://assets/cards/"

## 行动花费圆牌直径
const COST_BADGE := 19.0
## 角落数值块尺寸
const STAT_W := 34.0
const STAT_H := 26.0
## 侧面图标（词条 + 状态）边长与间距
const ICON := 17.0
const ICON_GAP := 2.0

var unit: Unit = null
## 被选中（白/金边框）——由 board_view 用 set() 写入
var selected: bool = false
## 是当前可攻击的目标（红边框）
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
var _side: VBoxContainer        # 侧面图标列（词条 + 状态）
var _icons: Array = []          # 复用的 TextureRect
var _chips: Array = []          # 与 _icons 一一对应的底衬 PanelContainer
var _tips: Array = []           # 与 _icons 一一对应的说明文字


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true

	# KARDS 的战场单位是「压在桌上的铁片」：硬边框 + 外投影，
	# 否则亮色原画直接糊在木纹上，看不出这是张牌。
	_flat = StyleBoxFlat.new()
	_flat.set_corner_radius_all(3)
	_flat.set_border_width_all(2)
	_flat.bg_color = UiTheme.PANEL
	_flat.border_color = Color(0.09, 0.08, 0.07, 1.0)
	_flat.shadow_color = Color(0, 0, 0, 0.62)
	_flat.shadow_size = 7
	_flat.shadow_offset = Vector2(0, 3)
	add_theme_stylebox_override("panel", _flat)

	# ---- 卡面图铺满整块（KARDS 战场单位就是一张原画）
	_art = TextureRect.new()
	_art.set_anchors_preset(Control.PRESET_FULL_RECT)
	_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_art.texture = null
	_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_art)

	# ---- 没有卡图时的占位（名字首字）
	_art_ph = Control.new()
	_art_ph.set_anchors_preset(Control.PRESET_FULL_RECT)
	_art_ph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_art_ph)
	var ph_bg := ColorRect.new()
	ph_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	ph_bg.color = Color(0, 0, 0, 0.30)
	ph_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art_ph.add_child(ph_bg)
	_art_hint = UiTheme.label("", UiTheme.FONT_LG, UiTheme.TEXT_DIM)
	_art_hint.set_anchors_preset(Control.PRESET_FULL_RECT)
	_art_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_art_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_art_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art_ph.add_child(_art_hint)

	# ---- 血条（贴着底部，掉血一眼看得出来）
	_hp_bg = ColorRect.new()
	_hp_bg.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_hp_bg.offset_top = -3
	_hp_bg.offset_bottom = 0
	_hp_bg.color = Color(0, 0, 0, 0.60)
	_hp_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hp_bg)
	_hp_bar = ColorRect.new()
	_hp_bar.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_hp_bar.offset_top = -3
	_hp_bar.offset_bottom = 0
	_hp_bar.color = UiTheme.OK
	_hp_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hp_bar)

	# ---- 底部压暗带：让攻/防数字在亮色原画上也读得出来
	var foot_shade := ColorRect.new()
	foot_shade.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	foot_shade.offset_top = -(STAT_H + 7.0)
	foot_shade.offset_bottom = -3
	foot_shade.color = Color(0.02, 0.02, 0.03, 0.42)
	foot_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(foot_shade)

	# ---- 左上角行动花费（KARDS 的行动点数小圆牌）
	_cost = PanelContainer.new()
	_cost.position = Vector2(3, 3)
	_cost.custom_minimum_size = Vector2(COST_BADGE, COST_BADGE)
	_cost.size = Vector2(COST_BADGE, COST_BADGE)
	_cost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_cost)
	_cost_label = UiTheme.label("1", UiTheme.FONT_SM, Color.BLACK)
	_cost_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_cost_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_cost_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cost.add_child(_cost_label)

	# ---- 左下角攻击力 / 右下角防御力
	_atk_box = PanelContainer.new()
	_atk = _corner_stat(_atk_box, true)
	_def_box = PanelContainer.new()
	_def = _corner_stat(_def_box, false)

	# ---- 侧面图标列（贴在右边缘，从上往下排）
	_side = VBoxContainer.new()
	_side.add_theme_constant_override("separation", int(ICON_GAP))
	_side.position = Vector2(0, COST_BADGE + 4.0)
	_side.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_side)

	# 图标节点预先建好复用，避免每帧 new。
	# 每个图标套一层深色圆角底：白色线稿压在亮色原画上会看不清，
	# KARDS 的小图标也是带底衬的（不然烟幕那种浅色卡面根本认不出来）。
	for i in range(8):
		var chip := PanelContainer.new()
		var csb := StyleBoxFlat.new()
		csb.bg_color = Color(0.03, 0.03, 0.04, 0.72)
		csb.set_corner_radius_all(3)
		csb.set_border_width_all(1)
		csb.border_color = Color(1, 1, 1, 0.14)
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


## 画一个「深色圆角块 + 数字」的角落数值（攻/防共用）
func _corner_stat(box: PanelContainer, left: bool) -> Label:
	var tint := UiTheme.ERR if left else UiTheme.OK
	box.custom_minimum_size = Vector2(STAT_W, STAT_H)
	box.size = Vector2(STAT_W, STAT_H)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.03, 0.04, 0.80)
	sb.set_corner_radius_all(4)
	sb.set_border_width_all(1)
	sb.border_color = tint
	sb.content_margin_left = 2
	sb.content_margin_right = 2
	sb.content_margin_top = 0
	sb.content_margin_bottom = 0
	box.add_theme_stylebox_override("panel", sb)
	add_child(box)
	if left:
		box.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
		box.offset_left = 3
		# 下沿留 7px：格子有 2px 边框 + 底部血条 3px + clip_contents，
		# 贴太低会把数字下半截切掉（截图里「3/5」只剩上半就是这个原因）。
		box.offset_top = -STAT_H - 7
		box.offset_bottom = -7
	else:
		box.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		box.offset_right = -3
		box.offset_left = -STAT_W - 3
		# 下沿留 7px：格子有 2px 边框 + 底部血条 3px + clip_contents，
		# 贴太低会把数字下半截切掉（截图里「3/5」只剩上半就是这个原因）。
		box.offset_top = -STAT_H - 7
		box.offset_bottom = -7

	var n := UiTheme.label("0", UiTheme.FONT_MD, tint)
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	n.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	n.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(n)
	return n


## 第 4 参 skill_ready：这个单位的主动技能这回合能不能放。
## 由 board_view 从 battle_screen 传进来 —— 单位自己不知道「本回合放没放过」，也不该知道。
func set_unit(u: Unit, marks: Array, dimmed: bool = false, skill_ready: bool = true) -> void:
	unit = u
	if u == null:
		return
	var tint := UiTheme.element_color(str(u.element))
	_flat.bg_color = UiTheme.PANEL.lerp(tint, 0.20)
	if dimmed:
		_flat.bg_color = _flat.bg_color.darkened(0.35)
	_flat.border_color = UiTheme.ACCENT if u.is_hq else tint

	# 卡面：用 assets/cards 里的**横条立绘**（上半身特写），不用成品卡面。
	# 成品卡面下半截是规则文字，缩到 150x110 就是一团糊 ——
	# KARDS 的战场单位也只看图，规则要点开才看，所以这里的取图和手牌是刻意不同的。
	# 没有横条时退回成品卡面（有总比没有强，但会被裁掉下半部）。
	var tex: Texture2D = null
	var path := ART_DIR + str(u.id) + ".png"
	if ResourceLoader.exists(path):
		var res := load(path)
		if res is Texture2D:
			tex = res
	if tex == null:
		var full := "res://assets/cards_full/" + str(u.id) + ".webp"
		if ResourceLoader.exists(full):
			var r0 := load(full)
			if r0 is Texture2D:
				tex = r0
	_art.texture = tex
	_art.visible = tex != null
	_art_ph.visible = tex == null
	if tex == null:
		_art_hint.text = str(u.display_name).substr(0, 1)

	# 行动花费：KARDS 的黄/灰判据是「还能不能做**任意**一个行动」。
	# 不能只判第一个动作 —— 坦克能「移动 + 攻击」两次，
	# 只按 has_moved 判就会在它还能攻击时错误地显示成灰。
	var can_act: bool = u.can_move() or u.can_attack()
	_cost.visible = not u.is_hq
	var op := int(u.operation_cost)
	_cost_label.text = str(op)
	var csb := StyleBoxFlat.new()
	csb.bg_color = Color(1.0, 0.82, 0.18) if can_act else Color(0.86, 0.86, 0.86)
	csb.set_corner_radius_all(int(COST_BADGE / 2))
	csb.set_border_width_all(1)
	csb.border_color = Color(0, 0, 0, 0.60)
	csb.content_margin_left = 0
	csb.content_margin_right = 0
	csb.content_margin_top = 0
	csb.content_margin_bottom = 0
	_cost.add_theme_stylebox_override("panel", csb)
	_cost_label.add_theme_color_override("font_color",
		Color(0.10, 0.07, 0.0) if can_act else Color(0.34, 0.34, 0.34))

	# 攻/防。总部没有攻击力，只显示血量（攻击力角标整块隐藏，别留空框）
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

	_draw_side_icons(u, skill_ready)
	_apply_frame(u)
	# tile 是 PRESET_FULL_RECT 挂在格子上，尺寸由父格子决定；
	# 这里延后一帧再摆，_init 阶段 size 还是 0 会摆到 x=负数。
	_place_side()


## 边框三态：可攻击目标 = 红；选中 = 金；其余 = 元素色。
func _apply_frame(u: Unit) -> void:
	if u == null:
		return
	var tint := UiTheme.element_color(str(u.element))
	if danger:
		_flat.border_color = UiTheme.ERR
		_flat.set_border_width_all(3)
	elif selected:
		_flat.border_color = UiTheme.ACCENT
		_flat.set_border_width_all(3)
	else:
		_flat.border_color = UiTheme.ACCENT if u.is_hq else tint
		_flat.set_border_width_all(2)
	if selected or danger:
		_flat.bg_color = _flat.bg_color.lerp(UiTheme.ACCENT, 0.10 if selected else 0.0)


## 侧面图标列：词条（亮/暗看是否生效）+ 状态（护盾/附着/buff）。
## 这是 KARDS 的做法 —— 战场上不写文字，想知道细节就把鼠标停上去。
func _draw_side_icons(u: Unit, skill_ready: bool = true) -> void:
	_tips.clear()
	var entries: Array = []      # [[texture, active, tooltip], ...]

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

	for a in u.auras:
		var el := str(a.get("element", ""))
		var t2 := IconLib.status_icon("attach")
		if t2 == null:
			continue
		entries.append([t2, true, Element.display_name(el)])

	for b in u.buffs:
		var bid := str(b.kind)
		var t3 := IconLib.status_icon(bid)
		if t3 == null:
			continue
		entries.append([t3, true, bid])

	# 单位主动技能：亮 = 这回合还能放，暗 = 已经放过 / 指挥点不够。
	# 这是右键拖拽的可见入口 —— 不再有技能按钮，全靠这个图标告诉玩家「能放技能」。
	if not u.is_hq and not u.abilities.is_empty():
		# 亮 = 这回合还能放；暗 = 已经放过或指挥点不够。
		# 没有技能按钮了，这个图标就是右键拖拽的唯一可见入口。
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
		# 亮 = 生效中；暗 = 暂时用不上（KARDS 的未激活态）
		node.modulate = Color(1, 1, 1, 1) if bool(e[1]) else Color(0.55, 0.55, 0.55, 0.55)
		_tips.append(str(e[2]))

	# 悬停提示：图标不够放时也要能看到全部说明
	if _tips.is_empty():
		tooltip_text = ""
	else:
		tooltip_text = "\n".join(_tips)


## 把侧面图标列贴到右边缘（尺寸一帧后才准，所以延后一次）
func _place_side() -> void:
	_side.position = Vector2(maxf(0.0, size.x - ICON - 3.0), COST_BADGE + 5.0)


func _process(_delta: float) -> void:
	if _side != null and size.x > 0.0:
		var want := Vector2(maxf(0.0, size.x - ICON - 3.0), COST_BADGE + 5.0)
		if _side.position.distance_to(want) > 0.5:
			_side.position = want


## 自检用：把当前显示的四角数值与图标数拼成一行
func stats_text() -> String:
	return UiText.tf("tile_stats_debug",
		[_atk.text, _def.text, _cost_label.text, str(_tips.size())])
