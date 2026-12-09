extends SceneTree
## 每种特效/机制一个「简易测试关卡」。
##
## 为什么这么做：data/tables/effects.json 里有 47 种 kind，battle.gd 的
## _apply_one_effect 也认这 47 种。但以前只有 novel_effects_check.gd 覆盖了 12 种，
## 剩下 35 种「有没有真的生效」没人验证过 —— 一张卡打出去没反应，玩家以为是自己不会玩。
##
## 每个 LEVEL = 造最小战斗场景 → 灌 1 条特效 → 结算 → 断言。
##   [LEVEL 03/47] damage —— PASS  期望 hp 10->6，实际 10->6
##   [LEVEL 04/47] taunt  —— FAIL  期望 attacker 被拦，实际攻击成功
##
## 用法：
##   $g --path . --headless --script res://tools/mechanic_levels.gd
##   $g --path . --headless --script res://tools/mechanic_levels.gd -- --only damage
##   $g --path . --headless --script res://tools/mechanic_levels.gd -- --list
##
## 退出码：FAIL>0 就 1，否则 0。

const EXPECTED_LEVELS := 47

## 全部 kind，顺序与 src/core/battle.gd 的 match kind 一致（47 个）。
const ALL_KINDS := [
	"draw", "deny_draw", "add_card", "no_counter", "forbid_move",
	"reduce_damage", "ramp", "mill", "insight", "swap_hand",
	"tutor_type", "akasha", "tutor_high", "resurrect", "summon",
	"equip", "intel_pick", "damage", "heal", "shield",
	"stat_mod", "suppress", "bounce", "splash", "bulwark",
	"seal", "advocate", "nightsoul", "drain", "taunt",
	"element_shift", "aura_drain", "chain", "mirror", "steal_buff",
	"purge", "siphon", "reflect", "push_back", "blood_pact",
	"mark", "verdict", "sacrifice", "recall", "smoke",
	"reset_action", "execute",
]

var _pass := 0
var _fail := 0
var _skip := 0
var _only := ""
var _results: Array = []


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		if args[i] == "--only" and i + 1 < args.size():
			_only = args[i + 1]
			i += 1
		elif args[i] == "--list":
			for k in ALL_KINDS:
				print(k)
			quit(0)
			return
		i += 1

	print("========== 机制测试关卡（mechanic_levels）==========")
	print("kind 总数 = %d" % ALL_KINDS.size())

	var list: Array = ALL_KINDS
	if _only != "":
		list = []
		for k in ALL_KINDS:
			if k == _only:
				list.append(k)
		if list.is_empty():
			printerr("[LEVEL] 未知 kind: %s（用 --list 看全部）" % _only)
			quit(2)
			return

	var idx := 0
	for kind in list:
		idx += 1
		var res := _run_level(str(kind))
		var tag := "PASS" if bool(res.ok) else "FAIL"
		if bool(res.ok):
			_pass += 1
		else:
			_fail += 1
		print("[LEVEL %02d/%02d] %-14s —— %s  %s" % [
			idx, list.size(), kind, tag, str(res.msg)])
		_results.append({"kind": str(kind), "ok": bool(res.ok), "msg": str(res.msg)})

	print("")
	print("---------------------------------------")
	print("LEVELS=%d PASS=%d FAIL=%d" % [_pass + _fail, _pass, _fail])
	if _only == "" and ALL_KINDS.size() != EXPECTED_LEVELS:
		print("[WARN] EXPECTED_LEVELS=%d 与 ALL_KINDS=%d 不一致" % [
			EXPECTED_LEVELS, ALL_KINDS.size()])
	# FAIL 明细（方便复制进报告）
	if _fail > 0:
		print("--- FAIL 明细 ---")
		for r in _results:
			if not bool(r.ok):
				print("  %-14s %s" % [r.kind, r.msg])
	quit(0 if _fail == 0 else 1)


# ══════════════ 场景搭建 ══════════════

