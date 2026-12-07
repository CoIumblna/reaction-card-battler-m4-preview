extends SceneTree
## 逐张单位卡审计：172 张单位卡一张不落，全部「真部署 → 真结算 → 真攻击」跑一遍。
##
## 【为什么需要它】
## 卡池是生成器批量产出的（172 张单位 / 743 张卡），单测只能覆盖"机制类型"，
## 覆盖不到"第 87 张卡的 on_deploy 特效因为写错 target 而静默不生效"。
## 这类 bug 不会让任何测试变红 —— 卡面写着效果，实际什么都没有。
## 用户明确要求：「修改完所有单位特效之后，记得自己试一试每个单位能不能正常使用，
## 有没有 bug，比如炮兵不能跨线射击之类的 bug」。
##
## 【它检查什么】
## [1] 数据一致性：每张单位卡的 cost/attack/defense/element/unit_class 都合法
## [2] 部署：能量够就一定能上场，且卡面数值 == 场上数值
## [3] 部署特效：带 on_deploy 的卡，部署后必须**至少产生一条战报**（= 真的结算了）
## [4] 主动技能：带 active 的卡，逐个技能真开一次，必须返回 true 且扣了指挥点
## [5] 攻击：每张卡都能选到合法目标并完成一次攻击（含炮兵跨线）
## [6] 数值卫生：部署/结算/攻击之后，没有 NaN、负血量、负攻击、死单位留在场上
##
## 用法：godot --headless --path . --script res://tools/unit_audit.gd
##
## 【为什么不写死检查项数】
## 项数 = 卡数 × 段数，卡池一变就变。这里只断言「失败 0」，
## 并把实际项数打出来给 preflight 做上界参考（卡池 >= 150 张时项数必然 >= 900）。

var _checks := 0
var _fails := 0
var _table: ReactionTable
var _cards: Array = []
var _effects: Dictionary = {}
var _fail_lines: Array = []


func _initialize() -> void:
	var cj := DataLoader.load_json("res://data/tables/cards.json")
	_cards = cj.get("cards", [])
	var ej := DataLoader.load_json("res://data/tables/effects.json")
	for e in ej.get("effects", []):
		_effects[str(e.get("id", ""))] = e
	_table = ReactionTable.new()
	_table.load_from_file("res://data/tables/reactions.json")

	print("[单位卡全量审计] 共 %d 张卡，其中单位 %d 张" % [
		_cards.size(), _units().size()])
	_audit_data()
	_audit_deploy()
	_audit_active()
	_audit_attack()
	_audit_artillery_range()
	_audit_invariants()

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


## 安全取数组字段。
## 【坑】GDScript 的 `x or []` 返回的是 **bool**（`or` 是逻辑运算），
## 拿它去 `for` 会报 "Unable to iterate on object of type 'bool'"，
## 而且这个错只在「字段非空」时出现 —— 数据全空时反而不会报，极其隐蔽。
func _arr(v) -> Array:
	return v if typeof(v) == TYPE_ARRAY else []


func _self_delta(c: Dictionary) -> Dictionary:
	var atk := 0
	var atk_maybe := 0
	var ramp := 0
	for a in _arr(c.get("abilities")):
		var e: Dictionary = _effects.get(str(a), {})
		if str(e.get("trigger", "")) != "on_deploy":
			continue
		var parts: Array = [e]
		for sub in _arr(e.get("also")):
			parts.append(sub)
		for pe in parts:
			var d: Dictionary = pe
			var sc := str(d.get("scope", ""))
			var k := str(d.get("kind", ""))
			# 【口径】scope=self / all_friendly 一定加到自己；
			# friendly_unit / ally_unit 是「挑一个友军」，自动目标可能挑到**自己**
			# （自己也是友军、而且常常是伤得最重的那个），所以算「可能加成」。
			if k == "stat_mod" and str(d.get("stat", "")) == "attack" \
					and (sc == "self" or sc == "all_friendly"):
				atk += int(d.get("value", 0))
			elif k == "stat_mod" and str(d.get("stat", "")) == "attack" \
					and (sc == "friendly_unit" or sc == "ally_unit"):
				atk_maybe += int(d.get("value", 0))
			elif k == "ramp" and (sc == "self" or sc == ""):
				ramp += int(d.get("value", 0))
			elif k == "siphon" and sc != "self":
				# 抽能：敌方 -N、我方 +N，净回补 N 点。
				ramp += int(d.get("value", 0))
	return {"attack": atk, "attack_maybe": atk_maybe, "ramp": ramp}



