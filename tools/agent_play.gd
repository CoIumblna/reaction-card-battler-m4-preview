extends SceneTree
## 第三十五轮：**lead 本人在对话里逐步决策**的一局（不是程序自动挑）。
##
## 与 tools/self_play.gd 的区别：self_play 的 `_choose(acts)` 是写死的优先级；
## 这里**不写任何选择策略** —— 脚本只做三件事：
##   1. 按 logs/agent_play_config.json 里的 picks（合法动作表里的编号）从开局重放到当前步；
##   2. 把当前局面 + 「带编号的合法动作表」打印出来给我（对话里的 lead）看；
##   3. 我把编号写回 picks 再跑一遍。
## 决策 = lead 本人读状态后选的编号。
##
## 运行：godot --headless --path . --script res://tools/agent_play.gd
## 配置 logs/agent_play_config.json：{"matchup": 1, "picks": [12, 4, ...]}
## 对局记录 logs/agent_play_transcript.txt（每次运行重写）

const CONFIG := "res://logs/agent_play_config.json"
const TRANSCRIPT := "res://logs/agent_play_transcript.txt"
const MATCHUPS := [
	{"a": "res://data/decks/deck_01.json", "b": "res://data/decks/deck_02.json", "seed": 1001},
	{"a": "res://data/decks/deck_03.json", "b": "res://data/decks/deck_04.json", "seed": 1002},
	{"a": "res://data/decks/deck_05.json", "b": "res://data/decks/deck_06.json", "seed": 1003},
	{"a": "res://data/decks/deck_07.json", "b": "res://data/decks/deck_08.json", "seed": 1004},
	{"a": "res://data/decks/deck_11.json", "b": "res://data/decks/deck_12.json", "seed": 1005},
]
const MAX_TURNS := 60

var _b = null
var _blue: PlayerAgent = null
var _red: PlayerAgent = null
var _out: Array[String] = []


func _initialize() -> void:
	var cfg: Dictionary = {}
	var f := FileAccess.open(CONFIG, FileAccess.READ)
	if f != null:
		var parsed = JSON.parse_string(f.get_as_text())
		f.close()
		if typeof(parsed) == TYPE_DICTIONARY:
			cfg = parsed
	var mi := clampi(int(cfg.get("matchup", 1)), 1, MATCHUPS.size())
	var picks: Array = cfg.get("picks", []) if typeof(cfg.get("picks", [])) == TYPE_ARRAY else []

	var table := ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")
	var m: Dictionary = MATCHUPS[mi - 1]
	var p1: String = str(m["a"])
	var p2: String = str(m["b"])
	var b := Battle.new()
	_b = b
	var p := Unit.from_dict({"id": "player", "name": "蓝方", "hp": 60, "attack": 0, "owner": "player"})
	var e := Unit.from_dict({"id": "enemy", "name": "红方", "hp": 60, "attack": 0, "owner": "enemy"})
	var foes: Array[Unit] = [e]
	b.setup(p, foes, DataLoader.load_deck(p1), table, int(m["seed"]),
		DataLoader.load_deck_hq(p1), DataLoader.load_deck_hq(p2), DataLoader.load_deck(p2))
	b.set_nation("player", DataLoader.load_deck_nation(p1))
	b.set_nation("enemy", DataLoader.load_deck_nation(p2))
	b.ai_sides = {"player": false, "enemy": false}
	b.start_battle()
	_blue = PlayerAgent.new(b, "player")
	_red = PlayerAgent.new(b, "enemy")
	_blue.begin_pvp()

	_say("===== lead 本人决策的一局：蓝 %s vs 红 %s · seed %d · 先手 %s =====" % [
		p1.get_file(), p2.get_file(), int(m["seed"]),
		"蓝方" if str(b.snapshot().get("first_move", "")) == "player" else "红方"])

	var step := 0
	var broken := false
	for k in range(picks.size()):
		if b.is_over():
			break
		if int(b.get("turn")) > MAX_TURNS or step >= 4000:
			_say("!! 超过回合/步数上限")
			broken = true
			break
		var mover: PlayerAgent = _mover()
		if mover == null:
			_say("!! 没有可行动的代理（turn_owner=%s）" % str(b.snapshot().get("turn_owner", "")))
			broken = true
			break
		var acts: Array = mover.legal_actions()
		var idx := int(picks[k])
		if idx < 0 or idx >= acts.size():
			_say("!! picks[%d] = %d 超出合法动作范围 0..%d" % [k, idx, acts.size() - 1])
			broken = true
			break
		var pick: Dictionary = acts[idx]
		var res: Dictionary = mover.do_action(pick)
		if not bool(res.get("ok", false)):
			_say("!! picks[%d] = %d 被拒：%s（%s）" % [k, idx, _act_text(pick), str(res.get("reason", ""))])
			broken = true
			break
		step += 1
		_say("[%d] %s：%s" % [k, ("蓝方" if mover.side() == "player" else "红方"), _act_text(pick)])

	_say("")
	if broken:
		_say("!! 重放中断 —— 请检查上面的 picks")
	elif b.is_over():
		var outcome: String = str(b.snapshot().get("outcome", "RUNNING"))
		_say(">>> 对局结束：%s · 回合 %d · 已用 picks %d" % [
			"蓝方胜（玩家视角 WIN）" if outcome == "WIN" else ("红方胜（LOSE）" if outcome == "LOSE" else outcome),
			int(b.get("turn")), step])
	else:
		var mover2: PlayerAgent = _mover()
		if mover2 != null:
			_say("== 现在第 %d 步（picks 已用 %d 个）· 轮到 %s ==" % [
				step, picks.size(), ("蓝方" if mover2.side() == "player" else "红方")])
			_dump_state(mover2)
			_say("")
			_act_table(mover2)
		else:
			_say("!! 无人可行动")

	var tf := FileAccess.open(TRANSCRIPT, FileAccess.WRITE)
	if tf != null:
		tf.store_string("\n".join(_out))
		tf.close()
	quit(0)


