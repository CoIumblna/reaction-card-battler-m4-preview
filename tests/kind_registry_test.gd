extends "res://tests/lib/test_base.gd"
## 第二十七轮：effect kind 注册表分派测试（`_apply_one_effect` 的巨型 match → 注册表）。
##
## 运行：
##   ... --headless --path . --script res://tests/kind_registry_test.gd
##
## 锁住四件事：
##   [1] 注册表形态：KIND_GLOBAL_HANDLERS / KIND_TARGET_HANDLERS 的键覆盖 EffectKinds.KINDS
##       全部 47 种、两表互斥、无空 handler；每个 handler 都是 `_apply_kind_<kind>`，在
##       effect_rules.gd 里真实存在且签名正确（全局 -> bool / 逐目标 -> int）；precheck 表合法；
##       全部 kind 字面量（含 data 的 also[] 在用的 attach）都留在 effect_rules.gd 源文本里 ——
##       tests/effect_kinds_test.gd [6] 只扫 core 源文本，注册表不能把字面量挪去 helper 文件。
##   [2] 行为冒烟：全局 handler 的 true / false、逐目标 handler 的 done / continue、
##       退场清理（含 verdict 改判后 ctx["t"] 写回、清理落在真正被打死的目标上）、
##       未知 kind 等价 `_: pass`（有目标 true / 无目标 false）、verdict 前置判定。
##
## 既有漂移已修（第二十七轮）：data/tables/effects.json 的 also[] 里用了 `"kind": "attach"`，
## 但 EffectKinds.KINDS 原先没列它（[4] 只校验主效果 kind，所以一直是绿的）。现在 attach
## 已补进 KINDS（48 种），注册表与 KINDS 一一对应。

const EffectKindsScript := preload("res://src/core/effect_kinds.gd")
const EffectRulesScript := preload("res://src/core/effect_rules.gd")

const EXPECTED_CHECKS := 19

var table: ReactionTable


func _initialize() -> void:
	print("========== effect kind 注册表分派（第二十七轮）测试 ==========")
	table = ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")
	_test_registry_shape()
	_test_dispatch_smoke()
	_finish()


# ---------------------------------------------------------------- 夹具

func _new_battle() -> Battle:
	var b := Battle.new()
	var player := Unit.from_dict({ "id": "player", "name": "旅行者", "hp": 60 })
	var enemy := Unit.from_dict({ "id": "enemy", "name": "训练假人", "hp": 9999 })
	var enemies: Array[Unit] = [enemy]
	var cards: Array = DataLoader.load_cards()
	var deck: Array = [cards[0], cards[0], cards[0], cards[0], cards[0]]
	b.setup(player, enemies, deck, table, 20261227)
	return b


func _place_foe(b: Battle, id: String, hp: int, attack: int = 1, slot: int = 1) -> Unit:
	var u := Unit.from_dict({
		"id": id, "name": "靶子_" + id, "hp": hp, "attack": attack,
		"owner": "enemy", "unit_class": "infantry",
	})
	b.board.place(u, "front", slot)
	return u


func _last_log(b: Battle) -> String:
	var ll: Array = b.log_lines
	return str(ll[ll.size() - 1]) if not ll.is_empty() else ""


# ---------------------------------------------------------------- [1] 注册表形态

