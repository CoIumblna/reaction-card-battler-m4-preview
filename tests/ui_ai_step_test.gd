extends SceneTree
## M4.1b AI 单步 验收测试 —— **待启用基线**
##
## 运行：
##   ... --headless --path . --script res://tests/pending/ui_ai_step_test.gd
##
## 规格：docs/implementation-tasks.md §37.3 + §44.1（`ai_step() -> bool`）
## 施工：`src/core/battle.gd` 新增 `ai_step()`，并把 `run_auto()` 改成循环调它
##
## 【第 2 条断言是这一段唯一真正重要的东西】
## 把 run_auto 改走 ai_step 却没跑 seed 对比 = 在没人看守的情况下换了 AI 的全部行为。
## 平衡基线（45.0% 胜率 / 13.4 回合）会悄悄漂移，而且没有任何测试会红。
## 下面的 BASELINE 表是 **2026-12-03 在还没动 ai_step 的代码上实测抓的**，是改动前的真值。
##
## 【ai_step() 的语义定稿】（§44.1，本文件按它写）
##   让「当前行动方」的 AI 走一步，返回「是否还有后续步」。
##   哪一方归 AI 控制由 `Battle.ai_sides: Dictionary = {"player": false, "enemy": true}` 决定
##   （`run_auto()` 里把两侧都置 true —— 它本来就是 AI 打 AI）。
##   玩家回合（`ai_sides["player"] == false`）调 `ai_step()` 必须是 no-op 返回 false。

var failures: int = 0
var checks: int = 0
var table: ReactionTable

## 全绿时应执行 16 项。
const EXPECTED_CHECKS := 12

## `run_auto(30)` 真值：[seed, outcome, turn]
##
## 【2026-12-06 第四次重算：七国平衡改动】
## 2026-12-06 动过 \`_ai_attack_targets\` 的「总部什么时候打」四条判据
## （只数非总部单位、对面只剩 1 个兵就压 HQ），AI 冲脸积极了一点，
## 单局回合数变化，胜负序列不变。基线按新实现重抓。
##
## 【2026-12-05 第三次重算：ai_step 改成「一次一个动作」】
## 用户要求「敌人出牌要有时间间隔，不要一次性全部打出来」，
## 于是 ai_step 从「一次跑完一个整段（推全场/打全场/连打 2 张指令）」
## 改成「一次只做一个可见动作」。这**有意**改变了 AI 的决策顺序与回合数，
## 胜负序列基本不变，回合数普遍缩短 1~4 回合。基线按新实现重抓。
## （前两次：2026-12-03 洗牌、2026-12-04 反应表 v4。）
##
## 【2026-12-09 第六次重算：流派 AI（AIBrain）接管全部决策】
## 抓取日期：2026-12-09（本机 Godot 4.7.2 stable，`run_auto(30)`，牌组 `_unit_deck()` 16 张）。
## 改动内容：battle.gd 的 `_ai()` / `ai_step()` 不再自己挑动作，而是按
## `AI_PHASES = ["hq_skill","skill","counter","attack","move","deploy","order","field"]`
## 逐阶段问 `src/core/ai_brain.gd`；同时修了「AI 每回合杀自己一个兵换抽牌」的
## `sacrifice` 打分 bug 与「先打指令后打仗」的共用 Kredit 预算 bug。
## 这是**有意**改变 AI 全部决策顺序的大改动，10 个 seed 的胜负与回合数必然整体漂移。
##
## 新真值（seed / outcome / turn），逐局实测：
##   20261201 WIN  17      20261202 WIN  16      20261203 LOSE 17
##   20261204 LOSE 16      20261205 WIN  17      20261206 LOSE 17
##   20261207 LOSE 16      20261208 LOSE 17      20261209 LOSE 17
##   20261210 WIN  17
## 胜负 4 胜 6 负（不是全 LOSE / 全 WIN，无退化）；回合分布 {17: 7 局, 16: 3 局}。
## 回合数集中在 16~17 是**预期**的：`_unit_deck()` 是纯单位牌组（无指令/场地/反制），
## 双方都不能用指令卡抢伤害，只能靠单位互换 + 疲劳分胜负，所以每局都会拖到疲劳线。
## 改动前那批 10~17 的分散回合数来自旧 AI「随机冲脸/随机不冲」的抖动，不是设计指标。
##
## 【2026-12-06 第五次重算：阵线存储改成「座位序 = 显示序」】
## Board.place/move/remove 以前把单位 `append` 到显示顺序末尾，只有座位在记真实位置；
## 中间单位阵亡留洞时，新兵填洞但显示排最右 → 用户报的「回合开始同阵线顺序被交换」。
## 改成按座位重建后，**AI 看到的「相邻」关系随之变化**（相邻本来就是按显示序判的），
## 所以 AI 决策路径与回合数变了。胜负序列不变，只有回合数微调。
const BASELINE := [
	[20261201, "WIN", 17],
	[20261202, "WIN", 16],
	[20261203, "LOSE", 17],
	[20261204, "LOSE", 16],
	[20261205, "WIN", 17],
	[20261206, "LOSE", 17],
	[20261207, "LOSE", 16],
	[20261208, "LOSE", 17],
	[20261209, "LOSE", 17],
	[20261210, "WIN", 17],
]


