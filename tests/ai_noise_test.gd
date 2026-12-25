extends "res://tests/lib/test_base.gd"
## 第三十三轮：AI 拟人扰动 ai_noise 验收测试
##
## 运行：
##   ... --headless --path . --script res://tests/ai_noise_test.gd
##
## 被测对象：
##   · src/core/battle.gd    `var ai_noise: float = 0.0`
##   · src/core/ai_rules.gd  `_ai_do()` 里的打岔 + `_ai_noise_inject()` / `_ai_noise_swap_attack()`
##   · tools/balance_sim.gd  `--noise P`（静态接线检查）
##
## 契约（noise=0 必须与旧行为逐位一致，是整份文件最重的一条）：
##   [1] 不设置 / 显式 0.0：不创建也不消耗噪声 RNG；同 seed 跑两遍 + 默认对照 = 逐位一致
##       （指纹含 outcome / turn / first_move / 动作流水 / 战报）。
##   [2] noise=1.0（标准开局，场上没有可攻击的己方单位；见报告「边界」）：
##       AI 一步动作都不做 —— ai_usage 全 0、ai_action_log 空、连代理都没调过；
##       但回合照常推进，run_auto 正常结束（收尾/疲劳照旧），不卡死。
##   [3] noise=0.3：同 seed 两次结果逐位一致（可复现）；与 noise=0 有差异；
##       同一个 Battle 对象再次 setup 时噪声 RNG 会按重建的 AIBrain 换新并重新播种。
##   [4] 6 个 seed 各跑 noise=0 与 0.4：不是每次都一样（有 seed 的 outcome/turn 改变；
##       把动作流水算进指纹则全部不同；0.4 各 seed 的结果也不全相同）。
##   [5] 打岔分支白盒：只有 attack 能「换一个操作」；换出来的 (attacker, target) 必须是
##       己方非 HQ 存活单位 × legal_attacks 里的活目标、不是攻击者自己、不同于原组合；
##       _failed_attackers 里的攻击手不进候选池；阵亡单位不进；换不了 → 空（退回「不做了」）。
##   [6] 概率分支（固定种子下的频率带，结果确定、不是随机 flaky）：
##       ai_noise=1.0 → 约 1/2 换操作、1/2 不做了、0 原样；
##       ai_noise=0.5 → 约 1/4 不做了、1/4 换操作、1/2 原样。
##   [7] tools/balance_sim.gd 的 --noise 接线（源码静态断言：解析默认 "0"、setup 后赋值、头行打印）。

## 全绿时应执行的检查项数（少执行一条也算红）。
const EXPECTED_CHECKS := 27

var table: ReactionTable

## seed → {"fp": 完整指纹, "outcome": String, "turn": int}，只缓存 noise=0 的基线，避免重复跑。
var _zero_cache: Dictionary = {}


func _initialize() -> void:
	print("========== 第三十三轮 AI 拟人扰动 ai_noise 测试 ==========")
	table = ReactionTable.new()
	if not table.load_from_file("res://data/tables/reactions.json"):
		printerr("  [FAIL] 反应表加载失败")
		_finish()
		return
	_test_default_and_zero()
	_test_noise_one_noop()
	_test_noise_03_reproducible_and_differs()
	_test_multi_seed_noise_04()
	_test_swap_branch_whitebox()
	_test_probability_branches()
	_test_balance_sim_wiring()
	_finish()


# ---------------------------------------------------------------- 造物

func _unit_card(id: String, cost: int, attack: int, defense: int) -> Card:
	return Card.from_dict({
		"id": id, "name": id, "type": "unit", "cost": cost,
		"element": Element.NONE, "attack": attack, "defense": defense,
	})


## 与 tests/ui_ai_step_test.gd:_unit_deck() 逐字一致（16 张纯单位牌组；基线表就是用它抓的）。
## 用纯单位牌组是为了不依赖指令/场地/反制数据，且每局 16 回合左右、跑得快。
func _unit_deck() -> Array[Card]:
	var out: Array[Card] = []
	for i in range(4):
		out.append(_unit_card("footman", 1, 1, 2))
		out.append(_unit_card("archer", 2, 2, 1))
		out.append(_unit_card("fire_mage", 3, 2, 3))
		out.append(_unit_card("tank", 4, 4, 5))
	return out


