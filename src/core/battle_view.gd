extends RefCounted
## Battle 快照的强类型只读读层 + 运行时 schema 校验（第二十七轮，架构总览 §7 第 4 项）。
##
## 契约文档：docs/snapshot-schema.md。`Battle.snapshot()` 的 40 个顶层 key 由
## tests/snapshot_schema_test.gd 锁住；本类把同一份契约做成「有类型的 getter + validate()」，
## 让消费方写 `view.energy()` 而不是 `sheet.get("energy")`，在改坏 key / 嵌套形状时能当场报出位置。
##
## 用法（不要 class_name，用 preload 常量）：
##     const BattleViewScript := preload("res://src/core/battle_view.gd")
##     var view := BattleViewScript.of(battle.snapshot())
##     var errors: Array[String] = view.validate()   # 空 = 合格；不抛异常、只返回问题列表
##     var e: int = view.energy()
##     var u: Unit = view.unit_at("front", 0)        # 越界 / 空槽 / 非法线名 → null
##
## 只读约定：本类没有任何 setter。`_s` 存的是传入快照字典本身（不复制）；容器型 getter
## （lines() / hand() / nation() …）返回的仍是快照里的那个容器（零拷贝），元素 Unit / Card
## 更是对局中的同一批对象。只读是 API 约定，不是隔离副本；要改请改自己的 duplicate(true)。
##
## 对破坏值友好：of() 收到非 Dictionary、getter 遇到类型不符的值时都不崩 —— getter 按该
## 返回类型的零值兜底（0 / false / "" / [] / {} / null）；具体哪里坏了看 validate()。
##
## 说明：快照的 lines / order / hand 等数组里放的是 `Unit` / `Card` 对象，不是字典；
## validate() 对这些位置只校验对象类（Unit / Card），它们的字段表由 snapshot_schema_test
## 的嵌套形状锁逐项锁住。

## 自引用 preload：静态工厂 of() 的返回类型要用脚本自身。GDScript 允许脚本预加载自己。
const SelfScript := preload("res://src/core/battle_view.gd")

## core 的 40 个顶层 key，顺序与 docs/snapshot-schema.md §2.6 一致。
const CORE_KEYS: Array[String] = [
	"hand", "enemy_hand", "lines", "order", "player_hq_hp", "enemy_hq_hp", "player_hq_max", "enemy_hq_max",
	"energy", "max_energy", "enemy_energy", "enemy_max_energy", "turn", "opening_phase", "is_over", "outcome",
	"log", "log_lines", "turn_owner", "fields", "equips", "equip_slots", "first_move", "deck_left",
	"enemy_deck_left", "player_hq_abilities", "enemy_hq_abilities", "active_used", "draw_blocked",
	"counter_slots", "counter_count", "nation", "insight", "grave", "line_capacity", "line_used",
	"pending_choice", "deck_cards", "discard_cards", "enemy_discard_cards",
]

## UI 侧（battle_screen）包装快照时追加的 key：validate() 允许它们存在，但不当成 core 契约。
const UI_EXTRA_KEYS: Array[String] = ["legal_targets", "legal_moves", "legal_attacks", "legal_deploy_targets"]

