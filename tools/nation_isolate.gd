extends SceneTree
## 国情值 / 总部技能 的「纯机制」强度测量。
##
## 为什么需要它：`nation_matrix3.gd` 用的是「deck_0N 打 deck_0M」，
## 量出来的胜负同时混了**牌组强度**和**国情机制强度**两件事。
## 蒙德 88% 到底是「deck_01 强」还是「自由国情值太猛」，那个矩阵分不出来。
##
## 这个脚本固定**同一套牌组**（默认 deck_01）给双方，只换 nation_id：
##   → 唯一变量就是国情值规则 + 总部技能 + 流派技能。
## 镜像同国必须 ~50%（对称性自检，跑歪了说明脚本有 bug）。
##
## 用法：
##   $g --headless --path . --script res://tools/nation_isolate.gd -- --games 16 --seed 42
##   --deck   双方共用的牌组文件（默认 deck_01.json）
##   --games  每个对阵的局数（默认 16）
##   --seed   起始种子
##
## 输出：行=我方 nation，列=敌方 nation，格=我方胜率。

const PLAYER_HP := 60
const NATIONS := ["mondstadt", "liyue", "inazuma", "sumeru", "fontaine", "natlan", "snezhnaya"]
const NAMES := ["蒙德", "璃月", "稻妻", "须弥", "枫丹", "纳塔", "至冬"]

var table: ReactionTable


func _initialize() -> void:
	var args := _parse_args(OS.get_cmdline_user_args())
	var games: int = int(args.get("games", 16))
	var seed0: int = int(args.get("seed", 42))
	var max_turns: int = int(args.get("max-turns", 40))
	var deck_file := str(args.get("deck", "deck_01.json"))

	table = ReactionTable.new()
	if not table.load_from_file("res://data/tables/reactions.json"):
		printerr("[nation_isolate] 反应表加载失败")
		quit(2)
		return

	var deck: Array = DataLoader.load_deck("res://data/decks/%s" % deck_file)
	if deck.is_empty():
		printerr("[nation_isolate] 牌组读不出来：%s" % deck_file)
		quit(2)
		return
	# 同一套牌组 → 同一张总部会被两边共用；总部必须属于主国，
	# 所以每国要换成自己国的总部（否则 set_nation 与总部国不符）。
	var n := NATIONS.size()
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

	var started := Time.get_ticks_msec()
	for i in range(n):
		for j in range(n):
			var hq_a := DataLoader.load_hq("hq_nat_%s" % NATIONS[i])
			var hq_b := DataLoader.load_hq("hq_nat_%s" % NATIONS[j])
			for g in range(games):
				var b := Battle.new()
				var player := Unit.from_dict({ "id": "player", "name": "旅行者", "hp": PLAYER_HP })
				var enemy := Unit.from_dict({ "id": "enemy", "name": "训练假人", "hp": 9999 })
				var enemies: Array[Unit] = [enemy]
				b.setup(player, enemies, deck, table, seed0 + g, hq_a, hq_b, deck)
				b.set_nation("player", NATIONS[i])
				b.set_nation("enemy", NATIONS[j])
				var result := b.run_auto(max_turns)
				tot[i][j] += 1
				if result == "WIN":
					wins[i][j] += 1

	var elapsed := (Time.get_ticks_msec() - started) / 1000.0
	print("======== 纯机制矩阵：双方同牌组 %s，仅换国情（每对 %d 局，%d 秒）========" % [
		deck_file, games, int(elapsed)])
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
			var p: float = 100.0 * float(wins[i][j]) / float(max(1, int(tot[i][j])))
			line += "%7.0f%%" % p
			s += int(wins[i][j])
			c2 += int(tot[i][j])
		var avg: float = 100.0 * float(s) / float(max(1, c2))
		avgs.append(avg)
		line += "%7.0f%%" % avg
		print(line)
	print()
	print("镜像格（对角）应 ~50%%，偏差 >8%% 说明种子数不足或脚本有 bug。")
	print("判据：平均 >58%% 该机制偏强；<42%% 偏弱。")
	quit(0)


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
