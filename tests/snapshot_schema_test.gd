extends SceneTree
## M6.2 R2：snapshot() 顶层契约锁。
##
## 规格：docs/snapshot-schema.md（core 40 个顶层 key + UI 侧追加的 legal_*）。
## 运行：godot --headless --path . --script res://tests/snapshot_schema_test.gd
##
## 【为什么写死而不是从 snapshot() 反推】顶层 key 是 core 与 30+ UI 文件共享的隐式契约；
## 从实现反推等于「实现改成什么就通过什么」，锁不住。任何 key 的增 / 删 / 改名
## 都必须同步 docs/snapshot-schema.md、下面的 TOP_KEYS / TYPE_GROUPS 和 EXPECTED_CHECKS。
##
## 第二十七轮补齐「嵌套形状锁」([6])：从真实 Battle 的 snapshot() 取样，写死断言
## lines / order 的条目类型（Unit 对象及其 37 个字段类型）、hand 等 5 个 Card 数组及
## Card 的 22 个字段类型、fields / equips / nation(payoffs, style) / pending_choice /
## grave / hq_abilities / active_used / line_capacity / line_used 的嵌套形状。
## 运行时同一份契约由 src/core/battle_view.gd 的 validate() 做校验（见 tests/battle_view_test.gd）。

var checks: int = 0
var fails: int = 0
var table: ReactionTable

const EXPECTED_CHECKS := 44

## docs/snapshot-schema.md §2.6 —— 顺序即文档顺序；缺一个就 FAIL。
const TOP_KEYS: Array[String] = [
	"hand", "enemy_hand", "lines", "order", "player_hq_hp", "enemy_hq_hp", "player_hq_max", "enemy_hq_max",
	"energy", "max_energy", "enemy_energy", "enemy_max_energy", "turn", "opening_phase", "is_over", "outcome",
	"log", "log_lines", "turn_owner", "fields", "equips", "equip_slots", "first_move", "deck_left",
	"enemy_deck_left", "player_hq_abilities", "enemy_hq_abilities", "active_used", "draw_blocked",
	"counter_slots", "counter_count", "nation", "insight", "grave", "line_capacity", "line_used",
	"pending_choice", "deck_cards", "discard_cards", "enemy_discard_cards",
]

## 运行时 typeof() 分组（docs §2.6 第二张表）：9 + 12 + 13 + 2 + 4 = 40。
const TYPE_GROUPS: Dictionary = {
	TYPE_ARRAY: ["hand", "enemy_hand", "log_lines", "player_hq_abilities", "enemy_hq_abilities", "grave",
		"deck_cards", "discard_cards", "enemy_discard_cards"],
	TYPE_DICTIONARY: ["lines", "order", "fields", "equips", "active_used", "draw_blocked", "counter_count",
		"nation", "insight", "line_capacity", "line_used", "pending_choice"],
	TYPE_INT: ["player_hq_hp", "enemy_hq_hp", "player_hq_max", "enemy_hq_max", "energy", "max_energy",
		"enemy_energy", "enemy_max_energy", "turn", "equip_slots", "deck_left", "enemy_deck_left", "counter_slots"],
	TYPE_BOOL: ["opening_phase", "is_over"],
	TYPE_STRING: ["outcome", "log", "turn_owner", "first_move"],
}

## UI 侧（battle_screen.gd）包装快照时追加的 key：core snapshot() 里绝不能出现。
const UI_ONLY_KEYS: Array[String] = ["legal_targets", "legal_moves", "legal_attacks", "legal_deploy_targets"]
const SIDES: Array[String] = ["player", "enemy"]

## ---------------------------------------------------------------- [6] 嵌套形状锁的写死期望
## （docs/snapshot-schema.md §4）。不是从 Unit / Card 的 get_property_list() 反推的；
## 新增 / 删除 / 改名字段必须同步文档 §4.1 / §4.2 与这张表。

## lines / order 里的单位是 Unit 对象：37 个公开字段的 typeof()（顺序同 unit.gd 的声明）。
const UNIT_FIELDS: Dictionary = {
	"id": TYPE_STRING, "display_name": TYPE_STRING, "max_hp": TYPE_INT, "hp": TYPE_INT, "shield": TYPE_INT,
	"attack": TYPE_INT, "base_attack": TYPE_INT, "has_moved": TYPE_BOOL, "has_attacked": TYPE_BOOL,
	"attack_count": TYPE_INT, "is_hq": TYPE_BOOL, "operation_cost": TYPE_INT, "owner": TYPE_STRING,
	"unit_class": TYPE_STRING, "element": TYPE_STRING, "auras": TYPE_ARRAY, "innate_template": TYPE_ARRAY,
	"innate_timer": TYPE_INT, "immunities": TYPE_ARRAY, "keywords": TYPE_ARRAY, "abilities": TYPE_ARRAY,
	"fired_effects": TYPE_ARRAY, "smoke": TYPE_BOOL, "bulwark": TYPE_INT, "advocate": TYPE_INT,
	"marked": TYPE_INT, "damage_taken": TYPE_INT, "bulwark_progress": TYPE_INT, "bulwark_enabled": TYPE_BOOL,
	"bulwark_gained": TYPE_BOOL, "nightsoul": TYPE_INT, "reborn_once": TYPE_BOOL, "taunt": TYPE_INT,
	"reflect": TYPE_INT, "reflect_used": TYPE_BOOL, "reaction_tier": TYPE_STRING, "buffs": TYPE_ARRAY,
}

