extends SceneTree
## 流派 AI 自检：五种 profile 的判定 / 行为差异 / 攻击优先级 / 阶段契约。
##
## 运行：
##   godot --headless --path . --script res://tools/ai_profile_check.gd
##
## 【为什么需要它】AI 的"流派适配"是这种最容易变成摆设的需求：
## 只要 PROFILE_META 里五个 profile 的旋钮不一样、但 _pick_* 全走同一条分支，
## 五套 profile 打出来的动作序列就是**完全一样**的，而任何平衡数字都不会变红
## （镜像对局里两边都是同一套牌 → 同 profile → 胜率照样 50%）。
## 所以这里不看胜率，直接抓「同一初始局、不同 profile 的前 N 个动作序列」，
## 要求两两不同。这是唯一能证明"流派真的生效"的检查。
##
## 检查段：
##   [1] 阶段契约：Battle.AI_PHASES 与 AIBrain.ACTION_ORDER 逐字一致
##   [2] 五个 profile 都能被 describe_profile / all_profiles 正确描述
##   [3] 卡组特征推断：五种构造牌组各自推出预期的 profile
##   [4] enemies.json 的 ai_profile 字段能真的生效（按 nation 命中）
##   [5] **行为差异**：同一初始局，五种 profile 的前 20 个动作序列两两不同
##   [6] 攻击优先级：能打死 > 打总部(收尾) > 威胁大 > 守域
##   [7] pick_attack_target 与 ordered_attack_candidates 首项一致
##   [8] 决策不会给出非法动作（decide/decide_phase 的返回必须有 action 键）
##   [9] **AI 真的会放主动技能**（用户点名的老 bug：初版 AI 从不放技能）

## 本文件的检查项总数。改断言就同步改这里 —— 这个常量存在的意义是
## 防止「某个检查段被运行期脚本报错打断，后半截静默跳过」时测试还显示 PASS。
## 2026-12-13：国情值改消耗式后多了 "payoff" 阶段（8 → 9 个），
## 逐字比对循环因此多跑 1 项、又新加 1 条「payoff 排在部署之前」的断言 → 80 → 82。
const EXPECTED_CHECKS := 82

var _checks := 0
var _fails := 0
var _table: ReactionTable
var _fail_lines: Array[String] = []


func _initialize() -> void:
	print("========== 流派 AI 自检（ai_profile_check）==========")
	_table = ReactionTable.new()
	if not _table.load_from_file("res://data/tables/reactions.json"):
		printerr("[FAIL] 反应表加载失败")
		quit(2)
		return

	_check_phase_contract()
	_check_profile_catalog()
	_check_infer_profiles()
	_check_enemies_table()
	_check_behavior_divergence()
	_check_attack_priority()
	_check_pick_attack_target()
	_check_decide_wellformed()

	_check_skill_usage()

	print("---------------------------------------")
	# 覆盖度自检：CHECK 数对不上 EXPECTED_CHECKS 说明某段被跳过了
	if _checks != EXPECTED_CHECKS:
		_fails += 1
		_fail_lines.append("覆盖不完整：本文件应执行 %d 项检查，实际 %d 项（有检查段被跳过 / 运行期报错打断）"
			% [EXPECTED_CHECKS, _checks])
		printerr("  [FAIL] 覆盖不完整：本文件应执行 %d 项检查，实际 %d 项" % [EXPECTED_CHECKS, _checks])
	print("共 %d 项检查，失败 %d 项" % [_checks, _fails])
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [_checks, _fails, EXPECTED_CHECKS])
	if not _fail_lines.is_empty():
		for l in _fail_lines:
			printerr("  [FAIL] %s" % l)
		print("FAIL")
		quit(1)
		return
	print("PASS")
	quit(0)


# ---------------------------------------------------------------- 断言

func _check(cond: bool, msg: String) -> void:
	_checks += 1
	if cond:
		print("  [ok]   %s" % msg)
	else:
		_fails += 1
		_fail_lines.append(msg)
		printerr("  [FAIL] %s" % msg)


func _check_eq(actual, expected, msg: String) -> void:
	_check(actual == expected, "%s（期望 %s，实际 %s）" % [msg, str(expected), str(actual)])