## 空白战场：player 一个 10 血 1 攻单位在支援线，enemy 一个 10 血 1 攻单位在前线。
## 牌库各 8 张（抽牌类机制要真的能抽到）。
func _mkb() -> Battle:
	var b := Battle.new()
	var deck: Array[Card] = []
	var pool := DataLoader.load_cards()
	var n: int = 0
	for c in pool:
		if n >= 12:
			break
		deck.append(c)
		n += 1
	var me := Unit.from_dict({"id": "p", "name": "我方勇者", "hp": 10,
		"attack": 1, "owner": "player"})
	# 注意：setup() 的形参是 Array[Unit] / Array[Card]，必须用**类型化数组**，
	# 否则 GDScript 会在运行时报 "Trying to assign an array of type Array to
	# a variable of type Array[Unit]"，而且 enemies 会静默变空 → 后面全部 NPE。
	var foes: Array[Unit] = []
	var foe := Unit.from_dict({"id": "e", "name": "敌方哨兵", "hp": 10,
		"attack": 1, "owner": "enemy"})
	foes.append(foe)
	b.setup(me, foes, deck, _table(), 12345)
	b.ai_sides = {"player": false, "enemy": false}
	b.board.setup()
	b.board.place(me, "player_support", 2)
	b.board.place(foe, "front", 2)
	b.turn = 3
	b.enemy_turns_taken = 3
	# 注意 KREDIT_CAP=12：_gain 会 mini(12, ...)——把 energy 设成 20 会让
	# 「+3 指挥点」的断言永远失败（20 被夹回 12），那是测试环境错、不是引擎 bug。
	b.energy = 6
	b.enemy_energy = 6
	# 手牌先垫 3 张：swap_hand / akasha / tutor_high 这类「弃 1 抽 1」的空手牌会直接 return false
	for i in range(3):
		(b.hand as Array).append(pool[i])
		(b.enemy_hand as Array).append(pool[i])
	return b


func _table() -> ReactionTable:
	var t := ReactionTable.new()
	t.load_from_file("res://data/tables/reactions.json")
	return t


func _u(id: String, owner: String, hp: int = 10, atk: int = 1) -> Unit:
	return Unit.from_dict({"id": id, "name": id, "hp": hp, "attack": atk,
		"owner": owner, "unit_class": "infantry", "element": "none"})


func _apply(b: Battle, src: Unit, e: Dictionary, extra: Dictionary = {}) -> bool:
	return bool(b.call("_apply_one_effect", src, e, extra))


func _foe(b: Battle) -> Unit:
	return b.board.ENEMY_HQ if false else b.enemies[0]


func _myp(b: Battle) -> Unit:
	return b.player


func _ok(msg: String) -> Dictionary:
	return {"ok": true, "msg": msg}


func _bad(msg: String) -> Dictionary:
	return {"ok": false, "msg": msg}


func _chk(cond: bool, ok_msg: String, bad_msg: String) -> Dictionary:
	return {"ok": cond, "msg": ok_msg if cond else bad_msg}


# ══════════════ 每 kind 一个 level ══════════════
func _run_level(kind: String) -> Dictionary:
	match kind:
		"draw": return _lv_draw()
		"deny_draw": return _lv_deny_draw()
		"add_card": return _lv_add_card()
		"no_counter": return _lv_no_counter()
		"forbid_move": return _lv_forbid_move()
		"reduce_damage": return _lv_reduce_damage()
		"ramp": return _lv_ramp()
		"mill": return _lv_mill()
		"insight": return _lv_insight()
		"swap_hand": return _lv_swap_hand()
		"tutor_type": return _lv_tutor_type()
		"akasha": return _lv_akasha()
		"tutor_high": return _lv_tutor_high()
		"resurrect": return _lv_resurrect()
		"summon": return _lv_summon()
		"equip": return _lv_equip()
		"intel_pick": return _lv_intel_pick()
		"damage": return _lv_damage()
		"heal": return _lv_heal()
		"shield": return _lv_shield()
		"stat_mod": return _lv_stat_mod()
		"suppress": return _lv_suppress()
		"bounce": return _lv_bounce()
		"splash": return _lv_splash()
		"bulwark": return _lv_bulwark()
		"seal": return _lv_seal()
		"advocate": return _lv_advocate()
		"nightsoul": return _lv_nightsoul()
		"drain": return _lv_drain()
		"taunt": return _lv_taunt()
		"element_shift": return _lv_element_shift()
		"aura_drain": return _lv_aura_drain()
		"chain": return _lv_chain()
		"mirror": return _lv_mirror()
		"steal_buff": return _lv_steal_buff()
		"purge": return _lv_purge()
		"siphon": return _lv_siphon()
		"reflect": return _lv_reflect()
		"push_back": return _lv_push_back()
		"blood_pact": return _lv_blood_pact()
		"mark": return _lv_mark()
		"verdict": return _lv_verdict()
		"sacrifice": return _lv_sacrifice()
		"recall": return _lv_recall()
		"smoke": return _lv_smoke()
		"reset_action": return _lv_reset_action()
		"execute": return _lv_execute()
		_:
			_skip += 1
			return _bad("未实现的 level（ALL_KINDS 里有但 _run_level 没分支）")


# ── 全局分支（不经过目标循环）────────────────────────────

