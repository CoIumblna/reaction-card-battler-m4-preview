class_name CardLib
extends RefCounted
## 卡牌数据的「唯一格式入口」：读、校验、序列化、写回。
##
## 为什么要单独一个文件：
##   以前格式知识散在 tools/add_unit_card.gd 里（KEY_ORDER / _dump / _card_line），
##   再写一个图形工具就会复制第二份 —— 两份迟早不一致，diff 会冒出无意义改动。
##   现在 CLI 工具和图形工具都调这里，改格式只改一处。
##
## 【2026-12-02 扩展】从「只认识 cards.json」升级成「认识任意 JSON 表」：
##   所有行级手术函数都多了一个 `array_key` 参数（默认 "cards"），
##   所以 data/tables/keywords.json 这类新表可以直接复用同一套插入/替换/删除逻辑，
##   不用再写一份 JSON 手术代码。旧函数名全部保留且行为不变（薄包装）。
##
## 设计要点（很重要，别改）：
##   1. cards.json 的约定是「一张卡占一行」。写回时**不重新序列化整份文件**，
##      只做行级手术（插入 / 替换 / 删除那一块），其它字节不变。
##      原因：现有文件里指令卡的键顺序并不统一（`guard` 是 power 在前，
##      `fire_bolt` 是 target 在前），整份重排会给没动过的卡造出 diff。
##   2. 数值：整数值的 float 必须写成 `3` 而不是 `3.0`，否则每次保存都是假 diff。
##   3. 写完一定要重新解析一遍自检（条数 + 目标 id），失败就报错让用户回滚。

const CARDS_PATH := "res://data/tables/cards.json"
const KEYWORDS_PATH := "res://data/tables/keywords.json"
const ENEMIES_PATH := "res://data/tables/enemies.json"
const ELEMENTS_PATH := "res://data/tables/elements.json"
const HQS_PATH := "res://data/tables/hqs.json"
const EFFECTS_PATH := "res://data/tables/effects.json"

## 牌组文件（「谁在用」扫描要用）。加一个新牌组 = 这里加一行。
const DECK_PATHS: Array[String] = [
	"res://data/decks/player_deck.json",
	"res://data/decks/enemy_deck.json",
]

## 牌组目录（新建/复制牌组时动态扫这里的 *.json）
const DECKS_DIR := "res://data/decks/"

## 一个卡组的构成：1 张总部卡 + 39 张普通卡（总部不进牌库、不占 count）。
const DECK_SIZE := 39
## KARDS 式国家限制：主国不限张数，盟国最多 12 张，总部必须是主国专属总部。
const ALLY_MAX := 12
const NATIONS: Array[String] = ["mondstadt", "liyue", "inazuma", "sumeru",
	"fontaine", "natlan", "snezhnaya"]
const NATION_NAMES := {
	"mondstadt": "蒙德", "liyue": "璃月", "inazuma": "稻妻",
	"sumeru": "须弥", "fontaine": "枫丹", "natlan": "纳塔",
	"snezhnaya": "至冬",
}
## 国家 → 徽章图（原神七国徽章，assets/ui/nation/<nation>.png）
const NATION_BADGE_DIR := "res://assets/ui/nation/"

## 卡牌可选元素：**只有 6 个基础元素**。
## v3 起复合元素 id（electro_charged / frozen）已经整个删掉了 ——
## 感电/冻结改成「两槽共存 + 挂状态」表达，见 docs/element-reactions-v3.md。
## 造卡程序的下拉框、CLI 的 --element 校验都用这份清单。
const ELEMENTS: Array[String] = [
	"none", "fire", "water", "lightning", "ice", "wind", "geo", "dendro",
]

## 与 tools/validate_data.gd 的 KNOWN_UNIT_CLASSES 保持一致；"" = 未标注
const UNIT_CLASSES: Array[String] = ["", "infantry", "tank", "artillery", "fighter", "bomber"]

## 与 tools/validate_data.gd 的 KNOWN_KEYWORDS 保持一致。
## 【注意】这只当**兜底清单**用：真正的词条目录在 data/tables/keywords.json，
## 由 tools/keyword_catalog.gd 读写。文件不在时才回落到这里。
const KEYWORDS: Array[String] = ["blitz", "guard"]

## 指令卡的种类。与 tools/validate_data.gd 的 KNOWN_CARD_KINDS 保持一致。
## 【改这里时必须同步 validate_data.gd 与 battle.gd 的 play_card 分支】
const CARD_KINDS: Array[String] = ["damage", "shield", "heal", "draw", "buff", "energy"]

## 指令卡可以指向谁。damage 打敌方、shield/heal 加自己。
const TARGETS: Array[String] = ["enemy", "self"]

const DEFAULT_COUNT := 4
const DEFAULT_OPERATION_COST := 1
## 每张卡在牌组里的默认上限（张）。cards.json 里写 "limit": N 就按 N 算，不写按这个。
## 与 src/core/card.gd 的 Card.DEFAULT_LIMIT 保持一致。
const DEFAULT_LIMIT := 4

## 新单位卡写回时的键顺序。跟现有单位卡的样子保持一致：
##   { "id": "tank", "name": "坦克", "type": "unit", "cost": 4, "element": "none",
##     "attack": 4, "defense": 5, "operation_cost": 1, "unit_class": "tank", "count": 4 }
const KEY_ORDER: Array[String] = [
	"id", "name", "type", "cost", "element",
	"attack", "defense", "operation_cost", "unit_class",
	"kind", "power", "aura_amount", "target", "keywords", "abilities", "limit", "count",
]

## 词条（keywords.json 的一项）的键顺序
const KEYWORD_KEY_ORDER: Array[String] = ["id", "name", "desc", "implemented"]

## 敌人（enemies.json 的一项）的键顺序
const ENEMY_KEY_ORDER: Array[String] = ["id", "name", "hp", "attack", "immunities"]

## 元素（elements.json 的一项）的键顺序
const ELEMENT_KEY_ORDER: Array[String] = ["id", "name", "kind", "duration"]

## 总部卡（hqs.json 的一项）的键顺序
## 总部不是普通卡：没有 cost/count/limit，开局自动部署、不进牌库。
const HQ_KEY_ORDER: Array[String] = ["id", "name", "type", "element", "defense", "abilities", "desc"]

## 常态特效（effects.json 的一项）的键顺序
## 三个维度：trigger（什么时候）× scope（对谁）× kind（干什么），
## 再加若干扁平参数。见 data/tables/effects.json 的 _field_help。
const EFFECT_KEY_ORDER: Array[String] = [
	"id", "name", "desc", "trigger", "scope", "kind",
	"stat", "value", "value_defense", "card_id", "cost",
	"once", "once_per_turn", "condition", "implemented", "src",
]

## 特效的合法触发时机 / 作用域 / 效果种类。
## 这三张表是**数据契约**：effects.json 里写了这里没有的值，validate_data 会报错，
## src/core 的 EffectEngine 也只认这些。加新的一种 = 三处一起加
## （这里 + src/core/effect_engine.gd 的 match 分支 + 文档）。
const EFFECT_TRIGGERS: Array[String] = [
	"passive", "on_deploy", "on_enter_front", "on_attack", "on_damaged",
	"on_destroyed", "on_enemy_order", "turn_start", "turn_end", "active",
	# 反制牌的触发时机（枫丹 type=counter 专用，由 counter_cond 细化）
	"counter",
]
const EFFECT_SCOPES: Array[String] = [
	"self", "adjacent_friendly", "all_friendly", "all_enemy",
	"enemy_unit", "enemy_hq", "friendly_hq",
	# 单目标友军（治疗 / 护盾 / 强化类指令与技能用这个；all_friendly 是全体）
	"friendly_unit", "ally_unit",
]
const EFFECT_KINDS: Array[String] = [
	"stat_mod", "reduce_damage", "deny_draw", "damage", "heal",
	"draw", "add_card", "no_counter", "forbid_move", "shield",
	# 2026-12-04 卡池扩容新增：压制 / 补给 / 弃牌 / 逼退 / 处决 / 召唤
	"suppress", "ramp", "mill", "bounce", "execute", "splash", "summon",
	# 七国流派落地新增（2026-12-06）：重嶂 / 封印 / 辩护 / 立案 / 判决 / 献祭 /
	# 重置行动 / 烟幕 / 顿悟 / 虚空调取 / 因论推演 / 还魂诗
	"bulwark", "seal", "advocate", "mark", "verdict", "sacrifice",
	"reset_action", "smoke", "insight", "akasha", "tutor_high", "resurrect",
	"recall", "swap_hand", "tutor_type",
	# 2026-12-06 P7/P8：夜魂 / 制式装备 / 先遣情报
	"nightsoul", "equip", "intel_pick",
	"taunt", "drain", "element_shift", "aura_drain", "chain", "mirror",
	"steal_buff", "purge", "siphon", "reflect", "push_back", "blood_pact",
]

