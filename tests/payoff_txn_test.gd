extends "res://tests/lib/test_base.gd"
## 国情值 payoff「显式事务」验收测试（第二十七轮）
##
## 运行：
##   ... --headless --path . --script res://tests/payoff_txn_test.gd
##
## 被测对象：src/core/nation_rules.gd 的 use_nation_payoff / charge_event 事务化。
## 锁定以下契约：
##   [A] 成功路径：charge 按阈值扣减、claimed 按花费顺序追加（可重复、不乱序）；
##       成功时 _payoff_depth 归零、暂存帧栈清空。
##   [B] 失败路径：charge / claimed（含多次已领的顺序）/ _payoff_depth / 暂存帧
##       与进入前逐项相等；调用前持有的 claimed 数组别名看到的内容也必须复原；
##       既有契约「失败仍保留战报（无法定罪）」不回收。
##   [C] 连续两次失败后账本仍完好，立案后同一档位照样能成功。
##   [D] 暂存再落地（成功）：payoff 结算期间 effect 自己打的 charge_event 先暂存，
##       commit 后按原顺序落地，并且和「立即加」一样受 max_charge 夹紧。
##   [E] 暂存丢弃（失败）：主效果失败、追加效果（also）仍执行并打出 charge_event，
##       rollback 时连暂存帧整帧丢弃 —— 包括另一方（enemy）在此期间涨的点。
##       这一条能区分「真暂存」和「先直接加、失败再扣回」：后者会漏掉另一方的涨点。
##   [F] 暂存再落地（成功·另一方）：同一个探针在成功时把暂存的 +3 正确落进对方 charge。
##
## 说明：本文件用 _new_battle()（只 setup，不 start_battle），与 nation_payoff_test 相同，
## 手动 charge_event 打点，变量完全可控。[D]/[E]/[F] 只在本局 Battle 自己的 NationTable
## 上临时追加规则/payoff（DataLoader.load_json 每次返回新解析的字典，不污染别的对局，也不改数据文件）。


## 全绿时应执行的检查项数（少执行一条也算红，防「静默跳过」）。
const EXPECTED_CHECKS := 74

const DATA_LOADER := preload("res://src/core/data_loader.gd")
const REACTION_TABLE := preload("res://src/core/reaction_table.gd")
const BATTLE_SCRIPT := preload("res://src/core/battle.gd")


func _initialize() -> void:
	print("========== nation payoff txn test ==========")

	_test_success_ledger()
	_test_failure_exact_rollback()
	_test_two_failures_then_success()
	_test_staged_gain_commits_on_success()
	_test_failed_payoff_discards_staged_gains()
	_test_staged_gain_commits_for_other_side()

	_finish()


# ---------------------------------------------------------------- 断言 / 夹具

## 造一局可控的 Battle：只 setup，不 start_battle（与 nation_payoff_test 同口径）。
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


## 放到某条线的第一个空格（HQ 占着支援线 0 号格）。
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


## 逐项比较两个数组（顺序敏感）。
func _same_list(a: Array, c: Array) -> bool:
	if a.size() != c.size():
		return false
	for i in range(a.size()):
		if a[i] != c[i]:
			return false
	return true


## 某一档在 payoff_options 里的那一条（找不到返回 {}）。
func _opt(b, owner: String, threshold: int) -> Dictionary:
	for o in b.payoff_options(owner):
		if int(o.get("threshold", -1)) == threshold:
			return o
	return {}


func _pending_frames(b) -> int:
	return (b._nation._payoff_frames as Array).size()


# ---------------------------------------------------------------- [A] 成功路径账本

