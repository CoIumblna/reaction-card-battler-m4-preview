extends SceneTree
## M3.6 平衡模拟器：批量跑自动对局，统计胜率 / 回合数 / 超时，输出 CSV。
##
## 用法（项目根目录）：
##   $g = "..\..\..\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe"   # 相对仓库根；或先 set GODOT
##   & $g --headless --path . --script res://tools/balance_sim.gd -- --games 10000 --seed 42 --out res://balance.csv
##
## 参数（都可选）：
##   --games N       对局数，默认 100
##   --seed S        起始种子，默认 42（第 i 局用 seed + i，可复现）
##   --max-turns N   单局最大回合，默认 30
##   --out PATH      输出 CSV 路径（可选；不写就只打印汇总）
##   --units-only    只用单位卡组（默认；E14 之前 AI 不打指令卡，混入指令卡会卡死）
##   --all-cards     用 cards.json 全牌库（E14 做完后可用，目前会大量 RUNNING）
##   --noise P       【第三十三轮·拟人扰动】AI 每步打岔的概率 P（float，默认 0 = 旧行为）。
##                   每局 b.setup(...) 之后写 b.ai_noise = P；同 seed 同 P 完全可复现。
##
## 规格：docs/m3-scope.md §M3.6；报告模板 docs/balance-report.md

const DEFAULT_GAMES := 100
const DEFAULT_SEED := 42
# 40 而不是 30：卡池扩容后，两套高防牌组偶尔会打到 30 回合还没分胜负，
# 那不是平衡问题而是模拟窗口太短（实测同一局 45 回合内能结束）。
const DEFAULT_MAX_TURNS := 40
const PLAYER_HP := 60

var table: ReactionTable


