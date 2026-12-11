extends SceneTree
## 枫丹「有罪判决」验收（独立复核报告 P1-2）。
##
## 复核问题：设计文档 docs/七国流派设计.md §5 写着枫丹专属特效
##   「有罪判决」（审判 ≥ 3，自动触发并清空）：对一个已被标记（传唤中）的
##   敌方单位造成 4 点伤害，无视护盾与护卫。
## 但 nations.json 的 fontaine payoffs 只有 3（休庭/治疗）与 6（终审）两档，
## 数据里根本没有这条 —— 文档与实现脱节，玩家永远看不到这个专属特效。
##
## 这个脚本验三件事（数据存在 / 真的能打 / 选目标选对了）：
##   1. nations.json 的 fontaine 有 threshold 4 = 有罪判决，kind=verdict、value=4
##   2. 场上**没有立案单位**时 payoff 不打人（不许退化成「随便打一个」）
##   3. 场上**有立案单位**时精准打它，掉满 4 点、绕过护盾
##   4. 每个阈值一生只结算一次（nation_claimed），再打事件不重复扣血
##   5. 新加的 4 点档没有打乱 3 点档（休庭）的结算顺序
##
## 为什么不用 tests/：这是新机制「约定」的验收，跟着 fixtures 走容易天天变；
## 放 tools/ 由 preflight 盯着，红了立即停，但不用改主套的 EXPECTED_CHECKS。
##
## 用法：
##   $g --headless --path . --script res://tools/verdict_check.gd

## 断言的期望条数（末尾要跟实测对比，防「少跑了几条还报 PASS」）。
const EXPECTED := 21

var checks := 0
var fails := 0


