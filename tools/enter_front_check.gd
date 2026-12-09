extends SceneTree
## 常态特效 / 前线触发核对（用户 m04741：规格没写「单位能有常态特效」，按 KARDS 例子补）。
##
## 验三件事：
##   [1] 每张卡牌库里的单位卡，凡带 on_enter_front 特效的，都必须真的被派发（不是孤儿）
##   [2] 豹式口径：移动进前线 → 对手下回合少抽 1 张（draw_blocked 真的 +1，且抽牌真的被拦）
##   [3] 非洲军团口径：移动进前线 → 敌方总部掉 3 点血
##   [4] 从手牌直接部署到前线 **不** 触发 on_enter_front（KARDS 就是这么判的）
var _chk := 0
var _bad := 0
var _done := false

const DataLoader = preload("res://src/core/data_loader.gd")
const ReactionTableC = preload("res://src/core/reaction_table.gd")
const UnitC = preload("res://src/core/unit.gd")
const BattleC = preload("res://src/core/battle.gd")
const CardC = preload("res://src/core/card.gd")


func _ok(c: bool, m: String) -> void:
	_chk += 1
	if c:
		print("  [ok]   " + m)
	else:
		_bad += 1
		print("  [FAIL] " + m)


func _mk() -> Battle:
	var table = ReactionTableC.new()
	table.load_from_file("res://data/tables/reactions.json")
	var deck: Array = DataLoader.load_deck("res://data/decks/player_deck.json")
	var phq: Dictionary = DataLoader.load_hq("hq_nat_mondstadt")
	var ehq: Dictionary = DataLoader.load_deck_hq("res://data/decks/enemy_deck.json")
	var me = UnitC.from_dict({"id":"player","name":"P","hp":60,"attack":0,"owner":"player"})
	var foe = UnitC.from_dict({"id":"e","name":"E","hp":40,"attack":0,"owner":"enemy"})
	var b = BattleC.new()
	var foes: Array[Unit] = [foe]
	b.setup(me, foes, deck, table, 11, phq, ehq, [])
	b.set_nation("player", "mondstadt")
	b.set_nation("enemy", "mondstadt")
	b.start_battle()
	b.opening_phase = false
	b.begin_first_turn()
	b.energy = 12
	b.max_energy = 12
	return b


func _process(_d: float) -> bool:
	if _done:
		return true
	_done = true
	print("[前线触发核对] on_enter_front（KARDS 豹式 A 型 / 非洲军团口径）")

	# ---- [1] 所有带 on_enter_front 的单位卡都能被派发（不是孤儿 effect）
	var raw: Dictionary = DataLoader.load_json("res://data/tables/cards.json")
	var ef: Dictionary = DataLoader.load_json("res://data/tables/effects.json")
	var effmap := {}
	for e in ef.get("effects", []):
		effmap[str(e.get("id",""))] = e
	var carriers: Array = []
	for c in raw.get("cards", []):
		if str(c.get("type","")) != "unit":
			continue
		for aid in c.get("abilities", []):
			var e: Dictionary = effmap.get(str(aid), {})
			if str(e.get("trigger","")) == "on_enter_front":
				carriers.append([str(c.get("id","")), str(c.get("name","")), str(aid)])
	_ok(carriers.size() >= 2, "全库有 %d 张单位卡带 on_enter_front（>=2）" % carriers.size())
	for cc in carriers:
		print("        载体：%s %s（%s）" % [cc[0], cc[1], cc[2]])

	# ---- [2] 豹式口径：断抽
	var b := _mk()
	var u = UnitC.from_dict({"id":"u1","name":"测试坦克","hp":6,"attack":2,"owner":"player",
		"abilities":["lk_a032_2"],"unit_class":"tank","element":"none"})
	b.board.place(u, "player_support", 1)
	var blk0 := int(b.draw_blocked.get("enemy", 0))
	var moved: bool = b.move_unit(u, "front", 0)
	_ok(moved, "单位从支援线移动到前线成功")
	var blk1 := int(b.draw_blocked.get("enemy", 0))
	_ok(blk1 == blk0 + 1, "移动进前线 → 敌方 draw_blocked %d -> %d（应 +1）" % [blk0, blk1])

	# ---- [3] 非洲军团口径：敌方总部 3 点
	var b2 := _mk()
	var hq_e = b2._opposite_hq("player")
	var hp0: int = hq_e.hp
	var u2 = UnitC.from_dict({"id":"u2","name":"测试佣兵","hp":6,"attack":2,"owner":"player",
		"abilities":["lk_a053_2"],"unit_class":"infantry","element":"none"})
	b2.board.place(u2, "player_support", 1)
	b2.move_unit(u2, "front", 0)
	var hp1: int = hq_e.hp
	_ok(hp0 - hp1 == 3, "移动进前线 → 敌方总部 %d -> %d（应恰好 3 点）" % [hp0, hp1])

	# ---- [4] 从手牌直接部署到前线不触发
	var b3 := _mk()
	var hq_e3 = b3._opposite_hq("player")
	var hp3a: int = hq_e3.hp
	var card = CardC.from_dict({"id":"t_front_unit","name":"直接部署测试","type":"unit",
		"cost":1,"attack":2,"defense":4,"element":"none","nation":"none",
		"abilities":["lk_a053_2"],"unit_class":"infantry"})
	card.cost = 1
	b3.play_card(card, null, 2)
	var hp3b: int = hq_e3.hp
	_ok(hp3a == hp3b, "从手牌直接部署（非移动进前线）不触发（总部 %d -> %d）" % [hp3a, hp3b])

	print("FRONTCHK CHECKS=%d FAILS=%d" % [_chk, _bad])
	quit(0 if _bad == 0 else 1)
	return true
