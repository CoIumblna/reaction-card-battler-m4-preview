extends "res://tests/lib/test_base.gd"
## 第三十六轮：多重指向修复（指令多目标 + 混 scope 的 also 子效果）。
##
## 用户原话：「你的多重指向依然有问题」——两处根因：
##   1. `_apply_effect_on_targets` 的 also 子效果沿用了主效果的 extra["target"]，
##      scope 一换（敌 → 友）阵营对不上，整条子效果被静默吞掉（ao037 的治疗、o022 的加攻）。
##   2. 指令卡的「要选几个目标」从来没有按卡的 effect 树算过：order_target_count 恒 1，
##      且合法集只看 card.target（单目标），另一个 scope 只能走随机自动目标。
##
## A 段（core，纯 Battle）：
##   A1 目标槽：ao037 → [enemy_unit, friendly_unit]；o022 → [friendly_unit, enemy_unit]；
##      ao011 → [friendly_unit, enemy_unit]；ao012 / ao165 同 scope 多段 → 只 1 个槽；无目标卡 → 0。
##   A2 旧单目标入口（AI / PlayerAgent / 老测试）打 ao037：敌方伤害 + 友军治疗都生效（bug1）。
##   A3 旧单目标入口打 o022（target=null）：抽 2 + 友军 +1 攻 + 敌军 1 伤全发生（bug1 + 兼容）。
##   A4 多目标 ao037：[敌方, 友军B] → 只治玩家点的友军 B（自动目标本来会选伤更重的友军 A）。
##   A5 多目标 o022：[友军B, 敌方B] → 友军 B 攻 +1、敌方 B 掉 1 血、抽 2（都不是自动会选的人）。
##   A6 同 scope 两段（ao165 4 + 1）共用同一个目标：多目标入口与旧入口都打 5 点。
##   A7 非法 targets（顺序错 / 阵营不对 / 缺主目标）整张拒收且无副作用；少给一个槽 → 缺的走自动目标。
## B 段（UI 真链路，battle.tscn）：
##   B1 ao037：按住拖到敌方松手 → 等待态（提示 2/2）→ 悬停 + 点击友军 B → 出牌，双方各中。
##   B2 o022：主效果是抽牌（旧版连箭头都不出）→ 拖到友军 B 松手 → 提示 2/2 → 点敌方 B → 出牌。
##   B3 ao165（同 scope 1 槽）：拖到敌方松手即出牌，不进多目标等待态，4 + 1 全中。
##   B4 中途取消：点空白 / 重新拖牌都清空等待态，不出牌、不扣费、不伤血。
##
## 运行：godot --headless --path . --script res://tests/order_multi_target_test.gd

const EXPECTED_CHECKS := 94

var _scene: Control = null
var _battle = null


func _initialize() -> void:
	_test_core_slots()
	_test_core_legacy_single_target()
	_test_core_multi_targets()
	await _test_ui_real_chain()
	_finish()


# ================================================================ 工具

func _card(id: String) -> Card:
	for c in DataLoader.load_cards():
		if str(c.id) == id:
			return c
	return null


func _new_core() -> Battle:
	var table := ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")
	var b := Battle.new()
	var player := Unit.from_dict({"id": "player", "name": "旅行者", "hp": 60})
	var en := Unit.from_dict({"id": "enemy", "name": "假人", "hp": 9999})
	var enemies: Array[Unit] = [en]
	b.setup(player, enemies, DataLoader.load_cards(), table, 1234)
	b.start_battle()
	return b


## 摆一个无词条、0 防的靶子（伤害不被其它系统打折，断言才锁得住数字）。
func _put(b: Battle, uid: String, owner: String, hp: int, max_hp: int = 0, atk: int = 1, slot: int = 1) -> Unit:
	var u := Unit.from_dict({"id": uid, "name": uid, "hp": hp, "attack": atk,
		"owner": owner, "unit_class": "infantry", "element": "none", "defense": 0})
	if max_hp > 0:
		u.max_hp = max_hp
	var line := "player_support" if owner == "player" else "enemy_support"
	var placed: bool = b.board.place(u, line, slot)
	if not placed:
		printerr("  [FAIL] [fixture] 摆靶失败：%s @ %s/%d" % [uid, line, slot])
	return u


func _scopes(b: Battle, card: Card) -> Array:
	var out: Array = []
	for sl in b.order_target_slots(card):
		out.append(str((sl as Dictionary).get("scope", "")))
	return out


