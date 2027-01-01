extends SceneTree
## 数据校验器（M3.5 / BACKLOG A5）：改完 data/ 后手动跑，一条命令列出所有非法项。
##
## 用法：
##   $g --headless --path . --script res://tools/validate_data.gd
##   退出码 0 = 数据合法；1 = 有非法项（会逐条打印 文件/位置/原因）
##
## 检查范围：cards.json（字段/枚举/重复 id/张数）、reactions.json（元素配对/效果/状态引用）、
##          statuses.json（效果字段）、elements.json（枚举完整性）。
## 说明：只做"结构合法性"，不做数值平衡（平衡用 tools/balance_sim.gd）。

var errors: Array[String] = []
var warnings: Array[String] = []

const KNOWN_EFFECT_KINDS := ["damage", "status", "aura", "shield", "heal", "dot", "disable", "stat_mod"]
## 【2026-12-21 R3】指令卡 kind / 特效三维枚举的唯一出处是 src/core/effect_kinds.gd。
## 以前这里刻意抄一份（怕 validator 依赖制作器库）；现在依赖的是**引擎的数据契约**本身
## （battle.gd 的 match 实现的就是这张表），不存在「库写错就查不出来」的问题。
const EffectKindsScript := preload("res://src/core/effect_kinds.gd")
const KNOWN_CARD_KINDS: Array[String] = EffectKindsScript.CARD_KINDS
## M4 扩到 17 条（见 data/tables/keywords.json）。重甲带档位写作 "heavy_armor:1"。
const KNOWN_KEYWORDS := ["blitz", "guard", "smokescreen", "fury", "ambush",
	"heavy_armor", "shock", "bond", "alpine", "pincer", "intel", "covert",
	"salvage", "mobilize", "veteran", "overwatch", "entrench_kw",
	"pierce_smoke",
	# 【第三十九轮】12 条新词条（5 通用 + 7 国专属）
	"trample", "undying", "zeal", "regen", "sunder",
	"ballad", "contract", "static", "erudition", "condemn", "bloodlust", "frostbite",
# 【第四十一轮】12 条新词条（5 通用 + 7 国专属）
"thorns", "lifesteal", "last_word", "sniper", "berserk",
"tailwind", "bounty", "iai", "growth", "detain", "relentless", "winter_veil"]
# 与 docs/adr/004-m3-keywords.md 决定 3 保持一致（5 类兵科；"" = 未标注，M3.4 补）
const KNOWN_UNIT_CLASSES := ["", "infantry", "tank", "artillery", "fighter", "bomber"]
# 卡牌可以填的元素：只有 6 个基础元素（+ none 占位）。
# v3 起复合元素 id（electro_charged / frozen）整个删了 —— 感电/冻结改成「两槽共存 + 挂状态」，
# 不再有"反应产物也能当附着元素"这种东西。卡上写了非法元素就报错，别让人手填出怪卡。
const CARD_CHOICE_ELEMENTS := ["none", "fire", "water", "lightning", "ice", "wind", "geo", "dendro"]
## 第二十七轮数据字段清理：cards.json 里这些字段已确认没有读点并删除，禁止回潮。
## ability / defer_deploy_for 是更早的旧字段（后者是 Battle 级开关，不是卡字段），本轮确认卡表 0 条。
const REMOVED_CARD_FIELDS := ["derived", "ability", "defer_deploy_for"]
## akasha_pool.json 的条目只认 {id, rare}；name 是 cards.json 的冗余副本，已删。
const REMOVED_AKASHA_POOL_FIELDS := ["name"]

## 特效表（effects.json）的三维枚举。出处：src/core/effect_kinds.gd。
const EFFECT_TRIGGERS: Array[String] = EffectKindsScript.TRIGGERS
const EFFECT_SCOPES: Array[String] = EffectKindsScript.SCOPES
const EFFECT_KINDS: Array[String] = EffectKindsScript.KINDS


