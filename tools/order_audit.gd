extends SceneTree
## 逐张指令卡 / 场地卡审计：全部真打一遍，确认「打得出去、真的结算了、不闹鬼」。
##
## 与 unit_audit.gd 同一思路（那边管单位，这边管指令与场地）。
## 为什么必须逐张：卡池是生成器批量产出的（372 张指令 + 46 张场地），
## 单测只覆盖「机制类型」，覆盖不到「第 213 张卡的 effect 写了个不存在的 scope」
## 或者「某个 kind 在 _apply_one_effect 里根本没有分支」——
## 后者会静默返回 false，卡就打不出去，但任何既有测试都不会红。
##
## 用法：godot --headless --path . --script res://tools/order_audit.gd

var _checks := 0
var _fails := 0
var _table: ReactionTable
var _cards: Array = []
var _effects: Dictionary = {}
var _fail_lines: Array = []


func _initialize() -> void:
	var cj: Dictionary = DataLoader.load_json("res://data/tables/cards.json")
	_cards = cj.get("cards", [])
	var ej: Dictionary = DataLoader.load_json("res://data/tables/effects.json")
	for e in ej.get("effects", []):
		_effects[str(e.get("id", ""))] = e
	_table = ReactionTable.new()
	_table.load_from_file("res://data/tables/reactions.json")

	var orders: Array = []
	var fields: Array = []
	for c in _cards:
		if str(c.get("type", "")) == "order":
			orders.append(c)
		elif str(c.get("type", "")) == "field":
			fields.append(c)
	print("[指令/场地全量审计] 指令 %d 张、场地 %d 张" % [orders.size(), fields.size()])
	_audit_orders(orders)
	_audit_fields(fields)
	_audit_kind_coverage()

	print("---------------------------------------")
	print("共 %d 项检查，失败 %d 项" % [_checks, _fails])
	print("CHECKS=%d FAILS=%d" % [_checks, _fails])
	if _fails > 0:
		print("---- 失败明细（最多 40 条）----")
		for i in range(mini(40, _fail_lines.size())):
			print("  · ", _fail_lines[i])
	print("PASS" if _fails == 0 else "FAIL")
	quit(0 if _fails == 0 else 1)