const EFFECT_TRIGGER_NAMES := {
	"counter": "反制",
	"passive": "常驻",
	"on_deploy": "部署时",
	"on_enter_front": "进入前线时",
	"on_attack": "攻击时",
	"on_damaged": "受伤时",
	"on_destroyed": "被消灭时",
	"on_enemy_order": "敌方打指令时",
	"turn_start": "回合开始",
	"turn_end": "回合结束",
	"active": "主动技能",
}

const EFFECT_SCOPE_NAMES := {
	"self": "自己",
	"adjacent_friendly": "相邻友军",
	"all_friendly": "全体友军",
	"all_enemy": "全体敌军",
	"enemy_unit": "敌方单个单位",
	"enemy_hq": "敌方总部",
	"friendly_hq": "我方总部",
}

const EFFECT_KIND_NAMES := {
	"stat_mod": "攻防加减",
	"reduce_damage": "减伤",
	"deny_draw": "禁止抽牌",
	"damage": "造成伤害",
	"heal": "治疗",
	"draw": "抽牌",
	"add_card": "加卡入手牌",
	"no_counter": "不承受反击",
	"forbid_move": "不能移动",
	"shield": "护盾",
	"suppress": "压制",
	"ramp": "加指挥点",
	"mill": "磨牌库",
	"bounce": "逼退",
	"execute": "处决",
	"splash": "穿透伤害",
	"summon": "召唤",
	"bulwark": "重嶂",
	"seal": "封印",
	"advocate": "辩护",
	"mark": "立案",
	"verdict": "判决",
	"sacrifice": "献祭",
	"reset_action": "重置行动",
	"smoke": "烟幕",
	"insight": "洞察",
	"akasha": "虚空调取",
	"tutor_high": "定向抽高费",
	"resurrect": "复活",
	"recall": "回手",
	"swap_hand": "换手牌",
	"tutor_type": "定向检索",
	"nightsoul": "夜魂",
	"equip": "装备",
	"intel_pick": "情报截取",
	"taunt": "守域",
	"drain": "汲取",
	"element_shift": "元素染色",
	"aura_drain": "元素汲取",
	"chain": "连锁",
	"mirror": "镜像复制",
	"steal_buff": "夺取增益",
	"purge": "净化",
	"siphon": "抽取指挥点",
	"reflect": "镜反",
	"push_back": "爆裂击退",
	"blood_pact": "血契",
}

## 元素种类（elements.json 的 kind 字段）—— 现在只有基础元素
const ELEMENT_KINDS: Array[String] = ["base"]

## 敌人可以有 auras（固有元素盾），槽的元素必须是六基础元素
const AURA_ELEMENTS: Array[String] = ["fire", "water", "lightning", "ice", "wind", "geo", "dendro"]

const UNIT_CLASS_NAMES := {
	"": "未标注",
	"infantry": "步兵",
	"tank": "坦克",
	"artillery": "炮兵",
	"fighter": "战斗机",
	"bomber": "轰炸机",
}

## 稀有度：KARDS 规则 —— 同名卡能带几张由它决定。
## 字符串必须与 cards.json 的 rarity 字段、UiText 的 rarity_* 一致。
const RARITY_ORDER := ["standard", "limited", "special", "elite"]
const RARITY_LIMITS := {"standard": 4, "limited": 3, "special": 2, "elite": 1}
const RARITY_NAMES := {
	"standard": "标准",
	"limited": "限定",
	"special": "特殊",
	"elite": "精英",
}

const KEYWORD_NAMES := {
	"blitz": "闪击",
	"guard": "护卫",
}

const CARD_KIND_NAMES := {
	"damage": "伤害",
	"shield": "护盾",
	"heal": "治疗",
	"draw": "抽牌",
	"buff": "强化",
	"energy": "充能",
}

const TARGET_NAMES := {
	"enemy": "敌方",
	"self": "己方",
}


# ================================================================ 读

## 读 cards.json。
## 返回 { ok: bool, error: String, text: String, data: Dictionary, cards: Array }
static func read(path: String = CARDS_PATH) -> Dictionary:
	var out := read_table(path, "cards")
	out["cards"] = out["entries"]
	return out


## 读任意「顶层对象 + 一个数组成员」的 JSON 表。
## 返回 { ok, error, text, data, entries }
static func read_table(path: String, array_key: String) -> Dictionary:
	var out := {"ok": false, "error": "", "text": "", "data": {}, "entries": []}
	if not FileAccess.file_exists(path):
		out["error"] = "找不到数据文件：" + path
		return out
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		out["error"] = "数据文件是空的：" + path
		return out
	var data = JSON.parse_string(text)
	if typeof(data) != TYPE_DICTIONARY:
		out["error"] = "解析失败（顶层必须是对象，检查逗号/引号/BOM）：" + path
		return out
	var entries = data.get(array_key, [])
	if typeof(entries) != TYPE_ARRAY:
		out["error"] = "%s 字段不是数组：%s" % [array_key, path]
		return out
	out["ok"] = true
	out["text"] = text
	out["data"] = data
	out["entries"] = entries
	return out


## 从 cards 数组里按 id 找卡；找不到返回空字典
static func find_card(cards: Array, id: String) -> Dictionary:
	return find_entry(cards, id)


## 在任意条目数组里按 id 找一项；找不到返回空字典
static func find_entry(entries: Array, id: String) -> Dictionary:
	for c in entries:
		if typeof(c) == TYPE_DICTIONARY and str(c.get("id", "")) == id:
			return c
	return {}


static func collect_ids(cards: Array) -> Array[String]:
	var out: Array[String] = []
	for c in cards:
		if typeof(c) == TYPE_DICTIONARY:
			out.append(str(c.get("id", "")))
	return out


# ================================================================ 词条目录

## 读 data/tables/keywords.json 的 keywords 数组（读失败时回落成空数组）。
## 为什么放这里而不是单独一个文件：它是「卡牌格式的一部分」——
## cards.json 的 keywords 字段引用的 id 就在这张表里，两者必须同一处维护假不了。
static func keyword_catalog() -> Array:
	var r := read_table(KEYWORDS_PATH, "keywords")
	return r["entries"] if bool(r["ok"]) else []


## 词条 id → 显示名。表里没有就回落到内置 KEYWORD_NAMES，再没有就返回 id 本身。
## （CardView 将来该调这个，而不是直接读 KEYWORD_NAMES —— 但 src/ui 归学员写，见 README 的待办。）
## 稀有度 id → 中文名（KARDS 的 4/3/2/1 张规则就挂在稀有度上）。
## 制作器与牌组构筑器都用这个，别各写一份。
static func rarity_name(id: String) -> String:
	return str(RARITY_NAMES.get(id, id if id != "" else ""))


static func keyword_name(id: String) -> String:
	# heavy_armor:1 / heavy_armor:2 这种带档位的词条：查基名，再把档位接在后面。
	# 规则：不带档位的词条原样返回名字；带档位的显示成「重甲 1」。
	var parts: PackedStringArray = id.split(":")
	var base: String = parts[0]
	var tier: String = parts[1] if parts.size() > 1 else ""
	for kw in keyword_catalog():
		if typeof(kw) == TYPE_DICTIONARY and str(kw.get("id", "")) == base:
			var nm := str(kw.get("name", ""))
			if DataLoader.language == "en" and str(kw.get("name_en", "")) != "":
				nm = str(kw.get("name_en", ""))
			if nm != "":
				return nm + (" " + tier if tier != "" else "")
	var fallback := str(KEYWORD_NAMES.get(base, base))
	return fallback + (" " + tier if tier != "" else "")


## 当前合法的词条 id 清单（给校验用）。表不存在时回落成内置 KEYWORDS。
static func known_keyword_ids() -> Array[String]:
	var out: Array[String] = []
	for kw in keyword_catalog():
		if typeof(kw) == TYPE_DICTIONARY:
			var id := str(kw.get("id", ""))
			if id != "":
				out.append(id)
	if out.is_empty():
		for k in KEYWORDS:
			out.append(k)
	return out


## 词条的完整说明（作者看的那句话）。
static func keyword_desc(id: String) -> String:
	for kw in keyword_catalog():
		if typeof(kw) == TYPE_DICTIONARY and str(kw.get("id", "")) == id:
			if DataLoader.language == "en" and str(kw.get("desc_en", "")) != "":
				return str(kw.get("desc_en", ""))
			return str(kw.get("desc", ""))
	return ""


## 这个词条代码到底认不认（implemented 字段）。表里没有就当 false。
static func keyword_implemented(id: String) -> bool:
	for kw in keyword_catalog():
		if typeof(kw) == TYPE_DICTIONARY and str(kw.get("id", "")) == id:
			return bool(kw.get("implemented", false))
	return false