func _initialize() -> void:
	print("========== 数据校验 ==========")
	var elements: Array = _load_array("res://data/tables/elements.json", "elements")
	var statuses: Dictionary = _load_dict("res://data/tables/statuses.json", "statuses")
	var reactions: Dictionary = _load_dict("res://data/tables/reactions.json", "reactions")
	var cards: Array = _load_array("res://data/tables/cards.json", "cards")

	var element_ids: Array[String] = []
	if elements.is_empty():
		_error("elements.json", "elements 为空或加载失败")
	else:
		for e in elements:
			if typeof(e) != TYPE_DICTIONARY or str(e.get("id", "")) == "":
				_error("elements.json", "元素项缺 id：%s" % str(e))
			else:
				element_ids.append(str(e["id"]))
				# v3：每个基础元素都要有 duration（附着默认持续几回合），且必须 > 0
				if not e.has("duration") or int(e.get("duration", 0)) <= 0:
					_error("elements.json/%s" % str(e["id"]),
						"缺 duration 或 duration <= 0（v3 起每个元素都要写附着回合数）")

	_check_statuses(statuses)
	_check_reactions(reactions, statuses, element_ids)
	_check_keywords()
	_check_effects(_load_array("res://data/tables/effects.json", "effects"))
	_check_cards(cards, statuses, element_ids)
	_check_removed_fields(cards)
	_check_hqs(_load_array("res://data/tables/hqs.json", "hqs"), element_ids)
	_check_enemies(element_ids)
	_check_nations(_load_array("res://data/tables/nations.json", "nations"))
	_check_decks(cards)

	print("---------------------------------------")
	for w in warnings:
		print("  [warn] %s" % w)
	if errors.is_empty():
		print("共 0 条错误、%d 条警告 —— 数据合法" % warnings.size())
		print("PASS")
		quit(0)
	else:
		for e in errors:
			printerr("  [ERROR] %s" % e)
		printerr("共 %d 条错误、%d 条警告" % [errors.size(), warnings.size()])
		printerr("FAIL")
		quit(1)


# ---------------------------------------------------------------- 加载

func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		_error(path, "文件不存在")
		return null
	var text := FileAccess.get_file_as_string(path)
	var data = JSON.parse_string(text)
	if data == null:
		_error(path, "JSON 解析失败（检查逗号/引号/BOM）")
	return data


func _load_array(path: String, key: String) -> Array:
	var d = _read_json(path)
	if typeof(d) != TYPE_DICTIONARY:
		return []
	var arr = d.get(key, [])
	if typeof(arr) != TYPE_ARRAY:
		_error(path, "缺少数组字段 `%s`" % key)
		return []
	return arr


func _load_dict(path: String, key: String) -> Dictionary:
	var d = _read_json(path)
	if typeof(d) != TYPE_DICTIONARY:
		return {}
	var out = d.get(key, {})
	if typeof(out) != TYPE_DICTIONARY:
		_error(path, "缺少字典字段 `%s`" % key)
		return {}
	return out


# ---------------------------------------------------------------- 各项检查

func _check_statuses(statuses: Dictionary) -> void:
	if statuses.is_empty():
		_error("statuses.json", "statuses 为空")
		return
	for id in statuses:
		var st = statuses[id]
		if typeof(st) != TYPE_DICTIONARY:
			_error("statuses.json", "状态 `%s` 不是对象" % id)
			continue
		var effects = st.get("effects", [])
		if typeof(effects) != TYPE_ARRAY or effects.is_empty():
			_error("statuses.json", "状态 `%s` 缺 effects" % id)
			continue
		for e in effects:
			_check_effect("statuses.json/%s" % id, e, [], [])


func _check_reactions(reactions: Dictionary, statuses: Dictionary, element_ids: Array[String]) -> void:
	if reactions.is_empty():
		_error("reactions.json", "reactions 为空")
		return
	for key in reactions:
		var where := "reactions.json/%s" % key
		var parts := str(key).split("+")
		if parts.size() != 2:
			_error(where, "反应键必须是 `元素+元素`，实际 `%s`" % key)
		else:
			for p in parts:
				if not element_ids.is_empty() and not element_ids.has(p):
					_error(where, "未知元素 `%s`" % p)
		var act = reactions[key]
		if typeof(act) != TYPE_DICTIONARY:
			_error(where, "反应不是对象")
			continue
		var effects = act.get("effects", [])
		if typeof(effects) != TYPE_ARRAY:
			_error(where, "effects 不是数组")
			continue
		for e in effects:
			_check_effect(where, e, statuses.keys(), element_ids)


