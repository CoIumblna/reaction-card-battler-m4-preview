extends Control
## 设置界面：音量 / 战斗动画 / 语言 / 显示（分辨率缩放、窗口尺寸、全屏、无边框）。
##
## 规格：docs/implementation-tasks.md §37.11
## 真正的读写都在 Settings（src/ui/settings.gd）里，这里只是控件绑定。
##
## 【为什么窗口尺寸有「预设」和「手填」两套控件】
## 用户原话是「给屏幕分辨率做成可调的，窗口大小也做成可调的」。
## 预设解决「我就想要个大的」，手填解决「我显示器是 21:9，你那几个预设都不合适」。
## 两者互相同步：选预设 → 回填两个 SpinBox；改 SpinBox → 预设下拉框跳到「自定义」。
##
## 【为什么 label 走 _txt(key, fallback)】
## src/ui/*.gd 不许出现中文字面量（tools/ui_check.ps1 [3] 扫），文案只能在
## data/tables/ui_text.json 里。本轮的写权限不含 data/**，所以先按 key 取、
## 取不到就退到英文兜底：等有人把 key 补进 ui_text.json，界面自动变中文，代码不用动。

var _sg = null
var _vol_slider: HSlider
var _vol_label: Label
var _sfx_slider: HSlider
var _sfx_label: Label
var _music_slider: HSlider
var _music_label: Label
var _fx_check: CheckBox
var _lang_opt: OptionButton

var _scale_opt: OptionButton
var _preset_opt: OptionButton
var _w_spin: SpinBox
var _h_spin: SpinBox
var _full_check: CheckButton
var _border_check: CheckButton
var _apply_btn: Button

## 同步期间屏蔽回调，避免「改 A → 回填 B → B 的回调又改 A」的循环。
var _syncing := false


func _ready() -> void:
	theme = UiTheme.make_theme()
	_sg = load("res://src/ui/settings.gd").new()
	_sg.call("load")
	# 把磁盘上的音量立刻推给 AudioBus：否则「上次调小了」要等用户再拖一次才生效。
	AudioBus.instance().set_sfx_volume(float(_sg.get("sfx_volume")))
	AudioBus.instance().set_music_volume(float(_sg.get("music_volume")))
	_build()


