extends SceneTree
## M3.10 常态特效 / 总部主动技能 验收测试 —— **待启用基线**
##
## 运行：
##   ... --headless --path . --script res://tests/pending/effect_test.gd
##   （或直接跑 run_tests.bat，PART 1.5 会把本文件报成 [PENDING] / [READY  ]）
##
## 规格：docs/implementation-tasks.md §45（重点 §45.2 数据契约 / §45.3 三枚举 /
##       §45.4.1 接口清单 / §45.4.2 四个落地约定 / §45.6 本文件的八段）
## 施工：§45.4 三步（unit.gd 字段 → effect_engine.gd → battle.gd 接线），
##       本文件对应第 3 步做完才可能全绿；第 1–2 步只能让 [1][2][3][6] 段先绿。
##
## 【为什么整个文件先探测 EffectEngine 存不存在】
## 实测（本仓库 §42 那批基线踩过）：在 Godot 4.7 里调一个**不存在**的方法，
## 哪怕用 obj.call("x") 动态调用，都会抛 SCRIPT ERROR 并**中断 _initialize**，
## quit() 不执行 → 进程挂到 run_tests.bat 的 90 s 超时，报 [HUNG] 而不是 [PENDING]。
## 所以：文件级没有引擎就整批记红；段级没有方法就用 _need() 记一条红再 return。
##
## 【八段对应 §45.6】
##   [1] 数据契约 6    [2] stat_bonus 6    [3] reduce_damage 5   [4] on_enter_front 5
##   [5] turn_start 4  [6] once 系列 4     [7] 总部主动技能 6   [8] 不破坏既有 4

var failures: int = 0
var checks: int = 0
var table: ReactionTable
var engine = null          # EffectEngine 实例（没实现时为 null）

## 全绿时应执行 40 项；对不上 = 有测试段被静默跳过，所以这个数字本身也是一条断言。
const EXPECTED_CHECKS := 40

const EFFECTS_PATH := "res://data/tables/effects.json"
const ENGINE_PATH := "res://src/core/effect_engine.gd"


func _initialize() -> void:
	print("========== M3.10 常态特效 / 总部主动技能测试 ==========")
	table = ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")

	engine = _make_engine()
	if engine == null:
		# 干净的红：恰好 40 条失败，不挂死、不报 SCRIPT ERROR。
		for i in range(EXPECTED_CHECKS):
			_check(false, "EffectEngine 还没就绪（缺 src/core/effect_engine.gd，或 load_from_file 失败）——本文件 %d 项全记失败" % EXPECTED_CHECKS)
		_finish()
		return

	_test_data_contract()
	_test_stat_bonus()
	_test_reduce_damage()
	_test_on_enter_front()
	_test_turn_start()
	_test_once_semantics()
	_test_hq_actives()
	_test_no_regression()

	_finish()


func _finish() -> void:
	if checks != EXPECTED_CHECKS:
		printerr("  [FAIL] [COVERAGE] 覆盖不完整：本文件应执行 %d 项检查，实际 %d 项（有测试段被跳过 / 运行期脚本报错打断）" % [EXPECTED_CHECKS, checks])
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


# ---------------------------------------------------------------- 断言 / 门卫

func _check(condition: bool, message: String) -> void:
	checks += 1
	if condition:
		print("  [ok]   %s" % message)
	else:
		failures += 1
		printerr("  [FAIL] %s" % message)


func _check_eq(actual, expected, message: String) -> void:
	_check(actual == expected, "%s（期望 %s，实际 %s）" % [message, str(expected), str(actual)])


## 方法没实现时记一条红并让该段提前退出（见文件头「为什么整个文件先探测」）。
## 注意：**成功时不计数** —— 这样 EXPECTED_CHECKS 就等于「真实断言条数」，
## 与 elemental_shield_test 的 _require() 同一惯例。失败时会多出 1 条红，
## 同时总条数对不上会再触发一条「覆盖不完整」，所以仍然稳稳是红的。
func _need(obj: Object, method: String, section: String) -> bool:
	if obj != null and obj.has_method(method):
		return true
	_check(false, "%s：EffectEngine 还没有 %s()（等 §45.4 第 2 步）" % [section, method])
	return false


func _need_battle(b: Object, method: String, section: String) -> bool:
	if b != null and b.has_method(method):
		return true
	_check(false, "%s：Battle 还没有 %s()（等 §45.4 第 3 步 / §45.8）" % [section, method])
	return false