## 40 个顶层 key 的运行时 typeof()（docs §2.6 的分组：9 Array + 12 Dictionary + 13 int + 2 bool + 4 String）。
const TOP_TYPES: Dictionary = {
	"hand": TYPE_ARRAY, "enemy_hand": TYPE_ARRAY, "lines": TYPE_DICTIONARY, "order": TYPE_DICTIONARY,
	"player_hq_hp": TYPE_INT, "enemy_hq_hp": TYPE_INT, "player_hq_max": TYPE_INT, "enemy_hq_max": TYPE_INT,
	"energy": TYPE_INT, "max_energy": TYPE_INT, "enemy_energy": TYPE_INT, "enemy_max_energy": TYPE_INT,
	"turn": TYPE_INT, "opening_phase": TYPE_BOOL, "is_over": TYPE_BOOL, "outcome": TYPE_STRING,
	"log": TYPE_STRING, "log_lines": TYPE_ARRAY, "turn_owner": TYPE_STRING, "fields": TYPE_DICTIONARY,
	"equips": TYPE_DICTIONARY, "equip_slots": TYPE_INT, "first_move": TYPE_STRING, "deck_left": TYPE_INT,
	"enemy_deck_left": TYPE_INT, "player_hq_abilities": TYPE_ARRAY, "enemy_hq_abilities": TYPE_ARRAY,
	"active_used": TYPE_DICTIONARY, "draw_blocked": TYPE_DICTIONARY, "counter_slots": TYPE_INT,
	"counter_count": TYPE_DICTIONARY, "nation": TYPE_DICTIONARY, "insight": TYPE_DICTIONARY,
	"grave": TYPE_ARRAY, "line_capacity": TYPE_DICTIONARY, "line_used": TYPE_DICTIONARY,
	"pending_choice": TYPE_DICTIONARY, "deck_cards": TYPE_ARRAY, "discard_cards": TYPE_ARRAY,
	"enemy_discard_cards": TYPE_ARRAY,
}

## 嵌套形状（与 docs/snapshot-schema.md §4 与 snapshot_schema_test [6] 一一对应）。
const SIDES: Array[String] = ["player", "enemy"]
const LINE_KEYS: Array[String] = ["enemy_support", "front", "player_support"]
const SLOT_COUNT := 5
const CARD_ARRAY_KEYS: Array[String] = ["hand", "enemy_hand", "deck_cards", "discard_cards", "enemy_discard_cards"]
const STRING_ARRAY_KEYS: Array[String] = ["log_lines", "player_hq_abilities", "enemy_hq_abilities"]

## fields.player[i] / fields.enemy[i]：精确 4 个 key。
const FIELD_ENTRY_TYPES: Dictionary = {
	"id": TYPE_STRING, "name": TYPE_STRING, "abilities": TYPE_ARRAY, "turns": TYPE_INT,
}
## equips.player[i] / equips.enemy[i]：至少这 5 个 key（规格字典可带额外字段，见 stat_rules.add_equip）。
const EQUIP_REQUIRED_TYPES: Dictionary = {
	"id": TYPE_STRING, "name": TYPE_STRING, "unit_class": TYPE_STRING, "attack": TYPE_INT, "defense": TYPE_INT,
}
## nation.player / nation.enemy：精确 9 个 key（nation_rules.nation_state）。
const NATION_ENTRY_TYPES: Dictionary = {
	"id": TYPE_STRING, "name": TYPE_STRING, "charge": TYPE_INT, "max": TYPE_INT, "charge_name": TYPE_STRING,
	"claimed": TYPE_ARRAY, "payoffs": TYPE_ARRAY, "style_a": TYPE_DICTIONARY, "style_b": TYPE_DICTIONARY,
}
## nation.*.payoffs[i]：精确 5 个 key。
const PAYOFF_ENTRY_TYPES: Dictionary = {
	"threshold": TYPE_INT, "name": TYPE_STRING, "desc": TYPE_STRING, "affordable": TYPE_BOOL, "times": TYPE_INT,
}
## nation.*.style_a / style_b：非空时精确 8 个 key；空字典 `{}` 表示无该流派技能。
const STYLE_ENTRY_TYPES: Dictionary = {
	"id": TYPE_STRING, "name": TYPE_STRING, "desc": TYPE_STRING, "cost": TYPE_INT, "scope": TYPE_STRING,
	"needs_target": TYPE_BOOL, "ready": TYPE_BOOL, "reason": TYPE_STRING,
}
const STYLE_REASONS: Array[String] = ["", "used", "energy"]
## pending_choice：精确 4 个 key；options[i] 是选项字典（由卡数据 choice 透传，至少 label:String）。
const PENDING_CHOICE_TYPES: Dictionary = {
	"active": TYPE_BOOL, "owner": TYPE_STRING, "source_name": TYPE_STRING, "options": TYPE_ARRAY,
}
## grave[i]：精确 3 个 key；grave[i].card 是还魂用的单位卡规格，精确 12 个 key。
const GRAVE_ENTRY_TYPES: Dictionary = {"owner": TYPE_STRING, "card": TYPE_DICTIONARY, "name": TYPE_STRING}
const GRAVE_CARD_TYPES: Dictionary = {
	"id": TYPE_STRING, "name": TYPE_STRING, "type": TYPE_STRING, "cost": TYPE_INT, "attack": TYPE_INT,
	"defense": TYPE_INT, "element": TYPE_STRING, "unit_class": TYPE_STRING, "keywords": TYPE_ARRAY,
	"abilities": TYPE_ARRAY, "operation_cost": TYPE_INT, "count": TYPE_INT,
}