func _check_effect(where: String, e: Variant, status_ids: Array, element_ids: Array[String]) -> void:
	if typeof(e) != TYPE_DICTIONARY:
		_error(where, "effect 不是对象：%s" % str(e))
		return
	var kind := str(e.get("kind", ""))
	if not KNOWN_EFFECT_KINDS.has(kind):
		_error(where, "未知 effect.kind `%s`" % kind)
		return
	match kind:
		"damage", "dot", "shield", "heal":
			if not e.has("value"):
				_error(where, "`%s` 效果缺 value" % kind)
		"status":
			var sid := str(e.get("id", ""))
			if sid == "":
				_error(where, "status 效果缺 id")
			elif not status_ids.is_empty() and not status_ids.has(sid):
				_error(where, "status 效果引用不存在的状态 `%s`" % sid)
			if not e.has("duration") or float(e.get("duration", 0.0)) <= 0.0:
				_error(where, "status 效果 duration 必须 > 0")
		"aura":
			var el := str(e.get("element", ""))
			if el == "":
				_error(where, "aura 效果缺 element")
			elif not element_ids.is_empty() and not element_ids.has(el):
				_error(where, "aura 效果的 element `%s` 不在 elements.json" % el)
			if not e.has("amount"):
				_error(where, "aura 效果缺 amount")
		"stat_mod":
			if not e.has("stat") or not e.has("value"):
				_error(where, "stat_mod 效果缺 stat/value")
		"disable":
			pass


func _check_cards(cards: Array, statuses: Dictionary, element_ids: Array[String]) -> void:
	if cards.is_empty():
		_error("cards.json", "cards 为空")
		return
	var seen := {}
	var total_count := 0
	for c in cards:
		if typeof(c) != TYPE_DICTIONARY:
			_error("cards.json", "卡牌项不是对象：%s" % str(c))
			continue
		var id := str(c.get("id", ""))
		var where := "cards.json/%s" % (id if id != "" else "<无 id>")
		if id == "":
			_error(where, "卡牌缺 id")
		elif seen.has(id):
			_error(where, "id 重复")
		seen[id] = true
		var ctype := str(c.get("type", ""))
		if ctype != "unit" and ctype != "order" and ctype != "field" and ctype != "counter":
			_error(where, "type 必须是 unit/order/field/counter，实际 `%s`" % ctype)
		if not c.has("cost") or int(c.get("cost", -1)) < 0:
			_error(where, "cost 缺失或为负")
		var count := int(c.get("count", 0))
		if count <= 0:
			_error(where, "count 必须 > 0")
		total_count += count
		# 每张卡各自的上限：cards.json 写 "limit": N 就按 N 算，不写按默认 4。
		# 漏写字段绝不能变成"无限制"，所以缺省值必须是个确定数字。
		var limit := int(c.get("limit", DEFAULT_CARD_LIMIT))
		if limit < 1:
			_error(where, "limit 必须 >= 1（实际 %d）" % limit)
		elif count > limit:
			_error(where, "count(%d) 不能超过这张卡的 limit(%d)" % [count, limit])
		var el := str(c.get("element", ""))
		if el != "" and el != "none" and not element_ids.is_empty() and not element_ids.has(el):   # none 是内置占位元素，不在 elements.json
			_error(where, "未知元素 `%s`" % el)
		elif el != "" and not CARD_CHOICE_ELEMENTS.has(el):
			_error(where, "卡牌不能使用元素 `%s`：只允许 %s"
				% [el, "、".join(CARD_CHOICE_ELEMENTS)])
		if ctype == "field":
			var dur := int(c.get("duration", 0))
			if dur < 1 or dur > 5:
				_error(where, "场地 duration 应在 1~5，实际 %d" % dur)
			if (c.get("abilities", []) as Array).is_empty():
				_error(where, "场地必须带 abilities 特效")
		if ctype == "unit":
			for f in ["attack", "defense"]:
				if not c.has(f) or int(c.get(f, -1)) < 0:
					_error(where, "单位卡缺 %s" % f)
			var cls := str(c.get("unit_class", ""))
			if not KNOWN_UNIT_CLASSES.has(cls):
				_error(where, "未知 unit_class `%s`（允许：%s）" % [cls, "、".join(KNOWN_UNIT_CLASSES)])
			if c.has("operation_cost") and int(c["operation_cost"]) < 0:
				_error(where, "operation_cost 不能为负")
			for kw in _as_array(c.get("keywords", [])):
				# heavy_armor:1 / heavy_armor:2 这种带档位的词条，比对时只看基名
				var kw_base := str(kw).split(":")[0]
				if not KNOWN_KEYWORDS.has(kw_base):
					warnings.append("%s：未知关键词 `%s`（M3 只实现 %s）" % [where, str(kw), "、".join(KNOWN_KEYWORDS)])
		elif ctype == "counter":
			# 反制牌（枫丹专属）：必须带 effect，且 effect 必须写 counter_cond
			# 说明它在哪种敌方动作上触发 —— 漏写会变成「永远不触发」，最难查。
			var eid := str(c.get("effect", ""))
			if eid == "":
				_error(where, "反制牌必须带 effect（指向 effects.json）")
			elif not _known_effect_ids().has(eid):
				_error(where, "反制牌的 effect `%s` 不存在" % eid)
			else:
				var ee := {}
				for x in _as_array(_read_json("res://data/tables/effects.json").get("effects", [])):
					if typeof(x) == TYPE_DICTIONARY and str(x.get("id", "")) == eid:
						ee = x
						break
				var cond := str(ee.get("counter_cond", ""))
				if cond == "":
					_error(where, "反制特效 `%s` 缺 counter_cond（触发条件）" % eid)
				elif not ["enemy_order", "enemy_unit", "enemy_attack_hq",
						"enemy_deploy_high", "enemy_skill"].has(cond):
					_error(where, "反制特效 `%s` 的 counter_cond `%s` 不合法" % [eid, cond])
		elif ctype == "order":
			var kind := str(c.get("kind", ""))
			if not KNOWN_CARD_KINDS.has(kind):
				_error(where, "指令卡 kind 未知：`%s`（允许：%s）" % [kind, "、".join(KNOWN_CARD_KINDS)])
			if c.has("power") and int(c["power"]) < 0:
				_error(where, "power 不能为负")
	print("  [info] 卡牌种类 %d、牌组总张数 %d" % [seen.size(), total_count])