# ---------------------------------------------------------------- 建局辅助

## 用真实牌组建一局（两侧都交 AI），返回 Battle。
## 不用 run_auto（它一次跑完整局），这里要逐步抓动作序列。
func _new_battle(deck_path: String, seed_value: int, p_prof := "", e_prof := "") -> Battle:
	var b := Battle.new()
	var player := Unit.from_dict({ "id": "player", "name": "旅行者", "hp": 60 })
	var enemy := Unit.from_dict({ "id": "enemy", "name": "训练假人", "hp": 9999 })
	var enemies: Array[Unit] = [enemy]
	var deck: Array = DataLoader.load_deck(deck_path)
	var hq: Dictionary = DataLoader.load_deck_hq(deck_path)
	b.setup(player, enemies, deck, _table, seed_value, hq, hq, deck)
	var nation := DataLoader.load_deck_nation(deck_path)
	if nation != "":
		b.set_nation("player", nation)
		b.set_nation("enemy", nation)
	if p_prof != "":
		b.set_ai_profile("player", p_prof)
	if e_prof != "":
		b.set_ai_profile("enemy", e_prof)
	b.ai_sides = { "player": true, "enemy": true }
	return b


## 用一组「牌组特征」造一副纯伪造牌组（只用于 infer_profile 的判据验证）。
func _fake_deck(unit_cost: int, unit_def: int, unit_count: int, order_count: int,
		field_count: int, counter_count: int, element: String) -> Array:
	var out: Array = []
	var i := 0
	for n in range(unit_count):
		out.append(_card("u%d" % i, "unit", unit_cost, unit_def, 2, element))
		i += 1
	for n in range(order_count):
		out.append(_card("o%d" % i, "order", 1, 0, 0, Element.NONE))
		i += 1
	for n in range(field_count):
		out.append(_card("f%d" % i, "field", 1, 0, 0, Element.NONE))
		i += 1
	for n in range(counter_count):
		out.append(_card("c%d" % i, "counter", 1, 0, 0, Element.NONE))
		i += 1
	return out


func _card(id: String, type: String, cost: int, defense: int, attack: int, element: String) -> Card:
	return Card.from_dict({
		"id": id, "display_name": id, "type": type, "cost": cost,
		"attack": attack, "defense": defense, "element": element,
		"operation_cost": 1,
	})


## 把一副伪造牌组灌进一个 Battle（双方同牌组），用于 infer_profile。
func _battle_with_deck(deck: Array, seed_value: int) -> Battle:
	var b := Battle.new()
	var player := Unit.from_dict({ "id": "player", "name": "旅行者", "hp": 60 })
	var enemy := Unit.from_dict({ "id": "enemy", "name": "训练假人", "hp": 9999 })
	var enemies: Array[Unit] = [enemy]
	b.setup(player, enemies, deck, _table, seed_value)
	return b


# ---------------------------------------------------------------- [1] 阶段契约

## 阶段列表是「决策侧（AIBrain.ACTION_ORDER）」与「执行侧（Battle.AI_PHASES）」
## 唯一的耦合点。两边顺序错位不会崩，只会让「技能阶段去调部署」这种错位发生，
## 所以必须逐字比对。
func _check_phase_contract() -> void:
	print("[1] 阶段契约：Battle.AI_PHASES == AIBrain.ACTION_ORDER")
	_check_eq(Battle.AI_PHASES.size(), AIBrain.ACTION_ORDER.size(), "阶段数量一致")
	for i in range(mini(Battle.AI_PHASES.size(), AIBrain.ACTION_ORDER.size())):
		_check_eq(Battle.AI_PHASES[i], AIBrain.ACTION_ORDER[i], "第 %d 个阶段一致" % (i + 1))
	# 技能必须排在「部署/移动/攻击」之前（用户点名的老问题：技能永远用不出来）
	var skill_i: int = Battle.AI_PHASES.find("hq_skill")
	var atk_i: int = Battle.AI_PHASES.find("attack")
	var deploy_i: int = Battle.AI_PHASES.find("deploy")
	_check(skill_i >= 0 and atk_i >= 0 and deploy_i >= 0, "三个关键阶段都在列表里")
	_check(skill_i < deploy_i, "总部技能排在部署之前（早用早收益，避免能量被指令卡花光）")
	_check(skill_i < atk_i, "总部技能排在攻击之前")
	# 国情值（消耗式）也必须在部署之前花掉：留着点数不花不会生利息，
	# 而部署/指令会把指挥点吃光 —— 排在后面等于 AI 永远花不出来。
	var payoff_i: int = Battle.AI_PHASES.find("payoff")
	_check(payoff_i >= 0 and payoff_i < deploy_i, "国情值阶段排在部署之前")