var _s: Dictionary = {}
var _input_ok: bool = false
var _input_type: String = "null"


func _init(raw: Variant = null) -> void:
	_input_type = _describe(raw)
	if typeof(raw) == TYPE_DICTIONARY:
		_s = raw
		_input_ok = true


## 入口：永远返回一个 BattleView（不崩、不复制）。raw 不是 Dictionary 时返回的视图
## validate() 非空、所有 getter 返回零值。也支持 `BattleViewScript.new(snapshot)`。
static func of(raw: Variant = null) -> SelfScript:
	return new(raw)


## 底层快照字典（只读！不是副本）。非 Dictionary 输入时返回空字典。
func raw() -> Dictionary:
	return _s


# ============================================================ 40 个顶层 key 的带类型 getter
# 标量 getter 遇到类型不符的值时返回该类型的零值；容器 getter 遇到非容器时返回空容器。

func hand() -> Array:
	return _arr("hand")


func enemy_hand() -> Array:
	return _arr("enemy_hand")


func lines() -> Dictionary:
	return _dict("lines")


func order() -> Dictionary:
	return _dict("order")


func player_hq_hp() -> int:
	return _int("player_hq_hp")


func enemy_hq_hp() -> int:
	return _int("enemy_hq_hp")


func player_hq_max() -> int:
	return _int("player_hq_max")


func enemy_hq_max() -> int:
	return _int("enemy_hq_max")


func energy() -> int:
	return _int("energy")


func max_energy() -> int:
	return _int("max_energy")


func enemy_energy() -> int:
	return _int("enemy_energy")


func enemy_max_energy() -> int:
	return _int("enemy_max_energy")


func turn() -> int:
	return _int("turn")


func opening_phase() -> bool:
	return _bool("opening_phase")


func is_over() -> bool:
	return _bool("is_over")


func outcome() -> String:
	return _string("outcome")


func log() -> String:
	return _string("log")


func log_lines() -> Array:
	return _arr("log_lines")


func turn_owner() -> String:
	return _string("turn_owner")


func fields() -> Dictionary:
	return _dict("fields")


func equips() -> Dictionary:
	return _dict("equips")


func equip_slots() -> int:
	return _int("equip_slots")


func first_move() -> String:
	return _string("first_move")


func deck_left() -> int:
	return _int("deck_left")


func enemy_deck_left() -> int:
	return _int("enemy_deck_left")


func player_hq_abilities() -> Array:
	return _arr("player_hq_abilities")


func enemy_hq_abilities() -> Array:
	return _arr("enemy_hq_abilities")


func active_used() -> Dictionary:
	return _dict("active_used")


func draw_blocked() -> Dictionary:
	return _dict("draw_blocked")


func counter_slots() -> int:
	return _int("counter_slots")


func counter_count() -> Dictionary:
	return _dict("counter_count")


func nation() -> Dictionary:
	return _dict("nation")


func insight() -> Dictionary:
	return _dict("insight")


func grave() -> Array:
	return _arr("grave")


func line_capacity() -> Dictionary:
	return _dict("line_capacity")


func line_used() -> Dictionary:
	return _dict("line_used")


func pending_choice() -> Dictionary:
	return _dict("pending_choice")


func deck_cards() -> Array:
	return _arr("deck_cards")


func discard_cards() -> Array:
	return _arr("discard_cards")


func enemy_discard_cards() -> Array:
	return _arr("enemy_discard_cards")