# ================================================================ 校验

## 校验一张卡（按 type 分派）。返回问题列表，空数组 = 合法。
## 图形工具用这个；它内部按 type 调 validate_unit / validate_order。
static func validate_card(card: Dictionary, taken_ids: Array = []) -> Array[String]:
	match str(card.get("type", "")):
		"unit":
			return validate_unit(card, taken_ids)
		"order":
			return validate_order(card, taken_ids)
		"field":
			return validate_field(card, taken_ids)
		_:
			var errs := _validate_common(card, taken_ids)
			errs.append("type 必须是 unit 或 order（实际 %s）" % str(card.get("type", "")))
			return errs


## id / 名字 / cost / count / limit / element 这些**所有卡都共用**的检查。
## 抽出来是为了「加一种新卡型」时不用把这几条再抄一遍。
static func _validate_common(card: Dictionary, taken_ids: Array) -> Array[String]:
	var errs: Array[String] = []

	var id := str(card.get("id", "")).strip_edges()
	if id == "":
		errs.append("id 不能为空")
	elif not id.is_valid_identifier():
		errs.append("id 只能用字母/数字/下划线，且不能以数字开头：" + id)
	elif id != id.to_lower():
		errs.append("id 必须全小写：" + id)
	elif taken_ids.has(id):
		errs.append("id 已存在：" + id + "（改个 id，或先删除旧卡）")

	if str(card.get("name", "")).strip_edges() == "":
		errs.append("名字不能为空")

	var cost := int(card.get("cost", 0))
	if cost < 1:
		errs.append("cost 必须 >= 1（实际 %d）" % cost)
	elif cost > 12:
		errs.append("cost 太大了（> 12，能量上限是 12）：%d" % cost)

	var element := str(card.get("element", "none"))
	# 合法元素清单来自 data/tables/elements.json（元素页加一条，卡牌页立刻能选）。
	# 表不存在时回落成内置 ELEMENTS 常量。
	var allowed_elements := known_element_ids()
	allowed_elements.insert(0, "none")
	if not allowed_elements.has(element):
		errs.append("未知元素：" + element + "（允许：" + "、".join(allowed_elements) + "）")

	var count := int(card.get("count", 0))
	if count < 1:
		errs.append("count 必须 >= 1（实际 %d）" % count)

	# 每张卡各自的上限：cards.json 写 "limit": N 就按 N 算，不写按默认 4。
	# count 不能超过这张卡自己的 limit。
	var limit := int(card.get("limit", DEFAULT_LIMIT))
	if limit < 1:
		errs.append("limit 必须 >= 1（实际 %d）" % limit)
	elif count > limit:
		errs.append("count(%d) 不能超过这张卡的 limit(%d)" % [count, limit])

	# 稀有度决定同名上限（KARDS：标准 4 / 限定 3 / 特殊 2 / 精英 1）。
	# 两条都要满足：limit 与 rarity 一致，否则改数据的人分不清谁说了算。
	var rarity := str(card.get("rarity", ""))
	if rarity != "":
		if not RARITY_NAMES.has(rarity):
			errs.append("未知稀有度：" + rarity + "（允许：" + "、".join(RARITY_ORDER) + "）")
		else:
			var want: int = RARITY_LIMITS.get(rarity, 4)
			if limit != want:
				errs.append("稀有度 %s 对应的 limit 必须是 %d（实际 %d）"
					% [RARITY_NAMES[rarity], want, limit])

	return errs


## 校验一张单位卡。返回问题列表，空数组 = 合法。
## taken_ids：已存在的 id（保存「新卡」时用来查重；保存旧卡时要把自己的 id 排除掉）
static func validate_unit(card: Dictionary, taken_ids: Array = []) -> Array[String]:
	var errs := _validate_common(card, taken_ids)

	if str(card.get("type", "")) != "unit":
		errs.append("type 必须是 unit")

	var attack := int(card.get("attack", 0))
	if attack < 0:
		errs.append("attack 必须 >= 0（实际 %d）" % attack)

	var defense := int(card.get("defense", 0))
	if defense < 1:
		errs.append("defense 必须 >= 1（防御 <= 0 的单位一上场就死）")

	var op := int(card.get("operation_cost", DEFAULT_OPERATION_COST))
	if op < 0:
		errs.append("operation_cost 不能为负（实际 %d）" % op)

	var cls := str(card.get("unit_class", ""))
	if not UNIT_CLASSES.has(cls):
		errs.append("未知兵科：" + cls)

	var kws: Variant = card.get("keywords", [])
	if typeof(kws) != TYPE_ARRAY:
		errs.append("keywords 必须是数组")
	else:
		# 合法词条清单来自 data/tables/keywords.json（在制作工具的词条页直接加一条，
		# 单位卡这边立刻就能选到）。表不存在时才回落到内置 KEYWORDS。
		var allowed := known_keyword_ids()
		for kw in kws:
			if not allowed.has(str(kw)):
				errs.append("未知关键词：" + str(kw) + "（允许：" + "、".join(allowed) + "）")

	# abilities：单位卡的「常态特效 / 触发式特效」id 列表，见 data/tables/effects.json。
	# 与 keywords 分开：keywords 是全局共享的战斗词条（闪击/护卫），
	# abilities 是这张卡自带的、可以带数值的特效（重甲1、进前线打3、回合开始回血…）。
	if card.has("abilities"):
		var abs: Variant = card.get("abilities")
		if typeof(abs) != TYPE_ARRAY:
			errs.append("abilities 必须是数组")
		else:
			var allowed_eff := known_effect_ids()
			for ab in abs:
				if not allowed_eff.has(str(ab)):
					errs.append("未知特效：" + str(ab) + "（允许：" + "、".join(allowed_eff) + "）")

	return errs


## 校验一张指令卡（type = "order"）。
## 指令卡不占场面、不进棋盘，所以没有 attack/defense/unit_class/operation_cost；
## 它有的是 kind（damage/shield/heal）+ power（效果值）+ target（打谁/给谁）。
static func validate_order(card: Dictionary, taken_ids: Array = []) -> Array[String]:
	var errs := _validate_common(card, taken_ids)

	if str(card.get("type", "")) != "order":
		errs.append("type 必须是 order")

	var kind := str(card.get("kind", ""))
	if not CARD_KINDS.has(kind):
		errs.append("未知指令种类 kind：" + kind + "（允许：" + "、".join(CARD_KINDS) + "）")

	var power := int(card.get("power", 0))
	if power < 0:
		errs.append("power 必须 >= 0（实际 %d）" % power)

	var target := str(card.get("target", ""))
	if not TARGETS.has(target):
		errs.append("未知目标 target：" + target + "（允许：" + "、".join(TARGETS) + "）")

	# aura_amount 是可选字段：写了就必须是 >= 0 的数字，没写就等于 1.0
	if card.has("aura_amount"):
		var amt: Variant = card.get("aura_amount")
		if typeof(amt) != TYPE_FLOAT and typeof(amt) != TYPE_INT:
			errs.append("aura_amount 必须是数字")
		elif float(amt) < 0.0:
			errs.append("aura_amount 不能为负（实际 %s）" % str(amt))

	return errs


## 校验一张场地牌（type == "field"）：
## 场地 = 「铺在场上的持续效果」，必需字段 duration（>=1），abilities 指向 effects.json。
## 每方最多 FIELD_SLOTS(4) 个，上限写在 core（battle.gd），这里校验数据侧的合理性。
static func validate_field(card: Dictionary, taken_ids: Array = []) -> Array[String]:
	var errs := _validate_common(card, taken_ids)
	if str(card.get("type", "")) != "field":
		errs.append("type 必须是 field")
	var dur := int(card.get("duration", 0))
	if dur < 1:
		errs.append("场地必须带 duration（持续回合数，>=1）")
	elif dur > 5:
		errs.append("duration 太长（>5 回合，场地应该是短窗口）：%d" % dur)
	var ab: Array = card.get("abilities", [])
	if ab.is_empty():
		errs.append("场地必须带至少一条特效（abilities）")
	var known := known_effect_ids()
	for eid in ab:
		if not known.has(str(eid)):
			errs.append("abilities 引用了不存在的特效：" + str(eid))
	return errs