func _mk_player() -> Unit:
	return Unit.from_dict({ "id": "player", "name": "旅行者", "hp": 60 })


func _mk_enemies() -> Array[Unit]:
	var enemy := Unit.from_dict({ "id": "enemy", "name": "训练假人", "hp": 9999 })
	var enemies: Array[Unit] = [enemy]
	return enemies


func _new_battle(seed_value: int = 20261201) -> Battle:
	var b := Battle.new()
	b.setup(_mk_player(), _mk_enemies(), _unit_deck(), table, seed_value)
	return b


func _run(seed_value: int, noise: float, max_turns: int = 30) -> Battle:
	var b := _new_battle(seed_value)
	b.ai_noise = noise
	b.run_auto(max_turns)
	return b


## 「逐位一致」用的完整指纹：winner / turn 之外，把先手、回合计数、代理调用数、
## 成功动作流水、战报行都算进去（比只比 winner/turn 更严）。
func _fingerprint(b: Battle) -> String:
	return "outcome=%s turn=%d first=%s serial=%d calls=%d rejects=%d usage=%s actions=%d action_log=%s log=%s" % [
		b.outcome(), b.turn, b.first_move, b.turn_serial, b._ai_agent_calls, b._ai_agent_rejects,
		str(b.ai_usage()), b.ai_action_log.size(), str(b.ai_action_log), str(b.log_lines)]


func _store_zero(seed_value: int, b: Battle) -> void:
	_zero_cache[seed_value] = {"fp": _fingerprint(b), "outcome": b.outcome(), "turn": b.turn}


## noise=0 基线（缓存；没跑过就现跑一局）。
func _zero_fp(seed_value: int) -> String:
	if not _zero_cache.has(seed_value):
		_store_zero(seed_value, _run(seed_value, 0.0))
	return str(_zero_cache[seed_value]["fp"])


# ---------------------------------------------------------------- [1] 默认 / 0.0 逐位一致

func _test_default_and_zero() -> void:
	print("[1] noise=0：默认 == 显式 0.0（同 seed 跑两遍）逐位一致，且不碰噪声 RNG")
	var probe := _new_battle(20261201)
	_check(probe.ai_noise == 0.0, "[1] 新建 Battle 的 ai_noise 默认为 0.0（实际 %s）" % str(probe.ai_noise))
	var seeds: Array[int] = [20261201, 20261205]
	var last_zero: Battle = null
	for s in seeds:
		var b_unset := _new_battle(s)          # 完全不设置 ai_noise（吃默认值）
		b_unset.run_auto(30)
		var b_zero := _run(s, 0.0)             # 显式 0.0 · 第一遍
		var b_zero2 := _run(s, 0.0)            # 显式 0.0 · 第二遍
		var f_unset := _fingerprint(b_unset)
		var same := f_unset == _fingerprint(b_zero) and f_unset == _fingerprint(b_zero2)
		_check(same, "[1] seed %d：不设置 == 显式 0.0 跑两遍，逐位一致（%s/%d 回合）" % [s, b_unset.outcome(), b_unset.turn])
		_store_zero(s, b_unset)
		last_zero = b_zero
	_check(last_zero._ai_rules._noise_rng == null,
		"[1] noise=0 时噪声 RNG 根本没被创建/消耗（_noise_rng 仍为 null）")


# ---------------------------------------------------------------- [2] noise=1.0 全不做

