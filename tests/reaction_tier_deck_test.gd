extends "res://tests/lib/test_base.gd"
## 第三十一轮：星/月反应接入 —— 「要有能够触发的卡组（要有体系）」验收测试
##
## 用户 m55318：「把原神的星和月反应加入，要有能够触发的卡组（要有体系），
## 直接查询七圣召唤的反应表即可，你之前可能做过，但是没有接入。」
##
## 背景：`data/tables/reactions.json` 早就有 tiered（月感电/月绽放/月结晶/星超导/星扩散）
## 与 blessings（月兆祝福 lunar / 星烁祝福 stellar），载体卡 g085 哥伦比娅 与 a004 丝柯克，
## 但 ① 没有任何牌组带 g085 ② `_reaction_tiers` 只查「这一击的攻守方」两个单位，
## 要求载体亲自参战才触发 → 实际对局里几乎打不出星/月反应。
## 本轮：祝福改成**队伍级光环**（setup 时扫双方牌组 → `Battle.team_blessings`，
## `StatRules._reaction_tiers` 并进 out），并新增 5 张体系牌组 deck_11..15。
##
## 本测试覆盖：牌组数据完整 → 队伍祝福读得到 → 反应表选到升级版 → 实战 run_auto 真打出来
## → 拿掉载体后回落基础反应。

const EXPECTED_CHECKS := 33

const DECKS := [
	{"n": 11, "name": "月下雷潮", "carrier": "g085", "blessing": "lunar", "reaction": "月感电", "elements": ["lightning", "water"], "base": "感电"},
	{"n": 12, "name": "月下花海", "carrier": "g085", "blessing": "lunar", "reaction": "月绽放", "elements": ["dendro", "water"], "base": "绽放"},
	{"n": 13, "name": "月下玉璧", "carrier": "g085", "blessing": "lunar", "reaction": "月结晶", "elements": ["geo", "water"], "base": "结晶"},
	{"n": 14, "name": "星陨凛冬", "carrier": "a004", "blessing": "stellar", "reaction": "星超导", "elements": ["ice", "lightning"], "base": "超导"},
	{"n": 15, "name": "星风凛冬", "carrier": "a004", "blessing": "stellar", "reaction": "星扩散", "elements": ["ice", "wind"], "base": "扩散"},
]


func _initialize() -> void:
	print("========== 星/月反应接入（第三十一轮） ==========")
	_test_deck_data()
	_test_team_blessings()
	_test_tiered_pick()
	_test_end_to_end()
	_test_without_carrier()
	_finish()


# ---------------------------------------------------------------- 夹具

func _deck_path(d: Dictionary) -> String:
	return "res://data/decks/deck_%d.json" % int(d["n"])


## 用指定牌组建一局（双方对手同 enemy_deck，与 balance_sim 的 setup 一致）。
## drop_carrier=true 时把 g085 / a004 从玩家牌组里剔除，用来验证「没有祝福 → 基础反应」。
func _new_battle(path: String, seed_value: int, drop_carrier: bool = false) -> Battle:
	var table := ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")
	var b := Battle.new()
	var p := Unit.from_dict({"id": "p", "name": "旅行者", "hp": 60})
	var e := Unit.from_dict({"id": "e", "name": "训练假人", "hp": 60})
	var foes: Array[Unit] = [e]
	var d1: Array = DataLoader.load_deck(path)
	if drop_carrier:
		var filtered: Array = []
		for c in d1:
			if c.id != "g085" and c.id != "a004":
				filtered.append(c)
		d1 = filtered
	var d2: Array = DataLoader.load_deck("res://data/decks/enemy_deck.json")
	var h1: Dictionary = DataLoader.load_deck_hq(path)
	var h2: Dictionary = DataLoader.load_deck_hq("res://data/decks/enemy_deck.json")
	b.setup(p, foes, d1, table, seed_value, h1, h2, d2)
	b.set_nation("player", DataLoader.load_deck_nation(path))
	b.set_nation("enemy", DataLoader.load_deck_nation("res://data/decks/enemy_deck.json"))
	return b


# ---------------------------------------------------------------- [1] 牌组数据

func _test_deck_data() -> void:
	print("[1] 5 张星/月体系牌组：39 张、含载体、总部可加载")
	for d in DECKS:
		var path := _deck_path(d)
		var deck: Array = DataLoader.load_deck(path)
		_check_eq(deck.size(), 39, "deck_%d「%s」正好 39 张" % [int(d["n"]), str(d["name"])])
		var has_carrier := false
		for c in deck:
			if str(c.id) == str(d["carrier"]):
				has_carrier = true
				break
		_check(has_carrier, "deck_%d 编入了载体卡 %s" % [int(d["n"]), str(d["carrier"])])
		var hq: Dictionary = DataLoader.load_deck_hq(path)
		_check(not hq.is_empty(), "deck_%d 的总部可加载" % int(d["n"]))


# ---------------------------------------------------------------- [2] 队伍级祝福

func _test_team_blessings() -> void:
	print("[2] setup() 时从牌组扫描出整队祝福（team_blessings）")
	for d in DECKS:
		var b := _new_battle(_deck_path(d), 1001)
		var got: Array = b.team_blessings.get("player", [])
		_check(got.has(str(d["blessing"])), "deck_%d 的队伍带 %s 祝福（实际 %s）" % [int(d["n"]), str(d["blessing"]), str(got)])


# ---------------------------------------------------------------- [3] 反应表选到升级版

func _test_tiered_pick() -> void:
	print("[3] 有队伍祝福时，对应的元素组合选到升级反应")
	for d in DECKS:
		var b := _new_battle(_deck_path(d), 1001)
		var tiers: Array = b._reaction_tiers(null, null)
		var els: Array = d["elements"]
		var act: Dictionary = Damage.pick_reaction(str(els[0]), str(els[1]), b.reaction_table, tiers)
		_check_eq(str(act.get("name", "")), str(d["reaction"]), "deck_%d 的 %s+%s →「%s」" % [int(d["n"]), str(els[0]), str(els[1]), str(d["reaction"])])


# ---------------------------------------------------------------- [4] 实战触发

func _test_end_to_end() -> void:
	print("[4] 实战 run_auto：每张牌组 20 局内真打出过本体系的月/星反应")
	for d in DECKS:
		var hit := false
		var hit_seed := 0
		for s in range(1001, 1021):
			var b := _new_battle(_deck_path(d), s)
			b.run_auto(40)
			for line in b.log_lines:
				if line.find(str(d["reaction"])) >= 0:
					hit = true
					hit_seed = s
					break
			if hit:
				break
		_check(hit, "deck_%d 20 局内打出过「%s」（seed=%d）" % [int(d["n"]), str(d["reaction"]), hit_seed])


# ---------------------------------------------------------------- [5] 无载体回落基础

func _test_without_carrier() -> void:
	print("[5] 把载体从牌组里拿掉 → 没有队伍祝福，反应回落基础版")
	var b := _new_battle("res://data/decks/deck_11.json", 1001, true)
	_check(b.team_blessings.get("player", []).is_empty(), "剔除 g085 后队伍没有 lunar 祝福")
	var act: Dictionary = Damage.pick_reaction("lightning", "water", b.reaction_table, b._reaction_tiers(null, null))
	_check_eq(str(act.get("name", "")), "感电", "无祝福时 雷+水 回到基础「感电」")
	var b2 := _new_battle("res://data/decks/deck_14.json", 1001, true)
	_check_eq(str(Damage.pick_reaction("ice", "lightning", b2.reaction_table, b2._reaction_tiers(null, null)).get("name", "")), "超导", "无祝福时 冰+雷 回到基础「超导」")