## 这张卡的 on_deploy 会给自身上多少攻击 / 回多少指挥点。
## 审计里断言「场上数值 == 卡面数值」时必须把这些意图内的加成算进去，
## 否则「部署：攻击力 +1」这种卡会被误判成 bug（第一次跑就误报了 11 张）。


func _units() -> Array:
	var out: Array = []
	for c in _cards:
		if str(c.get("type", "order")) == "unit":
			out.append(c)
	return out


## 建一局空棋盘：玩家 60 血、敌方 9999 血、双方都不开 AI（只有 AI 会动，避免干扰）。
func _battle(seed_value: int = 1):
	var b := Battle.new()
	var p := Unit.from_dict({"id": "p", "name": "P", "hp": 60})
	var e := Unit.from_dict({"id": "e", "name": "E", "hp": 9999})
	var foes: Array[Unit] = [e]
	# 【必须给一副真牌组】空牌库在 start_battle 发牌时就会触发疲劳，
	# 5 张起手 = 1+2+3+4+5 = 15 点，再抽两轮总部就死了。
	# 于是 is_over() 提前变 true，use_unit_active 的门卫全部拒掉 ——
	# 审计第一次跑就把 11 张卡的主动技能误判成「开不出来」。
	var deck: Array = DataLoader.load_deck("res://data/decks/player_deck.json")
	b.setup(p, foes, deck, _table, seed_value)
	b.ai_sides = {"player": false, "enemy": false}
	b.first_move = "player"
	b.start_battle()
	b.begin_first_turn()
	# 用真实上限（KREDIT_CAP=12）而不是 40：指挥点是有天花板的，
	# 给 40 会让「ramp 回补 + 封顶」这条规则被误判成扣费错误。
	b.energy = Battle.KREDIT_CAP
	b.max_energy = Battle.KREDIT_CAP
	b.enemy_energy = Battle.KREDIT_CAP
	b.enemy_max_energy = Battle.KREDIT_CAP
	return b


## 把卡变成真实的 Card 对象（走 Card.from_dict，与生产路径同一条）。
func _card(c: Dictionary) -> Card:
	var d := (c as Dictionary).duplicate(true)
	d["count"] = 1
	return Card.from_dict(d)


func _put(b, u: Unit, line: String, idx: int) -> bool:
	return bool(b.board.place(u, line, idx))


func _unit(id: String, hp: int, atk: int, owner: String = "player", cls: String = "infantry") -> Unit:
	var u := Unit.new()
	u.id = id
	u.display_name = id
	u.max_hp = hp
	u.hp = hp
	u.attack = atk
	u.base_attack = atk
	u.owner = owner
	u.unit_class = cls
	return u


## 判断一个值是不是「坏数」（NaN / INF）。
func _bad_num(v: float) -> bool:
	return is_nan(v) or is_inf(v)


func _unit_ok(u: Unit, tag: String) -> void:
	if u == null:
		_ok(false, "%s：单位是 null" % tag)
		return
	var bad := ""
	if _bad_num(float(u.hp)) or _bad_num(float(u.max_hp)) or _bad_num(float(u.attack)):
		bad += " 数值为 NaN/INF；"
	if u.hp < 0:
		bad += " 血量为负（%d）；" % u.hp
	if u.max_hp < 0:
		bad += " 最大血量为负（%d）；" % u.max_hp
	if u.attack < 0:
		bad += " 攻击力为负（%d）；" % u.attack
	_ok(bad == "", "%s：%s" % [tag, bad])


# ---------------------------------------------------------------- [1] 数据一致性
func _audit_data() -> void:
	for c in _units():
		var cid := str(c.get("id", "?"))
		var probs: Array = []
		if int(c.get("cost", -1)) < 0 or int(c.get("cost", 999)) > 12:
			probs.append("cost=%s" % str(c.get("cost")))
		if int(c.get("attack", -1)) < 0:
			probs.append("attack=%s" % str(c.get("attack")))
		if int(c.get("defense", -1)) < 1:
			probs.append("defense=%s" % str(c.get("defense")))
		if str(c.get("unit_class", "")) == "":
			probs.append("unit_class 空")
		for a in _arr(c.get("abilities")):
			if not _effects.has(str(a)):
				probs.append("特效 %s 不存在" % str(a))
		_ok(probs.is_empty(), "%s 数据不合法：%s" % [cid, ", ".join(probs)])


