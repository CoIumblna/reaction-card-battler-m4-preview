extends SceneTree
## P0 复核：mark/verdict 是否真的造成「无视护盾的伤害」；bounce 指向总部会不会把总部摘掉。
var _done := false
var _chk := 0
var _bad := 0

func _ok(c: bool, m: String) -> void:
	_chk += 1
	if c:
		print("  [ok]   " + m)
	else:
		_bad += 1
		print("  [FAIL] " + m)

func _mk(nation: String = "mondstadt"):
	var Battle = load("res://src/core/battle.gd")
	var DataLoader = load("res://src/core/data_loader.gd")
	var ReactionTableC = load("res://src/core/reaction_table.gd")
	var UnitC = load("res://src/core/unit.gd")
	var table = ReactionTableC.new()
	table.load_from_file("res://data/tables/reactions.json")
	var deck: Array = DataLoader.load_deck("res://data/decks/player_deck.json")
	var phq: Dictionary = DataLoader.load_hq("hq_nat_" + nation)
	var ehq: Dictionary = DataLoader.load_deck_hq("res://data/decks/enemy_deck.json")
	var me = UnitC.from_dict({"id":"player","name":"P","hp":60,"attack":0,"owner":"player"})
	var foe = UnitC.from_dict({"id":"e","name":"E","hp":9999,"attack":0,"owner":"enemy"})
	var b = Battle.new()
	var foes: Array[Unit] = [foe]
	b.setup(me, foes, deck, table, 7, phq, ehq, [])
	b.set_nation("player", nation)
	b.set_nation("enemy", "mondstadt")
	b.ai_sides = {"player": false, "enemy": true}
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
	var DataLoader = load("res://src/core/data_loader.gd")
	print("[P0 复核] mark/verdict 伤害 + bounce 不摘总部")

	# --- 1) 四张 mark 卡：立案后必须真的掉血
	var raw: Dictionary = DataLoader.load_json("res://data/tables/cards.json")
	var byid := {}
	for c in raw.get("cards", []):
		byid[str(c.get("id",""))] = c
	var cases := [
		{"card": "g051", "val": 3},
		{"card": "g079", "val": 2},
		{"card": "a019", "val": 2},
		{"card": "a045", "val": 2},
	]
	for cs in cases:
		var c: Dictionary = byid[str(cs["card"])]
		var b = _mk(str(c.get("nation", "mondstadt")))
		# 先放一个 99 血靶子（on_deploy 的 mark 会打它）
		var CardScript = load("res://src/core/card.gd")
		var dummy = CardScript.from_dict({"id":"t_dummy","name":"靶子","type":"unit",
			"cost":0,"attack":0,"defense":99,"element":"none","nation":"none"})
		dummy.cost = 0
		b.enemy_energy = 12
		b.call("_deploy_unit", dummy, "enemy", 0)
		# 【不能用「我指定的那个靶子」当判据】on_deploy 是自动结算的：
		# _auto_target 会自己挑（优先低血），敌方总部开局还会召唤一个 2 血空降兵，
		# 所以打掉的往往不是那个 99 血靶子。判据改成「敌方非总部单位总血量下降」。
		var tot0 := 0
		for u in b.units_on_board("enemy"):
			if not u.is_hq:
				tot0 += maxi(0, u.hp)
		var card = CardScript.from_dict(c)
		card.cost = 0
		b.play_card(card, null)
		# 主动技能类的卡（a019）还要手动放一次技能
		if str(cs["card"]) == "a019":
			var mu = null
			for u in b.units_on_board("player"):
				if not u.is_hq and str(u.id) == "a019":
					mu = u
			if mu != null:
				# 主动技能要给一个明确目标：挑敌方血最少的非总部单位
				var pick = null
				var best_hp := 999999
				for u in b.units_on_board("enemy"):
					if not u.is_hq and u.hp > 0 and u.hp < best_hp:
						best_hp = u.hp
						pick = u
				if pick != null:
					b.use_unit_active(mu, "lk_a019_1", pick)
		# a045 的 mark 挂在 on_destroyed 上 —— 单位不死就不触发，手动杀掉再测
		if str(cs["card"]) == "a045":
			var mine = null
			for u in b.units_on_board("player"):
				if not u.is_hq and str(u.id) == "a045":
					mine = u
			if mine != null:
				mine.hp = 0
				b.call("_sweep_dead")
		var tot1 := 0
		for u in b.units_on_board("enemy"):
			if not u.is_hq:
				tot1 += maxi(0, u.hp)
		# 【判据用「至少掉 1」而不是「至少掉 val」】自动选靶会挑血最少的单位，
		# 3 点伤害打在 2 血空降兵身上只会体现为 2 点（溢出部分算不到总血量里）。
		# 这里验的是「mark/verdict 到底结不结算伤害」，不是精确数值。
		_ok(tot0 - tot1 >= 1,
			"%s %s：敌方非总部单位总血 %d -> %d（掉 %d，应 >=1）" % [
				cs["card"], str(c.get("name","")), tot0, tot1, tot0 - tot1])

	# --- 2) bounce 指向敌方总部：不能把总部从棋盘摘掉
	var b2 = _mk("inazuma")
	var hq_e: Unit = null
	for u in b2.units_on_board("enemy"):
		if u.is_hq:
			hq_e = u
	var pos0: Array = b2.board.position_of(hq_e) if hq_e != null else []
	
	var ok_bounce: bool = b2.use_unit_active(_first_unit(b2), "lk_g062_1", hq_e)
	var pos1: Array = b2.board.position_of(hq_e) if hq_e != null else []
	_ok(not ok_bounce, "bounce 指向敌方总部被拒绝（返回 false）")
	_ok(pos1 == pos0 and hq_e != null and hq_e.hp > 0,
		"总部仍在原位（pos %s -> %s，hp %d）" % [str(pos0), str(pos1), hq_e.hp if hq_e else -1])

	print("P0CHK CHECKS=%d FAILS=%d" % [_chk, _bad])
	quit(0 if _bad == 0 else 1)
	return true

func _first_unit(b):
	for u in b.units_on_board("player"):
		if not u.is_hq:
			return u
	return null