func _mover() -> PlayerAgent:
	if _blue != null and _blue.is_my_turn():
		return _blue
	if _red != null and _red.is_my_turn():
		return _red
	return null


func _say(s: String) -> void:
	_out.append(s)
	print(s)


func _dump_state(mover: PlayerAgent) -> void:
	var v: Dictionary = mover.view()
	var side_s := "蓝方" if mover.side() == "player" else "红方"
	_say("【局面】回合 %d · 当前行动 %s · 能量 %d/%d · 牌库剩 %d · 弃牌 %d · 反制席 %d" % [
		int(v.get("turn", 0)), side_s, int(v.get("energy", 0)), int(v.get("max_energy", 0)),
		int(v.get("deck_left", 0)), (v.get("discard", []) as Array).size(), int(v.get("counter_count", 0))])
	_say("  我方 HQ %d/%d · 敌方 HQ %d/%d" % [
		int(v.get("hq_hp", 0)), int(v.get("hq_max", 0)),
		int(v.get("opponent_hq_hp", 0)), int(v.get("opponent_hq_max", 0))])
	var nat: Dictionary = v.get("nation", {}) as Dictionary
	if not nat.is_empty():
		_say("  国情[%s] 点数 %d/%d（%s） · 已领档 %s" % [
			str(nat.get("name", nat.get("id", ""))), int(nat.get("charge", 0)), int(nat.get("max", 0)),
			str(nat.get("charge_name", "")), str(nat.get("claimed", []))])
		for po in (nat.get("payoffs", []) as Array):
			if typeof(po) == TYPE_DICTIONARY:
				_say("    兑现档 %d 点：%s（affordable=%s, times=%s）" % [
					int(po.get("threshold", 0)), str(po.get("desc", po.get("name", ""))),
					str(po.get("affordable", "")), str(po.get("times", ""))])
		for k2 in ["style_a", "style_b"]:
			var sk: Dictionary = nat.get(k2, {}) as Dictionary
			if not sk.is_empty():
				_say("    %s：「%s」%s · cost %d · ready=%s%s" % [
					k2, str(sk.get("name", "")), str(sk.get("desc", "")), int(sk.get("cost", 0)),
					str(sk.get("ready", "")), ("（" + str(sk.get("reason", "")) + "）") if str(sk.get("reason", "")) != "" else ""])
	if not (v.get("fields", []) as Array).is_empty():
		_say("  我方场地：" + str(v.get("fields", [])))

	_say("  手牌 %d 张：" % int(v.get("hand_size", 0)))
	for c in (v.get("hand", []) as Array):
		if c is Card:
			_say("    ・%s (%s, cost %d) %s" % [str(c.display_name), str(c.type), int(c.cost), str(c.desc)])

	var lines: Dictionary = v.get("lines", {}) as Dictionary
	for line in ["enemy_support", "front", "player_support"]:
		var arr: Array = lines.get(line, []) as Array
		var parts: Array[String] = []
		for u in arr:
			if u == null:
				continue
			if u is Unit:
				parts.append(_unit_text(u))
		_say("  阵线 %s：%s" % [line, " ｜ ".join(parts) if not parts.is_empty() else "（空）"])

	_say("  —— 单位技能（我方）——")
	for u in (v.get("my_units", []) as Array):
		if u is Unit:
			_ability_list(u)
	_say("  —— 单位技能（敌方）——")
	for u in (v.get("enemy_units", []) as Array):
		if u is Unit:
			_ability_list(u)


