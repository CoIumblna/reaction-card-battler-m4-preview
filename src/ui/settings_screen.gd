extends Control
## 设置界面：音量 / 战斗动画 / 语言 / 显示（分辨率缩放、窗口尺寸、全屏、无边框）。
##
## 规格：docs/implementation-tasks.md §37.11
## 真正的读写都在 Settings（src/ui/settings.gd）里，这里只是控件绑定。
##
## 编辑器模式（第二十七轮）：静态骨架全部在 scenes/settings.tscn 里，节点路径 → 变量见下面 @onready。
##   Background                                     全屏底色
##   Panel/Col/{Title, VolumeRow, SfxRow, MusicRow, FxRow, LangRow,
##              DisplayDivider, ScaleRow, PresetRow, SizeRow, FullRow, BorderRow,
##              Spacer, ApplyButton, CloseButton}     面板（600x708 @ 340,46）与 15 行控件
##   每行：Label（140 宽）+ 控件；音量行的 Value（80 宽）显示 dB / 百分比。
## 本脚本只负责：按路径取节点、填当前语言文案、把 Settings 当前值回填到控件、连信号。
## 节点改名/移动时要同步改下面 @onready 的路径。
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
## （.tscn 里的 text 只是编辑器预览；运行时由 _bind_texts() 用当前语言覆盖。）

var _sg = null
var _syncing := false

# ---- 场景节点（全部来自 scenes/settings.tscn）
@onready var _title_label: Label = $Panel/Col/Title

@onready var _vol_caption: Label = $Panel/Col/VolumeRow/Label
@onready var _vol_slider: HSlider = $Panel/Col/VolumeRow/Slider
@onready var _vol_label: Label = $Panel/Col/VolumeRow/Value

@onready var _sfx_caption: Label = $Panel/Col/SfxRow/Label
@onready var _sfx_slider: HSlider = $Panel/Col/SfxRow/Slider
@onready var _sfx_label: Label = $Panel/Col/SfxRow/Value

@onready var _music_caption: Label = $Panel/Col/MusicRow/Label
@onready var _music_slider: HSlider = $Panel/Col/MusicRow/Slider
@onready var _music_label: Label = $Panel/Col/MusicRow/Value

@onready var _fx_caption: Label = $Panel/Col/FxRow/Label
@onready var _fx_check: CheckBox = $Panel/Col/FxRow/Check

@onready var _lang_caption: Label = $Panel/Col/LangRow/Label
@onready var _lang_opt: OptionButton = $Panel/Col/LangRow/Option

@onready var _display_label: Label = $Panel/Col/DisplayDivider/DisplayLabel

@onready var _scale_caption: Label = $Panel/Col/ScaleRow/Label
@onready var _scale_opt: OptionButton = $Panel/Col/ScaleRow/Option

@onready var _preset_caption: Label = $Panel/Col/PresetRow/Label
@onready var _preset_opt: OptionButton = $Panel/Col/PresetRow/Option

@onready var _size_caption: Label = $Panel/Col/SizeRow/Label
@onready var _w_spin: SpinBox = $Panel/Col/SizeRow/WSpin
@onready var _h_spin: SpinBox = $Panel/Col/SizeRow/HSpin

@onready var _full_caption: Label = $Panel/Col/FullRow/Label
@onready var _full_check: CheckButton = $Panel/Col/FullRow/Check

@onready var _border_caption: Label = $Panel/Col/BorderRow/Label
@onready var _border_check: CheckButton = $Panel/Col/BorderRow/Check

@onready var _apply_btn: Button = $Panel/Col/ApplyButton
@onready var _close_btn: Button = $Panel/Col/CloseButton


func _ready() -> void:
	theme = UiTheme.make_theme()
	_sg = load("res://src/ui/settings.gd").new()
	_sg.call("load")
	# 把磁盘上的音量立刻推给 AudioBus：否则「上次调小了」要等用户再拖一次才生效。
	AudioBus.instance().set_sfx_volume(float(_sg.get("sfx_volume")))
	AudioBus.instance().set_music_volume(float(_sg.get("music_volume")))
	_bind_ui()


## 取文案：优先 ui_text.json，缺 key 时用英文兜底（见文件头）。
func _txt(key: String, fallback: String) -> String:
	var s := UiText.t(key)
	return fallback if s == UiText.FALLBACK else s


## 旧 _build() 的运行时一半：静态节点/样式在 .tscn 里，这里填文案、回填配置值、连信号。
func _bind_ui() -> void:
	_bind_texts()
	_bind_controls()


