extends RefCounted
## 设置的读写层。落盘 user://settings.cfg（ConfigFile 格式）。
##
## 规格：docs/implementation-tasks.md §37.11
##
## 【为什么非法语言要回落而不是报错】
## settings.cfg 是用户能手动改的纯文本。手改坏了 / 换了机器带过来一个不存在的语言名，
## 正确做法是静默回落到 zh_CN 并继续跑，而不是让游戏起不来。
##
## 【窗口/分辨率遵循同一条道理】宽高被限制在 MIN_* ~ MAX_* 之间，越界一律回落默认值。
## 有人手改成 99999x99999，Godot 会真的去申请那块表面，最后是黑屏或驱动报错 ——
## 宁可显示得不像他想的那样，也不能让游戏起不来。

const CFG := "user://settings.cfg"
const SECTION := "settings"
const DEFAULT_LANGUAGE := "zh_CN"
const LANGUAGES := ["zh_CN", "en"]

## ---------------------------------------------------------------- 显示
## 【为什么是「缩放」而不是「分辨率」】项目用 window/stretch/mode="canvas_items"
## + 固定 viewport 1280x800，改窗口尺寸会自动等比缩放整个画面，逻辑坐标永远不变。
## 所以这里给的几个值**不是**在切 viewport，而是「窗口的物理像素尺寸」。
## 分辨率和窗口大小在 canvas_items 拉伸下其实是同一件事，做成两组控件是为了
## 让用户既能「按预设挑一个」，也能「自己填一个像素值」。
const RESOLUTION_SCALES := [0.75, 1.0, 1.25, 1.5]
const DEFAULT_SCALE := 1.0
## 预设的窗口尺寸（1280x800 是设计基准，其余按 8:5 等比放大）。
const PRESETS := [
	{"w": 1280, "h": 800, "label": "1280x800"},
	{"w": 1600, "h": 1000, "label": "1600x1000"},
	{"w": 1920, "h": 1200, "label": "1920x1200"},
	{"w": 2560, "h": 1600, "label": "2560x1600"},
]
## 基准尺寸：倍数换算与「非法值回落」都对齐它。
const BASE_WIDTH := 1280
const BASE_HEIGHT := 800
## 边界保护。低于 960x600 时 HUD（五行手牌 + 三条阵线）会挤成一团；
## 高于 3840x2400 超过绝大多数显示器，且 4K 之上 gl_compatibility 的填充率吃不消。
const MIN_WIDTH := 960
const MIN_HEIGHT := 600
const MAX_WIDTH := 3840
const MAX_HEIGHT := 2400

var volume: float = 0.0
var fx_enabled: bool = true
var language: String = DEFAULT_LANGUAGE
## G10 新手引导：看过一次就不再弹（user://settings.cfg 的 tutorial_done）。
var tutorial_done: bool = false

## ---------------------------------------------------------------- 音频
## 音效/音乐音量，线性 0.0~1.0（UI 上是 0~100 的滑条）。
##
## 【为什么和上面的 volume 是两个东西】`volume` 是老的「总音量 dB」字段
## （-40~6dB，历史遗留），它没有真正接到任何一个播放器上。
## 新的音效系统按音频类型分开调，所以单独开两个字段；
## 老字段保持原样不动，避免破坏已有的配置文件和设置界面读数。
const DEFAULT_SFX_VOLUME := 0.8
const DEFAULT_MUSIC_VOLUME := 0.5

var sfx_volume: float = DEFAULT_SFX_VOLUME
var music_volume: float = DEFAULT_MUSIC_VOLUME

## 窗口物理尺寸倍率（对应里面的一个档位，但允许是任意浮点，便于以后加档）：
## 实际尺寸 = round(BASE_WIDTH * resolution_scale)。
var resolution_scale: float = DEFAULT_SCALE
## 窗口物理宽高（像素）。在 canvas_items 拉伸下只影响画面清晰度，不影响布局。
var window_width: int = BASE_WIDTH
var window_height: int = BASE_HEIGHT
var fullscreen: bool = false
var borderless: bool = false