## 校验一条词条（keywords.json 的一项）。
## 词条不是卡：没有 cost / count / limit / element，只有 id / name / desc / implemented。
## 这里的规则刻意比卡松（不查表内引用），因为词条表是「谁在用」的反向来源：
## cards.json 的 keywords 字段引用这里的 id，而不是反过来。
static func validate_keyword(entry: Dictionary, taken_ids: Array = []) -> Array[String]:
	var errs: Array[String] = []

	var id := str(entry.get("id", "")).strip_edges()
	if id == "":
		errs.append("id 不能为空")
	elif not id.is_valid_identifier():
		errs.append("id 只能用字母/数字/下划线，且不能以数字开头：" + id)
	elif id != id.to_lower():
		errs.append("id 必须全小写：" + id)
	elif taken_ids.has(id):
		errs.append("id 已存在：" + id + "（改个 id，或先删除旧词条）")

	if str(entry.get("name", "")).strip_edges() == "":
		errs.append("显示名不能为空（卡面上要显示它）")

	if entry.has("implemented") and typeof(entry.get("implemented")) != TYPE_BOOL:
		errs.append("implemented 必须是 true / false")

	return errs


## 造一条「空白词条」
static func blank_keyword(id: String = "new_keyword") -> Dictionary:
	var entry := {}
	entry["id"] = id
	entry["name"] = "新词条"
	entry["desc"] = ""
	entry["implemented"] = false
	return entry


## 校验一个敌人（enemies.json 的一项）。
## 敌人的字段比卡少，但它有两个卡没有的东西：
##   · immunities  静态免疫（永久、不触发反应）
##   · auras       固有元素盾（§42 M3.6b 的机制，每槽 {element, amount, duration, innate}）
static func validate_enemy(entry: Dictionary, taken_ids: Array = []) -> Array[String]:
	var errs: Array[String] = []

	var id := str(entry.get("id", "")).strip_edges()
	if id == "":
		errs.append("id 不能为空")
	elif not id.is_valid_identifier():
		errs.append("id 只能用字母/数字/下划线，且不能以数字开头：" + id)
	elif id != id.to_lower():
		errs.append("id 必须全小写：" + id)
	elif taken_ids.has(id):
		errs.append("id 已存在：" + id + "（改个 id，或先删除旧敌人）")

	if str(entry.get("name", "")).strip_edges() == "":
		errs.append("名字不能为空")

	if not entry.has("hp"):
		errs.append("缺 hp")
	elif typeof(entry.get("hp")) != TYPE_INT and typeof(entry.get("hp")) != TYPE_FLOAT:
		errs.append("hp 必须是整数")
	elif int(entry.get("hp")) <= 0:
		errs.append("hp 必须 > 0（实际 %s）" % str(entry.get("hp")))

	if not entry.has("attack"):
		errs.append("缺 attack")
	elif typeof(entry.get("attack")) != TYPE_INT and typeof(entry.get("attack")) != TYPE_FLOAT:
		errs.append("attack 必须是整数")
	elif int(entry.get("attack")) < 0:
		errs.append("attack 不能为负（实际 %s）" % str(entry.get("attack")))

	# immunities：元素 id 数组（空数组必须写，别省）
	var imm: Variant = entry.get("immunities", [])
	if typeof(imm) != TYPE_ARRAY:
		errs.append("immunities 必须是数组（没有就写 []）")
	else:
		var allowed := known_element_ids()
		for e in imm:
			if not allowed.has(str(e)):
				errs.append("immunities 里有未知元素：" + str(e) + "（允许：" + "、".join(allowed) + "）")

	# auras：固有元素盾的槽列表。没有就整个键不写。
	if entry.has("auras"):
		var auras: Variant = entry.get("auras")
		if typeof(auras) != TYPE_ARRAY:
			errs.append("auras 必须是数组")
		else:
			for i in range(auras.size()):
				var a: Variant = auras[i]
				if typeof(a) != TYPE_DICTIONARY:
					errs.append("auras[%d] 必须是对象 {element, amount, duration}" % i)
					continue
				var ae := str(a.get("element", ""))
				if not AURA_ELEMENTS.has(ae):
					errs.append("auras[%d].element 必须是六基础元素之一（实际 %s）" % [i, ae])
				var amt: Variant = a.get("amount", 0.0)
				if typeof(amt) != TYPE_FLOAT and typeof(amt) != TYPE_INT:
					errs.append("auras[%d].amount 必须是数字" % i)
				elif float(amt) <= 0.0:
					errs.append("auras[%d].amount 必须 > 0（实际 %s）" % [i, str(amt)])
				if a.has("implemented") and typeof(a.get("implemented")) != TYPE_BOOL:
					errs.append("auras[%d].implemented 必须是 true / false" % i)

	return errs


## 造一个「空白敌人」
static func blank_enemy(id: String = "new_enemy") -> Dictionary:
	var entry := {}
	entry["id"] = id
	entry["name"] = "新敌人"
	entry["hp"] = 24
	entry["attack"] = 4
	entry["immunities"] = []
	return entry


## 校验一个元素（elements.json 的一项）。
## 这里最重要的一条：**表里加了元素，src/core/element.gd 里也必须有**，
## 否则运行时报「未知元素」，而且是在战斗到一半才发现。
static func validate_element(entry: Dictionary, taken_ids: Array = []) -> Array[String]:
	var errs: Array[String] = []

	var id := str(entry.get("id", "")).strip_edges()
	if id == "":
		errs.append("id 不能为空")
	elif not id.is_valid_identifier():
		errs.append("id 只能用字母/数字/下划线，且不能以数字开头：" + id)
	elif id != id.to_lower():
		errs.append("id 必须全小写：" + id)
	elif taken_ids.has(id):
		errs.append("id 已存在：" + id)

	if str(entry.get("name", "")).strip_edges() == "":
		errs.append("名字不能为空")

	var kind := str(entry.get("kind", ""))
	if not ELEMENT_KINDS.has(kind):
		errs.append("未知元素种类 kind：" + kind + "（允许：" + "、".join(ELEMENT_KINDS) + "）")

	var dur := int(entry.get("duration", 0))
	if dur < 1:
		errs.append("duration 必须 >= 1（附着至少持续 1 回合，实际 %d）" % dur)
	elif dur > 9:
		errs.append("duration 太大了（> 9，实际 %d）" % dur)

	# 代码侧是否认这个元素（跨层一致性检查）
	if taken_ids.is_empty() and id != "" and not Element.all().has(id):
		errs.append("src/core/element.gd 里还没有这个元素：" + id + "（要同步加常量与 BASE_DURATION，否则战斗时会报未知元素）")

	return errs


## 造一个「空白元素」
static func blank_element(id: String = "new_element") -> Dictionary:
	var entry := {}
	entry["id"] = id
	entry["name"] = "新元素"
	entry["kind"] = "base"
	entry["duration"] = 2
	return entry


## 校验一张总部卡（hqs.json 的一项）。
## 总部不是普通卡：没有 cost / count / limit / attack / unit_class，
## 但有 defense（打空即输）和 abilities（可以带常驻特效与主动技能）。
static func validate_hq(entry: Dictionary, taken_ids: Array = []) -> Array[String]:
	var errs: Array[String] = []

	var id := str(entry.get("id", "")).strip_edges()
	if id == "":
		errs.append("id 不能为空")
	elif not id.is_valid_identifier():
		errs.append("id 只能用字母/数字/下划线，且不能以数字开头：" + id)
	elif id != id.to_lower():
		errs.append("id 必须全小写：" + id)
	elif taken_ids.has(id):
		errs.append("id 已存在：" + id + "（改个 id，或先删除旧总部）")

	if str(entry.get("name", "")).strip_edges() == "":
		errs.append("名字不能为空")

	if str(entry.get("type", "")) != "hq":
		errs.append("type 必须是 hq")

	var element := str(entry.get("element", "none"))
	var allowed_elements := known_element_ids()
	allowed_elements.insert(0, "none")
	if not allowed_elements.has(element):
		errs.append("未知元素：" + element + "（允许：" + "、".join(allowed_elements) + "）")

	if not entry.has("defense"):
		errs.append("缺 defense")
	elif typeof(entry.get("defense")) != TYPE_INT and typeof(entry.get("defense")) != TYPE_FLOAT:
		errs.append("defense 必须是整数")
	elif int(entry.get("defense")) < 1:
		errs.append("defense 必须 >= 1（打空即输，0 防总部一开局就输）")

	if entry.has("abilities"):
		var abs: Variant = entry.get("abilities")
		if typeof(abs) != TYPE_ARRAY:
			errs.append("abilities 必须是数组")
		else:
			var allowed_eff := known_effect_ids()
			for ab in abs:
				if not allowed_eff.has(str(ab)):
					errs.append("未知特效：" + str(ab) + "（允许：" + "、".join(allowed_eff) + "）")

	return errs


## 造一个「空白总部卡」
static func blank_hq(id: String = "new_hq") -> Dictionary:
	var entry := {}
	entry["id"] = id
	entry["name"] = "新总部"
	entry["type"] = "hq"
	entry["element"] = "none"
	entry["defense"] = 20
	entry["abilities"] = []
	entry["desc"] = ""
	return entry


