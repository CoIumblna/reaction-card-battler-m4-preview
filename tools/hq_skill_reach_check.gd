extends SceneTree
## 总部主动技能可达性核验。两件事分开验，不要混在一起：
##
## 【A 可达性】每个国家总部的 abilities 是 [hq_<nation>, nat_<nation>_a, nat_<nation>_b]。
##   `battle_screen._hq_skill_of()` 只返回第一条 trigger=active —— 这是否会丢掉另外两条？
##   答案取决于「另外两条是不是正好是 nations.json 的 style_a / style_b」（有独立按键）。
##   这里逐国断言：每条 active 都能被「右键总部 / 流派 A 键 / 流派 B 键」之一覆盖。
##
## 【B 实际释放】对一个技能到底能不能结算，要用**干净的牌局**试 ——
##   技能都有前置条件（抽牌要手牌有空位、治疗要有受伤单位、献祭要己方有单位、
##   每回合只能放一次）。第一版探针复用同一个 battle 连续放，结果 19 项假失败，
##   全是前置条件不满足 / 本回合已用。现在每个技能都开一局新的 + 按 kind 备好现场。
##
## 用法：$g --headless --path . --script res://tools/hq_skill_reach_check.gd

var _checks := 0
var _fails := 0
var _done := false

const NATIONS := ["mondstadt", "liyue", "inazuma", "sumeru", "fontaine", "natlan", "snezhnaya"]


func _ok(cond: bool, msg: String) -> void:
	_checks += 1
	if cond:
		print("  [ok]   %s" % msg)
	else:
		_fails += 1
		printerr("  [FAIL] %s" % msg)


func _make_battle(nation_id: String):
	var Battle = load("res://src/core/battle.gd")
	var DataLoader = load("res://src/core/data_loader.gd")
	var ReactionTableC = load("res://src/core/reaction_table.gd")
	var UnitC = load("res://src/core/unit.gd")

	var table = ReactionTableC.new()
	table.load_from_file("res://data/tables/reactions.json")
	var deck: Array = DataLoader.load_deck("res://data/decks/player_deck.json")
	# 【关键】玩家侧总部必须换成**本国**的总部 —— use_hq_active 里的第一道门是
	# hq.has_ability(effect_id)。第一版探针拿 player_deck 的纳塔总部去放须弥技能，
	# 17 项全是假失败（false 的原因根本不是「技能不能放」）。
	var phq: Dictionary = DataLoader.load_hq("hq_nat_" + nation_id)
	if phq.is_empty():
		return null
	var ehq: Dictionary = DataLoader.load_deck_hq("res://data/decks/enemy_deck.json")

	var me = UnitC.from_dict({"id": "player", "name": "P", "hp": 60, "attack": 0, "owner": "player"})
	var foe = UnitC.from_dict({"id": "e", "name": "E", "hp": 9999, "attack": 0, "owner": "enemy"})
	var b = Battle.new()
	var foes: Array[Unit] = [foe]
	b.setup(me, foes, deck, table, 7, phq, ehq, [])
	b.set_nation("player", nation_id)
	b.set_nation("enemy", "mondstadt")
	b.ai_sides = {"player": false, "enemy": true}
	b.start_battle()
	b.opening_phase = false
	b.begin_first_turn()
	b.energy = 12
	b.max_energy = 12
	return b


