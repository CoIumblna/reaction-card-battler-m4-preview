extends SceneTree
## 国情值「消耗式」验收测试（2026-12-13）
##
## 运行：
##   ... --headless --path . --script res://tests/nation_payoff_test.gd
##
## 为什么写这个：国情值从「攒够自动结算的进度条」改成了**消耗式资源**。
## 两者最核心的差别不是数值，而是**语义**：
##   · 旧版：charge 涨到阈值 → core 自动结算效果（玩家什么都不用做）
##   · 新版：charge 只是「点数」，charge_event() 只攒点、绝不产生任何效果；
##           必须显式 use_nation_payoff() 花掉点数才换效果，花掉后点数回落。
## 这条改动最容易出的回归是「某条打点路径又顺手把 payoff 结了」——
## 玩家攒着不花却白拿收益。所以第 [3] 段是本文件的回归核心。
##
## 另外锁住几条容易写错的边界：
##   · 点数不足 / 阈值不存在 → 必须 false 且**不改任何状态**（不能扣点）
##   · 消耗式 = 可以反复花（不是一局一次），times 逐次 +1
##   · max_charge 卡位（amount=99 也不溢出）
##   · nation_state().payoffs 必须与 payoff_options() 完全一致（UI 只读前者）
##   · 没设国家时两个接口都不能崩
##   · AI 与人类走同一个出口（AI_HARD_CAPS / AI_PHASES 契约 + 整局 run_auto）
##
## 注意：本文件全部用 _new_battle()（只 setup，不 start_battle）。
## 理由：start_battle/begin_first_turn 会在 turn_start 白送 1 点国情值，
## 且第一回合 first_move 那一方抽牌会被 _draw_into 的「首回合不抽」规则吃掉，
## 两件事都会让断言变成「看运气」。这里手动 charge_event 打点，变量完全可控。

var failures: int = 0
var checks: int = 0

## 全绿时应执行的检查项数（少执行一条也算红，防「静默跳过」）。
const EXPECTED_CHECKS := 42

const DATA_LOADER := preload("res://src/core/data_loader.gd")
const REACTION_TABLE := preload("res://src/core/reaction_table.gd")
const BATTLE_SCRIPT := preload("res://src/core/battle.gd")


func _initialize() -> void:
	print("========== nation payoff (consumable) test ==========")

	_test_fresh_battle()
	_test_affordable_after_charge()
	_test_charged_without_spend_has_no_effect()
	_test_spend_three()
	_test_times_after_spend()
	_test_insufficient()
	_test_bad_threshold()
	_test_repeat_spend()
	_test_charge_cap()
	_test_spend_six()
	_test_state_matches_options()
	_test_no_nation()
	_test_ai_contract_and_auto()
	_test_inazuma_damage()
	_test_mondstadt_draw()

	if checks != EXPECTED_CHECKS:
		printerr("  [FAIL] [COVERAGE] expected %d checks, ran %d (a section was skipped or the script aborted)" % [EXPECTED_CHECKS, checks])
		failures += 1

	print("---------------------------------------")
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, failures, EXPECTED_CHECKS])
	if failures == 0:
		print("PASS")
		quit(0)
		# quit() does not stop this function: without return the code below
		# would run quit(1) and turn a green run red (see nation_check.gd).
		return
	print("FAIL")
	quit(1)


# ---------------------------------------------------------------- 断言 / 夹具

func _check(condition: bool, message: String) -> void:
	checks += 1
	if condition:
		print("  [ok]   %s" % message)
	else:
		failures += 1
		printerr("  [FAIL] %s" % message)


func _check_eq(actual, expected, message: String) -> void:
	_check(actual == expected, "%s (expected %s, got %s)" % [message, str(expected), str(actual)])


## 造一局可控的 Battle：只 setup，不 start_battle。
##
## 为什么不 start：turn_start 会白送 1 点国情值（见文件头）。这里 charge 恒从 0 起，
## 断言才能写成精确值。nation 传 "" 表示不设国家（setup 后 nation_id 本来就是空）。
func _new_battle(nation: String) -> Battle:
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
	return b


## 手工造一个单位放到某条线的第一个空格。
## battle.setup() 之后 HQ 占着支援线 0 号格，写死下标会 place 失败而静默打空。
func _put(b, u: Unit, line: String) -> bool:
	for i in range(5):
		if b.board.unit_at(line, i) == null:
			return b.board.place(u, line, i)
	return false