func _test_registry_shape() -> void:
	var KINDS: Array = EffectKindsScript.KINDS
	var g: Dictionary = EffectRulesScript.KIND_GLOBAL_HANDLERS
	var t: Dictionary = EffectRulesScript.KIND_TARGET_HANDLERS
	var pre: Dictionary = EffectRulesScript.KIND_TARGET_PRECHECKS
	var src := FileAccess.get_file_as_string("res://src/core/effect_rules.gd")
	var er = EffectRulesScript.new()

	var registered: Array = []
	for k in g.keys():
		registered.append(str(k))
	for k in t.keys():
		registered.append(str(k))

	var missing: Array = []
	for k in KINDS:
		if not registered.has(k):
			missing.append(k)
	_check(missing.is_empty(), "[1] 注册表覆盖 EffectKinds.KINDS 全部 %d 种 kind（缺 %d：%s）" % [
		KINDS.size(), missing.size(), str(missing)])

	var extra: Array = []
	for k in registered:
		if not KINDS.has(k):
			extra.append(k)
	extra.sort()
	_check(extra.is_empty(), "[1] 注册表 == KINDS（无多出项，实际多出：%s）" % str(extra))

	var overlap: Array = []
	for k in g.keys():
		if t.has(k):
			overlap.append(str(k))
	_check(overlap.is_empty(), "[1] 全局表与逐目标表互斥（重叠 %s）" % str(overlap))

	_check(registered.size() == KINDS.size() and g.size() + t.size() == registered.size(),
		"[1] 注册表共 %d 条 = KINDS %d（实际 g=%d + t=%d = %d）" % [
			registered.size(), KINDS.size(), g.size(), t.size(), g.size() + t.size()])

	var bad_handler: Array = []
	for k in g.keys():
		var h := str(g[k])
		if h != "_apply_kind_%s" % k or not er.has_method(h) \
				or src.find("func %s(ctx: Dictionary) -> bool:" % h) < 0:
			bad_handler.append(k)
	for k in t.keys():
		var h2 := str(t[k])
		if h2 != "_apply_kind_%s" % k or not er.has_method(h2) \
				or src.find("func %s(ctx: Dictionary) -> int:" % h2) < 0:
			bad_handler.append(k)
	_check(bad_handler.is_empty(),
		"[1] 每个注册项都是 `_apply_kind_<kind>`，方法在 effect_rules.gd 真实存在且签名正确（全局 -> bool / 逐目标 -> int）（坏 %d：%s）" % [
			bad_handler.size(), str(bad_handler)])

	var bad_pre: Array = []
	for k in pre.keys():
		var h3 := str(pre[k])
		if not t.has(k) or not er.has_method(h3) \
				or src.find("func %s(ctx: Dictionary) -> bool:" % h3) < 0:
			bad_pre.append(k)
	_check(pre.has("verdict") and bad_pre.is_empty(),
		"[1] KIND_TARGET_PRECHECKS 只引用逐目标 kind，precheck 方法存在且签名 -> bool（坏：%s）" % str(bad_pre))

	var no_lit: Array = []
	for k in registered:
		if src.find('"%s":' % k) < 0:
			no_lit.append(k)
	_check(no_lit.is_empty(),
		"[1] 全部 %d 个 kind 的 `\"<kind>\":` 字面量都留在 effect_rules.gd 源文本里（effect_kinds_test [6] 的扫描范围）（缺：%s）" % [
			registered.size(), str(no_lit)])


# ---------------------------------------------------------------- [2] 行为冒烟