func _lv_draw() -> Dictionary:
	var b := _mkb()
	var h0: int = (b.hand as Array).size()
	var d0: int = (b.deck as Array).size()
	var ok := _apply(b, b.player, {"kind": "draw", "value": 2, "name": "抽牌"})
	var h1: int = (b.hand as Array).size()
	var d1: int = (b.deck as Array).size()
	return _chk(ok and h1 == h0 + 2 and d1 == d0 - 2,
		"手牌 %d->%d，牌库 %d->%d" % [h0, h1, d0, d1],
		"期望手牌 +2、牌库 -2，实际 手牌 %d->%d 牌库 %d->%d" % [h0, h1, d0, d1])


func _lv_deny_draw() -> Dictionary:
	var b := _mkb()
	var ok := _apply(b, b.player, {"kind": "deny_draw", "value": 1,
		"scope": "", "name": "断抽"})
	var blocked := int((b.draw_blocked as Dictionary).get("enemy", 0))
	var h0: int = (b.enemy_hand as Array).size()
	b.call("_draw_into", "enemy", 1)
	var h1: int = (b.enemy_hand as Array).size()
	return _chk(ok and blocked == 1 and h1 == h0,
		"对手 draw_blocked=%d，抽牌被挡（手牌 %d->%d）" % [blocked, h0, h1],
		"期望阻断对手 1 次抽牌，实际 draw_blocked=%d 手牌 %d->%d" % [blocked, h0, h1])


func _lv_add_card() -> Dictionary:
	var b := _mkb()
	var h0: int = (b.hand as Array).size()
	var ok := _apply(b, b.player, {"kind": "add_card", "card_id": "footman",
		"name": "加入手牌"})
	var h1: int = (b.hand as Array).size()
	return _chk(ok and h1 == h0 + 1,
		"手牌 %d->%d（拿到 1 张）" % [h0, h1],
		"期望手牌 +1，实际 %d->%d" % [h0, h1])


func _lv_no_counter() -> Dictionary:
	var b := _mkb()
	var ok := _apply(b, b.player, {"kind": "no_counter", "scope": "self",
		"duration": 1, "name": "无反击"})
	var has := false
	for bf in b.player.buffs:
		if str(bf.kind) == "no_counter":
			has = true
	return _chk(ok and has, "挂上 no_counter buff",
		"期望 no_counter buff，实际 buffs=%s" % str(b.player.buffs))


func _lv_forbid_move() -> Dictionary:
	var b := _mkb()
	var foe := _foe(b)
	var ok := _apply(b, b.player, {"kind": "forbid_move", "scope": "enemy_unit",
		"value": 1, "duration": 1, "name": "禁移"}, {"target": foe})
	var has := false
	for bf in foe.buffs:
		if str(bf.kind) == "forbid_move":
			has = true
	return _chk(ok and has, "敌方挂上 forbid_move",
		"期望 forbid_move buff，实际 buffs=%s" % str(foe.buffs))


func _lv_reduce_damage() -> Dictionary:
	var b := _mkb()
	var me := b.player
	var hp0: int = me.hp
	var ok := _apply(b, me, {"kind": "reduce_damage", "scope": "friendly_unit",
		"value": 3, "duration": 1, "name": "减伤"}, {"target": me})
	# 一次受伤 5 点：guard_up 应抵消 3 → 实掉 2
	var dealt: int = me.take_damage(5)
	return _chk(ok and dealt == 2,
		"受伤 5 被减 3，实掉 %d（hp %d->%d）" % [dealt, hp0, me.hp],
		"期望受伤 5 只掉 2，实际掉 %d" % dealt)


func _lv_ramp() -> Dictionary:
	var b := _mkb()
	var e0: int = b.energy
	var ok := _apply(b, b.player, {"kind": "ramp", "value": 3, "name": "回能"})
	return _chk(ok and b.energy == e0 + 3,
		"指挥点 %d->%d" % [e0, b.energy],
		"期望指挥点 +3，实际 %d->%d" % [e0, b.energy])


func _lv_mill() -> Dictionary:
	var b := _mkb()
	var d0: int = (b.enemy_deck as Array).size()
	var ok := _apply(b, b.player, {"kind": "mill", "value": 3, "name": "弃牌"})
	var d1: int = (b.enemy_deck as Array).size()
	return _chk(ok and d1 == d0 - 3,
		"对手牌库 %d->%d" % [d0, d1],
		"期望对手牌库 -3，实际 %d->%d" % [d0, d1])


func _lv_insight() -> Dictionary:
	var b := _mkb()
	var ok := _apply(b, b.player, {"kind": "insight", "value": 1, "name": "洞察"})
	var ins := int((b.insight as Dictionary).get("player", 0))
	var rare := bool((b.akasha_rare as Dictionary).get("player", false))
	return _chk(ok and ins == 1 and rare,
		"insight=%d，akasha_rare=%s" % [ins, str(rare)],
		"期望 insight=1 且 rare=true，实际 %d / %s" % [ins, str(rare)])