func _as_array(v: Variant) -> Array:
	if typeof(v) == TYPE_ARRAY:
		return v
	return []


## 已删字段防回潮（第二十七轮）：命中就报 error，干净时一行输出也不增加。
## derived 是旧研发链标记，全仓库无读点；ability（旧单数）已被 abilities 取代；
## defer_deploy_for 是 Battle 运行期字段，不属于 cards.json；
## akasha_pool.json 的 name 与 cards.json 重复，显示名一律按 id 查卡表。
func _check_removed_fields(cards: Array) -> void:
	for c in cards:
		if typeof(c) != TYPE_DICTIONARY:
			continue
		for field in REMOVED_CARD_FIELDS:
			if c.has(field):
				_error("cards.json/%s" % str(c.get("id", "?")),
					"字段 `%s` 已删除（第二十七轮数据字段清理），禁止回潮" % field)
	var ak = _read_json("res://data/tables/akasha_pool.json")
	if typeof(ak) == TYPE_DICTIONARY:
		for c in _as_array(ak.get("cards", [])):
			if typeof(c) != TYPE_DICTIONARY:
				continue
			for field in REMOVED_AKASHA_POOL_FIELDS:
				if c.has(field):
					_error("akasha_pool.json/%s" % str(c.get("id", "?")),
						"字段 `%s` 已删除（第二十七轮数据字段清理），禁止回潮" % field)


# ---------------------------------------------------------------- 词条 / 特效 / 总部（M3.10）

## 词条表 keywords.json：id / name / desc / implemented。
## 单位卡的 keywords 字段就引用这里的 id —— 加一个词条只要在这个文件里加一项。
func _check_keywords() -> void:
	var entries: Array = _load_array("res://data/tables/keywords.json", "keywords")
	if entries.is_empty():
		_error("keywords.json", "keywords 为空或加载失败")
		return
	var seen := {}
	for e in entries:
		if typeof(e) != TYPE_DICTIONARY:
			_error("keywords.json", "词条项不是对象：%s" % str(e))
			continue
		var id := str(e.get("id", ""))
		var where := "keywords.json/%s" % (id if id != "" else "<无 id>")
		if id == "":
			_error(where, "词条缺 id")
		elif seen.has(id):
			_error(where, "id 重复")
		seen[id] = true
		if str(e.get("name", "")).strip_edges() == "":
			_error(where, "缺 name")
		if e.has("implemented") and typeof(e.get("implemented")) != TYPE_BOOL:
			_error(where, "implemented 必须是 true/false")
	print("  [info] 词条 %d 种 ✓" % seen.size())


## 当前合法的词条 id（表里没有就回落到内置 KNOWN_KEYWORDS）
func _known_keyword_ids() -> Array:
	var out: Array = []
	for e in _as_array(_read_json("res://data/tables/keywords.json").get("keywords", [])):
		if typeof(e) == TYPE_DICTIONARY and str(e.get("id", "")) != "":
			out.append(str(e["id"]))
	if out.is_empty():
		return KNOWN_KEYWORDS.duplicate()
	return out