## 校验一条常态特效（effects.json 的一项）。
## 这里查得比较细，因为 effects.json 是「数据契约」：写错了不会报错、
## 只会在战斗里静默不生效，那种 bug 最难查。
static func validate_effect(entry: Dictionary, taken_ids: Array = []) -> Array[String]:
	var errs: Array[String] = []

	var id := str(entry.get("id", "")).strip_edges()
	if id == "":
		errs.append("id 不能为空")
	elif not id.is_valid_identifier():
		errs.append("id 只能用字母/数字/下划线，且不能以数字开头：" + id)
	elif id != id.to_lower():
		errs.append("id 必须全小写：" + id)
	elif taken_ids.has(id):
		errs.append("id 已存在：" + id)

	if str(entry.get("name", "")).strip_edges() == "":
		errs.append("名字不能为空")

	var trigger := str(entry.get("trigger", ""))
	if not EFFECT_TRIGGERS.has(trigger):
		errs.append("未知触发时机 trigger：" + trigger + "（允许：" + "、".join(EFFECT_TRIGGERS) + "）")

	var scope := str(entry.get("scope", ""))
	if not EFFECT_SCOPES.has(scope):
		errs.append("未知作用域 scope：" + scope + "（允许：" + "、".join(EFFECT_SCOPES) + "）")

	var kind := str(entry.get("kind", ""))
	if not EFFECT_KINDS.has(kind):
		errs.append("未知效果种类 kind：" + kind + "（允许：" + "、".join(EFFECT_KINDS) + "）")

	# 按 kind 查必填参数。这是本函数最有价值的部分：
	# 漏写一个参数不会崩，但特效会静默失效。
	match kind:
		"stat_mod":
			if str(entry.get("stat", "")) != "attack" and str(entry.get("stat", "")) != "defense":
				errs.append("stat_mod 必须写 stat = attack 或 defense")
			if not _is_number(entry.get("value")):
				errs.append("stat_mod 必须写数字 value（攻防加减值，可以为负）")
		"reduce_damage", "deny_draw", "damage", "heal", "draw":
			if not _is_number(entry.get("value")):
				errs.append(kind + " 必须写数字 value")
			elif kind == "reduce_damage" and float(entry.get("value")) < 0.0:
				errs.append("reduce_damage 的 value 不能为负")
		"add_card":
			var cid := str(entry.get("card_id", ""))
			if cid == "":
				errs.append("add_card 必须写 card_id")
			elif find_entry(read(CARDS_PATH)["cards"], cid).is_empty():
				errs.append("add_card 的 card_id 在 cards.json 里不存在：" + cid)
		"no_counter", "forbid_move":
			pass
		"bulwark", "seal", "advocate", "mark", "verdict", "sacrifice", "smoke":
			if not _is_number(entry.get("value")):
				errs.append(kind + " 必须写数字 value（层数 / 回合数 / 伤害值）")
		"reset_action", "insight", "akasha", "tutor_high", "resurrect":
			pass

	# active 技能必须写 cost，并且应当 once_per_turn
	if trigger == "active":
		if not _is_number(entry.get("cost")):
			errs.append("active 技能必须写数字 cost（发动要花多少能量）")
		elif float(entry.get("cost")) < 0.0:
			errs.append("active 技能的 cost 不能为负")
		if not bool(entry.get("once_per_turn", false)):
			errs.append("active 技能应当写 once_per_turn = true（否则一回合可以无限点）")

	if entry.has("implemented") and typeof(entry.get("implemented")) != TYPE_BOOL:
		errs.append("implemented 必须是 true / false")

	return errs


static func _is_number(v) -> bool:
	return typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT


## 造一条「空白特效」
static func blank_effect(id: String = "new_effect") -> Dictionary:
	var entry := {}
	entry["id"] = id
	entry["name"] = "新特效"
	entry["desc"] = ""
	entry["trigger"] = "passive"
	entry["scope"] = "self"
	entry["kind"] = "stat_mod"
	entry["stat"] = "attack"
	entry["value"] = 1
	entry["implemented"] = false
	return entry


# ================================================================ 目录（表驱动）

## 读 enemies.json 的 enemies 数组
static func enemy_catalog() -> Array:
	var r := read_table(ENEMIES_PATH, "enemies")
	return r["entries"] if bool(r["ok"]) else []


## 读 elements.json 的 elements 数组
static func element_catalog() -> Array:
	var r := read_table(ELEMENTS_PATH, "elements")
	return r["entries"] if bool(r["ok"]) else []


## 读 hqs.json 的 hqs 数组
static func hq_catalog() -> Array:
	var r := read_table(HQS_PATH, "hqs")
	return r["entries"] if bool(r["ok"]) else []


## 读 effects.json 的 effects 数组
static func effect_catalog() -> Array:
	var r := read_table(EFFECTS_PATH, "effects")
	return r["entries"] if bool(r["ok"]) else []


## 当前合法的特效 id 清单（表驱动）。effects.json 不存在时返回空数组。
static func known_effect_ids() -> Array[String]:
	var out: Array[String] = []
	for e in effect_catalog():
		if typeof(e) == TYPE_DICTIONARY:
			var id := str(e.get("id", ""))
			if id != "":
				out.append(id)
	return out


## 特效 id → 完整定义（战斗内核用它查参数）；找不到返回空字典。
static func effect_by_id(id: String) -> Dictionary:
	for e in effect_catalog():
		if typeof(e) == TYPE_DICTIONARY and str(e.get("id", "")) == id:
			return e
	return {}


## 特效 id → 显示名（表里没有就返回 id 本身）
static func effect_name(id: String) -> String:
	var e := effect_by_id(id)
	var nm := str(e.get("name", ""))
	return nm if nm != "" else id


## 一张卡/总部卡上挂的 abilities 里，所有「常驻 + 触发式」特效（不含 active）
static func passive_effects_of(entry: Dictionary) -> Array:
	var out: Array = []
	var abs: Variant = entry.get("abilities", [])
	if typeof(abs) != TYPE_ARRAY:
		return out
	for ab in abs:
		var e := effect_by_id(str(ab))
		if not e.is_empty() and str(e.get("trigger", "")) != "active":
			out.append(e)
	return out


## 一张卡/总部卡上挂的主动技能（trigger == "active"）
static func active_effects_of(entry: Dictionary) -> Array:
	var out: Array = []
	var abs: Variant = entry.get("abilities", [])
	if typeof(abs) != TYPE_ARRAY:
		return out
	for ab in abs:
		var e := effect_by_id(str(ab))
		if not e.is_empty() and str(e.get("trigger", "")) == "active":
			out.append(e)
	return out


## 当前合法的元素 id 清单（表驱动；表不存在时回落内置 ELEMENTS 常量）。
## 这样在制作工具的元素页加一条，单位和敌人的下拉立刻能选到 —— 但记得同步改
## src/core/element.gd，validate_element 会替你检查这一条。
static func known_element_ids() -> Array[String]:
	var out: Array[String] = []
	for e in element_catalog():
		if typeof(e) == TYPE_DICTIONARY:
			var id := str(e.get("id", ""))
			if id != "":
				out.append(id)
	if out.is_empty():
		for e in ELEMENTS:
			out.append(e)
	return out


# ================================================================ 引用扫描（「谁在用」）