## hand / enemy_hand / deck_cards / discard_cards / enemy_discard_cards 里的卡是 Card 对象：
## 22 个公开字段的 typeof()（顺序同 card.gd 的声明）。
const CARD_FIELDS: Dictionary = {
	"id": TYPE_STRING, "display_name": TYPE_STRING, "type": TYPE_STRING, "cost": TYPE_INT,
	"operation_cost": TYPE_INT, "element": TYPE_STRING, "unit_class": TYPE_STRING, "keywords": TYPE_ARRAY,
	"abilities": TYPE_ARRAY, "attack": TYPE_INT, "defense": TYPE_INT, "kind": TYPE_STRING, "power": TYPE_INT,
	"aura_amount": TYPE_FLOAT, "target": TYPE_STRING, "effect": TYPE_STRING, "duration": TYPE_INT,
	"desc": TYPE_STRING, "choice": TYPE_ARRAY, "limit": TYPE_INT, "rarity": TYPE_STRING, "nation": TYPE_STRING,
}

const LINE_KEYS: Array[String] = ["enemy_support", "front", "player_support"]
const FIELD_ENTRY_KEYS: Array[String] = ["id", "name", "abilities", "turns"]
const PAYOFF_ENTRY_KEYS: Array[String] = ["threshold", "name", "desc", "affordable", "times"]
const STYLE_ENTRY_KEYS: Array[String] = ["id", "name", "desc", "cost", "scope", "needs_target", "ready", "reason"]
const CHOICE_OPTION_KEYS: Array[String] = ["label", "desc", "label_en", "desc_en", "add_card"]
const GRAVE_ENTRY_KEYS: Array[String] = ["owner", "card", "name"]
const GRAVE_CARD_KEYS: Array[String] = ["id", "name", "type", "cost", "attack", "defense", "element",
	"unit_class", "keywords", "abilities", "operation_cost", "count"]


func _initialize() -> void:
	print("========== snapshot() 契约锁（docs/snapshot-schema.md） ==========")
	table = ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")
	_test_keys()
	_test_types()
	_test_shape()
	_test_values()
	_test_stable()
	_test_nested()
	_finish()


# ---------------------------------------------------------------- [1] key 集合

func _test_keys() -> void:
	print("[1] 顶层 key 集合 == docs/snapshot-schema.md（40 个）")
	var s := _new_battle().snapshot()
	var missing: Array[String] = []
	for k in TOP_KEYS:
		if not s.has(k):
			missing.append(k)
	var extra: Array[String] = []
	for k in s.keys():
		if not TOP_KEYS.has(str(k)):
			extra.append(str(k))
	_check(missing.is_empty(), "[1] 不缺文档里的任何 key（缺：%s）" % ("、".join(missing) if not missing.is_empty() else "无"))
	_check(extra.is_empty(), "[1] 没有文档之外的 key（多：%s）" % ("、".join(extra) if not extra.is_empty() else "无"))
	_check(TOP_KEYS.size() == 40 and _unique(TOP_KEYS).size() == 40, "[1] 锁定的 key 清单本身 = 40 个且无重复")
	var leaked: Array[String] = []
	for k in UI_ONLY_KEYS:
		if s.has(k):
			leaked.append(k)
	_check(leaked.is_empty(), "[1] UI 侧 legal_* 没有漏进 core snapshot()（漏进：%s）" % ("、".join(leaked) if not leaked.is_empty() else "无"))


# ---------------------------------------------------------------- [2] 顶层类型

func _test_types() -> void:
	print("[2] 40 个 key 的运行时 typeof() 与文档 §2.6 分组一致")
	var s := _new_battle().snapshot()
	var total: int = 0
	for t in TYPE_GROUPS.keys():
		var expected: Array = _sorted(TYPE_GROUPS[t])
		total += expected.size()
		var actual: Array = []
		for k in s.keys():
			if typeof(s[k]) == int(t):
				actual.append(str(k))
		actual.sort()
		var diff: Array[String] = []
		for k in expected:
			if not actual.has(k):
				diff.append("缺 " + str(k))
		for k in actual:
			if not expected.has(k):
				diff.append("多 " + str(k))
		_check(actual == expected, "[2] %s 分组 %d 个 key 全部对型（%s）" % [
			type_string(int(t)), expected.size(), "、".join(diff) if not diff.is_empty() else "一致"])
	_check(total == 40, "[2] 五个类型分组合计 40 个 key（实际 %d）" % total)


# ---------------------------------------------------------------- [3] 嵌套结构

