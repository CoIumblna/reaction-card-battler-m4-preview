extends SceneTree
## 牌组强度矩阵：两国都用**同一个国家机制**（默认 mondstadt），只换牌组。
##
## 为什么：`nation_matrix3.gd` 的「蒙德 88%」到底是 deck_01 强，还是蒙德国情强，
## 那个矩阵分不出来。把国家固定住、只换牌组，胜率差就只剩牌组本身。
##
## 用法：
##   $g --headless --path . --script res://tools/deck_matrix.gd -- --games 10 --seed 42
##   --nation 双方共用的国家机制（默认 mondstadt，避开各国机制干扰）
##   --games  每对局数

const PLAYER_HP := 60
const DECKS := [
	"deck_01.json", "deck_02.json", "deck_03.json", "deck_04.json",
	"deck_05.json", "deck_06.json", "deck_07.json",
]
const NAMES := ["deck01", "deck02", "deck03", "deck04", "deck05", "deck06", "deck07"]

var table: ReactionTable


func _initialize() -> void:
	var args := _parse_args(OS.get_cmdline_user_args())
	var games: int = int(args.get("games", 10))
	var seed0: int = int(args.get("seed", 42))
	var max_turns: int = int(args.get("max-turns", 40))
	var nation := str(args.get("nation", "mondstadt"))

	table = ReactionTable.new()
	if not table.load_from_file("res://data/tables/reactions.json"):
		printerr("[deck_matrix] 反应表加载失败")
		quit(2)
		return
	var hq := DataLoader.load_hq("hq_nat_%s" % nation)
	if hq.is_empty():
		hq = DataLoader.load_hq("hq_default")

	var n := DECKS.size()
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
		var deck_a: Array = DataLoader.load_deck("res://data/decks/%s" % DECKS[i])
		for j in range(n):
			var deck_b: Array = DataLoader.load_deck("res://data/decks/%s" % DECKS[j])
			if deck_a.is_empty() or deck_b.is_empty():
				continue
			for g in range(games):
				var b := Battle.new()
				var player := Unit.from_dict({ "id": "player", "name": "旅行者", "hp": PLAYER_HP })
				var enemy := Unit.from_dict({ "id": "enemy", "name": "训练假人", "hp": 9999 })
				var enemies: Array[Unit] = [enemy]
				b.setup(player, enemies, deck_a, table, seed0 + g, hq, hq, deck_b)
				b.set_nation("player", nation)
				b.set_nation("enemy", nation)
				var result := b.run_auto(max_turns)
				tot[i][j] += 1
				if result == "WIN":
					wins[i][j] += 1

	var elapsed := (Time.get_ticks_msec() - started) / 1000.0
	print("======== 牌组强度矩阵：双方同国 %s，只换牌组（每对 %d 局，%d 秒）========" % [
		nation, games, int(elapsed)])
	var head := "            "
	for j in range(n):
		head += "%8s" % NAMES[j]
	head += "   平均"
	print(head)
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
		line += "%7.0f%%" % avg
		print(line)
	print()
	print("对角格应 ~50%。平均 >58% 说明这套牌组本身偏强（与国情值无关）。")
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