func _lv_swap_hand() -> Dictionary:
	var b := _mkb()
	var h0: int = (b.hand as Array).size()
	var ok := _apply(b, b.player, {"kind": "swap_hand", "value": 1, "name": "置换"})
	var h1: int = (b.hand as Array).size()
	return _chk(ok and h1 == h0,
		"手牌 %d->%d（弃 1 抽 1，总数不变）" % [h0, h1],
		"期望手牌数不变（弃1抽1），实际 %d->%d" % [h0, h1])


func _lv_tutor_type() -> Dictionary:
	var b := _mkb()
	# 往牌库塞一张明确的 unit 卡，确保检索得到
	var unit_card = null
	for c in DataLoader.load_cards():
		if str(c.type) == "unit":
			unit_card = c
			break
	(b.deck as Array).push_front(unit_card)
	var h0: int = (b.hand as Array).size()
	var ok := _apply(b, b.player, {"kind": "tutor_type", "card_type": "unit",
		"value": 1, "name": "检索单位"})
	var h1: int = (b.hand as Array).size()
	return _chk(ok and h1 == h0 + 1,
		"检索到 1 张单位卡，手牌 %d->%d" % [h0, h1],
		"期望检索到单位卡、手牌 +1，实际 %d->%d ok=%s" % [h0, h1, str(ok)])


func _lv_akasha() -> Dictionary:
	var b := _mkb()
	var ok := _apply(b, b.player, {"kind": "akasha", "value": 1, "name": "虚空调取"})
	return _chk(ok, "从知识池调取成功（手牌 %d）" % (b.hand as Array).size(),
		"期望从知识池调取成功，实际返回 false")


func _lv_tutor_high() -> Dictionary:
	var b := _mkb()
	var h0: int = (b.hand as Array).size()
	var ok := _apply(b, b.player, {"kind": "tutor_high", "value": 1, "name": "定向抽"})
	var h1: int = (b.hand as Array).size()
	return _chk(ok and h1 == h0,
		"定向抽（弃1抽1）手牌 %d->%d" % [h0, h1],
		"期望手牌数不变，实际 %d->%d ok=%s" % [h0, h1, str(ok)])


func _lv_resurrect() -> Dictionary:
	var b := _mkb()
	# 造一个「刚阵亡的友军」：先放到盘上，打到 0 血，让 _remove_unit 进墓地
	var dead := _u("dead_guy", "player", 3, 1)
	b.board.place(dead, "player_support", 3)
	dead.hp = 0
	b.call("_remove_unit", dead)
	var grave0: int = (b.grave as Array).size()
	var alive0: int = (b.call("units_on_board", "player") as Array).size()
	var ok := _apply(b, b.player, {"kind": "resurrect", "value": 1, "name": "还魂诗"})
	var alive1: int = (b.call("units_on_board", "player") as Array).size()
	return _chk(ok and grave0 == 1 and alive1 == alive0 + 1,
		"墓地 %d 张，友军 %d->%d（1 血归来）" % [grave0, alive0, alive1],
		"期望复活 1 个单位，实际墓地 %d 友军 %d->%d ok=%s" % [
			grave0, alive0, alive1, str(ok)])


func _lv_summon() -> Dictionary:
	var b := _mkb()
	var n0: int = (b.call("units_on_board", "player") as Array).size()
	var ok := _apply(b, b.player, {"kind": "summon", "value": 1, "name": "召唤",
		"unit": {"id": "tok", "name": "召唤物", "hp": 2, "attack": 1}})
	var n1: int = (b.call("units_on_board", "player") as Array).size()
	return _chk(ok and n1 == n0 + 1,
		"友军 %d->%d（召唤出 1 个）" % [n0, n1],
		"期望棋盘 +1 个单位，实际 %d->%d ok=%s" % [n0, n1, str(ok)])


func _lv_equip() -> Dictionary:
	var b := _mkb()
	var ok := _apply(b, b.player, {"kind": "equip", "id": "eq_test",
		"name": "制式装备", "unit_class": "infantry", "equip_attack": 1,
		"equip_defense": 1})
	var n: int = (b.equips["player"] as Array).size()
	return _chk(ok and n == 1, "装备槽 = %d 件" % n,
		"期望装备槽 +1，实际 %d 件 ok=%s" % [n, str(ok)])


func _lv_intel_pick() -> Dictionary:
	var b := _mkb()
	# 保证对手手里有 2 张
	while (b.enemy_hand as Array).size() < 2:
		(b.enemy_hand as Array).append(DataLoader.load_cards()[0])
	var n0: int = (b.enemy_hand as Array).size()
	var ok := _apply(b, b.player, {"kind": "intel_pick", "value": 1, "name": "情报"})
	var n1: int = (b.enemy_hand as Array).size()
	return _chk(ok and n1 == n0 - 1,
		"对手手牌 %d->%d（弃掉最贵的 1 张）" % [n0, n1],
		"期望对手手牌 -1，实际 %d->%d ok=%s" % [n0, n1, str(ok)])