func _test_shape() -> void:
	print("[3] 嵌套结构：lines / order / hand / fields / equips / nation / pending_choice / log / 牌堆")
	var b := _new_battle()
	var s := b.snapshot()

	var lines_ok: bool = _same_keys(s["lines"], Board.LINES)
	for line in Board.LINES:
		var arr = s["lines"].get(line, null)
		if typeof(arr) != TYPE_ARRAY or arr.size() != Board.SLOT_COUNT:
			lines_ok = false
	_check(lines_ok, "[3] lines：恰好三条线，每条 SLOT_COUNT=5 格")
	_check(s["lines"]["player_support"][0] == b.board.PLAYER_HQ and s["lines"]["enemy_support"][0] == b.board.ENEMY_HQ,
		"[3] lines 两条支援线槽 0 是各自 HQ（Board.HQ_SLOT=0）")

	var order_ok: bool = _same_keys(s["order"], Board.LINES)
	for line in Board.LINES:
		var arr2 = s["order"].get(line, null)
		if typeof(arr2) != TYPE_ARRAY or not (arr2 as Array).is_empty():
			order_ok = false
	_check(order_ok, "[3] order：开局三条线都是空数组（HQ 不入 order）")

	var ally := _unit("s_ally", 10, 2, "player")
	var placed: bool = b.board.place(ally, "player_support", 2)
	s = b.snapshot()
	_check(placed and s["lines"]["player_support"][2] == ally and s["order"]["player_support"] == [ally],
		"[3] 放一个单位后：lines 槽 2 与 order 显示顺序指向同一个 Unit 对象（order 仍不含 HQ）")
	_check(_same_keys(s["line_capacity"], ["player_support", "front", "enemy_support"])
		and _same_keys(s["line_used"], ["player_support", "front", "enemy_support"])
		and s["line_used"] == {"player_support": 1, "front": 0, "enemy_support": 0}
		and s["line_capacity"] == {"player_support": 4, "front": 5, "enemy_support": 4},
		"[3] line_used 只数非 HQ 存活单位（1/0/0）；line_capacity = 4/5/4")

	var hands_ok: bool = s["hand"].size() == b.hand.size() and s["enemy_hand"].size() == b.enemy_hand.size()
	for c in s["hand"]:
		if not (c is Card):
			hands_ok = false
	for c in s["enemy_hand"]:
		if not (c is Card):
			hands_ok = false
	if b.hand.size() > 0 and s["hand"][0] != b.hand[0]:
		hands_ok = false
	if b.enemy_hand.size() > 0 and s["enemy_hand"][0] != b.enemy_hand[0]:
		hands_ok = false
	_check(hands_ok, "[3] hand / enemy_hand 是 Array[Card]，张数与对局一致且元素是同一批 Card 引用")

	_check(_buckets_ok(s["fields"]) and _buckets_ok(s["equips"])
		and s["fields"]["player"].is_empty() and s["fields"]["enemy"].is_empty()
		and s["equips"]["player"].is_empty() and s["equips"]["enemy"].is_empty(),
		"[3] fields / equips：{player, enemy} 两桶都是 Array，初始皆为空")

	var equip_ok: bool = b.add_equip("player", {"id": "s_equip", "name": "SchemaEquip", "unit_class": "infantry", "attack": 1, "defense": 1})
	s = b.snapshot()
	equip_ok = equip_ok and s["equips"]["player"].size() == 1 and s["equips"]["enemy"].is_empty() and s["equip_slots"] == 2
	if equip_ok:
		var e: Dictionary = s["equips"]["player"][0]
		for ek in ["id", "name", "unit_class", "attack", "defense"]:
			if not e.has(ek):
				equip_ok = false
	_check(equip_ok, "[3] 装一件制式装备后 equips.player 出现完整规格字典；enemy 不受影响；equip_slots = 2")

	var state_ok: bool = true
	for pair in [["active_used", TYPE_ARRAY], ["draw_blocked", TYPE_INT], ["insight", TYPE_INT], ["counter_count", TYPE_INT]]:
		var key: String = pair[0]
		if not _same_keys(s[key], SIDES):
			state_ok = false
		for side in SIDES:
			if typeof(s[key][side]) != int(pair[1]):
				state_ok = false
	_check(state_ok, "[3] active_used 两方 = Array；draw_blocked / insight / counter_count 两方 = int")
	_check(s["counter_count"]["enemy"] == -1 and s["counter_count"]["player"] == b.counters["player"].size() and s["counter_slots"] == 3,
		"[3] counter_count.enemy 恒为 -1（不泄露）；player = 真实盖牌数 0；counter_slots = 3")

	var nat_sub: Array = ["id", "name", "charge", "max", "charge_name", "claimed", "payoffs", "style_a", "style_b"]
	var nat_ok: bool = _same_keys(s["nation"], SIDES)
	for side in SIDES:
		var n: Dictionary = s["nation"].get(side, {})
		if not _same_keys(n, nat_sub):
			nat_ok = false
			continue
		if typeof(n["id"]) != TYPE_STRING or typeof(n["name"]) != TYPE_STRING or typeof(n["charge"]) != TYPE_INT \
				or typeof(n["max"]) != TYPE_INT or typeof(n["charge_name"]) != TYPE_STRING \
				or typeof(n["claimed"]) != TYPE_ARRAY or typeof(n["payoffs"]) != TYPE_ARRAY \
				or typeof(n["style_a"]) != TYPE_DICTIONARY or typeof(n["style_b"]) != TYPE_DICTIONARY:
			nat_ok = false
	_check(nat_ok and s["nation"]["player"]["id"] == "" and s["nation"]["player"]["payoffs"].is_empty(),
		"[3] nation：未选国家时两方都是 nation_state 的 9 字段空壳（id='' / payoffs=[] / style_a={}）")

	var set_ok: bool = b.set_nation("player", "mondstadt")
	b.charge_event("player", "turn_start")
	s = b.snapshot()
	var pn: Dictionary = s["nation"]["player"]
	var pay_ok: bool = typeof(pn["payoffs"]) == TYPE_ARRAY and pn["payoffs"].size() >= 1
	if pay_ok:
		var p0: Dictionary = pn["payoffs"][0]
		pay_ok = _same_keys(p0, ["threshold", "name", "desc", "affordable", "times"]) \
			and typeof(p0["threshold"]) == TYPE_INT and typeof(p0["affordable"]) == TYPE_BOOL and typeof(p0["times"]) == TYPE_INT
	var style_ok: bool = typeof(pn["style_a"]) == TYPE_DICTIONARY and typeof(pn["style_b"]) == TYPE_DICTIONARY
	if (pn["style_a"] as Dictionary).size() > 0:
		style_ok = style_ok and _same_keys(pn["style_a"], ["id", "name", "desc", "cost", "scope", "needs_target", "ready", "reason"])
	_check(set_ok and pn["id"] == "mondstadt" and pn["charge"] == 1 and pay_ok and style_ok and s["nation"]["enemy"]["id"] == "",
		"[3] set_nation(mondstadt)+charge_event 后：nation.player 填实（charge=1、payoffs 项 5 字段、style 字典 8 字段），enemy 仍是空壳")

	var pc: Dictionary = s["pending_choice"]
	_check(_same_keys(pc, ["active", "owner", "source_name", "options"]) and typeof(pc["active"]) == TYPE_BOOL \
		and typeof(pc["owner"]) == TYPE_STRING and typeof(pc["source_name"]) == TYPE_STRING \
		and typeof(pc["options"]) == TYPE_ARRAY and pc["active"] == false and pc["options"].is_empty(),
		"[3] pending_choice：无抉择时 {active:false, owner:'', source_name:'', options:[]}，类型齐备")

	var log_ok: bool = typeof(s["log"]) == TYPE_STRING and s["log"] == b.get_log() and typeof(s["log_lines"]) == TYPE_ARRAY
	for line in s["log_lines"]:
		if typeof(line) != TYPE_STRING:
			log_ok = false
	_check(log_ok and s["log_lines"].size() > 0, "[3] log == get_log()；log_lines 是非空 Array[String]")

	_check(typeof(s["grave"]) == TYPE_ARRAY and s["grave"].is_empty(), "[3] grave 是 Array，开局为空")

	var piles_ok: bool = s["deck_cards"].size() == b.deck.size() and s["deck_left"] == b.deck.size() \
		and s["enemy_deck_left"] == b.enemy_deck.size() and s["discard_cards"].size() == b.discard.size() \
		and s["enemy_discard_cards"].size() == b.enemy_discard.size()
	for c2 in s["deck_cards"]:
		if not (c2 is Card):
			piles_ok = false
	_check(piles_ok, "[3] deck_cards/deck_left 与 deck 一致；enemy_deck_left 与 enemy_deck 一致；弃牌堆张数一致且元素为 Card")