func load() -> void:
	volume = 0.0
	fx_enabled = true
	language = DEFAULT_LANGUAGE
	_sync_globals()
	sfx_volume = DEFAULT_SFX_VOLUME
	music_volume = DEFAULT_MUSIC_VOLUME
	resolution_scale = DEFAULT_SCALE
	window_width = BASE_WIDTH
	window_height = BASE_HEIGHT
	fullscreen = false
	borderless = false
	tutorial_done = false
	var cfg := ConfigFile.new()
	if cfg.load(CFG) != OK:
		return
	var v = cfg.get_value(SECTION, "volume", 0.0)
	if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
		volume = float(v)
	var f = cfg.get_value(SECTION, "fx_enabled", true)
	fx_enabled = bool(f)
	var lang = str(cfg.get_value(SECTION, "language", DEFAULT_LANGUAGE))
	language = lang if LANGUAGES.has(lang) else DEFAULT_LANGUAGE
	_sync_globals()
	# 音量走 setter：配置文件被手改成 5.0 / -2.0，加载时就被夹回 0~1。
	set_sfx_volume(float(cfg.get_value(SECTION, "sfx_volume", DEFAULT_SFX_VOLUME)))
	set_music_volume(float(cfg.get_value(SECTION, "music_volume", DEFAULT_MUSIC_VOLUME)))
	# 数值类一律过一遍 setter，手改坏的配置在加载时就被修好，而不是留到应用时崩。
	set_resolution_scale(float(cfg.get_value(SECTION, "resolution_scale", DEFAULT_SCALE)))
	set_window_size(
		int(cfg.get_value(SECTION, "window_width", BASE_WIDTH)),
		int(cfg.get_value(SECTION, "window_height", BASE_HEIGHT)))
	fullscreen = bool(cfg.get_value(SECTION, "fullscreen", false))
	borderless = bool(cfg.get_value(SECTION, "borderless", false))
	tutorial_done = bool(cfg.get_value(SECTION, "tutorial_done", false))


func save() -> bool:
	var cfg := ConfigFile.new()
	cfg.set_value(SECTION, "volume", volume)
	cfg.set_value(SECTION, "fx_enabled", fx_enabled)
	cfg.set_value(SECTION, "language", language)
	cfg.set_value(SECTION, "sfx_volume", sfx_volume)
	cfg.set_value(SECTION, "music_volume", music_volume)
	cfg.set_value(SECTION, "resolution_scale", resolution_scale)
	cfg.set_value(SECTION, "window_width", window_width)
	cfg.set_value(SECTION, "window_height", window_height)
	cfg.set_value(SECTION, "fullscreen", fullscreen)
	cfg.set_value(SECTION, "borderless", borderless)
	cfg.set_value(SECTION, "tutorial_done", tutorial_done)
	return cfg.save(CFG) == OK


## 把配置作用到窗口上。
##
## 【为什么这个方法也放在 settings.gd】窗口尺寸是「配置」，不是某个界面的私有状态。
## 谁需要生效谁就调一次：设置界面点「应用」时调，游戏启动时也该调一次。
## 传 null = 自己从 Engine.get_main_loop() 找主窗口。
##
## 【为什么不直接写在 load() 里】load() 会被 battle_screen / settings_screen 各调一次，
## 在 load() 里改窗口会让「读配置」变成有副作用的操作 —— 测试里建个 Settings
## 就读一次配置，窗口跟着跳一下，那是很难查的幽灵行为。所以副作用单独开一个入口。
func apply_to_window(win: Window = null) -> bool:
	if win == null:
		var loop := Engine.get_main_loop() as SceneTree
		if loop == null:
			return false
		win = loop.root
	if win == null:
		return false
	# 全屏时窗口尺寸由系统决定，手动设没有意义（设了也会被模式切换覆盖）。
	win.mode = Window.MODE_FULLSCREEN if fullscreen else Window.MODE_WINDOWED
	if not fullscreen:
		win.size = Vector2i(window_width, window_height)
	win.borderless = borderless
	return true


func set_volume(v: float) -> void:
	volume = clampf(v, -80.0, 24.0)


func set_fx_enabled(on: bool) -> void:
	fx_enabled = on


## 音效音量。0.0~1.0，越界夹到区间内（绝不把坏值写进配置）。
##
## 【为什么夹在这里而不是交给调用方】滑条给的是 0~100 的整数，
## 手改 settings.cfg 的人可能写 5.0 或 -1。夹在 setter 里 = 所有入口都安全，
## 包括以后新增的快捷键/命令行参数。
func set_sfx_volume(v: float) -> void:
	sfx_volume = clampf(v, 0.0, 1.0)


func set_music_volume(v: float) -> void:
	music_volume = clampf(v, 0.0, 1.0)


## 非法语言拒绝并回落 zh_CN（绝不把坏值写进配置）。
func set_language(lang: String) -> void:
	language = lang if LANGUAGES.has(lang) else DEFAULT_LANGUAGE
	_sync_globals()


