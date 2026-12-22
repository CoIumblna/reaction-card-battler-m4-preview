extends SceneTree
## 设置界面 scenes/settings.tscn 的初版生成器（留档 + 可选重建工具）。
##
## 运行：godot --headless --path . --script res://tools/_gen_settings_scene.gd
## 运行时不需要这个脚本（游戏只读 .tscn）。
## 注意：重新运行会【覆盖】scenes/settings.tscn；在编辑器里手工调过布局后就不要再跑它。
##
## 结构来源：迁移前 src/ui/settings_screen.gd 的 _build() / _add_volume_row() / _divider()。
## 所有静态节点（底色、面板 StyleBox、标题/行标签/滑条/复选框/下拉框/数字框/按钮）都在这里建，
## 命名后 pack 成 .tscn；运行时脚本只做 @onready 绑定 + 数据回填 + 信号连接。
##
## 哪些东西【没有】写进场景（数据驱动，运行时才填）：
##   - 三个音量滑条的 value / 标签上的 dB 与百分比（来自 Settings 的当前配置）
##   - 三个 CheckBox / CheckButton 的按下态、两个 SpinBox 的当前值
##   - 语言 / 缩放 / 预设三个 OptionButton 的条目（可用档位来自 Settings 的静态表）
## 这些在运行时由 settings_screen.gd 的 _bind_values() 回填，和旧 _build() 的末尾完全一致。

const SCENE_PATH := "res://scenes/settings.tscn"

var _root: Control
var _sg


func _initialize() -> void:
	_sg = load("res://src/ui/settings.gd").new()

	_root = Control.new()
	_root.name = "SettingsScreen"
	_root.set_script(load("res://src/ui/settings_screen.gd"))
	_root.anchor_right = 1.0
	_root.anchor_bottom = 1.0
	_root.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_root.grow_vertical = Control.GROW_DIRECTION_BOTH
	# 编辑器预览用：把 UiTheme.make_theme() 的结果烘进场景（运行时脚本 _ready 里仍会重新 make_theme()）。
	_root.theme = UiTheme.make_theme()

	_build_static()
	_own(_root)

	var ps := PackedScene.new()
	var err := ps.pack(_root)
	if err != OK:
		printerr("[GEN] pack failed: ", err)
		quit(1)
		return
	err = ResourceSaver.save(ps, SCENE_PATH)
	if err != OK:
		printerr("[GEN] save failed: ", err)
		quit(1)
		return
	_normalize_scene(SCENE_PATH)
	print("[GEN] saved ", SCENE_PATH)
	_root.free()
	quit(0)


# ---------------------------------------------------------------- helpers

func _txt(key: String, fallback: String) -> String:
	var s := UiText.t(key)
	return fallback if s == UiText.FALLBACK else s


func _own(n: Node) -> void:
	for c in n.get_children():
		c.owner = _root
		_own(c)


func _hrow(parent: Node, nm: String, sep: int) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = nm
	row.add_theme_constant_override("separation", sep)
	parent.add_child(row)
	return row


## 原 _add_volume_row() 的静态版（只建节点，不设 value / 不连信号 / 不填当前值）。
func _add_volume_row(parent: Node, row_name: String, key: String, fallback: String) -> Dictionary:
	var row := _hrow(parent, row_name, 16)

	var title := UiTheme.label(_txt(key, fallback), UiTheme.FONT_MD, UiTheme.TEXT)
	title.name = "Label"
	title.custom_minimum_size = Vector2(140, 0)
	row.add_child(title)

	var slider := HSlider.new()
	slider.name = "Slider"
	slider.min_value = 0.0
	slider.max_value = 100.0
	slider.step = 1.0
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(slider)

	var value_label := UiTheme.label("0%", UiTheme.FONT_MD, UiTheme.TEXT_DIM)
	value_label.name = "Value"
	value_label.custom_minimum_size = Vector2(80, 0)
	row.add_child(value_label)
	return {"row": row, "label": title, "slider": slider, "value_label": value_label}