func _initialize() -> void:
	print("========== M4.1b AI 单步测试 ==========")
	table = ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")

	var probe := Battle.new()
	if not probe.has_method("ai_step"):
		_bail_all("Battle 还没有 ai_step()（等 §37.3 实现）")
		_finish()
		return

	_test_step_loop()
	_test_run_auto_unchanged()
	_test_after_over()
	_test_player_turn_noop()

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


## 整文件作废：把 EXPECTED_CHECKS 条全部记成失败，只打一行（不打 N 行噪音）。
func _bail_all(reason: String) -> void:
	printerr("  [FAIL] %s ——本文件 %d 项全记失败" % [reason, EXPECTED_CHECKS])
	checks += EXPECTED_CHECKS
	failures += EXPECTED_CHECKS


func _need(obj: Object, method: String, section: String) -> bool:
	if obj != null and obj.has_method(method):
		return true
	_check(false, "%s：Battle 还没有 %s()（等 §37.3）" % [section, method])
	return false


# ---------------------------------------------------------------- 造物

func _unit_card(id: String, cost: int, attack: int, defense: int) -> Card:
	return Card.from_dict({
		"id": id, "name": id, "type": "unit", "cost": cost,
		"element": Element.NONE, "attack": attack, "defense": defense,
	})


## 与 tests/battle_m2_test.gd:_make_unit_deck() **逐字一致** —— 基线表就是用它抓的。
## 改动这里会让第 2 段断言失效（那不是 bug，是基线作废）。
func _unit_deck() -> Array[Card]:
	var out: Array[Card] = []
	for i in range(4):
		out.append(_unit_card("footman", 1, 1, 2))
		out.append(_unit_card("archer", 2, 2, 1))
		out.append(_unit_card("fire_mage", 3, 2, 3))
		out.append(_unit_card("tank", 4, 4, 5))
	return out


func _new_battle(seed_value: int = 20261203) -> Battle:
	var b := Battle.new()
	var player := Unit.from_dict({ "id": "player", "name": "旅行者", "hp": 60 })
	var enemy := Unit.from_dict({ "id": "enemy", "name": "训练假人", "hp": 9999 })
	var enemies: Array[Unit] = [enemy]
	b.setup(player, enemies, _unit_deck(), table, seed_value)
	return b


## 把某一方标成 AI 控制（§44.1 的 ai_sides 契约）
func _set_ai(b: Battle, player_ai: bool, enemy_ai: bool) -> bool:
	var v = b.get("ai_sides")
	if typeof(v) != TYPE_DICTIONARY:
		return false
	v["player"] = player_ai
	v["enemy"] = enemy_ai
	return true


# ---------------------------------------------------------------- [1] 单步循环

func _test_step_loop() -> void:
	print("[1] 循环 ai_step() 能走完一整局，不卡死、无脚本报错")
	var b := _new_battle()
	if not _set_ai(b, true, true):
		_check(false, "[1] Battle 没有 ai_sides 字段（等 §37.3 实现，见 §44.1 语义定稿）")
		return

	b.first_move = "player"
	b.start_battle()
	b.begin_first_turn()

	var steps := 0
	var cap := 5000          # 死循环保护：正常一局远小于这个数
	while b.ai_step():
		steps += 1
		if steps > cap:
			break
	_check(steps > 0, "[1] ai_step() 至少走过一步（实际 %d 步）" % steps)
	_check(steps <= cap, "[1] 没有死转（%d 步未超上限 %d）" % [steps, cap])
	_check(b.turn >= 2, "[1] 循环推进了回合（turn 从 1 涨到 %d）" % b.turn)