## 特效表 effects.json：trigger × scope × kind 三维 + 扁平参数。
## 这里是**数据契约**：写错的 id / 缺参数的 kind 在战斗里会静默不生效，
## 所以必须在数据校验阶段就拦住。
func _check_effects(entries: Array) -> void:
	if entries.is_empty():
		_error("effects.json", "effects 为空或加载失败")
		return
	var seen := {}
	for e in entries:
		if typeof(e) != TYPE_DICTIONARY:
			_error("effects.json", "特效项不是对象：%s" % str(e))
			continue
		var id := str(e.get("id", ""))
		var where := "effects.json/%s" % (id if id != "" else "<无 id>")
		if id == "":
			_error(where, "特效缺 id")
		elif seen.has(id):
			_error(where, "id 重复")
		seen[id] = true
		if str(e.get("name", "")).strip_edges() == "":
			_error(where, "缺 name")
		var trigger := str(e.get("trigger", ""))
		if not EFFECT_TRIGGERS.has(trigger):
			_error(where, "未知 trigger `%s`（允许：%s）" % [trigger, "、".join(EFFECT_TRIGGERS)])
		var scope := str(e.get("scope", ""))
		if not EFFECT_SCOPES.has(scope):
			_error(where, "未知 scope `%s`（允许：%s）" % [scope, "、".join(EFFECT_SCOPES)])
		var kind := str(e.get("kind", ""))
		if not EFFECT_KINDS.has(kind):
			_error(where, "未知 kind `%s`（允许：%s）" % [kind, "、".join(EFFECT_KINDS)])
		# 按 kind 查必填参数
		match kind:
			"stat_mod":
				if str(e.get("stat", "")) != "attack" and str(e.get("stat", "")) != "defense":
					_error(where, "stat_mod 必须写 stat = attack 或 defense")
				# value 可以是 0（纯加防御的强化），但必须显式写出来；
				# value_defense 是「同时给防御力」的可选第二维。
				if not _is_number(e.get("value")):
					_error(where, "stat_mod 必须写数字 value（只加防御也要写 value: 0）")
				if e.has("value_defense") and not _is_number(e.get("value_defense")):
					_error(where, "stat_mod 的 value_defense 必须是数字")
			"reduce_damage", "deny_draw", "damage", "heal", "draw", "shield", \
			"suppress", "ramp", "mill", "bounce", "execute":
				if not _is_number(e.get("value")):
					_error(where, "%s 必须写数字 value" % kind)
			"summon":
				var spec: Dictionary = {}
				if typeof(e.get("unit")) == TYPE_DICTIONARY:
					spec = e["unit"]
				if spec.is_empty():
					_error(where, "summon 必须写 unit = {id,name,attack,hp}")
				elif not (_is_number(spec.get("attack")) and _is_number(spec.get("hp"))):
					_error(where, "summon.unit 必须写数字 attack / hp")
			"add_card":
				var cid := str(e.get("card_id", ""))
				var card_ids: Array = []
				for c in _as_array(_read_json("res://data/tables/cards.json").get("cards", [])):
					if typeof(c) == TYPE_DICTIONARY:
						card_ids.append(str(c.get("id", "")))
				if cid == "":
					_error(where, "add_card 必须写 card_id")
				elif not card_ids.has(cid):
					_error(where, "add_card 的 card_id 不存在：%s" % cid)
		if trigger == "active":
			if not _is_number(e.get("cost")):
				_error(where, "active 技能必须写数字 cost")
			if not bool(e.get("once_per_turn", false)):
				_error(where, "active 技能必须写 once_per_turn = true")
		if e.has("implemented") and typeof(e.get("implemented")) != TYPE_BOOL:
			_error(where, "implemented 必须是 true/false")
	print("  [info] 特效 %d 条（已实装 %d 条）✓" % [
		seen.size(), _count_implemented(entries)])


func _count_implemented(entries: Array) -> int:
	var n := 0
	for e in entries:
		if typeof(e) == TYPE_DICTIONARY and bool(e.get("implemented", false)):
			n += 1
	return n


func _is_number(v: Variant) -> bool:
	return typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT


