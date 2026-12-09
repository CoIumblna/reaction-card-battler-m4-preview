# 任务卡：docs/implementation-tasks.md 第 6 节（要写什么 / 用什么手段 / 怎么验收）
class_name ReactionTable
extends RefCounted
## 【你的任务】加载 data/reactions.json 并支持查表
## 设计问题先想清楚：查表时"火打水"和"水打火"算不算同一个？（见 docs/element-reactions.md）

var reactions: Dictionary = {}
## 异化 / 升级反应段（2026-12-10 用户需求：星烁 + 月耀）。
##
## 键 = **基础反应**的元素配对键（`Element.pair_key` 的结果）—— 这正是「同键升级」的语义：
## 同一对元素在「有对应祝福」时产生更强效果，没有时仍是七圣召唤基础反应。
## 条目里用 "tier" 标明属于哪一支（"lunar" / "stellar"）。
##
## 【为什么单独开一段，而不是直接改 reactions】
## reactions 是七圣召唤基础表：19 条被 tests/data_test.gd 断言条数、被 AI 的目标评分
## （ai_brain._threat）直接读。升级版只有在「拥有祝福」时才生效，混进同一段等于
## 让所有对局都变成强化版 —— 那不是升级，是给全场反应加数值。
## 平行段 + 查表回落可以同时保留两条时间线，且老代码零改动。
var tiered: Dictionary = {}
## 祝福载体声明（`blessings` 段）：哪一份祝福由哪些**词条 / 常态特效**代表。
## 键 = tier id（"lunar" / "stellar"），值 = {name, keywords, abilities, note}。
##
## 【为什么祝福要写在数据里而不是硬编码到 Unit】
## 「谁拥有月兆」是内容决定的事（今天是哥伦比娅的「月之领域」，
## 明天可能还有别的角色/场地/指令卡给同一份祝福）。硬编码一个卡 id 到 core 里，
## 以后每加一个载体就要改代码；写成 abilities / keywords 列表，加载体只改数据。
var blessings: Dictionary = {}


func load_from_file(path: String) -> bool:
	var d = DataLoader.load_json(path)
	if typeof(d) != TYPE_DICTIONARY:
		return false
	var getr = d.get("reactions",{})
	if typeof(getr) != TYPE_DICTIONARY or getr.is_empty():
		return false
	reactions = getr
	# tiered / blessings 都是可选的：老数据文件没有这两段时保持空表，
	# get_reaction_tiered 全部回落，行为与改动前完全一致。
	var t = d.get("tiered", {})
	tiered = t if typeof(t) == TYPE_DICTIONARY else {}
	var b = d.get("blessings", {})
	blessings = b if typeof(b) == TYPE_DICTIONARY else {}
	return true


## 这个单位带着哪一份祝福（"" = 没有）。
##
## 判定顺序：
##   ① 单位自己的 reaction_tier 字段（存档 / 测试 / 脚本直接设置，最直接）；
##   ② blessings 段声明的 keywords（卡面词条，如 "lunar" / "stellar"）；
##   ③ blessings 段声明的 abilities（常态特效 id，如哥伦比娅的「月之领域」lk_g085_0）。
## 三条都没有就返回 ""，调用方回落到基础反应。
##
## 【为什么按 abilities 而不是按卡 id】见 blessings 的注释：载体是内容，加载体不该改代码。
## 参数是 Variant 而不是 Unit：本表是纯数据层，工具脚本可能拿一个最小 dict 来问，
## 不应该为了这一个函数把 ReactionTable 和 Unit 绑死。
func blessing_of(unit) -> String:
	if unit == null:
		return ""
	var own := ""
	var kws: Array = []
	var abis: Array = []
	if unit is Dictionary:
		own = str(unit.get("reaction_tier", ""))
		kws = unit.get("keywords", [])
		abis = unit.get("abilities", [])
	else:
		own = str(unit.get("reaction_tier"))
		kws = unit.get("keywords")
		abis = unit.get("abilities")
	if own != "":
		return own
	for tier_id in blessings:
		var spec = blessings[tier_id]
		if typeof(spec) != TYPE_DICTIONARY:
			continue
		for k in spec.get("keywords", []):
			if kws.has(str(k)):
				return str(tier_id)
		for a in spec.get("abilities", []):
			if abis.has(str(a)):
				return str(tier_id)
	return ""


func blessing_count() -> int:
	return blessings.size()


func get_reaction(a: String, b: String) -> Dictionary:
	var key:String = Element.pair_key(a,b)
	return reactions.get(key,{})


## 按档位查反应：有该档的升级版就返回升级版，否则**原样回落** get_reaction（老行为不变）。
##
## 三种命中顺序：
##   ① `<tier>:<pair>` 显式分档键 —— 同一对元素将来若同时有月曜版和星烁版
##      （例如将来官方给风+冰也出了月曜版），光靠 pair 键会互相覆盖，先找这条；
##   ② `<pair>` 同键升级 —— 当前 5 条都走这里，但必须核对条目里的 tier 字段，
##      否则「星烁祝福」拿着月感电的键会误命中；
##   ③ 都没有 → 回落基础反应。
func get_reaction_tiered(a: String, b: String, tier: String = "") -> Dictionary:
	if tier == "":
		return get_reaction(a, b)
	var key: String = Element.pair_key(a, b)
	if key == "":
		return {}
	var hit: Dictionary = tiered.get("%s:%s" % [tier, key], {})
	if not hit.is_empty():
		return hit
	hit = tiered.get(key, {})
	if not hit.is_empty() and str(hit.get("tier", "")) == tier:
		return hit
	return get_reaction(a, b)


## 这一对元素在该档位下是否真的有「升级版」条目（不是回落来的基础版）。
## 用途：Battle._reaction_tiers 合成候选档位后，Damage 用这个函数判断
## 「这一对元素在这个档位下真的有升级版条目」—— 星烁祝福不该让「火+水」也变成升级版，
## 那种「有祝福就全体加伤」是不对的。
func has_reaction_tiered(a: String, b: String, tier: String) -> bool:
	if tier == "":
		return false
	var key: String = Element.pair_key(a, b)
	if key == "":
		return false
	if tiered.has("%s:%s" % [tier, key]):
		return true
	var hit: Dictionary = tiered.get(key, {})
	return not hit.is_empty() and str(hit.get("tier", "")) == tier


func has_reaction(a: String, b: String) -> bool:
	return not get_reaction(a,b).is_empty()


func reaction_count() -> int:
	return reactions.size()


func tiered_count() -> int:
	return tiered.size()
