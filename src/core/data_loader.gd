class_name DataLoader
extends RefCounted

const DATA_DIR := "res://data/tables/"
const DECK_SIZE := 39
## 每张卡各自的上限写在 cards.json 的 "limit" 字段里，没写就用 Card.DEFAULT_LIMIT（4）。
## 这里保留常量只为兼容老调用点（tools / 测试里还会引用），实际校验走 per-card limit。
const MAX_SAME_CARD := Card.DEFAULT_LIMIT
## 当前语言（"zh_CN" / "en"）。settings.load() 通过 _sync_globals() 设置。
static var language: String = "zh_CN"
## KARDS 式国家限制（与 tools/card_lib.gd 的 NATIONS / ALLY_MAX 保持一致）。
const ALLY_MAX := 12
const NATIONS: Array[String] = ["mondstadt", "liyue", "inazuma", "sumeru",
	"fontaine", "natlan", "snezhnaya"]


static func load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("找不到数据文件:"+path)
		return {} 
	var text = FileAccess.get_file_as_string(path)
	if text.is_empty():
		push_error("数据文件为空："+path)
		return {}
	var data = JSON.parse_string(text)
	if typeof(data) != TYPE_DICTIONARY:
		push_error("JSON格式错误(顶层应是对象)："+path)
		return {}
	return data


## 读一张总部卡（hqs.json 里的一条）。找不到就返回空字典，调用方回落默认总部。
## **不改 load_deck 的签名** —— deck_test / battle_m2_test / opening_test 都在用它。
## 读 nations.json 的单条国家定义（找不到返回 {}）。
static func load_nation(nation_id: String, path: String = DATA_DIR + "nations.json") -> Dictionary:
	var data := load_json(path)
	for n in data.get("nations", []):
		if typeof(n) == TYPE_DICTIONARY and str(n.get("id", "")) == nation_id:
			return n
	return {}


static func load_hq(id: String, path: String = DATA_DIR + "hqs.json") -> Dictionary:
	var data := load_json(path)
	if data.is_empty():
		return {}
	for item in data.get("hqs", []):
		if typeof(item) != TYPE_DICTIONARY:
			continue
		if str(item.get("id", "")) == id:
			return _localized(item)
	return {}


## 从牌组文件里取它指定的总部 id。牌组没有 hq 字段时回落 hq_default。
static func load_deck_hq_id(path: String) -> String:
	var data := load_json(path)
	if data.is_empty():
		return "hq_default"
	var hid := str(data.get("hq", ""))
	return hid if hid != "" else "hq_default"


## 一步到位：牌组文件 → 总部卡字典。找不到就返回空字典（board 会回落 20 防默认总部）。
static func load_deck_hq(path: String) -> Dictionary:
	return load_hq(load_deck_hq_id(path))


static func load_cards(path: String = DATA_DIR + "cards.json") -> Array[Card]:
	var out: Array[Card] = []
	var data := load_json(path)
	if data.is_empty():
		return out
	for item in data.get("cards",[]):
		if typeof(item) != TYPE_DICTIONARY:
			push_error("cards.json里面有一条不是对象: "+path)
			continue
		# count = 这套牌组里放几份（缺省 1）。每份生成独立的 Card 对象，
		# 避免同一引用在多处被 erase/修改时互相影响。
		var copies: int = int(item.get("count", 1))
		if copies < 1:
			copies = 1
		for i in range(copies):
			out.append(Card.from_dict(item))
	return out


static func load_enemies(path: String = DATA_DIR + "enemies.json") -> Array[Unit]:
	var out: Array[Unit] = []
	var data := load_json(path)
	if data.is_empty():
		return out
	for item in data.get("enemies",[]):
		if typeof(item) != TYPE_DICTIONARY:
			push_error("enemies.json里面有一条不是对象: "+path)
			continue
		out.append(Unit.from_dict(_localized(item)))
	return out


## 英语模式下把 name -> name_en / desc -> desc_en（有 *_en 才替换；缺了回落中文）。
static func _localized(d: Dictionary) -> Dictionary:
	if language != "en":
		return d
	var out := d.duplicate()
	if str(out.get("name_en", "")) != "":
		out["name"] = out["name_en"]
	if str(out.get("desc_en", "")) != "":
		out["desc"] = out["desc_en"]
	return out


