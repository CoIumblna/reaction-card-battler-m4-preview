class_name NationTable
extends RefCounted
## 国家流派数据表（data/tables/nations.json）。
##
## 这个文件**只做读数据**，不做任何规则判断 —— 「国情值怎么涨、什么时候清零、
## 阈值到了之后干什么」全部在 battle.gd 里。理由和 effect_engine 一样：
## 表是数据，规则是逻辑，混在一起以后加第八个国家就得改代码。

const DEFAULT_PATH := "res://data/tables/nations.json"

## nations.json 的 nations 数组原样保存。
var nations: Array = []
## id -> 条目，查表 O(1)。
var _by_id: Dictionary = {}


func load_from_file(path: String = DEFAULT_PATH) -> bool:
	var data := DataLoader.load_json(path)
	nations = data.get("nations", [])
	_by_id.clear()
	for n in nations:
		if typeof(n) != TYPE_DICTIONARY:
			continue
		var nid := str(n.get("id", ""))
		if nid == "":
			continue
		_by_id[nid] = n
	return not _by_id.is_empty()


func get_nation(id: String) -> Dictionary:
	if _by_id.has(id):
		return _by_id[id]
	return {}


func has_nation(id: String) -> bool:
	return _by_id.has(id)


func nation_count() -> int:
	return _by_id.size()


## 全部国家的 id，按 nations.json 里的顺序（UI 下拉用）。
func all_ids() -> Array[String]:
	var out: Array[String] = []
	for n in nations:
		out.append(str(n.get("id", "")))
	return out


## 某个事件会涨几点国情值（给界面/测试用；不实际加）。
func charge_for(nation_id: String, event: String) -> int:
	var n := get_nation(nation_id)
	if n.is_empty():
		return 0
	var total := 0
	for r in n.get("charge_rules", []):
		if typeof(r) == TYPE_DICTIONARY and str(r.get("event", "")) == event:
			total += int(r.get("value", 1))
	return total