func _test_success_ledger() -> void:
	print("[A] success: charge deducted by threshold, claimed appended in spend order")
	var b := _new_battle("fontaine")
	b.charge_event("player", "turn_start", 6)
	_check_eq(int(b.nation_charge["player"]), 6, "setup: charge reaches 6")
	_check(b.use_nation_payoff("player", 3), "3-point payoff succeeds")
	_check_eq(int(b.nation_charge["player"]), 3, "charge 6 -> 3 after spending 3")
	_check(_same_list(b.nation_claimed["player"], [3]), "claimed == [3] after first spend")
	_check_eq(int(b._payoff_depth), 0, "success: _payoff_depth is 0")
	_check_eq(_pending_frames(b), 0, "success: pending frame stack is empty")
	# 再攒回 6 点，花 6 点档
	b.charge_event("player", "turn_start", 3)
	_check_eq(int(b.nation_charge["player"]), 6, "setup: charge refilled 3 -> 6")
	_check(b.use_nation_payoff("player", 6), "6-point payoff succeeds")
	_check_eq(int(b.nation_charge["player"]), 0, "charge 6 -> 0 after spending 6")
	_check(_same_list(b.nation_claimed["player"], [3, 6]), "claimed == [3, 6] in spend order")
	# 同一档位可重复花，claimed 保留重复项且顺序不变
	b.charge_event("player", "turn_start", 3)
	_check(b.use_nation_payoff("player", 3), "3-point payoff succeeds again")
	_check_eq(int(b.nation_charge["player"]), 0, "charge 3 -> 0 after the third spend")
	_check(_same_list(b.nation_claimed["player"], [3, 6, 3]), "claimed == [3, 6, 3] (duplicates kept, order kept)")
	_check_eq(int(b._payoff_depth), 0, "success: _payoff_depth still 0")
	_check_eq(_pending_frames(b), 0, "success: pending frame stack still empty")


# ---------------------------------------------------------------- [B] 失败 = 精确回滚

func _test_failure_exact_rollback() -> void:
	print("[B] failure: charge / claimed / depth / pending restored exactly (with prior claims)")
	var b := _new_battle("fontaine")
	# 用真实成功花费先攒出多条已领记录 [3, 6, 3]（不直接改账本）。
	b.charge_event("player", "turn_start", 6)
	_check(b.use_nation_payoff("player", 3), "seed: spend 3 succeeds")
	b.charge_event("player", "turn_start", 3)
	_check(b.use_nation_payoff("player", 6), "seed: spend 6 succeeds")
	b.charge_event("player", "turn_start", 3)
	_check(b.use_nation_payoff("player", 3), "seed: spend 3 again succeeds")
	_check(_same_list(b.nation_claimed["player"], [3, 6, 3]), "seed: claimed == [3, 6, 3]")
	# 攒到 5 点；枫丹 4 点档「有罪判决」在场上没有已立案敌人时必然失败（返回 false）。
	b.charge_event("player", "turn_start", 5)
	var claimed_alias: Array = b.nation_claimed["player"]  # 调用前就持有的别名，验证原地复原
	var charge_before: int = int(b.nation_charge["player"])
	var enemy_charge_before: int = int(b.nation_charge["enemy"])
	var claimed_before: Array = claimed_alias.duplicate()
	_check_eq(charge_before, 5, "pre-entry: charge == 5")
	_check(not b.use_nation_payoff("player", 4), "fontaine 4-point verdict fails without a marked enemy")
	_check_eq(int(b.nation_charge["player"]), charge_before, "failed txn: payer charge identical to pre-entry")
	_check_eq(int(b.nation_charge["enemy"]), enemy_charge_before, "failed txn: other side charge untouched")
	_check(_same_list(claimed_alias, claimed_before), "failed txn: claimed alias sees the pre-entry items (in-place restore)")
	_check(_same_list(b.nation_claimed["player"], claimed_before), "failed txn: claimed in ledger identical item-by-item")
	_check_eq(int(b._payoff_depth), 0, "failed txn: _payoff_depth is 0")
	_check_eq(_pending_frames(b), 0, "failed txn: pending frame stack is empty")
	_check_eq(int(_opt(b, "player", 4).get("times", -1)), 0, "failed txn: option 4 still reports times = 0")
	_check(b.get_log().find("无法定罪") >= 0, "failed txn: battle log still keeps its '无法定罪' line (existing contract)")


# ---------------------------------------------------------------- [C] 两次失败 → 仍能成功