func _test_dispatch_smoke() -> void:
	# 全局 handler：ramp 返回 true
	var b := _new_battle()
	var ok: bool = b._apply_one_effect(b._hq_of("player"),
		{"kind": "ramp", "value": 2, "scope": "self", "name": "注册表测试"}, {})
	_check(ok and b.energy == 2 and _last_log(b).find("获得 2 点指挥点") >= 0,
		"[2] 全局 handler ramp：返回 true、能量 0→%d、战报正确" % b.energy)

	# 全局 handler：draw 返回 true
	b = _new_battle()
	var hand0: int = b.hand.size()
	ok = b._apply_one_effect(b._hq_of("player"),
		{"kind": "draw", "value": 2, "scope": "self", "name": "注册表测试"}, {})
	_check(ok and b.hand.size() == hand0 + 2 and _last_log(b).find("抽 2 张牌") >= 0,
		"[3] 全局 handler draw：返回 true、手牌 %d→%d" % [hand0, b.hand.size()])

	# 全局 handler 的 false 返回不被吞：add_card 找不到原型 → false
	b = _new_battle()
	ok = b._apply_one_effect(b._hq_of("player"),
		{"kind": "add_card", "card_id": "__no_such_card__", "value": 0, "scope": "self", "name": "注册表测试"}, {})
	_check(not ok, "[4] 全局 handler add_card 找不到卡 → 返回 false（原 return false 语义保留）")

	# 逐目标 handler：damage
	b = _new_battle()
	var u := _place_foe(b, "k_dmg", 5)
	ok = b._apply_one_effect(b._hq_of("player"),
		{"kind": "damage", "value": 2, "scope": "enemy_unit", "name": "注册表测试", "element": ""}, {"target": u})
	_check(ok and u.hp == 3, "[5] 逐目标 handler damage：返回 true、hp 5→%d（期望 3）" % u.hp)

	# 逐目标 handler：shield
	b = _new_battle()
	var u2 := _place_foe(b, "k_sh", 5)
	ok = b._apply_one_effect(b._hq_of("player"),
		{"kind": "shield", "value": 4, "scope": "enemy_unit", "name": "注册表测试"}, {"target": u2})
	_check(ok and u2.shield == 4, "[6] 逐目标 handler shield：返回 true、护盾 0→%d（期望 4）" % u2.shield)

	# 逐目标 handler：attach（KINDS 之外的既有漂移项，也要能走注册表）
	b = _new_battle()
	var ally := Unit.from_dict({
		"id": "k_ally", "name": "友军", "hp": 10, "attack": 1,
		"owner": "player", "unit_class": "infantry",
	})
	b.board.place(ally, "player_support", 1)
	ok = b._apply_one_effect(b._hq_of("player"),
		{"kind": "attach", "element": "fire", "value": 1, "scope": "friendly_unit", "name": "注册表测试"}, {"target": ally})
	_check(ok and (ally.auras as Array).size() == 1,
		"[7] 逐目标 handler attach：返回 true、附着数 %d（期望 1）" % (ally.auras as Array).size())

	# 逐目标 handler 的 continue 语义：bounce 打到总部 → 跳过本目标清理、返回 true、总部仍在
	b = _new_battle()
	var hq := b._hq_of("enemy")
	var hq_hp: int = hq.hp
	ok = b._apply_one_effect(b._hq_of("player"),
		{"kind": "bounce", "value": 0, "scope": "enemy_hq", "name": "注册表测试"}, {})
	_check(ok and hq.hp == hq_hp and not b.board.position_of(hq).is_empty() \
			and _last_log(b).find("对总部无效") >= 0,
		"[8] bounce 对总部 → continue 语义：返回 true、总部未被移除（hp %d）" % hq.hp)

	# 逐目标 handler 正常结束后仍做退场清理：execute 击杀 → 棋盘移除 + 退场日志
	b = _new_battle()
	var u3 := _place_foe(b, "k_exec", 5, 1)
	ok = b._apply_one_effect(b._hq_of("player"),
		{"kind": "execute", "value": 3, "scope": "enemy_unit", "name": "注册表测试"}, {"target": u3})
	_check(ok and u3.hp <= 0 and not b.units_on_board("enemy").has(u3) and _last_log(b).find("退场") >= 0,
		"[9] execute 击杀 → 退场清理仍执行（棋盘已移除、末行战报=%s）" % _last_log(b))

	# 未知 kind：有目标 → 等价 `_: pass`：返回 true、不动目标
	b = _new_battle()
	var u4 := _place_foe(b, "k_unknown", 7)
	ok = b._apply_one_effect(b._hq_of("player"),
		{"kind": "__no_such_kind__", "value": 3, "scope": "enemy_unit", "name": "注册表测试"}, {"target": u4})
	_check(ok and u4.hp == 7, "[10] 未知 kind + 有目标 → 返回 true、目标 hp 不变（%d）" % u4.hp)

	# 未知 kind：无目标 → 返回 false
	b = _new_battle()
	ok = b._apply_one_effect(b._hq_of("player"),
		{"kind": "__no_such_kind__", "value": 3, "scope": "", "name": "注册表测试"}, {})
	_check(not ok, "[11] 未知 kind + 无目标 → 返回 false")

	# verdict 前置判定：场上无已立案敌人 → 返回 false + 专属战报
	b = _new_battle()
	var u5 := _place_foe(b, "k_unmarked", 8)
	ok = b._apply_one_effect(b._hq_of("player"),
		{"kind": "verdict", "value": 3, "scope": "enemy_unit", "name": "有罪判决"}, {"target": u5})
	_check(not ok and u5.hp == 8 and _last_log(b).find("无法定罪（场上没有已立案的敌方单位）") >= 0,
		"[12] verdict 前置判定：无已立案敌人 → false（战报：%s）" % _last_log(b))

	# verdict 改判 + ctx["t"] 写回：extra.target 是未立案的 A，handler 改打已立案的 B，
	# 退场清理必须落在 B（被真正打死的那只）而不是 A。
	b = _new_battle()
	var a := _place_foe(b, "k_verdict_a", 10, 1, 1)
	var bv := _place_foe(b, "k_verdict_b", 2, 1, 2)
	bv.marked = 1
	ok = b._apply_one_effect(b._hq_of("player"),
		{"kind": "verdict", "value": 3, "scope": "enemy_unit", "name": "有罪判决"}, {"target": a})
	_check(ok and bv.hp <= 0 and not b.units_on_board("enemy").has(bv) \
			and b.units_on_board("enemy").has(a) and a.hp == 10 and _last_log(b).find("退场") >= 0,
		"[13] verdict 改判到已立案 B → B 被定罪并退场移除、A 保持 10 血（A hp=%d，B 仍在棋盘=%s）" % [
			a.hp, str(b.units_on_board("enemy").has(bv))])