# ---------------------------------------------------------------- [4] 关键值

func _test_values() -> void:
	print("[4] 关键标量字段如实反映对局状态")
	var b := _new_battle()
	b.board.PLAYER_HQ.hp = 17
	b.board.ENEMY_HQ.hp = 13
	b.energy = 7
	b.enemy_energy = 3
	b.enemy_max_energy = 4
	var s := b.snapshot()
	var bad: Array[String] = []
	if s["player_hq_hp"] != 17: bad.append("player_hq_hp")
	if s["enemy_hq_hp"] != 13: bad.append("enemy_hq_hp")
	if s["player_hq_max"] != b.board.PLAYER_HQ.max_hp: bad.append("player_hq_max")
	if s["enemy_hq_max"] != b.board.ENEMY_HQ.max_hp: bad.append("enemy_hq_max")
	if s["energy"] != 7 or s["energy"] != b.energy: bad.append("energy")
	if s["max_energy"] != b.max_energy: bad.append("max_energy")
	if s["enemy_energy"] != 3 or s["enemy_energy"] != b.enemy_energy: bad.append("enemy_energy")
	if s["enemy_max_energy"] != 4 or s["enemy_max_energy"] != b.enemy_max_energy: bad.append("enemy_max_energy")
	if s["turn"] != b.turn: bad.append("turn")
	if typeof(s["opening_phase"]) != TYPE_BOOL or s["opening_phase"] != b.opening_phase: bad.append("opening_phase")
	if typeof(s["is_over"]) != TYPE_BOOL or s["is_over"] != b.is_over() or s["is_over"] != false: bad.append("is_over")
	if s["outcome"] != "RUNNING" or s["outcome"] != b.outcome(): bad.append("outcome")
	if s["turn_owner"] != "player" or s["turn_owner"] != b.turn_owner: bad.append("turn_owner")
	if s["first_move"] != "player" or s["first_move"] != b.first_move: bad.append("first_move")
	if s["player_hq_abilities"] != b.board.PLAYER_HQ.abilities: bad.append("player_hq_abilities")
	if s["enemy_hq_abilities"] != b.board.ENEMY_HQ.abilities: bad.append("enemy_hq_abilities")
	if s["equip_slots"] != 2: bad.append("equip_slots")
	if s["counter_slots"] != 3: bad.append("counter_slots")
	_check(bad.is_empty(), "[4] 18 个标量字段与 Battle / HQ 实际值逐项一致（不一致：%s）" % ("、".join(bad) if not bad.is_empty() else "无"))

	b.board.ENEMY_HQ.hp = 0
	var s2 := b.snapshot()
	_check(s2["is_over"] == true and s2["outcome"] == "WIN" and s2["enemy_hq_hp"] == 0,
		"[4] 敌方 HQ 归零后 is_over=true、outcome='WIN'、enemy_hq_hp=0（快照实时计算，不是缓存）")


# ---------------------------------------------------------------- [5] 稳定性

