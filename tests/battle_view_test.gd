extends "res://tests/lib/test_base.gd"
## BattleView 强类型读层测试（第二十七轮，docs/snapshot-schema.md §5）。
##
## 覆盖：
##   [1] of() 入口 + 40 个顶层 getter 与 raw snapshot 逐项一致（13 int + 2 bool + 4 String / 9 Array / 12 Dictionary）
##   [2] 嵌套 / 按方按线的便捷 getter（unit_at / line / ordered / *_of / style_of …）与非法参数兜底
##   [3] validate()：真实快照（空场 + 满状态）返回空；UI 追加 legal_* 后仍为空；可重复调用、不改快照
##   [4] validate()：29 种人为破坏的快照各自只报 1 条、且报出精确路径与期望类型
##   [5] of() 对非法输入（非 Dictionary / null / 空字典 / 缺 key）不崩，getter 返回零值
##   [6] getter 对破坏值的兜底（类型不符 → 零值，不崩）
##
## 运行：godot --headless --path . --script res://tests/battle_view_test.gd

const BattleViewScript := preload("res://src/core/battle_view.gd")
const EXPECTED_CHECKS := 51

var table: ReactionTable


func _initialize() -> void:
	print("========== BattleView 强类型读层测试 ==========")
	table = ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")
	_test_getters_match_raw()
	_test_convenience()
	_test_validate_real()
	_test_validate_corrupt()
	_test_invalid_input()
	_test_type_fallback()
	_finish()


# ---------------------------------------------------------------- [1] 40 个 getter == raw

func _test_getters_match_raw() -> void:
	var s := _rich_battle().snapshot()
	var view := BattleViewScript.of(s)

	var ms: Array[String] = []
	_cmp(ms, "player_hq_hp", view.player_hq_hp(), s["player_hq_hp"])
	_cmp(ms, "enemy_hq_hp", view.enemy_hq_hp(), s["enemy_hq_hp"])
	_cmp(ms, "player_hq_max", view.player_hq_max(), s["player_hq_max"])
	_cmp(ms, "enemy_hq_max", view.enemy_hq_max(), s["enemy_hq_max"])
	_cmp(ms, "energy", view.energy(), s["energy"])
	_cmp(ms, "max_energy", view.max_energy(), s["max_energy"])
	_cmp(ms, "enemy_energy", view.enemy_energy(), s["enemy_energy"])
	_cmp(ms, "enemy_max_energy", view.enemy_max_energy(), s["enemy_max_energy"])
	_cmp(ms, "turn", view.turn(), s["turn"])
	_cmp(ms, "equip_slots", view.equip_slots(), s["equip_slots"])
	_cmp(ms, "deck_left", view.deck_left(), s["deck_left"])
	_cmp(ms, "enemy_deck_left", view.enemy_deck_left(), s["enemy_deck_left"])
	_cmp(ms, "counter_slots", view.counter_slots(), s["counter_slots"])
	_cmp(ms, "opening_phase", view.opening_phase(), s["opening_phase"])
	_cmp(ms, "is_over", view.is_over(), s["is_over"])
	_cmp(ms, "outcome", view.outcome(), s["outcome"])
	_cmp(ms, "log", view.log(), s["log"])
	_cmp(ms, "turn_owner", view.turn_owner(), s["turn_owner"])
	_cmp(ms, "first_move", view.first_move(), s["first_move"])
	_check(ms.is_empty(),
		"[1] 19 个标量 getter（13 int + 2 bool + 4 String）与 raw snapshot 逐项一致（不一致：%s）" % ("、".join(ms) if not ms.is_empty() else "无"))

	var ma: Array[String] = []
	_cmp(ma, "hand", view.hand(), s["hand"])
	_cmp(ma, "enemy_hand", view.enemy_hand(), s["enemy_hand"])
	_cmp(ma, "log_lines", view.log_lines(), s["log_lines"])
	_cmp(ma, "player_hq_abilities", view.player_hq_abilities(), s["player_hq_abilities"])
	_cmp(ma, "enemy_hq_abilities", view.enemy_hq_abilities(), s["enemy_hq_abilities"])
	_cmp(ma, "grave", view.grave(), s["grave"])
	_cmp(ma, "deck_cards", view.deck_cards(), s["deck_cards"])
	_cmp(ma, "discard_cards", view.discard_cards(), s["discard_cards"])
	_cmp(ma, "enemy_discard_cards", view.enemy_discard_cards(), s["enemy_discard_cards"])
	_check(ma.is_empty(),
		"[1] 9 个 Array getter 与 raw snapshot 逐项一致（不一致：%s）" % ("、".join(ma) if not ma.is_empty() else "无"))

	var md: Array[String] = []
	_cmp(md, "lines", view.lines(), s["lines"])
	_cmp(md, "order", view.order(), s["order"])
	_cmp(md, "fields", view.fields(), s["fields"])
	_cmp(md, "equips", view.equips(), s["equips"])
	_cmp(md, "active_used", view.active_used(), s["active_used"])
	_cmp(md, "draw_blocked", view.draw_blocked(), s["draw_blocked"])
	_cmp(md, "counter_count", view.counter_count(), s["counter_count"])
	_cmp(md, "nation", view.nation(), s["nation"])
	_cmp(md, "insight", view.insight(), s["insight"])
	_cmp(md, "line_capacity", view.line_capacity(), s["line_capacity"])
	_cmp(md, "line_used", view.line_used(), s["line_used"])
	_cmp(md, "pending_choice", view.pending_choice(), s["pending_choice"])
	_check(md.is_empty(),
		"[1] 12 个 Dictionary getter 与 raw snapshot 逐项一致（不一致：%s）" % ("、".join(md) if not md.is_empty() else "无"))


