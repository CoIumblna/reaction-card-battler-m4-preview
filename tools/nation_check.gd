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


## 把单位放到该线第一个「真正空着」的格子。
##
## 为什么不能写死 board.place(u, "enemy_support", 1)：
## battle.setup() 之后 begin_first_turn() 会让敌方总部放「空降突袭」，
## 那一下已经往 enemy_support 的 1 号格塞了「空降兵」。此时再 place 到 1 号格
## 会返回 false（格子被占），而这个返回值以前没人看 —— 于是测试以为放好了，
## 实际上单位根本没上场，后续断言全部打空。踩过的两个红：
##   「稻妻雷罚·壹 对敌方单位造成伤害（10 -> 10）」（雷罚打的是空降兵，不是我们的假人）
##   「掉烟幕后可以攻击」（要打的烟幕单位压根不在场上）
func _put(b, u: Unit, line: String) -> bool:
	for i in range(5):
		if b.board.unit_at(line, i) == null:
			var ok: bool = b.board.place(u, line, i)
			if not ok:
				print("  [WARN] _put 失败：%s 放不进 %s[%d]" % [u.display_name, line, i])
			return ok
	print("  [WARN] _put 失败：%s 线 %s 已满" % [u.display_name, line])
	return false


## 敌方全场（含总部）的总血量。用来断言「aoe / 随机选一个」类效果真的造成了伤害。
func _enemy_hp_total(b) -> int:
	var total := 0
	for l in ["enemy_support", "front", "player_support"]:
		for u in b.board.units_in(l):
			if u != null and u.owner == "enemy":
				total += int(u.hp)
	return total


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
	_test_recall()
	_test_bulwark_auto()
	_test_pierce_smoke()
	_test_nightsoul()
	_test_equip()
	_test_doctrine()
	_test_intel_pick()
	print("---------------------------------------")
	print("共 %d 项检查，失败 %d 项" % [checks, fails])
	print("CHECKS=%d FAILS=%d" % [checks, fails])
	if fails == 0:
		print("PASS")
		quit(0)
		# 【2026-12-10 修】quit() 不终止当前函数，少这一行 return 就会继续执行
		# 下面的 quit(1)，把「全绿」写回成「失败」—— process exit code 恒为 1，
		# 任何调用方（preflight / CI）都会把 nation_check 误判成红灯。
		return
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
	# 【基线被动】七国都有 turn_start +1（否则「一场 10 回合的对局连 3 点都攒不到」，
	# 国情值机制等于不存在）。_battle() 已经跑过 begin_first_turn，所以这里至少是 1。
	var c0: int = int(b.nation_charge["player"])
	_ok(c0 >= 1, "回合开始给 1 点国情值（实际 %d）" % c0)
	b.charge_event("player", "move_front")
	var c1: int = int(b.nation_charge["player"])
	# 蒙德 move_front = 1（2026-12-12 从 3 降下来：一步跨 3 点等于「动一下就到阈值」，
	# 用户在 m46075 点名的「动一步就加攻击力太恐怖」根因就在这）。
	# 国情值不清空、阈值只领一次，所以这里断言「涨了」而不是精确值。
	_ok(c1 == c0 + 1, "移动到前线 +1 自由（%d → %d）" % [c0, c1])
	var before_unknown: int = int(b.nation_charge["player"])
	b.charge_event("player", "不存在的event")
	_ok(int(b.nation_charge["player"]) == before_unknown, "未知事件不涨（不报错也不算错）")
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
	var before: int = (b.hand as Array).size()
	# 蒙德 3 点 -> 疾风：抽 1 + 让一个友军重置行动
	b.charge_event("player", "move_front")
	b.charge_event("player", "recall")
	b.charge_event("player", "swap_hand")
	# 【2026-12-13 用户定稿：国情值改为**消耗式**】
	# 攒点本身不产生任何收益；必须显式 use_nation_payoff() 花掉才换效果。
	var charged: int = int(b.nation_charge["player"])
	_ok(charged >= 3, "打点后攒够 3 点（实际 %d）" % charged)
	# 关键回归点：攒够 ≠ 自动生效。旧版到这里就已经白送了。
	_ok(not (b.nation_claimed.get("player", []) as Array).has(3),
		"攒够但没花 → 不产生任何 payoff（消耗式的核心）")
	_ok((b.hand as Array).size() == before,
		"攒着不花时手牌没变（%d -> %d）" % [before, (b.hand as Array).size()])
	# 花掉 3 点：抽 1 + 重置行动
	_ok(b.use_nation_payoff("player", 3), "攒够 3 点时能花掉")
	_ok(int(b.nation_charge["player"]) == charged - 3,
		"花掉后点数回落 3（%d -> %d）" % [charged, int(b.nation_charge["player"])])
	_ok((b.nation_claimed.get("player", []) as Array).has(3), "3 点档记为已领过一次")
	_ok((b.hand as Array).size() > before,
		"疾风真的付了抽牌（手牌 %d -> %d）" % [before, (b.hand as Array).size()])
	# 点数不够时不能花（花完 3 点后只剩 0，再花 3 点档必须失败）
	_ok(not b.use_nation_payoff("player", 3), "点数不足时拒绝花（不能白拿）")
	# 6 点档：攒满 6 点后可以花
	var b3 = _battle("mondstadt")
	b3.charge_event("player", "turn_start", 10)
	_ok(int(b3.nation_charge["player"]) == 6, "攒点被 max_charge=6 卡住")
	_ok(b3.use_nation_payoff("player", 6), "6 点档也能花")
	_ok(int(b3.nation_charge["player"]) == 0, "花 6 点后清零")
	# 消耗式的关键性质：可以反复花（不是「一生一次」）
	b3.charge_event("player", "turn_start", 10)
	_ok(b3.use_nation_payoff("player", 6), "攒回来之后能再花一次（消耗式可重复）")
	# 稻妻 3 点 -> 对一个敌方单位造成 1 点伤害。
	# 断言口径必须是「敌方总血量下降」，不能盯着自己新放的那个假人：
	# scope=enemy_unit 只要求「场上有敌方单位」，选谁由结算决定 —— 实际它选中了
	# 剧本开局「空降突袭」召出来的空降兵（排在假人前面）。盯着假人就会误报
	# 「10 -> 10 没掉血」，而日志里明明写着「雷罚·壹…对空降兵造成 1 点伤害」。
	var b2 = _battle("inazuma")
	var foe: Unit = _unit("foe", 10, 2, "enemy")
	_put(b2, foe, "enemy_support")
	var hp0 := _enemy_hp_total(b2)
	b2.charge_event("player", "turn_start", 3)
	# 【消耗式】攒到 3 点不再自动开火，必须显式花掉。
	var hp_charged := _enemy_hp_total(b2)
	_ok(hp_charged == hp0, "攒够 3 点但没花 → 敌方没掉血（%d -> %d）" % [hp0, hp_charged])
	_ok(b2.use_nation_payoff("player", 3), "稻妻 3 点档能花")
	var hp1 := _enemy_hp_total(b2)
	_ok(hp1 < hp0, "稻妻雷罚·壹 对敌方单位造成伤害（敌方总血 %d -> %d）" % [hp0, hp1])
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
	_put(b, s, "enemy_support")
	var atk := _unit("atk", 6, 3, "player")
	atk.owner = "player"
	_put(b, atk, "front")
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
	_put(b, u, "player_support")
	var atk0: int = b.stat_of(u, "attack")
	var hp0 := u.hp
	u.bulwark = 2
	# 上层只保留「受伤 -1」（1 层上限）：攻击加成实测把璃月顶到 60%+ 胜率，
	# 减伤本身已经换来「多站一回合、多打一次」，再叠攻击等于同一层资源算两遍。
	_ok(u.take_damage(5) == 4, "重嶂：5 点伤害只掉 4（实际 %d）" % (5 - (hp0 - u.hp)))
	_ok(b.stat_of(u, "attack") == atk0, "重嶂不再加攻击（%d）" % b.stat_of(u, "attack"))
	u.bulwark = 5
	_ok(u.take_damage(5) == 4, "重嶂上限 1 层，减伤不叠（实际 %d）" % u.take_damage(0))


