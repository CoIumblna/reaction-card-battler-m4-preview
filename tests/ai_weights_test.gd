extends "res://tests/lib/test_base.gd"
## 第 26 轮：AI 评分权重数据化（data/tables/ai_weights.json）回归测试。
##
## 锁住五件事：
##   [1] 表存在、无 BOM、是合法 JSON、schema 版本正确；
##   [2] 五个 profile 都在表里；表里的键与默认 schema 完全对齐、数值等于代码默认；
##       运行时生效权重 / PROFILE_META 与默认一致；
##   [3] 表缺失 / JSON 损坏 / 条目缺失 / 类型不对 → 回落代码默认；未知 key 忽略不崩；
##       显式写 0 不会被当成缺失；default_weights() 返回深拷贝；
##   [4] 实际走表后 run_auto 的 10-seed 结果与 ui_ai_step_test 的 BASELINE 逐一致。
##
## 说明：基线表与 tests/ui_ai_step_test.gd 的 BASELINE 逐字一致；牌组构造也与它的
## `_unit_deck()` 逐字一致，否则基线失去意义。
## 【2026-12-24 第二十九轮先手补偿】与 ui_ai_step_test.gd 同步重抓：
## 后手方第 3 个自己的回合临时 +1 指挥点，本表里敌方先手的 20261206（LOSE 17→15）与
## 20261208（LOSE 17→WIN 16）落在补偿回合上，其余 8 局不变；详见 docs/第二十九轮-先手补偿.md。
## ai_weights.json 本身未动（[1]~[3] 全绿），变的只是 run_auto 的行为真值。

var table: ReactionTable

const BASELINE := [
	[20261201, "WIN", 17],
	[20261202, "WIN", 16],
	[20261203, "LOSE", 17],
	[20261204, "LOSE", 16],
	[20261205, "WIN", 17],
	[20261206, "LOSE", 15],
	[20261207, "LOSE", 16],
	[20261208, "WIN", 16],
	[20261209, "LOSE", 17],
	[20261210, "WIN", 17],
]

const EXPECTED_CHECKS := 32


func _initialize() -> void:
	print("========== 第 26 轮 AI 权重数据化测试 ==========")
	table = ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")

	_test_table_file()
	_test_table_matches_defaults()
	_test_fallback_and_robustness()
	_test_run_auto_baseline()

	_finish()


# ---------------------------------------------------------------- [1] 表文件与 JSON

func _test_table_file() -> void:
	print("[1] 表文件存在 / 无 BOM / 合法 JSON / version=1")
	var path := AIBrain.weights_table_path()
	_check_eq(path, "res://data/tables/ai_weights.json", "[1] 默认表路径写在 AIBrain.weights_table_path()")
	_check(FileAccess.file_exists(path), "[1] 权重数据表存在")

	var raw_text := ""
	var no_bom := false
	var f := FileAccess.open(path, FileAccess.READ)
	if f != null:
		var head := f.get_buffer(3)
		no_bom = not (head.size() == 3 and head[0] == 0xEF and head[1] == 0xBB and head[2] == 0xBF)
		f.seek(0)
		raw_text = f.get_as_text()
		f.close()
	_check(no_bom, "[1] 表是无 BOM 的 UTF-8")

	var parsed = JSON.parse_string(raw_text)
	var raw: Dictionary = parsed if typeof(parsed) == TYPE_DICTIONARY else {}
	_check(not raw.is_empty(), "[1] 表能解析为合法 JSON 对象")
	_check_eq(int(raw.get("version", 0)), 1, "[1] 表顶层 version == 1")
	_check_eq(int(raw.get("version", 0)), AIBrain.WEIGHTS_VERSION, "[1] 表版本与 AIBrain.WEIGHTS_VERSION 一致")


# ---------------------------------------------------------------- [2] schema / 默认值对齐