func _test_noise_one_noop() -> void:
	print("[2] noise=1.0：AI 一步动作都不做，但回合照常推进、run_auto 正常结束")
	var b := _new_battle(20261201)
	b.ai_noise = 1.0
	var t0 := Time.get_ticks_msec()
	var result: String = b.run_auto(30)
	var ms := Time.get_ticks_msec() - t0
	_check(result in ["WIN", "LOSE", "RUNNING"], "[2] run_auto 正常返回终局标签（实际 %s）" % result)
	_check(b.turn > 1, "[2] 回合仍能推进（turn=1 → %d，turn_serial=%d）" % [b.turn, b.turn_serial])
	_check(b.is_over() or b.turn >= 30, "[2] run_auto 正常收敛：已分胜负或打满窗口（is_over=%s turn=%d）" % [str(b.is_over()), b.turn])
	var usage: Dictionary = b.ai_usage()
	var usage_all_zero: bool = usage.size() > 0
	for k in usage.keys():
		if int(usage[k]) != 0:
			usage_all_zero = false
	_check(usage_all_zero, "[2] ai_usage() 全 0（实际 %s）" % str(usage))
	_check(b.ai_action_log.is_empty() and b.ai_rejected.is_empty() and b._ai_agent_calls == 0,
		"[2] ai_action_log 空 / ai_rejected 空 / 代理调用 0（实际 %d 条 / %d 条 / %d 次）" % [
			b.ai_action_log.size(), b.ai_rejected.size(), b._ai_agent_calls])
	_check(ms < 15000, "[2] 不卡死（noise=1.0 的 run_auto(30) 用时 %d ms）" % ms)


# ---------------------------------------------------------------- [3] 0.3 可复现 + 有差异

func _test_noise_03_reproducible_and_differs() -> void:
	print("[3] noise=0.3：同 seed 两次逐位一致（可复现），且与 noise=0 有差异")
	var seeds: Array[int] = [20261201, 20261205, 20261208]
	var repro_bad: Array[int] = []
	var same_as_zero: Array[int] = []
	for s in seeds:
		var zfp := _zero_fp(s)
		var zd: Dictionary = _zero_cache[s]
		var a := _run(s, 0.3)
		var c := _run(s, 0.3)
		if _fingerprint(a) != _fingerprint(c):
			repro_bad.append(s)
		if _fingerprint(a) == zfp:
			same_as_zero.append(s)
		print("  [info] seed %d：noise=0.3 → %s/%d 回合/%d 个动作；noise=0 → %s/%d 回合" % [
			s, a.outcome(), a.turn, a.ai_action_log.size(), str(zd["outcome"]), int(zd["turn"])])
	_check(repro_bad.is_empty(), "[3] noise=0.3 同 seed 跑两次逐位一致（不一致的 seed：%s）" % str(repro_bad))
	_check(same_as_zero.is_empty(), "[3] noise=0.3 与 noise=0 结果有差异（与基线相同的 seed：%s）" % str(same_as_zero))

	# 噪声 RNG 按局播种：同一个 Battle 对象再次 setup → AIBrain 重建 → 噪声 RNG 换新并按
	# b.ai_seed + 固定盐重新播种（state 与一个全新同种子 RNG 相同）；同一局内反复取不重播。
	var reuse := _new_battle(20261201)
	reuse.ai_noise = 0.3
	reuse.run_auto(30)
	var old_rng := reuse._ai_rules._noise_rng
	reuse.setup(_mk_player(), _mk_enemies(), _unit_deck(), table, 20261201)
	reuse.ai_noise = 0.3
	var nb := reuse._ai_brain_for()
	var fresh := RandomNumberGenerator.new()
	fresh.seed = (reuse.ai_seed * 2654435761 + 0x9E37) & 0x7FFFFFFFFFFFFFFF
	var r2 := reuse._ai_rules._ai_noise_rng_for(nb)
	var r3 := reuse._ai_rules._ai_noise_rng_for(nb)
	_check(old_rng != null and r2 != old_rng and r3 == r2 and r2.state == fresh.state,
		"[3] 同一 Battle 对象 setup 两次：噪声 RNG 换新并按 b.ai_seed+固定盐重新播种（state 与全新 RNG 一致，同局内不重播）")
	# 备注：不整局重放「复用同一个 Battle」——既有 setup() 本来就不复位 first_move 等全部状态，
	# 与本轮噪声无关；本文件的可复现性契约是「新开一局 + 同 seed + 同 noise」。


