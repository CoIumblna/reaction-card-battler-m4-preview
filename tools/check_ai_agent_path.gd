extends SceneTree
## AI 必须走玩家同一条动作入口（PlayerAgent.do_action）——架构约束的可执行版本。
##
## 【为什么需要这个测试】
## 「AI 不许直改牌桌状态」是一条**架构约束**，不是功能。有人图省事在 battle.gd 里
## 直接调 _deploy_unit() / attack_unit()，任何功能测试都不会变红，约束就烂掉了。
## 本文件把它变成会变红的检查：
##   · ai_step() 一次只产生一个可见动作（_ai_note 记一行），
##     所以「这一步日志 +1」必须对应「经过代理的次数 +1」（Battle._ai_agent_calls）；
##   · 只要某个阶段被改回直改牌桌，那一步就会「日志涨了、计数没涨」→ 立刻红。
##
## 【反向验证】把 battle.gd 的 _ai_exec_deploy 改回 `_deploy_unit(card, side)`
## 再跑本文件，会看到 [2] 变红（实测见 docs/pvp-api.md 第 15 节）。
##
## 跑法：godot --headless --path . --script res://tools/check_ai_agent_path.gd

const EXPECTED_CHECKS := 26
const SEED := 20261201

var checks := 0
var fails := 0


func _initialize() -> void:
	print("========== AI 走玩家动作入口 自检 ==========")
	var b := _new_battle(SEED)
	_check(int(b.get("_ai_agent_calls")) == 0, "[0] 开跑前代理调用次数为 0")

	print("[1] 逐步断言：每产生一个 AI 动作，经过代理的次数必须 +1")
	var step_mismatch := 0
	var steps := 0
	var last_log_n := 0
	var last_calls := 0
	var guard := 0
	var first_action_seen := false
	while guard < 4000 and not b.is_over():
		guard += 1
		steps += 1
		var before_log: int = (b.ai_action_log as Array).size()
		var before_calls := _calls(b)
		var alive: bool = b.ai_step()
		var after_log: int = (b.ai_action_log as Array).size()
		var after_calls := _calls(b)
		if after_log > before_log:
			# 正常情况一次 ai_step 只做一个动作；做了动作就必须调过代理。
			if after_calls <= before_calls:
				step_mismatch += 1
			first_action_seen = true
		last_log_n = after_log
		last_calls = after_calls
		if not alive:
			break
	_check(steps > 10, "[1] 对局跑了足够多步（%d 步）" % steps)
	_check(first_action_seen, "[1] 对局里 AI 真的做过动作（日志 %d 行）" % last_log_n)
	_check(step_mismatch == 0,
		"[1] 没有「做了动作却没经过代理」的步骤（违规 %d 步）" % step_mismatch)
	_check(last_calls >= last_log_n,
		"[1] 代理调用次数 >= 动作数（%d >= %d）" % [last_calls, last_log_n])
	_check(b.outcome() != "RUNNING", "[1] 对局分出胜负（%s）" % b.outcome())

	print("[2] 代理工厂：两侧都能拿到正确的代理，且真的被用过")
	# 代理不缓存在 Battle 上（会形成 RefCounted 引用环 → 整局泄漏），
	# 所以这里直接问工厂要一个，验证它的 side 参数与类型。
	var ap: PlayerAgent = b._ai_agent_for("player")
	var ae: PlayerAgent = b._ai_agent_for("enemy")
	_check(ap != null and ap is PlayerAgent, "[2] 玩家侧代理类型正确")
	_check(ae != null and ae is PlayerAgent, "[2] 敌方侧代理类型正确")
	_check(ap.side() == "player" and ae.side() == "enemy", "[2] 代理的 side 参数正确")
	_check(ap != ae, "[2] 每次取到的是独立实例（不缓存，避免引用环）")
	_check(int(b.get("_ai_agent_calls")) > 0,
		"[2] 整局里有 %d 次动作经过代理" % int(b.get("_ai_agent_calls")))
	var rj: Array = b.get("ai_rejected")
	_check(rj.is_empty(),
		"[2] 没有「brain 想做、代理认为不合法」的漂移（%d 次）" % rj.size())
	_check(int(b.get("_ai_agent_rejects")) == 0,
		"[2] 代理没有拒绝过任何 AI 请求（%d 次）" % int(b.get("_ai_agent_rejects")))

	print("[3] 翻译层：brain 的动作字典能翻成合法请求")
	var tr := b._brain_to_request({"action": "hq_skill", "effect_id": "sk_x", "target": null})
	_check(str(tr.get("skill_id", "")) == "sk_x", "[3] effect_id → skill_id")
	var card := DataLoader.load_deck("res://data/decks/player_deck.json")[0]
	var tr2 := b._brain_to_request({"action": "deploy", "card": card})
	_check(str(tr2.get("action", "")) == "play_card" and str(tr2.get("card_id", "")) == str(card.id),
		"[3] card → play_card + card_id")
	var tr3 := b._brain_to_request({"action": "move", "unit": null, "index": 2})
	_check(str(tr3.get("to_line", "")) == "front" and int(tr3.get("to_index", -1)) == 2,
		"[3] index → to_line/to_index")
	_check(b._brain_to_request({"action": "nonsense"}).is_empty(), "[3] 未知动作翻译成空字典")

	print("[4] 源码级：AI 执行器里不许出现「直改牌桌」的 core 调用")
	# 运行时对账能抓「做了动作却没计数」，但抓不到「某条罕见分支没被本局触发」。
	# 所以再加一条静态扫描：_ai_exec_* 的函数体里不许出现下列 core 变更函数。
	var forbidden := ["_deploy_unit(", "_play_field_card(", "_play_order_for(",
		"attack_unit(", "use_unit_active(", "use_hq_active(", "play_counter(",
		"move_unit(", "recall_unit(", "end_player_turn(", "_begin_turn("]
	var body := _ai_exec_source()
	var hits: Array = []
	for f in forbidden:
		if body.find(f) >= 0:
			hits.append(f)
	_check(not body.is_empty(), "[4] 扫到了 _ai_exec_* 的源码（%d 字符）" % body.length())
	_check(hits.is_empty(), "[4] 执行器里没有直改牌桌的调用（命中 %s）" % str(hits))

	print("[5] 五种 profile 在同一 seed 下行为可区分")
	var sigs: Dictionary = {}
	for prof in AIBrain.PROFILE_IDS:
		var bb := _new_battle(SEED)
		bb.set_ai_profile("player", prof)
		bb.set_ai_profile("enemy", "midrange")
		var sig := _run_sig(bb)
		sigs[prof] = sig
		_check(str(sig) != "", "[5] %s 跑出了动作序列" % prof)
	var distinct: Array = []
	for prof in AIBrain.PROFILE_IDS:
		if not distinct.has(sigs[prof]):
			distinct.append(sigs[prof])
	_check(distinct.size() >= 4,
		"[5] 五种 profile 至少产出 4 种不同序列（实际 %d 种）" % distinct.size())
	_check(sigs.get("aggressive", "") != sigs.get("control", ""),
		"[5] aggressive 与 control 的序列不同（两者最该有区别）")

	_finish()