# ================================================================ A1 目标槽

func _test_core_slots() -> void:
	var b := _new_core()
	var c37 := _card("ao037")
	var c22 := _card("o022")
	var c11 := _card("ao011")
	var c12 := _card("ao012")
	var c165 := _card("ao165")
	var c0 := _card("o002")
	_check(c37 != null and c22 != null and c11 != null and c12 != null and c165 != null and c0 != null,
		"[A1] 数据里找得到 ao037 / o022 / ao011 / ao012 / ao165 / o002")
	if c37 == null or c22 == null or c11 == null or c12 == null or c165 == null or c0 == null:
		return
	_check(_scopes(b, c37) == ["enemy_unit", "friendly_unit"],
		"[A1] ao037 目标槽 = [enemy_unit, friendly_unit]（主效果敌方伤害在前）实际 %s" % str(_scopes(b, c37)))
	_check(_scopes(b, c22) == ["friendly_unit", "enemy_unit"],
		"[A1] o022 目标槽 = [friendly_unit, enemy_unit]（主效果 self 抽牌不进槽，also 先友后敌）实际 %s" % str(_scopes(b, c22)))
	_check(_scopes(b, c11) == ["friendly_unit", "enemy_unit"],
		"[A1] ao011 目标槽 = [friendly_unit, enemy_unit] 实际 %s" % str(_scopes(b, c11)))
	_check(_scopes(b, c12) == ["enemy_unit"],
		"[A1] ao012（主效果敌方伤害 + also 敌方附着）同 scope 共 1 个槽 实际 %s" % str(_scopes(b, c12)))
	_check(_scopes(b, c165) == ["enemy_unit"],
		"[A1] ao165（同 scope 两段伤害 4 + 1）只 1 个槽 实际 %s" % str(_scopes(b, c165)))
	_check(_scopes(b, c0) == [], "[A1] 无目标指令 o002 没有槽（走旧的无目标路径）")
	var names_ok := true
	for sl in b.order_target_slots(c37) + b.order_target_slots(c22):
		if str((sl as Dictionary).get("name", "")) == "":
			names_ok = false
	_check(names_ok, "[A1] 每个槽都有非空的特效名（also 没写 name 时回落到主效果名 / 卡名）")


# ================================================================ A2 / A3 旧单目标入口（兼容 + bug1）

func _test_core_legacy_single_target() -> void:
	# A2: ao037 旧入口 play_card(c, 敌方) —— 主效果 enemy_unit 的 target 是写死在 extra 里的，
	# 旧代码里 also 的 friendly_unit 继承了这个敌方 target → 治疗被吞（友军 10→10）。
	var b := _new_core()
	var foe := _put(b, "a2_foe", "enemy", 20)
	var ally := _put(b, "a2_ally", "player", 10, 20)
	b.energy = 10
	var c := _card("ao037")
	b.hand.append(c)
	var pay: int = b.cost_of_order(c, "player")
	var ok: bool = b.play_card(c, foe)
	_check(ok, "[A2] 旧单目标入口 play_card(ao037, 敌方) 仍然能打出去")
	_check(foe.hp == 17, "[A2] 主效果：敌方掉 3 血（期望 17，实际 %d）" % foe.hp)
	_check(ally.hp == 13, "[A2] also 友军治疗不再被吞：友军 10 → 13（实际 %d）" % ally.hp)
	_check(not b.hand.has(c) and b.energy == 10 - pay,
		"[A2] 正常扣费/进弃牌堆（energy 10 → %d，pay=%d）" % [b.energy, pay])

	# A3: o022 旧入口 target=null（PlayerAgent / AI 路径）—— 主效果 self 抽 2；also 友军加攻、敌军伤害
	# 都应由自动目标补上并结算（修复前 also 被吞 / 或只结算一部分）。
	var b2 := _new_core()
	var hurt := _put(b2, "a3_hurt", "player", 10, 20, 1)      # 伤最重 → 自动友军目标
	var fine := _put(b2, "a3_fine", "player", 20, 20, 1, 2)
	var weak := _put(b2, "a3_weak", "enemy", 8, 0, 1)        # 血最少 → 自动敌方目标
	var tank := _put(b2, "a3_tank", "enemy", 25, 0, 1, 2)
	b2.energy = 15
	var c2 := _card("o022")
	b2.hand.append(c2)
	var deck0: int = b2.deck.size()
	var pay2: int = b2.cost_of_order(c2, "player")
	var ok2: bool = b2.play_card(c2, null)
	_check(ok2, "[A3] 旧入口 play_card(o022, null) 仍可无目标打出（主效果 self）")
	_check(b2.deck.size() == deck0 - 2, "[A3] 主效果抽 2：牌库 %d → %d" % [deck0, b2.deck.size()])
	_check(hurt.attack == 2 and fine.attack == 1,
		"[A3] also 友军攻击 +1 生效且落在自动目标（hurt %d / fine %d）" % [hurt.attack, fine.attack])
	_check(weak.hp == 7 and tank.hp == 25,
		"[A3] also 敌方 1 点伤害生效且落在自动目标（weak %d / tank %d）" % [weak.hp, tank.hp])
	_check(b2.energy == 15 - pay2 and not b2.hand.has(c2), "[A3] 正常扣费并离开手牌")