# ---------------------------------------------------------------- [2] 便捷 getter

func _test_convenience() -> void:
	var s := _rich_battle().snapshot()
	var view := BattleViewScript.of(s)

	var u_ok: bool = view.line("player_support") == s["lines"]["player_support"] \
		and view.line("no_such_line").is_empty() \
		and view.unit_at("player_support", 2) == s["lines"]["player_support"][2] \
		and view.unit_at("player_support", 2) != null \
		and view.unit_at("front", 1) == s["lines"]["front"][1] \
		and view.unit_at("front", 1) != null \
		and view.unit_at("front", 0) == null \
		and view.unit_at("front", 99) == null \
		and view.unit_at("front", -1) == null \
		and view.unit_at("no_such_line", 0) == null \
		and view.unit_at("player_support", 0) == s["lines"]["player_support"][0]
	_check(u_ok, "[2] line(line) / unit_at(line, idx)：与 lines 一致；空槽 / 越界 / 负下标 / 非法线名 → null")

	var o_ok: bool = view.ordered("front") == s["order"]["front"] and view.ordered("player_support") == s["order"]["player_support"] \
		and view.ordered("no_such_line").is_empty()
	_check(o_ok, "[2] ordered(line)：与 order 一致；非法线名 → []")

	var c_ok: bool = view.capacity_of("player_support") == 4 and view.capacity_of("front") == 5 and view.capacity_of("enemy_support") == 4 \
		and view.capacity_of("bogus") == 0 \
		and view.used_of("player_support") == 1 and view.used_of("front") == 1 and view.used_of("enemy_support") == 0 \
		and view.used_of("bogus") == 0
	_check(c_ok, "[2] capacity_of(line) / used_of(line)：player_support=4/front=5/enemy_support=4；used=1/1/0；非法线名 → 0")

	var f_ok: bool = view.fields_of("player") == s["fields"]["player"] and view.fields_of("enemy") == s["fields"]["enemy"] \
		and view.fields_of("bogus").is_empty() and view.fields_of("player").size() == 1 \
		and view.equips_of("player") == s["equips"]["player"] and view.equips_of("enemy") == s["equips"]["enemy"] \
		and view.equips_of("bogus").is_empty()
	_check(f_ok, "[2] fields_of(side) / equips_of(side)：与 raw 一致；非法 side → []")

	var a_ok: bool = view.hq_abilities_of("player") == ["nat_mondstadt_a"] and view.hq_abilities_of("enemy") == ["schema_probe"] \
		and view.hq_abilities_of("bogus").is_empty() \
		and view.active_used_of("player") == ["schema_probe"] and view.active_used_of("enemy").is_empty() \
		and view.active_used_of("bogus").is_empty()
	_check(a_ok, "[2] hq_abilities_of(side) / active_used_of(side)：与 raw 一致；非法 side → []")

	var i_ok: bool = view.draw_blocked_of("player") == s["draw_blocked"]["player"] and view.draw_blocked_of("enemy") == s["draw_blocked"]["enemy"] \
		and view.draw_blocked_of("bogus") == 0 \
		and view.insight_of("player") == s["insight"]["player"] and view.insight_of("enemy") == s["insight"]["enemy"] \
		and view.insight_of("bogus") == 0 \
		and view.counter_count_of("player") == s["counter_count"]["player"] and view.counter_count_of("enemy") == -1 \
		and view.counter_count_of("bogus") == 0
	_check(i_ok, "[2] draw_blocked_of(side) / insight_of(side) / counter_count_of(side)：与 raw 一致；enemy 反制数恒 -1；非法 side → 0")

	var n_ok: bool = view.nation_of("player") == s["nation"]["player"] and view.nation_of("enemy") == s["nation"]["enemy"] \
		and view.nation_of("bogus").is_empty() \
		and view.payoffs_of("player") == s["nation"]["player"]["payoffs"] and view.payoffs_of("player").size() == 2 \
		and view.payoffs_of("bogus").is_empty() \
		and view.style_of("player") == s["nation"]["player"]["style_a"] \
		and view.style_of("player", "style_a") == s["nation"]["player"]["style_a"] \
		and view.style_of("player", "style_b") == s["nation"]["player"]["style_b"] \
		and view.style_of("player", "bogus").is_empty() and view.style_of("bogus").is_empty()
	_check(n_ok, "[2] nation_of(side) / payoffs_of(side) / style_of(side, slot)：与 nation 一致（payoffs=2 项、style_a/style_b 非空）；非法参数 → {} / []")

	var p_ok: bool = view.pending_choice_active() == true \
		and view.pending_choice_options() == s["pending_choice"]["options"] \
		and view.pending_choice_options().size() == 2
	_check(p_ok, "[2] pending_choice_active() == true；pending_choice_options() 与 raw 一致（2 项）")

	var e_ok: bool = view.energy_of("player") == view.energy() and view.energy_of("enemy") == view.enemy_energy() and view.energy_of("bogus") == 0 \
		and view.max_energy_of("player") == view.max_energy() and view.max_energy_of("enemy") == view.enemy_max_energy() and view.max_energy_of("bogus") == 0 \
		and view.hq_hp_of("player") == view.player_hq_hp() and view.hq_hp_of("enemy") == view.enemy_hq_hp() and view.hq_hp_of("bogus") == 0 \
		and view.hq_max_of("player") == view.player_hq_max() and view.hq_max_of("enemy") == view.enemy_hq_max() and view.hq_max_of("bogus") == 0
	_check(e_ok, "[2] energy_of / max_energy_of / hq_hp_of / hq_max_of：按 side 映射到对应标量 getter；非法 side → 0")