## 一局跑完，返回「动作名序列」的签名（用于比较行为差异）。
func _run_sig(b: Battle) -> String:
	var names: Array = []
	var guard := 0
	while guard < 4000 and not b.is_over():
		guard += 1
		if not b.ai_step():
			break
	for row in b.ai_action_log:
		names.append(str(row.get("phase", "")))
	return ",".join(names)


## 把 battle.gd 里所有 `_ai_exec_*` 的**函数体**拼起来（静态扫描用）。
##
## 逐个函数切到「下一个顶格 func 为止」—— 不能简单地 split 一次然后拼到文件尾，
## 那样会把 _ai_exec_* 之后的全部 core 函数（play_card / attack_unit / move_unit …）
## 都算进来，扫描必然假红。第一版就是栽在这里。
func _ai_exec_source() -> String:
	var out := ""
	var path := "res://src/core/battle.gd"
	if not FileAccess.file_exists(path):
		return out
	var lines: PackedStringArray = FileAccess.get_file_as_string(path).split("\n")
	var inside := false
	for line in lines:
		var l := str(line)
		# 顶格 `func ` = 新函数的开始（本文件内部函数都顶格，缩进的没有）
		if l.begins_with("func "):
			inside = l.begins_with("func _ai_exec_")
			if inside:
				out += l + "\n"
			continue
		if not inside:
			continue
		# 只留代码区（`#` 之前）：注释里提到这些函数名是合法说明，
		# 不算违规；不剥注释会把「解释为什么不能这么写」误判成违规。
		out += (l.split("#")[0] as String) + "\n"
	return out


func _calls(b: Battle) -> int:
	return int(b.get("_ai_agent_calls"))


func _new_battle(seed_v: int) -> Battle:
	var table := ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")
	var b := Battle.new()
	var me := Unit.from_dict({"id": "player", "name": "旅行者", "hp": 60, "attack": 0})
	var foes: Array[Unit] = [Unit.from_dict({"id": "enemy", "name": "假人", "hp": 9999, "attack": 0})]
	b.setup(me, foes,
		DataLoader.load_deck("res://data/decks/player_deck.json"), table, seed_v,
		DataLoader.load_deck_hq("res://data/decks/player_deck.json"),
		DataLoader.load_deck_hq("res://data/decks/enemy_deck.json"),
		DataLoader.load_deck("res://data/decks/enemy_deck.json"))
	b.set_nation("player", DataLoader.load_deck_nation("res://data/decks/player_deck.json"))
	b.set_nation("enemy", DataLoader.load_deck_nation("res://data/decks/enemy_deck.json"))
	b.ai_sides = {"player": true, "enemy": true}
	b.start_battle()
	b.begin_first_turn()
	return b


func _check(cond: bool, label: String) -> void:
	checks += 1
	if cond:
		print("  [ok]   %s" % label)
	else:
		fails += 1
		print("  [FAIL] %s" % label)


func _finish() -> void:
	print("---------------------------------------")
	if fails == 0:
		print("全部通过")
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, EXPECTED_CHECKS])
	print("PASS" if fails == 0 else "FAIL")
	quit(0 if fails == 0 else 1)
