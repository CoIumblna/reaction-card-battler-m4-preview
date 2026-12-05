extends SceneTree
## 临时探针：跑 N 局指定对局，统计双方国情值累计获得量（把 charge 事件累加）。
func _initialize() -> void:
	var table := ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")
	var games := 20
	var decks := [["_n_06.json", "_n_01.json"], ["_n_07.json", "_n_01.json"], ["_n_02.json", "_n_01.json"], ["_n_03.json", "_n_01.json"]]
	for pair in decks:
		var sums := {"player": 0, "enemy": 0}
		var wins := 0
		for i in range(games):
			var b := Battle.new()
			var p := Unit.from_dict({"id": "player", "name": "旅行者", "hp": 60})
			var e := Unit.from_dict({"id": "enemy", "name": "训练假人", "hp": 9999})
			var foe: Array[Unit] = [e]
			b.setup(p, foe, DataLoader.load_deck("res://data/decks/%s" % pair[0]), table, 100 + i,
				{}, {}, DataLoader.load_deck("res://data/decks/%s" % pair[1]))
			b.set_nation("player", DataLoader.load_deck_nation("res://data/decks/%s" % pair[0]))
			b.set_nation("enemy", DataLoader.load_deck_nation("res://data/decks/%s" % pair[1]))
			var r := b.run_auto(40)
			if r == "WIN":
				wins += 1
			sums["player"] += int(b.nation_charge.get("player", 0))
			sums["enemy"] += int(b.nation_charge.get("enemy", 0))
		print("%s vs %s: 胜率 %.0f%%  终局国情值 player=%.1f enemy=%.1f" % [
			pair[0], pair[1], 100.0 * wins / games,
			float(sums["player"]) / games, float(sums["enemy"]) / games])
	quit(0)