## 找出所有**引用了这个 id** 的地方，返回人话描述的列表。
## 用途：删一个词条 / 改一个元素之前，先告诉你哪张卡、哪个敌人会跟着坏掉。
## 这是「多表联动」的最小必要能力 —— 没有它，删词条就是纯手工 grep。
static func referrers_to(doc_id: String, entry_id: String) -> Array[String]:
	var out: Array[String] = []
	if entry_id == "":
		return out

	if doc_id == "keyword":
		for c in read(CARDS_PATH)["cards"]:
			if typeof(c) != TYPE_DICTIONARY:
				continue
			var kws: Variant = c.get("keywords", [])
			if typeof(kws) == TYPE_ARRAY and kws.has(entry_id):
				out.append("卡牌 %s（%s）的 keywords" % [str(c.get("name", "")), str(c.get("id", ""))])

	elif doc_id == "element":
		for c in read(CARDS_PATH)["cards"]:
			if typeof(c) == TYPE_DICTIONARY and str(c.get("element", "")) == entry_id:
				out.append("卡牌 %s（%s）的 element" % [str(c.get("name", "")), str(c.get("id", ""))])
		for e in enemy_catalog():
			if typeof(e) != TYPE_DICTIONARY:
				continue
			var imm: Variant = e.get("immunities", [])
			if typeof(imm) == TYPE_ARRAY and imm.has(entry_id):
				out.append("敌人 %s（%s）的 immunities" % [str(e.get("name", "")), str(e.get("id", ""))])
			var auras: Variant = e.get("auras", [])
			if typeof(auras) == TYPE_ARRAY:
				for a in auras:
					if typeof(a) == TYPE_DICTIONARY and str(a.get("element", "")) == entry_id:
						out.append("敌人 %s（%s）的 auras" % [str(e.get("name", "")), str(e.get("id", ""))])

	elif doc_id == "unit" or doc_id == "order":
		# 卡有没有被牌组引用（牌组文件的数组键是 "cards"）
		for dp in list_deck_paths():
			var r := read_table(dp, "cards")
			for line in r["entries"]:
				if typeof(line) == TYPE_DICTIONARY and str(line.get("id", "")) == entry_id:
					out.append("牌组 " + dp.get_file())
		out.append_array(_enemy_referrers(entry_id))

	elif doc_id == "hq":
		# 总部卡有没有被牌组选定（牌组文件的 "hq" 字段）
		for dp in list_deck_paths():
			var r := read_table(dp, "cards")
			if bool(r["ok"]) and str((r["data"] as Dictionary).get("hq", "")) == entry_id:
				out.append("牌组 " + dp.get_file() + " 的 hq")

	elif doc_id == "effect":
		for c in read(CARDS_PATH)["cards"]:
			if typeof(c) != TYPE_DICTIONARY:
				continue
			var abs1: Variant = c.get("abilities", [])
			if typeof(abs1) == TYPE_ARRAY and abs1.has(entry_id):
				out.append("卡牌 %s（%s）的 abilities" % [str(c.get("name", "")), str(c.get("id", ""))])
		for h in hq_catalog():
			if typeof(h) != TYPE_DICTIONARY:
				continue
			var abs2: Variant = h.get("abilities", [])
			if typeof(abs2) == TYPE_ARRAY and abs2.has(entry_id):
				out.append("总部 %s（%s）的 abilities" % [str(h.get("name", "")), str(h.get("id", ""))])

	elif doc_id == "enemy":
		out.append_array(_enemy_referrers(entry_id))

	return out


## 敌人被哪些地方引用（战斗数据目前没有按 id 引用敌人，只有 decks/setup 里临时指定）。
## 保留这个钩子，将来加「关卡表」时只改这里。
static func _enemy_referrers(_enemy_id: String) -> Array[String]:
	return []


## 造一张「空白单位卡」：所有字段都有值，方便图形界面直接绑控件
static func blank_unit(id: String = "new_unit") -> Dictionary:
	var card := {}
	card["id"] = id
	card["name"] = "新单位"
	card["type"] = "unit"
	card["cost"] = 1
	card["element"] = "none"
	card["attack"] = 1
	card["defense"] = 2
	card["operation_cost"] = DEFAULT_OPERATION_COST
	card["unit_class"] = "infantry"
	card["keywords"] = []
	card["limit"] = DEFAULT_LIMIT
	card["count"] = DEFAULT_COUNT
	return card


## 造一张「空白指令卡」
static func blank_order(id: String = "new_order") -> Dictionary:
	var card := {}
	card["id"] = id
	card["name"] = "新指令"
	card["type"] = "order"
	card["cost"] = 1
	card["element"] = "none"
	card["kind"] = "damage"
	card["power"] = 5
	card["target"] = "enemy"
	card["limit"] = DEFAULT_LIMIT
	card["count"] = DEFAULT_COUNT
	return card


# ================================================================ 序列化

static func dump(data: Dictionary) -> String:
	var out: Array[String] = ["{"]
	var keys := data.keys()
	for ki in range(keys.size()):
		var k := str(keys[ki])
		var comma := "" if ki == keys.size() - 1 else ","
		if k == "cards":
			var arr: Array = data[k]
			out.append("  \"cards\": [")
			for i in range(arr.size()):
				var c := "" if i == arr.size() - 1 else ","
				out.append("    " + card_line(arr[i]) + c)
			out.append("  ]" + comma)
		else:
			out.append("  " + JSON.stringify(k) + ": " + value_of(data[k]) + comma)
	out.append("}")
	return "\n".join(out) + "\n"


## 一张卡 → 一行 JSON（键按 KEY_ORDER，未知键排在后面，保证不丢字段）
static func card_line(card: Dictionary) -> String:
	return entry_line(card, KEY_ORDER)


## 任意条目 → 一行 JSON（键按给定顺序，未知键排在后面，保证不丢字段）
static func entry_line(entry: Dictionary, key_order: Array) -> String:
	var parts: Array[String] = []
	var seen := {}
	for key in key_order:
		if entry.has(key):
			parts.append(JSON.stringify(str(key)) + ": " + value_of(entry[key]))
			seen[str(key)] = true
	for key in entry.keys():
		if not seen.has(str(key)):
			parts.append(JSON.stringify(str(key)) + ": " + value_of(entry[key]))
	return "{ " + ", ".join(parts) + " }"


## 值 → JSON 文本。整数值的 float 写成整数，避免 `3.0` 这种假 diff。
static func value_of(v) -> String:
	match typeof(v):
		TYPE_STRING:
			return JSON.stringify(v)
		TYPE_INT:
			return str(v)
		TYPE_FLOAT:
			return str(int(v)) if is_equal_approx(v, round(v)) else str(v)
		TYPE_BOOL:
			return "true" if v else "false"
		TYPE_ARRAY:
			var ps: Array[String] = []
			for x in v:
				ps.append(value_of(x))
			return "[" + ", ".join(ps) + "]"
		TYPE_DICTIONARY:
			var ps2: Array[String] = []
			for k in v:
				ps2.append(JSON.stringify(str(k)) + ": " + value_of(v[k]))
			return "{ " + ", ".join(ps2) + " }"
		_:
			return "null"


static func deck_total(cards: Array) -> int:
	var total := 0
	for c in cards:
		if typeof(c) == TYPE_DICTIONARY:
			total += int(c.get("count", 1))
	return total


# ================================================================ 牌组（1 HQ + 39 张）

## 读一个牌组文件。返回 { ok, error, name, hq, lines, total }
## lines 是 [{id, count}] 原样；total 是按 count 展开后的张数。
## 牌组文件结构：{ "name": ..., "hq": "<hqs.json 里的 id>", "cards": [{id, count}, ...] }
static func read_deck(path: String) -> Dictionary:
	var out := {"ok": false, "error": "", "name": "", "hq": "", "nation": "",
		"ally_nation": "", "lines": [], "total": 0, "data": {}}
	var r := read_table(path, "cards")
	if not bool(r["ok"]):
		out["error"] = str(r["error"])
		return out
	var data: Dictionary = r["data"]
	out["data"] = data
	out["name"] = str(data.get("name", ""))
	out["hq"] = str(data.get("hq", ""))
	out["nation"] = str(data.get("nation", ""))
	out["ally_nation"] = str(data.get("ally_nation", ""))
	out["lines"] = r["entries"]
	out["total"] = deck_total(r["entries"])
	out["ok"] = true
	return out


