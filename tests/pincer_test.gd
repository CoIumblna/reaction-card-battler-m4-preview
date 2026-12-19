extends SceneTree
## 钳击（pincer）机制验收测试（2026-12-13）
##
## 运行：
##   ... --headless --path . --script res://tests/pincer_test.gd
##
## 背景：用户定稿的语义是
##   「钳击：X 表示部署时指定一个友方单位，当该单位和指定友方单位同时处于场上时，
##     两者均具有 X 效果，当任意一方离场，效果消失。」
## 旧实现只是「同线左右都有友军 → 本人 +2 攻」的站位加成，与本语义无关，已整块删除。
##
## 本文件盯死 5 条性质（每条都对应一个真实会写错的点）：
##   [1] 部署带钳击的单位 → 进入待指定状态，可选列表不含总部和自己
##   [2] 指定搭档后，**双方**的属性/效果都变了
##   [3] **搭档死亡后，存活方效果消失**（最容易写成「部署时一次性加属性」而漏掉）
##   [4] **指定方自己死亡后，另一方效果也消失**（链接必须双向）
##   [5] 场上没有其他友军时，部署后不进入待指定状态、也不报错
## 另外补两条：
##   [6] 放弃指定（cancel_pincer）→ 没有钳击效果、状态干净
##   [7] AI 部署钳击单位时自动挑搭档，不会永远挂在待指定状态

var failures: int = 0
var checks: int = 0
var table: ReactionTable

const EXPECTED_CHECKS := 43


func _initialize() -> void:
	print("========== 钳击（pincer）机制测试 ==========")
	table = ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")

	_test_deploy_enters_pending()
	_test_partner_links_both()
	_test_partner_death_clears()
	_test_self_death_clears()
	_test_no_ally_no_pending()
	_test_cancel()
	_test_ai_picks_partner()
	_test_non_stat_x()
	_test_default_fallback()

	if checks != EXPECTED_CHECKS:
		printerr("  [FAIL] 覆盖不完整：本文件应执行 %d 项检查，实际 %d 项（有测试段被跳过 / 运行期脚本报错打断）" % [EXPECTED_CHECKS, checks])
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

func _new_battle() -> Battle:
	var b := Battle.new()
	var player := Unit.from_dict({ "id": "player", "name": "旅行者", "hp": 60 })
	var enemy := Unit.from_dict({ "id": "enemy", "name": "训练假人", "hp": 9999 })
	var enemies: Array[Unit] = [enemy]
	b.setup(player, enemies, [], table, 20261213)
	# 部署要花钱，测试里直接给足（不走正常回合流程，省掉一堆与本机制无关的准备）
	b.energy = 10
	b.enemy_energy = 10
	# 钳击 X 走运行时登记：测试不该依赖 cards.json 的具体内容
	# （那份文件由另一条工作线在改），也不该依赖 effects.json 里某条 id 恰好存在。
	b.register_pincer_spec("t_pincer", {"kind": "stat_mod", "stat": "attack", "value": 2})
	return b


## 造一张带钳击关键词的单位卡。attack/defense 取得容易心算。
func _pincer_card(id: String = "t_pincer") -> Card:
	return Card.from_dict({
		"id": id, "name": "钳击测试兵", "type": "unit", "cost": 1,
		"attack": 2, "defense": 5, "keywords": ["pincer"],
	})


## 造一张普通单位卡（不带钳击）。
func _plain_card(id: String) -> Card:
	return Card.from_dict({
		"id": id, "name": "普通兵", "type": "unit", "cost": 1,
		"attack": 3, "defense": 5, "keywords": [],
	})


## 直接在指定线上摆一个普通单位（不经过部署流程）。
func _place(b: Battle, line: String, index: int, attack: int, hp: int = 5) -> Unit:
	var u := Unit.from_dict({
		"id": "ally_%s_%d" % [line, index], "name": "友军",
		"hp": hp, "attack": attack, "owner": "player", "element": Element.NONE,
	})
	b.board.place(u, line, index)
	return u


func _check(condition: bool, message: String) -> void:
	checks += 1
	if condition:
		print("  [ok]   %s" % message)
	else:
		failures += 1
		printerr("  [FAIL] %s" % message)


