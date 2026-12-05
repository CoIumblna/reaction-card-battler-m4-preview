extends SceneTree
## 主动技能结算自检。
##
## 为什么需要它：主动技能在数据层是「主效果 + also 追加效果」两段式
## （见 gen_cards.py 的 burst_active_spec），很容易出现「主伤害打了、追加效果没打」
## 或者「追加效果算错目标」这类不会让别的测试变红的错误。
##
## 覆盖：穿透(splash) 打同线邻居 / 治疗自身 / 全体治疗 / 召唤 / 扣指挥点 /
## 每回合只能一次 / 目标非法时拒绝。
##
## 注意：不写死卡 id —— 卡池是生成器产出的，id 会随角色顺序变。按「技能形状」现找。

const EXPECTED_CHECKS := 16
var _checks := 0
var _fails := 0
var _cards: Array = []
var _effects: Dictionary = {}


func _initialize() -> void:
	var cj := DataLoader.load_json("res://data/tables/cards.json")
	_cards = cj.get("cards", [])
	var ej := DataLoader.load_json("res://data/tables/effects.json")
	for e in ej.get("effects", []):
		_effects[str(e.get("id", ""))] = e
	_test_splash()
	_test_heal_self()
	_test_heal_all()
	_test_summon()
	_test_cost_and_once()
	print("共 %d 项检查，失败 %d 项" % [_checks, _fails])
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [_checks, _fails, EXPECTED_CHECKS])
	print("PASS" if _fails == 0 else "FAIL")
	quit(0 if _fails == 0 else 1)