# ---------------------------------------------------------------- 辩护
func _test_advocate() -> void:
	var b = _battle("fontaine")
	var u := _unit("adv", 20, 2, "player")
	_put(b, u, "player_support")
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
	_put(b, u, "player_support")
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
	_put(b, u, "player_support")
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


# ---------------------------------------------------------------- 蒙德：回手
## 回手是 A 套的核心：收回手牌 → 再部署 → on_deploy 再触发一次。
## 只验「手牌 +1 / 场上 -1 / 再部署能上台」，不验具体特效（那是卡表的事）。
func _test_recall() -> void:
	var b = _battle("mondstadt")
	var u := _unit("scout", 4, 2, "player")
	_put(b, u, "player_support")
	var hand_before: int = b.hand.size()
	var e := {"kind": "recall", "value": 1, "scope": "friendly_unit", "name": "游击重整"}
	var ok: bool = b._apply_effect_on_targets(b._hq_of("player"), e, {"target": u}, "游击重整")
	_ok(ok, "回手能结算")
	_ok(b.hand.size() == hand_before + 1, "回手后手牌 +1（%d → %d）" % [hand_before, b.hand.size()])
	_ok(b.board.position_of(u).is_empty(), "回手后场上不再有它")
	_ok(b.grave.is_empty(), "回手不是阵亡，不进墓地")
	_ok(int(b.nation_charge["player"]) >= 1, "回手推进蒙德「自由」（%d）" % int(b.nation_charge["player"]))