func _test_two_failures_then_success() -> void:
	print("[C] two failures in a row leave state intact; a later legal attempt still succeeds")
	var b := _new_battle("fontaine")
	b.charge_event("player", "turn_start", 6)
	var charge_before: int = int(b.nation_charge["player"])
	var claimed_before: Array = (b.nation_claimed["player"] as Array).duplicate()
	_check(not b.use_nation_payoff("player", 4), "1st failed verdict returns false")
	_check_eq(int(b.nation_charge["player"]), charge_before, "after 1st failure: charge unchanged")
	_check(_same_list(b.nation_claimed["player"], claimed_before), "after 1st failure: claimed unchanged")
	_check_eq(int(b._payoff_depth), 0, "after 1st failure: depth 0")
	_check(not b.use_nation_payoff("player", 4), "2nd failed verdict returns false")
	_check_eq(int(b.nation_charge["player"]), charge_before, "after 2nd failure: charge unchanged")
	_check(_same_list(b.nation_claimed["player"], claimed_before), "after 2nd failure: claimed unchanged")
	_check_eq(int(b._payoff_depth), 0, "after 2nd failure: depth 0")
	_check_eq(_pending_frames(b), 0, "after 2 failures: pending frame stack still empty")
	# 立案后同一档位应当成功（证明失败没有留下阻塞后续调用的残状态）。
	var foe := _unit("foe_marked", 20, 2, "enemy")
	foe.marked = 1
	_check(_put(b, foe, "enemy_support"), "probe enemy is placed and marked")
	_check(b.use_nation_payoff("player", 4), "the same 4-point verdict succeeds once a marked enemy exists")
	_check_eq(int(b.nation_charge["player"]), charge_before - 4, "after success: charge is deducted by exactly 4")
	_check(_same_list(b.nation_claimed["player"], [4]), "after success: claimed == [4] (no leftovers from the 2 rollbacks)")
	_check(foe.hp < 20, "after success: the marked enemy actually took damage")
	_check_eq(int(b._payoff_depth), 0, "after success: depth 0")
	_check_eq(_pending_frames(b), 0, "after success: pending frame stack empty")


# ---------------------------------------------------------------- [D] 暂存 → commit 落地（本方案）

func _test_staged_gain_commits_on_success() -> void:
	print("[D] staged charge_event gain during a successful payoff is committed in order (with max clamp)")
	# 须弥 6 点档「智慧之冠」= draw 1 + also ramp 1；ramp 分支固定会 charge_event(owner, "ramp")。
	# 给本局须弥的表临时加一条 ramp 涨点规则，即可在现成 payoff 上触发「结算期间自己涨点」。
	var b := _new_battle("sumeru")
	var nat: Dictionary = b.nation_table.get_nation("sumeru")
	(nat["charge_rules"] as Array).append({"event": "ramp", "value": 1})
	b.charge_event("player", "turn_start", 6)
	var hand0: int = (b.hand as Array).size()
	var energy0: int = int(b.energy)
	_check(b.use_nation_payoff("player", 6), "sumeru 6-point payoff succeeds")
	_check_eq(int(b.nation_charge["player"]), 1, "staged +1 ramp gain lands after commit: 6 - 6 + 1 == 1")
	_check(_same_list(b.nation_claimed["player"], [6]), "claimed records 6 once")
	_check_eq((b.hand as Array).size(), hand0 + 1, "payoff still drew its card")
	_check_eq(int(b.energy), energy0 + 1, "ramp still gained 1 energy")
	_check_eq(int(b._payoff_depth), 0, "depth is 0 after commit")
	_check_eq(_pending_frames(b), 0, "pending frame stack is empty after commit")
	# 夹紧：暂存 +99，commit 时按 charge_event 的 clampi(..., 0, max_charge=6) 落地，不能溢出。
	var b2 := _new_battle("sumeru")
	var nat2: Dictionary = b2.nation_table.get_nation("sumeru")
	(nat2["charge_rules"] as Array).append({"event": "ramp", "value": 99})
	b2.charge_event("player", "turn_start", 6)
	_check(b2.use_nation_payoff("player", 6), "clamp fixture: payoff succeeds")
	_check_eq(int(b2.nation_charge["player"]), 6, "staged +99 is clamped to max_charge on commit (0 + 99 -> 6)")
	_check_eq(int(b2._payoff_depth), 0, "clamp fixture: depth 0")
	_check_eq(_pending_frames(b2), 0, "clamp fixture: pending frame stack empty")


# ---------------------------------------------------------------- [E] 失败：追加效果已涨点 → 暂存帧整帧丢弃
# ---------------------------------------------------------------- 自定义探针 fixture（只改本局表）

