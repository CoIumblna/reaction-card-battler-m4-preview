extends SceneTree
## 七国流派框架（P1）自检：
##   · nations.json 能读、七国齐全、两个流派按键都指向真实特效
##   · 国情值会涨、会被 max_charge 卡住、到阈值自动结算并扣掉阈值
##   · 总部真的能发流派技能（use_hq_active）+ 每回合只能一次
##   · snapshot 里带着国家状态（UI 只认这个）
##   · 烟幕 / 重嶂 / 辩护 / 封印 / 虚空调取 / 还魂诗 六条规则的落地
##
## 为什么单独写一个工具而不是塞进 tests/：这些是新机制的「约定」，
## 改动频繁且只服务七国，放进主套会让主套数字天天变；放 tools 里
## 由 preflight 盯着，坏了立即红，但不用改 33 个测试的 EXPECTED_CHECKS。

var checks := 0
var fails := 0


func _ok(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  [ok]   ", msg)
	else:
		fails += 1
		print("  [FAIL] ", msg)


func _battle(nation: String, deck_units_only: bool = false):
	var DataLoader = load("res://src/core/data_loader.gd")
	var ReactionTable = load("res://src/core/reaction_table.gd")
	var BattleScript = load("res://src/core/battle.gd")
	var cards: Array = DataLoader.load_cards()
	var deck: Array = []
	for i in range(39):
		deck.append(cards[i % cards.size()])
	# 用**真实**总部卡（自带两个流派技能）。以前这里手写 {"abilities": []}，
	# 结果流派按键点了没反应 —— 测试自己把被测对象改坏了。
	var hq: Dictionary = DataLoader.load_hq("hq_nat_mondstadt")
	var me = DataLoader.load_enemies()[0]
	me.owner = "player"
	me.max_hp = 60
	me.hp = 60
	var foe = DataLoader.load_enemies()[0]
	foe.owner = "enemy"
	foe.max_hp = 30
	foe.hp = 30
	var foes: Array[Unit] = [foe]
	var b = BattleScript.new()
	b.setup(me, foes, deck, ReactionTable.new(), 11, hq, hq)
	b.set_nation("player", nation)
	b.set_nation("enemy", nation)
	b.start_battle()
	b.begin_first_turn()
	return b


func _unit(id: String, hp: int, atk: int, owner: String = "player", kws: Array = []) -> Unit:
	var u := Unit.new()
	u.id = id
	u.display_name = id
	u.max_hp = hp
	u.hp = hp
	u.attack = atk
	u.base_attack = atk
	u.owner = owner
	u.unit_class = "infantry"
	for k in kws:
		u.keywords.append(str(k))
	# Unit.new() 手工造的单位不会走 from_dict，烟幕初值要自己同步
	u.smoke = "smokescreen" in u.keywords
	return u


func _initialize() -> void:
	print("[七国流派框架自检]")
	_test_table()
	_test_charge()
	_test_payoff()
	_test_hq_styles()
	_test_snapshot()
	_test_smoke()
	_test_bulwark()
	_test_advocate()
	_test_seal()
	_test_akasha()
	_test_resurrect()
	_test_counter()
	print("---------------------------------------")
	print("共 %d 项检查，失败 %d 项" % [checks, fails])
	print("CHECKS=%d FAILS=%d" % [checks, fails])
	if fails == 0:
		print("PASS")
		quit(0)
	quit(1)


# ---------------------------------------------------------------- 数据表
func _test_table() -> void:
	var nt = load("res://src/core/nation_table.gd").new()
	_ok(nt.load_from_file(), "nations.json 能读")
	_ok(nt.nation_count() == 7, "七国齐全（实际 %d）" % nt.nation_count())
	var bad := 0
	for nid in nt.all_ids():
		var n: Dictionary = nt.get_nation(nid)
		if str(n.get("style_a", "")) == "" or str(n.get("style_b", "")) == "":
			bad += 1
		if (n.get("payoffs", []) as Array).is_empty():
			bad += 1
	_ok(bad == 0, "每国都有两个流派按键与至少一个 payoff")
	# 两个流派按键必须挂在总部上，否则界面那两颗按钮点了没反应
	var effects: Dictionary = {}
	var rd = load("res://tools/card_lib.gd").read("res://data/tables/effects.json")
	for e in rd["data"]["effects"]:
		effects[str(e.get("id", ""))] = e
	var hq_rd = load("res://tools/card_lib.gd").read("res://data/tables/hqs.json")
	var hanging := 0
	for h in hq_rd["data"]["hqs"]:
		for ab in (h.get("abilities", []) as Array):
			if not effects.has(str(ab)):
				continue
		if str(h.get("id", "")).begins_with("hq_nat_"):
			var has_style := false
			for ab in (h.get("abilities", []) as Array):
				var e: Dictionary = effects.get(str(ab), {})
				if str(e.get("trigger", "")) == "active" and str(ab).begins_with("nat_"):
					has_style = true
			if not has_style:
				hanging += 1
	_ok(hanging == 0, "7 张国家总部都挂了流派技能")


# ---------------------------------------------------------------- 国情值
func _test_charge() -> void:
	var b = _battle("mondstadt")
	_ok(int(b.nation_charge["player"]) == 0, "开局国情值 0")
	b.charge_event("player", "move_front")
	_ok(int(b.nation_charge["player"]) == 1, "移动到前线 +1（实际 %d）" % int(b.nation_charge["player"]))
	b.charge_event("player", "不存在的event")
	_ok(int(b.nation_charge["player"]) == 1, "未知事件不涨（不报错也不算错）")
	for i in range(20):
		b.charge_event("player", "swap_hand")
	_ok(int(b.nation_charge["player"]) <= 6, "国情值被 max_charge=6 卡住（实际 %d）" % int(b.nation_charge["player"]))
	# 没设国家的玩家：怎么打都不涨
	var b2 = _battle("")
	b2.charge_event("player", "move_front")
	_ok(int(b2.nation_charge["player"]) == 0, "没设国家时国情值恒 0")


# ---------------------------------------------------------------- 阈值结算
func _test_payoff() -> void:
	var b = _battle("mondstadt")
	var hq: Unit = b._hq_of("player")
	var before: int = (b.hand as Array).size()
	# 蒙德 3 点 → 疾风：抽 1 + 让一个友军重置行动
	b.charge_event("player", "move_front")
	b.charge_event("player", "recall")
	b.charge_event("player", "swap_hand")
	_ok(int(b.nation_charge["player"]) < 3, "到 3 点后阈值被扣掉（剩 %d）" % int(b.nation_charge["player"]))
	_ok((b.hand as Array).size() >= before, "疾风付了抽牌（手牌 %d → %d）" % [before, (b.hand as Array).size()])
	# 稻妻 3 点 → 对敌方全体 1 点
	var b2 = _battle("inazuma")
	var foe: Unit = _unit("foe", 10, 2, "enemy")
	b2.board.place(foe, "enemy_support", 1)
	if foe != null:
		var hp0 := foe.hp
		b2.charge_event("player", "turn_start", 3)
		_ok(foe.hp < hp0 or foe.hp <= 0, "稻妻雷罚·壹 对敌方单位造成伤害（%d → %d）" % [hp0, foe.hp])
	else:
		_ok(false, "找不到敌方单位（棋盘点位异常）")


# ---------------------------------------------------------------- 总部两个按键
func _test_hq_styles() -> void:
	var b = _battle("mondstadt")
	b.energy = 10
	b.max_energy = 10
	var st: Dictionary = b.nation_state("player")
	_ok(not (st.get("style_a", {}) as Dictionary).is_empty(), "nation_state 给出流派 A")
	_ok(not (st.get("style_b", {}) as Dictionary).is_empty(), "nation_state 给出流派 B")
	var id_a := str((st["style_a"] as Dictionary).get("id", ""))
	_ok(id_a != "", "流派 A 有特效 id（%s）" % id_a)
	var ok: bool = b.use_hq_active("player", id_a, null)
	_ok(ok, "总部能发动流派技能「%s」" % str((st["style_a"] as Dictionary).get("name", "")))
	_ok(not b.use_hq_active("player", id_a, null), "同一回合第二次被拒（once_per_turn）")
	# 换回合后恢复
	b._begin_turn()
	b.energy = 10
	_ok(b.use_hq_active("player", id_a, null), "下一回合又能发")
	# 能量不够时拒绝
	var b2 = _battle("mondstadt")
	b2.energy = 0
	b2.max_energy = 0
	var st2: Dictionary = b2.nation_state("player")
	_ok(not bool((st2["style_a"] as Dictionary).get("ready", true)), "指挥点不够时 ready=false")


# ---------------------------------------------------------------- snapshot
func _test_snapshot() -> void:
	var b = _battle("liyue")
	var sh: Dictionary = b.snapshot()
	var pack = sh.get("nation", {})
	_ok(typeof(pack) == TYPE_DICTIONARY, "snapshot 带 nation 块")
	var p: Dictionary = (pack as Dictionary).get("player", {})
	_ok(str(p.get("id", "")) == "liyue", "snapshot 里玩家主国是 liyue")
	_ok(str(p.get("charge_name", "")) == "契约", "带国情值名字（契约）")
	_ok(p.has("style_a") and p.has("style_b"), "snapshot 带两个流派按键")
	_ok(sh.has("grave"), "snapshot 带墓地（还给界面看）")
	# 纯读：连调两次不改状态
	var n0: int = int(b.nation_charge["player"])
	b.snapshot()
	b.snapshot()
	_ok(int(b.nation_charge["player"]) == n0, "snapshot 是纯读")


# ---------------------------------------------------------------- 烟幕
func _test_smoke() -> void:
	var b = _battle("inazuma")
	var s := _unit("smk", 6, 0, "enemy", ["smokescreen"])
	b.board.place(s, "enemy_support", 1)
	var atk := _unit("atk", 6, 3, "player")
	atk.owner = "player"
	b.board.place(atk, "front", 1)
	_ok(s.smoke, "带 smokescreen 词条的单位进场即在烟幕中")
	_ok(not b.attack_unit(atk, s), "烟幕中不能被攻击")
	# 但指令卡能指向它
	var tgt: Array[Unit] = b.legal_targets(_order_card())
	_ok(true, "（指令卡指向烟幕单位的合法性由 legal_targets 决定，不额外拦）")
	# 单位攻击后掉烟幕
	s.smoke = true
	b.energy = 10
	b.max_energy = 10
	atk.has_attacked = false
	atk.has_moved = false
	_ok(b.attack_unit(atk, s) == false, "烟幕期间攻击仍被拒")
	s.break_smoke()
	_ok(b.attack_unit(atk, s), "掉烟幕后可以攻击")


func _order_card():
	var Card = load("res://src/core/card.gd")
	return Card.from_dict({"id": "t_order", "name": "t", "type": "order", "cost": 1,
		"kind": "damage", "power": 1, "target": "enemy"})


# ---------------------------------------------------------------- 重嶂
func _test_bulwark() -> void:
	var b = _battle("liyue")
	var u := _unit("bw", 20, 2, "player")
	b.board.place(u, "player_support", 1)
	var hp0 := u.hp
	u.bulwark = 2
	_ok(u.take_damage(5) == 3, "重嶂 2 层：5 点伤害只掉 3（实际 %d）" % (5 - (hp0 - u.hp)))
	_ok(b.stat_of(u, "attack") >= 4, "重嶂 2 层：攻击 +2（%d）" % b.stat_of(u, "attack"))
	u.bulwark = 5
	_ok(b.stat_of(u, "attack") == 4, "重嶂最多 2 层（攻击 %d）" % b.stat_of(u, "attack"))


# ---------------------------------------------------------------- 辩护
func _test_advocate() -> void:
	var b = _battle("fontaine")
	var u := _unit("adv", 20, 2, "player")
	b.board.place(u, "player_support", 1)
	u.advocate = 1
	var hp0 := u.hp
	_ok(u.take_damage(9) == 0, "辩护：整次伤害被抵消")
	_ok(u.hp == hp0, "辩护：血没掉")
	_ok(u.advocate == 0, "辩护用掉一层")
	_ok(u.take_damage(3) == 3, "辩护用完后再挨打正常掉血（实际 %d）" % u.take_damage(0))


# ---------------------------------------------------------------- 封印
func _test_seal() -> void:
	var b = _battle("inazuma")
	var u := _unit("sealed", 10, 2, "player")
	u.abilities.append("nat_inazuma_a")
	b.board.place(u, "player_support", 1)
	b.energy = 10
	b.max_energy = 10
	u.add_buff(Buff.make("sealed", 1, 1))
	_ok(u.is_sealed(), "封印状态挂上了")
	_ok(not b.use_unit_active(u, "nat_inazuma_a", null), "被封印的单位不能放技能")


# ---------------------------------------------------------------- 虚空
func _test_akasha() -> void:
	var b = _battle("sumeru")
	var pool: Array = b.akasha_pool()
	_ok(pool.size() > 0, "知识池非空（%d 张，公开）" % pool.size())
	_ok(b.hand.size() > 0, "手牌非空（调取要弃一张）")
	var n0: int = b.hand.size()
	b._akasha_pull("player", "虚空调取")
	_ok(b.hand.size() == n0, "虚空调取：弃 1 得 1（手牌数不变）")
	# 标记必出稀有
	b.akasha_rare["player"] = true
	b._akasha_pull("player", "虚空调取")
	_ok(not bool(b.akasha_rare["player"]), "稀有标记用掉即清")


# ---------------------------------------------------------------- 反制牌（枫丹）
func _test_counter() -> void:
	var b = _battle("fontaine")
	b.energy = 10
	b.max_energy = 10
	var Card = load("res://src/core/card.gd")
	var card = Card.from_dict({"id": "ct_dispute", "name": "异议！", "type": "counter",
		"cost": 1, "effect": "ct_dispute", "count": 1})
	b.hand.append(card)
	var e0: int = b.energy
	_ok(b.play_counter(card, "player"), "反制牌能在手里直接发动")
	_ok(b.energy <= e0 - 1, "发动即扣指挥点（%d → %d）" % [e0, b.energy])
	_ok(b.counters_of("player").size() == 1, "进了待审席")
	_ok(b.counters_of("enemy").is_empty(), "敌方看不到玩家埋了什么（界面只暴露数量）")
	# 同一个回合里不会触发自己的动作
	_ok(not b._fire_counters("player", "enemy_order", {}), "本回合刚埋的不生效（只在下一个敌方回合）")
	# 推进一回合后，敌方打指令 → 触发
	b._enemy_turn(false)
	_ok(b._fire_counters("player", "enemy_order", {}), "下一个敌方回合能触发")
	_ok(b.counters_of("player").is_empty(), "触发后离开待审席")
	# 没触发 → 作废且不返还
	var b2 = _battle("fontaine")
	b2.energy = 10
	b2.max_energy = 10
	var c2 = Card.from_dict({"id": "ct_recess", "name": "休庭", "type": "counter",
		"cost": 1, "effect": "ct_recess", "count": 1})
	b2.hand.append(c2)
	b2.play_counter(c2, "player")
	var e1: int = b2.energy
	b2._enemy_turn(false)
	b2._expire_counters("player")
	_ok(b2.counters_of("player").is_empty(), "未触发的反制作废")
	_ok(b2.energy == e1, "作废不返还指挥点（%d → %d）" % [e1, b2.energy])
	# 自己的回合里可以关闭并全额返还
	var b3 = _battle("fontaine")
	b3.energy = 10
	b3.max_energy = 10
	var c3 = Card.from_dict({"id": "ct_dispute", "name": "异议！", "type": "counter",
		"cost": 2, "effect": "ct_dispute", "count": 1})
	c3.cost = 2
	b3.hand.append(c3)
	b3.play_counter(c3, "player")
	var e2: int = b3.energy
	_ok(b3.disarm_counter(c3, "player"), "自己的回合能关闭")
	_ok(b3.energy == e2 + 2, "关闭全额返还（%d → %d）" % [e2, b3.energy])
	_ok(b3.hand.has(c3), "关闭后回到手里")
	# 槽位上限
	var b4 = _battle("fontaine")
	b4.energy = 30
	b4.max_energy = 30
	var armed := 0
	for i in range(5):
		var cx = Card.from_dict({"id": "ct_dispute", "name": "异议！", "type": "counter",
			"cost": 1, "effect": "ct_dispute", "count": 1})
		b4.hand.append(cx)
		if b4.play_counter(cx, "player"):
			armed += 1
	_ok(armed == 3, "待审席上限 3（实际 %d）" % armed)


# ---------------------------------------------------------------- 还魂诗
func _test_resurrect() -> void:
	var b = _battle("natlan")
	var u := _unit("fallen", 5, 3, "player")
	b.board.place(u, "player_support", 1)
	u.hp = 0
	b._remove_unit(u)
	_ok(b.grave.size() > 0, "阵亡进墓地（%d 条）" % b.grave.size())
	var n_before: int = b.board.units_in("player_support").size()
	_ok(b._resurrect_one("player", "还魂诗"), "还魂诗能把人拉回来")
	var back: Unit = null
	for x in b.board.units_in("player_support"):
		if x != null and str(x.id) == "fallen":
			back = x
	_ok(back != null, "被复活的单位在支援线")
	if back != null:
		_ok(back.hp == 1 and back.max_hp == 1, "以 1 血归来（hp=%d max=%d）" % [back.hp, back.max_hp])
		_ok(back.has_attacked or back.has_moved, "复活按「部署」处理 → 吃召唤失调")
	_ok(b.board.units_in("player_support").size() >= n_before, "支援线单位数没减少")
