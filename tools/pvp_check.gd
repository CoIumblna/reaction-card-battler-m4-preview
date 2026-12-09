extends SceneTree
## PvP 接口自检：两个 PlayerAgent 各自驱动一侧，打完一整局。
##
## 【为什么需要它】
## player_agent.gd 的价值全在「和 UI 走同一条动作入口」。
## 这件事没有任何单点测试能证明 —— 只有当**两个代理互相下完整一局**，
## 全程不碰任何内部字段、不产生任何非法动作，才能说明这条路真能走通。
##
## 【它检查什么】
##   · 两个代理从开局下到分出胜负（RUNNING = 卡死 / 超回合，算失败）
##   · 每一步 do_action() 都返回 ok=true（非法动作 = 失败，并把原因打出来）
##   · 每一步 view() 都是纯读：连调两次结果完全一致
##   · 敌方 view() 不泄露玩家手牌（只能看到张数，不能看到牌）
##   · 对局结束后两边都不再有任何合法动作（不会「死人还在下棋」）
##   · 单步模式真的生效：ai_sides 全 false 时 ai_step() 恒为 no-op
##
## 用法：godot --headless --path . --script res://tools/pvp_check.gd [-- --seed 7]

const MAX_STEPS := 4000
const MAX_TURNS := 80
## 断言条数必须恒定（循环里的 _check 只在失败时执行，所以成功路径是 18 条）。
## 仓库约定：tools/*_check.gd 声明 EXPECTED_CHECKS，项数漏跑时会显式报错而不是假绿。
const EXPECTED_CHECKS := 18

var _checks := 0
var _fails := 0
var _problems: Array = []


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var seed_value := 7
	var i := 0
	while i < args.size():
		if str(args[i]) == "--seed" and i + 1 < args.size():
			seed_value = int(args[i + 1])
			i += 2
		else:
			i += 1

	var table := ReactionTable.new()
	if not table.load_from_file("res://data/tables/reactions.json"):
		printerr("[pvp] 反应表加载失败")
		quit(2)
		return

	print("[pvp] 自对弈：player_deck vs enemy_deck（seed=%d）" % seed_value)
	var run := _play_one(table, seed_value)

	print("---------------------------------------")
	print("回合数：%d" % int(run["turns"]))
	print("动作数：%d" % int(run["actions"]))
	print("胜负：%s（先手 %s）" % [str(run["result"]), str(run["first"])])
	if _checks != EXPECTED_CHECKS:
		_fails += 1
		_problems.append("断言条数 %d != EXPECTED_CHECKS %d（有检查被跳过）" % [_checks, EXPECTED_CHECKS])
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [_checks, _fails, EXPECTED_CHECKS])
	if _fails > 0:
		for p in _problems:
			print("  · " + str(p))
	print("PASS" if _fails == 0 else "FAIL")
	quit(0 if _fails == 0 else 1)


func _check(cond: bool, msg: String) -> bool:
	_checks += 1
	if not cond:
		_fails += 1
		_problems.append(msg)
	return cond