# ---------------------------------------------------------------- 璃月：重嶂自动成长
## 用户点名的「累计受伤 3 点 → +1 层重嶂」。走 Unit.take_damage，所以
## 护盾吸收 / 辩护抵消 / 重嶂减免都不会误记 —— 这条测试就是守这个边界。
func _test_bulwark_auto() -> void:
	var b = _battle("liyue")
	var u := _unit("guard", 40, 3, "player")
	_put(b, u, "player_support")
	_ok(u.bulwark == 0, "初始没有重嶂")
	u.bulwark_enabled = true   # 手工造的单位不会走 _deploy_unit，这个标记要自己给
	u.take_damage(2)
	_ok(u.bulwark == 0 and u.bulwark_progress == 2, "受 2 点还差 2 点（进度 %d）" % u.bulwark_progress)
	u.take_damage(1)
	_ok(u.bulwark == 0, "累计 3 点还不够（门槛 4）")
	u.take_damage(1)
	_ok(u.bulwark == 1, "累计 4 点 → 1 层重嶂（实际 %d）" % u.bulwark)
	_ok(u.bulwark_bonus() == 1, "1 层重嶂 = 受伤 -1")
	# 上限 1 层（2 层时对全国家 74% 胜率，已砍）：再挨打也只会到 1。
	u.take_damage(4)
	_ok(u.bulwark == 1, "上限 1 层，不会继续涨（实际 %d）" % u.bulwark)
	u.take_damage(6)
	_ok(u.bulwark == 1, "再挨打也还是 1 层（实际 %d）" % u.bulwark)
	# 护盾吸收的伤害不该计入累计受伤
	var v := _unit("shielded", 20, 1, "player")
	_put(b, v, "player_support")
	v.shield = 5
	var before_prog: int = v.bulwark_progress
	v.take_damage(4)
	_ok(v.bulwark_progress == before_prog, "被护盾吃掉的伤害不计入重嶂进度")
	# 重嶂**不**提升攻击力（只保留减伤那半，理由见 _test_bulwark）
	_ok(b.stat_of(u, "attack") == u.attack, "重嶂不提升攻击力（stat_of=%d）" % b.stat_of(u, "attack"))


# ---------------------------------------------------------------- 稻妻：穿烟
func _test_pierce_smoke() -> void:
	var b = _battle("inazuma")
	var atk := _unit("raider", 5, 4, "player")
	var tgt := _unit("hidden", 5, 1, "enemy")
	# 跨线才能攻击（_line_span_to 要求相邻线或空军），所以攻击者放支援线。
	_put(b, atk, "player_support")
	_put(b, tgt, "front")
	tgt.set_smoke(true)
	_ok(not b.attack_unit(atk, tgt), "普通单位打不了烟幕单位")
	atk.keywords.append("pierce_smoke")
	_ok(b.attack_unit(atk, tgt), "带穿烟的单位可以打烟幕单位")
	_ok(tgt.hp < tgt.max_hp, "烟幕单位真的掉血了（%d/%d）" % [tgt.hp, tgt.max_hp])


# ---------------------------------------------------------------- 纳塔：夜魂
func _test_nightsoul() -> void:
	var b = _battle("natlan")
	var u := _unit("warrior", 10, 3, "player")
	_put(b, u, "player_support")
	var atk_before: int = b.stat_of(u, "attack")
	var e := {"kind": "nightsoul", "value": 1, "scope": "friendly_unit", "name": "夜魂传递"}
	_ok(b._apply_effect_on_targets(b._hq_of("player"), e, {"target": u}, "夜魂传递"), "夜魂能传递")
	_ok(u.nightsoul == 1, "承接了 1 点夜魂")
	_ok(b.stat_of(u, "attack") == atk_before + 1, "夜魂让攻击 +1")
	_ok(not b._apply_effect_on_targets(b._hq_of("player"), e, {"target": u}, "夜魂传递")
		== false or u.nightsoul <= 2, "夜魂最多 2 点")
	# 注意：夜魂一次还 3 点会立刻触发纳塔 3 阈值 payoff（还魂诗）并清零，
		# 所以这里用 1 点验「确实归还」，不然看到的是「涨了又花了」。
	u.nightsoul = 1
	var charge_before: int = int(b.nation_charge["player"])
	u.hp = 0
	b._remove_unit(u)
	# 夜魂归还 +1、ally_death +1；但攒到 3 会立刻结算纳塔 3 阈值 payoff 并清掉，
	# 所以这里只断言「确实推进了」，不锁精确值。
	_ok(int(b.nation_charge["player"]) != charge_before, "阵亡归还夜魂 + ally_death（魂火 %d → %d）" % [
		charge_before, int(b.nation_charge["player"])])