## 校验一个牌组（**不写盘，纯校验**）。taken 为空时自动读当前表。
## 检查：HQ 存在且在 hqs.json 里、每张卡 id 存在、count 在 1..该卡 limit、
##       总张数正好 39、同一张卡只出现一次（合并后算）。
## 牌组合法性。`main_nation` / `ally_nation` 为空 = 老式「无国家限制」校验（兼容旧调用点）。
##
## 国家规则（KARDS）：
##   * cards 里每张卡的 nation 必须是 main 或 ally；
##   * ally 的卡最多 ALLY_MAX(12) 张；main 不限；
##   * 总部必须是 main 的专属总部（hqs.json 的 hq.nation == main）。
static func validate_deck(deck_name: String, hq: String, lines: Array,
		main_nation: String = "", ally_nation: String = "") -> Array[String]:
	var errs: Array[String] = []

	if deck_name.strip_edges() == "":
		errs.append("牌组名不能为空")

	# 总部：必须是 hqs.json 里的一张
	var hq_entry: Dictionary = {}
	if hq.strip_edges() == "":
		errs.append("必须选一张总部卡（hq 字段）")
	else:
		hq_entry = find_entry(hq_catalog(), hq)
		if hq_entry.is_empty():
			errs.append("总部卡不存在：" + hq + "（先在总部页建一张）")

	# 国家：主国 / 盟国
	if main_nation != "" and not NATIONS.has(main_nation):
		errs.append("主国不合法：" + main_nation)
	if ally_nation != "":
		if not NATIONS.has(ally_nation):
			errs.append("盟国不合法：" + ally_nation)
		elif ally_nation == main_nation:
			errs.append("盟国不能和主国相同")
	if main_nation != "" and not hq_entry.is_empty():
		var hq_nat := str(hq_entry.get("nation", ""))
		if hq_nat != "" and hq_nat != main_nation:
			errs.append("总部「%s」属于%s，必须用%s的总部" % [
				str(hq_entry.get("name", hq)), nation_name(hq_nat),
				nation_name(main_nation)])

	var ally_total := 0

	var rc := read(CARDS_PATH)
	var cards: Array = rc["cards"]
	var total := 0
	var seen := {}
	for i in range(lines.size()):
		var line = lines[i]
		if typeof(line) != TYPE_DICTIONARY:
			errs.append("cards[%d] 必须是 {id, count} 对象" % i)
			continue
		var id := str(line.get("id", "")).strip_edges()
		var cnt := int(line.get("count", 0))
		if id == "":
			errs.append("cards[%d] 缺 id" % i)
			continue
		var card := find_entry(cards, id)
		if card.is_empty():
			errs.append("卡牌不存在：" + id)
			continue
		if cnt < 1:
			errs.append("%s 的张数必须 >= 1（实际 %d）" % [id, cnt])
			continue
		if seen.has(id):
			errs.append("同一张卡写了两次：" + id + "（合并成一行）")
			continue
		seen[id] = true
		var limit := int(card.get("limit", DEFAULT_LIMIT))
		if cnt > limit:
			errs.append("%s 超出这张卡的上限（%d 张，limit %d）" % [id, cnt, limit])
		if str(card.get("type", "")) == "hq":
			errs.append(id + " 是总部卡，不能放进 cards（用 hq 字段）")
		# 国家限制
		if main_nation != "":
			var nat := str(card.get("nation", ""))
			# 无国籍卡任何国家都能带（同 data_loader 的规则，两边必须一致）
			if nat != "none" and nat != main_nation and nat != ally_nation:
				errs.append("%s 属于%s，不在主国%s/盟国%s里" % [
					str(card.get("name", id)), nation_name(nat),
					nation_name(main_nation),
					nation_name(ally_nation) if ally_nation != "" else "（无）"])
			elif ally_nation != "" and nat == ally_nation:
				ally_total += cnt
		total += cnt

	if total != DECK_SIZE:
		errs.append("总张数必须是 %d（实际 %d）" % [DECK_SIZE, total])
	if ally_nation != "" and ally_total > ALLY_MAX:
		errs.append("盟国卡最多 %d 张（当前 %d 张）" % [ALLY_MAX, ally_total])

	return errs


## 国家的中文名（未知国返回原 id，界面不至于显示空）。
static func nation_name(nation: String) -> String:
	return str(NATION_NAMES.get(nation, nation if nation != "" else "无"))


## 国家徽章图路径（原神七国徽章）。文件不存在时调用方回落纯色块。
static func nation_badge_path(nation: String) -> String:
	return NATION_BADGE_DIR + nation + ".png"


## 一个牌组里某个国家的卡占了多少张（给界面显示「盟国 10/12」用）。
static func nation_count(lines: Array, nation: String) -> int:
	if nation == "":
		return 0
	var cards := read(CARDS_PATH)["cards"] as Array
	var n := 0
	for line in lines:
		if typeof(line) != TYPE_DICTIONARY:
			continue
		var card := find_entry(cards, str(line.get("id", "")))
		if card.is_empty():
			continue
		if str(card.get("nation", "")) == nation:
			n += int(line.get("count", 0))
	return n


## 造一个「空牌组」（只有总部、没有卡）
static func blank_deck(hq_id: String = "hq_default") -> Dictionary:
	return {
		"name": "新牌组",
		"hq": hq_id,
		"cards": [],
	}


## 保存一个牌组文件。整份重写（牌组文件很小，且没有「保留原字节」的必要）。
## 返回 "" = 成功，否则是错误信息。
static func save_deck(path: String, deck: Dictionary) -> String:
	var errs := validate_deck(str(deck.get("name", "")), str(deck.get("hq", "")),
		deck.get("cards", []) as Array,
		str(deck.get("nation", "")), str(deck.get("ally_nation", "")))
	if not errs.is_empty():
		return "；".join(errs)

	var lines: Array[String] = []
	lines.append("{")
	lines.append("  \"_note\": \"1 张总部卡 + 39 张普通卡。hq = 总部卡 id（见 data/tables/hqs.json），不进牌库、不抽上手，开局自动部署到己方支援线 0 号格。每张卡的上限看 cards.json 里那张卡的 limit（缺省 4）。nation = 主国，ally_nation = 盟国（可空）；盟国卡最多 12 张，总部必须是主国专属总部。\",")
	lines.append("  \"name\": " + JSON.stringify(str(deck.get("name", ""))) + ",")
	lines.append("  \"nation\": " + JSON.stringify(str(deck.get("nation", ""))) + ",")
	lines.append("  \"ally_nation\": " + JSON.stringify(str(deck.get("ally_nation", ""))) + ",")
	lines.append("  \"hq\": " + JSON.stringify(str(deck.get("hq", ""))) + ",")
	lines.append("  \"cards\": [")
	var arr: Array = deck.get("cards", [])
	for i in range(arr.size()):
		var line = arr[i]
		var comma := "" if i == arr.size() - 1 else ","
		lines.append("    { \"id\": %s, \"count\": %d }%s" % [
			JSON.stringify(str(line.get("id", ""))), int(line.get("count", 0)), comma,
		])
	lines.append("  ]")
	lines.append("}")
	var werr := write_text(path, "\n".join(lines) + "\n")
	if werr != "":
		return werr

	# 写完自检：重新读一遍，条数与总张数必须对得上
	var back := read_deck(path)
	if not bool(back["ok"]):
		return "写入后解析失败！用 git checkout -- " + path + " 回滚：" + str(back["error"])
	if back["total"] != DECK_SIZE:
		return "写入后总张数对不上（期望 %d，实际 %d）" % [DECK_SIZE, int(back["total"])]
	if str(back["hq"]) != str(deck.get("hq", "")):
		return "写入后 hq 对不上！用 git checkout -- " + path + " 回滚"
	return ""


## 列出 data/decks/ 下所有牌组文件（**动态扫目录**，所以「新建牌组」立刻可见）。
## 返回排好序的 res:// 路径；目录不存在时回落到内置的 DECK_PATHS。
static func list_deck_paths() -> Array[String]:
	var out: Array[String] = []
	var dir := DirAccess.open(DECKS_DIR)
	if dir != null:
		var names: Array[String] = []
		dir.list_dir_begin()
		var f := dir.get_next()
		while f != "":
			if not dir.current_is_dir() and f.ends_with(".json"):
				names.append(f)
			f = dir.get_next()
		dir.list_dir_end()
		names.sort()
		for nm in names:
			out.append(DECKS_DIR + nm)
	if out.is_empty():
		for p in DECK_PATHS:
			out.append(p)
	return out


## 删掉一个牌组文件。返回 "" = 成功。
static func delete_deck(path: String) -> String:
	if not FileAccess.file_exists(path):
		return "牌组文件不存在：" + path
	var abs := ProjectSettings.globalize_path(path)
	var err := DirAccess.remove_absolute(abs)
	if err != OK:
		return "删不掉 %s（err=%d）" % [path, err]
	return ""


# ================================================================ 写回（行级手术）

## 保存一张卡。mode: "insert"（新增）| "replace"（覆盖已存在的同 id 卡）
## 返回 "" = 成功；否则是错误信息。
static func save_card(path: String, card: Dictionary, mode: String) -> String:
	return save_entry(path, "cards", card, mode, KEY_ORDER)


## 删除一张卡
static func delete_card(path: String, id: String) -> String:
	return delete_entry(path, "cards", id)


## 保存任意表中的一项。mode: "insert" | "replace"
static func save_entry(path: String, array_key: String, entry: Dictionary,
		mode: String, key_order: Array = KEY_ORDER) -> String:
	var r := read_table(path, array_key)
	if not r["ok"]:
		return str(r["error"])

	var text := str(r["text"])
	var entries: Array = r["entries"]
	var line := entry_line(entry, key_order)
	var id := str(entry.get("id", ""))
	var before_n := entries.size()

	var new_text := ""
	if mode == "insert":
		if not find_entry(entries, id).is_empty():
			return "id 已存在：" + id
		new_text = surgical_insert_in(text, array_key, line)
	elif mode == "replace":
		if find_entry(entries, id).is_empty():
			return "要覆盖的条目不存在：" + id
		new_text = surgical_replace_in(text, array_key, id, line)
	elif mode == "delete":
		return delete_entry(path, array_key, id)
	else:
		return "未知写入模式：" + mode

	if new_text == "":
		return "拼接失败：%s 里 %s 数组可能不是「一项一行」的格式，请手工检查" % [path, array_key]

	var werr := write_text(path, new_text)
	if werr != "":
		return werr

	return self_check_in(path, array_key, id, before_n if mode == "replace" else before_n + 1, "")