func _test_stable() -> void:
	print("[5] 稳定性：多次调用 / 状态变化后 key 集合不变；顶层是副本")
	var b := _new_battle()
	var s0 := b.snapshot()
	var keys0: Array = _sorted(s0.keys())
	var again := b.snapshot()
	var stable: bool = _sorted(again.keys()) == keys0 and s0.size() == again.size() and s0.size() == 40

	b.board.place(_unit("s_foe", 5, 1, "enemy"), "front", 1)
	b.set_nation("player", "mondstadt")
	b.charge_event("player", "turn_start")
	b.add_equip("player", {"id": "e2", "name": "E2", "unit_class": "infantry", "attack": 1, "defense": 0})
	b.energy = 2
	var s1 := b.snapshot()
	var missing: Array[String] = []
	for k in TOP_KEYS:
		if not s1.has(k):
			missing.append(k)
	var extra: Array[String] = []
	for k in s1.keys():
		if not TOP_KEYS.has(str(k)):
			extra.append(str(k))
	_check(stable, "[5] 连调两次 snapshot()：顶层 key 集合与数量完全一致（40）")
	_check(missing.is_empty() and extra.is_empty() and s1.size() == 40,
		"[5] 放置单位/设国家/充能/装装备/改能量后，顶层 key 仍是同样的 40 个（缺：%s；多：%s）" % [
			"、".join(missing) if not missing.is_empty() else "无", "、".join(extra) if not extra.is_empty() else "无"])

	s1.erase("energy")
	var s2 := b.snapshot()
	_check(s2.has("energy") and s2["energy"] == 2 and s0.size() == 40,
		"[5] 对返回值 erase('energy') 后下一次快照仍有 energy=2（每次都是新顶层字典，不污染内部状态）")


# ---------------------------------------------------------------- [6] 嵌套形状锁