func _initialize() -> void:
	var args := _parse_args(OS.get_cmdline_user_args())
	var games: int = int(args.get("games", DEFAULT_GAMES))
	var seed0: int = int(args.get("seed", DEFAULT_SEED))
	var max_turns: int = int(args.get("max-turns", DEFAULT_MAX_TURNS))
	var out_path: String = str(args.get("out", ""))
	# --noise：_parse_args 把值存成字符串 → float() 解析；不给参数默认 "0"（旧行为）。
	var noise: float = float(str(args.get("noise", "0")))
	# 默认用真实牌组（39 张 + 总部）；--units-only 才回到「全单位卡堆砌」的旧口径。
	var units_only: bool = bool(args.get("units-only", false))
	var real_decks: bool = not units_only

	table = ReactionTable.new()
	if not table.load_from_file("res://data/tables/reactions.json"):
		printerr("[balance_sim] 反应表加载失败")
		quit(2)
		return
	var all_cards: Array = DataLoader.load_cards()
	var base_deck: Array = []
	var enemy_deck: Array = []
	# --deck-a / --deck-b：指定两套真实牌组（七国互打用）。
	# 不带这两个参数时是镜像对局（旧行为），量的是「卡池平衡 + 先后手」。
	var deck_a := str(args.get("deck-a", ""))
	var deck_b := str(args.get("deck-b", ""))
	var hq_a: Dictionary = {}
	var hq_b: Dictionary = {}
	# 【2026-12-12 修 bug】原来这里写完 base_deck/enemy_deck 之后把 real_decks 置 false，
	# 而文件末尾有 `if not real_decks: base_deck = _build_deck(all_cards, true)` ——
	# 于是 --deck-a/--deck-b **从来没生效过**：参数解析正确、牌组也读出来了，
	# 紧接着就被全卡池覆盖。表现是「换任何两套牌组，胜率都一样」（我自己就被它骗过两次：
	# deck_01 vs deck_02 和两个消融变体都报 43.3%，因为跑的根本是同一副 177 张单位牌堆）。
	# 现在用一个独立标志 explicit_decks，谁都不许覆盖已解析的牌组。
	var explicit_decks: bool = deck_a != ""
	if explicit_decks:
		base_deck = DataLoader.load_deck("res://data/decks/%s" % deck_a)
		hq_a = DataLoader.load_deck_hq("res://data/decks/%s" % deck_a)
		enemy_deck = DataLoader.load_deck("res://data/decks/%s" % (deck_b if deck_b != "" else deck_a))
		hq_b = DataLoader.load_deck_hq("res://data/decks/%s" % (deck_b if deck_b != "" else deck_a))
		if base_deck.is_empty() or enemy_deck.is_empty():
			printerr("[balance_sim] --deck-a/--deck-b 读不出牌组")
			quit(2)
			return
		real_decks = false
	if real_decks:
		base_deck = DataLoader.load_deck("res://data/decks/player_deck.json")
		# 镜像对局：两边同牌组同总部，量出来的胜率才是「卡池平衡 + 先后手」，
		# 不含「敌方牌组更强/总部血更多」这种与平衡无关的偏差。
		# 想测真实对局（玩家牌组 vs 某套敌方牌组）就加 --vs-enemy。
		if bool(args.get("vs-enemy", false)):
			enemy_deck = DataLoader.load_deck("res://data/decks/enemy_deck.json")
		else:
			enemy_deck = base_deck
		if base_deck.is_empty() or enemy_deck.is_empty():
			printerr("[balance_sim] 真实牌组读不出来，回落到全卡池")
			real_decks = false
	if not real_decks and not explicit_decks:
		base_deck = _build_deck(all_cards, true)
		enemy_deck = base_deck
	if base_deck.is_empty():
		printerr("[balance_sim] 牌库为空")
		quit(2)
		return

	print("[balance_sim] games=%d seed=%d max_turns=%d noise=%s 玩家牌组=%d 张 敌方牌组=%d 张 显式牌组=%s" % [
		games, seed0, max_turns, str(noise), base_deck.size(), enemy_deck.size(), str(explicit_decks)])
	var win := 0
	var lose := 0
	var running := 0
	var turns_sum := 0
	# 先手 / 后手分开统计（M3.8 先手补偿的判据，见 implementation-tasks §43.B）。
	# 「先手侧赢」= 走先手的那一方赢：玩家先手时 = WIN，敌方先手时 = LOSE。
	var first_win := 0
	var first_lose := 0
	var second_win := 0
	var second_lose := 0
	var rows: Array[String] = []
	var started := Time.get_ticks_msec()

	for i in range(games):
		var seed_value := seed0 + i
		var b := Battle.new()
		var player := Unit.from_dict({ "id": "player", "name": "旅行者", "hp": PLAYER_HP })
		var enemy := Unit.from_dict({ "id": "enemy", "name": "训练假人", "hp": 9999 })
		var enemies: Array[Unit] = [enemy]
		b.setup(player, enemies, base_deck, table, seed_value, hq_a, hq_b, enemy_deck)
		# 【第三十三轮·拟人扰动】噪声是「每局配置」：setup 之后、start_battle 之前设。
		b.ai_noise = noise
		# 带指定牌组时还要把「主国」告诉 core，否则国情值/流派技能/至冬体系作战都不生效。
		if deck_a != "":
			b.set_nation("player", DataLoader.load_deck_nation("res://data/decks/%s" % deck_a))
			b.set_nation("enemy", DataLoader.load_deck_nation(
				"res://data/decks/%s" % (deck_b if deck_b != "" else deck_a)))
		var result := b.run_auto(max_turns)
		turns_sum += b.turn
		var player_first: bool = b.first_move == "player"
		match result:
			"WIN":
				win += 1
				if player_first:
					first_win += 1
				else:
					second_win += 1
			"LOSE":
				lose += 1
				if player_first:
					first_lose += 1
				else:
					second_lose += 1
			_:
				running += 1
		rows.append("%d,%d,%s,%d,%s" % [i, seed_value, result, b.turn, "first" if player_first else "second"])

	var elapsed := Time.get_ticks_msec() - started
	var winrate := 0.0
	if games > 0:
		winrate = float(win) / float(games) * 100.0
	var avg_turns := 0.0
	if games > 0:
		avg_turns = float(turns_sum) / float(games)

	print("================ 结果 ================")
	print("对局 %d 场，用时 %.1f 秒" % [games, float(elapsed) / 1000.0])
	print("WIN %d / LOSE %d / RUNNING %d" % [win, lose, running])
	print("玩家胜率 %.1f%%（目标 45%%–60%%）" % winrate)
	print("平均回合 %.1f（目标 8–20）" % avg_turns)
	print("超时/RUNNING %.1f%%（目标 < 1%%）" % (float(running) / max(1, games) * 100.0))
	# 先手/后手分开统计：M3.8 的判据是「两侧各自都在 42%–58%」，
	# 只看总胜率会掩盖「先手全赢」这种结构性问题（§43.B.1 步 1）。
	var fg := first_win + first_lose
	var sg := second_win + second_lose
	var f_first := 100.0 * float(first_win) / float(fg) if fg > 0 else NAN
	var s_first := 100.0 * float(second_lose) / float(sg) if sg > 0 else NAN
	if fg > 0:
		print("先手局 %d 场：玩家先手 %d 胜 / %d 负 → 先手侧胜率 %.1f%%" % [fg, first_win, first_lose, f_first])
	else:
		print("先手局 0 场（该样本里没有玩家先手的局）")
	if sg > 0:
		print("后手局 %d 场：玩家后手 %d 胜 / %d 负 → 先手侧胜率 %.1f%%" % [sg, second_win, second_lose, s_first])
	else:
		print("后手局 0 场（该样本里没有玩家后手的局）")
	if fg > 0 and sg > 0:
		print("先手侧胜率（两侧加权）%.1f%%（目标 42%%–58%%）" % ((float(first_win) + float(second_lose)) / float(fg + sg) * 100.0))

	if out_path != "":
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		if f == null:
			printerr("[balance_sim] 无法写入 CSV：%s" % out_path)
			quit(2)
			return
		f.store_line("game,seed,winner,turns,first_move_side")
		for r in rows:
			f.store_line(r)
		f.close()
		print("CSV：%s（%d 行）" % [out_path, rows.size()])

	if running > 0:
		printerr("[balance_sim] 警告：有 %d 局 RUNNING（没打完），平衡数据会偏" % running)
	quit(0)


func _parse_args(raw: Array) -> Dictionary:
	var out := {}
	var i := 0
	while i < raw.size():
		var a := str(raw[i])
		if a == "--units-only":
			out["all-cards"] = false
			i += 1
		elif a == "--all-cards":
			out["all-cards"] = true
			i += 1
		elif a.begins_with("--") and i + 1 < raw.size():
			out[a.substr(2)] = str(raw[i + 1])
			i += 2
		else:
			i += 1
	return out


## 目前 AI 不打指令卡（E14 之前），默认只留单位卡，否则手牌会被指令卡塞满、对局永远 RUNNING。
func _build_deck(all_cards: Array, units_only: bool) -> Array:
	var deck: Array = []
	for c in all_cards:
		if units_only and c.type != "unit":
			continue
		deck.append(c)
	return deck