# ---------------------------------------------------------------- [3] validate()：真实快照

func _test_validate_real() -> void:
	var fresh_view := BattleViewScript.of(_new_battle().snapshot())
	var fresh_errs := fresh_view.validate()
	_check(fresh_errs.is_empty(), "[3] 开局的真实 snapshot()：validate() 返回空（实际 %s）" % ("；".join(fresh_errs) if not fresh_errs.is_empty() else "空"))

	var s := _rich_battle().snapshot()
	var view := BattleViewScript.of(s)
	var before: Dictionary = s.duplicate(true)
	var errs := view.validate()
	var again := view.validate()
	_check(errs.is_empty() and again.is_empty() and before == s and s.size() == 40 and view.raw() == s and view.raw().size() == 40,
		"[3] 满状态（场地 / 装备 / 国家+payoffs+style / HQ 能力 / active_used / 墓地 / 待抉择）的真实 snapshot()：validate() 返回空；连调两次结果一致；校验不改快照、raw() 就是原字典")

	var sheet: Dictionary = s.duplicate(true)
	sheet["legal_targets"] = {}
	sheet["legal_moves"] = {}
	sheet["legal_attacks"] = {}
	sheet["legal_deploy_targets"] = []
	var sheet_view := BattleViewScript.of(sheet)
	var sheet_errs := sheet_view.validate()
	_check(sheet_errs.is_empty() and sheet_view.energy() == s["energy"] and sheet_view.raw() == sheet and sheet.size() == 44,
		"[3] 快照追加 UI 侧 4 个 legal_* key（44 个 key 的 sheet）后 validate() 仍为空；core getter 与 raw 一致（合法包装）")