func _unit(id: String, hp: int, atk: int, owner: String) -> Unit:
	var u := Unit.new()
	u.id = id
	u.display_name = id
	u.max_hp = hp
	u.hp = hp
	u.attack = atk
	u.base_attack = atk
	u.owner = owner
	u.unit_class = "infantry"
	return u


## 敌方全场（含总部）总血量。口径与 tools/nation_check.gd 的 _enemy_hp_total 一致：
## 不能盯着某个具体假人 —— enemy_unit 的目标由 _auto_target 决定（血最少优先）。
func _enemy_hp_total(b) -> int:
	var total := 0
	for l in ["enemy_support", "front", "player_support"]:
		for u in b.board.units_in(l):
			if u != null and u.owner == "enemy":
				total += int(u.hp)
	return total


## 某一档在 payoff_options 里的那一条（找不到返回 {}）。
func _opt(b, owner: String, threshold: int) -> Dictionary:
	for o in b.payoff_options(owner):
		if int(o.get("threshold", -1)) == threshold:
			return o
	return {}


# ---------------------------------------------------------------- [1] 新开局

func _test_fresh_battle() -> void:
	print("[1] fresh battle: charge is 0 and nothing is affordable")
	var b := _new_battle("mondstadt")
	# 新开局 0 点：消耗式国情值不再有「初始进度」。
	_check_eq(int(b.nation_charge["player"]), 0, "new battle starts at 0 charge")
	var opts: Array = b.payoff_options("player")
	# 蒙德有 3 / 6 两档；至少要有档位，否则「全部 affordable=false」是空断言。
	_check(opts.size() > 0, "mondstadt exposes at least one payoff option (got %d)" % opts.size())
	var all_unaffordable := true
	for o in opts:
		if bool(o.get("affordable", true)):
			all_unaffordable = false
	_check(all_unaffordable, "with 0 charge every option is unaffordable")


# ---------------------------------------------------------------- [2] 攒够 3 点

func _test_affordable_after_charge() -> void:
	print("[2] after 3 charge points the 3-threshold payoff becomes affordable")
	var b := _new_battle("mondstadt")
	# 蒙德 charge_rules: turn_start +1。amount=3 → +3。
	b.charge_event("player", "turn_start", 3)
	_check_eq(int(b.nation_charge["player"]), 3, "three turn_start events accumulate 3 points")
	_check(bool(_opt(b, "player", 3).get("affordable", false)), "3-point option is now affordable")
	# 6 点档还不能花：affordable 必须逐档独立判定，不能「有一点就全亮」。
	_check(not bool(_opt(b, "player", 6).get("affordable", true)), "6-point option is still unaffordable at 3 points")


# ---------------------------------------------------------------- [3] 核心回归

func _test_charged_without_spend_has_no_effect() -> void:
	print("[3] CORE REGRESSION: charging alone produces no effect at all")
	# 3a 蒙德：攒够 3 点但没花 → 不抽牌。
	var b := _new_battle("mondstadt")
	var hand0: int = (b.hand as Array).size()
	b.charge_event("player", "turn_start", 3)
	_check_eq(int(b.nation_charge["player"]), 3, "charge reached 3 but was not spent")
	# 旧版在这里会自动结算「疾风」（抽 1）。新版必须一点都不发生。
	_check(not (b.nation_claimed.get("player", []) as Array).has(3), "no payoff is recorded as claimed without use_nation_payoff")
	_check_eq((b.hand as Array).size(), hand0, "mondstadt hand size is unchanged by charging")
	# 3b 稻妻：攒够 3 点但没花 → 敌方不掉血（雷罚·壹 是伤害档）。
	var b2 := _new_battle("inazuma")
	var foe := _unit("foe_probe", 10, 2, "enemy")
	_check(_put(b2, foe, "enemy_support"), "probe enemy unit is placed on the board")
	var hp0 := _enemy_hp_total(b2)
	b2.charge_event("player", "turn_start", 3)
	_check_eq(_enemy_hp_total(b2), hp0, "inazuma enemy hp is unchanged by charging")


# ---------------------------------------------------------------- [4] 花 3 点

func _test_spend_three() -> void:
	print("[4] spending 3 points returns true and drops the charge by 3")
	var b := _new_battle("mondstadt")
	b.charge_event("player", "turn_start", 3)
	var before: int = int(b.nation_charge["player"])
	_check(b.use_nation_payoff("player", 3), "use_nation_payoff(3) returns true when affordable")
	_check_eq(int(b.nation_charge["player"]), before - 3, "charge falls back by exactly 3")