# ---------------------------------------------------------------- 造物

## 读不到引擎时返回 null（绝不裸调，否则整个进程挂死）。
func _make_engine():
	if not ResourceLoader.exists(ENGINE_PATH):
		return null
	var scr = load(ENGINE_PATH)
	if scr == null:
		return null
	var e = scr.new()
	if e == null or not e.has_method("load_from_file"):
		return null
	if not bool(e.call("load_from_file", EFFECTS_PATH)):
		return null
	return e


## 一张挂了指定特效的单位卡（走 from_dict，保证 abilities 走的是生产路径）。
## 注意：§45.4 第 1 步之前 Unit 没有 abilities 分支，这里传进去会被静默丢掉 —— 那正是本文件要抓的 bug。
func _unit(id: String, ability: String = "", hp: int = 20, attack: int = 1, owner: String = "player") -> Unit:
	var d := { "id": id, "name": id, "hp": hp, "attack": attack, "owner": owner }
	if ability != "":
		d["abilities"] = [ability]
	return Unit.from_dict(d)


func _hq_unit(ability: String, hp: int = 20, owner: String = "player") -> Unit:
	var d := { "id": "test_hq", "name": "测试总部", "hp": hp, "is_hq": true, "owner": owner }
	if ability != "":
		d["abilities"] = [ability]
	return Unit.from_dict(d)


func _new_battle() -> Battle:
	var b := Battle.new()
	var player := Unit.from_dict({ "id": "player", "name": "旅行者", "hp": 60 })
	var enemy := Unit.from_dict({ "id": "enemy", "name": "训练假人", "hp": 9999 })
	var enemies: Array[Unit] = [enemy]
	b.setup(player, enemies, DataLoader.load_cards(), table, 20261202)
	b.first_move = "player"
	b.start_battle()
	b.energy = 10
	return b


## 裸棋盘：只测引擎算数，不需要 Battle（这就是 stat_bonus 带 board 参数的好处）。
func _new_board() -> Board:
	var bd := Board.new()
	bd.setup()
	return bd


## 把测试总部换进棋盘（0 号格）。§45.8 第 2 步之后这里也可以改成走 setup 参数。
func _install_hq(b: Battle, hq: Unit, owner: String = "player") -> void:
	if owner == "player":
		b.board.PLAYER_HQ = hq
		b.board.slots["player_support"][Board.HQ_SLOT] = hq
	else:
		b.board.ENEMY_HQ = hq
		b.board.slots["enemy_support"][Board.HQ_SLOT] = hq


## 读 Battle 的断抽计数。字段还没加（§45.4.2 约定 1 未做）时返回 -1，
## 这样断言会红，但**不会因为访问不存在的属性而编译失败**（那会显示成 0 项检查）。
func _blocked_of(b: Object, owner: String) -> int:
	var v = b.get("draw_blocked")
	if typeof(v) != TYPE_DICTIONARY:
		return -1
	return int(v.get(owner, 0))


## 读 Unit 上挂的特效 id 列表。§45.4 第 1 步之前 Unit 没有 abilities 字段，返回空数组。
func _abilities_of(u: Object) -> Array:
	var v = u.get("abilities")
	if typeof(v) != TYPE_ARRAY:
		return []
	return v


# ---------------------------------------------------------------- [1] 数据契约

func _test_data_contract() -> void:
	print("[1] 数据契约：表能读、字段齐、引擎能按 id 查、常驻与主动能分开")
	if not _need(engine, "get_effect", "[1]"):
		return

	var all: Array = CardLib.effect_catalog()
	# 条数不写死：卡池扩容会往 effects.json 里加特效，写死 15 会每周红一次。
	_check(all.size() >= 15, "[1] effects.json 能读出 %d 条特效（>= 15）" % all.size())

	var bad := 0
	for e in all:
		if typeof(e) != TYPE_DICTIONARY:
			bad += 1
			continue
		if str(e.get("id", "")) == "" or str(e.get("name", "")) == "":
			bad += 1
		elif not CardLib.EFFECT_TRIGGERS.has(str(e.get("trigger", ""))):
			bad += 1
		elif not CardLib.EFFECT_SCOPES.has(str(e.get("scope", ""))):
			bad += 1
		elif not CardLib.EFFECT_KINDS.has(str(e.get("kind", ""))):
			bad += 1
	_check_eq(bad, 0, "[1] 全部 %d 条 id/name/trigger/scope/kind 合法" % all.size())

	var fp: Dictionary = engine.get_effect("front_pressure")
	_check_eq(str(fp.get("kind", "")), "deny_draw", "[1] get_effect 能按 id 取到定义（front_pressure → deny_draw）")

	_check(bool(engine.has_effect("hq_barrage")) and not bool(engine.has_effect("no_such_effect")),
		"[1] has_effect：存在返回 true、不存在返回 false")

	var front_unit := _unit("invader", "front_pressure")           # 触发式（非主动）
	var hq := _hq_unit("hq_barrage")                              # 主动技能
	var passives: Array = engine.passives_of(front_unit)
	var actives: Array = engine.actives_of(hq)
	_check_eq(passives.size(), 1, "[1] passives_of 只收 trigger != active 的特效（1 条）")
	_check_eq(actives.size(), 1, "[1] actives_of 只收 trigger == active 的特效（1 条）")