func _ok(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_fails += 1
		print("[FAIL] %s" % msg)


## 找一张「主动技能同时含某几种 also kind」的单位卡。返回 [card_id, ability_id] 或 []。
func _find_active(want_kind: String, want_also: Array) -> Array:
	for c in _cards:
		if str(c.get("type", "")) != "unit":
			continue
		for a in c.get("abilities", []):
			var d: Dictionary = _effects.get(str(a), {})
			if d.is_empty() or str(d.get("trigger", "")) != "active":
				continue
			if str(d.get("kind", "")) != want_kind:
				continue
			var got: Array = []
			for s in d.get("also", []):
				got.append(str((s as Dictionary).get("kind", "")))
			var all_in := true
			for w in want_also:
				if not got.has(str(w)):
					all_in = false
					break
			if all_in:
				return [str(c.get("id", "")), str(a), d]
	return []


func _battle() -> Battle:
	var b := Battle.new()
	var me := Unit.from_dict({"id": "me", "name": "我方总部", "hp": 20, "is_hq": true, "owner": "player"})
	var foe := Unit.from_dict({"id": "foe", "name": "敌方总部", "hp": 20, "is_hq": true, "owner": "enemy"})
	var deck: Array[Card] = []
	b.ai_sides = {"player": false, "enemy": false}
	var foes: Array[Unit] = [foe]
	b.setup(me, foes, deck, ReactionTable.new(), 7)
	return b


func _u(uid: String, hp: int, atk: int, owner: String) -> Unit:
	return Unit.from_dict({
		"id": uid, "name": uid, "hp": hp, "attack": atk, "owner": owner,
		"operation_cost": 1, "element": "none", "unit_class": "infantry",
	})


## 穿透：主伤害打目标，splash 打同线其它敌人（不含目标自己）。
func _test_splash() -> void:
	var found := _find_active("damage", ["splash"])
	_ok(not found.is_empty(), "存在带穿透的主动技能")
	if found.is_empty():
		return
	var d: Dictionary = found[2]
	var mv := int(d.get("value", 0))
	var sv := 0
	for s in d.get("also", []):
		if str((s as Dictionary).get("kind", "")) == "splash":
			sv = int((s as Dictionary).get("value", 0))
	var b := _battle()
	b.set("energy", 10)
	var a := _u("a", 20, 2, "enemy")
	var c := _u("c", 20, 2, "enemy")
	var e3 := _u("d", 20, 2, "enemy")
	b.board.place(a, "front", 1)
	b.board.place(c, "front", 2)
	b.board.place(e3, "front", 3)
	var me := _u("me_u", 20, 3, "player")
	me.abilities.append(str(found[1]))
	b.board.place(me, "player_support", 1)
	var ok := b.use_unit_active(me, str(found[1]), a)
	_ok(ok, "穿透技能能发动")
	_ok(a.hp == 20 - mv, "主目标只吃主伤害 %d（20 → %d）" % [mv, a.hp])
	_ok(c.hp == 20 - sv, "同线邻居 c 吃 %d 点穿透（20 → %d）" % [sv, c.hp])
	_ok(e3.hp == 20 - sv, "同线邻居 d 吃 %d 点穿透（20 → %d）" % [sv, e3.hp])


## 治疗自身：主动 damage + also heal(self)。
func _test_heal_self() -> void:
	var found := _find_active("damage", ["heal"])
	var hv := 0
	if not found.is_empty():
		for s in (found[2] as Dictionary).get("also", []):
			if str((s as Dictionary).get("kind", "")) == "heal" and str((s as Dictionary).get("scope", "")) == "self":
				hv = int((s as Dictionary).get("value", 0))
	_ok(hv > 0, "存在「造成伤害并治疗自身」的主动技能")
	if hv <= 0:
		return
	var b := _battle()
	b.set("energy", 10)
	var a := _u("a", 40, 2, "enemy")
	b.board.place(a, "front", 1)
	var me := _u("me_u", 4, 3, "player")
	me.max_hp = 20
	me.abilities.append(str(found[1]))
	b.board.place(me, "player_support", 1)
	b.use_unit_active(me, str(found[1]), a)
	_ok(me.hp == 4 + hv, "治疗自身 +%d（4 → %d，实际 %d）" % [hv, 4 + hv, me.hp])


## 全体治疗：主动 heal + scope all_friendly（无目标）。
func _test_heal_all() -> void:
	var found := _find_active("heal", [])
	var hv := 0
	if not found.is_empty() and str((found[2] as Dictionary).get("scope", "")) == "all_friendly":
		hv = int((found[2] as Dictionary).get("value", 0))
	_ok(hv > 0, "存在全体治疗的主动技能")
	if hv <= 0:
		return
	var b := _battle()
	b.set("energy", 10)
	var u1 := _u("u1", 3, 2, "player")
	u1.max_hp = 20
	u1.abilities.append(str(found[1]))
	b.board.place(u1, "player_support", 1)
	var u2 := _u("u2", 2, 2, "player")
	u2.max_hp = 20
	b.board.place(u2, "player_support", 2)
	b.use_unit_active(u1, str(found[1]), null)
	_ok(u1.hp == 3 + hv, "全体治疗：施法者 +%d（实际 %d）" % [hv, u1.hp])
	_ok(u2.hp == 2 + hv, "全体治疗：队友 +%d（实际 %d）" % [hv, u2.hp])


## 召唤：主动技能带 summon 追加项时，我方多一个单位。
func _test_summon() -> void:
	var found := _find_active("damage", ["summon"])
	_ok(not found.is_empty(), "存在「造成伤害并召唤」的主动技能")
	if found.is_empty():
		return
	var b := _battle()
	b.set("energy", 10)
	var a := _u("a", 40, 2, "enemy")
	b.board.place(a, "front", 1)
	var me := _u("me_u", 20, 3, "player")
	me.abilities.append(str(found[1]))
	b.board.place(me, "player_support", 1)
	var before: int = b.units_on_board("player").size()
	b.use_unit_active(me, str(found[1]), a)
	var after: int = b.units_on_board("player").size()
	_ok(after == before + 1, "召唤后我方多 1 个单位（%d → %d）" % [before, after])


## 扣费与每回合一次。
func _test_cost_and_once() -> void:
	var found := _find_active("damage", [])
	_ok(not found.is_empty(), "存在主动伤害技能")
	if found.is_empty():
		return
	var b := _battle()
	b.set("energy", 10)
	var a := _u("a", 40, 2, "enemy")
	b.board.place(a, "front", 1)
	var me := _u("me_u", 20, 3, "player")
	me.abilities.append(str(found[1]))
	b.board.place(me, "player_support", 1)
	var cost := int((found[2] as Dictionary).get("cost", 2))
	var e0: int = b.energy
	b.use_unit_active(me, str(found[1]), a)
	_ok(b.energy == e0 - cost, "扣指挥点 %d（%d → %d）" % [cost, e0, b.energy])
	_ok(not b.use_unit_active(me, str(found[1]), a), "同一回合第二次应被拒绝")
	_ok(not b.use_unit_active(me, str(found[1]), me), "非法的自方目标应被拒绝")
