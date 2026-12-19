extends SceneTree
## 七国国情值达阈速度对比：多少回合吃到 T3 / T6 payoff。
##
## 【为什么要有这个】用户 m46075「蒙德的那个动一步就加攻击力的有点恐怖了」。
## 「恐怖」必须量化，否则改完也不知道够不够。口径：让 AI 正常对打（run_auto 同款），
## 每回合采样 nation_charge，记下首次达到 3 / 6 的回合。

const GAMES := 10
const MAX_TURNS := 16
const DECKS := ["deck_01.json","deck_02.json","deck_03.json","deck_04.json",
	"deck_05.json","deck_06.json","deck_07.json"]
const NAMES := ["蒙德","璃月","稻妻","须弥","枫丹","纳塔","至冬"]

var table: ReactionTable

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	table = ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")
	var rows := {}
	for i in range(NAMES.size()):
		rows[NAMES[i]] = {"t3": [], "t6": []}
	for g in range(GAMES):
		for i in range(DECKS.size()):
			var r = _one(DECKS[i], 500 + g, "enemy")
			if r.is_empty():
				continue
			rows[NAMES[i]]["t3"].append(int(r["t3"]))
			rows[NAMES[i]]["t6"].append(int(r["t6"]))
	print("=".repeat(66))
	print("国家        T3 中位/最早      T6 中位/最早     样本")
	for nm in NAMES:
		print("%-8s    %5s / %5s      %5s / %5s     %d" % [
			nm, _med(rows[nm]["t3"]), _min(rows[nm]["t3"]),
			_med(rows[nm]["t6"]), _min(rows[nm]["t6"]),
			(rows[nm]["t3"] as Array).size()])
	print("=".repeat(66))
	print("NOTE: 999 = 16 回合内没吃到；数值越小 = 国情值涨得越快")
	quit()

func _med(a: Array) -> String:
	if a.is_empty(): return "-"
	var b := a.duplicate(); b.sort()
	return str(b[b.size() / 2])

func _min(a: Array) -> String:
	if a.is_empty(): return "-"
	var b := a.duplicate(); b.sort()
	return str(b[0])

## 让「敌方」用指定牌组、我方用 player_deck，跑一局，返回敌方达阈回合。
func _one(deck: String, seed_v: int, side: String) -> Dictionary:
	var edk: Array = DataLoader.load_deck("res://data/decks/%s" % deck)
	var ehq: Dictionary = DataLoader.load_deck_hq("res://data/decks/%s" % deck)
	var pdk: Array = DataLoader.load_deck("res://data/decks/player_deck.json")
	var phq: Dictionary = DataLoader.load_deck_hq("res://data/decks/player_deck.json")
	if edk.is_empty() or pdk.is_empty():
		return {}
	var b := Battle.new()
	var player := Unit.from_dict({ "id": "player", "name": "旅行者", "hp": 60 })
	var enemy := Unit.from_dict({ "id": "enemy", "name": "训练假人", "hp": 9999 })
	var enemies: Array[Unit] = [enemy]
	b.setup(player, enemies, pdk, table, seed_v, phq, ehq, edk)
	b.set_nation("player", DataLoader.load_deck_nation("res://data/decks/player_deck.json"))
	b.set_nation("enemy", DataLoader.load_deck_nation("res://data/decks/%s" % deck))
	b.ai_sides = {"player": true, "enemy": true}
	b.start_battle()
	b.begin_first_turn()
	var out := {"t3": 999, "t6": 999}
	var guard := 0
	var cap: int = MAX_TURNS * 60 + 600
	while not b.is_over() and b.turn <= MAX_TURNS and guard < cap:
		if not b.call("ai_step"):
			break
		guard += 1
		var ch := int((b.nation_charge as Dictionary).get(side, 0))
		var t := int(b.turn)
		if ch >= 3 and int(out["t3"]) == 999:
			out["t3"] = t
		if ch >= 6 and int(out["t6"]) == 999:
			out["t6"] = t
	return out
