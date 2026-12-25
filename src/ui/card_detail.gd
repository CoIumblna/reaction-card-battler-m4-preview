extends Control
## 卡牌详情浮层：卡图 + 名字 + 费用 + 数值 + 描述 + 「查看原卡」链接。
##
## 规格：docs/implementation-tasks.md §37.5（详情）/ 本轮新增「原卡跳转」
##
## 【为什么 info 从 CardInfo 取而不是直接读 cards.json】
## src/ui 不许出现中文卡名，也不该知道 cards.json 的字段拼写；
## CardInfo 是这一层的唯一入口，将来换数据源只改它一个文件。
##
## 【链接怎么开】
## cards.json 里每张七圣召唤来源的卡都有 "url"（wiki 卡牌页）。
## 有 url 就亮「查看原卡」，没有就隐藏 —— 自创/基础卡没有原卡可跳。

signal close_requested()

const PANEL_W := 780.0
## 左侧卡面框：400x600 等比缩到 300x450（2:3）
const CARD_W_PX := Vector2(300, 450)
## 固定高度：卡片说明最多 3~4 行，再长就在右列里滚动，不撑高整块浮层。
const PANEL_H := 500.0

var _info = null            # CardInfo 实例
var _card_id: String = ""

var _panel: PanelContainer
var _art: TextureRect
var _name: Label
var _cost: Label
var _stats: Label
var _desc: Label
var _rarity: Label         # 稀有度 + 同名上限
var _rules: Label          # 词条 + 技能名（中文）
var _gained: Label         # 已获得特效（buffs / 元素附着 / 护盾），只有点了场上单位才有
var _story: Label          # 背景故事（侧栏展示）
var _src: Label
var _link_btn: Button


func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	_info = load("res://src/ui/card_info.gd").new()
	_build()


func _build() -> void:
	# 根节点铺满屏幕：以前的 detail 自己是 0×0（只有子节点 dim 设了 FULL_RECT），
	# 结果遮罩画不出来、点面板外面也收不到点击（ops-audit F3）。
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0, 0, 0, 0.45)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	dim.gui_input.connect(_on_dim_input)

	_panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = UiTheme.PANEL
	sb.set_corner_radius_all(12)
	sb.set_border_width_all(2)
	sb.border_color = UiTheme.ACCENT
	sb.set_content_margin_all(14)
	_panel.add_theme_stylebox_override("panel", sb)
	_panel.custom_minimum_size = Vector2(PANEL_W, PANEL_H)
	_panel.size = Vector2(PANEL_W, PANEL_H)
	add_child(_panel)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	_panel.add_child(row)

	# 左：整张成品卡面（KARDS 卡框 + 立绘合成，400x600 = 2:3）
	var frame := Control.new()
	frame.custom_minimum_size = CARD_W_PX
	# 不参与纵向拉伸：否则 HBox 会把它拉到整列高，卡图在留边里掉到底部去。
	frame.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	frame.clip_contents = true
	row.add_child(frame)

	_art = TextureRect.new()
	_art.set_anchors_preset(Control.PRESET_FULL_RECT)
	_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	# 详情是「看卡」的地方，卡图必须完整可见：
	# KEEP_ASPECT_COVERED 会把 368x300 的画带拉进 210x360 的竖框里放大裁切，
	# 结果只看得见半张脸（用户截图反馈）。这里改成等比留边显示。
	# 成品卡面本身就是 2:3，而框也是 2:3，COVERED 与 CENTERED 等效；
	# 用 COVERED 保证「绝对不留黑边」——留边会让卡看着比旁边的小一圈。
	_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(_art)

	# 右：文字
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	row.add_child(scroll)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	col.custom_minimum_size = Vector2(PANEL_W - CARD_W_PX.x - 42.0, 0)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(col)

	_name = UiTheme.label("", UiTheme.FONT_XL, UiTheme.TEXT)
	col.add_child(_name)

	_cost = UiTheme.label("", UiTheme.FONT_MD, UiTheme.ACCENT)
	col.add_child(_cost)

	# 稀有度 + 同名卡上限（KARDS 的 4/3/2/1 张规则，玩家得知道这张能带几张）
	_rarity = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	col.add_child(_rarity)

	_stats = UiTheme.label("", UiTheme.FONT_MD, UiTheme.TEXT)
	col.add_child(_stats)

	var sep := HSeparator.new()
	col.add_child(sep)

	_desc = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	_desc.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_desc.custom_minimum_size = Vector2(280, 0)
	col.add_child(_desc)

	_rules = UiTheme.label("", UiTheme.FONT_SM, UiTheme.WARN)
	_rules.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_rules.custom_minimum_size = Vector2(280, 0)
	col.add_child(_rules)

	# 「已获得特效」：只有从战场上点开单位时才有内容，看卡时整块隐藏。
	_gained = UiTheme.label("", UiTheme.FONT_SM, UiTheme.ACCENT)
	_gained.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_gained.custom_minimum_size = Vector2(280, 0)
	_gained.visible = false
	col.add_child(_gained)

	# 背景故事：与规则文字分开，用更暗的字色，一眼看出「这是设定，不是数值」。
	_story = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	_story.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_story.custom_minimum_size = Vector2(280, 0)
	col.add_child(_story)

	_src = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	_src.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	col.add_child(_src)

	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 8)
	col.add_child(btns)

	_link_btn = Button.new()
	_link_btn.text = UiText.t("battle_detail_source")
	_link_btn.pressed.connect(_on_open_source)
	btns.add_child(_link_btn)

	var close_btn := Button.new()
	close_btn.text = UiText.t("battle_detail_close")
	close_btn.pressed.connect(func() -> void: close())
	btns.add_child(close_btn)


