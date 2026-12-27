extends SceneTree
## 第三十四轮：lead 自己和自己下几把（**不走 AI**）。
##
## 两侧都由 `PlayerAgent`（PvP 统一动作接口）驱动，`ai_sides = {player:false, enemy:false}`；
## 每一步的「选哪条合法动作」是本文件里的手写优先级（_choose），**不调用 ai_brain / ai_rules**。
## 只读 view() / legal_actions()，只经 do_action() 改局面（和真人对局同一条入口）。
##
## 运行：godot --headless --path . --script res://tools/self_play.gd
## 输出：logs/self_play_round34.txt（逐回合逐动作对局记录）

const MATCHUPS := [
	{"a": "res://data/decks/deck_01.json", "b": "res://data/decks/deck_02.json", "seed": 1001},
	{"a": "res://data/decks/deck_03.json", "b": "res://data/decks/deck_04.json", "seed": 1002},
	{"a": "res://data/decks/deck_05.json", "b": "res://data/decks/deck_06.json", "seed": 1003},
	{"a": "res://data/decks/deck_07.json", "b": "res://data/decks/deck_08.json", "seed": 1004},
	{"a": "res://data/decks/deck_11.json", "b": "res://data/decks/deck_12.json", "seed": 1005},
]
const MAX_TURNS := 60
const MAX_STEPS := 4000
const LOG_PATH := "res://logs/self_play_round34.txt"

var _log: Array[String] = []
var _battle = null