func _test_nested() -> void:
	print("[6] 嵌套形状锁：写死期望，逐条断言真实 snapshot() 的嵌套结构")
	var b := _new_battle()
	var ally := _unit("s_ally", 10, 2, "player")
	var foe := _unit("s_foe", 8, 3, "enemy")
	var placed: bool = b.board.place(ally, "player_support", 2) and b.board.place(foe, "front", 1)

	# 场地：打出一张被动场地卡 f01（fld_f01 = passive，不触发 on_deploy 改盘面）
	var field_card: Card = b._card_by_id("f01")
	b.hand.append(field_card)
	b.energy = 10
	var laid: bool = b.play_card(field_card, null)

	# 制式装备：两方各一件；敌方规格额外带一个 extra 字段（equips 允许数据侧多带字段）
	var eq_p: bool = b.add_equip("player", {"id": "s_equip", "name": "SchemaEquip", "unit_class": "infantry", "attack": 1, "defense": 2})
	var eq_e: bool = b.add_equip("enemy", {"id": "s_equip_e", "name": "EnemyEquip", "unit_class": "tank", "attack": 2, "defense": 3, "extra": "x"})

	# 国家：蒙德 + 回合开始充能；claimed 塞一个阈值（验证 claimed[i] 是 int）
	var set_ok: bool = b.set_nation("player", "mondstadt")
	b.charge_event("player", "turn_start")
	b.nation_claimed["player"].append(3)

	# HQ 能力列表与 active_used：塞 String（验证元素类型）
	var ab1: Array[String] = ["nat_mondstadt_a"]
	var ab2: Array[String] = ["schema_probe"]
	b.board.PLAYER_HQ.abilities = ab1
	b.board.ENEMY_HQ.abilities = ab2
	b.active_used["player"].append("schema_probe")

	# 墓地：真实走一次 _sweep_dead → _remove_unit，产出一条阵亡记录（s_grave 不是卡 id → 走 fallback 规格）
	var dead_u := _unit("s_grave", 1, 1, "player")
	var dead_placed: bool = b.board.place(dead_u, "player_support", 3)
	dead_u.hp = 0
	b._sweep_dead()

	# 待抉择：打出一张抉择牌（研发·自由风纪）生成 pending_choice
	var research: Card = b._card_by_id("res_mondstadt")
	b.hand.append(research)
	b.energy = 12
	var choice_played: bool = b.play_card(research, null)
	var s := b.snapshot()

	# --- [6.1] lines：三条线 × 5 槽，槽内只有 Unit 或 null
	var lines_shape_ok: bool = _same_keys(s["lines"], LINE_KEYS)
	var line_bad: Array[String] = []
	for line in LINE_KEYS:
		var arr: Variant = s["lines"].get(line, null)
		if typeof(arr) != TYPE_ARRAY or (arr as Array).size() != 5:
			lines_shape_ok = false
			continue
		for i in range((arr as Array).size()):
			var cell: Variant = (arr as Array)[i]
			if cell != null and not (cell is Unit):
				line_bad.append("%s[%d]" % [line, i])
	_check(placed and lines_shape_ok and line_bad.is_empty(),
		"[6] lines：写死三条线 × 5 槽，槽内只有 Unit 或 null（异常槽：%s）" % ("、".join(line_bad) if not line_bad.is_empty() else "无"))

	# --- [6.2] lines 槽位指向放置的 Unit；order 三线皆为 Array[Unit]（只含存活非 HQ）
	var order_shape_ok: bool = _same_keys(s["order"], LINE_KEYS)
	var order_bad: Array[String] = []
	for line in LINE_KEYS:
		var arr2: Variant = s["order"].get(line, null)
		if typeof(arr2) != TYPE_ARRAY:
			order_shape_ok = false
			continue
		for u in (arr2 as Array):
			if not (u is Unit):
				order_bad.append(line)
	_check(placed and s["lines"]["player_support"][2] == ally and s["lines"]["front"][1] == foe
		and order_shape_ok and order_bad.is_empty()
		and s["order"]["player_support"] == [ally] and s["order"]["front"] == [foe]
		and (s["order"]["enemy_support"] as Array).is_empty(),
		"[6] lines 槽位指向放置的 Unit；order 三线皆为 Array[Unit]（存活非 HQ：player_support=[ally]、front=[foe]、enemy_support=[]）")

	# --- [6.3] lines 里的单位条目是 Unit 对象：37 个字段写死期望类型
	var unit_bad: Array[String] = []
	for k in UNIT_FIELDS.keys():
		var v: Variant = ally.get(str(k))
		if typeof(v) != int(UNIT_FIELDS[k]):
			unit_bad.append("%s(期望 %s 实际 %s)" % [str(k), type_string(int(UNIT_FIELDS[k])), type_string(typeof(v))])
	_check(unit_bad.is_empty() and ally.display_name == "s_ally" and ally.owner == "player"
		and ally.hp == 10 and ally.attack == 2 and ally.is_hq == false,
		"[6] lines 里的单位条目是 Unit 对象：37 个字段写死期望类型全部对型（异常：%s）" % ("、".join(unit_bad) if not unit_bad.is_empty() else "无"))

	# --- [6.4] 两条支援线槽 0 的 HQ 也是 Unit
	var phq: Unit = s["lines"]["player_support"][0]
	var ehq: Unit = s["lines"]["enemy_support"][0]
	_check(phq == b.board.PLAYER_HQ and ehq == b.board.ENEMY_HQ and phq.is_hq and ehq.is_hq
		and phq.owner == "player" and ehq.owner == "enemy" and typeof(phq.abilities) == TYPE_ARRAY,
		"[6] 两条支援线槽 0 的 HQ 也是 Unit（is_hq=true、owner 正确、abilities 为 Array）")

	# --- [6.5] 5 个 Card 数组的元素全是 Card
	var card_bad: Array[String] = []
	for key in ["hand", "enemy_hand", "deck_cards", "discard_cards", "enemy_discard_cards"]:
		var carr: Variant = s[key]
		if typeof(carr) != TYPE_ARRAY:
			card_bad.append(key)
			continue
		for i in range((carr as Array).size()):
			if not ((carr as Array)[i] is Card):
				card_bad.append("%s[%d]" % [key, i])
	_check(card_bad.is_empty() and (s["hand"] as Array).size() > 0 and (s["discard_cards"] as Array).size() >= 1,
		"[6] 5 个 Card 数组（hand / enemy_hand / deck_cards / discard_cards / enemy_discard_cards）元素全是 Card（异常：%s）" % ("、".join(card_bad) if not card_bad.is_empty() else "无"))

	# --- [6.6] hand[0] 是 Card 对象：22 个字段写死期望类型
	var c0: Card = s["hand"][0]
	var card_field_bad: Array[String] = []
	for k in CARD_FIELDS.keys():
		var cv: Variant = c0.get(str(k))
		if typeof(cv) != int(CARD_FIELDS[k]):
			card_field_bad.append("%s(期望 %s 实际 %s)" % [str(k), type_string(int(CARD_FIELDS[k])), type_string(typeof(cv))])
	_check(card_field_bad.is_empty() and c0 == b.hand[0],
		"[6] hand[0] 是 Card 对象且 == battle.hand[0]：22 个字段写死期望类型全部对型（异常：%s）" % ("、".join(card_field_bad) if not card_field_bad.is_empty() else "无"))

	# --- [6.7] fields.player[0] 是精确 4 字段字典
	var fp: Variant = s["fields"].get("player", null)
	var field_ok: bool = laid and typeof(fp) == TYPE_ARRAY and (fp as Array).size() == 1 and typeof((fp as Array)[0]) == TYPE_DICTIONARY
	if field_ok:
		var f0: Dictionary = (fp as Array)[0]
		field_ok = _same_keys(f0, FIELD_ENTRY_KEYS) and typeof(f0["id"]) == TYPE_STRING and typeof(f0["name"]) == TYPE_STRING \
			and typeof(f0["abilities"]) == TYPE_ARRAY and typeof(f0["turns"]) == TYPE_INT
		if field_ok:
			for a in (f0["abilities"] as Array):
				if typeof(a) != TYPE_STRING:
					field_ok = false
		field_ok = field_ok and f0["id"] == "f01" and f0["name"] == field_card.display_name \
			and f0["abilities"] == field_card.abilities and f0["turns"] == 2
	_check(field_ok and s["fields"]["enemy"] == [],
		"[6] fields.player[0] 是写死 4 字段字典 {id:String, name:String, abilities:Array[String], turns:int}，值来自打出的场地卡（f01 / 悬木人 / turns=2）；fields.enemy 为空")

	# --- [6.8] equips.player[0] / equips.enemy[0]：5 个必备字段对型；额外字段原样保留
	var ep: Variant = (s["equips"]["player"] as Array)[0] if (s["equips"]["player"] as Array).size() > 0 else null
	var ee: Variant = (s["equips"]["enemy"] as Array)[0] if (s["equips"]["enemy"] as Array).size() > 0 else null
	var equip_ok: bool = eq_p and eq_e and typeof(ep) == TYPE_DICTIONARY and typeof(ee) == TYPE_DICTIONARY
	if equip_ok:
		for d in [ep, ee]:
			for ek in ["id", "name", "unit_class"]:
				if typeof((d as Dictionary).get(ek)) != TYPE_STRING:
					equip_ok = false
			for ek2 in ["attack", "defense"]:
				if typeof((d as Dictionary).get(ek2)) != TYPE_INT:
					equip_ok = false
		equip_ok = equip_ok and (ep as Dictionary)["id"] == "s_equip" and (ep as Dictionary)["unit_class"] == "infantry" \
			and (ep as Dictionary)["attack"] == 1 and (ep as Dictionary)["defense"] == 2 and (ee as Dictionary).get("extra") == "x"
	_check(equip_ok,
		"[6] equips.player[0] / equips.enemy[0]：id / name / unit_class 为 String、attack / defense 为 int；敌方规格的额外字段 extra 原样保留")

	# --- [6.9] nation.player.payoffs[0]：精确 5 字段；claimed 为 Array[int]
	var pn: Dictionary = s["nation"]["player"]
	var pay_ok: bool = typeof(pn.get("payoffs")) == TYPE_ARRAY and (pn["payoffs"] as Array).size() >= 1 and typeof((pn["payoffs"] as Array)[0]) == TYPE_DICTIONARY
	if pay_ok:
		var p0: Dictionary = (pn["payoffs"] as Array)[0]
		pay_ok = _same_keys(p0, PAYOFF_ENTRY_KEYS) and typeof(p0.get("threshold")) == TYPE_INT and typeof(p0.get("name")) == TYPE_STRING \
			and typeof(p0.get("desc")) == TYPE_STRING and typeof(p0.get("affordable")) == TYPE_BOOL and typeof(p0.get("times")) == TYPE_INT \
			and p0["threshold"] == 3 and p0["times"] == 1
	var claimed_ok: bool = typeof(pn.get("claimed")) == TYPE_ARRAY and pn["claimed"] == [3] and typeof((pn["claimed"] as Array)[0]) == TYPE_INT
	_check(set_ok and pay_ok and claimed_ok and typeof(pn.get("charge")) == TYPE_INT and pn["charge"] == 1,
		"[6] nation.player.payoffs[0] 是写死 5 字段字典 {threshold:int, name:String, desc:String, affordable:bool, times:int}（threshold=3、times=1）；claimed 为 Array[int]（[3]）；charge 为 int")

	# --- [6.10] nation.player.style_a / style_b：非空时精确 8 字段
	var style_ok: bool = true
	for slot in ["style_a", "style_b"]:
		var st: Variant = pn.get(slot)
		if typeof(st) != TYPE_DICTIONARY or (st as Dictionary).is_empty() or not _same_keys(st, STYLE_ENTRY_KEYS):
			style_ok = false
			continue
		var sd: Dictionary = st
		if typeof(sd.get("id")) != TYPE_STRING or typeof(sd.get("name")) != TYPE_STRING or typeof(sd.get("desc")) != TYPE_STRING \
				or typeof(sd.get("cost")) != TYPE_INT or typeof(sd.get("scope")) != TYPE_STRING \
				or typeof(sd.get("needs_target")) != TYPE_BOOL or typeof(sd.get("ready")) != TYPE_BOOL \
				or typeof(sd.get("reason")) != TYPE_STRING or not (sd["reason"] in ["", "used", "energy"]):
			style_ok = false
	if style_ok:
		style_ok = (pn["style_a"] as Dictionary)["id"] == "nat_mondstadt_a" and (pn["style_b"] as Dictionary)["id"] == "nat_mondstadt_b"
	_check(style_ok,
		"[6] nation.player.style_a / style_b 非空且各为写死 8 字段字典 {id,name,desc: String, cost:int, scope:String, needs_target,ready:bool, reason:String}；蒙德两技能齐全")

	# --- [6.11] pending_choice 活动态：选项字典是卡数据 choice 的原样透传
	var pc: Dictionary = s["pending_choice"]
	var pc_ok: bool = choice_played and _same_keys(pc, ["active", "owner", "source_name", "options"]) \
		and typeof(pc.get("active")) == TYPE_BOOL and typeof(pc.get("owner")) == TYPE_STRING \
		and typeof(pc.get("source_name")) == TYPE_STRING and typeof(pc.get("options")) == TYPE_ARRAY \
		and pc["active"] == true and pc["owner"] == "player" and pc["source_name"] == research.display_name \
		and (pc["options"] as Array).size() == 2
	if pc_ok:
		for o in (pc["options"] as Array):
			if typeof(o) != TYPE_DICTIONARY or not _same_keys(o, CHOICE_OPTION_KEYS):
				pc_ok = false
				continue
			for okv in (o as Dictionary).values():
				if typeof(okv) != TYPE_STRING:
					pc_ok = false
		if pc_ok:
			pc_ok = (pc["options"] as Array)[0] == research.choice[0] and (pc["options"] as Array)[1] == research.choice[1] \
				and (pc["options"] as Array)[0]["add_card"] == "res_mondstadt_1"
	_check(pc_ok,
		"[6] pending_choice 活动态：{active:bool, owner:String, source_name:String, options:Array}；2 个选项字典各 5 个 String 字段（label/desc/label_en/desc_en/add_card），内容 == research.choice 原样透传")

	# --- [6.12] grave[0]：精确 3 字段；card 精确 12 字段
	var g_ok: bool = dead_placed and typeof(s["grave"]) == TYPE_ARRAY and (s["grave"] as Array).size() == 1 and typeof((s["grave"] as Array)[0]) == TYPE_DICTIONARY
	if g_ok:
		var g0: Dictionary = (s["grave"] as Array)[0]
		g_ok = _same_keys(g0, GRAVE_ENTRY_KEYS) and typeof(g0.get("owner")) == TYPE_STRING and typeof(g0.get("name")) == TYPE_STRING \
			and typeof(g0.get("card")) == TYPE_DICTIONARY and g0["owner"] == "player" and g0["name"] == dead_u.display_name
		if g_ok:
			var spec: Dictionary = g0["card"]
			g_ok = _same_keys(spec, GRAVE_CARD_KEYS) and typeof(spec.get("id")) == TYPE_STRING and typeof(spec.get("name")) == TYPE_STRING \
				and typeof(spec.get("type")) == TYPE_STRING and typeof(spec.get("cost")) == TYPE_INT and typeof(spec.get("attack")) == TYPE_INT \
				and typeof(spec.get("defense")) == TYPE_INT and typeof(spec.get("element")) == TYPE_STRING and typeof(spec.get("unit_class")) == TYPE_STRING \
				and typeof(spec.get("keywords")) == TYPE_ARRAY and typeof(spec.get("abilities")) == TYPE_ARRAY \
				and typeof(spec.get("operation_cost")) == TYPE_INT and typeof(spec.get("count")) == TYPE_INT \
				and spec["id"] == "s_grave" and spec["type"] == "unit" and spec["count"] == 1 \
				and spec["defense"] == dead_u.max_hp and spec["cost"] == dead_u.operation_cost
			if g_ok:
				for sub in ["keywords", "abilities"]:
					for x in (spec[sub] as Array):
						if typeof(x) != TYPE_STRING:
							g_ok = false
	_check(g_ok,
		"[6] grave[0] 是写死 {owner:String, card:Dictionary, name:String}；card 精确 12 字段（id/name/type/element/unit_class:String, cost/attack/defense/operation_cost/count:int, keywords/abilities:Array[String]）")

	# --- [6.13] HQ 能力表 / active_used：Array[String]；line_capacity / line_used：三线 int
	var hq_ok: bool = typeof(s["player_hq_abilities"]) == TYPE_ARRAY and typeof(s["enemy_hq_abilities"]) == TYPE_ARRAY
	if hq_ok:
		for key in ["player_hq_abilities", "enemy_hq_abilities"]:
			for x in (s[key] as Array):
				if typeof(x) != TYPE_STRING:
					hq_ok = false
		hq_ok = hq_ok and s["player_hq_abilities"] == ["nat_mondstadt_a"] and s["enemy_hq_abilities"] == ["schema_probe"]
	var au: Dictionary = s["active_used"]
	var au_ok: bool = _same_keys(au, SIDES) and typeof(au.get("player")) == TYPE_ARRAY and typeof(au.get("enemy")) == TYPE_ARRAY
	if au_ok:
		for x in (au["player"] as Array):
			if typeof(x) != TYPE_STRING:
				au_ok = false
		au_ok = au_ok and au["player"] == ["schema_probe"] and (au["enemy"] as Array).is_empty()
	var lc: Dictionary = s["line_capacity"]
	var lu: Dictionary = s["line_used"]
	var nums_ok: bool = _same_keys(lc, LINE_KEYS) and _same_keys(lu, LINE_KEYS)
	for lk in LINE_KEYS:
		if typeof(lc.get(lk)) != TYPE_INT or typeof(lu.get(lk)) != TYPE_INT:
			nums_ok = false
	_check(hq_ok and au_ok and nums_ok and lu["player_support"] == 1 and lu["front"] == 1 and lu["enemy_support"] == 0,
		"[6] player_hq_abilities / enemy_hq_abilities 为 Array[String]；active_used.player 为 Array[String]；line_capacity / line_used 三线值全为 int（已用 1/1/0：阵亡的 s_grave 不计入）")


