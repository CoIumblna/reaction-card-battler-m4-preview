extends SceneTree
## 校验「单体特效不会误伤全体」——重云部署 bug 的回归测试。
## 只跑核心，不碰界面。

var _fails := 0
var _checks := 0

func _init() -> void:
	var cards: Array = DataLoader.load_cards()
	var table := ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")
	var hqs: Dictionary = {}
	var hq_path := "res://data/tables/hqs.json"

	# ---- 1) 迪希雅部署：只应打掉 1 个敌方单位 ----
	# 【为什么从重云换成迪希雅】重云 g023 在 2026-12-08 的「原神背景故事重构」里
	# 从「部署打 3」改成了「部署净化 + 主动压制」（更贴合驱邪缚魅的设定），
	# 不再是单目标伤害。这条回归测的是「单体 scope 别退化成全体」，
	# 所以改用当前仍带单目标伤害的 hc8（部署：对 1 个敌方单位造成 3 点）当夹具。
	var b := Battle.new()
	var me := _unit("p", 40, 2, "player", "")
	var foes: Array[Unit] = [_unit("e1", 10, 2, "enemy", ""), _unit("e2", 10, 2, "enemy", ""), _unit("e3", 10, 2, "enemy", "")]
	var deck: Array[Card] = []
	for i in range(2):
		var c := Card.new()
		c.id = "g060"; c.display_name = "迪希雅"; c.type = "unit"; c.cost = 0
		c.attack = 4; c.defense = 4; c.abilities = ["hc8"]
		deck.append(c)
	b.setup(me, foes, deck, table, 7)
	b.board.setup()
	for i in range(foes.size()):
		b.board.place(foes[i], "front", i + 1)
	b.board.place(me, "player_support", 1)
	b.turn = 2
	b.energy = 10
	var before: Array[int] = []
	for u in foes:
		before.append(u.hp)
	var ok := b.play_card(deck[0], null)
	_check(ok, "迪希雅部署成功")
	var hurt := 0
	for i in range(foes.size()):
		if foes[i].hp < before[i]:
			hurt += 1
	_check(hurt == 1, "迪希雅部署只打 1 个（实际 %d 个）" % hurt)
	var total := 0
	for i in range(foes.size()):
		total += before[i] - foes[i].hp
	_check(total == 3, "迪希雅部署总伤害 = 3（实际 %d）" % total)

	# ---- 2) 部署 suppress 也只作用 1 个（ks1，部署：压制 1 个敌方单位） ----
	var b2 := Battle.new()
	var me2 := _unit("p", 40, 2, "player", "")
	var f1 := _unit("a", 10, 2, "enemy", "")
	var f2 := _unit("b", 10, 2, "enemy", "")
	var foes2: Array[Unit] = [f1, f2]
	var d2: Array[Card] = []
	var c2 := Card.new()
	c2.id = "g048"; c2.display_name = "压制者"; c2.type = "unit"; c2.cost = 0
	c2.attack = 2; c2.defense = 2; c2.abilities = ["ks1"]
	d2.append(c2)
	b2.setup(me2, foes2, d2, table, 9)
	b2.board.setup()
	b2.board.place(f1, "front", 1)
	b2.board.place(f2, "front", 2)
	b2.board.place(me2, "player_support", 1)
	b2.turn = 2
	b2.energy = 10
	b2.play_card(c2, null)
	var sup := 0
	for u in [f1, f2]:
		for bf in u.buffs:
			if bf.kind == "suppressed":
				sup += 1
				break
	_check(sup == 1, "部署压制只压 1 个（实际 %d 个）" % sup)

	# ---- 3) 指令卡显式指定目标仍然正常 ----
	var b3 := Battle.new()
	var me3 := _unit("p", 40, 2, "player", "")
	var t1 := _unit("x", 12, 2, "enemy", "")
	var foes3: Array[Unit] = [t1]
	var d3: Array[Card] = []
	var c3 := Card.new()
	c3.id = "o001"; c3.display_name = "痛击"; c3.type = "order"; c3.cost = 0
	c3.kind = "damage"; c3.power = 4; c3.effect = "ord_o001"; c3.target = "enemy"
	d3.append(c3)
	b3.setup(me3, foes3, d3, table, 11)
	b3.board.setup()
	b3.board.place(t1, "front", 1)
	b3.board.place(me3, "player_support", 1)
	b3.turn = 2
	b3.energy = 10
	var hp0 := t1.hp
	b3.play_card(c3, t1)
	_check(t1.hp == hp0 - 4, "指令卡指目标打 4（%d → %d）" % [hp0, t1.hp])

	print("共 %d 项检查，失败 %d 项" % [_checks, _fails])
	print("PASS" if _fails == 0 else "FAIL")
	quit(0 if _fails == 0 else 1)


func _unit(id: String, hp: int, atk: int, owner: String, element: String) -> Unit:
	var d := {
		"id": id, "name": id, "hp": hp, "attack": atk, "owner": owner, "element": element,
	}
	return Unit.from_dict(d)


func _check(cond: bool, msg: String) -> void:
	_checks += 1
	if cond:
		print("  [ok] " + msg)
	else:
		_fails += 1
		print("  [FAIL] " + msg)