func _initialize() -> void:
	var table := ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")
	var only := 0
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("only="):
			only = int(str(a).substr(5))
	for i in range(MATCHUPS.size()):
		if only > 0 and i + 1 != only:
			continue
		_play_one(table, MATCHUPS[i], i + 1)
	var f := FileAccess.open(LOG_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string("\n".join(_log))
		f.close()
	print("SELF PLAY DONE -> %s" % LOG_PATH)
	quit(0)


func _say(s: String) -> void:
	_log.append(s)
	print(s)


func _play_one(table: ReactionTable, m: Dictionary, idx: int) -> void:
	var p1: String = str(m["a"])
	var p2: String = str(m["b"])
	var seed_value: int = int(m["seed"])
	var b := Battle.new()
	_battle = b
	var p := Unit.from_dict({"id": "player", "name": "蓝方", "hp": 60, "attack": 0, "owner": "player"})
	var e := Unit.from_dict({"id": "enemy", "name": "红方", "hp": 60, "attack": 0, "owner": "enemy"})
	var foes: Array[Unit] = [e]
	var d1: Array = DataLoader.load_deck(p1)
	var d2: Array = DataLoader.load_deck(p2)
	var h1: Dictionary = DataLoader.load_deck_hq(p1)
	var h2: Dictionary = DataLoader.load_deck_hq(p2)
	b.setup(p, foes, d1, table, seed_value, h1, h2, d2)
	b.set_nation("player", DataLoader.load_deck_nation(p1))
	b.set_nation("enemy", DataLoader.load_deck_nation(p2))
	b.ai_sides = {"player": false, "enemy": false}
	b.start_battle()
	var blue := PlayerAgent.new(b, "player")
	var red := PlayerAgent.new(b, "enemy")
	var st: Dictionary = blue.begin_pvp()
	_say("")
	_say("================================================================")
	_say("第 %d 局：蓝方 %s  vs  红方 %s  —  seed %d" % [
		idx, p1.get_file(), p2.get_file(), seed_value])
	_say("（先手：%s）" % ("蓝方" if str(b.snapshot().get("first_move", "")) == "player" else "红方"))

	var steps := 0
	var bad := 0
	var last_key := ""
	var actions := 0
	while not b.is_over() and int(b.get("turn")) <= MAX_TURNS and steps < MAX_STEPS:
		steps += 1
		var mover: PlayerAgent = null
		var side := ""
		if blue.is_my_turn():
			mover = blue
			side = "player"
		elif red.is_my_turn():
			mover = red
			side = "enemy"
		if mover == null:
			_say("!! 第 %d 步：没人能动（turn_owner=%s turn=%d）" % [
				steps, str(b.snapshot().get("turn_owner", "")), int(b.get("turn"))])
			bad += 1
			break
		var v: Dictionary = mover.view()
		var key := "%d|%s" % [int(v.get("turn", 0)), side]
		if key != last_key:
			last_key = key
			var hn: Array = []
			for c in (v.get("hand", []) as Array):
				hn.append(str((c as Card).display_name))
			_say("")
			_say("-- 回合 %d · %s回合 · 能量 %d/%d · 手牌 %d[%s] · HQ %d/%d vs %d/%d" % [
				int(v.get("turn", 0)), ("蓝方" if side == "player" else "红方"),
				int(v.get("energy", 0)), int(v.get("max_energy", 0)),
				int(v.get("hand_size", 0)), "、".join(hn),
				int(v.get("hq_hp", 0)), int(v.get("hq_max", 0)),
				int(v.get("opponent_hq_hp", 0)), int(v.get("opponent_hq_max", 0))])
		var acts: Array = mover.legal_actions()
		var pick: Dictionary = _choose(acts)
		if pick.is_empty():
			_say("!! 第 %d 步：没有任何合法动作（也没 end）" % steps)
			bad += 1
			break
		var res: Dictionary = mover.do_action(pick)
		actions += 1
		if not bool(res.get("ok", false)):
			_say("!! 第 %d 步 do_action 被拒：%s  (%s)" % [steps, _act_text(pick), str(res.get("reason", ""))])
			_say("      diag: choice_pending=%s choice_owner=%s active_used=%s energy(p/e)=%s/%s turn_owner=%s over=%s" % [str(b.choice_pending()), str(b.choice_owner()), str(b.active_used), str(b.get("energy")), str(b.get("enemy_energy")), str(b.snapshot().get("turn_owner")), str(b.is_over())])
			bad += 1
			break
		_say("   [%s] %s" % [("蓝" if side == "player" else "红"), _act_text(pick)])

	var outcome: String = str(b.snapshot().get("outcome", "RUNNING"))
	var winner := "蓝方" if outcome == "WIN" else ("红方" if outcome == "LOSE" else "无（%s）" % outcome)
	_say("")
	_say(">>> 结束：胜者 %s · 回合 %d · 动作 %d · 步 %d · 被拒/卡死 %d" % [
		winner, int(b.get("turn")), actions, steps, bad])
	if bad > 0:
		_say(">>> ⚠ 本次对局出现 %d 次异常" % bad)


func _choose(acts: Array) -> Dictionary:
	# 0) 有待抉择（抉择牌打出去了）：先选一个选项，别的动作 core 都会拒
	for a in acts:
		if str(a.get("action", "")) == "resolve_choice":
			return a
	# 1) 国情兑现：攒够就花
	for a in acts:
		if str(a.get("action", "")) == "payoff":
			return a
	# 2) 出牌：先单位（贵先出），再场地，再指向性指令，再无目标指令
	var units: Array = []
	var fields: Array = []
	var ordered: Array = []
	var targeted: Array = []
	for a in acts:
		if str(a.get("action", "")) != "play_card":
			continue
		var c = a.get("card")
		if c == null:
			continue
		var t := str(c.type)
		if t == "unit":
			units.append(a)
		elif t == "field":
			fields.append(a)
		elif t == "order":
			ordered.append(a)
			if a.get("target") is Unit:
				targeted.append(a)
	if not units.is_empty():
		units.sort_custom(func(x, y): return int(x["card"].cost) > int(y["card"].cost))
		return units[0]
	if not fields.is_empty():
		return fields[0]
	if not targeted.is_empty():
		var best: Dictionary = targeted[0]
		var best_sc := -1e9
		for a in targeted:
			var t2 = a["target"]
			var sc := float(int(t2.attack)) * 10.0 - float(int(t2.hp)) * 0.2
			if bool(t2.is_hq):
				sc += 5.0
			if sc > best_sc:
				best_sc = sc
				best = a
		return best
	if not ordered.is_empty():
		return ordered[0]
	# 3) 技能（单位主动技能 / 总部技能）
	for a in acts:
		if str(a.get("action", "")) == "skill":
			return a
	for a in acts:
		if str(a.get("action", "")) == "hq_skill":
			return a
	# 4) 攻击
	var atks: Array = []
	for a in acts:
		if str(a.get("action", "")) == "attack":
			atks.append(a)
	if not atks.is_empty():
		return _pick_attack(atks)
	# 5) 移动（支援线 → 前线）
	for a in acts:
		if str(a.get("action", "")) == "move":
			return a
	# 6) 交回合
	for a in acts:
		if str(a.get("action", "")) == "end":
			return a
	return acts[0] if not acts.is_empty() else {}


func _pick_attack(atks: Array) -> Dictionary:
	# 人类直觉：能白吃一个单位就先吃（优先吃攻高的）；否则打总部；否则挑攻高血低的磨
	var best: Dictionary = atks[0]
	var best_sc := -1e9
	for a in atks:
		var u = a.get("attacker")
		var t = a.get("target")
		if u == null or t == null:
			continue
		var atk := int(u.attack)
		var sc := 0.0
		if bool(t.is_hq):
			sc = 60.0 + float(atk)
		elif int(t.hp) <= atk:
			sc = 200.0 + float(int(t.attack)) * 12.0
		else:
			sc = 30.0 + float(int(t.attack)) * 8.0 - float(int(t.hp)) * 0.3
		if sc > best_sc:
			best_sc = sc
			best = a
	return best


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
			return "「%s」攻击「%s」" % [str(u.display_name) if u != null else "?", str(t2.display_name) if t2 != null else "?"]
		"move":
			var u2 = a.get("unit")
			return "「%s」前压到前线 %d" % [str(u2.display_name) if u2 != null else "?", int(a.get("to_index", -1))]
		"skill":
			var u3 = a.get("unit")
			return "「%s」用技能 %s" % [str(u3.display_name) if u3 != null else "?", str(a.get("skill_id", ""))]
		"hq_skill":
			return "总部技能 %s" % str(a.get("skill_id", ""))
		"recall":
			var u4 = a.get("unit")
			return "「%s」回手" % (str(u4.display_name) if u4 != null else "?")
		"end":
			return "结束回合"
		_:
			return str(a)