static func _card_catalog(path:String = DATA_DIR +"cards.json") -> Dictionary:
	var out:Dictionary = {}
	var data = load_json(path)
	for c in data.get("cards",[]):
		if typeof(c) != TYPE_DICTIONARY:
			push_error("cards.json里有一条不是对象："+path)
			continue
		out[str(c["id"])] = c
	return out


## 牌组的主国 id（没写 nation 字段就回落""）。
static func load_deck_nation(path: String) -> String:
	var data := load_json(path)
	return str(data.get("nation", ""))


static func load_deck(path:String) -> Array[Card]:
	var out:Array[Card] = []
	var data := load_json(path)
	if data.is_empty():return out
	if not data.has("cards"):
		push_error("未找到cards数组："+ path)
		return out
	var deck = data["cards"]
	if typeof(deck) != TYPE_ARRAY:
		push_error("cards不是数组："+ path)
		return out
	
	var catalog := _card_catalog()
	# KARDS 式国家限制（牌组文件写 nation / ally_nation 才生效；
	# 老牌组没写这两字段 → 不校验国家，保持向后兼容）。
	var main_nation := str(data.get("nation", ""))
	var ally_nation := str(data.get("ally_nation", ""))
	if main_nation != "" and not NATIONS.has(main_nation):
		push_error("牌组主国不合法:%s path:%s" % [main_nation, path])
		return out
	if ally_nation != "":
		if not NATIONS.has(ally_nation):
			push_error("牌组盟国不合法:%s path:%s" % [ally_nation, path])
			return out
		if ally_nation == main_nation:
			push_error("盟国不能和主国相同:%s path:%s" % [ally_nation, path])
			return out
	var ally_total:int = 0
	var sum:int = 0
	var cnt:Dictionary = {}
	
	for c in deck:
		if typeof(c) != TYPE_DICTIONARY:
			push_error("deck里面有一条不是对象"+path)
			return out
		var id:String = str(c["id"])
		var count:int = int(c["count"])
		if not catalog.has(id):
			push_error("加载到未知卡牌 id:%s path:%s"%[id,path])
			return out
		if count <= 0:
			push_error("卡牌数不合法 id:%s"%id)
			return out
		# 用 has() 判存在，别写 cnt.get(id,"") == "" —— 值本身就是 int 时
		# int == String 会抛「Invalid operands」，同 id 出现两次的牌组直接崩。
		if not cnt.has(id):
			cnt[id] = count
		else:
			cnt[id] += count
		sum += count
		# 每张卡各自的上限：cards.json 里写 "limit": N 就按 N 算，不写按默认 4。
		# 缺省值一定是 4 而不是「不限」—— 数据漏写字段不应该变成无限制。
		var limit:int = int(catalog[id].get("limit", Card.DEFAULT_LIMIT))
		if limit < 1:
			push_error("卡牌上限不合法 id:%s limit:%d"%[id,limit])
			return out
		if cnt[id] > limit:
			push_error("卡牌「%s」超出上限（%d 张，上限 %d）id:%s"%[
				str(catalog[id].get("name", id)), int(cnt[id]), limit, id])
			return out
		if sum > DECK_SIZE:
			push_error("卡组牌数超出上限")
			return out
		# 国家归属：卡必须属于主国或盟国；盟国卡合计不超过 ALLY_MAX。
		if main_nation != "":
			var nat := str(catalog[id].get("nation", ""))
			# 无国籍卡（nation == "none"）任何国家都可以带 —— 这是用户明确要求的
			# 「国家元素不明显的归为无国籍，所有国家均可调用」。之前漏掉这一条，
			# 于是 41 张无国籍卡在构筑器和校验里对所有主国都是「不在主国/盟国里」，
			# 实际上等于永远进不了任何牌组。
			if nat != "none" and nat != main_nation and nat != ally_nation:
				push_error("卡牌「%s」属于%s，不在主国%s/盟国%s里 path:%s" % [
					str(catalog[id].get("name", id)), nat, main_nation,
					ally_nation if ally_nation != "" else "（无）", path])
				return out
			if ally_nation != "" and nat == ally_nation:
				ally_total += count
	if sum != DECK_SIZE:
		push_error("牌库不足: 当前%d张"%sum)
		return out
	if ally_nation != "" and ally_total > ALLY_MAX:
		push_error("盟国卡最多%d张（当前%d张）path:%s" % [ALLY_MAX, ally_total, path])
		return out
	for c in deck:
		var count:int = int(c["count"])
		var id:String = str(c["id"])
		for i in range(count):
			out.append(Card.from_dict(catalog[id]))
	return out
