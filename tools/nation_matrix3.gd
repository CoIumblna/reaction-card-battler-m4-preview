extends SceneTree
## 七国两两对打矩阵（单进程版）。
##
## 为什么重写：原来的 tools/nation_matrix2.sh 每对开一个 Godot 进程
## （42 对 × 每局 ~0.8s + 每个进程 3s 启动），30 局/对要跑 13 分钟以上，
## 而且 42 次冷启动把测量时间全部浪费在进程初始化上。
## 这个版本在一个进程里跑完全部组合：同样的对局数只要 1/3 时间。
##
## 用法：
##   $g --headless --path . --script res://tools/nation_matrix3.gd -- --games 12 --seed 42
##   --games 每对局数（默认 12；±14% 误差，只用来抓「明显偏强/偏弱」）
##   --seed  起始种子（默认 42）
##
## 输出：7×7 矩阵，行=我方主国，列=敌方主国，格=我方胜率。
## 另外给出「每国平均胜率」（它自己的 6 场）与「该国国情值到 T3/T6 的中位回合」。

const PLAYER_HP := 60
const DECKS := [
	"deck_01.json", "deck_02.json", "deck_03.json", "deck_04.json",
	"deck_05.json", "deck_06.json", "deck_07.json",
]
const NAMES := ["蒙德", "璃月", "稻妻", "须弥", "枫丹", "纳塔", "至冬"]

var table: ReactionTable


func _initialize() -> void:
	var args := _parse_args(OS.get_cmdline_user_args())
	var games: int = int(args.get("games", 12))
	var seed0: int = int(args.get("seed", 42))
	var max_turns: int = int(args.get("max-turns", 40))

	table = ReactionTable.new()
	if not table.load_from_file("res://data/tables/reactions.json"):
		printerr("[nation_matrix3] 反应表加载失败")
		quit(2)
		return

	var n := DECKS.size()
	# rows[i][j] = 我方 i 对敌方 j 的胜场数 / 总局数
	var wins: Array = []
	var tot: Array = []
	for i in range(n):
		var wr: Array = []
		var tr: Array = []
		for j in range(n):
			wr.append(0)
			tr.append(0)
		wins.append(wr)
		tot.append(tr)

	# 每国：本国国情值第一次达到 3 / 6 的回合数（用于量「涨得多快」）
	var pace3: Array = []
	var pace6: Array = []
	for i in range(n):
		pace3.append([])
		pace6.append([])

	var started := Time.get_ticks_msec()
	for i in range(n):
		for j in range(n):
			if i == j:
				continue
			var deck_a: Array = DataLoader.load_deck("res://data/decks/%s" % DECKS[i])
			var deck_b: Array = DataLoader.load_deck("res://data/decks/%s" % DECKS[j])
			if deck_a.is_empty() or deck_b.is_empty():
				printerr("[nation_matrix3] 牌组读不出来：%s / %s" % [DECKS[i], DECKS[j]])
				continue
			var hq_a := DataLoader.load_deck_hq("res://data/decks/%s" % DECKS[i])
			var hq_b := DataLoader.load_deck_hq("res://data/decks/%s" % DECKS[j])
			var nat_a := DataLoader.load_deck_nation("res://data/decks/%s" % DECKS[i])
			var nat_b := DataLoader.load_deck_nation("res://data/decks/%s" % DECKS[j])
			for g in range(games):
				var b := Battle.new()
				var player := Unit.from_dict({ "id": "player", "name": "旅行者", "hp": PLAYER_HP })
				var enemy := Unit.from_dict({ "id": "enemy", "name": "训练假人", "hp": 9999 })
				var enemies: Array[Unit] = [enemy]
				b.setup(player, enemies, deck_a, table, seed0 + g, hq_a, hq_b, deck_b)
				b.set_nation("player", nat_a)
				b.set_nation("enemy", nat_b)
				var result := b.run_auto(max_turns)
				tot[i][j] += 1
				if result == "WIN":
					wins[i][j] += 1
				# 记节奏：这一局里 i 方第一次到 3 / 6 的回合
				var c: int = int(b.nation_charge.get("player", 0))
				var claimed: Array = b.nation_claimed.get("player", [])
				if claimed.has(3) and not (pace3[i] as Array).has(b.turn):
					(pace3[i] as Array).append(b.turn)
				if claimed.has(6) and not (pace6[i] as Array).has(b.turn):
					(pace6[i] as Array).append(b.turn)

	var elapsed := (Time.get_ticks_msec() - started) / 1000.0
	print("================ 七国矩阵（每对 %d 局，%d 秒）================" % [games, int(elapsed)])
	var head := "            "
	for j in range(n):
		head += "%8s" % NAMES[j]
	head += "   平均"
	print(head)
	var avgs: Array = []
	for i in range(n):
		var line := "%-10s" % NAMES[i]
		var s := 0
		var c2 := 0
		for j in range(n):
			if i == j:
				line += "%8s" % "-"
				continue
			var p: float = 100.0 * float(wins[i][j]) / float(max(1, int(tot[i][j])))
			line += "%7.0f%%" % p
			s += int(wins[i][j])
			c2 += int(tot[i][j])
		var avg: float = 100.0 * float(s) / float(max(1, c2))
		avgs.append(avg)
		line += "%7.0f%%" % avg
		print(line)
	print()
	print("================ 国情值节奏（第一次达到阈值的中位回合）================")
	for i in range(n):
		var a3: Array = pace3[i]
		var a6: Array = pace6[i]
		a3.sort()
		a6.sort()
		var m3 := _median(a3)
		var m6 := _median(a6)
		print("%-8s T3 %s（%d 局达到）  T6 %s（%d 局达到）" % [
			NAMES[i], ("%.1f" % m3) if m3 >= 0 else "-", a3.size(),
			("%.1f" % m6) if m6 >= 0 else "-", a6.size()])
	print()
	print("判据：平均胜率 50%%=公平；>58%% 偏强；<42%% 偏弱。")
	quit(0)


func _median(arr: Array) -> float:
	if arr.is_empty():
		return -1.0
	var mid := arr.size() / 2
	if arr.size() % 2 == 1:
		return float(arr[mid])
	return (float(arr[mid - 1]) + float(arr[mid])) / 2.0


func _parse_args(argv: PackedStringArray) -> Dictionary:
	var out: Dictionary = {}
	var i := 0
	while i < argv.size():
		var a := str(argv[i])
		if a.begins_with("--"):
			var key := a.substr(2)
			if i + 1 < argv.size() and not str(argv[i + 1]).begins_with("--"):
				out[key] = str(argv[i + 1])
				i += 2
				continue
			out[key] = true
		i += 1
	return out