func available_languages() -> Array:
	return LANGUAGES.duplicate()


## 配置里的语言 → 全局文案/数据层。UiText 决定界面文案，DataLoader.language 决定卡牌文本。
func _sync_globals() -> void:
	UiText.set_language(language)
	DataLoader.language = language


# ================================================================ 显示

## 设分辨率倍率。**不在这四个档位里的值一律回落默认 1.0**（任务规格：非法值回落默认）。
##
## 【为什么不做「夹到最近档位」】`_snap_scale` 原来是把 99.0 夹成 1.5 —— 那等于
## 把用户填的垃圾值**猜**成一个合法值，配置里从此存着 1.5，而用户从没选过 1.5。
## 回落默认至少是「一眼看得出没生效」。
## 顺带把窗口尺寸同步成「基准 × 倍率」，这样两个控件不会互相矛盾。
func set_resolution_scale(s: float) -> void:
	resolution_scale = _snap_scale(s)
	window_width = _clamp_w(roundi(BASE_WIDTH * resolution_scale))
	window_height = _clamp_h(roundi(BASE_HEIGHT * resolution_scale))


## 设窗口物理尺寸。越界的单边回落成默认值（而不是夹到边界）：
## 「夹到 3840」会让人以为设置生效了，实际是另一块尺寸；回落默认至少有迹可循。
##
## 【resolution_scale 由尺寸反推，且**不做档位吸附**】
## 预设里有 2560x1600 = 2.0 倍，而档位表只有 0.75/1.0/1.25/1.5。
## 若在这里吸附，界面会显示「1.5x」但窗口其实是 2560 宽 —— 数字在骗人。
## 所以这里存**真实比值**；下拉框遇到非档位值会显示「自定义」（见 settings_screen）。
func set_window_size(w: int, h: int) -> void:
	window_width = _clamp_w(w) if _valid_w(w) else BASE_WIDTH
	window_height = _clamp_h(h) if _valid_h(h) else BASE_HEIGHT
	resolution_scale = float(window_width) / float(BASE_WIDTH)


func set_fullscreen(on: bool) -> void:
	fullscreen = on


## 无边框只在窗口模式下有意义（全屏时 borderless 由系统接管，设了也不生效）。
func set_borderless(on: bool) -> void:
	borderless = on


func available_scales() -> Array:
	return RESOLUTION_SCALES.duplicate()


## 窗口尺寸的合法区间。UI 用它设 SpinBox 的 min/max ——
## 边界数字只写在常量里一份，不在界面里抄第二遍（抄了必然有一天不同步）。
func bounds() -> Dictionary:
	return {
		"min_w": MIN_WIDTH, "min_h": MIN_HEIGHT,
		"max_w": MAX_WIDTH, "max_h": MAX_HEIGHT,
	}


func presets() -> Array:
	return PRESETS.duplicate(true)


## 当前尺寸是否匹配某个预设（UI 用来决定下拉框该显示哪一项）。
func preset_index() -> int:
	for i in range(PRESETS.size()):
		var p: Dictionary = PRESETS[i]
		if int(p["w"]) == window_width and int(p["h"]) == window_height:
			return i
	return -1


func _valid_w(w: int) -> bool:
	return w >= MIN_WIDTH and w <= MAX_WIDTH


func _valid_h(h: int) -> bool:
	return h >= MIN_HEIGHT and h <= MAX_HEIGHT


func _clamp_w(w: int) -> int:
	return clampi(w, MIN_WIDTH, MAX_WIDTH)


func _clamp_h(h: int) -> int:
	return clampi(h, MIN_HEIGHT, MAX_HEIGHT)


## 只接受精确在档位表里的值（浮点比较留 1e-4 容差），其余一律回落默认。
func _snap_scale(s: float) -> float:
	if is_nan(s) or is_inf(s):
		return DEFAULT_SCALE
	for cand in RESOLUTION_SCALES:
		if absf(float(cand) - s) < 0.0001:
			return float(cand)
	return DEFAULT_SCALE


## 当前倍率在档位表里的下标；不在档位表里返回 -1（界面据此显示「自定义」）。
## 预设 2560x1600 = 2.0 倍就不在任何档位里 —— 那时下拉框该老实说「自定义」。
func scale_index() -> int:
	for i in range(RESOLUTION_SCALES.size()):
		if absf(float(RESOLUTION_SCALES[i]) - resolution_scale) < 0.0001:
			return i
	return -1


## G10 新手引导：标记已经看过（下次开局不再弹）。
func set_tutorial_done(on: bool) -> void:
	tutorial_done = on