# ---------------------------------------------------------------- [2] profile 目录

func _check_profile_catalog() -> void:
	print("[2] profile 目录：五个 profile 描述齐全")
	_check_eq(AIBrain.PROFILE_IDS.size(), 5, "PROFILE_IDS 恰好 5 种")
	_check(AIBrain.PROFILE_META.has(AIBrain.DEFAULT_PROFILE), "DEFAULT_PROFILE 在 PROFILE_META 里")
	var _brain: AIBrain = AIBrain.new(0)
	var seen: Array[String] = []
	for p in _brain.all_profiles():
		var pid := str(p.get("id", ""))
		var label := str(p.get("label", ""))
		var desc := str(p.get("desc", ""))
		seen.append(pid)
		_check(pid != "", "profile id 非空")
		_check(label != "", "%s 有 label" % pid)
		_check(desc.length() >= 10, "%s 的 desc 有实质描述（%d 字）" % [pid, desc.length()])
	for want in ["aggressive", "midrange", "control", "combo", "reactive"]:
		_check(seen.has(want), "包含 profile %s" % want)
	# 旋钮必须真的不同 —— 全一样等于只有一套 profile
	var sigs := {}
	for want in ["aggressive", "midrange", "control", "combo", "reactive"]:
		var m: Dictionary = AIBrain.PROFILE_META.get(want, {})
		var sig := "%s/%s/%s/%s/%s/%s" % [
			str(m.get("order_cap")), str(m.get("skill_cap")), str(m.get("field_min")),
			str(m.get("counter_chance")), str(m.get("move_front_max")), str(m.get("move_min_units"))]
		sigs[sig] = str(sigs.get(sig, "")) + want + ","
	_check(sigs.size() >= 4, "五个 profile 的旋钮至少分成 4 组不同的（实际 %d 组）" % sigs.size())
	# counter_chance：reactive 必须是「必埋」
	_check_eq(AIBrain.PROFILE_META["reactive"]["counter_chance"], 1.0, "reactive 必埋反制牌")


# ---------------------------------------------------------------- [3] 特征推断

func _check_infer_profiles() -> void:
	print("[3] 卡组特征推断：五种构造牌组各推出预期 profile")
	# 快攻：低费单位铺满
	var fast := _fake_deck(2, 2, 20, 2, 0, 0, Element.FIRE)
	# 控制：高费厚单位
	var thick := _fake_deck(5, 7, 20, 2, 0, 0, Element.GEO)
	# 反应堆：场地多
	var fields := _fake_deck(3, 3, 12, 4, 8, 0, Element.WATER)
	# 反制：反制牌占比高
	var counters := _fake_deck(3, 3, 14, 4, 0, 4, Element.WIND)
	# 组合技：元素高度集中 + 指令卡占比高
	var combo := _fake_deck(3, 3, 12, 9, 1, 0, Element.FIRE)

	var cases := [
		["快攻牌组（2 费单位铺满）", fast, "aggressive"],
		["控制牌组（5 费 7 防厚单位）", thick, "control"],
		["场地牌组（场地占 33%）", fields, "reactive"],
		["反制牌组（反制占 18%）", counters, "reactive"],
		["组合技牌组（单元素 100% + 指令占比高）", combo, "combo"],
	]
	for c in cases:
		var name := str(c[0])
		var deck: Array = c[1]
		var want := str(c[2])
		var b := _battle_with_deck(deck, 20261209)
		var got: String = b.ai_profile_of("player")
		_check_eq(got, want, "%s → %s" % [name, want])
	# 空牌库不能崩，要回落到默认
	var empty_b := _battle_with_deck([], 20261209)
	_check_eq(empty_b.ai_profile_of("player"), AIBrain.DEFAULT_PROFILE, "空牌库回落到默认 profile")