# ---------------------------------------------------------------- [4] validate()：人为破坏

func _test_validate_corrupt() -> void:
	var base := _rich_battle().snapshot()
	# 先确认干净基线：否则下面的「破坏后报错」可能只是基线本来就坏。
	var base_errs := BattleViewScript.of(base).validate()
	_check(base_errs.is_empty(), "[4] 破坏测试的干净基线 validate() 为空（实际 %s）" % ("；".join(base_errs) if not base_errs.is_empty() else "空"))

	var cases: Array = [
		["顶层缺 energy", _mut_erase_energy, "顶层缺少 key: energy"],
		["顶层 energy 变 String", _mut_energy_string, "顶层 key 类型错误: energy（期望 int，实际 String）"],
		["顶层多未知 key", _mut_unknown_key, "未预期的顶层 key: bogus_key"],
		["lines 缺 front", _mut_lines_no_front, "lines 缺少 key: front"],
		["lines.front 少一格", _mut_lines_short, "lines.front 长度应为 5（实际 4）"],
		["lines.front[1] 变 int", _mut_lines_bad_cell, "lines.front[1] 应为 Unit 或 null（实际 int）"],
		["order.front[0] 变 String", _mut_order_bad_unit, "order.front[0] 应为 Unit（实际 String）"],
		["hand 混入 String", _mut_hand_bad, "应为 Card（实际 String）"],
		["log_lines 混入 int", _mut_log_lines_bad, "应为 String（实际 int）"],
		["fields 项缺 turns", _mut_fields_no_turns, "fields.player[0] 缺少 key: turns（期望 int）"],
		["fields.turns 变 String", _mut_fields_turns_str, "fields.player[0].turns 类型错误（期望 int，实际 String）"],
		["fields 项多 bogus", _mut_fields_extra, "fields.player[0] 多出 key: bogus"],
		["equips 项缺 defense", _mut_equips_no_defense, "equips.player[0] 缺少 key: defense（期望 int）"],
		["equips.attack 变 String", _mut_equips_attack_str, "equips.player[0].attack 类型错误（期望 int，实际 String）"],
		["nation.player 缺 charge", _mut_nation_no_charge, "nation.player 缺少 key: charge（期望 int）"],
		["payoffs[0] 缺 affordable", _mut_payoff_no_affordable, "nation.player.payoffs[0] 缺少 key: affordable（期望 bool）"],
		["style_a 缺 ready", _mut_style_no_ready, "nation.player.style_a 缺少 key: ready（期望 bool）"],
		["style_a.reason 非法值", _mut_style_bad_reason, "nation.player.style_a.reason 值非法"],
		["pending_choice 缺 active", _mut_choice_no_active, "pending_choice 缺少 key: active（期望 bool）"],
		["options[0] 变 String", _mut_choice_option_str, "pending_choice.options[0] 应为 Dictionary（实际 String）"],
		["options[0] 缺 label", _mut_choice_no_label, "pending_choice.options[0] 缺少 key: label"],
		["active_used.player 混入 int", _mut_active_used_int, "active_used.player[1] 应为 String（实际 int）"],
		["draw_blocked.enemy 变 String", _mut_draw_blocked_str, "draw_blocked.enemy 类型错误（期望 int，实际 String）"],
		["line_used 缺 front", _mut_line_used_no_front, "line_used 缺少 key: front"],
		["line_capacity.front 变 float", _mut_line_capacity_float, "line_capacity.front 类型错误（期望 int，实际 float）"],
		["grave[0].card 缺 count", _mut_grave_card_no_count, "grave[0].card 缺少 key: count（期望 int）"],
		["grave[0].owner 变 int", _mut_grave_owner_int, "grave[0].owner 类型错误（期望 String，实际 int）"],
		["player_hq_abilities 混入 int", _mut_hq_abilities_int, "player_hq_abilities[1] 应为 String（实际 int）"],
		["counter_count.enemy 变 float", _mut_counter_count_float, "counter_count.enemy 类型错误（期望 int，实际 float）"],
	]
	for c in cases:
		var d: Dictionary = base.duplicate(true)
		var fn: Callable = c[1]
		fn.call(d)
		var errs := BattleViewScript.of(d).validate()
		var want := str(c[2])
		var ok: bool = errs.size() == 1 and _has_err(errs, want)
		_check(ok, "[4] 破坏「%s」→ 恰好 1 条且命中「%s」（实际 %d 条：%s）" % [
			str(c[0]), want, errs.size(), "；".join(errs) if not errs.is_empty() else "无"])