## 删除任意表中的一项
static func delete_entry(path: String, array_key: String, id: String) -> String:
	var r := read_table(path, array_key)
	if not r["ok"]:
		return str(r["error"])
	var entries: Array = r["entries"]
	if find_entry(entries, id).is_empty():
		return "要删除的条目不存在：" + id
	var new_text := surgical_delete_in(str(r["text"]), array_key, id)
	if new_text == "":
		return "拼接失败：%s 里 %s 数组可能不是「一项一行」的格式，请手工检查" % [path, array_key]
	var werr := write_text(path, new_text)
	if werr != "":
		return werr
	return self_check_in(path, array_key, "", entries.size() - 1, id)


static func write_text(path: String, text: String) -> String:
	# BOM 必须原样保留：data/tables/enemies.json 本来就带 UTF-8 BOM，
	# 写回时若悄悄去掉，第一次保存就会造出一整份「整文件都变了」的假 diff。
	var bom := has_bom(path)
	var w := FileAccess.open(path, FileAccess.WRITE)
	if w == null:
		return "写文件失败：" + path
	if bom:
		w.store_buffer(PackedByteArray([0xEF, 0xBB, 0xBF]))
	w.store_string(text)
	w.close()
	return ""


## 这个文件是不是带 UTF-8 BOM（0xEF 0xBB 0xBF）
static func has_bom(path: String) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var b := f.get_buffer(3)
	f.close()
	return b.size() == 3 and b[0] == 0xEF and b[1] == 0xBB and b[2] == 0xBF


## 写完之后重新解析一遍，确认没写坏
static func self_check(path: String, must_have: String, expect_count: int, must_be_gone: String) -> String:
	return self_check_in(path, "cards", must_have, expect_count, must_be_gone)


static func self_check_in(path: String, array_key: String, must_have: String,
		expect_count: int, must_be_gone: String) -> String:
	var r := read_table(path, array_key)
	if not r["ok"]:
		return "写入后解析失败！用 git checkout -- " + path + " 回滚：" + str(r["error"])
	var entries: Array = r["entries"]
	if entries.size() != expect_count:
		return "写入后条数对不上（期望 %d，实际 %d）！用 git checkout -- %s 回滚" % [
			expect_count, entries.size(), path,
		]
	if must_have != "" and find_entry(entries, must_have).is_empty():
		return "写入后找不到 id=" + must_have + "，用 git checkout -- " + path + " 回滚"
	if must_be_gone != "" and not find_entry(entries, must_be_gone).is_empty():
		return "写入后 " + must_be_gone + " 还在，用 git checkout -- " + path + " 回滚"
	return ""


## 在 cards 数组末尾插一张卡（并给原来的最后一张补逗号）
static func surgical_insert(text: String, line: String) -> String:
	return surgical_insert_in(text, "cards", line)


## 把 id 对应的那一整块（单行或多行）换掉
static func surgical_replace(text: String, id: String, line: String) -> String:
	return surgical_replace_in(text, "cards", id, line)


## 删掉 id 对应的那一整块（若成了最后一张，去掉它前一张的尾逗号）
static func surgical_delete(text: String, id: String) -> String:
	return surgical_delete_in(text, "cards", id)


## ------------------------------------------------------------------
## 下面三个是**通用版**：array_key 指定要动哪个数组（"cards" / "keywords" / ...）。
## 关键：JSON 里允许「一项占多行」（学员 2026-11-27 把 cards.json 重排成了多行缩进格式），
## 所以一切定位都按**块**（大括号配对的整段）来做，不能假设「一项一行」。
## ------------------------------------------------------------------

static func surgical_insert_in(text: String, array_key: String, line: String) -> String:
	var lines := text.split("\n")
	var close := _array_close_index(lines)
	if close < 0:
		return ""
	var last: Array = _last_block(lines, close, array_key)
	if last.size() == 2:
		var end_line: String = lines[int(last[1])]
		if not end_line.strip_edges().ends_with(","):
			lines[int(last[1])] = end_line + ","
	lines.insert(close, "    " + line)
	return "\n".join(lines)


static func surgical_replace_in(text: String, array_key: String, id: String, line: String) -> String:
	var lines := text.split("\n")
	var blk: Array = _block_of(lines, id, array_key)
	if blk.is_empty():
		return ""
	var had_comma := lines[int(blk[1])].strip_edges().ends_with(",")
	var indent := _indent_of(lines[int(blk[0])])
	var merged := indent + line + ("," if had_comma else "")
	for i in range(int(blk[1]), int(blk[0]) - 1, -1):
		lines.remove_at(i)
	lines.insert(int(blk[0]), merged)
	return "\n".join(lines)


static func surgical_delete_in(text: String, array_key: String, id: String) -> String:
	var lines := text.split("\n")
	var blk: Array = _block_of(lines, id, array_key)
	if blk.is_empty():
		return ""
	for i in range(int(blk[1]), int(blk[0]) - 1, -1):
		lines.remove_at(i)
	var close := _array_close_index(lines)
	if close >= 0:
		var last: Array = _last_block(lines, close, array_key)
		if last.size() == 2:
			var s: String = lines[int(last[1])]
			if s.strip_edges().ends_with(","):
				var pos := s.rfind(",")
				lines[int(last[1])] = s.substr(0, pos) + s.substr(pos + 1)
	return "\n".join(lines)


static func _cards_close_index(lines: PackedStringArray) -> int:
	return _array_close_index(lines)


static func _array_close_index(lines: PackedStringArray) -> int:
	for i in range(lines.size() - 1, -1, -1):
		if lines[i].strip_edges() == "]":
			return i
	return -1


## 指定数组里最后一项的块，返回 [首行, 末行]；没有项时返回空数组
static func _last_block(lines: PackedStringArray, close: int, array_key: String) -> Array:
	var blocks: Array = _blocks(lines, close, array_key)
	if blocks.is_empty():
		return []
	return blocks[blocks.size() - 1]


## 按 id 找块，返回 [首行, 末行]；找不到返回空数组
static func _block_of(lines: PackedStringArray, id: String, array_key: String) -> Array:
	var close := _array_close_index(lines)
	if close < 0:
		return []
	for blk in _blocks(lines, close, array_key):
		if _id_of_block(lines, blk) == id:
			return blk
	return []


## 扫出指定数组里所有块。大括号配对，跳过字符串字面量里的括号。
## 只扫 `"<array_key>": [` 之后到数组闭合 `]` 之前，否则会把最外层文件对象的大括号算进来。
##
## 注意：查找数组起点时必须**只匹配指定的 key**。文件里顶层的键不止一个
## （比如 keywords.json 有 `_note` 和 `keywords`），按「最后一个 ]」往前扫会串表。
static func _blocks(lines: PackedStringArray, close: int, array_key: String) -> Array:
	var out: Array = []
	var open := _array_open_index(lines, close, array_key)
	if open < 0:
		return out
	var depth := 0
	var start := -1
	for i in range(open + 1, close):
		var in_str := false
		var escaped := false
		for idx in range(lines[i].length()):
			var c := lines[i][idx]
			if in_str:
				if escaped:
					escaped = false
				elif c == "\\":
					escaped = true
				elif c == "\"":
					in_str = false
				continue
			if c == "\"":
				in_str = true
			elif c == "{":
				if depth == 0:
					start = i
				depth += 1
			elif c == "}":
				depth -= 1
				if depth <= 0:
					depth = 0
					if start >= 0:
						out.append([start, i])
						start = -1
	return out


## 指定数组的 `[` 所在行（跳过字符串里的方括号）
## 先找标准写法 `"cards": [` / `"cards":[`；找不到就退回「以 "cards" 开头的行」，
## 这样缩进或空格写法变了也不会整段失效（2026-11-27 学员重排过格式，踩过这个坑）。
static func _array_open_index(lines: PackedStringArray, close: int, array_key: String) -> int:
	var q := JSON.stringify(array_key)
	for i in range(close):
		var s := lines[i].strip_edges()
		if s == q + ": [" or s == q + ":[":
			return i
	for i in range(close):
		if lines[i].strip_edges().begins_with(q):
			return i
	return -1


static func _cards_open_index(lines: PackedStringArray, close: int) -> int:
	return _array_open_index(lines, close, "cards")


static func _id_of_block(lines: PackedStringArray, blk: Array) -> String:
	var buf := ""
	for i in range(int(blk[0]), int(blk[1]) + 1):
		buf += lines[i] + "\n"
	var s := buf.strip_edges()
	if s.ends_with(","):
		s = s.substr(0, s.length() - 1)
	var d = JSON.parse_string(s)
	if typeof(d) == TYPE_DICTIONARY:
		return str(d.get("id", ""))
	return ""


## 取一行的前导空白（制表符或空格），拼新行时沿用原缩进
static func _indent_of(line: String) -> String:
	var i := 0
	while i < line.length() and (line[i] == "\t" or line[i] == " "):
		i += 1
	return line.substr(0, i)