## 按技能 kind 把现场备成「前置条件满足」的样子。
## 这一步必须做：不做的话测的是「前置条件」，不是「技能能不能放」。
func _prep(b, e: Dictionary) -> void:
	var kind := str(e.get("kind", ""))
	# 先保证己方场上有一个非总部单位（献祭 / 夜魂 / 回手 / 加 buff 都要）
	var has_unit := false
	for u in b.units_on_board("player"):
		if not u.is_hq:
			has_unit = true
			break
	if not has_unit:
		var cards: Array = (load("res://src/core/data_loader.gd") as Script).load_json(
			"res://data/tables/cards.json").get("cards", [])
		var CardScript = load("res://src/core/card.gd")
		for c in cards:
			if str(c.get("type", "")) == "unit":
				var cc = CardScript.from_dict(c)
				cc.cost = 0
				b.play_card(cc, null)
				break
	# 抽牌类：手牌留空位（不然 draw 直接失败，看起来像「技能不能放」）
	if kind in ["draw", "add_card", "mill"]:
		b.hand.clear()
	# 治疗类：把己方单位打伤
	if kind in ["heal"]:
		for u in b.units_on_board("player"):
			if not u.is_hq and u.hp > 1:
				u.hp = maxi(1, u.hp / 2)
	# 压制/伤害/立案类要敌方有非总部单位
	# 【2026-12-13 补 mark】枫丹总部的「传唤」是 kind=mark、scope=enemy_unit：
	# 没有敌方单位时空目标 → use_hq_active 返回 false，看起来像「技能放不出」。
	# 这是夹具没摆靶，不是卡坏了（同一类问题在 skill_reach_check 里也踩过）。
	if kind in ["damage", "suppress", "bounce", "execute", "seal", "mark", "verdict"]:
		var has_enemy := false
		for u in b.units_on_board("enemy"):
			if not u.is_hq:
				has_enemy = true
				break
		if not has_enemy:
			var cards2: Array = (load("res://src/core/data_loader.gd") as Script).load_json(
				"res://data/tables/cards.json").get("cards", [])
			var CardScript2 = load("res://src/core/card.gd")
			for c in cards2:
				if str(c.get("type", "")) == "unit":
					var ec = CardScript2.from_dict(c)
					ec.cost = 0
					b.enemy_energy = 12
					b.call("_deploy_unit", ec, "enemy", 0)
					break


func _process(_d: float) -> bool:
	if _done:
		return true
	_done = true
	print("[HQ 技能可达性]")

	var raw: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string("res://data/tables/hqs.json"))
	var byid := {}
	for h in (raw.get("hqs", []) as Array):
		byid[str(h.get("id", ""))] = h

	for nid in NATIONS:
		var b = _make_battle(nid)
		if b == null:
			_ok(false, "%s：battle 构造失败（hq_nat_%s 找不到？）" % [nid, nid])
			continue
		var hudict: Dictionary = byid.get("hq_nat_" + nid, {})
		var st: Dictionary = b.nation_state("player")
		var style_a := str((st.get("style_a", {}) as Dictionary).get("id", ""))
		var style_b := str((st.get("style_b", {}) as Dictionary).get("id", ""))

		var actives: Array = []
		for eid in (hudict.get("abilities", []) as Array):
			var e: Dictionary = b.effect_engine.get_effect(str(eid))
			if not e.is_empty() and str(e.get("trigger", "")) == "active":
				actives.append(str(eid))
		_ok(actives.size() > 0, "%s：总部有 %d 条主动技能 %s" % [nid, actives.size(), str(actives)])

		# A. 可达性：每一条都要落在「右键 = 第一条 active」或「A/B 键」上
		var first_active := str(actives[0]) if actives.size() > 0 else ""
		var missing: Array = []
		for eid in actives:
			if eid != first_active and eid != style_a and eid != style_b:
				missing.append(eid)
		_ok(missing.is_empty(),
			"%s：%d 条 active 全可达（右键=%s / A=%s / B=%s）缺 %s" % [
				nid, actives.size(), first_active, style_a, style_b, str(missing)])
		_ok(style_a != "" and style_b != "",
			"%s：style_a/style_b 都已登记（%s / %s）" % [nid, style_a, style_b])

		# B. 实际释放：每个技能开一局干净的，按 kind 备好现场
		for eid in actives:
			var b2 = _make_battle(nid)
			var e: Dictionary = b2.effect_engine.get_effect(str(eid))
			_prep(b2, e)
			# 需要目标的技能给一个合法目标
			var scope := str(e.get("scope", ""))
			var tgt: Unit = null
			if scope in ["enemy_unit"]:
				for u in b2.units_on_board("enemy"):
					if not u.is_hq:
						tgt = u
						break
			elif scope in ["friendly_unit", "ally_unit", "all_friendly"]:
				tgt = _any_player_unit(b2)
			var ok_cast: bool = b2.use_hq_active("player", eid, tgt)
			_ok(ok_cast, "%s：「%s」(%s/%s) 实际释放成功" % [
				nid, str(e.get("name", eid)), str(e.get("kind", "")), scope])

	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [_checks, _fails, _checks])
	if _fails == 0:
		print("PASS")
	quit(0 if _fails == 0 else 1)
	return true


func _any_player_unit(b) -> Unit:
	for u in b.units_on_board("player"):
		if not u.is_hq:
			return u
	return null