# ---------------------------------------------------------------- [4] 多个 seed × 0 / 0.4

func _test_multi_seed_noise_04() -> void:
	print("[4] 6 个 seed 各跑 noise=0 与 noise=0.4：不是每次都一样")
	var seeds: Array[int] = [20261201, 20261202, 20261203, 20261204, 20261205, 20261206]
	var wt_diff := 0
	var fp_diff := 0
	var distinct := {}
	var rows: Array[String] = []
	for s in seeds:
		var zfp := _zero_fp(s)
		var zd: Dictionary = _zero_cache[s]
		var a := _run(s, 0.4)
		var fa := _fingerprint(a)
		if a.outcome() != str(zd["outcome"]) or a.turn != int(zd["turn"]):
			wt_diff += 1
		if fa != zfp:
			fp_diff += 1
		distinct[fa] = true
		rows.append("%d: %s/%d→%s/%d" % [s, str(zd["outcome"]), int(zd["turn"]), a.outcome(), a.turn])
	print("  [info] noise=0 → noise=0.4：%s" % " | ".join(rows))
	_check(wt_diff >= 1, "[4] 6 个 seed 里 outcome/turn 改变的 seed 数 = %d/6（不是每次都一样）" % wt_diff)
	_check(fp_diff == seeds.size(), "[4] 连动作流水一起比：6 个 seed 全部与 noise=0 不同（实际 %d/6）" % fp_diff)
	_check(distinct.size() >= 2, "[4] noise=0.4 的结果不全是同一局（不同指纹 %d 种）" % distinct.size())


# ---------------------------------------------------------------- [5] 换操作白盒

func _mk_unit(id: String, owner: String, atk: int = 2, hp: int = 20) -> Unit:
	return Unit.from_dict({ "id": id, "name": id, "hp": hp, "attack": atk, "owner": owner })


## 摆一个两军对峙的棋盘（只用于白盒测候选池 / 合法性，不跑整局）：
##   · 前线是双方共用的同一条线（5 个座位）：p1/p2 在 1/2 号座，e1/e2 在 3/4 号座；同线不能互打。
##   · 我方：p1/p2 在前线（能打敌方支援线：HQ、e3、e4），p3/p4 在我方支援线（能打敌方前线：e1、e2）
##   · 敌方：e3/e4 在敌方支援线 1/2 号座，HQ 在敌方支援线 0 号座
## 返回 {"b": Battle, "p1": Unit, ...}。
func _new_attack_board(seed_value: int = 20261201) -> Dictionary:
	var b := _new_battle(seed_value)
	b.first_move = "player"
	b.start_battle()
	b.begin_first_turn()
	b.energy = 10
	b.enemy_energy = 10
	var p1 := _mk_unit("p1", "player")
	var p2 := _mk_unit("p2", "player")
	var p3 := _mk_unit("p3", "player")
	var p4 := _mk_unit("p4", "player")
	var e1 := _mk_unit("e1", "enemy")
	var e2 := _mk_unit("e2", "enemy")
	var e3 := _mk_unit("e3", "enemy")
	var e4 := _mk_unit("e4", "enemy")
	assert(b.board.place(p1, "front", 1), "fixture: place p1")
	assert(b.board.place(p2, "front", 2), "fixture: place p2")
	assert(b.board.place(p3, "player_support", 1), "fixture: place p3")
	assert(b.board.place(p4, "player_support", 2), "fixture: place p4")
	assert(b.board.place(e1, "front", 3), "fixture: place e1")
	assert(b.board.place(e2, "front", 4), "fixture: place e2")
	assert(b.board.place(e3, "enemy_support", 1), "fixture: place e3")
	assert(b.board.place(e4, "enemy_support", 2), "fixture: place e4")
	for u in [p1, p2, p3, p4, e1, e2, e3, e4]:
		u.reset_actions()
	return {"b": b, "p1": p1, "p2": p2, "p3": p3, "p4": p4, "e1": e1, "e2": e2, "e3": e3, "e4": e4}