## 在 b 的（本局私有）枫丹表上装一个事务探针：
##   · 涨点规则：survive +3（任何单位受伤害但存活 → charge_event(unit.owner, "survive")）
##   · 5 点档测试 payoff：主效果 swap_hand（玩家空手时返回 false）
##     + also damage 1 enemy_unit（_apply_effect_on_targets 的既有语义：主效果 false 也会执行 also）
## 结果：主效果失败（→ 应当 rollback），但 also 真打了探针 1 血并让它存活
##       → _note_damaged → charge_event("enemy", "survive") 发生在这笔失败事务的结算期间。
func _install_txn_probe(b) -> void:
	var nat: Dictionary = b.nation_table.get_nation("fontaine")
	(nat["charge_rules"] as Array).append({"event": "survive", "value": 3})
	(nat["payoffs"] as Array).append({
		"threshold": 5,
		"name": "事务探针",
		"effect": {"kind": "swap_hand", "scope": "self"},
		"also": [{"kind": "damage", "value": 1, "scope": "enemy_unit"}],
	})


func _test_failed_payoff_discards_staged_gains() -> void:
	print("[E] failed payoff discards staged gains recorded during its effect (incl. the other side)")
	var b := _new_battle("fontaine")
	_install_txn_probe(b)
	var probe := _unit("probe_survive", 10, 1, "enemy")
	_check(_put(b, probe, "enemy_support"), "probe enemy is on the board")
	b.charge_event("player", "turn_start", 5)
	var charge_p0: int = int(b.nation_charge["player"])
	var charge_e0: int = int(b.nation_charge["enemy"])
	var claimed0: Array = (b.nation_claimed["player"] as Array).duplicate()
	var hp0: int = probe.hp
	_check_eq(charge_p0, 5, "pre-entry: payer charge == 5")
	_check_eq(charge_e0, 0, "pre-entry: other side charge == 0")
	_check(not b.use_nation_payoff("player", 5), "payoff whose primary effect fails returns false")
	_check_eq(probe.hp, hp0 - 1, "its 'also' effect really ran: probe took 1 damage and survived")
	_check_eq(int(b.nation_charge["player"]), charge_p0, "failed txn: payer charge restored to 5")
	_check_eq(int(b.nation_charge["enemy"]), charge_e0, "failed txn: other side's staged survive +3 was discarded (not committed)")
	_check(_same_list(b.nation_claimed["player"], claimed0), "failed txn: payer claimed unchanged")
	_check_eq(int(b._payoff_depth), 0, "failed txn: depth is 0")
	_check_eq(_pending_frames(b), 0, "failed txn: pending frame stack is empty")


# ---------------------------------------------------------------- [F] 同一探针：成功 → commit 把暂存的对方涨点落地

func _test_staged_gain_commits_for_other_side() -> void:
	print("[F] successful payoff commits staged gains recorded for the other side during its effect")
	var b := _new_battle("fontaine")
	_install_txn_probe(b)
	var probe := _unit("probe_survive2", 10, 1, "enemy")
	_check(_put(b, probe, "enemy_support"), "probe enemy is on the board")
	b.charge_event("player", "turn_start", 5)
	# 给玩家一张手牌，让主效果 swap_hand 能成立（弃 1 抽 1 → 返回 true）。
	var card: Card = DATA_LOADER.load_cards()[0]
	b.hand.append(card)
	var charge_e0: int = int(b.nation_charge["enemy"])
	var hp0: int = probe.hp
	_check(b.use_nation_payoff("player", 5), "the same payoff succeeds once its primary effect can resolve")
	_check_eq(probe.hp, hp0 - 1, "also effect hit the probe and it survived")
	_check_eq(int(b.nation_charge["player"]), 0, "payer charge deducted by 5 on commit (5 - 5 == 0)")
	_check_eq(int(b.nation_charge["enemy"]), charge_e0 + 3, "other side's staged survive +3 landed on commit")
	_check(_same_list(b.nation_claimed["player"], [5]), "claimed == [5] after the successful commit")
	_check_eq(int(b._payoff_depth), 0, "depth is 0 after success")
	_check_eq(_pending_frames(b), 0, "pending frame stack is empty after success")