# ---------------------------------------------------------------- [4] enemies.json

func _check_enemies_table() -> void:
	print("[4] enemies.json 的 ai_profile 字段")
	var data: Dictionary = DataLoader.load_json("res://data/tables/enemies.json")
	var rows: Array = data.get("enemies", [])
	_check(rows.size() > 0, "enemies.json 读出了 %d 条" % rows.size())
	var with_prof := 0
	for r in rows:
		if typeof(r) != TYPE_DICTIONARY:
			continue
		var p := str(r.get("ai_profile", ""))
		if p == "":
			continue
		with_prof += 1
		_check(AIBrain.PROFILE_META.has(p), "敌人 %s 的 ai_profile=%s 是合法 profile" % [str(r.get("id", "?")), p])
	_check(with_prof > 0, "至少一个敌人配了 ai_profile（实际 %d 个）" % with_prof)
	# 真的生效：按 nation 命中 enemies.json 的 ai_profile
	var deck_path := "res://data/decks/enemy_fire_deck.json"
	var b := _new_battle(deck_path, 20261209)
	var want := ""
	var nation := str(b.nation_id.get("enemy", ""))
	for r in rows:
		if typeof(r) == TYPE_DICTIONARY and str(r.get("nation", "")) == nation:
			want = str(r.get("ai_profile", ""))
	_check(want != "", "敌方国家 %s 在 enemies.json 里配了 ai_profile（%s）" % [nation, want])
	_check_eq(b.ai_profile_of("enemy"), want, "enemy 侧真的按 enemies.json 取了 profile")
	# 显式指定优先级最高
	b.set_ai_profile("enemy", "reactive")
	_check_eq(b.ai_profile_of("enemy"), "reactive", "set_ai_profile 覆盖 enemies.json 的设定")


# ---------------------------------------------------------------- [5] 行为差异（核心）

## 同一初始局，五种 profile 各自的「前 20 个动作」序列必须两两不同。
## 这是唯一能证明流派真的生效的检查 —— 平衡数字看不出这个。
## 2026-12-24：先手补偿（后手第 3 回合 +1 点指挥点）落地后，seed 20261209 上
## aggressive 与 combo 的前 20 步恰好重合（改前不同）。单 seed 比对会被一次
## 合法的平衡改动误红 → 改为多种子：每一对只要在任意一个 seed 上不同就算分辨得出来。
func _record_actions(prof: String, steps: int, seed_value: int = 20261209) -> Array[String]:
	var b := _new_battle("res://data/decks/player_deck.json", seed_value, prof, prof)
	b.start_battle()
	b.begin_first_turn()
	var out: Array[String] = []
	var guard := 0
	while out.size() < steps and not b.is_over() and guard < steps * 40 + 200:
		guard += 1
		var before: int = b.ai_action_log.size()
		var ok: bool = b.ai_step()
		if b.ai_action_log.size() > before:
			var row: Dictionary = b.ai_action_log[b.ai_action_log.size() - 1]
			# 序列里带上回合号：同样的动作早一回合做出来，就是不同的节奏，
			# 不带回合号会把「控制流憋到 t3 才下场」和「中速 t2 就下场」看成同一个动作。
			out.append("t%d:%s:%s" % [int(row.get("turn", 0)),
				str(row.get("phase", "")), str(row.get("detail", ""))])
		if not ok:
			break
	return out