# ---------------------------------------------------------------- [2] stat_bonus

func _test_stat_bonus() -> void:
	print("[2] stat_bonus：相邻 / 全体 / 前线条件 / 叠加")
	if not _need(engine, "stat_bonus", "[2]"):
		return

	# 第 361 非洲兵团式的「相邻友军 +2」：工程营
	var bd := _new_board()
	var eng := _unit("eng", "engineer_battalion")
	var near := _unit("near")
	var far := _unit("far")
	var foe := Unit.from_dict({ "id": "foe", "name": "foe", "hp": 10, "attack": 1, "owner": "enemy" })
	bd.place(eng, "player_support", 1)
	bd.place(near, "player_support", 2)
	bd.place(far, "player_support", 4)
	bd.place(foe, "enemy_support", 2)

	_check_eq(engine.stat_bonus(bd, near, "attack"), 2, "[2] 相邻友军吃 +2（工程营在 1 号格、目标在 2 号格）")
	_check_eq(engine.stat_bonus(bd, far, "attack"), 0, "[2] 不相邻（同线隔 2 格）不加")
	_check_eq(engine.stat_bonus(bd, foe, "attack"), 0, "[2] 只有友军吃，敌军不吃")

	# M8 灰狗式的「前线时全体友军 +1」
	var bd2 := _new_board()
	var grey := _unit("grey", "greyhound")
	var mate := _unit("mate")
	bd2.place(grey, "front", 0)
	bd2.place(mate, "front", 1)
	_check_eq(engine.stat_bonus(bd2, mate, "attack"), 1, "[2] 灰狗在前线 → 前线友军 +1")

	var bd3 := _new_board()
	var grey2 := _unit("grey2", "greyhound")
	var mate2 := _unit("mate2")
	bd3.place(grey2, "player_support", 1)
	bd3.place(mate2, "player_support", 2)
	_check_eq(engine.stat_bonus(bd3, mate2, "attack"), 0, "[2] 灰狗不在前线 → condition=self_in_front 不满足，不加")

	# 叠加：工程营相邻 + 灰狗在前线 = 2 + 1
	var bd4 := _new_board()
	bd4.place(_unit("grey4", "greyhound"), "front", 0)
	bd4.place(_unit("mate4"), "front", 1)
	bd4.place(_unit("eng4", "engineer_battalion"), "front", 2)
	var target4: Unit = bd4.unit_at("front", 1)
	_check_eq(engine.stat_bonus(bd4, target4, "attack"), 3, "[2] 两条特效叠加：灰狗 +1 与工程营 +2 = +3")


# ---------------------------------------------------------------- [3] reduce_damage