# ---------------------------------------------------------------- [5] times

func _test_times_after_spend() -> void:
	print("[5] after the first spend the option reports times = 1")
	var b := _new_battle("mondstadt")
	b.charge_event("player", "turn_start", 3)
	b.use_nation_payoff("player", 3)
	_check_eq(int(_opt(b, "player", 3).get("times", -1)), 1, "3-point option has times = 1 after one spend")


# ---------------------------------------------------------------- [6] 点数不足

func _test_insufficient() -> void:
	print("[6] spending with too few points fails and changes nothing")
	var b := _new_battle("mondstadt")
	# 攒 3 点、花 3 点 → 剩 0。再花 3 点必须被拒。
	b.charge_event("player", "turn_start", 3)
	b.use_nation_payoff("player", 3)
	var before: int = int(b.nation_charge["player"])
	_check(not b.use_nation_payoff("player", 3), "use_nation_payoff(3) is rejected at 0 points")
	_check_eq(int(b.nation_charge["player"]), before, "rejected spend does not touch the charge")


# ---------------------------------------------------------------- [7] 阈值不存在

func _test_bad_threshold() -> void:
	print("[7] spending on a threshold that does not exist fails and changes nothing")
	var b := _new_battle("inazuma")
	b.charge_event("player", "turn_start", 3)
	var before: int = int(b.nation_charge["player"])
	# 999 既超过 max_charge 也不是任何档位。
	_check(not b.use_nation_payoff("player", 999), "use_nation_payoff(999) returns false")
	_check_eq(int(b.nation_charge["player"]), before, "invalid-threshold spend does not touch the charge")
	# 更强的版本：枫丹档位是 3 / 4 / 6，5 点「够花但不是档位」。
	# 这条能抓到「只判 cur >= threshold、不查档位是否存在」的实现。
	var b2 := _new_battle("fontaine")
	b2.charge_event("player", "turn_start", 5)
	var before2: int = int(b2.nation_charge["player"])
	_check(not b2.use_nation_payoff("player", 5), "fontaine: 5 points is affordable but is not a real threshold")
	_check_eq(int(b2.nation_charge["player"]), before2, "gap-threshold spend does not touch the charge")


# ---------------------------------------------------------------- [8] 重复花

func _test_repeat_spend() -> void:
	print("[8] consumable payoffs can be bought again (not once per game)")
	var b := _new_battle("mondstadt")
	b.charge_event("player", "turn_start", 3)
	b.use_nation_payoff("player", 3)
	# 重新攒到 3 点。
	b.charge_event("player", "turn_start", 3)
	_check_eq(int(b.nation_charge["player"]), 3, "charge refilled to 3 after the first spend")
	_check(b.use_nation_payoff("player", 3), "the same 3-point payoff can be bought a second time")
	_check_eq(int(_opt(b, "player", 3).get("times", -1)), 2, "times becomes 2 after the second spend")


# ---------------------------------------------------------------- [9] 上限

func _test_charge_cap() -> void:
	print("[9] charge is clamped at max_charge (no overflow)")
	var b := _new_battle("mondstadt")
	b.charge_event("player", "turn_start", 99)
	var maxc := int(b.nation_state("player").get("max", 0))
	_check_eq(int(b.nation_charge["player"]), maxc, "amount=99 clamps to max_charge (not overflow)")
	_check_eq(maxc, 6, "max_charge for mondstadt is the expected 6")
	# 卡满之后 6 点档必须可花（否则上限就只是显示数字）。
	_check(bool(_opt(b, "player", 6).get("affordable", false)), "6-point option is affordable at full charge")


# ---------------------------------------------------------------- [10] 花 6 点

func _test_spend_six() -> void:
	print("[10] spending 6 points leaves 0 charge")
	var b := _new_battle("mondstadt")
	b.charge_event("player", "turn_start", 6)
	_check(b.use_nation_payoff("player", 6), "use_nation_payoff(6) succeeds at 6 points")
	_check_eq(int(b.nation_charge["player"]), 0, "charge is exactly 0 after spending 6")


# ---------------------------------------------------------------- [11] state 一致性