func _test_table_matches_defaults() -> void:
	print("[2] 五个 profile 齐全 / 键与默认 schema 对齐 / 数值等于代码默认")
	var raw: Dictionary = _read_raw_table()
	var defaults: Dictionary = AIBrain.default_weights()
	var raw_profiles: Dictionary = raw.get("profiles", {}) if typeof(raw.get("profiles", {})) == TYPE_DICTIONARY else {}
	for pid in AIBrain.PROFILE_IDS:
		_check(raw_profiles.has(pid), "[2] 表里有 profile %s" % pid)

	# version 是表顶层元信息（不在 DEFAULT_WEIGHTS 的数值 schema 里），比较前先摘掉。
	var raw_schema: Dictionary = raw.duplicate(true)
	raw_schema.erase("version")
	var missing := _missing_paths(defaults, raw_schema)
	_check(missing.is_empty(), "[2] 表没有缺任何默认 schema 键（缺：%s）" % str(missing))
	var extra := _extra_paths(defaults, raw_schema)
	_check(extra.is_empty(), "[2] 表没有 schema 之外的未知键（多：%s）" % str(extra))
	var diffs := _value_diffs(defaults, raw_schema)
	_check(diffs.is_empty(), "[2] 表里每个数值都等于代码内置默认（差异：%s）" % str(diffs))

	var effective: Dictionary = AIBrain.effective_weights()
	_check(effective == defaults, "[2] 运行时生效权重 == 代码默认（表被真正加载且无漂移）")
	var from_path: Dictionary = AIBrain.load_weights_from(AIBrain.weights_table_path())
	_check(effective == from_path, "[2] 运行时生效权重 == load_weights_from(weights_table_path())")

	var meta_ok := AIBrain.PROFILE_META.size() == AIBrain.PROFILE_IDS.size()
	for pid in AIBrain.PROFILE_IDS:
		var m: Dictionary = AIBrain.PROFILE_META.get(pid, {})
		if m.is_empty() or str(m.get("label", "")) == "" or str(m.get("desc", "")) == "":
			meta_ok = false
	_check(meta_ok, "[2] PROFILE_META 仍有 5 个 profile 且 label/desc 齐全（兼容工具读取）")

	var vals_ok := true
	var int_keys := ["order_cap", "skill_cap", "field_min", "move_front_max", "move_min_units"]
	for pid in AIBrain.PROFILE_IDS:
		var m: Dictionary = AIBrain.PROFILE_META.get(pid, {})
		var d: Dictionary = defaults["profiles"][pid]
		for k in d.keys():
			if not m.has(k) or m[k] != d[k]:
				vals_ok = false
			if int_keys.has(k) and typeof(m.get(k)) != TYPE_INT:
				vals_ok = false
	_check(vals_ok, "[2] PROFILE_META 的数值旋钮与默认一致，且整数旋钮仍是 int 类型")


# ---------------------------------------------------------------- [3] 回落 / 未知 key

func _test_fallback_and_robustness() -> void:
	print("[3] 缺表 / 坏表 / 缺条目 / 类型错 → 默认回落；未知 key 不崩；0 值有效")
	var defaults: Dictionary = AIBrain.default_weights()

	_check(AIBrain.load_weights_from("res://data/tables/__ai_weights_does_not_exist__.json") == defaults,
		"[3] 表文件缺失 → 整张表回落默认")
	_check(AIBrain.load_weights_from("res://project.godot") == defaults,
		"[3] 文件存在但不是 JSON → 整张表回落默认")
	_check(AIBrain.load_weights_from("") == defaults,
		"[3] 空路径 → 整张表回落默认")
	_check(AIBrain.merge_weights({}) == defaults,
		"[3] 空表（条目全缺）→ 整张表回落默认")

	var partial: Dictionary = AIBrain.merge_weights({
		"profiles": {"aggressive": {"order_cap": 7}},
		"infer": {"counter_min_count": "bad_type"},
		"limits": {"field_cap": 0},
		"unknown_top": 123,
		"attack": {"threat": {"unknown_weight": 999}},
	})
	_check_eq(int(partial["profiles"]["aggressive"]["order_cap"]), 7,
		"[3] 单个条目覆盖生效（aggressive.order_cap=7）")
	_check_eq(float(partial["profiles"]["aggressive"]["leak"]), 0.05,
		"[3] 同 profile 未写的条目回落默认（aggressive.leak=0.05）")
	_check_eq(int(partial["infer"]["counter_min_count"]), 2,
		"[3] 条目类型不对 → 该条目回落默认（counter_min_count=2）")
	_check_eq(int(partial["limits"]["field_cap"]), 0,
		"[3] 显式写 0 被尊重，不会当成缺失（field_cap=0）")
	_check(not partial.has("unknown_top")
			and not (partial["attack"]["threat"] as Dictionary).has("unknown_weight"),
		"[3] 顶层 / 嵌套未知 key 被忽略且不崩溃")
	_check(partial["profiles"]["control"] == defaults["profiles"]["control"],
		"[3] 局部覆盖不影响其它 profile 的默认值")

	var copy := AIBrain.default_weights()
	copy["profiles"]["aggressive"]["order_cap"] = 999
	_check_eq(int(AIBrain.default_weights()["profiles"]["aggressive"]["order_cap"]), 2,
		"[3] default_weights() 返回深拷贝，改副本不污染代码默认")

	var malformed: Dictionary = AIBrain.merge_weights({
		"profiles": "not_an_object",
		"attack": [],
		"reserve": {"max": null, "min_per_unit": true},
	})
	_check(malformed == defaults, "[3] 整段写成标量 / null / bool → 全段回落默认")