# ---------------------------------------------------------------- [5] of() 非法输入

func _test_invalid_input() -> void:
	var bad_inputs: Array = ["not a dict", 42, 3.14, [], null, true]
	var all_ok: bool = true
	var detail: Array[String] = []
	for raw in bad_inputs:
		var v := BattleViewScript.of(raw)
		if v == null:
			all_ok = false
			detail.append("of() 返回 null")
			continue
		var errs := v.validate()
		if errs.size() != 1 or not _has_err(errs, "不是 Dictionary"):
			all_ok = false
			detail.append("validate=%s" % str(errs))
		if not _all_zero(v):
			all_ok = false
			detail.append("getter 非零")
	_check(all_ok, "[5] of() 收到 6 种非法输入（String / int / float / Array / null / bool）不崩：返回非空视图、validate() 恰好 1 条「snapshot 不是 Dictionary」、全部 getter 为零值（异常：%s）" % ("、".join(detail) if not detail.is_empty() else "无"))

	var v_noarg := BattleViewScript.of()
	var v_new := BattleViewScript.new()
	_check(v_noarg != null and v_new != null and v_noarg.validate().size() == 1 and v_new.validate().size() == 1 \
		and _has_err(v_noarg.validate(), "不是 Dictionary") and _all_zero(v_noarg) and _all_zero(v_new),
		"[5] 无参 of() 与 BattleViewScript.new()：不崩、validate() 报 1 条「不是 Dictionary」、getter 全为零值")

	var v_empty := BattleViewScript.of({})
	var empty_errs := v_empty.validate()
	_check(v_empty != null and empty_errs.size() == 40 and _has_err(empty_errs, "顶层缺少 key: energy") and _all_zero(v_empty),
		"[5] of({})（空字典）：不崩、validate() 报 40 条「顶层缺少 key」（缺 energy 在内）、getter 全为零值（实际 %d 条）" % empty_errs.size())

	var v_partial := BattleViewScript.of({"energy": 3, "outcome": "WIN", "hand": [null, "x"], "lines": {"front": "bad"}, "is_over": true})
	var part_errs := v_partial.validate()
	var part_ok: bool = v_partial != null and v_partial.energy() == 3 and v_partial.outcome() == "WIN" and v_partial.is_over() == true \
		and v_partial.hand().size() == 2 and v_partial.line("front").is_empty() and v_partial.unit_at("front", 0) == null \
		and v_partial.nation_of("player").is_empty() \
		and _has_err(part_errs, "顶层缺少 key: turn") and _has_err(part_errs, "hand[0] 应为 Card（实际 null）") \
		and _has_err(part_errs, "hand[1] 应为 Card（实际 String）") and _has_err(part_errs, "lines.front 应为 Array（实际 String）") \
		and not _has_err(part_errs, "顶层缺少 key: energy") and not _has_err(part_errs, "顶层 key 类型错误: energy")
	_check(part_ok, "[5] of() 收到缺 key / 嵌套坏值的半成品字典：合法 key 的 getter 照常读（energy=3 / outcome=WIN / is_over=true / hand.size=2）；坏嵌套的 getter 兜底不崩、validate() 报出对应路径（缺 turn、hand[0/1]、lines.front）")


# ---------------------------------------------------------------- [6] getter 类型兜底