func _test_state_matches_options() -> void:
	print("[11] nation_state().payoffs matches payoff_options() exactly")
	var b := _new_battle("mondstadt")
	b.charge_event("player", "turn_start", 4)
	b.use_nation_payoff("player", 3)
	# UI 只读 nation_state()，它必须与裁决用的 payoff_options() 同源同内容，
	# 否则会出现「按钮亮着但点了没反应」。
	var from_state: Array = b.nation_state("player").get("payoffs", [])
	var from_api: Array = b.payoff_options("player")
	_check(from_state == from_api, "state payoffs == payoff_options (state %s / api %s)" % [str(from_state), str(from_api)])


# ---------------------------------------------------------------- [12] 没设国家

func _test_no_nation() -> void:
	print("[12] a battle without a nation exposes nothing and refuses to spend")
	var b := _new_battle("")
	_check_eq((b.payoff_options("player") as Array).size(), 0, "payoff_options is empty without a nation")
	_check(not b.use_nation_payoff("player", 3), "use_nation_payoff returns false without a nation")


# ---------------------------------------------------------------- [13] AI

func _test_ai_contract_and_auto() -> void:
	print("[13] AI contract: payoff phase exists, is capped, and the AI actually spends")
	# 契约部分（稳定）：AI 必须有一个 payoff 阶段、上限 2 次、计数账本存在。
	# 这些是「AI 会不会花」的结构性前提，不依赖随机牌局。
	_check_eq(int(Battle.AI_HARD_CAPS.get("payoffs", -1)), 2, "AI_HARD_CAPS has payoffs == 2")
	_check(Battle.AI_PHASES.has("payoff"), "AI_PHASES contains the payoff phase")
	# 阶段顺序：payoff 必须在 hq_skill 之后、skill 之前（否则 AI 会在技能前把钱花光）。
	_check(Battle.AI_PHASES.find("payoff") > Battle.AI_PHASES.find("hq_skill")
		and Battle.AI_PHASES.find("payoff") < Battle.AI_PHASES.find("skill"),
		"payoff sits between hq_skill and skill")
	var probe := _new_battle("mondstadt")
	_check((probe.ai_usage() as Dictionary).has("payoffs"), "ai_usage() exposes a payoffs counter")
	# 整局验证（较慢，约 1-2 秒）：双方 AI 跑真实牌局，至少某一方真的花过国情值。
	# 若这里偶发不稳定，降级为上面的契约断言 —— 见文件头说明。
	var b := _new_battle("mondstadt")
	var result := b.run_auto(40)
	var claimed_p: int = (b.nation_claimed.get("player", []) as Array).size()
	var claimed_e: int = (b.nation_claimed.get("enemy", []) as Array).size()
	print("       run_auto: outcome=%s turn=%d claimed(player=%d enemy=%d) charge(player=%d enemy=%d)" % [
		result, b.turn, claimed_p, claimed_e,
		int(b.nation_charge.get("player", 0)), int(b.nation_charge.get("enemy", 0))])
	_check(result in ["WIN", "LOSE", "RUNNING"], "run_auto finishes with a sane outcome")
	_check(claimed_p + claimed_e > 0, "at least one AI side spent nation charge during a full auto game")


# ---------------------------------------------------------------- [14] 稻妻伤害

func _test_inazuma_damage() -> void:
	print("[14] inazuma: spending 3 damages an enemy unit")
	var b := _new_battle("inazuma")
	var foe := _unit("foe_target", 10, 2, "enemy")
	_check(_put(b, foe, "enemy_support"), "enemy target is placed on the board")
	var hp0 := _enemy_hp_total(b)
	b.charge_event("player", "turn_start", 3)
	_check(b.use_nation_payoff("player", 3), "inazuma 3-point payoff is spent")
	var hp1 := _enemy_hp_total(b)
	# 口径：敌方全场总血量下降（目标由 _auto_target 选，不能盯着某个假人）。
	_check(hp1 < hp0, "inazuma payoff dealt damage (enemy total hp %d -> %d)" % [hp0, hp1])


# ---------------------------------------------------------------- [15] 蒙德抽牌

func _test_mondstadt_draw() -> void:
	print("[15] mondstadt: spending 3 draws a card (疾风)")
	var b := _new_battle("mondstadt")
	var hand0: int = (b.hand as Array).size()
	b.charge_event("player", "turn_start", 3)
	_check(b.use_nation_payoff("player", 3), "mondstadt 3-point payoff is spent")
	_check((b.hand as Array).size() > hand0,
		"mondstadt payoff drew a card (hand %d -> %d)" % [hand0, (b.hand as Array).size()])