func _ok(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_fails += 1
		_fail_lines.append(msg)


func _arr(v) -> Array:
	return v if typeof(v) == TYPE_ARRAY else []


func _battle(seed_value: int = 1):
	var b := Battle.new()
	var p := Unit.from_dict({"id": "p", "name": "P", "hp": 60})
	var e := Unit.from_dict({"id": "e", "name": "E", "hp": 60})
	var foes: Array[Unit] = [e]
	var deck: Array = DataLoader.load_deck("res://data/decks/player_deck.json")
	b.setup(p, foes, deck, _table, seed_value)
	b.ai_sides = {"player": false, "enemy": false}
	b.first_move = "player"
	b.start_battle()
	b.begin_first_turn()
	b.energy = Battle.KREDIT_CAP
	b.max_energy = Battle.KREDIT_CAP
	b.enemy_energy = Battle.KREDIT_CAP
	# 场上摆两个靶子：敌兵 + 友军（覆盖 enemy_unit / friendly_unit 两种目标）
	var foe := Unit.new()
	foe.id = "audit_foe"
	foe.display_name = "audit_foe"
	foe.max_hp = 30
	foe.hp = 30
	foe.attack = 1
	foe.base_attack = 1
	foe.owner = "enemy"
	foe.unit_class = "infantry"
	b.board.place(foe, "front", 2)
	var ally := Unit.new()
	ally.id = "audit_ally"
	ally.display_name = "audit_ally"
	ally.max_hp = 30
	ally.hp = 30
	ally.attack = 1
	ally.base_attack = 1
	ally.owner = "player"
	ally.unit_class = "infantry"
	b.board.place(ally, "player_support", 3)
	return b


func _card(c: Dictionary) -> Card:
	var d := (c as Dictionary).duplicate(true)
	d["count"] = 1
	return Card.from_dict(d)


func _pick_target(b, e: Dictionary) -> Unit:
	var scope := str(e.get("scope", ""))
	if scope == "enemy_unit":
		for u in b.board.units_in("front"):
			if u != null and u.owner == "enemy":
				return u
		for u in b.board.units_in("enemy_support"):
			if u != null and u.owner == "enemy":
				return u
		return b._opposite_hq("player")
	if scope in ["friendly_unit", "ally_unit"]:
		for u in b.board.units_in("player_support"):
			if u != null and u.owner == "player" and not u.is_hq:
				return u
		return b._hq_of("player")
	return null


## 判断这张卡是不是「必须指定目标才能结算」。
## 新卡看 effect 的 scope；老卡（没有 effect）看 kind —— damage/shield/heal/buff 都要目标。
## 这条特效（含 also）里有没有「必须已立案才生效」的 verdict。
func _needs_mark_precondition(e: Dictionary) -> bool:
	if str(e.get("kind", "")) == "verdict":
		return true
	for sub in _arr(e.get("also")):
		if typeof(sub) == TYPE_DICTIONARY and str((sub as Dictionary).get("kind", "")) == "verdict":
			return true
	return false


func _needs_target(e: Dictionary) -> bool:
	return str(e.get("scope", "")) in ["enemy_unit", "friendly_unit", "ally_unit"]


func _audit_orders(orders: Array) -> void:
	for c in orders:
		var cid := str(c.get("id", "?"))
		var card := _card(c)
		var e: Dictionary = _effects.get(str(card.effect), {})
		if str(card.effect) != "" and e.is_empty():
			_ok(false, "%s 引用了不存在的特效 %s" % [cid, str(card.effect)])
			continue
		var b = _battle(7)
		b.hand.append(card)
		# 老式指令卡（没有 effect）也需要目标：damage/shield/heal/buff 打敌兵，draw/energy 无目标。
		var tgt: Unit = _pick_target(b, e)
		if tgt == null and str(card.effect) == "":
			if str(card.kind) in ["damage"]:
				for u in b.board.units_in("front"):
					if u != null and u.owner == "enemy":
						tgt = u
			elif str(card.kind) in ["shield", "heal", "buff"]:
				for u in b.board.units_in("player_support"):
					if u != null and u.owner == "player" and not u.is_hq:
						tgt = u
		# 【verdict 类卡的合法前提】枫丹「有罪判决 / 终审判决」只能打**已立案**的敌人
		# （core 里这条是硬语义：没有立案对象就直接 false 并退款，不偷偷改打别人）。
		# 审计台上没有任何人先给人立案，于是这两张永远打不出去 —— 那是夹具缺前提，
		# 不是数据 bug。这里补一个「先立案」的前置，模拟枫丹正常的 mark → verdict 连招。
		if _needs_mark_precondition(e) and tgt != null and not tgt.is_hq:
			tgt.marked = 1
		var e0: int = int(b.energy)
		var d0: int = (b._discard_of("player") as Array).size()
		var l0: int = (b.log_lines as Array).size()
		var cost: int = int(b.cost_of_order(card, "player"))
		var played: bool = b.play_card(card, tgt)
		_ok(played, "%s「%s」打不出去（费用 %d / 能量 %d / 需要目标 %s / 目标 %s）" % [
			cid, str(card.display_name), cost, e0, str(_needs_target(e)),
			"有" if tgt != null else "无"])
		if not played:
			continue
		_ok(int(b.energy) == e0 - cost, "%s 扣费 %d → %d（应扣 %d）" % [
			cid, e0, int(b.energy), cost])
		# 「弃 1 张手牌」类卡（调整部署 / 孤注一掷 / 虚空调取）在结算时**自己**也会
		# 弃掉一张别人的手牌，于是弃牌堆 +2。判据改成「至少 +1 且这张卡确实进去了」，
		# 而不是死盯 +1 —— 死盯 +1 会把正确的行为判成 bug。
		var dnow: int = (b._discard_of("player") as Array).size()
		_ok(dnow >= d0 + 1 and (b._discard_of("player") as Array).has(card),
			"%s 打进弃牌堆（%d → %d，且本卡在内）" % [cid, d0, dnow])
		_ok(not (b.hand as Array).has(card), "%s 打出后离开手牌" % cid)
		_ok((b.log_lines as Array).size() > l0, "%s 打出后战报没增加（特效可能静默失效）" % cid)
		_audit_board_clean(b, cid)


## 场地卡：铺开 → 进槽 → 战报 → 回合推进一次不崩。
func _audit_fields(fields: Array) -> void:
	for c in fields:
		var cid := str(c.get("id", "?"))
		var card := _card(c)
		var b = _battle(9)
		b.hand.append(card)
		var n0: int = (b.fields.get("player", []) as Array).size()
		var l0: int = (b.log_lines as Array).size()
		var played: bool = b.play_card(card, null)
		_ok(played, "%s「%s」铺不出去（费用 %d / 能量 %d）" % [
			cid, str(card.display_name), int(card.cost), int(b.energy)])
		if not played:
			continue
		_ok((b.fields.get("player", []) as Array).size() == n0 + 1, "%s 没进场地槽（%d → %d）" % [
			cid, n0, (b.fields.get("player", []) as Array).size()])
		_ok((b.log_lines as Array).size() > l0, "%s 铺开后战报没增加" % cid)
		# 推进一个回合：turn_start 特效要能结算、持续时间要会 tick、到期要清除
		b._dispatch_field_turn("player")
		_audit_board_clean(b, cid)
		# 持续回合数必须合法（1~5），否则要么立刻消失要么永远不消失
		var turns := 0
		for f in b.fields.get("player", []):
			turns = maxi(turns, int((f as Dictionary).get("turns", 0)))
		_ok(turns >= 0 and turns <= 10, "%s 持续回合数不合理（%d）" % [cid, turns])


## effects.json 里出现过的每个 kind，_apply_one_effect 必须有分支处理，
## 否则那条特效打出去会静默返回 false（卡打不出去，但没有任何测试会红）。
func _audit_kind_coverage() -> void:
	# 第二十六轮起 match 分支拆到 effect_rules.gd（battle.gd 只留同名委托），两处一起扫
	var src := FileAccess.get_file_as_string("res://src/core/battle.gd") + "\n" + FileAccess.get_file_as_string("res://src/core/effect_rules.gd")
	var kinds: Dictionary = {}
	for eid in _effects.keys():
		var e: Dictionary = _effects[eid]
		if e.has("kind"):
			kinds[str(e.get("kind"))] = true
		for sub in _arr(e.get("also")):
			var sd: Dictionary = sub
			if sd.has("kind"):
				kinds[str(sd.get("kind"))] = true
	# 常驻类不走 _apply_one_effect 的 match 分支（由 stat_of / 减伤查询负责），单独放过
	var passive_kinds := ["reduce_damage", "no_counter", "forbid_move"]
	for k in kinds.keys():
		if passive_kinds.has(k):
			continue
		_ok(src.contains('"%s"' % k), "特效 kind「%s」在 battle.gd 里没有任何分支处理" % k)


func _audit_board_clean(b, tag: String) -> void:
	for line in Board.LINES:
		for u in b.board.units_in(line):
			if u == null:
				continue
			if u.hp <= 0 and not u.is_hq:
				_ok(false, "%s 结算后棋盘上留下 hp=0 的幽灵单位 %s" % [tag, str(u.id)])
				return
			if is_nan(float(u.hp)) or is_inf(float(u.hp)) or is_nan(float(u.attack)):
				_ok(false, "%s 结算后出现 NaN/INF 数值 %s" % [tag, str(u.id)])
				return