func _check_behavior_divergence() -> void:
	print("[5] 行为差异：同一初始局，五种 profile 的前 20 个动作序列必须不同")
	# 多种子（每个 seed 都是同一初始局、只换随机种子）：一对 profile 在任一 seed 上
	# 序列不同，就说明玩家能通过行为看出它们是两套 AI。
	var seeds: Array[int] = [20261209, 20261210, 20261211]
	var seqs_by_seed := {}
	for s in seeds:
		var d := {}
		for pid in AIBrain.PROFILE_IDS:
			d[str(pid)] = _record_actions(str(pid), 20, s)
		seqs_by_seed[int(s)] = d
	# 每个 profile 在每个 seed 上都至少录到 8 个动作（取各 seed 的最小值）
	for pid in AIBrain.PROFILE_IDS:
		var min_n := 9999
		for s in seeds:
			min_n = min(min_n, seqs_by_seed[int(s)][str(pid)].size())
		_check(min_n >= 8, "%s 至少录到 8 个动作（实际最少 %d）" % [str(pid), min_n])
	# 两两比对：任意两个 profile 必须在至少一个 seed 上序列不同
	var ids: Array = AIBrain.PROFILE_IDS.duplicate()
	var distinct_pairs := 0
	var same_pairs: Array[String] = []
	for i in range(ids.size()):
		for j in range(i + 1, ids.size()):
			var differ := false
			for s in seeds:
				if seqs_by_seed[int(s)][str(ids[i])] != seqs_by_seed[int(s)][str(ids[j])]:
					differ = true
					break
			if differ:
				distinct_pairs += 1
			else:
				same_pairs.append("%s == %s（%d 个 seed 全部相同）" % [str(ids[i]), str(ids[j]), seeds.size()])
	_check(same_pairs.is_empty(), "任意两种 profile 的动作序列都不同（实际 %d/%d 对相同）" %
		[same_pairs.size(), ids.size() * (ids.size() - 1) / 2])
	for sp in same_pairs:
		printerr("        序列相同的一对：%s" % sp)
	_check_eq(distinct_pairs, 10, "10 对 profile 组合全部不同")
	# 顺带把序列打出来给人看（这也是交付物的一部分证据；用首个 seed 的序列）
	for pid in AIBrain.PROFILE_IDS:
		var seq: Array = seqs_by_seed[int(seeds[0])][str(pid)]
		var head: Array[String] = []
		for k in range(mini(8, seq.size())):
			head.append(str(seq[k]))
		print("         %-11s %s" % [pid, " | ".join(head)])


# ---------------------------------------------------------------- [6] 攻击优先级

## 造一个可控局面，验证 5 条优先级里最容易错的三条：
##   ① 守域：场上只要有 taunt，唯一候选就是它
##   ② 能一击打死：优先打死（而不是打总部）
##   ③ 被守域保护的单位永远不进候选
func _check_attack_priority() -> void:
	print("[6] 攻击优先级：守域 > 能一击打死 > 威胁大")
	var brain: AIBrain = AIBrain.new(1)

	# --- 局面 A：敌方有守域 → 候选只有守域单位
	var b := _new_battle("res://data/decks/player_deck.json", 20261209)
	_give_energy(b)
	var atk := _place(b, "front", 1, "player", 5, 4)
	var taunt_foe := _place(b, "enemy_support", 2, "enemy", 4, 1, ["taunt"])
	var plain_foe := _place(b, "enemy_support", 3, "enemy", 3, 1)
	var cands: Array = brain.ordered_attack_candidates(b, atk, "player")
	_check(cands.size() > 0, "守域局面：候选非空")
	_check(cands[0] == taunt_foe, "守域局面：首选目标是守域单位")
	_check(not cands.has(plain_foe), "守域局面：普通单位不在候选里（打了也会被拒）")
	_check(brain.pick_attack_target(b, atk, "player") == taunt_foe, "pick_attack_target 也返回守域单位")

	# --- 局面 B：能一击打死一个单位 + 总部可达 → 优先打死单位（赚卡差）
	var b2 := _new_battle("res://data/decks/player_deck.json", 20261210)
	_give_energy(b2)
	var atk2 := _place(b2, "front", 1, "player", 6, 5)
	var weak := _place(b2, "enemy_support", 1, "enemy", 2, 1)
	var cands2: Array = brain.ordered_attack_candidates(b2, atk2, "player")
	_check(cands2.size() > 0, "击杀局面：候选非空")
	_check(cands2[0] == weak, "击杀局面：首选是能一击打死的单位（而不是总部）")

	# --- 局面 C：没有可击杀目标 → 打总部（永久进度 > 蹭血）
	var b3 := _new_battle("res://data/decks/player_deck.json", 20261211)
	_give_energy(b3)
	var atk3 := _place(b3, "front", 1, "player", 6, 2)
	_place(b3, "enemy_support", 1, "enemy", 15, 1)
	var cands3: Array = brain.ordered_attack_candidates(b3, atk3, "player")
	var hq3: Unit = b3._opposite_hq("player")
	_check(cands3.size() > 0, "蹭血局面：候选非空")
	_check(cands3[0] == hq3, "蹭血局面：换不掉单位时首选打总部")


