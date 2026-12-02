extends Control
## 设置界面：音量 / 战斗动画 / 语言。
##
## 规格：docs/implementation-tasks.md §37.11
## 真正的读写都在 Settings（src/ui/settings.gd）里，这里只是控件绑定。

var _sg = null
var _vol_slider: HSlider
var _vol_label: Label
var _fx_check: CheckBox
var _lang_opt: OptionButton


func _ready() -> void:
	theme = UiTheme.make_theme()
	_sg = load("res://src/ui/settings.gd").new()
	_sg.call("load")
	_build()


func _build() -> void:
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = UiTheme.BG
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = UiTheme.PANEL
	sb.set_corner_radius_all(12)
	sb.set_border_width_all(1)
	sb.border_color = UiTheme.LINE
	sb.set_content_margin_all(28)
	panel.add_theme_stylebox_override("panel", sb)
	panel.position = Vector2(340, 200)
	panel.size = Vector2(600, 400)
	add_child(panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 22)
	panel.add_child(col)

	var title := UiTheme.label(UiText.t("settings_title"), UiTheme.FONT_XL, UiTheme.TEXT)
	col.add_child(title)

	# ---- 音量
	var vrow := HBoxContainer.new()
	vrow.add_theme_constant_override("separation", 16)
	col.add_child(vrow)
	var vl := UiTheme.label(UiText.t("settings_volume"), UiTheme.FONT_MD, UiTheme.TEXT)
	vl.custom_minimum_size = Vector2(120, 0)
	vrow.add_child(vl)

	_vol_slider = HSlider.new()
	_vol_slider.min_value = -40.0
	_vol_slider.max_value = 6.0
	_vol_slider.step = 1.0
	_vol_slider.value = float(_sg.get("volume"))
	_vol_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_vol_slider.value_changed.connect(_on_volume)
	vrow.add_child(_vol_slider)

	_vol_label = UiTheme.label("%d dB" % int(_sg.get("volume")), UiTheme.FONT_MD, UiTheme.TEXT_DIM)
	_vol_label.custom_minimum_size = Vector2(80, 0)
	vrow.add_child(_vol_label)

	# ---- 动画
	var frow := HBoxContainer.new()
	frow.add_theme_constant_override("separation", 16)
	col.add_child(frow)
	var fl := UiTheme.label(UiText.t("settings_fx"), UiTheme.FONT_MD, UiTheme.TEXT)
	fl.custom_minimum_size = Vector2(120, 0)
	frow.add_child(fl)
	_fx_check = CheckBox.new()
	_fx_check.button_pressed = bool(_sg.get("fx_enabled"))
	_fx_check.toggled.connect(_on_fx)
	frow.add_child(_fx_check)

	# ---- 语言
	var lrow := HBoxContainer.new()
	lrow.add_theme_constant_override("separation", 16)
	col.add_child(lrow)
	var ll := UiTheme.label(UiText.t("settings_language"), UiTheme.FONT_MD, UiTheme.TEXT)
	ll.custom_minimum_size = Vector2(120, 0)
	lrow.add_child(ll)
	_lang_opt = OptionButton.new()
	for code in _sg.call("available_languages"):
		_lang_opt.add_item(str(code))
	_lang_opt.selected = 0
	_lang_opt.item_selected.connect(_on_lang)
	lrow.add_child(_lang_opt)

	# ---- 关闭
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(spacer)
	var back := Button.new()
	back.text = UiText.t("settings_close")
	back.custom_minimum_size = Vector2(0, 48)
	back.pressed.connect(_on_close)
	col.add_child(back)


func _on_volume(v: float) -> void:
	_sg.call("set_volume", v)
	_vol_label.text = "%d dB" % int(v)


func _on_fx(on: bool) -> void:
	_sg.call("set_fx_enabled", on)


func _on_lang(idx: int) -> void:
	var code: String = str(_lang_opt.get_item_text(idx))
	_sg.call("set_language", code)


func _on_close() -> void:
	_sg.call("save")
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