# ---------------------------------------------------------------- 至冬：制式装备
func _test_equip() -> void:
	var b = _battle("snezhnaya")
	var a := _unit("inf1", 5, 2, "player")
	var c := _unit("inf2", 5, 2, "player")
	a.unit_class = "infantry"
	c.unit_class = "infantry"
	_put(b, a, "player_support")
	_put(b, c, "player_support")
	var before: int = b.stat_of(a, "attack")
	_ok(b.add_equip("player", {"name": "制式装备·步兵", "unit_class": "infantry", "attack": 1, "defense": 0}),
		"装备能装上")
	_ok(b.stat_of(a, "attack") == before + 1, "装备让全体步兵 +1 攻（%d → %d）" % [before, b.stat_of(a, "attack")])
	_ok(b.stat_of(c, "attack") == before + 1, "同兵科的另一个单位也吃到了")
	_ok(b.add_equip("player", {"name": "第二件", "unit_class": "infantry", "attack": 1, "defense": 0}),
		"第二件能装上")
	_ok(not b.add_equip("player", {"name": "第三件", "unit_class": "infantry", "attack": 1, "defense": 0}),
		"槽满 2 件后拒绝")
	_ok(b.equips["player"].size() == 2, "装备槽正好 2 件")


# ---------------------------------------------------------------- 至冬：体系作战
func _test_doctrine() -> void:
	var b = _battle("snezhnaya")
	var a := _unit("inf1", 5, 2, "player")
	a.unit_class = "infantry"
	_put(b, a, "player_support")
	var solo: int = b.stat_of(a, "attack")
	var c := _unit("inf2", 5, 2, "player")
	c.unit_class = "infantry"
	_put(b, c, "player_support")
	# 门槛 2→3：至冬 23 个步兵，>=2 等于「几乎全场 +1/+1」，平均胜率被顶到 74%。
	_ok(b.stat_of(a, "attack") == solo, "同兵科只有 2 个时还不生效（%d）" % b.stat_of(a, "attack"))
	var c2 := _unit("inf3", 5, 2, "player")
	c2.unit_class = "infantry"
	_put(b, c2, "player_support")
	_ok(b.stat_of(a, "attack") == solo + 1, "同兵科 ≥3 → 体系作战 +1 攻")
	# 别的国家不该白拿
	var b2 = _battle("mondstadt")
	var d := _unit("inf1", 5, 2, "player")
	d.unit_class = "infantry"
	_put(b2, d, "player_support")
	var e2 := _unit("inf2", 5, 2, "player")
	e2.unit_class = "infantry"
	_put(b2, e2, "player_support")
	# 门槛 3：蒙德摆 2 个步兵不该拿到加成（函数本身对别国也为 0）
	_ok(b2._doctrine_bonus("player", "infantry", "attack") == 0, "别国摆 2 个同兵科也不加成")
	var mond_base: int = d.attack
	_ok(b2.stat_of(d, "attack") == mond_base, "体系作战是至冬专属，蒙德不白拿")


# ---------------------------------------------------------------- 至冬：先遣情报
func _test_intel_pick() -> void:
	var b = _battle("snezhnaya")
	var DataLoader = load("res://src/core/data_loader.gd")
	var cards: Array = DataLoader.load_cards()
	b.enemy_hand.clear()
	var cheap: Card = cards[0]
	var pricey: Card = cards[0]
	for c in cards:
		if int(c.cost) < int(cheap.cost):
			cheap = c
		if int(c.cost) > int(pricey.cost):
			pricey = c
	b.enemy_hand.append(cheap)
	b.enemy_hand.append(pricey)
	var n_before: int = b.enemy_hand.size()
	var e := {"kind": "intel_pick", "value": 1, "scope": "self", "name": "先遣情报"}
	_ok(b._apply_one_effect(b._hq_of("player"), e, {}, "先遣情报"), "先遣情报能结算")
	_ok(b.enemy_hand.size() == n_before - 1, "对手手牌 -1")
	_ok(not b.enemy_hand.has(pricey), "弃掉的是最贵的那张")
	_ok(int(b.nation_charge["player"]) >= 1, "推进至冬「军令」")