func _check_eq(actual, expected, message: String) -> void:
	_check(actual == expected, "%s（期望 %s，实际 %s）" % [message, str(expected), str(actual)])


# ---------------------------------------------------------------- 用例

func _test_deploy_enters_pending() -> void:
	print("[1] 部署带钳击的单位 → 进入待指定状态，可选列表不含总部和自己")
	var b := _new_battle()
	var ally := _place(b, "player_support", 1, 3)
	_check(b._deploy_unit(_pincer_card(), "player", -1), "钳击单位部署成功")
	_check(b.pincer_needs_target("player"), "部署后进入「待指定钳击搭档」状态")
	var targets: Array = b.pincer_targets("player")
	_check_eq(targets.size(), 1, "可选搭档只有场上那 1 个友军")
	# 总部在 player_support 的 0 号格，是 units_on_board 的第一项 ——
	# 如果不排除总部，这里会拿到「友方总部」并且列表长度变成 2。
	_check(targets.has(ally) and not targets.has(b.player), "列表含那个友军、不含总部与自己")


func _test_partner_links_both() -> void:
	print("[2] 指定搭档后，双方属性都变了")
	var b := _new_battle()
	var ally := _place(b, "player_support", 1, 3)
	b._deploy_unit(_pincer_card(), "player", -1)
	var pincer_unit: Unit = null
	for u in b.units_on_board("player"):
		if str(u.id) == "t_pincer":
			pincer_unit = u
	_check(pincer_unit != null, "部署出来的钳击单位能在场上查到")
	# 部署瞬间还没有搭档，双方都不该有钳击加成
	_check_eq(b.stat_of(ally, "attack"), 3, "未指定搭档时友军不吃钳击（3）")
	_check_eq(b.stat_of(pincer_unit, "attack"), 2, "未指定搭档时钳击单位自己也不吃（2）")
	_check(b.set_pincer_partner(str(pincer_unit.id), str(ally.id)), "指定搭档成功")
	_check_eq(b.stat_of(ally, "attack"), 5, "搭档（友军）获得 +2 攻（3 → 5）")
	_check_eq(b.stat_of(pincer_unit, "attack"), 4, "钳击单位自己也获得 +2 攻（2 → 4）")
	_check(not b.pincer_needs_target("player"), "指定完成后待指定状态被清掉")


func _test_partner_death_clears() -> void:
	print("[3] 搭档死亡后，存活方效果消失")
	var b := _new_battle()
	var ally := _place(b, "player_support", 2, 3)
	b._deploy_unit(_pincer_card(), "player", -1)
	var pu: Unit = null
	for u in b.units_on_board("player"):
		if str(u.id) == "t_pincer":
			pu = u
	_check(b.set_pincer_partner(str(pu.id), str(ally.id)), "先建立钳击链接")
	_check_eq(b.stat_of(pu, "attack"), 4, "建立链接后钳击单位 +2（2 → 4）")
	# 打死搭档，走统一清场（体面地经过 on_destroyed / _remove_unit）
	ally.hp = 0
	b._sweep_dead()
	_check(not b.units_on_board("player").has(ally), "搭档确实已离场")
	_check_eq(b.stat_of(pu, "attack"), 2,
		"搭档离场后存活方的钳击效果消失（回到 2，而不是留在 4）")


func _test_self_death_clears() -> void:
	print("[4] 指定方自己死亡后，另一方效果也消失")
	var b := _new_battle()
	var ally := _place(b, "player_support", 2, 3)
	b._deploy_unit(_pincer_card(), "player", -1)
	var pu: Unit = null
	for u in b.units_on_board("player"):
		if str(u.id) == "t_pincer":
			pu = u
	_check(b.set_pincer_partner(str(pu.id), str(ally.id)), "先建立钳击链接")
	_check_eq(b.stat_of(ally, "attack"), 5, "建立链接后搭档也 +2（3 → 5）")
	pu.hp = 0
	b._sweep_dead()
	_check(not b.units_on_board("player").has(pu), "钳击单位确实已离场")
	# 这一条最容易写错：如果链指是单向的（只写 A→B），B 那边永远不知道自己已经没搭档了。
	_check_eq(b.stat_of(ally, "attack"), 3,
		"钳击单位离场后另一方的效果也消失（回到 3）")