func _test_swap_branch_whitebox() -> void:
	print("[5] 换一个操作（白盒）：只换 attack；合法、活着、非自己、不同于原动作；_failed_attackers 生效")
	var ctx := _new_attack_board(20261201)
	var b: Battle = ctx["b"]
	var p1: Unit = ctx["p1"]
	var p2: Unit = ctx["p2"]
	var p3: Unit = ctx["p3"]
	var p4: Unit = ctx["p4"]
	var e3: Unit = ctx["e3"]
	var brain := b._ai_brain_for()
	var rng := RandomNumberGenerator.new()
	rng.seed = 987654321
	# 原始动作：前线的 p1 打敌方支援线的 e3（合法）。更优的 HQ 不选，留给「别的候选」。
	var act := {"action": "attack", "attacker": p1, "target": e3}
	_check(b.legal_attacks(p1).has(e3) and brain.ordered_attack_candidates(b, p1, "player").has(e3),
		"[5] 前置：p1 能合法打到 e3（front → enemy_support）")

	var bad: Array[String] = []
	var seen := {}
	for i in range(80):
		var out: Dictionary = b._ai_rules._ai_noise_swap_attack(brain, "player", act, rng)
		if out.is_empty():
			bad.append("第 %d 次没换出来（候选池明明非空）" % i)
			continue
		var u: Unit = out.get("attacker")
		var t: Unit = out.get("target")
		if str(out.get("action", "")) != "attack":
			bad.append("action=%s" % str(out.get("action", "")))
		elif u == null or t == null:
			bad.append("attacker/target 为 null")
		elif u.owner != "player" or u.is_hq or u.hp <= 0:
			bad.append("attacker 不是己方非 HQ 存活单位")
		elif u == t:
			bad.append("攻击者 == 目标")
		elif t.owner == "player" or t.hp <= 0:
			bad.append("目标是己方 / 阵亡")
		elif not b.legal_attacks(u).has(t):
			bad.append("目标不在 legal_attacks")
		elif not brain.ordered_attack_candidates(b, u, "player").has(t):
			bad.append("目标不在 ordered_attack_candidates")
		elif u == p1 and t == e3:
			bad.append("原样返回了原动作（没换）")
		seen["%s>%s" % [str(u.id), str(t.id)]] = true
	_check(bad.is_empty() and seen.size() >= 2,
		"[5] 80 次随机换操作全部合法且不同于原动作、至少出现 2 种（异常 %d 条：%s；出现 %d 种）" % [
			bad.size(), "、".join(bad.slice(0, 3)), seen.size()])

	# _failed_attackers：p1/p2 已被标记「打不出去」→ 候选池只剩 p3、p4。
	brain.mark_attack_failed(p1)
	brain.mark_attack_failed(p2)
	var bad_fail: Array[String] = []
	for i in range(60):
		var out2: Dictionary = b._ai_rules._ai_noise_swap_attack(brain, "player", act, rng)
		var u2: Unit = out2.get("attacker")
		if u2 == null:
			bad_fail.append("返回空")
		elif u2 == p1 or u2 == p2:
			bad_fail.append("用了 _failed_attackers 里的 %s" % str(u2.id))
		elif u2 != p3 and u2 != p4:
			bad_fail.append("意外攻击者 %s" % str(u2.id))
	_check(bad_fail.is_empty(), "[5] mark_attack_failed(p1/p2) 后不再被选中（异常 %d 条）" % bad_fail.size())

	# 阵亡单位不进候选池：p3 倒下后只剩 p4；并且目标仍在 legal_attacks 里。
	p3.hp = 0
	var bad_dead: Array[String] = []
	for i in range(60):
		var out3: Dictionary = b._ai_rules._ai_noise_swap_attack(brain, "player", act, rng)
		var u3: Unit = out3.get("attacker")
		var t3: Unit = out3.get("target")
		if u3 == null or t3 == null:
			bad_dead.append("返回空")
		elif u3 != p4 or u3.hp <= 0:
			bad_dead.append("用了阵亡/错误攻击者 %s" % str(u3.id))
		elif not b.legal_attacks(u3).has(t3):
			bad_dead.append("非法目标 %s" % str(t3.id))
	_check(bad_dead.is_empty(), "[5] 阵亡的 p3 不进候选池，只剩 p4 仍能换（异常 %d 条）" % bad_dead.size())

	# 没有可换的攻击 → 空字典（调用方退回「这次不做了」）。
	p4.hp = 0
	var out4: Dictionary = b._ai_rules._ai_noise_swap_attack(brain, "player", act, rng)
	_check(out4.is_empty(), "[5] 没有可选攻击手 → 换不了，返回空（退回「这次不做了」）")
	var out5: Dictionary = b._ai_rules._ai_noise_swap_attack(brain, "player", {"action": "deploy", "card": null, "target": null}, rng)
	_check(out5.is_empty(), "[5] 非 attack 动作（deploy）→ 换不了，返回空")