func _ok(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  [ok]   ", msg)
	else:
		fails += 1
		print("  [FAIL] ", msg)


# ---------------------------------------------------------------- 与 nation_check 同款 helper
## 造一个真实的 Battle（真实总部卡、真实牌组、真实 ReactionTable）。
## 直接照抄 tools/nation_check.gd 的 _battle()，别自己发明构造方式：
## 那个写法踩过坑（手写 {"abilities": []} 的总部会让流派技能点不出反应），
## 这里必须用真实数据，否则验的就不是线上对局。
func _battle(nation: String):
	var DataLoader = load("res://src/core/data_loader.gd")
	var ReactionTable = load("res://src/core/reaction_table.gd")
	var BattleScript = load("res://src/core/battle.gd")
	var cards: Array = DataLoader.load_cards()
	var deck: Array = []
	for i in range(39):
		deck.append(cards[i % cards.size()])
	var hq: Dictionary = DataLoader.load_hq("hq_nat_" + nation)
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
	u.smoke = "smokescreen" in u.keywords
	return u


## 放到该线第一个「真正空着」的格子。
## 不能写死 board.place(u, "enemy_support", 1)：begin_first_turn() 之后敌方总部
## 可能已经用「空降突袭」占了 1 号格，place 会返回 false 而调用方不看返回值 ——
## 于是单位压根没上场，后面所有断言全部打空（nation_check 里踩过两次）。
func _put(b, u: Unit, line: String) -> bool:
	for i in range(5):
		if b.board.unit_at(line, i) == null:
			var ok: bool = b.board.place(u, line, i)
			if not ok:
				print("  [WARN] _put 失败：%s 放不进 %s[%d]" % [u.display_name, line, i])
			return ok
	print("  [WARN] _put 失败：%s 线 %s 已满" % [u.display_name, line])
	return false


## 一条事件只结算一层 payoff（_check_payoffs 里刻意 return，防递归），
## 所以要打出若干次事件才能把低档位都领到目标阈值。
func _settle_to(b, th: int, max_events: int = 10) -> void:
	for i in range(max_events):
		if (b.nation_claimed.get("player", []) as Array).has(th):
			return
		b.charge_event("player", "turn_start", 1)


# ---------------------------------------------------------------- 1. 数据存在
func _test_table() -> void:
	var DataLoader = load("res://src/core/data_loader.gd")
	var raw: Dictionary = DataLoader.load_json("res://data/tables/nations.json")
	var fontaine: Dictionary = {}
	for n in raw.get("nations", []):
		if str(n.get("id", "")) == "fontaine":
			fontaine = n
	_ok(not fontaine.is_empty(), "nations.json 里有 fontaine")
	var p4: Dictionary = {}
	for p in fontaine.get("payoffs", []):
		if int(p.get("threshold", 0)) == 4:
			p4 = p
	_ok(not p4.is_empty(), "fontaine 存在 threshold 4 的 payoff（有罪判决已入表）")
	_ok(str(p4.get("name", "")) == "有罪判决",
		"threshold 4 名字是「有罪判决」（实际「%s」）" % str(p4.get("name", "")))
	var eff: Dictionary = p4.get("effect", {})
	_ok(str(eff.get("kind", "")) == "verdict",
		"effect.kind == verdict（实际「%s」）" % str(eff.get("kind", "")))
	_ok(int(eff.get("value", 0)) == 4,
		"effect.value == 4（实际 %d）" % int(eff.get("value", 0)))


# ---------------------------------------------------------------- 2. 没有立案单位 → 不打人
func _test_no_marked() -> void:
	var b = _battle("fontaine")
	var foe: Unit = _unit("foe_plain", 20, 2, "enemy")
	_ok(_put(b, foe, "enemy_support"), "未立案的敌方单位放上场")
	var hp0: int = foe.hp
	# 一路领到 4 点档。3 点档（休庭）只治疗友军，不会碰敌方血量。
	_settle_to(b, 4)
	_ok((b.nation_claimed.get("player", []) as Array).has(4), "4 点档确实结算了（nation_claimed 含 4）")
	_ok(foe.hp == hp0,
		"场上无立案单位时不掉血（%d -> %d）—— 不退化成「随便打一个」" % [hp0, foe.hp])
	_ok(b.get_log().find("无法定罪") >= 0,
		"战报写明「无法定罪（未立案）」，说明 verdict 真的跑到过、不是静默跳过")


# ---------------------------------------------------------------- 3. 有立案单位 → 精准 4 点
func _test_marked() -> void:
	var b = _battle("fontaine")
	var marked: Unit = _unit("foe_marked", 20, 2, "enemy")
	marked.marked = 1
	var plain: Unit = _unit("foe_plain", 20, 2, "enemy")
	_ok(_put(b, marked, "enemy_support"), "已立案单位放上场")
	_ok(_put(b, plain, "enemy_support"), "未立案单位放上场（干扰项）")
	var hp0: int = marked.hp
	var plain0: int = plain.hp
	_settle_to(b, 4)
	_ok(marked.hp == hp0 - 4,
		"已立案单位掉满 4 点（%d -> %d）" % [hp0, marked.hp])
	_ok(plain.hp == plain0,
		"未立案的干扰项没被误伤（%d -> %d）" % [plain0, plain.hp])


# ---------------------------------------------------------------- 4. 无视护盾
func _test_shield() -> void:
	var b = _battle("fontaine")
	var foe: Unit = _unit("foe_shield", 20, 2, "enemy")
	foe.marked = 1
	# 项目里的「护盾」就是 Unit.shield（take_damage 会先扣它）。
	# verdict 分支直接写 t.hp，所以两者都该原样留着 —— 这正是「无视护盾」的判据。
	foe.shield = 5
	_ok(_put(b, foe, "enemy_support"), "带 5 点护盾的已立案单位放上场")
	var hp0: int = foe.hp
	_settle_to(b, 4)
	_ok(foe.hp == hp0 - 4,
		"护盾没吃掉伤害，血量照样 -4（%d -> %d）" % [hp0, foe.hp])
	_ok(foe.shield == 5, "护盾值原封不动（%d）" % foe.shield)


# ---------------------------------------------------------------- 5. 一生只结算一次
func _test_once() -> void:
	var b = _battle("fontaine")
	var foe: Unit = _unit("foe_once", 30, 2, "enemy")
	foe.marked = 1
	_ok(_put(b, foe, "enemy_support"), "已立案单位放上场（一次性验证）")
	# 把 3 / 4 / 6 三档全部领完（6 点档是终审，会再打 1 点，所以测完再取基准）。
	_settle_to(b, 6)
	var claimed: Array = b.nation_claimed.get("player", [])
	_ok(claimed.has(3) and claimed.has(4) and claimed.has(6) and claimed.size() == 3,
		"三档都领取且不重复（%s）" % str(claimed))
	var hp0: int = foe.hp
	for i in range(6):
		b.charge_event("player", "turn_start", 1)
	_ok(foe.hp == hp0, "已领取后再打 6 次事件，血量不变（%d -> %d）" % [hp0, foe.hp])


# ---------------------------------------------------------------- 6. 3 点档没被打乱
func _test_threshold3() -> void:
	var b = _battle("fontaine")
	var hq: Unit = b._hq_of("player")
	hq.hp = hq.max_hp - 10
	var hp0: int = hq.hp
	_settle_to(b, 3, 4)
	_ok(hq.hp == hp0 + 3,
		"3 点档「休庭」仍按原样治疗全体友军 3 点（总部 %d -> %d）" % [hp0, hq.hp])
	var claimed: Array = b.nation_claimed.get("player", [])
	_ok(claimed.has(3) and not claimed.has(4),
		"一次事件只结算一层：3 点档先落地，4 点档还没被抢跑（%s）" % str(claimed))


func _initialize() -> void:
	print("[枫丹「有罪判决」验收]")
	_test_table()
	_test_no_marked()
	_test_marked()
	_test_shield()
	_test_once()
	_test_threshold3()
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, EXPECTED])
	if fails == 0 and checks == EXPECTED:
		print("PASS")
		quit(0)
		# quit() 不会中断当前函数，少了 return 会继续执行下面的 quit(1)，
		# 把「全绿」写回成失败（nation_check 里踩过）。
		return
	print("FAIL")
	quit(1)