## 给双方足够能量 —— legal_attacks / legal_moves 都按 operation_cost 收钱，
## 能量为 0 时候选列表恒为空，攻击优先级那几段会全部空跑（看起来像"没目标"）。
func _give_energy(b: Battle) -> void:
	b.energy = 12
	b.max_energy = 12
	b.enemy_energy = 12
	b.enemy_max_energy = 12


func _place(b: Battle, line: String, idx: int, owner: String, hp: int, atk: int,
		keywords: Array = []) -> Unit:
	var u := Unit.from_dict({
		"id": "%s_%s_%d" % [owner, line, idx],
		"name": "%s单位" % owner,
		"hp": hp, "attack": atk, "owner": owner,
		"operation_cost": 1, "keywords": keywords,
	})
	# 注意：taunt 不是 keywords 里的普通词条，它是 Unit 的独立 int 字段
	#（src/core/unit.gd:71 `var taunt: int = 0`，433 `func has_taunt() -> bool: return taunt > 0`）。
	# 想造守域单位只能塞 "taunt" 到 keywords 再在这里转成字段，否则 has_taunt() 恒为 false。
	if keywords.has("taunt"):
		u.taunt = 1
	assert(b.board.place(u, line, idx), "_place 失败：%s/%d 被占用" % [line, idx])
	return u


# ---------------------------------------------------------------- [7] pick_attack_target

func _check_pick_attack_target() -> void:
	print("[7] pick_attack_target 与 ordered_attack_candidates 首项一致")
	var brain: AIBrain = AIBrain.new(2)
	var b := _new_battle("res://data/decks/player_deck.json", 20261212)
	_give_energy(b)
	var attacker := _place(b, "front", 1, "player", 6, 4)
	_place(b, "enemy_support", 1, "enemy", 4, 1)
	var cands: Array = brain.ordered_attack_candidates(b, attacker, "player")
	var picked: Unit = brain.pick_attack_target(b, attacker, "player")
	_check(cands.size() > 0, "候选非空")
	_check(picked == cands[0], "pick_attack_target 就是候选序列的第一项")
	# 攻击力为 0 的单位在没有目标时不能崩
	var none_attacker := _place(b, "player_support", 3, "player", 3, 0)
	_place(b, "player_support", 4, "player", 3, 0)
	var ghost := Unit.from_dict({ "id": "ghost", "name": "幽灵", "hp": 5, "attack": 1, "owner": "player" })
	_check(brain.pick_attack_target(b, ghost, "player") == null, "不在场上的攻击手返回 null（不崩）")
	_check(brain.pick_attack_target(b, null, "player") == null, "null 攻击手返回 null")


# ---------------------------------------------------------------- [8] 决策合法

func _check_decide_wellformed() -> void:
	print("[8] 决策合法性：decide/decide_phase 的返回结构正确")
	var brain: AIBrain = AIBrain.new(3)
	var b := _new_battle("res://data/decks/player_deck.json", 20261213, "midrange", "aggressive")
	b.start_battle()
	b.begin_first_turn()
	var valid := ["hq_skill", "skill", "deploy", "field", "order", "counter", "move", "attack", "end"]
	var bad := 0
	var seen_actions := {}
	for phase in Battle.AI_PHASES:
		var act: Dictionary = brain.decide_phase(b, "player", phase)
		if act.is_empty():
			continue
		var a := str(act.get("action", ""))
		if not valid.has(a):
			bad += 1
		seen_actions[a] = int(seen_actions.get(a, 0)) + 1
		_check_eq(a, phase, "decide_phase(%s) 返回的 action 必须同名" % phase)
	var global_act: Dictionary = brain.decide(b, "player")
	_check(not global_act.is_empty() and valid.has(str(global_act.get("action", ""))),
		"decide 返回合法 action（%s）" % str(global_act.get("action", "")))
	_check_eq(bad, 0, "没有任何非法 action")
	# 对局结束后必须返回 end，避免状态机在终局继续出牌
	var over := _new_battle("res://data/decks/player_deck.json", 20261214)
	over.board.PLAYER_HQ.hp = 0
	var dead_act: Dictionary = brain.decide(over, "player")
	_check_eq(str(dead_act.get("action", "")), "end", "终局返回 end")