# ============================================================ 嵌套 / 按方按线的便捷 getter
# 非法参数一律返回零值，不报错、不崩。

## lines[line_name]：该线 5 个座位槽（元素 Unit 或 null）；线名非法 → []。
func line(line_name: String) -> Array:
	var v: Variant = lines().get(line_name, [])
	return v if typeof(v) == TYPE_ARRAY else []


## lines[line_name][index]：Unit 或 null（空槽 / 越界 / 非法线名 → null）。
func unit_at(line_name: String, index: int) -> Unit:
	var cells := line(line_name)
	if index < 0 or index >= cells.size():
		return null
	var cell: Variant = cells[index]
	if cell is Unit:
		return cell as Unit
	return null


## order[line_name]：该线显示顺序（只含存活非 HQ，Unit 数组）；线名非法 → []。
func ordered(line_name: String) -> Array:
	var v: Variant = order().get(line_name, [])
	return v if typeof(v) == TYPE_ARRAY else []


## line_capacity[line_name]：该线可放单位数（不含 HQ 槽）；线名非法 → 0。
func capacity_of(line_name: String) -> int:
	return _dict_int("line_capacity", line_name)


## line_used[line_name]：该线已占用的存活非 HQ 单位数；线名非法 → 0。
func used_of(line_name: String) -> int:
	return _dict_int("line_used", line_name)


## fields[side]：该方场地条目数组（元素 {id, name, abilities, turns}）；side 非法 → []。
func fields_of(side: String) -> Array:
	return _side_arr("fields", side)


## equips[side]：该方制式装备规格数组；side 非法 → []。
func equips_of(side: String) -> Array:
	return _side_arr("equips", side)


## player_hq_abilities / enemy_hq_abilities；side 非法 → []。
func hq_abilities_of(side: String) -> Array:
	if side == "player":
		return player_hq_abilities()
	if side == "enemy":
		return enemy_hq_abilities()
	return []


## active_used[side]：该方本回合已用主动技能 id 数组；side 非法 → []。
func active_used_of(side: String) -> Array:
	return _side_arr("active_used", side)


## draw_blocked[side]：该方断抽剩余次数；side 非法 → 0。
func draw_blocked_of(side: String) -> int:
	return _side_int("draw_blocked", side)


## insight[side]：该方洞察资源；side 非法 → 0。
func insight_of(side: String) -> int:
	return _side_int("insight", side)


## counter_count[side]：该方反制席盖牌数（enemy 恒 -1）；side 非法 → 0。
func counter_count_of(side: String) -> int:
	return _side_int("counter_count", side)


## nation[side]：该方国情 / 流派面板字典；side 非法 → {}。
func nation_of(side: String) -> Dictionary:
	return _side_dict("nation", side)


## nation[side].payoffs：可花档位数组；side 非法 → []。
func payoffs_of(side: String) -> Array:
	var v: Variant = nation_of(side).get("payoffs", [])
	return v if typeof(v) == TYPE_ARRAY else []


## nation[side][slot]：slot 只能是 "style_a" / "style_b"；空字典 = 无该流派技能；非法 → {}。
func style_of(side: String, slot: String = "style_a") -> Dictionary:
	if slot != "style_a" and slot != "style_b":
		return {}
	var v: Variant = nation_of(side).get(slot, {})
	return v if typeof(v) == TYPE_DICTIONARY else {}


## pending_choice.active：是否有待抉择；类型不符 → false。
func pending_choice_active() -> bool:
	var v: Variant = pending_choice().get("active", false)
	if typeof(v) != TYPE_BOOL:
		return false
	return v == true


## pending_choice.options：待选选项字典数组；类型不符 → []。
func pending_choice_options() -> Array:
	var v: Variant = pending_choice().get("options", [])
	return v if typeof(v) == TYPE_ARRAY else []


## 按方取当前指挥点（"player" → energy()，"enemy" → enemy_energy()）；side 非法 → 0。
func energy_of(side: String) -> int:
	if side == "player":
		return energy()
	if side == "enemy":
		return enemy_energy()
	return 0


