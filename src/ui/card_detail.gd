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

const PANEL_W := 560.0
const PANEL_H := 460.0

var _info = null            # CardInfo 实例
var _card_id: String = ""

var _panel: PanelContainer
var _art: TextureRect
var _name: Label
var _cost: Label
var _stats: Label
var _desc: Label
var _src: Label
var _link_btn: Button


func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	_info = load("res://src/ui/card_info.gd").new()
	_build()


func _build() -> void:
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

	# 左：卡图
	var frame := Control.new()
	frame.custom_minimum_size = Vector2(210, 360)
	frame.clip_contents = true
	row.add_child(frame)

	_art = TextureRect.new()
	_art.set_anchors_preset(Control.PRESET_FULL_RECT)
	_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(_art)

	# 右：文字
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(col)

	_name = UiTheme.label("", UiTheme.FONT_XL, UiTheme.TEXT)
	col.add_child(_name)

	_cost = UiTheme.label("", UiTheme.FONT_MD, UiTheme.ACCENT)
	col.add_child(_cost)

	_stats = UiTheme.label("", UiTheme.FONT_MD, UiTheme.TEXT)
	col.add_child(_stats)

	var sep := HSeparator.new()
	col.add_child(sep)

	_desc = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	_desc.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_desc.custom_minimum_size = Vector2(280, 0)
	col.add_child(_desc)

	_src = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	_src.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	col.add_child(_src)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(spacer)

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
	_cost.text = "%s %d" % [UiText.t("battle_energy"), int(d.get("cost", 0))]
	_stats.text = str(d.get("stats_text", ""))
	_desc.text = str(d.get("desc", ""))
	var src := str(d.get("src", ""))
	_src.text = ("%s：%s" % [UiText.t("battle_detail_source"), src]) if src != "" else ""

	var path := CardView.ART_DIR + card_id + ".png"
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		var res := load(path)
		if res is Texture2D:
			tex = res
	_art.texture = tex
	_art.visible = tex != null

	var has_src := bool(_info.call("has_source", d))
	_link_btn.visible = has_src
	_link_btn.set_meta("url", str(d.get("url", "")))
	visible = true
	# 居中摆一下（父容器尺寸可能还没定，用 viewport 兜底）
	var vp := get_viewport_rect().size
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