## 总部表 hqs.json：一局带 1 张，开局自动部署，不进牌库。
func _check_hqs(entries: Array, element_ids: Array[String]) -> void:
	if entries.is_empty():
		_error("hqs.json", "hqs 为空或加载失败")
		return
	var seen := {}
	var effect_ids := _known_effect_ids()
	for e in entries:
		if typeof(e) != TYPE_DICTIONARY:
			_error("hqs.json", "总部项不是对象：%s" % str(e))
			continue
		var id := str(e.get("id", ""))
		var where := "hqs.json/%s" % (id if id != "" else "<无 id>")
		if id == "":
			_error(where, "总部缺 id")
		elif seen.has(id):
			_error(where, "id 重复")
		seen[id] = true
		if str(e.get("name", "")).strip_edges() == "":
			_error(where, "缺 name")
		if str(e.get("type", "")) != "hq":
			_error(where, "type 必须是 hq")
		var el := str(e.get("element", ""))
		if el != "" and el != "none" and not element_ids.is_empty() and not element_ids.has(el):
			_error(where, "未知元素 `%s`" % el)
		if not _is_number(e.get("defense")):
			_error(where, "缺数字 defense")
		elif int(e.get("defense")) < 1:
			_error(where, "defense 必须 >= 1（打空即输）")
		for ab in _as_array(e.get("abilities", [])):
			if not effect_ids.has(str(ab)):
				_error(where, "未知特效 `%s`（见 effects.json）" % str(ab))
	print("  [info] 总部 %d 种 ✓" % seen.size())


## 当前合法的特效 id
func _known_effect_ids() -> Array:
	var out: Array = []
	for e in _as_array(_read_json("res://data/tables/effects.json").get("effects", [])):
		if typeof(e) == TYPE_DICTIONARY and str(e.get("id", "")) != "":
			out.append(str(e["id"]))
	return out


## 敌人表 enemies.json（M3.6b 起才有 auras / innate 盾）
func _check_enemies(element_ids: Array[String]) -> void:
	var entries: Array = _load_array("res://data/tables/enemies.json", "enemies")
	if entries.is_empty():
		_error("enemies.json", "enemies 为空或加载失败")
		return
	var seen := {}
	for e in entries:
		if typeof(e) != TYPE_DICTIONARY:
			_error("enemies.json", "敌人项不是对象：%s" % str(e))
			continue
		var id := str(e.get("id", ""))
		var where := "enemies.json/%s" % (id if id != "" else "<无 id>")
		if id == "":
			_error(where, "敌人缺 id")
		elif seen.has(id):
			_error(where, "id 重复")
		seen[id] = true
		if str(e.get("name", "")).strip_edges() == "":
			_error(where, "缺 name")
		if not _is_number(e.get("hp")) or int(e.get("hp")) <= 0:
			_error(where, "hp 必须是正整数")
		if not _is_number(e.get("attack")) or int(e.get("attack")) < 0:
			_error(where, "attack 必须是 >= 0 的整数")
		var innate_elements: Array = []
		var imm: Variant = e.get("immunities", [])
		if typeof(imm) != TYPE_ARRAY:
			_error(where, "immunities 必须是数组")
		else:
			for x in imm:
				if not element_ids.is_empty() and not element_ids.has(str(x)):
					_error(where, "immunities 里有未知元素 `%s`" % str(x))
		var auras: Variant = e.get("auras", [])
		if typeof(auras) != TYPE_ARRAY:
			_error(where, "auras 必须是数组")
		else:
			for a in auras:
				if typeof(a) != TYPE_DICTIONARY:
					_error(where, "auras 项不是对象")
					continue
				var ael := str(a.get("element", ""))
				if not element_ids.is_empty() and not element_ids.has(ael):
					_error(where, "aura 里有未知元素 `%s`" % ael)
				if not _is_number(a.get("amount")) or float(a.get("amount", 0.0)) <= 0.0:
					_error(where, "aura 的 amount 必须 > 0")
				elif float(a.get("amount", 0.0)) > 20.0:
					_error(where, "aura 的 amount 不能超过 MAX_INNATE_AMOUNT(20.0)")
				if a.has("innate") and typeof(a.get("innate")) != TYPE_BOOL:
					_error(where, "aura 的 innate 必须是 true/false")
				if bool(a.get("innate", false)):
					innate_elements.append(ael)
					if int(a.get("duration", 0)) != 0:
						warnings.append("%s：固有盾的 duration 应为 0（靠 3 回合重生，不靠倒计时）" % where)
		for x in innate_elements:
			if typeof(imm) == TYPE_ARRAY and imm.has(x):
				warnings.append("%s：元素 `%s` 既是静态免疫又是固有盾（免疫优先，盾永远用不上）" % [where, x])
	print("  [info] 敌人 %d 种 ✓" % seen.size())