## 按方取指挥点上限；side 非法 → 0。
func max_energy_of(side: String) -> int:
	if side == "player":
		return max_energy()
	if side == "enemy":
		return enemy_max_energy()
	return 0


## 按方取总部当前血量；side 非法 → 0。
func hq_hp_of(side: String) -> int:
	if side == "player":
		return player_hq_hp()
	if side == "enemy":
		return enemy_hq_hp()
	return 0


## 按方取总部血量上限；side 非法 → 0。
func hq_max_of(side: String) -> int:
	if side == "player":
		return player_hq_max()
	if side == "enemy":
		return enemy_hq_max()
	return 0


# ============================================================ 运行时 schema 校验

## 校验整份快照：顶层 key 集合 / typeof + 全部嵌套形状（docs/snapshot-schema.md §4）。
## 返回问题列表（空 = 合格）。纯读：不改快照、不抛异常；同一个根因只报最具体的那一层。
## 允许 UI 追加的 legal_* 四个 key；其他未预期的顶层 key 会报错。
func validate() -> Array[String]:
	var errors: Array[String] = []
	if not _input_ok:
		errors.append("snapshot 不是 Dictionary（实际 %s）" % _input_type)
		return errors

	# --- 顶层：缺失 / 类型 / 未预期
	for k in CORE_KEYS:
		if not _s.has(k):
			errors.append("顶层缺少 key: %s" % k)
			continue
		var want: int = int(TOP_TYPES[k])
		if typeof(_s[k]) != want:
			errors.append("顶层 key 类型错误: %s（期望 %s，实际 %s）" % [k, type_string(want), _describe(_s[k])])
	for k in _s.keys():
		var ks := str(k)
		if not CORE_KEYS.has(ks) and not UI_EXTRA_KEYS.has(ks):
			errors.append("未预期的顶层 key: %s" % ks)

	# --- 嵌套：只在顶层存在且类型正确时继续，避免同一个根因刷出一堆派生错误
	for key in CARD_ARRAY_KEYS:
		if typeof(_s.get(key)) == TYPE_ARRAY:
			_validate_card_elements(key, _s[key], errors)
	for key in STRING_ARRAY_KEYS:
		if typeof(_s.get(key)) == TYPE_ARRAY:
			_validate_string_elements(_s[key], key, errors)
	if typeof(_s.get("lines")) == TYPE_DICTIONARY:
		_validate_lines(_s["lines"], errors)
	if typeof(_s.get("order")) == TYPE_DICTIONARY:
		_validate_order(_s["order"], errors)
	if typeof(_s.get("fields")) == TYPE_DICTIONARY:
		_validate_fields(_s["fields"], errors)
	if typeof(_s.get("equips")) == TYPE_DICTIONARY:
		_validate_equips(_s["equips"], errors)
	if typeof(_s.get("active_used")) == TYPE_DICTIONARY:
		_validate_side_string_arrays("active_used", _s["active_used"], errors)
	for key in ["draw_blocked", "insight", "counter_count"]:
		if typeof(_s.get(key)) == TYPE_DICTIONARY:
			_validate_side_ints(key, _s[key], errors)
	if typeof(_s.get("nation")) == TYPE_DICTIONARY:
		_validate_nation(_s["nation"], errors)
	if typeof(_s.get("grave")) == TYPE_ARRAY:
		_validate_grave(_s["grave"], errors)
	for key in ["line_capacity", "line_used"]:
		if typeof(_s.get(key)) == TYPE_DICTIONARY:
			_validate_line_ints(key, _s[key], errors)
	if typeof(_s.get("pending_choice")) == TYPE_DICTIONARY:
		_validate_pending_choice(_s["pending_choice"], errors)
	return errors


# ------------------------------------------------------------ 嵌套校验小件

func _validate_card_elements(key: String, arr: Array, errors: Array[String]) -> void:
	for i in range(arr.size()):
		if not (arr[i] is Card):
			errors.append("%s[%d] 应为 Card（实际 %s）" % [key, i, _describe(arr[i])])


