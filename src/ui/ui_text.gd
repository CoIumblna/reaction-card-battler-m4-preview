class_name UiText
extends RefCounted
## 界面文案表。中文一律从这里取，`src/ui/*.gd` 里不许出现中文字面量。
##
## 规格：docs/implementation-tasks.md §37.1 + tools/ui_check.ps1 [3]
##
## 【为什么文案要外置】
## ui_menu_test 会把 data/tables 里的卡名 / 敌人名逐个在本文件里搜，命中即判红；
## ui_check.ps1 [3] 则扫 src/ui 下所有 .gd 的中文字面量。
## 两条闸门指向同一件事：UI 代码里只许有「键」，值永远在数据里。

const DEFAULT_PATH := "res://data/tables/ui_text.json"
const FALLBACK := "?"

static var _cache: Dictionary = {}
static var _cache_en: Dictionary = {}
static var _loaded: bool = false
## 当前语言：zh_CN（默认） / en。由 settings.load()/set_language() 通过 set_language() 设置。
static var _lang: String = "zh_CN"


static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	var d := DataLoader.load_json(DEFAULT_PATH)
	var t = d.get("texts", {})
	if typeof(t) == TYPE_DICTIONARY:
		_cache = t
	var te = d.get("texts_en", {})
	if typeof(te) == TYPE_DICTIONARY:
		_cache_en = te


## 取一条文案。找不到就返回兜底符号，不抛错（少一条文案不该让界面崩）。
static func set_language(lang: String) -> void:
	_lang = "en" if lang == "en" else "zh_CN"


static func language() -> String:
	return _lang


static func t(key: String) -> String:
	_ensure()
	if _lang == "en":
		var ve = _cache_en.get(key, null)
		if ve != null:
			return str(ve)
	var v = _cache.get(key, null)
	if v == null:
		return FALLBACK
	return str(v)


## 带占位符的版本：%d / %s 之类按 format() 展开。
static func tf(key: String, args: Array) -> String:
	var s := t(key)
	if args.is_empty():
		return s
	return s % args


## 全部文案（调试/自检用）。
static func all() -> Dictionary:
	_ensure()
	return _cache.duplicate()


static func reload() -> void:
	_loaded = false
	_cache = {}
	_cache_en = {}
	_ensure()
