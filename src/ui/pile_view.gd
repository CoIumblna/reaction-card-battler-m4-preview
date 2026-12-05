extends Control
## 牌库 / 弃牌堆查看器。
##
## 【为什么和手牌、场上长得不一样】（用户要求：三种位置的卡显示要区分）
##   手牌   = 整张卡：卡图 + 名字 + 元素兵科 + 词条 + 规则文字 + 攻御
##   场上   = 名字带 + 卡图 + 行动花费圆牌 + 左下攻 / 右下血 + 状态行
##   牌堆   = 只露「卡图缩略 + 费用 + 名字」的紧凑方格 —— 一堆牌要一眼数得清张数，
##            这时候细节是噪音，只需要知道「这是谁的牌、几费」。
##
## 只吃 snapshot() 给的数组，不碰 core。

signal card_picked(card_id: String)
signal close_requested()

const PANEL_W := 980.0
const PANEL_H := 560.0
const CELL_W := 96.0
const CELL_H := 134.0
const GAP := 8.0
const PAD := 14.0

var _panel: PanelContainer
var _title: Label
var _sub: Label
var _grid: GridContainer
var _scroll: ScrollContainer
var _empty: Label
var _card_cache: Dictionary = {}


func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()


func _build() -> void:
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0, 0, 0, 0.55)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	dim.gui_input.connect(_on_dim_input)

	_panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = UiTheme.PANEL.darkened(0.12)
	sb.set_corner_radius_all(12)
	sb.set_border_width_all(2)
	sb.border_color = UiTheme.ACCENT
	sb.set_content_margin_all(PAD)
	_panel.add_theme_stylebox_override("panel", sb)
	_panel.custom_minimum_size = Vector2(PANEL_W, PANEL_H)
	_panel.size = Vector2(PANEL_W, PANEL_H)
	add_child(_panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	_panel.add_child(col)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	col.add_child(head)

	_title = UiTheme.label("", UiTheme.FONT_XL, UiTheme.TEXT)
	head.add_child(_title)

	_sub = UiTheme.label("", UiTheme.FONT_MD, UiTheme.TEXT_DIM)
	head.add_child(_sub)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)

	var close_btn := Button.new()
	close_btn.text = UiText.t("pile_close")
	close_btn.pressed.connect(func() -> void: close())
	head.add_child(close_btn)

	var sep := HSeparator.new()
	col.add_child(sep)

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(_scroll)

	_grid = GridContainer.new()
	_grid.columns = 9
	_grid.add_theme_constant_override("h_separation", GAP)
	_grid.add_theme_constant_override("v_separation", GAP)
	_scroll.add_child(_grid)

	_empty = UiTheme.label("", UiTheme.FONT_MD, UiTheme.TEXT_DIM)
	col.add_child(_empty)


## 打开一个牌堆。cards 是 Card 数组（snapshot 里的 deck_cards / discard_cards）。
func show_pile(title_key: String, cards: Array, total_hint: int = -1) -> void:
	_title.text = UiText.t(title_key)
	var n: int = cards.size()
	_sub.text = UiText.tf("pile_count", [n if total_hint < 0 else total_hint])
	for c in _grid.get_children():
		if is_instance_valid(c):
			c.queue_free()
	_empty.visible = n == 0
	_empty.text = UiText.t("pile_empty")
	for i in range(n):
		var card: Card = cards[i]
		_grid.add_child(_make_cell(card))
	visible = true
	var vp := get_viewport_rect().size
	_panel.position = Vector2((vp.x - PANEL_W) * 0.5, maxf(16.0, (vp.y - PANEL_H) * 0.5))


## 一张紧凑卡格：卡图 + 左上费用 + 底部名字。
## 和手牌整卡、场上单位牌都不是一个版式 —— 这就是「牌堆里的卡」该有的样子。
func _make_cell(card: Card) -> Control:
	var box := PanelContainer.new()
	box.custom_minimum_size = Vector2(CELL_W, CELL_H)
	box.mouse_filter = Control.MOUSE_FILTER_STOP
	var sb := StyleBoxFlat.new()
	sb.bg_color = UiTheme.PANEL
	sb.set_corner_radius_all(6)
	sb.set_border_width_all(1)
	sb.border_color = UiTheme.element_color(str(card.element))
	sb.set_content_margin_all(3)
	box.add_theme_stylebox_override("panel", sb)

	var stack := Control.new()
	stack.custom_minimum_size = Vector2(CELL_W - 8.0, CELL_H - 8.0)
	stack.clip_contents = true
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(stack)

	var path := CardView.full_path_of({"id": card.id})
	if not ResourceLoader.exists(path):
		path = CardView.ART_DIR + str(card.id) + ".png"
	if ResourceLoader.exists(path):
		var res := load(path)
		if res is Texture2D:
			var art := TextureRect.new()
			art.texture = res
			art.set_anchors_preset(Control.PRESET_FULL_RECT)
			art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			art.mouse_filter = Control.MOUSE_FILTER_IGNORE
			stack.add_child(art)

	# 底部名字条
	var bar := ColorRect.new()
	bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_top = -18
	bar.color = Color(0, 0, 0, 0.68)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(bar)
	var nm := UiTheme.label(str(card.display_name), UiTheme.FONT_SM, UiTheme.TEXT)
	nm.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	nm.offset_top = -18
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nm.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(nm)

	# 左上费用
	var badge := PanelContainer.new()
	badge.position = Vector2(2, 2)
	badge.custom_minimum_size = Vector2(18, 18)
	badge.size = Vector2(18, 18)
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bsb := StyleBoxFlat.new()
	bsb.bg_color = Color(0, 0, 0, 0.78)
	bsb.set_corner_radius_all(9)
	bsb.set_border_width_all(1)
	bsb.border_color = UiTheme.ACCENT
	badge.add_theme_stylebox_override("panel", bsb)
	stack.add_child(badge)
	var cl := UiTheme.label(str(card.cost), UiTheme.FONT_SM, UiTheme.ACCENT)
	cl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.add_child(cl)

	var cid := str(card.id)
	box.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton:
			var mb := ev as InputEventMouseButton
			if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
				card_picked.emit(cid))
	box.tooltip_text = str(card.display_name)
	return box


func close() -> void:
	visible = false
	close_requested.emit()


func is_open() -> bool:
	return visible


func _on_dim_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			close()
			accept_event()