## 原 _divider() 的静态版：小号灰标题 + 一条 1px 横线。
func _divider(parent: Node, text: String) -> HBoxContainer:
	var row := _hrow(parent, "DisplayDivider", 10)
	var lab := UiTheme.label(text, UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	lab.name = "DisplayLabel"
	row.add_child(lab)
	var line := ColorRect.new()
	line.name = "DisplayLine"
	line.color = UiTheme.LINE
	line.custom_minimum_size = Vector2(0, 1)
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(line)
	return row


# ---------------------------------------------------------------- 静态骨架（逐行对应旧 _build()）

func _build_static() -> void:
	var bg := ColorRect.new()
	bg.name = "Background"
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = UiTheme.BG
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(bg)

	var panel := PanelContainer.new()
	panel.name = "Panel"
	var sb := StyleBoxFlat.new()
	sb.bg_color = UiTheme.PANEL
	sb.set_corner_radius_all(12)
	sb.set_border_width_all(1)
	sb.border_color = UiTheme.LINE
	sb.set_content_margin_all(24)
	panel.add_theme_stylebox_override("panel", sb)
	# 1280x800 的固定 viewport 上，600x680 居中偏上。加了显示区之后 400 高装不下。
	panel.position = Vector2(340, 46)
	panel.size = Vector2(600, 708)
	_root.add_child(panel)

	var col := VBoxContainer.new()
	col.name = "Col"
	col.add_theme_constant_override("separation", 10)
	panel.add_child(col)

	var title := UiTheme.label(UiText.t("settings_title"), UiTheme.FONT_XL, UiTheme.TEXT)
	title.name = "Title"
	col.add_child(title)

	# ---- 音量（总音量 dB，历史遗留）
	var vrow := _hrow(col, "VolumeRow", 16)
	var vl := UiTheme.label(UiText.t("settings_volume"), UiTheme.FONT_MD, UiTheme.TEXT)
	vl.name = "Label"
	vl.custom_minimum_size = Vector2(140, 0)
	vrow.add_child(vl)

	var vol_slider := HSlider.new()
	vol_slider.name = "Slider"
	vol_slider.min_value = -40.0
	vol_slider.max_value = 6.0
	vol_slider.step = 1.0
	vol_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vrow.add_child(vol_slider)

	var vol_label := UiTheme.label("0 dB", UiTheme.FONT_MD, UiTheme.TEXT_DIM)
	vol_label.name = "Value"
	vol_label.custom_minimum_size = Vector2(80, 0)
	vrow.add_child(vol_label)

	# ---- 音效音量 / 音乐音量（0~100 滑条 + 百分比，真正生效的两条）
	_add_volume_row(col, "SfxRow", "settings_sfx_volume", "SFX volume")
	_add_volume_row(col, "MusicRow", "settings_music_volume", "Music volume")

	# ---- 动画
	var frow := _hrow(col, "FxRow", 16)
	var fl := UiTheme.label(UiText.t("settings_fx"), UiTheme.FONT_MD, UiTheme.TEXT)
	fl.name = "Label"
	fl.custom_minimum_size = Vector2(140, 0)
	frow.add_child(fl)
	var fx_check := CheckBox.new()
	fx_check.name = "Check"
	frow.add_child(fx_check)

	# ---- 语言
	var lrow := _hrow(col, "LangRow", 16)
	var ll := UiTheme.label(UiText.t("settings_language"), UiTheme.FONT_MD, UiTheme.TEXT)
	ll.name = "Label"
	ll.custom_minimum_size = Vector2(140, 0)
	lrow.add_child(ll)
	var lang_opt := OptionButton.new()
	lang_opt.name = "Option"
	lrow.add_child(lang_opt)

	# ================================================================ 显示
	_divider(col, _txt("settings_display", "Display"))

	# ---- 分辨率缩放
	var srow := _hrow(col, "ScaleRow", 16)
	var sl := UiTheme.label(_txt("settings_resolution", "Resolution"), UiTheme.FONT_MD, UiTheme.TEXT)
	sl.name = "Label"
	sl.custom_minimum_size = Vector2(140, 0)
	srow.add_child(sl)
	var scale_opt := OptionButton.new()
	scale_opt.name = "Option"
	scale_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	srow.add_child(scale_opt)

	# ---- 预设
	var prow := _hrow(col, "PresetRow", 16)
	var pl := UiTheme.label(_txt("settings_preset", "Preset"), UiTheme.FONT_MD, UiTheme.TEXT)
	pl.name = "Label"
	pl.custom_minimum_size = Vector2(140, 0)
	prow.add_child(pl)
	var preset_opt := OptionButton.new()
	preset_opt.name = "Option"
	preset_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	prow.add_child(preset_opt)

	# ---- 窗口宽高（min/max 来自 Settings.bounds()；运行时还会再设一次，防止常量漂移）
	var wrow := _hrow(col, "SizeRow", 16)
	var wl := UiTheme.label(_txt("settings_window_size", "Window size"), UiTheme.FONT_MD, UiTheme.TEXT)
	wl.name = "Label"
	wl.custom_minimum_size = Vector2(140, 0)
	wrow.add_child(wl)

	var bnd: Dictionary = _sg.call("bounds")
	var w_spin := SpinBox.new()
	w_spin.name = "WSpin"
	w_spin.min_value = float(bnd["min_w"])
	w_spin.max_value = float(bnd["max_w"])
	w_spin.step = 1
	w_spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrow.add_child(w_spin)

	var times := UiTheme.label("x", UiTheme.FONT_MD, UiTheme.TEXT_DIM)
	times.name = "TimesLabel"
	wrow.add_child(times)

	var h_spin := SpinBox.new()
	h_spin.name = "HSpin"
	h_spin.min_value = float(bnd["min_h"])
	h_spin.max_value = float(bnd["max_h"])
	h_spin.step = 1
	h_spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrow.add_child(h_spin)

	# ---- 全屏
	var fullrow := _hrow(col, "FullRow", 16)
	var full_l := UiTheme.label(_txt("settings_fullscreen", "Fullscreen"), UiTheme.FONT_MD, UiTheme.TEXT)
	full_l.name = "Label"
	full_l.custom_minimum_size = Vector2(140, 0)
	fullrow.add_child(full_l)
	var full_check := CheckButton.new()
	full_check.name = "Check"
	fullrow.add_child(full_check)

	# ---- 无边框
	var brow := _hrow(col, "BorderRow", 16)
	var border_l := UiTheme.label(_txt("settings_borderless", "Borderless"), UiTheme.FONT_MD, UiTheme.TEXT)
	border_l.name = "Label"
	border_l.custom_minimum_size = Vector2(140, 0)
	brow.add_child(border_l)
	var border_check := CheckButton.new()
	border_check.name = "Check"
	brow.add_child(border_check)

	# ---- 应用 + 关闭
	var spacer := Control.new()
	spacer.name = "Spacer"
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(spacer)

	var apply_btn := Button.new()
	apply_btn.name = "ApplyButton"
	apply_btn.text = _txt("settings_apply", "Apply")
	apply_btn.custom_minimum_size = Vector2(0, 46)
	col.add_child(apply_btn)

	var back := Button.new()
	back.name = "CloseButton"
	back.text = UiText.t("settings_close")
	back.custom_minimum_size = Vector2(0, 46)
	col.add_child(back)


# ---------------------------------------------------------------- 保存后文本归一化

func _normalize_scene(path: String) -> void:
	var f := FileAccess.open(path, FileAccess.READ)
	var t := f.get_as_text()
	f.close()
	var re := RegEx.new()
	re.compile(" unique_id=\\d+")
	t = re.sub(t, "", true)
	t = t.replace("[gd_scene format=3]", "[gd_scene format=3 uid=\"uid://csettingsscene0001\"]")
	# 根节点：Full Rect 预设
	t = t.replace("[node name=\"SettingsScreen\" type=\"Control\"]\nlayout_mode = 3\nanchors_preset = 0\n",
		"[node name=\"SettingsScreen\" type=\"Control\"]\nlayout_mode = 3\nanchors_preset = 15\n")
	# 其余手工摆位 / 容器内节点：保持原数值，只把编辑器模式标成 Anchors（自由摆位）
	t = t.replace("layout_mode = 0\n", "layout_mode = 1\n")
	# 全屏铺满的 Background：原 set_anchors_preset(PRESET_FULL_RECT) → Full Rect 预设
	t = t.replace("[node name=\"Background\" type=\"ColorRect\" parent=\".\"]\nlayout_mode = 1\nanchor_right = 1.0\nanchor_bottom = 1.0\n",
		"[node name=\"Background\" type=\"ColorRect\" parent=\".\"]\nlayout_mode = 1\nanchors_preset = 15\nanchor_right = 1.0\nanchor_bottom = 1.0\n")
	var out := FileAccess.open(path, FileAccess.WRITE)
	out.store_string(t)
	out.close()
	print("[GEN] normalized ", path)