func _validate_string_elements(arr: Array, path: String, errors: Array[String]) -> void:
	for i in range(arr.size()):
		if typeof(arr[i]) != TYPE_STRING:
			errors.append("%s[%d] 应为 String（实际 %s）" % [path, i, _describe(arr[i])])


func _validate_lines(v: Dictionary, errors: Array[String]) -> void:
	_check_keys_exact(v, LINE_KEYS, "lines", errors)
	for line_name in LINE_KEYS:
		if not v.has(line_name):
			continue
		var arr: Variant = v[line_name]
		var path := "lines." + line_name
		if typeof(arr) != TYPE_ARRAY:
			errors.append("%s 应为 Array（实际 %s）" % [path, _describe(arr)])
			continue
		var cells: Array = arr
		if cells.size() != SLOT_COUNT:
			errors.append("%s 长度应为 %d（实际 %d）" % [path, SLOT_COUNT, cells.size()])
		for i in range(cells.size()):
			var cell: Variant = cells[i]
			if cell != null and not (cell is Unit):
				errors.append("%s[%d] 应为 Unit 或 null（实际 %s）" % [path, i, _describe(cell)])


func _validate_order(v: Dictionary, errors: Array[String]) -> void:
	_check_keys_exact(v, LINE_KEYS, "order", errors)
	for line_name in LINE_KEYS:
		if not v.has(line_name):
			continue
		var arr: Variant = v[line_name]
		var path := "order." + line_name
		if typeof(arr) != TYPE_ARRAY:
			errors.append("%s 应为 Array（实际 %s）" % [path, _describe(arr)])
			continue
		var units: Array = arr
		for i in range(units.size()):
			if not (units[i] is Unit):
				errors.append("%s[%d] 应为 Unit（实际 %s）" % [path, i, _describe(units[i])])


func _validate_fields(v: Dictionary, errors: Array[String]) -> void:
	_check_keys_exact(v, SIDES, "fields", errors)
	for side in SIDES:
		if not v.has(side):
			continue
		var arr: Variant = v[side]
		if typeof(arr) != TYPE_ARRAY:
			errors.append("fields.%s 应为 Array（实际 %s）" % [side, _describe(arr)])
			continue
		var entries: Array = arr
		for i in range(entries.size()):
			var path := "fields.%s[%d]" % [side, i]
			if typeof(entries[i]) != TYPE_DICTIONARY:
				errors.append("%s 应为 Dictionary（实际 %s）" % [path, _describe(entries[i])])
				continue
			var entry: Dictionary = entries[i]
			_check_fields(entry, FIELD_ENTRY_TYPES, path, errors, true)
			if typeof(entry.get("abilities")) == TYPE_ARRAY:
				_validate_string_elements(entry["abilities"], path + ".abilities", errors)


func _validate_equips(v: Dictionary, errors: Array[String]) -> void:
	_check_keys_exact(v, SIDES, "equips", errors)
	for side in SIDES:
		if not v.has(side):
			continue
		var arr: Variant = v[side]
		if typeof(arr) != TYPE_ARRAY:
			errors.append("equips.%s 应为 Array（实际 %s）" % [side, _describe(arr)])
			continue
		var entries: Array = arr
		for i in range(entries.size()):
			var path := "equips.%s[%d]" % [side, i]
			if typeof(entries[i]) != TYPE_DICTIONARY:
				errors.append("%s 应为 Dictionary（实际 %s）" % [path, _describe(entries[i])])
				continue
			# 规格字典允许数据侧多带字段：只校验 5 个必备 key，不锁死 key 集合。
			_check_fields(entries[i], EQUIP_REQUIRED_TYPES, path, errors, false)


func _validate_side_string_arrays(key: String, v: Dictionary, errors: Array[String]) -> void:
	_check_keys_exact(v, SIDES, key, errors)
	for side in SIDES:
		if not v.has(side):
			continue
		var val: Variant = v[side]
		var path := "%s.%s" % [key, side]
		if typeof(val) != TYPE_ARRAY:
			errors.append("%s 应为 Array（实际 %s）" % [path, _describe(val)])
			continue
		_validate_string_elements(val, path, errors)