# ── 目标循环内的 kind ──────────────────────────────

func _lv_damage() -> Dictionary:
	var b := _mkb()
	var t := _foe(b)
	var hp0: int = t.hp
	var ok := _apply(b, b.player, {"kind": "damage", "scope": "enemy_unit",
		"value": 4, "name": "打击"}, {"target": t})
	return _chk(ok and t.hp == hp0 - 4, "hp %d->%d" % [hp0, t.hp],
		"期望 hp %d->%d，实际 %d" % [hp0, hp0 - 4, t.hp])


func _lv_heal() -> Dictionary:
	var b := _mkb()
	var me := b.player
	me.hp = 4
	var ok := _apply(b, me, {"kind": "heal", "scope": "self", "value": 3,
		"name": "治疗"})
	return _chk(ok and me.hp == 7, "hp 4->%d" % me.hp,
		"期望 hp 4->7，实际 %d" % me.hp)


func _lv_shield() -> Dictionary:
	var b := _mkb()
	var me := b.player
	var s0: int = me.shield
	var ok := _apply(b, me, {"kind": "shield", "scope": "self", "value": 3,
		"name": "护盾"})
	return _chk(ok and me.shield == s0 + 3, "护盾 %d->%d" % [s0, me.shield],
		"期望护盾 +3，实际 %d->%d" % [s0, me.shield])


func _lv_stat_mod() -> Dictionary:
	var b := _mkb()
	var me := b.player
	var a0: int = me.attack
	var ok := _apply(b, me, {"kind": "stat_mod", "scope": "self", "value": 2,
		"stat": "attack", "name": "增益"})
	return _chk(ok and me.attack == a0 + 2, "攻击力 %d->%d" % [a0, me.attack],
		"期望攻击力 +2，实际 %d->%d" % [a0, me.attack])


func _lv_suppress() -> Dictionary:
	var b := _mkb()
	var t := _foe(b)
	var ok := _apply(b, b.player, {"kind": "suppress", "scope": "enemy_unit",
		"value": 1, "name": "压制"}, {"target": t})
	var has := false
	for bf in t.buffs:
		if str(bf.kind) == "suppressed":
			has = true
	return _chk(ok and has, "敌方挂上 suppressed",
		"期望 suppressed buff，实际 buffs=%s" % str(t.buffs))


func _lv_bounce() -> Dictionary:
	var b := _mkb()
	var t := _foe(b)
	# 先在支援线放一个占位，让「前线→支援线」有位置可退
	var t2 := _u("t2", "enemy", 5, 1)
	b.board.place(t2, "enemy_support", 3)
	var pos0: Array = b.board.position_of(t)
	var ok := _apply(b, b.player, {"kind": "bounce", "scope": "enemy_unit",
		"value": 1, "name": "逼退"}, {"target": t})
	var pos1: Array = b.board.position_of(t)
	var moved: bool = (not pos0.is_empty()) and str(pos0[0]) == "front" \
		and (pos1.is_empty() or str(pos1[0]) == "enemy_support")
	return _chk(ok and moved, "前线单位退回 %s" % str(pos1),
		"期望前线单位退回支援线，实际 %s->%s" % [str(pos0), str(pos1)])


func _lv_splash() -> Dictionary:
	var b := _mkb()
	var t := _foe(b)
	var sibling := _u("sib", "enemy", 6, 1)
	b.board.place(sibling, "front", 3)
	var hp0: int = sibling.hp
	var ok := _apply(b, b.player, {"kind": "splash", "scope": "enemy_unit",
		"value": 2, "name": "穿透"}, {"target": t})
	return _chk(ok and sibling.hp == hp0 - 2,
		"同阵线其它单位 hp %d->%d" % [hp0, sibling.hp],
		"期望同阵线其它单位掉 2，实际 %d->%d" % [hp0, sibling.hp])


func _lv_bulwark() -> Dictionary:
	var b := _mkb()
	var me := b.player
	var b0: int = me.bulwark
	var ok := _apply(b, me, {"kind": "bulwark", "scope": "self", "value": 1,
		"name": "重嶂"})
	return _chk(ok and me.bulwark == b0 + 1, "重嶂 %d->%d" % [b0, me.bulwark],
		"期望重嶂 +1，实际 %d->%d" % [b0, me.bulwark])


func _lv_seal() -> Dictionary:
	var b := _mkb()
	var t := _foe(b)
	var ok := _apply(b, b.player, {"kind": "seal", "scope": "enemy_unit",
		"value": 2, "name": "封印"}, {"target": t})
	var has := false
	for bf in t.buffs:
		if str(bf.kind) == "sealed":
			has = true
	return _chk(ok and has, "敌方挂上 sealed",
		"期望 sealed buff，实际 buffs=%s" % str(t.buffs))


