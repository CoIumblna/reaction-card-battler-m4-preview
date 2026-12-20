class_name CardInfo
extends RefCounted
## 卡牌详情的数据层：从数据表里取出「这张卡是谁、干什么用、原卡在哪」。
##
## 为什么单独抽一个 RefCounted 而不是写在界面里：
##   界面只负责摆控件，取数逻辑要能被测试直接调（`has_method` 查得到），
##   而且 src/ui 不许出现中文卡名 —— 名字一律从 cards.json 读。
##
## 数据来源优先级：
##   1. cards.json 里这条卡的字段（name / desc / cost / element / attack / defense / url）
##   2. 找不到就回落到 id 本身（宁可显示 id 也不要空白）

const CARDS_PATH := "res://data/tables/cards.json"


## 按 id 取一张卡的完整信息。找不到返回空字典。
func info_of(card_id: String) -> Dictionary:
	if card_id == "":
		return {}
	var data := DataLoader.load_json(CARDS_PATH)
	for c in data.get("cards", []):
		if typeof(c) != TYPE_DICTIONARY:
			continue
		if str(c.get("id", "")) == card_id:
			return _normalize(c)
	return {}


## 批量取（牌组预览用）。
func infos_of(card_ids: Array) -> Array:
	var out: Array = []
	for id in card_ids:
		var d := info_of(str(id))
		if not d.is_empty():
			out.append(d)
	return out


## 有没有可以直接打开的原卡页面（七圣召唤 wiki 的卡牌页）。
func has_source(entry: Dictionary) -> bool:
	return str(entry.get("url", "")).strip_edges() != ""


func _normalize(raw: Dictionary) -> Dictionary:
	var element := str(raw.get("element", "none"))
	var ctype := str(raw.get("type", "unit"))
	var line2 := ""
	if ctype == "unit":
		line2 = UiText.tf("card_stats_unit", [
			int(raw.get("attack", 0)), int(raw.get("defense", 0)),
			int(raw.get("operation_cost", 1))])
	else:
		line2 = UiText.tf("card_stats_order", [int(raw.get("power", 0))])
	var en := DataLoader.language == "en"
	var nm := str(raw.get("name_en", "")) if en else ""
	if nm == "":
		nm = str(raw.get("name", ""))
	var ds := str(raw.get("desc_en", "")) if en else ""
	if ds == "":
		ds = str(raw.get("desc", ""))
	var st := str(raw.get("story_en", "")) if en else ""
	if st == "":
		st = str(raw.get("story", ""))
	return {
		"id": str(raw.get("id", "")),
		"name": nm,
		"type": ctype,
		"cost": int(raw.get("cost", 0)),
		"element": element,
		"element_name": Element.display_name(element),
		"unit_class": str(raw.get("unit_class", "")),
		"keywords": raw.get("keywords", []),
		"abilities": raw.get("abilities", []),
		"stats_text": line2,
		"rarity": str(raw.get("rarity", "")),
		"limit": int(raw.get("limit", 4)),
		"desc": ds,
		"story": st,
		"src": str(raw.get("src", "")),
		"url": str(raw.get("url", "")),
	}