func _test_no_ally_no_pending() -> void:
	print("[5] 场上没有其他友军时，部署后不进入待指定状态、也不报错")
	var b := _new_battle()
	var ok := b._deploy_unit(_pincer_card(), "player", -1)
	_check(ok, "空场部署钳击单位成功（没有搭档可选也不该失败）")
	_check(not b.pincer_needs_target("player"), "没有合法搭档 → 不进入待指定状态")
	_check_eq(b.pincer_targets("player").size(), 0, "可选列表为空")
	# 没有搭档就不该有钳击效果，但单位本身要正常站在场上
	var pu: Unit = null
	for u in b.units_on_board("player"):
		if str(u.id) == "t_pincer":
			pu = u
	_check(pu != null, "单位仍然正常在场（只是没有钳击效果）")
	_check_eq(b.stat_of(pu, "attack"), 2, "没有搭档 → 钳击效果不生效（2）")


func _test_cancel() -> void:
	print("[6] 放弃指定 → 没有钳击效果，状态干净")
	var b := _new_battle()
	var ally := _place(b, "player_support", 1, 3)
	b._deploy_unit(_pincer_card(), "player", -1)
	var pu: Unit = null
	for u in b.units_on_board("player"):
		if str(u.id) == "t_pincer":
			pu = u
	_check(b.pincer_needs_target("player"), "部署后先处于待指定状态")
	b.cancel_pincer()
	_check(not b.pincer_needs_target("player"), "取消后待指定状态被清掉")
	_check_eq(b.stat_of(pu, "attack"), 2, "取消后钳击单位没有效果（2）")
	_check_eq(b.stat_of(ally, "attack"), 3, "取消后友军也没有效果（3）")


func _test_ai_picks_partner() -> void:
	print("[7] AI 部署钳击单位时自动挑搭档")
	var b := _new_battle()
	b.ai_sides = { "player": false, "enemy": true }
	# 敌方线上先摆两个友军：攻击 3 和攻击 5，AI 应该挑攻击最高的那个。
	var weak := Unit.from_dict({
		"id": "ai_weak", "name": "弱友军", "hp": 5, "attack": 3,
		"owner": "enemy", "element": Element.NONE,
	})
	var strong := Unit.from_dict({
		"id": "ai_strong", "name": "强友军", "hp": 4, "attack": 5,
		"owner": "enemy", "element": Element.NONE,
	})
	b.board.place(weak, "enemy_support", 1)
	b.board.place(strong, "enemy_support", 2)
	b._deploy_unit(_pincer_card(), "enemy", -1)
	var ai_unit: Unit = null
	for u in b.units_on_board("enemy"):
		if str(u.id) == "t_pincer":
			ai_unit = u
	_check(ai_unit != null, "AI 的钳击单位已部署")
	# AI 必须当场挑好：绝不能留在待指定状态（它没有 UI 循环去点目标，会永远卡住）
	_check(not b.pincer_needs_target("enemy"), "AI 不会停在「待指定」状态")
	_check_eq(b.stat_of(ai_unit, "attack"), 4, "AI 的钳击单位吃到 +2（2 → 4）")
	# 挑中的是攻击最高的那个：strong 3→? 注意 strong 原生 5，+2 后 7；weak 保持 3
	_check_eq(b.stat_of(strong, "attack"), 7, "AI 挑了攻击最高的友军当搭档（5 → 7）")
	_check_eq(b.stat_of(weak, "attack"), 3, "没被选中的友军不吃加成（3）")