func _validate_side_ints(key: String, v: Dictionary, errors: Array[String]) -> void:
	_check_keys_exact(v, SIDES, key, errors)
	for side in SIDES:
		if not v.has(side):
			continue
		if typeof(v[side]) != TYPE_INT:
			errors.append("%s.%s 类型错误（期望 int，实际 %s）" % [key, side, _describe(v[side])])


func _validate_line_ints(key: String, v: Dictionary, errors: Array[String]) -> void:
	_check_keys_exact(v, LINE_KEYS, key, errors)
	for line_name in LINE_KEYS:
		if not v.has(line_name):
			continue
		if typeof(v[line_name]) != TYPE_INT:
			errors.append("%s.%s 类型错误（期望 int，实际 %s）" % [key, line_name, _describe(v[line_name])])


func _validate_nation(v: Dictionary, errors: Array[String]) -> void:
	_check_keys_exact(v, SIDES, "nation", errors)
	for side in SIDES:
		if not v.has(side):
			continue
		var path := "nation." + side
		if typeof(v[side]) != TYPE_DICTIONARY:
			errors.append("%s 应为 Dictionary（实际 %s）" % [path, _describe(v[side])])
			continue
		var n: Dictionary = v[side]
		_check_fields(n, NATION_ENTRY_TYPES, path, errors, true)
		if typeof(n.get("claimed")) == TYPE_ARRAY:
			var claimed: Array = n["claimed"]
			for i in range(claimed.size()):
				if typeof(claimed[i]) != TYPE_INT:
					errors.append("%s.claimed[%d] 应为 int（实际 %s）" % [path, i, _describe(claimed[i])])
		if typeof(n.get("payoffs")) == TYPE_ARRAY:
			var payoffs: Array = n["payoffs"]
			for i in range(payoffs.size()):
				var ppath := "%s.payoffs[%d]" % [path, i]
				if typeof(payoffs[i]) != TYPE_DICTIONARY:
					errors.append("%s 应为 Dictionary（实际 %s）" % [ppath, _describe(payoffs[i])])
					continue
				_check_fields(payoffs[i], PAYOFF_ENTRY_TYPES, ppath, errors, true)
		for slot in ["style_a", "style_b"]:
			if typeof(n.get(slot)) != TYPE_DICTIONARY:
				continue
			var style: Dictionary = n[slot]
			if style.is_empty():
				continue
			var spath := "%s.%s" % [path, slot]
			_check_fields(style, STYLE_ENTRY_TYPES, spath, errors, true)
			if typeof(style.get("reason")) == TYPE_STRING and not STYLE_REASONS.has(str(style["reason"])):
				errors.append("%s.reason 值非法: \"%s\"（应为 \"\" / \"used\" / \"energy\"）" % [spath, str(style["reason"])])


func _validate_grave(v: Array, errors: Array[String]) -> void:
	for i in range(v.size()):
		var path := "grave[%d]" % i
		if typeof(v[i]) != TYPE_DICTIONARY:
			errors.append("%s 应为 Dictionary（实际 %s）" % [path, _describe(v[i])])
			continue
		var entry: Dictionary = v[i]
		_check_fields(entry, GRAVE_ENTRY_TYPES, path, errors, true)
		if typeof(entry.get("card")) != TYPE_DICTIONARY:
			continue
		var spec: Dictionary = entry["card"]
		var cpath := path + ".card"
		_check_fields(spec, GRAVE_CARD_TYPES, cpath, errors, true)
		for sub in ["keywords", "abilities"]:
			if typeof(spec.get(sub)) == TYPE_ARRAY:
				_validate_string_elements(spec[sub], "%s.%s" % [cpath, sub], errors)