func _lv_advocate() -> Dictionary:
	var b := _mkb()
	var me := b.player
	var ok := _apply(b, me, {"kind": "advocate", "scope": "self", "value": 2,
		"name": "辩护"})
	var good := ok and me.advocate == 2
	if good:
		# 辩护 2 应能完全挡掉 2 次伤害
		var hp0: int = me.hp
		me.take_damage(5)
		me.take_damage(5)
		var hp1: int = me.hp
		good = (hp1 == hp0 and me.advocate == 0)
		return _chk(good, "辩护 2 挡掉 2 次伤害（hp %d 不变）" % hp0,
			"辩护没挡住伤害：hp %d->%d advocate=%d" % [hp0, hp1, me.advocate])
	return _bad("期望 advocate=2，实际 %d" % me.advocate)


func _lv_nightsoul() -> Dictionary:
	var b := _mkb()
	var me := b.player
	var a0: int = me.attack
	var ok := _apply(b, me, {"kind": "nightsoul", "scope": "self", "value": 1,
		"name": "夜魂"})
	return _chk(ok and me.nightsoul == 1, "夜魂 0->%d（攻击力 %d）" % [
		me.nightsoul, me.attack], "期望夜魂 1，实际 %d" % me.nightsoul)


func _lv_drain() -> Dictionary:
	var b := _mkb()
	var me := b.player
	me.hp = 5
	var t := _foe(b)
	var ok := _apply(b, me, {"kind": "drain", "scope": "enemy_unit", "value": 3,
		"element": "fire", "name": "汲取"}, {"target": t})
	return _chk(ok and me.hp > 5 and t.hp < 10,
		"造成伤害并按实伤回血（hp 5->%d，敌 hp 10->%d）" % [me.hp, t.hp],
		"期望自身回血 + 敌人掉血，实际 hp=%d 敌 hp=%d ok=%s" % [
			me.hp, t.hp, str(ok)])


func _lv_taunt() -> Dictionary:
	var b := _mkb()
	var guard := _u("guard", "enemy", 8, 1)
	b.board.place(guard, "front", 1)
	var other := _u("other", "enemy", 8, 1)
	b.board.place(other, "front", 4)
	var ok := _apply(b, b.player, {"kind": "taunt", "scope": "enemy_unit",
		"value": 2, "name": "守域"}, {"target": guard})
	var atk := _u("atk", "player", 8, 3)
	b.board.place(atk, "player_support", 3)
	var blocked: bool = not bool(b.call("attack_unit", atk, other))
	var direct := bool(b.call("attack_unit", atk, guard)) if guard.hp > 0 else false
	return _chk(ok and blocked,
		"守域挡住对其它敌人的攻击（guard.taunt=%d）" % guard.taunt,
		"期望守域拦下攻击其它单位，实际攻击成功（taunt=%d）" % guard.taunt)


func _lv_element_shift() -> Dictionary:
	var b := _mkb()
	var me := b.player
	var ok := _apply(b, me, {"kind": "element_shift", "scope": "self",
		"value": 0, "element": "ice", "name": "染色"})
	return _chk(ok and me.element == "ice", "攻击元素 -> ice",
		"期望 element=ice，实际 %s" % me.element)


func _lv_aura_drain() -> Dictionary:
	var b := _mkb()
	var me := b.player
	var t := _foe(b)
	t.auras.append({"element": "water", "amount": 1.0, "duration": 2})
	var s0: int = me.shield
	var ok := _apply(b, me, {"kind": "aura_drain", "scope": "enemy_unit",
		"value": 2, "name": "元素汲取"}, {"target": t})
	var cleared: bool = (t.auras as Array).is_empty()
	return _chk(ok and cleared and me.shield > s0,
		"抽走附着（%d 槽）+ 自身护盾 %d->%d" % [
			1 - (t.auras as Array).size(), s0, me.shield],
		"期望清空附着并加护盾，实际 附着 %d 槽 护盾 %d->%d" % [
			(t.auras as Array).size(), s0, me.shield])


func _lv_chain() -> Dictionary:
	var b := _mkb()
	var t := _foe(b)
	# 目标挂火，再放一个挂火的同伴
	t.auras.append({"element": "fire", "amount": 1.0, "duration": 2})
	var sib := _u("sib2", "enemy", 8, 1)
	sib.auras.append({"element": "fire", "amount": 1.0, "duration": 2})
	b.board.place(sib, "front", 3)
	var hp0: int = sib.hp
	var ok := _apply(b, b.player, {"kind": "chain", "scope": "enemy_unit",
		"value": 3, "element": "fire", "name": "连锁"}, {"target": t})
	return _chk(ok and sib.hp == hp0 - 2,
		"同元素附着同伴 hp %d->%d（连锁 %d-1）" % [hp0, sib.hp, 3],
		"期望同火附着同伴掉 2，实际 %d->%d" % [hp0, sib.hp])


