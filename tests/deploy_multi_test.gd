extends SceneTree
## 指向性部署「多目标」验收测试（2026-12-13）
##
## 运行：
##   ... --headless --path . --script res://tests/deploy_multi_test.gd
##
## 背景：真实卡池里有 4 张单位（a021 冰萤术士 / a030 梦见月瑞希 / a037 爱可菲 /
## a049 辛焱）的部署特效是**两条 scope 不同**的指向效果（一条点友军、一条点敌军）。
## 旧 core 只有 resolve_deploy_target(Unit)：它把两条特效**都**按同一个目标结算一次，
## 而且用 effects[0] 的 scope 校验 —— 于是「收齐两个目标」时第 2 条必然判非法。
## UI 侧已按多目标写了前向兼容，本轮把 core 补齐。
##
## 本文件盯死 5 组性质：
##   [1] pending_deploy_targets_at(i) 逐条按自己的 scope 给集合
##   [2] resolve_deploy_targets 能把第 i 个目标喂给第 i 条特效（不是全喂同一个）
##   [3] 目标数量不足时不报错（缺的走自动目标），目标过多时忽略多余
##   [4] 非法目标（阵营不对 / 已死）→ 返回 false 且**不清空 pending**（UI 可以继续等）
##   [5] 单目标路径（resolve_deploy_target）行为不变，旧调用点不受影响

var failures: int = 0
var checks: int = 0

const EXPECTED_CHECKS := 38

var table: ReactionTable
var engine: EffectEngine


func _initialize() -> void:
	print("========== 指向性部署多目标测试 ==========")
	table = ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")
	engine = EffectEngine.new()
	engine.load_from_file()

	_test_targets_at_each_scope()
	_test_multi_resolve_pairs_in_order()
	_test_short_and_long_target_lists()
	_test_invalid_target_keeps_pending()
	_test_single_target_path_unchanged()

	if checks != EXPECTED_CHECKS:
		printerr("  [FAIL] 覆盖不完整：应执行 %d 项检查，实际 %d 项" % [EXPECTED_CHECKS, checks])
		failures += 1
	print("---------------------------------------")
	print("共 %d 项检查，失败 %d 项" % [checks, failures])
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, failures, EXPECTED_CHECKS])
	if failures == 0:
		print("PASS")
		quit(0)
	else:
		print("FAIL")
		quit(1)


# ---------------------------------------------------------------- 夹具

## 一张「部署时点友军 + 点敌军」的双指向单位。
##
## 两个特效都自己造、走 register_effect：不依赖 cards.json 里哪张卡恰好是双指向，
## 也不依赖 effects.json 里某条 id 的数值（那两份文件由别的线在改）。
func _dual_card() -> Card:
	return Card.from_dict({
		"id": "t_dual", "name": "双指向测试兵", "type": "unit", "cost": 1,
		"attack": 2, "defense": 6,
		"abilities": ["t_dual_ally", "t_dual_foe"],
	})


func _new_battle() -> Battle:
	var b := Battle.new()
	var me := Unit.from_dict({ "id": "me", "name": "我方", "hp": 60, "owner": "player" })
	var foes: Array[Unit] = [
		Unit.from_dict({ "id": "foe1", "name": "敌甲", "hp": 40, "attack": 1, "owner": "enemy" }),
		Unit.from_dict({ "id": "foe2", "name": "敌乙", "hp": 40, "attack": 1, "owner": "enemy" }),
	]
	b.setup(me, foes, [], table, 20261213)
	b.energy = 99
	b.enemy_energy = 99
	b.defer_deploy_for = "player"
	# 两条特效手工注入：友军 +3 护盾（scope=friendly_unit）、敌军 -3 血（scope=enemy_unit）。
	# 直接写 effect_engine 的公开表（effects 数组 + _by_id 索引），index 必须同时写两份，
	# 否则 get_effect(id) 查不到、特效会被当成「引用了不存在的特效」静默跳过。
	b.effect_engine.put_effect({ "id": "t_dual_ally", "name": "守护", "trigger": "on_deploy",
		"scope": "friendly_unit", "kind": "shield", "value": 3 })
	b.effect_engine.put_effect({ "id": "t_dual_foe", "name": "霜封", "trigger": "on_deploy",
		"scope": "enemy_unit", "kind": "damage", "value": 3 })
	# 双方各放一个普通单位当靶子
	b.board.place(b.enemies[0], "front", 1)
	b.board.place(b.enemies[1], "front", 2)
	return b


## 部署双指向单位，返回 [battle, 部署出来的单位]。
func _deploy_dual(b: Battle) -> Array:
	var card := _dual_card()
	b.hand.append(card)
	var ok: bool = b.play_card(card, null, 1)
	_check(ok, "双指向单位可正常部署")
	var nu: Unit = null
	for u in b.units_on_board("player"):
		if str(u.id) == "t_dual":
			nu = u
	_check(nu != null, "单位已上场")
	_check(b.has_pending_deploy(), "部署后进入待选目标状态")
	return [b, nu]


# ---------------------------------------------------------------- 测试段

