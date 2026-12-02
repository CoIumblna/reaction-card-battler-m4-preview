extends RefCounted
## 设置的读写层。落盘 user://settings.cfg（ConfigFile 格式）。
##
## 规格：docs/implementation-tasks.md §37.11
##
## 【为什么非法语言要回落而不是报错】
## settings.cfg 是用户能手动改的纯文本。手改坏了 / 换了机器带过来一个不存在的语言名，
## 正确做法是静默回落到 zh_CN 并继续跑，而不是让游戏起不来。

const CFG := "user://settings.cfg"
const SECTION := "settings"
const DEFAULT_LANGUAGE := "zh_CN"
const LANGUAGES := ["zh_CN"]

var volume: float = 0.0
var fx_enabled: bool = true
var language: String = DEFAULT_LANGUAGE


func load() -> void:
	volume = 0.0
	fx_enabled = true
	language = DEFAULT_LANGUAGE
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


func save() -> bool:
	var cfg := ConfigFile.new()
	cfg.set_value(SECTION, "volume", volume)
	cfg.set_value(SECTION, "fx_enabled", fx_enabled)
	cfg.set_value(SECTION, "language", language)
	return cfg.save(CFG) == OK


func set_volume(v: float) -> void:
	volume = clampf(v, -80.0, 24.0)


func set_fx_enabled(on: bool) -> void:
	fx_enabled = on


## 非法语言拒绝并回落 zh_CN（绝不把坏值写进配置）。
func set_language(lang: String) -> void:
	language = lang if LANGUAGES.has(lang) else DEFAULT_LANGUAGE


func available_languages() -> Array:
	return LANGUAGES.duplicate()