func _test_reduce_damage() -> void:
	print("[3] reduce_damage：单条 / 叠加 / 无 / 真进伤害结算")
	if not _need(engine, "damage_reduction", "[3]"):
		return

	_check_eq(engine.damage_reduction(_unit("armor1", "heavy_armor_1")), 1, "[3] Heavy Armor 1 → 减伤 1")
	_check_eq(engine.damage_reduction(_unit("trench", "entrench")), 2, "[3] 固守 → 减伤 2")
	_check_eq(engine.damage_reduction(_unit("plain")), 0, "[3] 没挂减伤特效 → 0")

	var both := Unit.from_dict({
		"id": "both", "name": "both", "hp": 30, "attack": 1,
		"abilities": ["heavy_armor_1", "entrench"],
	})
	_check_eq(engine.damage_reduction(both), 3, "[3] 两条减伤叠加 = 1 + 2 = 3")

	# 必须真的进 attack_unit 的结算，否则引擎算得再对也没用
	var b := _new_battle()
	var atk := Unit.from_dict({ "id": "atk", "name": "攻", "hp": 20, "attack": 3, "owner": "player" })
	var tgt := Unit.from_dict({
		"id": "tgt", "name": "靶", "hp": 10, "attack": 1, "owner": "enemy",
		"abilities": ["entrench"],
	})
	assert(b.board.place(atk, "front", 1), "攻击者必须放置成功")
	assert(b.board.place(tgt, "enemy_support", 1), "靶子必须放置成功")
	b.attack_unit(atk, tgt)
	_check_eq(tgt.hp, 9, "[3] 3 点攻击打带固守（减伤 2）的目标 → 掉 1 血（10 → 9）")


# ---------------------------------------------------------------- [4] on_enter_front

func _test_on_enter_front() -> void:
	print("[4] on_enter_front：进前线才触发 / 敌方断抽 / 敌方总部掉血 / 可重复触发")
	if not _need(engine, "passives_of", "[4]"):
		return

	# 豹式坦克 A 型：移动进前线 → 对手下回合不抽牌
	var b := _new_battle()
	var tank := _unit("panther", "front_pressure")
	assert(b.board.place(tank, "player_support", 1), "坦克必须先在支援线")
	var deck_before: int = b.enemy_deck.size()
	var hand_before: int = b.enemy_hand.size()
	assert(b.move_unit(tank, "front", 0), "移动进前线必须成功")

	_check(_blocked_of(b, "enemy") >= 1,
		"[4] 进前线后敌方被标记断抽（draw_blocked.enemy ≥ 1，实际 %d）" % _blocked_of(b, "enemy"))

	b.call("_draw_into", "enemy", 1)
	_check(b.enemy_hand.size() == hand_before and b.enemy_deck.size() == deck_before,
		"[4] 断抽生效：敌方手牌与牌库都不变（整次抽牌跳过，不是少抽）")

	# 从手牌部署到支援线**不算**进前线（部署 ≠ 移动）
	var b2 := _new_battle()
	var card := Card.from_dict({
		"id": "panther_card", "name": "豹式", "type": "unit", "cost": 1,
		"defense": 10, "attack": 2, "abilities": ["front_pressure"],
	})
	var blocked_before: int = _blocked_of(b2, "enemy")
	b2.play_card(card, b2.player)
	var blocked_after: int = _blocked_of(b2, "enemy")
	_check_eq(blocked_after, blocked_before, "[4] 部署到支援线不触发 on_enter_front（只有移动进前线才算）")

	# 第 361 非洲兵团：移动进前线 → 敌方总部吃 3 点
	var b3 := _new_battle()
	var afr := _unit("afrika", "afrika_korps")
	assert(b3.board.place(afr, "player_support", 1), "非洲兵团必须先在支援线")
	var ehq_before: int = b3.board.ENEMY_HQ.hp
	assert(b3.move_unit(afr, "front", 0), "移动进前线必须成功")
	_check_eq(b3.board.ENEMY_HQ.hp, ehq_before - 3, "[4] 非洲兵团进前线 → 敌方总部扣 3")

	# 撤出再进 → 再触发一次（数据里 front_pressure 的 desc 明确写了可重复）
	var b4 := _new_battle()
	var t4 := _unit("panther4", "front_pressure")
	assert(b4.board.place(t4, "player_support", 1), "先摆支援线")
	assert(b4.move_unit(t4, "front", 0), "第一次进前线")
	var first: int = _blocked_of(b4, "enemy")
	assert(b4.board.move("front", 0, "player_support", 1), "手动退回支援线（move_unit 只允许前进）")
	assert(b4.move_unit(t4, "front", 0), "第二次进前线")
	_check_eq(_blocked_of(b4, "enemy"), first + 1, "[4] 撤出后再进前线会再次触发（断抽计数 +1）")


# ---------------------------------------------------------------- [5] turn_start