# ---------------------------------------------------------------- [6] 概率分支

func _test_probability_branches() -> void:
	print("[6] 打岔概率分支（确定性种子下的频率带）：1.0 ≈ 1/2 换、1/2 不做；0.5 ≈ 1/4 不做、1/4 换、1/2 原样")
	var ctx := _new_attack_board(20261201)
	var b: Battle = ctx["b"]
	var p1: Unit = ctx["p1"]
	var e3: Unit = ctx["e3"]
	var brain := b._ai_brain_for()
	var act := {"action": "attack", "attacker": p1, "target": e3}
	var n := 2000
	b.ai_noise = 1.0
	var empty := 0
	var changed := 0
	var same := 0
	for i in range(n):
		var out: Dictionary = b._ai_rules._ai_noise_inject(brain, "player", act)
		if out.is_empty():
			empty += 1
		elif out.get("attacker") == p1 and out.get("target") == e3:
			same += 1
		else:
			changed += 1
	var r_empty := float(empty) / float(n)
	var r_changed := float(changed) / float(n)
	_check(absf(r_empty - 0.5) < 0.06 and same == 0,
		"[6] noise=1.0：%d 次里「不做了」%.1f%%、「换操作」%.1f%%、「原样」%d 次（期望 50%% / 50%% / 0）" % [
			n, r_empty * 100.0, r_changed * 100.0, same])
	empty = 0
	changed = 0
	same = 0
	b.ai_noise = 0.5
	for i in range(n):
		var out2: Dictionary = b._ai_rules._ai_noise_inject(brain, "player", act)
		if out2.is_empty():
			empty += 1
		elif out2.get("attacker") == p1 and out2.get("target") == e3:
			same += 1
		else:
			changed += 1
	r_empty = float(empty) / float(n)
	r_changed = float(changed) / float(n)
	var r_same := float(same) / float(n)
	_check(absf(r_empty - 0.25) < 0.05 and absf(r_changed - 0.25) < 0.05 and absf(r_same - 0.5) < 0.05,
		"[6] noise=0.5：%d 次里「不做了」%.1f%%、「换操作」%.1f%%、「原样」%.1f%%（期望 25%% / 25%% / 50%%）" % [
			n, r_empty * 100.0, r_changed * 100.0, r_same * 100.0])


# ---------------------------------------------------------------- [7] balance_sim 接线

func _test_balance_sim_wiring() -> void:
	print("[7] tools/balance_sim.gd 的 --noise 接线（源码静态断言）")
	var src := FileAccess.get_file_as_string("res://tools/balance_sim.gd")
	_check(src.find("args.get(\"noise\", \"0\")") != -1 and src.find("float(str(args.get(\"noise\"") != -1,
		"[7] 解析 --noise：args 里是字符串 → float(str(...))，缺省 \"0\"")
	_check(src.find("\t\tb.ai_noise = noise") != -1,
		"[7] 每局 b.setup(...) 之后写 b.ai_noise = noise")
	_check(src.find("noise=%s") != -1 and src.find("str(noise)") != -1,
		"[7] 打印头行带 noise=...（str(noise)）")