# ---------------------------------------------------------------- 输出

func _error(where: String, msg: String) -> void:
	errors.append("%s：%s" % [where, msg])

# ---------------------------------------------------------------- 牌组校验（M3.5）

const DECK_SIZE := 39
## KARDS 式国家限制（与 src/core/data_loader.gd / tools/card_lib.gd 保持一致）。
const ALLY_MAX := 12
const NATIONS: Array[String] = ["mondstadt", "liyue", "inazuma", "sumeru",
	"fontaine", "natlan", "snezhnaya"]
const DEFAULT_CARD_LIMIT := 4      # 与 Card.DEFAULT_LIMIT 保持一致；cards.json 写 "limit" 可覆盖


## 国家流派表（nations.json）。七国各一条，charge_rules / payoffs 里的 kind 必须存在。
## 为什么放在 validate_data 而不是只看 engine：这张表决定「国情值怎么涨」，
## 写错事件名不会报错，只会在实战里永远涨不上去 —— 那是最难查的一类 bug。
func _check_nations(entries: Array) -> void:
	if entries.is_empty():
		_error("nations.json", "nations 为空或加载失败")
		return
	var seen := {}
	for n in entries:
		if typeof(n) != TYPE_DICTIONARY:
			_error("nations.json", "国家项不是对象")
			continue
		var nid := str(n.get("id", ""))
		var where := "nations.json/%s" % (nid if nid != "" else "<无 id>")
		if nid == "":
			_error(where, "缺 id")
		elif seen.has(nid):
			_error(where, "id 重复")
		seen[nid] = true
		if str(n.get("name", "")) == "":
			_error(where, "缺 name")
		if str(n.get("charge_name", "")) == "":
			_error(where, "缺 charge_name（国情值叫什么）")
		var maxc := int(n.get("max_charge", 6))
		if maxc < 1 or maxc > 12:
			_error(where, "max_charge 必须在 1~12（实际 %d）" % maxc)
		for r in _as_array(n.get("charge_rules", [])):
			if typeof(r) != TYPE_DICTIONARY:
				_error(where, "charge_rules 项不是对象")
				continue
			if str(r.get("event", "")) == "":
				_error(where, "charge_rules 缺 event 名")
			if not _is_number(r.get("value")):
				_error(where, "charge_rules 的 value 必须是数字")
		var payoffs := _as_array(n.get("payoffs", []))
		if payoffs.is_empty():
			_error(where, "至少要有一个 payoff")
		for p in payoffs:
			if typeof(p) != TYPE_DICTIONARY:
				_error(where, "payoffs 项不是对象")
				continue
			var th := int(p.get("threshold", 0))
			if th <= 0 or th > maxc:
				_error(where, "payoff 阈值必须在 1~max_charge（实际 %d）" % th)
			# 【P2-8】`clear` 是废弃字段：规则已改成「国情值不清空、每个阈值
			# 一生只结算一次」，去重只靠 battle.gd 的 `nation_claimed`，
			# 全代码库不再读 `clear`。留着它会让下一轮维护者以为
			# 「阈值到了会清零」，于是按错的模型去改逻辑 —— 所以在这里报警。
			# 只报 warning 不报 error：本轮刚把 nations.json 里的 15 处删干净，
			# 用 warning 是为了「以后再有人加回来」能被发现，而不是卡住数据加载。
			if p.has("clear"):
				warnings.append("%s：payoff(threshold=%d) 里的 `clear` 已废弃：国情值不清空，由 nation_claimed 按阈值去重" % [where, th])
			var eff = p.get("effect", {})
			if typeof(eff) != TYPE_DICTIONARY:
				_error(where, "payoff 缺 effect 对象")
			elif not EFFECT_KINDS.has(str(eff.get("kind", ""))):
				_error(where, "payoff 的 kind `%s` 不存在" % str(eff.get("kind", "")))
			for sub in _as_array(p.get("also", [])):
				if typeof(sub) == TYPE_DICTIONARY and not EFFECT_KINDS.has(str(sub.get("kind", ""))):
					_error(where, "payoff.also 的 kind `%s` 不存在" % str(sub.get("kind", "")))
		# 两个流派按键必须指向 hqs.json 里真实存在的总部主动技能
		var eids := _known_effect_ids()
		for key in ["style_a", "style_b"]:
			var sid := str(n.get(key, ""))
			if sid == "":
				_error(where, "缺 %s（总部流派按键）" % key)
			elif not eids.has(sid):
				_error(where, "%s 指向的特效 `%s` 不存在" % [key, sid])
	print("  [info] 国家流派 %d 种 ✓" % seen.size())