# ---------------------------------------------------------------- 断言 / 夹具

func _check(condition: bool, message: String) -> void:
	checks += 1
	if condition:
		print("  [ok]   %s" % message)
	else:
		fails += 1
		printerr("  [FAIL] %s" % message)


func _finish() -> void:
	if checks != EXPECTED_CHECKS:
		printerr("  [FAIL] [COVERAGE] 覆盖不完整：本文件应执行 %d 项检查，实际 %d 项" % [EXPECTED_CHECKS, checks])
		fails += 1
	print("---------------------------------------")
	print("共 %d 项检查，失败 %d 项" % [checks, fails])
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, EXPECTED_CHECKS])
	if fails == 0:
		print("PASS")
		quit(0)
	else:
		print("FAIL")
		quit(1)


func _new_battle() -> Battle:
	var b := Battle.new()
	var player := Unit.from_dict({"id": "player", "name": "旅行者", "hp": 60})
	var enemy := Unit.from_dict({"id": "enemy", "name": "训练假人", "hp": 9999})
	var enemies: Array[Unit] = [enemy]
	b.setup(player, enemies, _unit_only_cards(), table, 20261221)
	b.first_move = "player"
	b.start_battle()
	b.begin_first_turn()
	b.energy = 10
	return b


## 只用单位卡（含指令卡的话 AI 可能把木桩打死；见 ui_snapshot_test 的同款夹具）。
func _unit_only_cards() -> Array[Card]:
	var out: Array[Card] = []
	for c in DataLoader.load_cards():
		if c.type == "unit":
			out.append(c)
	return out


func _unit(id: String, hp: int, attack: int = 1, owner: String = "player") -> Unit:
	return Unit.from_dict({"id": id, "name": id, "hp": hp, "attack": attack, "owner": owner})


func _sorted(v: Variant) -> Array:
	var out: Array = []
	for k in (v as Array):
		out.append(str(k))
	out.sort()
	return out


func _unique(arr: Array) -> Array:
	var seen: Dictionary = {}
	for x in arr:
		seen[str(x)] = true
	return seen.keys()


func _same_keys(d: Dictionary, expected: Array) -> bool:
	return _sorted(d.keys()) == _sorted(expected)


func _buckets_ok(d: Variant) -> bool:
	if typeof(d) != TYPE_DICTIONARY or not _same_keys(d, SIDES):
		return false
	for side in SIDES:
		if typeof(d[side]) != TYPE_ARRAY:
			return false
	return true