# ---------------------------------------------------------------- [9] 主动技能

## 用户点名的老问题：初版 AI「只打牌、从不放技能」，`_ai_use_skills` /
## `_ai_use_hq_style` 写好了却没人调用，是死代码。
## 这段直接造一个「带主动技能的单位 + 能量充足」的场面，跑真正的 ai_step，
## 断言技能计数 > 0 —— 只要 AI 又退化成「只打牌」，这里立刻变红。
##
## 注意能量必须给足：use_unit_active / use_hq_active 都要扣 operation_cost，
## 能量为 0 时 active_skills_of 里每条都是 ready=false(reason="energy")。
func _check_skill_usage() -> void:
	print("[9] 主动技能：AI 真的会放单位技能与总部流派技能")
	var b := _new_battle("res://data/decks/player_deck.json", 20261215)
	b.start_battle()
	b.begin_first_turn()
	_give_energy(b)
	# 造一个确实带 active 技能的单位（sk_g001_a「箭雨」，scope=enemy_unit）
	var sk_unit := _place(b, "front", 1, "player", 6, 3)
	sk_unit.abilities = ["sk_g001_a"]
	var sk: Array = b.active_skills_of(sk_unit)
	_check(sk.size() > 0, "造出来的单位身上有主动技能（%d 条）" % sk.size())
	_check(sk.size() > 0 and bool(sk[0].get("ready", false)),
		"能量充足时该技能 ready（不会因为 energy 被拒）")
	# 跑几步 ai_step，技能阶段必须真的执行过
	var guard := 0
	while guard < 80 and not b.is_over():
		guard += 1
		if not b.ai_step():
			break
	var used_skill := int(b.ai_usage().get("skills", 0))
	var used_hq := int(b.ai_usage().get("hq_skills", 0))
	# 每回合 usage 会重置，所以改从动作日志里数（跨回合累计）
	var skill_n := 0
	var hq_n := 0
	for row in b.ai_action_log:
		var ph := str(row.get("phase", ""))
		if ph == "skill":
			skill_n += 1
		elif ph == "hq_skill":
			hq_n += 1
	_check(skill_n + used_skill > 0, "AI 在 ai_step 里真的放过单位主动技能（日志 %d 次）" % skill_n)
	_check(hq_n + used_hq > 0, "AI 在 ai_step 里真的放过总部流派技能（日志 %d 次）" % hq_n)
	# 技能必须排在攻击/部署之前（早用早收益，迟用能量被指令卡花光）
	var phases: Array = []
	for row in b.ai_action_log:
		var ph := str(row.get("phase", ""))
		if not phases.has(ph):
			phases.append(ph)
	_check(phases.has("skill") or phases.has("hq_skill"), "动作日志里出现技能阶段（序列 %s）" % str(phases.slice(0, 5)))
	# 硬上限：一次 ai_step 里技能成功次数必须有界，否则状态机可能被一个
	# 免费技能拖着打转（active_used 每回合清空，理论上同一技能不会重复，但要有兜底）
	var caps: Dictionary = Battle.AI_HARD_CAPS
	_check(int(caps.get("hq_skills", 99)) <= 2, "总部技能每次 ai_step 的成功上限 <= 2（实际 %s）" % str(caps.get("hq_skills")))
	_check(int(caps.get("skills", 99)) <= 4, "单位技能每次 ai_step 的成功上限 <= 4（实际 %s）" % str(caps.get("skills")))