func _test_type_fallback() -> void:
	var base := _rich_battle().snapshot()
	var d: Dictionary = base.duplicate(true)
	d["energy"] = "oops"
	d["is_over"] = 1
	d["outcome"] = null
	d["hand"] = "no"
	d["lines"] = 5
	d["nation"]["player"]["payoffs"] = "none"
	d["pending_choice"] = {"active": "yes", "options": "none"}
	d["insight"]["player"] = 2.5
	d["line_capacity"]["front"] = "five"
	var v := BattleViewScript.of(d)
	var errs := v.validate()
	var ok: bool = not errs.is_empty() and v.energy() == 0 and v.is_over() == false and v.outcome() == "" \
		and v.hand() == [] and v.lines() == {} and v.unit_at("front", 0) == null and v.unit_at("player_support", 2) == null \
		and v.payoffs_of("player") == [] and v.pending_choice_active() == false and v.pending_choice_options() == [] \
		and v.insight_of("player") == 0 and v.capacity_of("front") == 0 \
		and _has_err(errs, "顶层 key 类型错误: energy（期望 int，实际 String）") \
		and _has_err(errs, "顶层 key 类型错误: lines（期望 Dictionary，实际 int）") \
		and _has_err(errs, "顶层 key 类型错误: hand（期望 Array，实际 String）") \
		and _has_err(errs, "nation.player.payoffs 类型错误（期望 Array，实际 String）") \
		and _has_err(errs, "pending_choice.active 类型错误（期望 bool，实际 String）")
	_check(ok, "[6] 顶层 / 嵌套类型被改坏后 getter 兜底不崩：energy()=0 / is_over()=false / outcome()='' / hand()=[] / lines()={} / unit_at()=null / payoffs_of()=[] / pending 空 / insight_of()=0 / capacity_of()=0；validate() 同时报出各路径")

	var s2: Dictionary = base.duplicate(true)
	var front: Array = s2["lines"]["front"]
	front[1] = "not a unit"
	# snapshot 的 hand 是 Array[Card] 类型化数组（duplicate 后仍是），不能直接塞 int；
	# 用非类型化数组重建一份带坏元素的 hand，模拟「快照被改坏」。
	var hand: Array = []
	for c in (base["hand"] as Array):
		hand.append(c)
	hand[0] = 123
	s2["hand"] = hand
	var v2 := BattleViewScript.of(s2)
	var errs2 := v2.validate()
	var v2_ok: bool = v2.unit_at("front", 1) == null and v2.unit_at("front", 0) == null \
		and v2.unit_at("player_support", 2) == base["lines"]["player_support"][2] and v2.unit_at("player_support", 2) != null \
		and v2.energy() == base["energy"] and v2.hand().size() == (base["hand"] as Array).size() \
		and errs2.size() == 2 and _has_err(errs2, "lines.front[1] 应为 Unit 或 null（实际 String）") \
		and _has_err(errs2, "hand[0] 应为 Card（实际 int）")
	_check(v2_ok, "[6] 单点坏元素不污染其它 getter：坏槽 unit_at → null，其它槽（player_support[2]）仍是原 Unit，标量 energy() 不变；validate() 报出 lines.front[1] 与 hand[0] 两条")


# ---------------------------------------------------------------- 断言 / 夹具

func _cmp(mism: Array[String], name: String, actual: Variant, expected: Variant) -> void:
	if typeof(actual) != typeof(expected) or actual != expected:
		mism.append(name)


func _has_err(errs: Array, needle: String) -> bool:
	for e in errs:
		if str(e).contains(needle):
			return true
	return false


## 非法输入 / 空字典视图上的全部 getter 是否都返回零值。
func _all_zero(v) -> bool:
	return v.raw().is_empty() and v.energy() == 0 and v.max_energy() == 0 and v.enemy_energy() == 0 and v.enemy_max_energy() == 0 \
		and v.player_hq_hp() == 0 and v.enemy_hq_hp() == 0 and v.player_hq_max() == 0 and v.enemy_hq_max() == 0 \
		and v.turn() == 0 and v.equip_slots() == 0 and v.deck_left() == 0 and v.enemy_deck_left() == 0 and v.counter_slots() == 0 \
		and v.is_over() == false and v.opening_phase() == false and v.outcome() == "" and v.log() == "" \
		and v.turn_owner() == "" and v.first_move() == "" and v.hand().is_empty() and v.enemy_hand().is_empty() \
		and v.log_lines().is_empty() and v.lines().is_empty() and v.order().is_empty() and v.fields().is_empty() \
		and v.equips().is_empty() and v.active_used().is_empty() and v.draw_blocked().is_empty() and v.counter_count().is_empty() \
		and v.nation().is_empty() and v.insight().is_empty() and v.grave().is_empty() and v.line_capacity().is_empty() \
		and v.line_used().is_empty() and v.pending_choice().is_empty() and v.deck_cards().is_empty() \
		and v.discard_cards().is_empty() and v.enemy_discard_cards().is_empty() and v.player_hq_abilities().is_empty() \
		and v.enemy_hq_abilities().is_empty() and v.unit_at("front", 0) == null and v.line("front").is_empty() \
		and v.ordered("front").is_empty() and v.capacity_of("front") == 0 and v.used_of("front") == 0 \
		and v.fields_of("player").is_empty() and v.equips_of("player").is_empty() and v.hq_abilities_of("player").is_empty() \
		and v.active_used_of("player").is_empty() and v.draw_blocked_of("player") == 0 and v.insight_of("player") == 0 \
		and v.counter_count_of("player") == 0 and v.nation_of("player").is_empty() and v.payoffs_of("player").is_empty() \
		and v.style_of("player").is_empty() and v.pending_choice_active() == false and v.pending_choice_options().is_empty() \
		and v.energy_of("player") == 0 and v.max_energy_of("player") == 0 and v.hq_hp_of("player") == 0 and v.hq_max_of("player") == 0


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