## 打开某张卡的详情。id 不在数据里就显示 id 本身（不崩、不空白）。
func show_card(card_id: String) -> void:
	_card_id = card_id
	var d: Dictionary = _info.call("info_of", card_id)
	if d.is_empty():
		d = {"id": card_id, "name": card_id, "type": "unit", "cost": 0,
			"element_name": "", "stats_text": "", "desc": "", "src": "", "url": ""}

	_name.text = str(d.get("name", card_id))
	_cost.text = "%s %d" % [UiText.t("card_cost"), int(d.get("cost", 0))]
	_stats.text = str(d.get("stats_text", ""))
	_desc.text = str(d.get("desc", ""))
	var rk := str(d.get("rarity", ""))
	if rk != "":
		_rarity.text = UiText.tf("card_rarity", [
			UiText.t("rarity_" + rk), int(d.get("limit", 4))])
		_rarity.visible = true
	else:
		_rarity.visible = false
	var src := str(d.get("src", ""))
	_src.text = ("%s：%s" % [UiText.t("battle_detail_source"), src]) if src != "" else ""

	# 详情里放「成品卡面」而不是裸立绘：玩家点开的是一张卡，不是一张插画。
	var path := CardView.full_path_of({"id": card_id})
	if not ResourceLoader.exists(path):
		path = CardView.ART_DIR + card_id + ".png"
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		var res := load(path)
		if res is Texture2D:
			tex = res
	_art.texture = tex
	_art.visible = tex != null

	# 词条与技能：都翻成中文名，直接显示在详情里（不用再去翻 settings.json）
	var bits: Array[String] = []
	var kws: Array = d.get("keywords", [])
	if not kws.is_empty():
		var kn: Array[String] = []
		for k in kws:
			kn.append(CardLib.keyword_name(str(k)))
		bits.append(UiText.t("battle_detail_keywords") + "：" + "、".join(kn))
	var abs_: Array = d.get("abilities", [])
	if not abs_.is_empty():
		var an: Array[String] = []
		for a in abs_:
			an.append(CardLib.effect_name(str(a)) if CardLib.effect_name(str(a)) != str(a) else str(a))
		bits.append(UiText.t("battle_detail_abilities") + "：" + "、".join(an))
	_rules.text = "\n".join(bits)

	# 背景故事：没有就隐藏，不占位置
	var story: String = str(d.get("story", ""))
	_story.text = (UiText.t("card_story") + "：" + story) if story != "" else ""
	_story.visible = story != ""

	# 每次打开先清掉「已获得特效」，避免看到上一张卡的残留（B 卡显示 A 卡的 buff）
	if _gained != null:
		_gained.text = ""
		_gained.visible = false

	var has_src := bool(_info.call("has_source", d))
	_link_btn.visible = has_src
	_link_btn.set_meta("url", str(d.get("url", "")))
	visible = true
	# 居中摆一下（父容器尺寸可能还没定，用 viewport 兜底）
	var vp := get_viewport_rect().size
	_panel.size = Vector2(PANEL_W, PANEL_H)
	_panel.position = Vector2((vp.x - PANEL_W) * 0.5, maxf(20.0, (vp.y - PANEL_H) * 0.5))


func close() -> void:
	visible = false
	close_requested.emit()


func is_open() -> bool:
	return visible


func current_card_id() -> String:
	return _card_id


func _on_dim_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			close()
			accept_event()


func _on_open_source() -> void:
	var url := str(_link_btn.get_meta("url", ""))
	if url == "":
		return
	# OS.shell_open 在无头/无浏览器环境会失败，但游戏里是有桌面的。
	OS.shell_open(url)


## 在详情里追加「该单位此刻已获得的特效」：状态 buff、元素附着、护盾。
## 与 hover_card._update_gained 同一套口径，但这里是独立实现 ——
## 两个浮层互不依赖，改一个不会连带另一个跑偏。
func show_gained(u: Unit) -> void:
	if _gained == null:
		return
	if u == null:
		_gained.text = ""
		_gained.visible = false
		return
	var parts: Array[String] = []
	# 状态 buff（贴膜）：走状态表拿中文名
	var st = load("res://src/core/status_table.gd").new()
	if st != null and st.call("load_from_file", "res://data/tables/statuses.json"):
		for b in u.buffs:
			var d: Dictionary = st.call("get_status", str(b.kind))
			var nm := str(d.get("name", b.kind))
			var dur := int(b.duration)
			var seg := nm
			if int(b.stacks) > 1:
				seg += " x%d" % int(b.stacks)
			if dur > 0:
				seg += UiText.tf("buff_remain_fmt", [dur])
			parts.append(seg)
	# 元素附着
	for a in u.auras:
		if typeof(a) != TYPE_DICTIONARY:
			continue
		var aid := str((a as Dictionary).get("element", ""))
		if aid == "":
			continue
		var amt := float((a as Dictionary).get("amount", 0.0))
		parts.append("%s %.1fU" % [UiText.t("element_" + aid) if UiText.t("element_" + aid) != "element_" + aid else aid, amt])
	# 护盾
	if u.shield > 0:
		parts.append(UiText.tf("gained_shield", [int(u.shield)]))
	if parts.is_empty():
		_gained.text = ""
		_gained.visible = false
		return
	_gained.text = UiText.t("gained_title") + "：" + "、".join(parts)
	_gained.visible = true