func _test_targets_at_each_scope() -> void:
	print("[1] pending_deploy_targets_at(i) 逐条按自己的 scope 给集合")
	var pair := _deploy_dual(_new_battle())
	var b: Battle = pair[0]
	var nu: Unit = pair[1]
	if nu == null:
		_check(false, "[1] 缺夹具，跳过")
		return
	var ally_targets: Array = b.pending_deploy_targets_at(0)
	var foe_targets: Array = b.pending_deploy_targets_at(1)
	_check(not ally_targets.is_empty(), "第 1 条（友军）有合法目标（%d 个）" % ally_targets.size())
	_check(not foe_targets.is_empty(), "第 2 条（敌军）有合法目标（%d 个）" % foe_targets.size())
	_check(ally_targets.has(nu), "第 1 条集合含刚部署的友军自己")
	_check(not foe_targets.has(nu), "第 2 条集合不含友军")
	_check(not foe_targets.has(b.enemies[0]) == false, "第 2 条集合含敌方单位")
	_check(b.pending_deploy_targets_at(9).is_empty(), "越界索引返回空集合（不崩）")


func _test_multi_resolve_pairs_in_order() -> void:
	print("[2] resolve_deploy_targets 把第 i 个目标喂给第 i 条特效")
	var pair := _deploy_dual(_new_battle())
	var b: Battle = pair[0]
	var nu: Unit = pair[1]
	if nu == null:
		_check(false, "[2] 缺夹具，跳过")
		return
	var ally: Unit = b.pending_deploy_targets_at(0)[0]
	var foe: Unit = b.pending_deploy_targets_at(1)[0]
	var shield_before: int = ally.shield
	var hp_before: int = foe.hp
	var ok: bool = b.resolve_deploy_targets([ally, foe])
	_check(ok, "两个目标按顺序结算成功")
	_check(not b.has_pending_deploy(), "结算后 pending 清空")
	_check(ally.shield == shield_before + 3, "第 1 条特效打在友军身上（护盾 %d → %d）" % [
		shield_before, ally.shield])
	_check(foe.hp == hp_before - 3, "第 2 条特效打在敌军身上（hp %d → %d）" % [
		hp_before, foe.hp])


func _test_short_and_long_target_lists() -> void:
	print("[3] 目标数不足/过多都不报错")
	var pair := _deploy_dual(_new_battle())
	var b: Battle = pair[0]
	var nu: Unit = pair[1]
	if nu == null:
		_check(false, "[3] 缺夹具，跳过")
		return
	var ally: Unit = b.pending_deploy_targets_at(0)[0]
	# 只给 1 个目标：第 2 条走自动目标，仍然整批成功
	var ok_short: bool = b.resolve_deploy_targets([ally])
	_check(ok_short, "只给 1 个目标也能结算（缺的走自动目标）")
	_check(not b.has_pending_deploy(), "少给目标后 pending 正常清空")

	var pair2 := _deploy_dual(_new_battle())
	var b2: Battle = pair2[0]
	if pair2[1] == null:
		_check(false, "[3] 第二个夹具缺失")
		return
	var ally2: Unit = b2.pending_deploy_targets_at(0)[0]
	var foe2: Unit = b2.pending_deploy_targets_at(1)[0]
	# 多给一个目标：多余部分忽略，不报错
	var ok_long: bool = b2.resolve_deploy_targets([ally2, foe2, foe2])
	_check(ok_long, "多给目标也能结算（多余的忽略）")


func _test_invalid_target_keeps_pending() -> void:
	print("[4] 非法目标 → false 且不清空 pending")
	var pair := _deploy_dual(_new_battle())
	var b: Battle = pair[0]
	var nu: Unit = pair[1]
	if nu == null:
		_check(false, "[4] 缺夹具，跳过")
		return
	var ally: Unit = b.pending_deploy_targets_at(0)[0]
	# 阵营错位：把敌军填给第 1 条（友军）特效
	var ok_swap: bool = b.resolve_deploy_targets([b.enemies[0], b.enemies[1]])
	_check(not ok_swap, "阵营错位的目标被拒")
	_check(b.has_pending_deploy(), "被拒后 pending 仍然在（UI 可以继续等）")
	var ok_null: bool = b.resolve_deploy_targets([null, null])
	_check(not ok_null, "null 目标被拒")
	_check(b.has_pending_deploy(), "null 被拒后 pending 仍然在")
	# 最后用合法目标收摊，确认被拒过之后还能正常结算
	var foe: Unit = b.pending_deploy_targets_at(1)[0]
	_check(b.resolve_deploy_targets([ally, foe]), "被拒过之后仍可用合法目标结算")


func _test_single_target_path_unchanged() -> void:
	print("[5] 单目标路径（resolve_deploy_target）行为不变")
	var pair := _deploy_dual(_new_battle())
	var b: Battle = pair[0]
	var nu: Unit = pair[1]
	if nu == null:
		_check(false, "[5] 缺夹具，跳过")
		return
	var foe: Unit = b.pending_deploy_targets_at(1)[0]
	# 旧接口只能按 effects[0] 的 scope 校验：第 1 条是友军，传敌军必须被拒
	_check(not b.resolve_deploy_target(foe), "旧接口仍按 effects[0] 校验（敌军被拒）")
	var ally: Unit = b.pending_deploy_targets_at(0)[0]
	_check(b.resolve_deploy_target(ally), "旧接口传合法友军 → 结算成功")


# ---------------------------------------------------------------- 断言

func _check(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  [ok]   " + msg)
	else:
		failures += 1
		print("  [FAIL] " + msg)