func _validate_pending_choice(v: Dictionary, errors: Array[String]) -> void:
	_check_fields(v, PENDING_CHOICE_TYPES, "pending_choice", errors, true)
	if typeof(v.get("options")) != TYPE_ARRAY:
		return
	var options: Array = v["options"]
	for i in range(options.size()):
		var path := "pending_choice.options[%d]" % i
		if typeof(options[i]) != TYPE_DICTIONARY:
			errors.append("%s 应为 Dictionary（实际 %s）" % [path, _describe(options[i])])
			continue
		var opt: Dictionary = options[i]
		# 选项字典由卡数据的 choice 原样透传（add_card / desc / desc_en …可多可少），
		# 唯一保证的字段是 label:String（play_card 对缺 label 的选项补卡名）。
		if not opt.has("label"):
			errors.append("%s 缺少 key: label" % path)
		elif typeof(opt["label"]) != TYPE_STRING:
			errors.append("%s.label 类型错误（期望 String，实际 %s）" % [path, _describe(opt["label"])])


# ------------------------------------------------------------ 通用字段 / 精确 key 校验

## 按 spec（key → TYPE_*）校验 entry；exact=true 时还要求 entry 没有多余的 key。
## 返回 true 表示完全通过。错误文本固定含路径 + 具体 key，便于测试按子串断言。
func _check_fields(entry: Dictionary, spec: Dictionary, path: String, errors: Array[String], exact: bool) -> bool:
	var ok := true
	for k in spec.keys():
		var key := str(k)
		var want: int = int(spec[k])
		if not entry.has(key):
			errors.append("%s 缺少 key: %s（期望 %s）" % [path, key, type_string(want)])
			ok = false
		elif typeof(entry[key]) != want:
			errors.append("%s.%s 类型错误（期望 %s，实际 %s）" % [path, key, type_string(want), _describe(entry[key])])
			ok = false
	if exact:
		for k in entry.keys():
			if not spec.has(str(k)):
				errors.append("%s 多出 key: %s" % [path, str(k)])
				ok = false
	return ok


func _check_keys_exact(d: Dictionary, expected: Array, path: String, errors: Array[String]) -> void:
	for k in expected:
		if not d.has(str(k)):
			errors.append("%s 缺少 key: %s" % [path, str(k)])
	for k in d.keys():
		if not expected.has(str(k)):
			errors.append("%s 多出 key: %s" % [path, str(k)])


# ------------------------------------------------------------ 取值兜底

func _int(key: String) -> int:
	var v: Variant = _s.get(key, 0)
	return v if typeof(v) == TYPE_INT else 0


func _bool(key: String) -> bool:
	var v: Variant = _s.get(key, false)
	return v if typeof(v) == TYPE_BOOL else false


func _string(key: String) -> String:
	var v: Variant = _s.get(key, "")
	return v if typeof(v) == TYPE_STRING else ""


func _arr(key: String) -> Array:
	var v: Variant = _s.get(key, [])
	return v if typeof(v) == TYPE_ARRAY else []


func _dict(key: String) -> Dictionary:
	var v: Variant = _s.get(key, {})
	return v if typeof(v) == TYPE_DICTIONARY else {}


func _dict_int(key: String, sub: String) -> int:
	var v: Variant = _dict(key).get(sub, 0)
	return v if typeof(v) == TYPE_INT else 0


func _side_arr(key: String, side: String) -> Array:
	var v: Variant = _dict(key).get(side, [])
	return v if typeof(v) == TYPE_ARRAY else []


func _side_int(key: String, side: String) -> int:
	var v: Variant = _dict(key).get(side, 0)
	return v if typeof(v) == TYPE_INT else 0


func _side_dict(key: String, side: String) -> Dictionary:
	var v: Variant = _dict(key).get(side, {})
	return v if typeof(v) == TYPE_DICTIONARY else {}


## 人类可读的运行时类型名：类实例报类名（Unit / Card），其余走 type_string()。
static func _describe(v: Variant) -> String:
	if v == null:
		return "null"
	if typeof(v) == TYPE_OBJECT:
		if not is_instance_valid(v):
			return "<freed Object>"
		var obj: Object = v as Object
		var scr: Variant = obj.get_script()
		if scr is Script:
			var gname := str((scr as Script).get_global_name())
			if gname != "":
				return gname
		return obj.get_class()
	return type_string(typeof(v))
