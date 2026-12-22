extends "res://tests/lib/test_base.gd"
## 须弥「每抽 2 张 +1 知识」—— `_note_draw()` 的接线测试（2026-12-22，第二十七轮）。
##
## 运行：
##   $env:GODOT='...\Godot_v4.7.2-stable_win64_console.exe'
##   & $env:GODOT --headless --path . --script res://tests/draw_charge_test.gd
##
## 背景：`_note_draw()` 写好后一直**零调用**（M6 的 core 审计发现的「断线」）→
## 须弥的 `draw2` 攒点规则从未生效。本轮在 `_draw_into()` 里接上，口径：
##   · 只按「真的从牌库抽到的张数」记（`drawn` 计数）；
##   · 抽空吃疲劳不记；断抽（draw_blocked）整次不记；
##   · 开局发牌发生在 `set_nation()` 之前 → nation_id 为空 → 自然不记。

const EXPECTED_CHECKS := 18

const DATA_LOADER := preload("res://src/core/data_loader.gd")
const REACTION_TABLE := preload("res://src/core/reaction_table.gd")
const BATTLE_SCRIPT := preload("res://src/core/battle.gd")


func _initialize() -> void:
	print("========== 抽牌国情值（须弥 draw2）测试 ==========")

	_test_setup_no_charge()
	_test_one_draw_no_charge()
	_test_two_draws_charge()
	_test_multi_draw()
	_test_cumulative()
	_test_charge_cap()
	_test_blocked_draw()
	_test_empty_deck()
	_test_other_nation()
	_test_hand_full()
	_test_state_reflects()

	_finish()


# ---------------------------------------------------------------- 夹具

## 造一局可控的 Battle：只 setup，不 start_battle（同 nation_payoff_test 的口径）。
## setup 后手动把 draw_count 清零：开局发牌是 set_nation 之前抽的，本测试从「0 张」起算。
func _new_battle(nation: String = "sumeru") -> Battle:
	var cards: Array = DATA_LOADER.load_cards()
	var deck: Array = []
	for i in range(39):
		deck.append(cards[i % cards.size()])
	var hq: Dictionary = {}
	if nation != "":
		hq = DATA_LOADER.load_hq("hq_nat_" + nation)
	var me: Unit = DATA_LOADER.load_enemies()[0]
	me.owner = "player"
	me.max_hp = 60
	me.hp = 60
	var foe: Unit = DATA_LOADER.load_enemies()[0]
	foe.owner = "enemy"
	foe.max_hp = 30
	foe.hp = 30
	var foes: Array[Unit] = [foe]
	var b = BATTLE_SCRIPT.new()
	b.setup(me, foes, deck, REACTION_TABLE.new(), 11, hq, hq)
	if nation != "":
		b.set_nation("player", nation)
		b.set_nation("enemy", nation)
	b.first_move = "player"
	b.draw_count["player"] = 0
	return b


## 从 nations.json 读某国某条 charge_rules 的 value（不写死数字）。
func _rule_value(b, nation: String, event: String) -> int:
	var n: Dictionary = b.nation_table.get_nation(nation)
	for r in n.get("charge_rules", []):
		if typeof(r) == TYPE_DICTIONARY and str(r.get("event", "")) == event:
			return int(r.get("value", 1))
	return -1


func _charge(b) -> int:
	return int(b.nation_charge.get("player", 0))


# ---------------------------------------------------------------- 断言

func _test_setup_no_charge() -> void:
	var b = _new_battle("sumeru")
	_check(_charge(b) == 0, "[1] 开局发牌（set_nation 之前）不计国情值（charge=%d）" % _charge(b))
	_check(_rule_value(b, "sumeru", "draw2") > 0, "[2] sumeru 的 charge_rules 里有 draw2 规则（value=%d）" % _rule_value(b, "sumeru", "draw2"))


func _test_one_draw_no_charge() -> void:
	var b = _new_battle("sumeru")
	b._draw_into("player", 1)
	_check(_charge(b) == 0, "[3] 抽 1 张没到 2 张门槛 → charge 不变（%d）" % _charge(b))
	_check(int(b.draw_count["player"]) == 1, "[4] draw_count 记了 1 张（%d）" % int(b.draw_count["player"]))