func _lv_mirror() -> Dictionary:
	var b := _mkb()
	# 先伪造一张「对手上一张打出的指令卡」
	var proto = DataLoader.load_cards()[0]
	b._last_order_card = {"id": proto.id, "name": proto.display_name,
		"type": "order", "cost": proto.cost, "element": proto.element,
		"kind": proto.kind, "power": proto.power, "count": 1}
	var h0: int = (b.hand as Array).size()
	var ok := _apply(b, b.player, {"kind": "mirror", "scope": "self",
		"value": 0, "name": "镜像"})
	var h1: int = (b.hand as Array).size()
	return _chk(ok and h1 == h0 + 1, "复制到 1 张（手牌 %d->%d）" % [h0, h1],
		"期望手牌 +1（复制指令卡），实际 %d->%d ok=%s" % [h0, h1, str(ok)])


func _lv_steal_buff() -> Dictionary:
	var b := _mkb()
	var t := _foe(b)
	t.add_buff(Buff.make("guard_up", 2, 3))
	var n0: int = (t.buffs as Array).size()
	var ok := _apply(b, b.player, {"kind": "steal_buff", "scope": "enemy_unit",
		"value": 1, "name": "夺取"}, {"target": t})
	var n1: int = (t.buffs as Array).size()
	var mine: int = (b.player.buffs as Array).size()
	return _chk(ok and n1 == n0 - 1 and mine == 1,
		"敌方增益 %d->%d，我方增益 %d" % [n0, n1, mine],
		"期望敌方 -1 增益、我方 +1，实际 %d->%d / 我方 %d" % [n0, n1, mine])


func _lv_purge() -> Dictionary:
	var b := _mkb()
	var t := _foe(b)
	t.add_buff(Buff.make("guard_up", 2, 2))
	t.auras.append({"element": "fire", "amount": 1.0, "duration": 2})
	var ok := _apply(b, b.player, {"kind": "purge", "scope": "enemy_unit",
		"value": 1, "name": "净化"}, {"target": t})
	return _chk(ok and (t.buffs as Array).is_empty() and (t.auras as Array).is_empty(),
		"清空增益与附着", "期望增益与附着都清空，实际 buffs=%d auras=%d" % [
			(t.buffs as Array).size(), (t.auras as Array).size()])


func _lv_siphon() -> Dictionary:
	var b := _mkb()
	var t := _foe(b)
	b.enemy_energy = 5
	var e0: int = b.energy
	var ok := _apply(b, b.player, {"kind": "siphon", "scope": "enemy_unit",
		"value": 2, "name": "抽能"}, {"target": t})
	return _chk(ok and b.enemy_energy == 3 and b.energy == e0 + 2,
		"敌方指挥点 5->%d，我方 %d->%d" % [b.enemy_energy, e0, b.energy],
		"期望敌方 -2 我方 +2，实际 敌 5->%d 我方 %d->%d" % [
			b.enemy_energy, e0, b.energy])


func _lv_reflect() -> Dictionary:
	var b := _mkb()
	var me := b.player
	var ok := _apply(b, me, {"kind": "reflect", "scope": "self", "value": 1,
		"name": "镜反"})
	return _chk(ok and me.reflect == 1 and not me.reflect_used,
		"镜反就绪（reflect=1）", "期望 reflect=1，实际 %d" % me.reflect)


func _lv_push_back() -> Dictionary:
	var b := _mkb()
	var t := _foe(b)
	var hp0: int = t.hp
	var ok := _apply(b, b.player, {"kind": "push_back", "scope": "enemy_unit",
		"value": 2, "name": "击退"}, {"target": t})
	var pos: Array = b.board.position_of(t)
	var pushed: bool = pos.is_empty() or str(pos[0]) == "enemy_support"
	return _chk(ok and t.hp == hp0 - 2 and pushed,
		"伤害 2 + 逼回支援线（pos=%s）" % str(pos),
		"期望掉 2 血且被逼回，实际 hp %d->%d pos=%s" % [hp0, t.hp, str(pos)])