## 取文案：优先 ui_text.json，缺 key 时用英文兜底（见文件头）。
func _txt(key: String, fallback: String) -> String:
	var s := UiText.t(key)
	return fallback if s == UiText.FALLBACK else s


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
	sb.set_content_margin_all(24)
	panel.add_theme_stylebox_override("panel", sb)
	# 1280x800 的固定 viewport 上，600x680 居中偏上。加了显示区之后 400 高装不下。
	panel.position = Vector2(340, 46)
	panel.size = Vector2(600, 708)
	add_child(panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	panel.add_child(col)

	var title := UiTheme.label(UiText.t("settings_title"), UiTheme.FONT_XL, UiTheme.TEXT)
	col.add_child(title)

	# ---- 音量
	var vrow := HBoxContainer.new()
	vrow.add_theme_constant_override("separation", 16)
	col.add_child(vrow)
	var vl := UiTheme.label(UiText.t("settings_volume"), UiTheme.FONT_MD, UiTheme.TEXT)
	vl.custom_minimum_size = Vector2(140, 0)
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

	# ---- 音效音量 / 音乐音量
	# 【为什么单独两行】上面那条 volume 是历史遗留的总音量（dB），没接到实际播放器上。
	# 这两条才是真正生效的：0~100 的滑条 → Settings 存 0.0~1.0 → AudioBus 换算成 dB。
	# 文本一律走 UiText（src/ui 里不许有中文字面量），key 缺失时退英文兜底。
	var sfx_row := _add_volume_row(col, "settings_sfx_volume", "SFX volume")
	_sfx_slider = sfx_row["slider"]
	_sfx_label = sfx_row["label"]
	_sfx_slider.value = float(_sg.get("sfx_volume")) * 100.0
	_sfx_label.text = "%d%%" % int(round(_sfx_slider.value))
	_sfx_slider.value_changed.connect(_on_sfx_volume)

	var music_row := _add_volume_row(col, "settings_music_volume", "Music volume")
	_music_slider = music_row["slider"]
	_music_label = music_row["label"]
	_music_slider.value = float(_sg.get("music_volume")) * 100.0
	_music_label.text = "%d%%" % int(round(_music_slider.value))
	_music_slider.value_changed.connect(_on_music_volume)

	# ---- 动画
	var frow := HBoxContainer.new()
	frow.add_theme_constant_override("separation", 16)
	col.add_child(frow)
	var fl := UiTheme.label(UiText.t("settings_fx"), UiTheme.FONT_MD, UiTheme.TEXT)
	fl.custom_minimum_size = Vector2(140, 0)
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
	ll.custom_minimum_size = Vector2(140, 0)
	lrow.add_child(ll)
	_lang_opt = OptionButton.new()
	for code in _sg.call("available_languages"):
		var c := str(code)
		_lang_opt.add_item(UiText.t("lang_" + c))
		_lang_opt.set_item_metadata(_lang_opt.item_count - 1, c)
	_lang_opt.selected = 0
	_lang_opt.item_selected.connect(_on_lang)
	lrow.add_child(_lang_opt)

	# ================================================================ 显示
	col.add_child(_divider(_txt("settings_display", "Display")))

	# ---- 分辨率缩放
	var srow := HBoxContainer.new()
	srow.add_theme_constant_override("separation", 16)
	col.add_child(srow)
	var sl := UiTheme.label(_txt("settings_resolution", "Resolution"), UiTheme.FONT_MD, UiTheme.TEXT)
	sl.custom_minimum_size = Vector2(140, 0)
	srow.add_child(sl)
	_scale_opt = OptionButton.new()
	_scale_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for s in _sg.call("available_scales"):
		_scale_opt.add_item("%.2fx" % float(s))
	_scale_opt.item_selected.connect(_on_scale)
	srow.add_child(_scale_opt)

	# ---- 预设
	var prow := HBoxContainer.new()
	prow.add_theme_constant_override("separation", 16)
	col.add_child(prow)
	var pl := UiTheme.label(_txt("settings_preset", "Preset"), UiTheme.FONT_MD, UiTheme.TEXT)
	pl.custom_minimum_size = Vector2(140, 0)
	prow.add_child(pl)
	_preset_opt = OptionButton.new()
	_preset_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for p in _sg.call("presets"):
		_preset_opt.add_item(str((p as Dictionary)["label"]))
	_preset_opt.item_selected.connect(_on_preset)
	prow.add_child(_preset_opt)

	# ---- 窗口宽高
	var wrow := HBoxContainer.new()
	wrow.add_theme_constant_override("separation", 16)
	col.add_child(wrow)
	var wl := UiTheme.label(_txt("settings_window_size", "Window size"), UiTheme.FONT_MD, UiTheme.TEXT)
	wl.custom_minimum_size = Vector2(140, 0)
	wrow.add_child(wl)

	var bnd: Dictionary = _sg.call("bounds")
	_w_spin = SpinBox.new()
	_w_spin.min_value = float(bnd["min_w"])
	_w_spin.max_value = float(bnd["max_w"])
	_w_spin.step = 1
	_w_spin.value = float(_sg.get("window_width"))
	_w_spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_w_spin.value_changed.connect(_on_size_changed)
	wrow.add_child(_w_spin)

	var times := UiTheme.label("x", UiTheme.FONT_MD, UiTheme.TEXT_DIM)
	wrow.add_child(times)

	_h_spin = SpinBox.new()
	_h_spin.min_value = float(bnd["min_h"])
	_h_spin.max_value = float(bnd["max_h"])
	_h_spin.step = 1
	_h_spin.value = float(_sg.get("window_height"))
	_h_spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_h_spin.value_changed.connect(_on_size_changed)
	wrow.add_child(_h_spin)

	# ---- 全屏
	var fullrow := HBoxContainer.new()
	fullrow.add_theme_constant_override("separation", 16)
	col.add_child(fullrow)
	var full_l := UiTheme.label(_txt("settings_fullscreen", "Fullscreen"), UiTheme.FONT_MD, UiTheme.TEXT)
	full_l.custom_minimum_size = Vector2(140, 0)
	fullrow.add_child(full_l)
	_full_check = CheckButton.new()
	_full_check.button_pressed = bool(_sg.get("fullscreen"))
	_full_check.toggled.connect(_on_fullscreen)
	fullrow.add_child(_full_check)

	# ---- 无边框
	var brow := HBoxContainer.new()
	brow.add_theme_constant_override("separation", 16)
	col.add_child(brow)
	var border_l := UiTheme.label(_txt("settings_borderless", "Borderless"), UiTheme.FONT_MD, UiTheme.TEXT)
	border_l.custom_minimum_size = Vector2(140, 0)
	brow.add_child(border_l)
	_border_check = CheckButton.new()
	_border_check.button_pressed = bool(_sg.get("borderless"))
	_border_check.toggled.connect(_on_borderless)
	brow.add_child(_border_check)

	# ---- 应用 + 关闭
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(spacer)

	_apply_btn = Button.new()
	_apply_btn.text = _txt("settings_apply", "Apply")
	_apply_btn.custom_minimum_size = Vector2(0, 46)
	_apply_btn.pressed.connect(_on_apply)
	col.add_child(_apply_btn)

	var back := Button.new()
	back.text = UiText.t("settings_close")
	back.custom_minimum_size = Vector2(0, 46)
	back.pressed.connect(_on_close)
	col.add_child(back)

	# 初值回填：让三个下拉/数字控件反映磁盘上的真实配置。
	_sync_from_settings()


## 一条「标签 + 0~100 滑条 + 百分比」的音量行。
## 返回 {"slider": HSlider, "label": Label}，调用方负责回填初值和接信号。
##
## 【为什么抽成函数】音效和音乐两行结构完全一样，抄两遍的话
## 「标签宽度 140 / 百分比宽度 80」这两个魔法数字就有了两个副本，
## 将来改版式必然漏改一处。
func _add_volume_row(parent: Control, key: String, fallback: String) -> Dictionary:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	parent.add_child(row)

	var title := UiTheme.label(_txt(key, fallback), UiTheme.FONT_MD, UiTheme.TEXT)
	title.custom_minimum_size = Vector2(140, 0)
	row.add_child(title)

	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 100.0
	slider.step = 1.0
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(slider)

	var value_label := UiTheme.label("0%", UiTheme.FONT_MD, UiTheme.TEXT_DIM)
	value_label.custom_minimum_size = Vector2(80, 0)
	row.add_child(value_label)
	return {"slider": slider, "label": value_label}



func _divider(text: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var lab := UiTheme.label(text, UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	row.add_child(lab)
	var line := ColorRect.new()
	line.color = UiTheme.LINE
	line.custom_minimum_size = Vector2(0, 1)
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(line)
	return row


## 把 settings 的当前值刷到控件上（不触发回调）。
func _sync_from_settings() -> void:
	_syncing = true
	_sync_scale_opt()
	_sync_preset_opt()
	_w_spin.set_value_no_signal(float(_sg.get("window_width")))
	_h_spin.set_value_no_signal(float(_sg.get("window_height")))
	_full_check.set_pressed_no_signal(bool(_sg.get("fullscreen")))
	_border_check.set_pressed_no_signal(bool(_sg.get("borderless")))
	# 全屏时窗口尺寸由系统决定，手动改没有意义 —— 置灰而不是藏起来（藏了会跳版）。
	_set_size_editable(not bool(_sg.get("fullscreen")))
	_syncing = false


## 缩放下拉框：档位表之外的值（如预设 2560x1600 = 2.0x）显示成末尾的「自定义」。
## 【为什么不能吸附到最近档位】2560 宽显示成「1.5x」就是在说谎 ——
## 用户看到 1.5x 会以为窗口是 1920，量一下发现是 2560，从此不信这个界面。
func _sync_scale_opt() -> void:
	var codes: Array = _sg.call("available_scales")
	var n: int = codes.size()
	var idx := int(_sg.call("scale_index"))
	if idx >= 0:
		# 命中档位：把可能存在的「自定义」项删掉
		if _scale_opt.item_count > n:
			_scale_opt.remove_item(n)
		_scale_opt.selected = idx
	else:
		if _scale_opt.item_count <= n:
			_scale_opt.add_item(_txt("settings_custom", "Custom"))
		_scale_opt.selected = n


## 预设下拉框：尺寸不匹配任何预设时显示末尾的「自定义」。
func _sync_preset_opt() -> void:
	var n: int = (_sg.call("presets") as Array).size()
	var pidx := int(_sg.call("preset_index"))
	if pidx >= 0:
		if _preset_opt.item_count > n:
			_preset_opt.remove_item(n)
		_preset_opt.selected = pidx
	else:
		if _preset_opt.item_count <= n:
			_preset_opt.add_item(_txt("settings_custom", "Custom"))
		_preset_opt.selected = n


func _set_size_editable(on: bool) -> void:
	_w_spin.editable = on
	_h_spin.editable = on
	_scale_opt.disabled = not on
	_preset_opt.disabled = not on


# ================================================================ 回调

func _on_volume(v: float) -> void:
	_sg.call("set_volume", v)
	_vol_label.text = "%d dB" % int(v)


func _on_fx(on: bool) -> void:
	_sg.call("set_fx_enabled", on)


## 音效音量：滑条是 0~100，Settings 存 0.0~1.0，AudioBus 立刻收到新值。
## 【为什么不只在「应用」时同步】音量是能当场听出来的设置，
## 拖动时听感不跟着变，用户就只能靠猜。所以这里直接改实时播放器，
## 落盘仍然留到 _on_apply / _on_close。
func _on_sfx_volume(v: float) -> void:
	var lin := clampf(v / 100.0, 0.0, 1.0)
	_sg.call("set_sfx_volume", lin)
	if _sfx_label != null:
		_sfx_label.text = "%d%%" % int(round(v))
	AudioBus.instance().set_sfx_volume(lin)


func _on_music_volume(v: float) -> void:
	var lin := clampf(v / 100.0, 0.0, 1.0)
	_sg.call("set_music_volume", lin)
	if _music_label != null:
		_music_label.text = "%d%%" % int(round(v))
	AudioBus.instance().set_music_volume(lin)


func _on_lang(idx: int) -> void:
	var code := str(_lang_opt.get_item_metadata(idx))
	if code == "" or code == "<null>":
		code = str(_lang_opt.get_item_text(idx))
	_sg.call("set_language", code)


## 选缩放档位 → 由 Settings 换算出窗口尺寸 → 回填两个 SpinBox。
func _on_scale(idx: int) -> void:
	if _syncing:
		return
	var codes: Array = _sg.call("available_scales")
	# 末尾的「自定义」项不是档位，选中它不做任何事（它只是显示用）。
	if idx < 0 or idx >= codes.size():
		return
	_sg.call("set_resolution_scale", float(codes[idx]))
	_syncing = true
	_w_spin.set_value_no_signal(float(_sg.get("window_width")))
	_h_spin.set_value_no_signal(float(_sg.get("window_height")))
	_sync_preset_opt()
	_sync_scale_opt()
	_syncing = false


func _on_preset(idx: int) -> void:
	if _syncing:
		return
	var ps: Array = _sg.call("presets")
	if idx < 0 or idx >= ps.size():
		return
	var p: Dictionary = ps[idx]
	_sg.call("set_window_size", int(p["w"]), int(p["h"]))
	_syncing = true
	_w_spin.set_value_no_signal(float(_sg.get("window_width")))
	_h_spin.set_value_no_signal(float(_sg.get("window_height")))
	_sync_scale_opt()
	_sync_preset_opt()
	_syncing = false


## 手填宽高 → 反过来更新缩放档位与预设。
func _on_size_changed(_v: float) -> void:
	if _syncing:
		return
	_sg.call("set_window_size", int(_w_spin.value), int(_h_spin.value))
	_syncing = true
	# set_window_size 可能因为越界回落默认值 —— 把结果写回控件，别让界面骗人。
	_w_spin.set_value_no_signal(float(_sg.get("window_width")))
	_h_spin.set_value_no_signal(float(_sg.get("window_height")))
	_sync_scale_opt()
	_sync_preset_opt()
	_syncing = false


func _on_fullscreen(on: bool) -> void:
	if _syncing:
		return
	_sg.call("set_fullscreen", on)
	_syncing = true
	_set_size_editable(not on)
	_syncing = false


func _on_borderless(on: bool) -> void:
	if _syncing:
		return
	_sg.call("set_borderless", on)


# ================================================================ 应用

## 把设置真正作用到窗口上。用户点「应用」才生效 —— 拖 SpinBox 的过程中
## 每一下都改窗口尺寸会让界面疯狂抖动（Windows 上尤其明显）。
func _on_apply() -> void:
	_sg.call("save")
	_sg.call("apply_to_window", get_window())
	_sync_from_settings()


func _on_close() -> void:
	_sg.call("save")
	# 关窗时也生效一次：用户改完直接点「关闭」是最自然的操作，
	# 让他必须记得先点「应用」才能看到效果，那是设计上的刁难。
	# （「应用」按钮的价值在于**不关窗就能看到**尺寸变化。）
	_sg.call("apply_to_window", get_window())
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