# ================================================================ A4 ~ A7 多目标入口

func _test_core_multi_targets() -> void:
	# A4: ao037 多目标 —— 玩家选 [敌方 foe_b, 友军 ally_b]。
	# 自动友军目标会选伤最重的 ally_a（10/20），自动敌方目标会选血最少的 foe_a（15）。
	# 故意让玩家的选择和「自动会选的」不一样，才能证明用的是玩家选的槽目标。
	var b := _new_core()
	var ally_a := _put(b, "a4_ally_a", "player", 10, 20, 1, 1)
	var ally_b := _put(b, "a4_ally_b", "player", 15, 20, 1, 2)
	var foe_a := _put(b, "a4_foe_a", "enemy", 15, 0, 1, 1)
	var foe_b := _put(b, "a4_foe_b", "enemy", 20, 0, 1, 2)
	b.energy = 10
	var c := _card("ao037")
	b.hand.append(c)
	var pay: int = b.cost_of_order(c, "player")
	var ok: bool = b.play_card(c, foe_b, -1, [foe_b, ally_b])
	_check(ok, "[A4] 多目标入口 play_card(ao037, foe_b, -1, [foe_b, ally_b]) 成功")
	_check(foe_b.hp == 17 and foe_a.hp == 15,
		"[A4] 敌方槽打的是玩家选的 foe_b：foe_b %d（期望 17）/ 自动会选的 foe_a %d（期望 15）" % [foe_b.hp, foe_a.hp])
	_check(ally_b.hp == 18 and ally_a.hp == 10,
		"[A4] 友军槽治的是玩家选的 ally_b：ally_b %d（期望 18）/ 自动会选的 ally_a %d（期望 10）" % [ally_b.hp, ally_a.hp])
	_check(b.energy == 10 - pay and not b.hand.has(c), "[A4] 扣一次费、进弃牌堆")
	# 同 scope 的第三段（enemy_unit attach 1）继续用同一个敌方目标：foe_b 身上有附着，foe_a 没有。
	_check((foe_b.auras as Array).size() > 0 and (foe_a.auras as Array).size() == 0,
		"[A4] 同 scope 的 also（敌方附着）也打在 foe_b 上，不落在 foe_a")

	# A5: o022 多目标 —— 主效果 self 抽 2 + also 友军攻击 +1 + also 敌方 1 点伤害。
	# 自动友军 = a5_hurt（伤最重），自动敌方 = a5_low（血最少）；玩家偏选另外两个人。
	var b2 := _new_core()
	var hurt := _put(b2, "a5_hurt", "player", 10, 20, 1, 1)
	var pick := _put(b2, "a5_pick", "player", 20, 20, 1, 2)
	var low := _put(b2, "a5_low", "enemy", 8, 0, 1, 1)
	var high := _put(b2, "a5_high", "enemy", 25, 0, 1, 2)
	b2.energy = 15
	var c2 := _card("o022")
	b2.hand.append(c2)
	var deck0: int = b2.deck.size()
	var pay2: int = b2.cost_of_order(c2, "player")
	# target 传 null，只给 targets：core 应自己从 targets 取槽 1 作为旧语义的主目标。
	var ok2: bool = b2.play_card(c2, null, -1, [pick, high])
	_check(ok2, "[A5] 多目标入口 play_card(o022, null, -1, [pick, high]) 成功")
	_check(pick.attack == 2 and hurt.attack == 1,
		"[A5] 友军攻击 +1 落在玩家选的 pick（pick %d 期望 2 / 自动会选的 hurt %d 期望 1）" % [pick.attack, hurt.attack])
	_check(high.hp == 24 and low.hp == 8,
		"[A5] 敌方 1 点伤害落在玩家选的 high（high %d 期望 24 / 自动会选的 low %d 期望 8）" % [high.hp, low.hp])
	_check(b2.deck.size() == deck0 - 2, "[A5] 主效果抽 2 照常结算（牌库 %d → %d）" % [deck0, b2.deck.size()])
	_check(b2.energy == 15 - pay2 and not b2.hand.has(c2), "[A5] 扣一次费、进弃牌堆")

	# A6: ao165 同 scope 两段（4 + 1）打同一个目标；多目标入口与旧单目标入口结果一致。
	var b3 := _new_core()
	var foe := _put(b3, "a6_foe", "enemy", 30)
	var other := _put(b3, "a6_other", "enemy", 30, 0, 1, 2)
	b3.energy = 20
	var c3 := _card("ao165")
	b3.hand.append(c3)
	var ok3: bool = b3.play_card(c3, foe, -1, [foe])
	_check(ok3 and foe.hp == 25 and other.hp == 30,
		"[A6] ao165 多目标入口 [foe]：两段都打 foe（%d，期望 25），另一个敌人不受影响（%d，期望 30）" % [foe.hp, other.hp])
	var b4 := _new_core()
	var foe2 := _put(b4, "a6_foe2", "enemy", 30)
	b4.energy = 20
	var c4 := _card("ao165")
	b4.hand.append(c4)
	var ok4: bool = b4.play_card(c4, foe2)
	_check(ok4 and foe2.hp == 25,
		"[A6] ao165 旧单目标入口同样两段全中（%d，期望 25）" % foe2.hp)

	# A7: 非法 targets 拒收 + 少给槽走自动目标
	var b5 := _new_core()
	var ally := _put(b5, "a7_ally", "player", 10, 20)
	var enemy := _put(b5, "a7_enemy", "enemy", 20)
	b5.energy = 10
	var c5 := _card("ao037")
	b5.hand.append(c5)
	var e0: int = b5.energy
	_check(not b5.play_card(c5, enemy, -1, [ally, enemy]),
		"[A7] 槽顺序给错（槽 0 要敌方，却把友军放第 0 位）→ 拒收")
	_check(b5.hand.has(c5) and b5.energy == e0 and ally.hp == 10 and enemy.hp == 20,
		"[A7] 拒收无副作用：卡还在手、能量 / 双方血量都不变")
	_check(not b5.play_card(c5, ally, -1, [enemy, ally]),
		"[A7] 主目标阵营错（ao037 主效果 enemy_unit，却拿友军当 target）→ 拒收")
	_check(b5.hand.has(c5) and b5.energy == e0 and enemy.hp == 20,
		"[A7] 阵营错也无副作用")
	_check(not b5.play_card(c5, null),
		"[A7] 需要目标的指令卡（主效果敌方）target=null 且没给 targets → 拒收（旧行为）")
	# 少给一个槽：只给 [enemy] → 敌方槽按玩家选的打；友军槽没给 → 走自动目标（伤最重的 ally）
	var c6 := _card("ao037")
	b5.hand.append(c6)
	var ok6: bool = b5.play_card(c6, enemy, -1, [enemy])
	_check(ok6 and enemy.hp == 17 and ally.hp == 13,
		"[A7] 少给友军槽 → 缺的槽走自动目标补上：enemy %d（期望 17）/ ally %d（期望 13）" % [enemy.hp, ally.hp])