## 把 .tscn 里的占位文案换成当前语言的文案（text 的来源与旧 _build() 逐个对应）。
func _bind_texts() -> void:
	_title_label.text = UiText.t("settings_title")
	_vol_caption.text = UiText.t("settings_volume")
	_sfx_caption.text = _txt("settings_sfx_volume", "SFX volume")
	_music_caption.text = _txt("settings_music_volume", "Music volume")
	_fx_caption.text = UiText.t("settings_fx")
	_lang_caption.text = UiText.t("settings_language")
	_display_label.text = _txt("settings_display", "Display")
	_scale_caption.text = _txt("settings_resolution", "Resolution")
	_preset_caption.text = _txt("settings_preset", "Preset")
	_size_caption.text = _txt("settings_window_size", "Window size")
	_full_caption.text = _txt("settings_fullscreen", "Fullscreen")
	_border_caption.text = _txt("settings_borderless", "Borderless")
	_apply_btn.text = _txt("settings_apply", "Apply")
	_close_btn.text = UiText.t("settings_close")


## 旧 _build() 里「创建控件之后」的那一半：回填 Settings 当前值、填下拉项、连信号。
## 顺序与旧版一致 —— 先设初值再连信号（避免设值时触发回调，_syncing 之外的重复写入）。
func _bind_controls() -> void:
	# ---- 音量（总音量 dB，历史遗留）
	_vol_slider.value = float(_sg.get("volume"))
	_vol_label.text = "%d dB" % int(_sg.get("volume"))
	_vol_slider.value_changed.connect(_on_volume)

	# ---- 音效音量 / 音乐音量（0~100 滑条 → Settings 存 0.0~1.0 → AudioBus 换算成 dB）
	_sfx_slider.value = float(_sg.get("sfx_volume")) * 100.0
	_sfx_label.text = "%d%%" % int(round(_sfx_slider.value))
	_sfx_slider.value_changed.connect(_on_sfx_volume)

	_music_slider.value = float(_sg.get("music_volume")) * 100.0
	_music_label.text = "%d%%" % int(round(_music_slider.value))
	_music_slider.value_changed.connect(_on_music_volume)

	# ---- 动画
	_fx_check.button_pressed = bool(_sg.get("fx_enabled"))
	_fx_check.toggled.connect(_on_fx)

	# ---- 语言（可选项来自 Settings.available_languages()，元数据存语言码）
	for code in _sg.call("available_languages"):
		var c := str(code)
		_lang_opt.add_item(UiText.t("lang_" + c))
		_lang_opt.set_item_metadata(_lang_opt.item_count - 1, c)
	_lang_opt.selected = 0
	_lang_opt.item_selected.connect(_on_lang)

	# ---- 分辨率缩放（档位来自 Settings.available_scales()）
	for s in _sg.call("available_scales"):
		_scale_opt.add_item("%.2fx" % float(s))
	_scale_opt.item_selected.connect(_on_scale)

	# ---- 预设（来自 Settings.presets()）
	for p in _sg.call("presets"):
		_preset_opt.add_item(str((p as Dictionary)["label"]))
	_preset_opt.item_selected.connect(_on_preset)

	# ---- 窗口宽高（min/max 来自 Settings.bounds()；值来自当前配置）
	var bnd: Dictionary = _sg.call("bounds")
	_w_spin.min_value = float(bnd["min_w"])
	_w_spin.max_value = float(bnd["max_w"])
	_w_spin.step = 1
	_w_spin.value = float(_sg.get("window_width"))
	_w_spin.value_changed.connect(_on_size_changed)

	_h_spin.min_value = float(bnd["min_h"])
	_h_spin.max_value = float(bnd["max_h"])
	_h_spin.step = 1
	_h_spin.value = float(_sg.get("window_height"))
	_h_spin.value_changed.connect(_on_size_changed)

	# ---- 全屏
	_full_check.button_pressed = bool(_sg.get("fullscreen"))
	_full_check.toggled.connect(_on_fullscreen)

	# ---- 无边框
	_border_check.button_pressed = bool(_sg.get("borderless"))
	_border_check.toggled.connect(_on_borderless)

	# ---- 应用 + 关闭
	_apply_btn.pressed.connect(_on_apply)
	_close_btn.pressed.connect(_on_close)

	# 初值回填：让三个下拉/数字控件反映磁盘上的真实配置。
	_sync_from_settings()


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