# ---------------------------------------------------------------- [2][3] 部署 + 部署特效
func _audit_deploy() -> void:
	for c in _units():
		var cid := str(c.get("id", "?"))
		var card := _card(c)
		var dl := _self_delta(c)
		var b = _battle(11)
		# 先摆一个敌兵：`部署：打 1 个敌方单位 / 消灭 / 压制` 这类卡只有存在目标
		# 才会真的结算（没有目标时静默跳过是正确的，但审计就测不出东西了）。
		var dummy := _unit("dummy_e", 9, 1, "enemy")
		_put(b, dummy, "enemy_support", 3)
		var e0: int = int(b.energy)
		var n0: int = (b.board.units_in("player_support") as Array).size()
		var log0: int = (b.log_lines as Array).size()
		var okd: bool = b._deploy_unit(card, "player")
		_ok(okd, "%s 能量 %d >= 费用 %d，部署应当成功（实际 %s）" % [
			cid, e0, int(card.cost), str(okd)])
		if not okd:
			continue
		var after: int = (b.board.units_in("player_support") as Array).size()
		# 召唤类 on_deploy 会额外多出单位，所以只断言「至少 +1」。
		_ok(after >= n0 + 1, "%s 部署后支援线单位数 %d → %d（应至少 +1）" % [cid, n0, after])
		# 扣费：允许 on_deploy 的 ramp 回补，其余必须是「-费用」。
		var expect_energy: int = mini(Battle.KREDIT_CAP, e0 - int(card.cost) + int(dl["ramp"]))
		_ok(int(b.energy) == expect_energy, "%s 部署后指挥点 %d → %d（应 %d = %d-%d+%d）" % [
			cid, e0, int(b.energy), expect_energy, e0, int(card.cost), int(dl["ramp"])])
		# 找到刚落地的那个单位：按 id 精确找（召唤出来的 token 会和它同线）。
		var placed: Unit = _find_unit_by_id(b, cid, "player")
		if placed == null:
			_ok(false, "%s 部署后在场上找不到它" % cid)
			continue
		var expect_atk: int = int(card.attack) + int(dl["attack"])
		var atk_hi: int = expect_atk + int(dl.get("attack_maybe", 0))
		_ok(placed.attack >= expect_atk and placed.attack <= atk_hi,
			"%s 场上攻击力 %d 不在预期区间 %d..%d（卡面 %d + 必得 %d + 可能 %d）" % [
				cid, placed.attack, expect_atk, atk_hi, int(card.attack),
				int(dl["attack"]), int(dl.get("attack_maybe", 0))])
		# 有 on_deploy 特效就必须真的结算（战报变长）
		var has_deploy := false
		for a in _arr(c.get("abilities")):
			var d: Dictionary = _effects.get(str(a), {})
			if str(d.get("trigger", "")) == "on_deploy":
				has_deploy = true
		if has_deploy:
			var got: int = (b.log_lines as Array).size()
			_ok(got > log0, "%s 带 on_deploy 特效，但部署后战报没有增加（特效静默失效）" % cid)
		_unit_ok(placed, "%s 部署后数值卫生" % cid)
		_unit_ok(dummy, "%s 部署后敌兵数值卫生" % cid)


func _find_unit_by_id(b, uid: String, owner: String) -> Unit:
	for line in Board.LINES:
		for u in b.board.units_in(line):
			if u != null and str(u.id) == uid and str(u.owner) == owner:
				return u
	return null


func _last_non_hq(b, line: String) -> Unit:
	var arr: Array = b.board.units_in(line)
	for i in range(arr.size() - 1, -1, -1):
		var u: Unit = arr[i]
		if u != null and not u.is_hq:
			return u
	return null