# ================================================================ B 段：UI 真链路

func _test_ui_real_chain() -> void:
	GameState.story_chapter = ""
	GameState.tutorial_deck = ""
	GameState.selected_deck = "res://data/decks/deck_01.json"
	GameState.selected_level = 0
	GameState.seed_value = 20261227
	GameState.seed_locked = true
	GameState.deck_locked = true
	_scene = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_scene)
	await process_frame
	await process_frame
	_battle = _scene.get("battle")
	if _battle == null:
		_check(false, "[B0] battle.tscn 就绪")
		return
	if bool(_battle.call("is_opening")):
		_scene.call("_confirm_mulligan")
	await process_frame
	_battle.set("energy", 99)
	_battle.set("max_energy", 99)

	# 靶子：两个友军（A 伤更重 → 自动目标会选它；B 是玩家要选的），两个敌人（低血 / 高血）。
	var ally_a := _put(_battle, "b_ally_a", "player", 10, 20, 1, 1)
	var ally_b := _put(_battle, "b_ally_b", "player", 15, 20, 1, 2)
	var foe_low := _put(_battle, "b_foe_low", "enemy", 8, 0, 1, 1)
	var foe_high := _put(_battle, "b_foe_high", "enemy", 25, 0, 1, 2)
	_scene.call("_refresh")
	await process_frame
	var dl = _scene.get("_drag_layer")
	var pc = _scene.get("play_ctl")
	_check(ally_a != null and ally_b != null and foe_low != null and foe_high != null and dl != null and pc != null,
		"[B0] 场景 / 靶子 / 箭头层 / controller 就绪")
	if ally_a == null or ally_b == null or foe_low == null or foe_high == null or dl == null or pc == null:
		return

	# ---------------- B1: ao037 ----------------
	var c37 := _card("ao037")
	if c37 == null:
		_check(false, "[B1] 找到 ao037")
		return
	(_battle.get("hand") as Array).append(c37)
	_scene.call("_refresh")
	await process_frame
	_check(int(_scene.call("_order_target_n", c37)) == 2, "[B1] 不用外部设置：order_target_n(ao037) 自动 = 2")
	_check(bool(_scene.call("_card_is_targeted", c37)), "[B1] ao037 被认成指向型指令（card.target=self 不再误事）")
	var slots37: Array = _battle.call("order_target_slots", c37)
	_check(slots37.size() == 2
		and str((slots37[0] as Dictionary).get("scope", "")) == "enemy_unit"
		and str((slots37[1] as Dictionary).get("scope", "")) == "friendly_unit",
		"[B1] UI 与 core 同一份槽：[enemy_unit, friendly_unit]")
	var legal37_0: Array = _scene.call("_order_slot_legal_targets", c37, 0)
	var legal37_1: Array = _scene.call("_order_slot_legal_targets", c37, 1)
	_check(legal37_0.has(foe_low) and legal37_0.has(foe_high) and not legal37_0.has(ally_a) and not legal37_0.has(ally_b),
		"[B1] 槽 0 合法集 = 敌方侧（含两个敌方靶，不含友军）")
	_check(legal37_1.has(ally_a) and legal37_1.has(ally_b) and not legal37_1.has(foe_low) and not legal37_1.has(foe_high),
		"[B1] 槽 1 合法集 = 友军侧（含两个友军靶，不含敌方）")

	var idx37: int = (_battle.get("hand") as Array).size() - 1
	var ally_a_hp0: int = ally_a.hp
	var ally_b_hp0: int = ally_b.hp
	var foe_low_hp0: int = foe_low.hp
	var energy0: int = int(_battle.get("energy"))
	var pay37: int = int(_battle.call("cost_of_order", c37, "player"))
	_scene.call("_on_card_drag_started", idx37, Vector2(640.0, 620.0), MOUSE_BUTTON_LEFT)
	await process_frame
	_check(bool(_scene.call("_drag_valid", _unit_pos(foe_low))), "[B1] 拖动第 1 个槽：指向敌方靶 → 合法（红箭头）")
	_check(not bool(_scene.call("_drag_valid", _unit_pos(ally_a))), "[B1] 拖动第 1 个槽：指向友军靶 → 非法（灰箭头）")
	_check(not bool(_scene.call("_drag_valid", Vector2(640.0, 300.0))), "[B1] 拖动第 1 个槽：指向空白 → 非法")
	_scene.call("_on_drag_moved", _unit_pos(foe_low), MOUSE_BUTTON_LEFT)
	await process_frame
	_scene.call("_on_card_drag_released", idx37, _unit_pos(foe_low), MOUSE_BUTTON_LEFT)
	await process_frame
	_check(_scene.get("_multi_card") == c37, "[B1] 松手只选定第 1 个目标 → 进入指令多目标等待态")
	_check((_battle.get("hand") as Array).has(c37), "[B1] 还没出牌：卡仍在手牌")
	var want37: String = UiText.tf("multi_target_pick", [str(_scene.call("_order_effect_name", c37, 2)), 2, 2])
	_check(str(_scene.get("_target_hint")) == want37,
		"[B1] 提示切到第 2/2 个（%s）" % str(_scene.get("_target_hint")))
	_check(str(_scene.get("_hint").text) == want37, "[B1] 提示行同步到 2/2")
	_check(str(_scene.get("_hint").tooltip_text) == UiText.t("multi_target_hover_tip"),
		"[B1] 手势 tooltip = 悬停点击说明")
	_check(bool(dl.visible) and bool(dl.call("is_active")) and bool(dl.call("is_hover_mode")),
		"[B1] 第 2 个目标：箭头可见 + 悬停模式激活")
	var legal37_next: Array = _scene.call("_multi_legal_targets")
	_check(legal37_next.has(ally_b) and legal37_next.has(ally_a)
		and not legal37_next.has(foe_low) and not legal37_next.has(foe_high),
		"[B1] 第 2 轮高亮集 = 槽 1（友军侧），已选的敌方不在里面")
	_scene.call("_on_unit_clicked", ally_b)
	await process_frame
	_check(_scene.get("_multi_card") == null, "[B1] 点完第 2 个 → 多目标等待态清空")
	_check(not (_battle.get("hand") as Array).has(c37), "[B1] ao037 已打出（离开手牌）")
	_check(str(_scene.get("_target_hint")) == "", "[B1] 目标提示清空")
	_check(not bool(dl.call("is_active")) or not bool(dl.visible), "[B1] 箭头收起")
	_check(foe_low.hp == foe_low_hp0 - 3,
		"[B1] 敌方槽生效：玩家点的 foe_low 掉 3 血（%d → %d）" % [foe_low_hp0, foe_low.hp])
	_check(foe_high.hp == 25, "[B1] 另一个敌人没挨打（%d，期望 25）" % foe_high.hp)
	_check(ally_b.hp == ally_b_hp0 + 3,
		"[B1] 友军槽生效：玩家选的 ally_b 恢复 3 点（%d → %d）" % [ally_b_hp0, ally_b.hp])
	_check(ally_a.hp == ally_a_hp0,
		"[B1] 自动会选的 ally_a 没被治（%d，期望仍 %d）" % [ally_a.hp, ally_a_hp0])
	_check(int(_battle.get("energy")) == energy0 - pay37,
		"[B1] 只扣一次费用（%d → %d，cost=%d）" % [energy0, int(_battle.get("energy")), pay37])

	# ---------------- B2: o022 ----------------
	var c22 := _card("o022")
	if c22 == null:
		_check(false, "[B2] 找到 o022")
		return
	(_battle.get("hand") as Array).append(c22)
	_scene.call("_refresh")
	await process_frame
	_check(int(_scene.call("_order_target_n", c22)) == 2, "[B2] order_target_n(o022) 自动 = 2")
	_check(bool(_scene.call("_card_is_targeted", c22)),
		"[B2] 主效果是抽牌的 o022 也被认成指向型指令（旧版连箭头都不出、直接无目标打出去）")
	var slots22: Array = _battle.call("order_target_slots", c22)
	_check(slots22.size() == 2
		and str((slots22[0] as Dictionary).get("scope", "")) == "friendly_unit"
		and str((slots22[1] as Dictionary).get("scope", "")) == "enemy_unit",
		"[B2] UI 与 core 同一份槽：[friendly_unit, enemy_unit]")
	var idx22: int = (_battle.get("hand") as Array).size() - 1
	var atk_a0: int = ally_a.attack
	var atk_b0: int = ally_b.attack
	var foe_high_hp0: int = foe_high.hp
	var foe_low_hp0b: int = foe_low.hp
	var energy1: int = int(_battle.get("energy"))
	var pay22: int = int(_battle.call("cost_of_order", c22, "player"))
	var deck0: int = (_battle.get("deck") as Array).size()
	_scene.call("_on_card_drag_started", idx22, Vector2(640.0, 620.0), MOUSE_BUTTON_LEFT)
	await process_frame
	_check(bool(_scene.call("_drag_valid", _unit_pos(ally_b))), "[B2] 拖动第 1 个槽（友军）：指向 ally_b → 合法")
	_check(not bool(_scene.call("_drag_valid", _unit_pos(foe_high))), "[B2] 拖动第 1 个槽（友军）：指向敌方 → 非法")
	_scene.call("_on_drag_moved", _unit_pos(ally_b), MOUSE_BUTTON_LEFT)
	await process_frame
	_scene.call("_on_card_drag_released", idx22, _unit_pos(ally_b), MOUSE_BUTTON_LEFT)
	await process_frame
	_check(_scene.get("_multi_card") == c22, "[B2] 松手选定友军 ally_b → 进入第 2 个目标等待态")
	_check((_battle.get("hand") as Array).has(c22), "[B2] 还没出牌：卡仍在手牌")
	var want22: String = UiText.tf("multi_target_pick", [str(_scene.call("_order_effect_name", c22, 2)), 2, 2])
	_check(str(_scene.get("_target_hint")) == want22,
		"[B2] 提示 2/2（%s）" % str(_scene.get("_target_hint")))
	var legal22_next: Array = _scene.call("_multi_legal_targets")
	_check(legal22_next.has(foe_high) and legal22_next.has(foe_low)
		and not legal22_next.has(ally_b) and not legal22_next.has(ally_a),
		"[B2] 第 2 轮高亮集 = 槽 1（敌方侧），已选的友军不在里面")
	_scene.call("_on_unit_clicked", foe_high)
	await process_frame
	_check(_scene.get("_multi_card") == null and not (_battle.get("hand") as Array).has(c22),
		"[B2] 点完第 2 个 → 出牌（离开手牌、等待态清空）")
	_check(ally_b.attack == atk_b0 + 1,
		"[B2] 友军槽生效：玩家选的 ally_b 攻击 +1（%d → %d）" % [atk_b0, ally_b.attack])
	_check(ally_a.attack == atk_a0,
		"[B2] 自动会选的 ally_a 没被加攻（%d，期望仍 %d）" % [ally_a.attack, atk_a0])
	_check(foe_high.hp == foe_high_hp0 - 1,
		"[B2] 敌方槽生效：玩家选的 foe_high 掉 1 血（%d → %d）" % [foe_high_hp0, foe_high.hp])
	_check(foe_low.hp == foe_low_hp0b,
		"[B2] 自动会选的 foe_low 没挨打（%d，期望仍 %d）" % [foe_low.hp, foe_low_hp0b])
	_check((_battle.get("deck") as Array).size() == deck0 - 2,
		"[B2] 主效果抽 2 也生效（牌库 %d → %d）" % [deck0, (_battle.get("deck") as Array).size()])
	_check(int(_battle.get("energy")) == energy1 - pay22,
		"[B2] 只扣一次费用（%d → %d，cost=%d）" % [energy1, int(_battle.get("energy")), pay22])

	# ---------------- B3: ao165（同 scope 1 槽） ----------------
	var c165 := _card("ao165")
	if c165 == null:
		_check(false, "[B3] 找到 ao165")
		return
	(_battle.get("hand") as Array).append(c165)
	_scene.call("_refresh")
	await process_frame
	_check(int(_scene.call("_order_target_n", c165)) == 1,
		"[B3] 同 scope 两段只算 1 个槽：order_target_n(ao165) = 1（不是 2 个目标）")
	var idx165: int = (_battle.get("hand") as Array).size() - 1
	var hp0_165: int = foe_high.hp
	_scene.call("_on_card_drag_started", idx165, Vector2(640.0, 620.0), MOUSE_BUTTON_LEFT)
	await process_frame
	_check(bool(_scene.call("_drag_valid", _unit_pos(foe_high))), "[B3] 拖到敌方 foe_high → 合法")
	_scene.call("_on_drag_moved", _unit_pos(foe_high), MOUSE_BUTTON_LEFT)
	await process_frame
	_scene.call("_on_card_drag_released", idx165, _unit_pos(foe_high), MOUSE_BUTTON_LEFT)
	await process_frame
	_check(_scene.get("_multi_card") == null and not (_battle.get("hand") as Array).has(c165),
		"[B3] 1 个槽：松手即出牌（不进多目标等待态）")
	_check(foe_high.hp == hp0_165 - 5,
		"[B3] 两段伤害（4 + 1）都打在同一目标（%d → %d）" % [hp0_165, foe_high.hp])
	_check(str(_scene.get("_target_hint")) == "", "[B3] 没有残留的目标提示")

	# ---------------- B4: 中途取消 ----------------
	var c37b := _card("ao037")
	if c37b == null:
		_check(false, "[B4] 找到第二张 ao037")
		return
	(_battle.get("hand") as Array).append(c37b)
	_scene.call("_refresh")
	await process_frame
	var idx_cancel: int = (_battle.get("hand") as Array).size() - 1
	var energy2: int = int(_battle.get("energy"))
	var foe_hp2: int = foe_low.hp
	var ally_hp2: int = ally_b.hp
	_scene.call("_on_card_drag_started", idx_cancel, Vector2(640.0, 620.0), MOUSE_BUTTON_LEFT)
	await process_frame
	_scene.call("_on_drag_moved", _unit_pos(foe_low), MOUSE_BUTTON_LEFT)
	await process_frame
	_scene.call("_on_card_drag_released", idx_cancel, _unit_pos(foe_low), MOUSE_BUTTON_LEFT)
	await process_frame
	_check(_scene.get("_multi_card") == c37b, "[B4] 再次进入多目标等待态（取消前提条件）")
	_scene.call("_on_blank_clicked")
	await process_frame
	_check(_scene.get("_multi_card") == null, "[B4] 点空白 → 多目标等待态清空")
	_check(str(pc.call("state")) == "idle" and (pc.call("targets_collected") as Array).is_empty(),
		"[B4] controller 也回到 idle、已收目标清空")
	_check((_battle.get("hand") as Array).has(c37b), "[B4] 卡还在手里（没出牌）")
	_check(int(_battle.get("energy")) == energy2 and foe_low.hp == foe_hp2 and ally_b.hp == ally_hp2,
		"[B4] 能量 / 双方血量都没变（无副作用）")
	_check(str(_scene.get("_target_hint")) == "", "[B4] 目标提示清空")
	_check(not bool(dl.call("is_active")) or not bool(dl.visible), "[B4] 箭头收起")

	# 再进等待态 → 「拖别的牌 = 放弃这次指定」
	_scene.call("_on_card_drag_started", idx_cancel, Vector2(640.0, 620.0), MOUSE_BUTTON_LEFT)
	await process_frame
	_scene.call("_on_drag_moved", _unit_pos(foe_low), MOUSE_BUTTON_LEFT)
	await process_frame
	_scene.call("_on_card_drag_released", idx_cancel, _unit_pos(foe_low), MOUSE_BUTTON_LEFT)
	await process_frame
	_check(_scene.get("_multi_card") == c37b, "[B4] 重新进入多目标等待态")
	_scene.call("_on_card_drag_started", idx_cancel, Vector2(640.0, 620.0), MOUSE_BUTTON_LEFT)
	await process_frame
	_check(_scene.get("_multi_card") == null, "[B4] 重新拖牌 → 放弃上一次指定（等待态清空）")
	# 把这次新起的拖拽松在空白处收尾（非法落点不会出牌），别留悬空状态。
	_scene.call("_on_card_drag_released", idx_cancel, Vector2(640.0, 300.0), MOUSE_BUTTON_LEFT)
	await process_frame
	_check((_battle.get("hand") as Array).has(c37b) and int(_battle.get("energy")) == energy2,
		"[B4] 收尾：卡仍在手里、能量没变")
	# 再进等待态 → 右键看牌 = 放弃这次指定（等待态清空，卡不进弃牌堆）
	_scene.call("_on_card_drag_started", idx_cancel, Vector2(640.0, 620.0), MOUSE_BUTTON_LEFT)
	await process_frame
	_scene.call("_on_drag_moved", _unit_pos(foe_low), MOUSE_BUTTON_LEFT)
	await process_frame
	_scene.call("_on_card_drag_released", idx_cancel, _unit_pos(foe_low), MOUSE_BUTTON_LEFT)
	await process_frame
	_check(_scene.get("_multi_card") == c37b, "[B4] 第三次进入多目标等待态")
	_scene.call("_on_card_right_clicked", idx_cancel)
	await process_frame
	_check(_scene.get("_multi_card") == null, "[B4] 右键看牌 → 放弃指定（等待态清空）")
	_check((_battle.get("hand") as Array).has(c37b) and int(_battle.get("energy")) == energy2
		and foe_low.hp == foe_hp2 and ally_b.hp == ally_hp2,
		"[B4] 右键取消后卡仍在手里、能量与双方血量都没变")


func _unit_pos(u: Unit) -> Vector2:
	var bv = _scene.get("_board_view")
	return bv.call("unit_center", u, _battle.snapshot().get("lines", {}))
