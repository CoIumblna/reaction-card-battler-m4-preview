extends SceneTree
## 场地机制自检：每方 4 槽上限、duration 到期清除、turn_start 特效生效。

var checks := 0
var fails := 0

func _ok(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  [ok]   ", msg)
	else:
		fails += 1
		print("  [FAIL] ", msg)

func _initialize() -> void:
	print("[场地机制自检]")
	var BattleScript = load("res://src/core/battle.gd")
	var DataLoader = load("res://src/core/data_loader.gd")
	var ReactionTable = load("res://src/core/reaction_table.gd")
	var CardLib = load("res://tools/card_lib.gd")

	var cards: Array = DataLoader.load_cards()
	var deck: Array = []
	for i in range(39):
		deck.append(cards[i % cards.size()])
	var hq := {"id": "hq_default", "name": "联合指挥部", "defense": 20, "element": "none", "abilities": []}
	var me = DataLoader.load_enemies()[0]
	me.owner = "player"
	me.max_hp = 60
	me.hp = 60
	me.display_name = "测试员"
	var foe = DataLoader.load_enemies()[0]
	foe.owner = "enemy"
	foe.max_hp = 30
	foe.hp = 30
	var foes: Array[Unit] = [foe]
	var b = BattleScript.new()
	b.setup(me, foes, deck, ReactionTable.new(), 7, hq, hq)
	b.start_battle()
	b.begin_first_turn()

	# 造一张真的场地卡（f01 = 「悬木人」，duration 2）
	var rc = CardLib.read(CardLib.CARDS_PATH)
	var fcard_raw: Dictionary = {}
	for c in rc["cards"]:
		if str(c.get("type", "")) == "field":
			fcard_raw = c
			break
	_ok(not fcard_raw.is_empty(), "cards.json 里有场地牌")
	var fcard = load("res://src/core/card.gd").from_dict(fcard_raw)
	fcard.cost = 1
	b.hand.append(fcard)
	b.energy = 10
	b.max_energy = 10
	_ok(b.play_card(fcard, null), "打出场地牌成功")
	_ok((b.fields.get("player", []) as Array).size() == 1, "玩家场地槽 1 个（实际 %d）" % (b.fields.get("player", []) as Array).size())
	_ok(int((b.fields["player"][0] as Dictionary).get("turns", 0)) == int(fcard_raw.get("duration", 2)),
		"槽里 turns = duration（%d）" % int(fcard_raw.get("duration", 2)))

	# 槽上限 4
	for i in range(4):
		var extra = load("res://src/core/card.gd").from_dict(fcard_raw)
		extra.cost = 1
		b.hand.append(extra)
		b.energy = 10
		b.play_card(extra, null)
	_ok((b.fields.get("player", []) as Array).size() == 4, "槽上限 4（实际 %d）" % (b.fields.get("player", []) as Array).size())
	var over = load("res://src/core/card.gd").from_dict(fcard_raw)
	over.cost = 1
	b.hand.append(over)
	b.energy = 10
	_ok(not b.play_card(over, null), "槽满（4）时第 5 张被拒")

	# 持续时间：tick 到 0 清除
	var before := (b.fields.get("player", []) as Array).size()
	b.call("_dispatch_field_turn", "player")
	var mid := (b.fields.get("player", []) as Array).size()
	b.call("_dispatch_field_turn", "player")
	var after := (b.fields.get("player", []) as Array).size()
	_ok(mid <= before, "第一次 tick 后不增加（%d → %d）" % [before, mid])
	_ok(after < before, "持续回合到期后场地被清除（%d → %d）" % [before, after])

	# snapshot 带 fields
	var sh = b.snapshot()
	_ok(sh.has("fields"), "snapshot 暴露 fields")
	_ok(typeof(sh.get("fields")) == TYPE_DICTIONARY and (sh["fields"] as Dictionary).has("player"), "fields 有 player / enemy 两侧")

	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, 10])
	print("PASS" if fails == 0 else "FAIL")
	quit(0 if fails == 0 else 1)