func _unit_text(u: Unit) -> String:
	var s := "%s %d/%d 攻%d" % [u.display_name, u.hp, u.max_hp, int(_b.stat_of(u, "attack"))]
	if u.shield > 0:
		s += " 盾%d" % u.shield
	if u.bulwark > 0:
		s += " 重嶂%d" % u.bulwark
	if u.reflect > 0:
		s += " 反伤%d" % u.reflect
	if u.taunt > 0:
		s += " 守域%d" % u.taunt
	if str(u.unit_class) != "":
		s += " [%s]" % str(u.unit_class)
	if str(u.element) != "" and str(u.element) != "none":
		s += " 元:%s" % str(u.element)
	if u.keywords.size() > 0:
		s += " 词:%s" % ",".join(u.keywords)
	if u.auras.size() > 0:
		var al: Array[String] = []
		for a in u.auras:
			if typeof(a) == TYPE_DICTIONARY:
				al.append("%s %.1f(%d回)" % [str(a.get("element", "")), float(a.get("amount", 0.0)), int(a.get("duration", 0))])
		s += " 附[%s]" % "、".join(al)
	if u.buffs.size() > 0:
		var bl: Array[String] = []
		for bf in u.buffs:
			bl.append("%s×%d(%d回)" % [str(bf.kind), int(bf.stacks), int(bf.duration)])
		s += " buff[%s]" % "、".join(bl)
	if u.has_attacked:
		s += " 已攻"
	if u.has_moved:
		s += " 已动"
	if u.is_hq:
		s += " <HQ>"
	return s


func _ability_list(u: Unit) -> void:
	var names: Array[String] = []
	for eid in u.abilities:
		var e: Dictionary = _b.effect_engine.get_effect(str(eid))
		names.append("%s（%s）" % [str(e.get("name", eid)), str(e.get("desc", ""))])
	if not names.is_empty():
		_say("    ・%s：%s" % [u.display_name, " ／ ".join(names)])


func _act_table(mover: PlayerAgent) -> void:
	var acts: Array = mover.legal_actions()
	_say("【合法动作表】共 %d 条 —— 把要选的编号写进 logs/agent_play_config.json 的 picks：" % acts.size())
	for i in range(acts.size()):
		_say("  [%d] %s" % [i, _act_text(acts[i])])


func _act_text(a: Dictionary) -> String:
	var act := str(a.get("action", ""))
	match act:
		"payoff":
			return "国情兑现 %d 点" % int(a.get("threshold", 0))
		"play_card":
			var c = a.get("card")
			var s := "出牌「%s」(%s/%s)" % [str(c.display_name) if c != null else "?",
				str(c.type) if c != null else "?", str(c.cost) if c != null else "?"]
			var t = a.get("target")
			if t is Unit:
				s += " → 「%s」" % str(t.display_name)
			return s
		"play_counter":
			var c2 = a.get("card")
			return "挂反制「%s」" % (str(c2.display_name) if c2 != null else "?")
		"attack":
			var u = a.get("attacker")
			var t2 = a.get("target")
			return "「%s」%d攻 → 「%s」(%d/%d)" % [
				str(u.display_name) if u != null else "?", int(u.attack) if u != null else 0,
				str(t2.display_name) if t2 != null else "?",
				int(t2.hp) if t2 != null else 0, int(t2.max_hp) if t2 != null else 0]
		"move":
			var u2 = a.get("unit")
			return "「%s」前压到前线 %d" % [str(u2.display_name) if u2 != null else "?", int(a.get("to_index", -1))]
		"skill":
			var u3 = a.get("unit")
			var eid := str(a.get("skill_id", ""))
			var st = a.get("target")
			return "「%s」用技能 %s%s" % [str(u3.display_name) if u3 != null else "?", eid, (" → 「%s」" % str(st.display_name)) if st is Unit else ""]
		"hq_skill":
			var ht = a.get("target")
			return "总部技能 %s%s" % [str(a.get("skill_id", "")), (" → 「%s」" % str(ht.display_name)) if ht is Unit else ""]
		"recall":
			var u4 = a.get("unit")
			return "「%s」回手" % (str(u4.display_name) if u4 != null else "?")
		"resolve_choice":
			return "抉择：%s（index %d）" % [str(a.get("label", "")), int(a.get("index", 0))]
		"end":
			return "结束回合"
		_:
			return str(a)