## 只用单位卡（含指令卡的话 AI 可能把木桩打死；同 snapshot_schema_test 的夹具）。
func _unit_only_cards() -> Array[Card]:
	var out: Array[Card] = []
	for c in DataLoader.load_cards():
		if c.type == "unit":
			out.append(c)
	return out


## 满状态夹具：场地 / 装备（含额外字段）/ 国家（payoffs + style_a + style_b）/ HQ 能力 /
## active_used / 墓地 / 待抉择都非空，且放了我方 s_ally（player_support[2]）与敌方 s_foe（front[1]）。
## 与 snapshot_schema_test.gd 的 _test_nested() 同一套步骤。
func _rich_battle() -> Battle:
	var b := _new_battle()
	b.board.place(Unit.from_dict({"id": "s_ally", "name": "s_ally", "hp": 10, "attack": 2, "owner": "player"}), "player_support", 2)
	b.board.place(Unit.from_dict({"id": "s_foe", "name": "s_foe", "hp": 8, "attack": 3, "owner": "enemy"}), "front", 1)
	var field_card: Card = b._card_by_id("f01")
	b.hand.append(field_card)
	b.energy = 10
	b.play_card(field_card, null)
	b.add_equip("player", {"id": "s_equip", "name": "SchemaEquip", "unit_class": "infantry", "attack": 1, "defense": 2})
	b.add_equip("enemy", {"id": "s_equip_e", "name": "EnemyEquip", "unit_class": "tank", "attack": 2, "defense": 3, "extra": "x"})
	b.set_nation("player", "mondstadt")
	b.charge_event("player", "turn_start")
	b.nation_claimed["player"].append(3)
	var ab1: Array[String] = ["nat_mondstadt_a"]
	var ab2: Array[String] = ["schema_probe"]
	b.board.PLAYER_HQ.abilities = ab1
	b.board.ENEMY_HQ.abilities = ab2
	b.active_used["player"].append("schema_probe")
	var dead_u := Unit.from_dict({"id": "s_grave", "name": "s_grave", "hp": 1, "attack": 1, "owner": "player"})
	b.board.place(dead_u, "player_support", 3)
	dead_u.hp = 0
	b._sweep_dead()
	var research: Card = b._card_by_id("res_mondstadt")
	b.hand.append(research)
	b.energy = 12
	b.play_card(research, null)
	return b


# ---------------------------------------------------------------- 破坏用的单点突变器
# 每个只改 base.duplicate(true) 副本的一处；validate() 预期恰好报 1 条（见 _test_validate_corrupt）。

func _mut_erase_energy(d: Dictionary) -> void:
	d.erase("energy")


func _mut_energy_string(d: Dictionary) -> void:
	d["energy"] = "12"


func _mut_unknown_key(d: Dictionary) -> void:
	d["bogus_key"] = 1


func _mut_lines_no_front(d: Dictionary) -> void:
	var lines_d: Dictionary = d["lines"]
	lines_d.erase("front")


func _mut_lines_short(d: Dictionary) -> void:
	var front: Array = d["lines"]["front"]
	front.pop_back()


func _mut_lines_bad_cell(d: Dictionary) -> void:
	var front: Array = d["lines"]["front"]
	front[1] = 123