func _test_two_draws_charge() -> void:
	var b = _new_battle("sumeru")
	b._draw_into("player", 1)
	b._draw_into("player", 1)
	var want := _rule_value(b, "sumeru", "draw2")
	_check(_charge(b) == want, "[5] 第 2 张触发 draw2 → charge=%d（实际 %d）" % [want, _charge(b)])
	_check(int(b.draw_count["player"]) == 2, "[6] draw_count=2（%d）" % int(b.draw_count["player"]))


func _test_multi_draw() -> void:
	var b = _new_battle("sumeru")
	b._draw_into("player", 3)
	var want := _rule_value(b, "sumeru", "draw2")
	_check(_charge(b) == want, "[7] 一次抽 3 张 → 只触发 1 次 draw2（charge=%d，期望 %d）" % [_charge(b), want])
	_check(int(b.draw_count["player"]) == 3, "[8] 一次抽 3 张 → draw_count=3（%d）" % int(b.draw_count["player"]))


func _test_cumulative() -> void:
	var b = _new_battle("sumeru")
	b._draw_into("player", 4)
	var want := _rule_value(b, "sumeru", "draw2") * 2
	_check(_charge(b) == want, "[9] 一次抽 4 张 → 触发 2 次（charge=%d，期望 %d）" % [_charge(b), want])


func _test_charge_cap() -> void:
	var b = _new_battle("sumeru")
	var maxc := int(b.nation_table.get_nation("sumeru").get("max_charge", 6))
	b.nation_charge["player"] = maxc - 1
	b._draw_into("player", 2)
	_check(_charge(b) == maxc, "[10] 国情值卡在 max_charge=%d 不溢出（实际 %d）" % [maxc, _charge(b)])


func _test_blocked_draw() -> void:
	var b = _new_battle("sumeru")
	b.draw_blocked["player"] = 1
	b._draw_into("player", 2)
	_check(_charge(b) == 0, "[11] 被断抽的那次整次不抽 → 不涨 charge（%d）" % _charge(b))
	_check(int(b.draw_count["player"]) == 0, "[12] 断抽不记 draw_count（%d）" % int(b.draw_count["player"]))
	_check(int(b.draw_blocked["player"]) == 0, "[13] draw_blocked 被消耗掉（%d）" % int(b.draw_blocked["player"]))


func _test_empty_deck() -> void:
	var b = _new_battle("sumeru")
	b.deck.clear()
	b._draw_into("player", 2)
	_check(_charge(b) == 0, "[14] 牌库空抽不到牌（吃疲劳）→ 不涨 charge（%d）" % _charge(b))
	_check(int(b.draw_count["player"]) == 0, "[15] 牌库空不记 draw_count（%d）" % int(b.draw_count["player"]))


func _test_other_nation() -> void:
	var b = _new_battle("mondstadt")
	b._draw_into("player", 2)
	_check(_charge(b) == 0, "[16] 非须弥国家抽 2 张不涨 charge（%d）" % _charge(b))


func _test_hand_full() -> void:
	var b = _new_battle("sumeru")
	# 手牌塞到 MAX_HAND：再抽的牌直接进弃牌堆，但仍算「抽到了」→ 应记 draw2
	while b.hand.size() < int(BATTLE_SCRIPT.MAX_HAND):
		b.hand.append(b.deck.pop_front())
	b.draw_count["player"] = 0
	b.nation_charge["player"] = 0
	b._draw_into("player", 2)
	var want := _rule_value(b, "sumeru", "draw2")
	_check(_charge(b) == want, "[17] 手牌满时抽到的牌进弃牌堆，仍记 draw2（charge=%d）" % _charge(b))


func _test_state_reflects() -> void:
	var b = _new_battle("sumeru")
	b._draw_into("player", 2)
	var st: Dictionary = b.nation_state("player")
	_check(int(st.get("charge", -1)) == _charge(b) and _charge(b) > 0,
		"[18] nation_state().charge 同步反映（state=%d，charge=%d）" % [int(st.get("charge", -1)), _charge(b)])