# ---------------------------------------------------------------- [4] 主动技能
func _audit_active() -> void:
	for c in _units():
		var cid := str(c.get("id", "?"))
		for a in _arr(c.get("abilities")):
			var e: Dictionary = _effects.get(str(a), {})
			if str(e.get("trigger", "")) != "active":
				continue
			var b = _battle(13)
			var card := _card(c)
			if not b._deploy_unit(card, "player"):
				_ok(false, "%s 主动技能 %s：前置部署失败" % [cid, str(a)])
				continue
			var u: Unit = _find_unit_by_id(b, cid, "player")
			if u == null:
				_ok(false, "%s 主动技能 %s：场上找不到单位" % [cid, str(a)])
				continue
			# 造一个合法目标（按 scope 决定放友方还是敌方）
			var scope := str(e.get("scope", ""))
			var tgt: Unit = null
			if scope == "enemy_unit":
				tgt = _unit("tg_e", 6, 1, "enemy")
				_put(b, tgt, "front", 2)
			elif scope == "friendly_unit" or scope == "ally_unit":
				tgt = _unit("tg_f", 6, 1, "player")
				_put(b, tgt, "player_support", 2)
			b.energy = Battle.KREDIT_CAP
			var e0: int = int(b.energy)
			var okc: bool = b.use_unit_active(u, str(a), tgt)
			_ok(okc, "%s 主动技能「%s」开不出来（scope=%s，目标=%s）" % [
				cid, str(e.get("name", a)), scope, "有" if tgt != null else "无"])
			if okc:
				var cost := int(e.get("cost", 0))
				# 技能本身可能带 ramp（获得指挥点），扣费断言要把那部分加回来。
				var gain := 0
				if str(e.get("kind", "")) == "ramp":
					gain += int(e.get("value", 0))
				if str(e.get("kind", "")) == "siphon":
					# 抽能：敌方 -N、我方 +N → 我方净 +N，扣费断言要把这 N 加回来。
					gain += int(e.get("value", 0))
				for sub in _arr(e.get("also")):
					var sd: Dictionary = sub
					if str(sd.get("kind", "")) == "ramp":
						gain += int(sd.get("value", 0))
				var want := mini(Battle.KREDIT_CAP, e0 - cost + gain)
				_ok(int(b.energy) == want, "%s 主动技能「%s」指挥点 %d → %d（应 %d）" % [
					cid, str(e.get("name", a)), e0, int(b.energy), want])
			_unit_ok(u, "%s 开技能后数值卫生" % cid)


# ---------------------------------------------------------------- [5] 攻击
func _audit_attack() -> void:
	for c in _units():
		var cid := str(c.get("id", "?"))
		var b = _battle(17)
		var card := _card(c)
		if not b._deploy_unit(card, "player"):
			continue
		var u: Unit = _find_unit_by_id(b, cid, "player")
		if u == null:
			continue
		# 攻击者要在能打的位置：地面兵推到前线，空军/炮兵留在支援线也行
		u.reset_actions()
		if not (u.is_air() or u.is_artillery()):
			var front: int = int(b.board.first_empty_unit_slot("front"))
			if front != -1:
				var mypos: Array = b.board.position_of(u)
				b.board.move("player_support", int(mypos[1]), "front", front)
				u.reset_actions()
		# 目标放在敌方支援线（对地面单位来说要够得着，所以也放一个在前线）
		var foe_front := _unit("t_front", 12, 1, "enemy")
		_put(b, foe_front, "front", 3)
		var foe_sup := _unit("t_sup", 12, 1, "enemy")
		_put(b, foe_sup, "enemy_support", 3)
		b.energy = Battle.KREDIT_CAP
		var cands: Array = b.legal_attacks(u)
		if cands.is_empty():
			# 只在「确实一个合法目标都没有」时才算失败：本引擎里敌方支援线/前线
			# 总有一格，地面单位至少能打相邻线。
			_ok(false, "%s 一个合法攻击目标都没有（前线/支援线都放了敌兵）" % cid)
			continue
		_ok(true, "%s 能选到 %d 个攻击目标" % [cid, cands.size()])
		var target: Unit = cands[0]
		var hp0: int = target.hp
		var okay: bool = b.attack_unit(u, target)
		_ok(okay, "%s 攻击第一个合法目标失败" % cid)
		if okay:
			_ok(target.hp <= hp0, "%s 攻击后目标血量反而增加了（%d → %d）" % [cid, hp0, target.hp])
		_unit_ok(u, "%s 攻击后自身数值卫生" % cid)
		_unit_ok(target, "%s 攻击后目标数值卫生" % cid)