func _test_turn_start() -> void:
	print("[5] turn_start：回血 / 钳上限 / 加攻 / 总部也触发")
	if not _need(engine, "passives_of", "[5]"):
		return

	var b := _new_battle()
	var medic := _unit("medic", "field_repair", 30)
	medic.hp = 10
	assert(b.board.place(medic, "player_support", 1), "医疗兵必须放置成功")
	b.call("_begin_turn")
	_check_eq(medic.hp, 30, "[5] 回合开始回满（field_repair 99 → 钳到 max_hp 30）")

	var b2 := _new_battle()
	var medic2 := _unit("medic2", "field_repair", 30)
	medic2.hp = 25
	assert(b2.board.place(medic2, "player_support", 1), "医疗兵必须放置成功")
	b2.call("_begin_turn")
	_check_eq(medic2.hp, 30, "[5] 治疗不超上限（25 + 99 → 仍然是 30）")

	var b3 := _new_battle()
	var mob := _unit("mob", "mobilize")
	assert(b3.board.place(mob, "player_support", 1), "动员兵必须放置成功")
	var atk_before: int = mob.attack
	b3.call("_begin_turn")
	_check_eq(mob.attack, atk_before + 1, "[5] 回合开始攻 +1（mobilize）")

	# 总部也吃 turn_start：_begin_turn 那个循环里的 `|| u.is_hq: continue` 必须去掉 HQ 这一段
	var b4 := _new_battle()
	_install_hq(b4, _hq_unit("hq_fortify", 20))
	b4.board.PLAYER_HQ.hp = 15
	b4.call("_begin_turn")
	_check_eq(b4.board.PLAYER_HQ.hp, 16, "[5] 总部也触发 turn_start（hq_fortify 回 1，15 → 16）")


# ---------------------------------------------------------------- [6] once 语义

func _test_once_semantics() -> void:
	print("[6] once：一生一次 / 单位独立 / active 的 once_per_turn")
	if not _need(engine, "can_fire_once", "[6]"):
		return
	if not _need(engine, "mark_fired_once", "[6]"):
		return

	var shock := _unit("shock", "shock_first")
	var eff: Dictionary = engine.get_effect("shock_first")
	_check(bool(engine.can_fire_once(shock, eff)), "[6] 冲击（once=true）首次可触发")
	engine.mark_fired_once(shock, eff)
	_check(not bool(engine.can_fire_once(shock, eff)), "[6] 标记后不再可触发")

	var other := _unit("shock2", "shock_first")
	_check(bool(engine.can_fire_once(other, eff)), "[6] once 是「每个单位一次」，另一个单位仍可触发")

	# 总部主动技能：同一回合第二次必须被拒
	var b := _new_battle()
	if not _need_battle(b, "use_hq_active", "[6]"):
		return
	_install_hq(b, _hq_unit("hq_barrage", 20))
	var foe := Unit.from_dict({ "id": "foe", "name": "敌兵", "hp": 12, "attack": 1, "owner": "enemy" })
	assert(b.board.place(foe, "enemy_support", 1), "敌兵必须放置成功")
	var first_use: bool = bool(b.call("use_hq_active", "player", "hq_barrage", foe))
	var second_use: bool = bool(b.call("use_hq_active", "player", "hq_barrage", foe))
	_check(first_use and not second_use, "[6] once_per_turn：同回合第一次成功、第二次被拒")


# ---------------------------------------------------------------- [7] 总部主动技能

