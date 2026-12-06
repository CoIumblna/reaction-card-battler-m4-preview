extends SceneTree
## 多 seed 对局 fuzz：真实牌组 × 真实总部 × 真实 AI，30 局跑完检查状态卫生。
##
## 【为什么需要它】
## 单测和 unit_audit 都是「单点验证」：造一个场景、验一条规则。
## 但很多 bug 只在**长局状态累积**后才暴露 —— 这次就抓到两个：
##   · AI 把场地牌（type=field）当单位部署 → 棋盘上留下 hp=0 的幽灵单位；
##   · 空牌库建局导致 is_over 提前为真 → 所有主动技能被门卫静默拒掉。
## 两者都不会让任何既有测试变红。
##
## 【它检查什么】每局结束（含中途卡死）检查：
##   · 结果只能是 WIN/LOSE（RUNNING = 卡死或超回合）
##   · 棋盘上没有 hp<=0 的非总部单位（幽灵）
##   · 所有单位的 hp/max_hp/attack 不是 NaN/INF、不是负数
##   · 手牌不超上限、指挥点在 0~KREDIT_CAP、回合数在窗口内
##
## 用法：godot --headless --path . --script res://tools/fuzz_check.gd [-- --games 30]

const DEFAULT_GAMES := 30
var _fails := 0
var _checks := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var games := DEFAULT_GAMES
	var i := 0
	while i < args.size():
		if str(args[i]) == "--games" and i + 1 < args.size():
			games = int(args[i + 1])
			i += 2
		else:
			i += 1

	var table := ReactionTable.new()
	if not table.load_from_file("res://data/tables/reactions.json"):
		printerr("[fuzz] 反应表加载失败")
		quit(2)
		return

	var tally := {"WIN": 0, "LOSE": 0, "RUNNING": 0}
	var bad_seeds: Array = []
	print("[fuzz] %d 局（player_deck vs enemy_deck，真实总部与主国）" % games)
	for s in range(1, games + 1):
		var probs := _run_one(table, s, tally)
		if not probs.is_empty():
			bad_seeds.append(s)
			_fails += 1
			print("  seed %-3d FAIL：%s" % [s, "；".join(probs)])
		_checks += 1

	print("---------------------------------------")
	print("结果分布：%s" % str(tally))
	print("共 %d 局，失败 %d 局" % [_checks, _fails])
	print("CHECKS=%d FAILS=%d" % [_checks, _fails])
	if _fails > 0:
		print("坏 seed：%s" % str(bad_seeds))
	print("PASS" if _fails == 0 else "FAIL")
	quit(0 if _fails == 0 else 1)


func _run_one(table: ReactionTable, seed_value: int, tally: Dictionary) -> Array:
	var probs: Array = []
	var b := Battle.new()
	var p := Unit.from_dict({"id": "p", "name": "旅行者", "hp": 60})
	var e := Unit.from_dict({"id": "e", "name": "训练假人", "hp": 60})
	var foes: Array[Unit] = [e]
	var d1: Array = DataLoader.load_deck("res://data/decks/player_deck.json")
	var d2: Array = DataLoader.load_deck("res://data/decks/enemy_deck.json")
	var h1: Dictionary = DataLoader.load_deck_hq("res://data/decks/player_deck.json")
	var h2: Dictionary = DataLoader.load_deck_hq("res://data/decks/enemy_deck.json")
	b.setup(p, foes, d1, table, seed_value, h1, h2, d2)
	b.set_nation("player", DataLoader.load_deck_nation("res://data/decks/player_deck.json"))
	b.set_nation("enemy", DataLoader.load_deck_nation("res://data/decks/enemy_deck.json"))

	var r: String = b.run_auto(40)
	tally[r] = int(tally.get(r, 0)) + 1
	if r == "RUNNING":
		probs.append("没打完（RUNNING）")
	for line in Board.LINES:
		for u in b.board.units_in(line):
			if u == null:
				continue
			if u.hp <= 0 and not u.is_hq:
				probs.append("幽灵单位 %s.hp=%d" % [str(u.id), u.hp])
			if is_nan(float(u.hp)) or is_inf(float(u.hp)) \
					or is_nan(float(u.attack)) or is_inf(float(u.attack)):
				probs.append("坏数 %s（hp=%s atk=%s）" % [str(u.id), str(u.hp), str(u.attack)])
			if u.attack < 0 or u.max_hp < 0:
				probs.append("负数 %s（hp=%d atk=%d）" % [str(u.id), u.hp, u.attack])
	var hs: int = (b.hand as Array).size()
	if hs > Battle.MAX_HAND:
		probs.append("手牌 %d 超上限 %d" % [hs, Battle.MAX_HAND])
	if int(b.energy) < 0 or int(b.energy) > Battle.KREDIT_CAP:
		probs.append("指挥点越界 %d" % int(b.energy))
	if b.turn < 1 or b.turn > 40:
		probs.append("回合数异常 %d" % b.turn)
	if (b.log_lines as Array).is_empty():
		probs.append("战报为空（对局没真正进行）")
	return probs