## X 不一定是纯属性。这条盯的是「非 stat_mod 的 X 也真的会结算」——
## 如果只实现 stat_of 那一条分支，damage_on_attack / reduce_damage 会静默变成死数据，
## 数据作者写上去以后在游戏里完全看不出来（这类「配了但没生效」最难被发现）。
func _test_non_stat_x() -> void:
	print("[8] 非属性类 X：攻击追加伤害 / 减伤都生效，且离场后一起消失")
	var b := _new_battle()
	# X = 攻击时追加 2 点伤害
	b.register_pincer_spec("t_pincer_dmg", {"kind": "damage_on_attack", "value": 2})
	# X = 受伤 -1
	b.register_pincer_spec("t_pincer_red", {"kind": "reduce_damage", "value": 1})

	# --- 追加伤害 ---
	var ally := _place(b, "player_support", 1, 3)
	var atk_card := Card.from_dict({
		"id": "t_pincer_dmg", "name": "钳击攻击兵", "type": "unit", "cost": 1,
		"attack": 4, "defense": 5, "keywords": ["pincer"],
	})
	b._deploy_unit(atk_card, "player", -1)
	var attacker: Unit = null
	for u in b.units_on_board("player"):
		if str(u.id) == "t_pincer_dmg":
			attacker = u
	# 目标：敌方一个 10 血的假人
	var dummy := Unit.from_dict({
		"id": "dummy", "name": "靶子", "hp": 10, "attack": 0,
		"owner": "enemy", "element": Element.NONE,
	})
	# 摆在**前线**而不是敌方支援线：步兵只能打相邻线（_line_span_to），
	# 放支援线会让这一下攻击根本打不出去，测的就不是钳击而是射程了。
	b.board.place(dummy, "front", 1)
	_check(b.set_pincer_partner(str(attacker.id), str(ally.id)), "建立钳击链接（追加伤害型）")
	_check_eq(b._pincer_extra_attack_damage(attacker), 2, "link 生效时追加伤害为 2")
	# 真打一下：4（原生）+2（钳击）= 6，靶子 10 → 4。
	# 新部署的单位默认 block_actions（当回合不能动），这里手动解锁——
	# 本测试要验的是「伤害公式里有没有那 +2」，不是「当回合能不能打」。
	attacker.reset_actions()
	b.attack_unit(attacker, dummy)
	_check_eq(dummy.hp, 4, "攻击时钳击的 +2 追加伤害真的打出去了（10 → 4）")
	ally.hp = 0
	b._sweep_dead()
	_check_eq(b._pincer_extra_attack_damage(attacker), 0, "搭档离场后追加伤害归零")

	# --- 减伤 ---
	var b2 := _new_battle()
	b2.register_pincer_spec("t_pincer_red", {"kind": "reduce_damage", "value": 1})
	var ally2 := _place(b2, "player_support", 1, 3)
	var red_card := Card.from_dict({
		"id": "t_pincer_red", "name": "钳击护兵", "type": "unit", "cost": 1,
		"attack": 2, "defense": 6, "keywords": ["pincer"],
	})
	b2._deploy_unit(red_card, "player", -1)
	var guard: Unit = null
	for u in b2.units_on_board("player"):
		if str(u.id) == "t_pincer_red":
			guard = u
	_check(b2.set_pincer_partner(str(guard.id), str(ally2.id)), "建立钳击链接（减伤型）")
	_check_eq(b2._keyword_damage_reduction(guard), 1, "link 生效时减伤为 1")
	ally2.hp = 0
	b2._sweep_dead()
	_check_eq(b2._keyword_damage_reduction(guard), 0, "搭档离场后减伤归零")


## 兜底：卡面印着「钳击」但 cards.json 里还没配 X 时，不该变成「有词条没效果」的死卡。
## a008 千年珍珠骏麟现在就是这个状态（keywords 里有 pincer，数据里没有 pincer 字段），
## 所以要确保这条路径给出一个可用的默认值，而不是静默无效果。
func _test_default_fallback() -> void:
	print("[9] 有钳击词条但数据没配 X → 走兜底 +2 攻，不是死卡")
	var b := _new_battle()   # 注意：这里**不** register_pincer_spec
	var ally := _place(b, "player_support", 1, 3)
	var bare := Card.from_dict({
		"id": "t_pincer_bare", "name": "无参数钳击兵", "type": "unit", "cost": 1,
		"attack": 2, "defense": 5, "keywords": ["pincer"],
	})
	b._deploy_unit(bare, "player", -1)
	var pu: Unit = null
	for u in b.units_on_board("player"):
		if str(u.id) == "t_pincer_bare":
			pu = u
	_check(b.pincer_needs_target("player"), "带词条就进待指定状态（不依赖数据字段）")
	_check(b.set_pincer_partner(str(pu.id), str(ally.id)), "指定搭档成功")
	_check_eq(b.stat_of(pu, "attack"), 4, "数据没配 X 时兜底 +2 攻（2 → 4）")