# ---------------------------------------------------------------- [5b] 炮兵跨线（用户点名）
func _audit_artillery_range() -> void:
	print("[炮兵跨线] KARDS：炮兵可以打任意线（前线和支援战线都能打）")
	# 支援线炮兵 → 敌方支援线（跨两条线）
	var b = _battle(19)
	var arty := _unit("arty", 6, 3, "player", "artillery")
	_put(b, arty, "player_support", 2)
	var foe_sup := _unit("fs", 10, 1, "enemy")
	_put(b, foe_sup, "enemy_support", 2)
	arty.has_attacked = false
	arty.has_moved = false
	_ok(bool(b.attack_unit(arty, foe_sup)), "支援线炮兵能打敌方支援线（跨两条线）")
	_ok(foe_sup.hp < 10, "跨线炮击真的造成了伤害（10 → %d）" % foe_sup.hp)

	# 支援线炮兵 → 前线
	var b2 = _battle(21)
	var arty2 := _unit("arty2", 6, 3, "player", "artillery")
	_put(b2, arty2, "player_support", 2)
	var foe_front := _unit("ff", 10, 1, "enemy")
	_put(b2, foe_front, "front", 2)
	arty2.has_attacked = false
	_ok(bool(b2.attack_unit(arty2, foe_front)), "支援线炮兵能打前线")

	# 反例：步兵支援线 → 敌方支援线 必须失败（这是「只能打相邻线」的边界）
	var b3 = _battle(23)
	var inf := _unit("inf", 6, 3, "player", "infantry")
	_put(b3, inf, "player_support", 2)
	var foe3 := _unit("fs3", 10, 1, "enemy")
	_put(b3, foe3, "enemy_support", 2)
	inf.has_attacked = false
	_ok(not bool(b3.attack_unit(inf, foe3)), "步兵不能支援线直接打敌方支援线（反例）")
	_ok(foe3.hp == 10, "被拦下的攻击不造成伤害")

	# 炮兵攻击不受反击
	var b4 = _battle(25)
	var arty4 := _unit("arty4", 6, 3, "player", "artillery")
	_put(b4, arty4, "front", 2)
	var tough := _unit("tough", 20, 8, "enemy")
	_put(b4, tough, "enemy_support", 2)
	arty4.has_attacked = false
	_ok(bool(b4.attack_unit(arty4, tough)), "炮兵攻击成立")
	_ok(arty4.hp == 6, "炮兵攻击不受反击（应保持 6，实际 %d）" % arty4.hp)

	# AI 也要会用炮兵跨线打
	var b5 = _battle(27)
	var ai_arty := _unit("ai_arty", 6, 3, "enemy", "artillery")
	_put(b5, ai_arty, "enemy_support", 2)
	var my_sup := _unit("ms", 10, 1, "player")
	_put(b5, my_sup, "player_support", 2)
	b5.enemy_energy = 40
	ai_arty.has_attacked = false
	var tgts: Array = b5._ai_attack_targets("enemy")
	var reachable := false
	for t in tgts:
		var tp: Array = b5.board.position_of(t)
		if not tp.is_empty() and str(tp[0]) == "player_support":
			reachable = true
	_ok(reachable, "AI 的候选目标里包含玩家支援线（炮兵够得着）")


# ---------------------------------------------------------------- [6] 全局数值卫生
func _audit_invariants() -> void:
	# 跑一局完整 AI 对 AI，结束后检查棋盘上不该有死单位 / 坏数
	var b := Battle.new()
	var p := Unit.from_dict({"id": "p", "name": "P", "hp": 60})
	var e := Unit.from_dict({"id": "e", "name": "E", "hp": 60})
	var foes: Array[Unit] = [e]
	var deck: Array = DataLoader.load_deck("res://data/decks/player_deck.json")
	b.setup(p, foes, deck, _table, 31)
	b.set_nation("player", "natlan")
	b.set_nation("enemy", "natlan")
	var deck2: Array = DataLoader.load_deck("res://data/decks/enemy_deck.json")
	b.enemy_deck.clear()
	for c in deck2:
		b.enemy_deck.append(c)
	var res: String = b.run_auto(40)
	_ok(res in ["WIN", "LOSE"], "整局 AI 对 AI 能打完（结果 %s）" % res)
	var ghosts := 0
	var bad := 0
	for line in Board.LINES:
		for u in b.board.units_in(line):
			if u == null:
				continue
			# 总部被打空时会以 hp=0 留在棋盘上（结算画面要靠它显示），
			# 那是正常状态，不算幽灵单位。
			if u.hp <= 0 and not u.is_hq:
				ghosts += 1
			if _bad_num(float(u.hp)) or _bad_num(float(u.attack)):
				bad += 1
	_ok(ghosts == 0, "对局结束后棋盘上没有 hp<=0 的幽灵单位（实际 %d）" % ghosts)
	_ok(bad == 0, "对局结束后没有 NaN/INF 的数值（实际 %d）" % bad)
	_ok((b.hand as Array).size() <= Battle.MAX_HAND, "手牌不超过上限（%d ≤ %d）" % [(b.hand as Array).size(), Battle.MAX_HAND])
	_ok(int(b.energy) >= 0 and int(b.energy) <= Battle.KREDIT_CAP,
		"指挥点在 0~%d 之间（实际 %d）" % [Battle.KREDIT_CAP, int(b.energy)])