func _mut_order_bad_unit(d: Dictionary) -> void:
	var front: Array = ["not a unit"]
	d["order"]["front"] = front


func _mut_hand_bad(d: Dictionary) -> void:
	# hand 是类型化 Array[Card]：重建为普通 Array 后混入 String（模拟被改坏的快照）
	var bad: Array = []
	for c in (d["hand"] as Array):
		bad.append(c)
	bad.append("x")
	d["hand"] = bad


func _mut_log_lines_bad(d: Dictionary) -> void:
	# log_lines 是类型化 Array[String]：重建成普通 Array 后混入 int
	var bad: Array = []
	for x in (d["log_lines"] as Array):
		bad.append(x)
	bad.append(42)
	d["log_lines"] = bad


func _mut_fields_no_turns(d: Dictionary) -> void:
	var entries: Array = d["fields"]["player"]
	var e0: Dictionary = entries[0]
	e0.erase("turns")


func _mut_fields_turns_str(d: Dictionary) -> void:
	var entries: Array = d["fields"]["player"]
	var e0: Dictionary = entries[0]
	e0["turns"] = "2"


func _mut_fields_extra(d: Dictionary) -> void:
	var entries: Array = d["fields"]["player"]
	var e0: Dictionary = entries[0]
	e0["bogus"] = 1


func _mut_equips_no_defense(d: Dictionary) -> void:
	var entries: Array = d["equips"]["player"]
	var e0: Dictionary = entries[0]
	e0.erase("defense")


func _mut_equips_attack_str(d: Dictionary) -> void:
	var entries: Array = d["equips"]["player"]
	var e0: Dictionary = entries[0]
	e0["attack"] = "1"


func _mut_nation_no_charge(d: Dictionary) -> void:
	var pn: Dictionary = d["nation"]["player"]
	pn.erase("charge")


func _mut_payoff_no_affordable(d: Dictionary) -> void:
	var payoffs: Array = d["nation"]["player"]["payoffs"]
	var p0: Dictionary = payoffs[0]
	p0.erase("affordable")


func _mut_style_no_ready(d: Dictionary) -> void:
	var style: Dictionary = d["nation"]["player"]["style_a"]
	style.erase("ready")


func _mut_style_bad_reason(d: Dictionary) -> void:
	var style: Dictionary = d["nation"]["player"]["style_a"]
	style["reason"] = "bogus"


func _mut_choice_no_active(d: Dictionary) -> void:
	var pc: Dictionary = d["pending_choice"]
	pc.erase("active")


func _mut_choice_option_str(d: Dictionary) -> void:
	var options: Array = d["pending_choice"]["options"]
	options[0] = "oops"


func _mut_choice_no_label(d: Dictionary) -> void:
	var options: Array = d["pending_choice"]["options"]
	var o0: Dictionary = options[0]
	o0.erase("label")


func _mut_active_used_int(d: Dictionary) -> void:
	var arr: Array = d["active_used"]["player"]
	arr.append(7)


func _mut_draw_blocked_str(d: Dictionary) -> void:
	var db: Dictionary = d["draw_blocked"]
	db["enemy"] = "0"


func _mut_line_used_no_front(d: Dictionary) -> void:
	var lu: Dictionary = d["line_used"]
	lu.erase("front")


func _mut_line_capacity_float(d: Dictionary) -> void:
	var lc: Dictionary = d["line_capacity"]
	lc["front"] = 5.0


func _mut_grave_card_no_count(d: Dictionary) -> void:
	var grave: Array = d["grave"]
	var g0: Dictionary = grave[0]
	var spec: Dictionary = g0["card"]
	spec.erase("count")


func _mut_grave_owner_int(d: Dictionary) -> void:
	var grave: Array = d["grave"]
	var g0: Dictionary = grave[0]
	g0["owner"] = 5


func _mut_hq_abilities_int(d: Dictionary) -> void:
	# player_hq_abilities 是类型化 Array[String] 的副本：重建成普通 Array 后混入 int
	var bad: Array = []
	for x in (d["player_hq_abilities"] as Array):
		bad.append(x)
	bad.append(1)
	d["player_hq_abilities"] = bad


func _mut_counter_count_float(d: Dictionary) -> void:
	var cc: Dictionary = d["counter_count"]
	cc["enemy"] = -1.0