func _play_one(table: ReactionTable, seed_value: int) -> Dictionary:
	# ---------------------------------------------------------------- 建局
	var b := Battle.new()
	var p := Unit.from_dict({"id": "p", "name": "蓝方", "hp": 60})
	var e := Unit.from_dict({"id": "e", "name": "红方", "hp": 60})
	var foes: Array[Unit] = [e]
	var d1: Array = DataLoader.load_deck("res://data/decks/player_deck.json")
	var d2: Array = DataLoader.load_deck("res://data/decks/enemy_deck.json")
	var h1: Dictionary = DataLoader.load_deck_hq("res://data/decks/player_deck.json")
	var h2: Dictionary = DataLoader.load_deck_hq("res://data/decks/enemy_deck.json")
	b.setup(p, foes, d1, table, seed_value, h1, h2, d2)
	b.set_nation("player", DataLoader.load_deck_nation("res://data/decks/player_deck.json"))
	b.set_nation("enemy", DataLoader.load_deck_nation("res://data/decks/enemy_deck.json"))

	# ---------------------------------------------------------------- 单步模式
	# 两个玩家都交给外部驱动。这一步是 PvP 的前提：如果 ai_sides 还有 true，
	# 内置 AI 会和代理抢方向盘。
	b.ai_sides = {"player": false, "enemy": false}
	b.start_battle()

	var blue := PlayerAgent.new(b, "player")
	var red := PlayerAgent.new(b, "enemy")
	var first := str(b.snapshot().get("first_move", ""))
	var start := red.begin_pvp()
	_check(bool(start.get("ok", false)), "begin_pvp 失败：%s" % str(start.get("reason", "")))
	_check(not b.is_opening(), "begin_pvp 之后仍在换牌阶段")

	# ---------------------------------------------------------------- 纯读性（开局）
	_check(_view_is_pure(blue), "开局 蓝方 view() 不是纯读")
	_check(_view_is_pure(red), "开局 红方 view() 不是纯读")

	# ---------------------------------------------------------------- 不窥探对手手牌
	var bv: Dictionary = blue.view()
	var rv: Dictionary = red.view()
	_check(int(rv.get("opponent_hand_size", -1)) == int(bv.get("hand_size", -2)),
		"红方看到的对手手牌张数 %d ≠ 蓝方实际手牌 %d" % [
			int(rv.get("opponent_hand_size", -1)), int(bv.get("hand_size", -2))])
	_check(int(bv.get("opponent_hand_size", -1)) == int(rv.get("hand_size", -2)),
		"蓝方看到的对手手牌张数 ≠ 红方实际手牌")
	# 敌方 view 的 hand 只能是它自己的那几张；内容必须和蓝方手牌不同
	_check(not _same_cards(rv.get("hand", []), bv.get("hand", [])),
		"红方 view().hand 与蓝方手牌内容相同（疑似泄露）")
	_check(not rv.has("player_hand") and not rv.has("enemy_hand"),
		"红方 view() 暴露了原始手牌字段")

	# ---------------------------------------------------------------- 对弈主循环
	var steps := 0
	var actions := 0
	var illegal := 0
	var stale_views := 0
	while not b.is_over() and b.turn <= MAX_TURNS and steps < MAX_STEPS:
		steps += 1
		var mover: PlayerAgent = blue if blue.is_my_turn() else (red if red.is_my_turn() else null)
		if mover == null:
			_check(false, "第 %d 步卡死：既不是蓝方回合也不是红方回合（turn_owner=%s）" % [
				steps, str(b.snapshot().get("turn_owner", ""))])
			break

		# 纯读性：每一步都验一次（连调两次必须完全一致）
		if not _view_is_pure(mover):
			stale_views += 1
			if stale_views <= 3:
				_check(false, "第 %d 步 %s view() 不是纯读" % [steps, mover.side()])

		var acts: Array = mover.legal_actions()
		if acts.is_empty():
			_check(false, "第 %d 步 %s 没有合法动作（连 end 都没有）" % [steps, mover.side()])
			break

		var pick: Dictionary = _pick(acts)
		var r: Dictionary = mover.do_action(pick)
		actions += 1
		if not bool(r.get("ok", false)):
			illegal += 1
			if illegal <= 5:
				_check(false, "第 %d 步 %s 非法动作 %s → %s（%s）" % [
					steps, mover.side(), str(pick.get("action", "")),
					str(r.get("reason", "")), str(r.get("detail", {}))])

	_check(stale_views == 0, "共 %d 步 view() 不是纯读" % stale_views)
	_check(illegal == 0, "共 %d 个非法动作" % illegal)

	# ---------------------------------------------------------------- 结局
	var result: String = b.outcome()
	_check(result != "RUNNING", "对局没分出胜负（seed=%d, turn=%d）" % [seed_value, b.turn])
	_check(b.is_over(), "outcome=%s 但 is_over() 为 false" % result)
	_check(b.turn <= MAX_TURNS, "回合数 %d 超出上限 %d" % [b.turn, MAX_TURNS])

	# 结束后两边都不该再有动作
	_check(blue.legal_actions().is_empty(), "对局结束后蓝方仍有合法动作")
	_check(red.legal_actions().is_empty(), "对局结束后红方仍有合法动作")
	_check(not blue.is_my_turn() and not red.is_my_turn(), "对局结束后仍有人 is_my_turn()")

	# 单步模式：ai_sides 全 false 时 ai_step() 必须是 no-op
	var log_before: int = (b.log_lines as Array).size()
	var moved: bool = b.ai_step()
	_check(not moved, "ai_sides 全 false 时 ai_step() 仍返回 true")
	_check((b.log_lines as Array).size() == log_before, "ai_sides 全 false 时 ai_step() 改动了战报")

	return {
		"turns": b.turn,
		"actions": actions,
		"result": result,
		"first": first,
	}


## 最简单的策略：能打总部就打总部 → 出最低费单位 → 用最便宜的技能 → 交回合。
## 故意写得很笨：它只证明「接口能用」，不证明「AI 会下棋」。
func _pick(acts: Array) -> Dictionary:
	var best: Dictionary = {}
	var best_score := -1
	for a in acts:
		if typeof(a) != TYPE_DICTIONARY:
			continue
		var s := _score(a)
		if s > best_score:
			best_score = s
			best = a
	return best


func _score(a: Dictionary) -> int:
	match str(a.get("action", "")):
		"attack":
			var t = a.get("target")
			if t is Unit and (t as Unit).is_hq:
				return 100
			return 80
		"play_card":
			var c = a.get("card")
			if c == null:
				return 10
			# 费用越低越先出（同费时单位卡优先）
			var base := 40 - int(c.cost) * 2
			if str(c.type) == "unit":
				base += 6
			return base
		"skill":
			return 60
		"hq_skill":
			return 55
		"play_counter":
			return 50
		"move":
			return 30
		"recall":
			return 5
		"end":
			return 0
	return 0


## view() 纯读判据：连调两次，字典内容必须完全一致。
## 注意 Dictionary 的 == 在 GDScript 里是**内容比较**（逐键逐值），
## 而里面的 Unit 是对象引用，同一次调用之间是同一个引用，所以比得出来。
func _view_is_pure(agent: PlayerAgent) -> bool:
	var a: Dictionary = agent.view()
	var b: Dictionary = agent.view()
	return a == b


func _same_cards(x, y) -> bool:
	var ax: Array = x if typeof(x) == TYPE_ARRAY else []
	var ay: Array = y if typeof(y) == TYPE_ARRAY else []
	if ax.size() != ay.size():
		return false
	if ax.is_empty():
		return false
	for i in range(ax.size()):
		var ca = ax[i]
		var cb = ay[i]
		if ca == null or cb == null:
			return false
		if str(ca.id) != str(cb.id):
			return false
	return true
