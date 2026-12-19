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
	# 【2026-12-13 改成动态发现】旧版硬编码四张「mark 卡」（g051/g079/a019/a045），
	# 这四张全在 12-13 的卡牌流派施工里被重做（nightsoul / intel_pick / on_destroyed
	# shield / 纯 damage），已不带 mark → 断言变成「对着一张不再立案的卡要求掉血」，
	# 必然红且修不了。判据改成：**全库扫出所有带 mark / verdict 的卡，逐张验结算**。
	# 这样以后有人新增立案卡，回归会自动覆盖；某张卡被重做掉，也不会假红。
	var eng := EffectEngine.new()
	eng.load_from_file()
	var has_mark := func(c: Dictionary) -> bool:
		for a in (c.get("abilities", []) as Array):
			var e: Dictionary = eng.get_effect(str(a))
			if e.is_empty():
				continue
			if str(e.get("kind", "")) in ["mark", "verdict"]:
				return true
			for sub in (e.get("also", []) as Array):
				if typeof(sub) == TYPE_DICTIONARY and str(sub.get("kind", "")) in ["mark", "verdict"]:
					return true
		return false
	var mark_cards: Array = []
	for c in raw.get("cards", []):
		if str(c.get("type", "")) != "unit":
			continue
		if has_mark.call(c):
			mark_cards.append(c)
	_ok(not mark_cards.is_empty(), "全库至少有 1 张带 mark/verdict 的单位卡（%d 张）" % mark_cards.size())
	var CardScript = load("res://src/core/card.gd")
	for c in mark_cards:
		var b = _mk(str(c.get("nation", "mondstadt")))
		# 先放一个 99 血靶子
		var dummy = CardScript.from_dict({"id":"t_dummy","name":"靶子","type":"unit",
			"cost":0,"attack":0,"defense":99,"element":"none","nation":"none"})
		dummy.cost = 0
		b.enemy_energy = 12
		b.call("_deploy_unit", dummy, "enemy", 0)
		# 判据改成「敌方非总部单位总血量下降」：on_deploy 是自动结算的，
		# _auto_target 会自己挑（优先低血），打掉的往往不是那个 99 血靶子。
		var tot0 := 0
		for u in b.units_on_board("enemy"):
			if not u.is_hq:
				tot0 += maxi(0, u.hp)
		var card = CardScript.from_dict(c)
		card.cost = 0
		b.play_card(card, null)
		# 主动技形态（如 g071「拘捕令」）要手动放一次技能
		var mu = null
		for u in b.units_on_board("player"):
			if not u.is_hq and str(u.id) == str(c.get("id", "")):
				mu = u
		if mu != null:
			for a in (c.get("abilities", []) as Array):
				var e2: Dictionary = eng.get_effect(str(a))
				if str(e2.get("trigger", "")) != "active":
					continue
				if str(e2.get("kind", "")) != "mark" and str(e2.get("kind", "")) != "verdict":
					continue
				# 挑敌方血最少的非总部单位当目标
				var pick = null
				var best_hp := 999999
				for u in b.units_on_board("enemy"):
					if not u.is_hq and u.hp > 0 and u.hp < best_hp:
						best_hp = u.hp
						pick = u
				if pick != null:
					b.energy = Battle.KREDIT_CAP
					b.use_unit_active(mu, str(a), pick)
		var tot1 := 0
		for u in b.units_on_board("enemy"):
			if not u.is_hq:
				tot1 += maxi(0, u.hp)
		# 判据「至少掉 1」而不是「至少掉 value」：自动选靶会挑血最少的单位，
		# 伤害打在 2 血空降兵上只体现为 2 点（溢出算不进总血量）。
		_ok(tot0 - tot1 >= 1,
			"%s %s：敌方非总部单位总血 %d -> %d（掉 %d，应 >=1）" % [
				str(c.get("id", "")), str(c.get("name", "")), tot0, tot1, tot0 - tot1])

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
