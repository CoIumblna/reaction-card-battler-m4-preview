extends SceneTree
## 全量扫「角色主动技能能不能放」—— 用户报「有些角色技能不能释放，检查是否为bug」。
##
## 做法：逐张单位卡开一局干净的 battle（复用 hq_skill_reach_check 的构造方式），
## 把这张卡当 0 费打进场，然后按技能 scope 备好目标，调 use_unit_active()。
## 每个技能独立开局，避免「每回合一次」和前置条件互相污染（上一版探针踩过这个坑）。
##
## 用法：$g --headless --path . --script res://tools/skill_reach_check.gd

const NATIONS := ["mondstadt", "liyue", "inazuma", "sumeru", "fontaine", "natlan", "snezhnaya"]

var _pass := 0
var _fail := 0
var _fail_list: Array = []
var _done := false


func _make_battle(nation_id: String):
	var Battle = load("res://src/core/battle.gd")
	var DataLoader = load("res://src/core/data_loader.gd")
	var ReactionTableC = load("res://src/core/reaction_table.gd")
	var UnitC = load("res://src/core/unit.gd")

	var table = ReactionTableC.new()
	table.load_from_file("res://data/tables/reactions.json")
	var deck: Array = DataLoader.load_deck("res://data/decks/player_deck.json")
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


func _process(_d: float) -> bool:
	if _done:
		return true
	_done = true

	var DataLoader = load("res://src/core/data_loader.gd")
	var CardScript = load("res://src/core/card.gd")
	# 要的是原始字典（cards.json 里的条目），不是 Card 对象 —— load_cards() 返回
	# Array[Card]，上面没有 abilities/nation 这些字段。
	var cards: Array = (DataLoader.load_json("res://data/tables/cards.json") as Dictionary).get("cards", [])
	var eff: EffectEngine = EffectEngine.new()
	eff.load_from_file()

	var checked := 0
	for c in cards:
		if str(c.get("type", "")) != "unit":
			continue
		var acts: Array = []
		for a in (c.get("abilities", []) as Array):
			var e := eff.get_effect(str(a))
			if e.is_empty():
				continue
			if str(e.get("trigger", "")) == EffectEngine.TRIGGER_ACTIVE:
				acts.append(e)
		if acts.is_empty():
			continue
		checked += 1
		var nat := str(c.get("nation", ""))
		if not NATIONS.has(nat):
			nat = "mondstadt"
		for e in acts:
			_try_card(nat, c, e, DataLoader, CardScript)

	print("")
	print("[单位主动技能可达性] 有主动技能的单位卡：%d 张  通过 %d / 失败 %d" % [
		checked, _pass, _fail])
	for s in _fail_list:
		print("  [FAIL] " + str(s))
	print("SKILLREACH CHECKS=%d FAILS=%d" % [_pass + _fail, _fail])
	quit(0 if _fail == 0 else 1)
	return true


func _try_card(nat: String, c: Dictionary, e: Dictionary, DataLoader, CardScript) -> void:
	var b = _make_battle(nat)
	if b == null:
		_fail += 1
		_fail_list.append("%s：battle 构造失败" % str(c.get("name", "?")))
		return
	# 【先给敌方放一个 99 血训练靶】放在打牌之前！
	# 这张卡的 on_deploy 特效常常会把敌方唯一的单位打死/推走，
	# 等到需要目标时再补就晚了（打牌后补也补不上：_deploy_unit 需要合法卡对象）。
	# 【字段名是 defense 不是 hp】Card.from_dict 只认 "defense"，
	# 写 "hp" 会得到 0 血单位 —— 一进场就死，于是「技能没目标」看着像技能坏了。
	var dummy = CardScript.from_dict({"id": "t_dummy", "name": "训练靶", "type": "unit",
		"cost": 0, "attack": 0, "defense": 99, "element": "none", "nation": "none"})
	dummy.cost = 0
	b.enemy_energy = 12
	b.call("_deploy_unit", dummy, "enemy", 0)

	# 把这张卡以 0 费打进我方支援线
	var card = CardScript.from_dict(c)
	card.cost = 0
	if not b.play_card(card, null):
		_fail += 1
		_fail_list.append("%s(%s)：连场都上不去（play_card 返回 false）" % [
			c.get("name", "?"), c.get("id", "?")])
		return
	var me: Unit = null
	for u in b.units_on_board("player"):
		if not u.is_hq and str(u.id) == str(c.get("id", "")):
			me = u
			break
	if me == null:
		_fail += 1
		_fail_list.append("%s(%s)：上场后找不到这个单位" % [
			c.get("name", "?"), c.get("id", "?")])
		return
	# 敌方要有非总部单位，供指向敌人的技能选靶。
	# 【必须先造一个新的肉盾单位】—— 这张卡的 on_deploy 特效往往会打/推/弹射敌方单位，
	# 复用开局那个 2 血空降兵时它已经被 on_deploy 打死了，target 变 null，
	# 于是「技能放不出」是**测试自己造成的假失败**（第一版 6 张全踩这个坑）。
	var foe: Unit = null
	for u in b.units_on_board("enemy"):
		if not u.is_hq and u.hp > 0:
			foe = u
			break
	# 【第二道保险】有些卡的 on_deploy 是 execute（g028 烟绯：消灭攻击力 ≤2 的敌方单位）
	# 或 bounce（g036 蓝砚：把敌方单位退回支援阵线 → 支援线已满则回手牌）——
	# 它们会把上面那个训练靶直接清掉。这时「技能没目标」不是技能坏了，
	# 是**靶子被自己的部署特效先打死了**。补一个新的高攻靶（攻击 9 > execute 阈值 2，
	# 且不会被 bounce 送走第二次）再把目标重新扫一遍。
	if foe == null:
		var dummy2 = CardScript.from_dict({"id": "t_dummy2", "name": "后备靶", "type": "unit",
			"cost": 0, "attack": 9, "defense": 99, "element": "none", "nation": "none"})
		dummy2.cost = 0
		b.enemy_energy = 12
		b.call("_deploy_unit", dummy2, "enemy", 0)
		for u in b.units_on_board("enemy"):
			if not u.is_hq and u.hp > 0:
				foe = u
				break
	var scope := str(e.get("scope", ""))
	var target: Unit = null
	match scope:
		"enemy_unit":
			target = foe
		"friendly_unit", "ally_unit":
			target = me
		_:
			target = null
	var ok: bool = b.use_unit_active(me, str(e.get("id", "")), target)
	if ok:
		_pass += 1
	else:
		_fail += 1
		_fail_list.append("%s(%s) 「%s」 scope=%s kind=%s cost=%s" % [
			c.get("name", "?"), c.get("id", "?"),
			str(e.get("name", e.get("id", "?"))), scope,
			str(e.get("kind", "")), str(e.get("cost", 0))])