func _lv_blood_pact() -> Dictionary:
	var b := _mkb()
	var me := b.player
	me.hp = 8
	var ally := _u("ally", "player", 8, 2)
	b.board.place(ally, "player_support", 3)
	var a0: int = ally.attack
	var ok := _apply(b, me, {"kind": "blood_pact", "scope": "friendly_unit",
		"value": 2, "name": "血契"}, {"target": ally})
	return _chk(ok and me.hp == 6 and ally.attack == a0 + 4,
		"自身 hp 8->%d，友军攻击 %d->%d" % [me.hp, a0, ally.attack],
		"期望自身 -2 血、友军 +4 攻，实际 hp=%d atk %d->%d" % [
			me.hp, a0, ally.attack])


func _lv_mark() -> Dictionary:
	var b := _mkb()
	var t := _foe(b)
	var ok := _apply(b, b.player, {"kind": "mark", "scope": "enemy_unit",
		"value": 2, "name": "立案"}, {"target": t})
	return _chk(ok and t.marked == 2, "立案 marked=%d" % t.marked,
		"期望 marked=2，实际 %d" % t.marked)


func _lv_verdict() -> Dictionary:
	var b := _mkb()
	var t := _foe(b)
	# 定罪要求先立案，否则会 continue
	t.marked = 2
	var hp0: int = t.hp
	t.shield = 5          # 定罪无视护盾，护盾应该不减
	var ok := _apply(b, b.player, {"kind": "verdict", "scope": "enemy_unit",
		"value": 4, "name": "定罪"}, {"target": t})
	return _chk(ok and t.hp == hp0 - 4 and t.shield == 5,
		"定罪掉 4 血且无视护盾（hp %d->%d shield=%d）" % [hp0, t.hp, t.shield],
		"期望无视护盾掉 4 血，实际 hp %d->%d shield=%d" % [hp0, t.hp, t.shield])


func _lv_sacrifice() -> Dictionary:
	var b := _mkb()
	var victim := _u("victim", "player", 5, 2)
	b.board.place(victim, "player_support", 3)
	var n0: int = (b.call("units_on_board", "player") as Array).size()
	var h0: int = (b.hand as Array).size()
	var ok := _apply(b, b.player, {"kind": "sacrifice", "scope": "friendly_unit",
		"value": 1, "name": "献祭"}, {"target": victim})
	var n1: int = (b.call("units_on_board", "player") as Array).size()
	var h1: int = (b.hand as Array).size()
	return _chk(ok and n1 == n0 - 1 and h1 == h0 + 2,
		"友军 %d->%d，手牌 %d->%d（献祭抽 2）" % [n0, n1, h0, h1],
		"期望友军 -1 且手牌 +2，实际 %d->%d / %d->%d" % [n0, n1, h0, h1])


func _lv_recall() -> Dictionary:
	var b := _mkb()
	var u := _u("footman", "player", 6, 2)
	b.board.place(u, "player_support", 3)
	var n0: int = (b.call("units_on_board", "player") as Array).size()
	var h0: int = (b.hand as Array).size()
	var ok := _apply(b, b.player, {"kind": "recall", "scope": "friendly_unit",
		"value": 1, "name": "回手"}, {"target": u})
	var n1: int = (b.call("units_on_board", "player") as Array).size()
	var h1: int = (b.hand as Array).size()
	return _chk(ok and n1 == n0 - 1 and h1 == h0 + 1,
		"离场 %d->%d，手牌 %d->%d" % [n0, n1, h0, h1],
		"期望单位离场且回手牌，实际 %d->%d / %d->%d ok=%s" % [
			n0, n1, h0, h1, str(ok)])


func _lv_smoke() -> Dictionary:
	var b := _mkb()
	var me := b.player
	var ok := _apply(b, me, {"kind": "smoke", "scope": "self", "value": 1,
		"name": "烟幕"})
	return _chk(ok and me.smoke, "进入烟幕", "期望 smoke=true，实际 %s" % str(me.smoke))


func _lv_reset_action() -> Dictionary:
	var b := _mkb()
	var me := b.player
	me.block_actions()
	var blocked_before: bool = not bool(me.can_act()) if me.has_method("can_act") else me.has_moved
	var ok := _apply(b, me, {"kind": "reset_action", "scope": "self",
		"value": 1, "name": "蓄势"})
	var can_after: bool = bool(me.can_act()) if me.has_method("can_act") else not me.has_moved
	return _chk(ok and can_after, "重新蓄势（可行动）",
		"期望恢复行动，实际 can_act=%s" % str(can_after))


func _lv_execute() -> Dictionary:
	var b := _mkb()
	var weak := _u("weak", "enemy", 5, 1)
	b.board.place(weak, "front", 1)
	var ok := _apply(b, b.player, {"kind": "execute", "scope": "enemy_unit",
		"value": 3, "name": "处决"}, {"target": weak})
	var gone: bool = weak.hp <= 0
	return _chk(ok and gone, "攻击力 1 ≤ 3，被处决（hp=%d）" % weak.hp,
		"期望低攻单位被消灭，实际 hp=%d" % weak.hp)