func _test_hq_actives() -> void:
	print("[7] 总部主动技能：炮击 / 征召 / 能量与目标校验 / 跨回合重置")
	if not _need_battle(Battle.new(), "use_hq_active", "[7]"):
		return

	# 炮击：花 2 能量、目标敌军吃 4
	var b := _new_battle()
	_install_hq(b, _hq_unit("hq_barrage", 20))
	var foe := Unit.from_dict({ "id": "foe", "name": "敌兵", "hp": 12, "attack": 1, "owner": "enemy" })
	assert(b.board.place(foe, "enemy_support", 1), "敌兵必须放置成功")
	b.energy = 5
	var ok: bool = bool(b.call("use_hq_active", "player", "hq_barrage", foe))
	_check(ok and b.energy == 3 and foe.hp == 8, "[7] 炮击：成功 + 扣 2 能量（5 → 3）+ 目标 12 → 8")

	# 能量不足：拒绝，且能量不能变成负数
	var b2 := _new_battle()
	_install_hq(b2, _hq_unit("hq_barrage", 20))
	var foe2 := Unit.from_dict({ "id": "foe2", "name": "敌兵", "hp": 12, "attack": 1, "owner": "enemy" })
	assert(b2.board.place(foe2, "enemy_support", 1), "敌兵必须放置成功")
	b2.energy = 1
	var refused: bool = bool(b2.call("use_hq_active", "player", "hq_barrage", foe2))
	_check(not refused and b2.energy == 1, "[7] 能量不足 → 不发动、能量不变（1 → 1）")

	# 目标为 null：拒绝
	var b3 := _new_battle()
	_install_hq(b3, _hq_unit("hq_barrage", 20))
	b3.energy = 5
	_check(not bool(b3.call("use_hq_active", "player", "hq_barrage", null)), "[7] 目标为 null → 拒绝发动")

	# 征召：花 3、手牌 +1 且那张是 footman
	var b4 := _new_battle()
	_install_hq(b4, _hq_unit("hq_conscription", 20))
	b4.energy = 5
	var hand_before: int = b4.hand.size()
	var drafted: bool = bool(b4.call("use_hq_active", "player", "hq_conscription", null))
	var top_ok := false
	if b4.hand.size() == hand_before + 1:
		top_ok = str(b4.hand[b4.hand.size() - 1].id) == "footman"
	_check(drafted and b4.energy == 2 and top_ok, "[7] 征召：成功 + 扣 3 能量 + 手牌多一张 footman")

	# 跨回合重置：下一回合又能发动一次
	if b4.has_method("_enemy_turn") and b4.has_method("_begin_turn"):
		b4.call("_begin_turn")
		b4.energy = 5
		_check(bool(b4.call("use_hq_active", "player", "hq_conscription", null)), "[7] 新回合重置：同一主动技能可以再次发动")

	# 总部没挂该技能：拒绝（hq_default 只有 20 防，没有任何 abilities）
	var b5 := _new_battle()
	_install_hq(b5, _hq_unit("", 20))
	b5.energy = 5
	_check(not bool(b5.call("use_hq_active", "player", "hq_barrage", foe2)), "[7] 总部没挂这个技能 → 拒绝发动")


# ---------------------------------------------------------------- [8] 不破坏既有

func _test_no_regression() -> void:
	print("[8] 不破坏既有：stat_of 基线 / 既有 buff / compute_damage 不减伤 / abilities 落到单位")
	if not _need(engine, "stat_bonus", "[8]"):
		return

	var b := _new_battle()
	var plain := Unit.from_dict({ "id": "plain", "name": "普通兵", "hp": 10, "attack": 3, "owner": "player" })
	assert(b.board.place(plain, "player_support", 1), "普通兵必须放置成功")
	_check(b.stat_of(plain, "attack") == 3 and b.stat_of(plain, "defense") == 0,
		"[8] 没有特效时 stat_of 仍是基础值（attack 3 / defense 0）")

	# 既有 buff 通道一个字没动：注入 attack_up 仍然 +2
	b.status_table.statuses["attack_up"] = {
		"name": "攻击强化",
		"effects": [ { "kind": "stat_mod", "stat": "attack", "value": 2.0, "timing": "passive" } ],
	}
	plain.add_buff(Buff.make("attack_up", 2))
	_check_eq(b.stat_of(plain, "attack"), 5, "[8] 既有 buff 通道仍然生效（3 + 2 = 5）")

	# 减伤只该在 attack_unit 里生效；compute_damage 是纯公式，不能减
	var armored := Unit.from_dict({
		"id": "armored", "name": "装甲", "hp": 20, "attack": 1, "owner": "enemy",
		"abilities": ["entrench"],
	})
	assert(b.board.place(armored, "enemy_support", 2), "装甲必须放置成功")
	var dmg: Dictionary = b.compute_damage(5, Element.NONE, armored)
	_check_eq(int(dmg.get("damage", -1)), 5, "[8] compute_damage 不减伤（纯公式，Heavy Armor 只对战斗伤害生效）")

	# 部署路径：卡上的 abilities 必须落到场上那个 Unit
	var b2 := _new_battle()
	var card := Card.from_dict({
		"id": "armor_card", "name": "装甲卡", "type": "unit", "cost": 1,
		"defense": 10, "attack": 2, "abilities": ["heavy_armor_1"],
	})
	b2.play_card(card, b2.player)
	var deployed: Unit = null
	for u in b2.board.units_in("player_support"):
		if u.id == "armor_card":
			deployed = u
	var has_ab := deployed != null and _abilities_of(deployed).has("heavy_armor_1")
	_check(has_ab, "[8] 部署后卡上的 abilities 落到 Unit.abilities（_deploy_unit → from_dict 不丢字段）")