func _check_decks(cards: Array) -> void:
	var dir := "res://data/decks"
	if not DirAccess.dir_exists_absolute(dir):
		return
	var known := {}
	var limits := {}
	var nations := {}
	for c in cards:
		if typeof(c) == TYPE_DICTIONARY:
			var cid := str(c.get("id", ""))
			known[cid] = true
			limits[cid] = int(c.get("limit", DEFAULT_CARD_LIMIT))
			nations[cid] = str(c.get("nation", ""))
	# 总部表：每个牌组必须选一张，且必须是 hqs.json 里真实存在的
	var hq_ids: Array = []
	var hq_nations := {}
	for h in _as_array(_read_json("res://data/tables/hqs.json").get("hqs", [])):
		if typeof(h) == TYPE_DICTIONARY:
			hq_ids.append(str(h.get("id", "")))
			hq_nations[str(h.get("id", ""))] = str(h.get("nation", ""))
	var files := DirAccess.get_files_at(dir)
	for f in files:
		if not f.ends_with(".json"):
			continue
		var path := "%s/%s" % [dir, f]
		var d = _read_json(path)
		if typeof(d) != TYPE_DICTIONARY:
			continue
		# 总部卡（开局自动部署，不进牌库、不占 39 张）
		var hq := str(d.get("hq", ""))
		if hq == "":
			_error(path, "缺 hq 字段（每套牌组必须带 1 张总部卡）")
		elif not hq_ids.has(hq):
			_error(path, "hq `%s` 在 hqs.json 里不存在" % hq)
		var entries = d.get("cards", [])
		if typeof(entries) != TYPE_ARRAY:
			_error(path, "缺 cards 数组")
			continue
		var total := 0
		var seen := {}
		for e in entries:
			if typeof(e) != TYPE_DICTIONARY:
				_error(path, "cards 项不是对象")
				continue
			var id := str(e.get("id", ""))
			var count := int(e.get("count", 0))
			if id == "" or not known.has(id):
				_error(path, "未知卡牌 id `%s`" % id)
			if count <= 0:
				_error(path, "卡 `%s` 的 count 必须 > 0" % id)
			seen[id] = int(seen.get(id, 0)) + count
			total += count
		for id in seen:
			var limit := int(limits.get(id, DEFAULT_CARD_LIMIT))
			if int(seen[id]) > limit:
				_error(path, "卡 `%s` 超过上限 %d（%d 张）" % [id, limit, int(seen[id])])
		if total != DECK_SIZE:
			_error(path, "牌组张数必须 = %d（实际 %d）" % [DECK_SIZE, total])
		# 国家限制（KARDS）：主国不限、盟国 <= 12 张、总部必须是主国专属总部。
		# 老牌组没写 nation 字段就跳过这一整段（向后兼容）。
		var main_nation := str(d.get("nation", ""))
		var ally_nation := str(d.get("ally_nation", ""))
		if main_nation != "":
			if not NATIONS.has(main_nation):
				_error(path, "主国 `%s` 不合法" % main_nation)
			if ally_nation != "":
				if not NATIONS.has(ally_nation):
					_error(path, "盟国 `%s` 不合法" % ally_nation)
				elif ally_nation == main_nation:
					_error(path, "盟国不能和主国相同（%s）" % main_nation)
			var hq_nat := str(hq_nations.get(hq, ""))
			if hq_nat != "" and hq_nat != main_nation:
				_error(path, "总部 `%s` 属于 %s，但主国是 %s" % [hq, hq_nat, main_nation])
			var ally_total := 0
			for id in seen:
				var nat := str(nations.get(id, ""))
				if nat != "none" and nat != main_nation and nat != ally_nation:
					_error(path, "卡 `%s` 属于 %s，不在主国/盟国里" % [id, nat])
				elif ally_nation != "" and nat == ally_nation:
					ally_total += int(seen[id])
			if ally_nation != "" and ally_total > ALLY_MAX:
				_error(path, "盟国卡最多 %d 张（实际 %d 张）" % [ALLY_MAX, ally_total])
		if total == DECK_SIZE:
			print("  [info] 牌组 %s：%d 张 + 总部 %s ✓" % [f, total, hq])