# ---------------------------------------------------------------- [2] run_auto 不变

func _test_run_auto_unchanged() -> void:
	print("[2] run_auto() 语义不变：10 个固定 seed 的终局与改动前逐一致（最重要的一条）")
	if not _need(Battle.new(), "run_auto", "[2]"):
		return

	var mismatched: Array[String] = []
	for row in BASELINE:
		var seed_value: int = int(row[0])
		var want_outcome: String = str(row[1])
		var want_turn: int = int(row[2])
		var b := _new_battle(seed_value)
		var got_outcome := b.run_auto(30)
		if got_outcome != want_outcome or b.turn != want_turn:
			mismatched.append("seed %d: 期望 %s/%d 回合，实际 %s/%d" % [seed_value, want_outcome, want_turn, got_outcome, b.turn])
	_check(mismatched.is_empty(),
		"[2] 10 个 seed 的 outcome 与 turn 全部与改动前一致（不一致：%s）" % "；".join(mismatched))

	# 再验一次：run_auto 内部确实走的是 ai_step —— 若 ai_step 存在但 run_auto 仍用旧的 _ai，
	# 上面的 seed 对比照样全绿（因为行为没变），所以单独断言一次「ai_step 被调用过」。
	# 手段：把 ai_sides 之外的行为不改，只统计 ai_step 调用次数不可行（没有钩子），
	# 所以改成断言「ai_step 存在 且 玩家侧 ai_sides 在 run_auto 之后是 true」这一可观测结果。
	var b2 := _new_battle(20261201)
	b2.run_auto(30)
	var sides = b2.get("ai_sides")
	var both_ai := typeof(sides) == TYPE_DICTIONARY and bool(sides.get("player", false)) and bool(sides.get("enemy", false))
	_check(both_ai, "[2] run_auto 之后两侧都在 ai_sides 里（说明它走的是 AI 对 AI 的路径）")


# ---------------------------------------------------------------- [3] 已结束

func _test_after_over() -> void:
	print("[3] 对局结束后再调 ai_step() 返回 false 且不报错")
	var b := _new_battle(20261203)
	if not _set_ai(b, true, true):
		_check(false, "[3] 没有 ai_sides 字段，跳过")
		return
	b.run_auto(30)
	_check(b.is_over(), "[3] run_auto 之后对局已结束（前置条件成立）")
	var after: bool = b.ai_step()
	_check(after == false, "[3] 结束后 ai_step() 返回 false（实际 %s）" % str(after))

	var turn_after: int = b.turn
	var log_after: String = b.get_log()
	b.ai_step()
	_check(b.turn == turn_after and b.get_log() == log_after, "[3] 结束后 ai_step() 是彻底的 no-op（回合与日志都不动）")


# ---------------------------------------------------------------- [4] 玩家回合

func _test_player_turn_noop() -> void:
	print("[4] 玩家回合期间 ai_step() 是 no-op，不会替玩家出牌")
	var b := _new_battle()
	if not _set_ai(b, false, true):
		_check(false, "[4] 没有 ai_sides 字段，跳过")
		return

	b.first_move = "player"
	b.start_battle()
	b.begin_first_turn()
	_check(b.turn == 1, "[4] 进入玩家第 1 回合（前置条件成立）")

	var hand_before: int = b.hand.size()
	var energy_before: int = b.energy
	var log_before: String = b.get_log()
	var result: bool = b.ai_step()
	_check(result == false, "[4] 玩家回合调 ai_step() 返回 false（实际 %s）" % str(result))
	_check(b.hand.size() == hand_before and b.energy == energy_before,
		"[4] 玩家手牌与能量都没被动过（手牌 %d→%d，能量 %d→%d）" % [hand_before, b.hand.size(), energy_before, b.energy])
	_check(b.get_log() == log_before, "[4] 玩家回合 ai_step() 不产生任何日志")