# ---------------------------------------------------------------- [4] run_auto 10-seed 基线

func _test_run_auto_baseline() -> void:
	print("[4] 走数据表后 run_auto() 的 10 个 seed 终局与 ui_ai_step_test BASELINE 逐一致")
	var mismatched: Array[String] = []
	for row in BASELINE:
		var seed_value: int = int(row[0])
		var want_outcome: String = str(row[1])
		var want_turn: int = int(row[2])
		var b := _new_battle(seed_value)
		var got_outcome := b.run_auto(30)
		if got_outcome != want_outcome or b.turn != want_turn:
			mismatched.append("seed %d: 期望 %s/%d 回合，实际 %s/%d" % [
				seed_value, want_outcome, want_turn, got_outcome, b.turn])
	_check(mismatched.is_empty(),
		"[4] 10 个 seed 的 outcome 与 turn 全部与 BASELINE 一致（不一致：%s）" % "；".join(mismatched))
	_check(AIBrain.effective_weights() == AIBrain.default_weights(),
		"[4] 跑完整局后生效权重仍是默认（运行期未被意外改写）")


# ---------------------------------------------------------------- 造物（与 ui_ai_step_test 逐字一致）

func _unit_card(id: String, cost: int, attack: int, defense: int) -> Card:
	return Card.from_dict({
		"id": id, "name": id, "type": "unit", "cost": cost,
		"element": Element.NONE, "attack": attack, "defense": defense,
	})


func _unit_deck() -> Array[Card]:
	var out: Array[Card] = []
	for i in range(4):
		out.append(_unit_card("footman", 1, 1, 2))
		out.append(_unit_card("archer", 2, 2, 1))
		out.append(_unit_card("fire_mage", 3, 2, 3))
		out.append(_unit_card("tank", 4, 4, 5))
	return out


func _new_battle(seed_value: int) -> Battle:
	var b := Battle.new()
	var player := Unit.from_dict({ "id": "player", "name": "旅行者", "hp": 60 })
	var enemy := Unit.from_dict({ "id": "enemy", "name": "训练假人", "hp": 9999 })
	var enemies: Array[Unit] = [enemy]
	b.setup(player, enemies, _unit_deck(), table, seed_value)
	return b


# ---------------------------------------------------------------- 表读取 / 深比较工具

func _read_raw_table() -> Dictionary:
	var f := FileAccess.open(AIBrain.weights_table_path(), FileAccess.READ)
	if f == null:
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}


func _missing_paths(schema: Dictionary, raw, prefix: String = "") -> Array[String]:
	var out: Array[String] = []
	if typeof(raw) != TYPE_DICTIONARY:
		out.append(prefix + "{object}")
		return out
	for k in schema.keys():
		var p := (prefix + "." if prefix != "" else "") + str(k)
		var dv = schema[k]
		if not (raw as Dictionary).has(k):
			out.append(p)
		elif typeof(dv) == TYPE_DICTIONARY:
			out.append_array(_missing_paths(dv, (raw as Dictionary)[k], p))
	return out


func _extra_paths(schema: Dictionary, raw, prefix: String = "") -> Array[String]:
	var out: Array[String] = []
	if typeof(raw) != TYPE_DICTIONARY:
		return out
	for k in (raw as Dictionary).keys():
		var p := (prefix + "." if prefix != "" else "") + str(k)
		if not schema.has(k):
			out.append(p)
		elif typeof(schema[k]) == TYPE_DICTIONARY:
			out.append_array(_extra_paths(schema[k], (raw as Dictionary)[k], p))
	return out


func _value_diffs(schema: Dictionary, raw, prefix: String = "") -> Array[String]:
	var out: Array[String] = []
	if typeof(raw) != TYPE_DICTIONARY:
		out.append(prefix + "（不是对象）")
		return out
	for k in schema.keys():
		if not (raw as Dictionary).has(k):
			continue
		var p := (prefix + "." if prefix != "" else "") + str(k)
		var dv = schema[k]
		var rv = (raw as Dictionary)[k]
		if typeof(dv) == TYPE_DICTIONARY:
			out.append_array(_value_diffs(dv, rv, p))
			continue
		var is_num := typeof(rv) == TYPE_INT or typeof(rv) == TYPE_FLOAT
		var ok := is_num and float(rv) == float(dv)
		if not ok:
			out.append("%s: 期望 %s，表里 %s" % [p, str(dv), str(rv)])
	return out
