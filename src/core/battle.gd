# 任务卡：docs/implementation-tasks.md 第 8 节（要写什么 / 用什么手段 / 怎么验收）
class_name Battle
extends RefCounted
## 【你的任务】战斗内核：回合流程、出牌、伤害结算、自动战斗
## 这是整个项目最核心的一个文件，也是 [6][7] 两组测试考的东西
##
## 建议实现顺序：
##   1. setup() / alive_enemies() / is_over() / outcome()
##   2. start_battle() / _draw() / _begin_turn() / end_turn()
##   3. compute_damage() / play_card()
##   4. run_auto() / _log()
## 每写完一步就跑一次测试，别一次写完再跑。

const MAX_HAND := 9
const FIRST_HAND := 4
const SECOND_HAND := 5
const KREDIT_CAP := 12
const DATA_PATH := "res://data/tables/statuses.json"

var player: Unit
var enemies: Array[Unit] = []
var deck: Array[Card] = []
var hand: Array[Card] = []
var reaction_table: ReactionTable 
var board = Board.new()
var status_table: StatusTable = StatusTable.new()
var first_move:String = ""
var opening_phase = false

var energy: int = 0
var max_energy: int = 0
var turn: int = 0
var log_lines: Array[String] = []
## 场地（用户 2026-12-05 拍板的新机制）：每方最多 FIELD_SLOTS 个，
## 每条 {"id","name","abilities","turns"}；己方回合开始 turns-1，到 0 自动清除。
const FIELD_SLOTS := 4
var fields: Dictionary = {"player": [], "enemy": []}
var discard : Array[Card] = []
var fatigue_cnt: int = 0
var mulligan_used: bool = false


var enemy_energy: int = 0
var enemy_max_energy: int = 0
var enemy_hand: Array[Card] = []
var enemy_deck: Array[Card] = []
var enemy_discard : Array[Card] = []
var enemy_fatigue_cnt: int = 0
var enemy_turns_taken:int = 0
var enemy_mulligan_used: bool = false


var rng = RandomNumberGenerator.new()

# ---------------------------------------------------------------- M4 新增状态
## 哪一方交给 AI 控制。人类对局时 player=false / enemy=true；run_auto 里两侧都是 true。
## 见 docs/implementation-tasks.md §44.1 语义定稿。
var ai_sides: Dictionary = {"player": false, "enemy": true}
## 断抽计数：deny_draw 特效的落地位置（§45.4.2 约定 1）。
## 它是「作用于对手、跨回合」的，记在单位身上会随单位退场而失效，所以放在战斗状态里。
var draw_blocked: Dictionary = {"player": 0, "enemy": 0}
## 本回合已经发动过的主动技能 id（once_per_turn），每回合各自清空（§45.4.2 约定 4）。
var active_used: Dictionary = {"player": [], "enemy": []}
## 常态特效引擎。注意它**不存棋盘引用**（§45.4.1）。
var effect_engine: EffectEngine = EffectEngine.new()
## 当前轮到哪一方行动。_begin_turn() 置 "player"，_enemy_turn() 置 "enemy"。
var turn_owner: String = "player"

# ---------------------------------------------------------------- 国家流派（P1 框架）
## 国情值表（data/tables/nations.json）。只读数据，不含任何逻辑。
var nation_table: NationTable = NationTable.new()
## 每方的主国 id（由牌组主国决定，UI 在 setup 之后调 set_nation）。
var nation_id: Dictionary = {"player": "", "enemy": ""}
## 国情值 0~max_charge（默认 6）。达到阈值自动结算 payoff 并扣掉阈值。
var nation_charge: Dictionary = {"player": 0, "enemy": 0}
## 本回合「顿悟」：指令卡费用 -1（key 为 owner），回合结束清零。
var insight: Dictionary = {"player": 0, "enemy": 0}
## 「下一次虚空调取必定出稀有」的标记。
var akasha_rare: Dictionary = {"player": false, "enemy": false}
## 墓地：单位阵亡时记一张卡原型，供「还魂诗」复活。
## 每条 {"owner", "card": Dictionary, "name": String}
var grave: Array = []
## 本回合各方的「抽牌 / 弃牌」计数（须弥国情值用「每 2 张」计一次）。
## 反制牌「待审席」（枫丹专属，用户 2026-12-06 定稿）：
## 每方最多 COUNTER_SLOTS 条，每条 {card, effect_id, cond, armed_turn}。
## 关键规则：**在手里直接发动、发动时扣费、不产生任何提示**（敌方只能靠"你没花完指挥点"去猜）；
## 只在**下一个敌方回合**检查，没触发就到回合末作废、**不返还**指挥点。
const COUNTER_SLOTS := 3
var counters: Dictionary = {"player": [], "enemy": []}
## 至冬「制式装备」：每方 2 个槽，给**全军同兵科**加成（不是单个单位）。
## 每条 {id, name, unit_class, attack, defense}。清空时机：本场不清（装备是长期的）。
const EQUIP_SLOTS := 2
var equips: Dictionary = {"player": [], "enemy": []}
## 「第几个半回合」。每方回合开始 +1，用来判「下一个敌方回合」——
## 不能用 turn（它只在玩家回合 +1），否则玩家埋的反制在同一次敌方回合里就会触发。
var turn_serial: int = 0
var draw_count: Dictionary = {"player": 0, "enemy": 0}
var discard_count: Dictionary = {"player": 0, "enemy": 0}
## 本回合已经结算过 effects 的**共存型**反应（consume == 0，目前是感电 / 冻结）。
## 键 = 目标的 instance_id，值 = 已结算过的反应名数组。
##
## 为什么需要它：v4（七圣召唤表）给感电加了 `{kind:"damage", value:1, scope:"standby"}`，
## 而感电是 consume 0 的共存型 —— 水槽不消耗，于是「1 水 + N 雷」每一发雷都能重刷一次
## 感电穿透伤害，一回合能把对面同线备战区清空。七圣召唤本身不会出现这个问题，
## 因为它每次攻击必定消耗附着（一发一反应）；我们保留了 v3 的共存设计，
## 就必须自己补一条等效约束：**共存型反应对同一目标每回合只结算一次 effects**。
## 消耗型反应（蒸发/融化/超载/超导/扩散/结晶，consume > 0）靠吃掉附着自我限制，不适用本条。
var coexist_settled: Dictionary = {}

## ai_step() 的分步状态（见下方 ai_step 注释）
var _ai_side: String = ""
var _ai_phase: int = 0
## 本回合 AI 已经打出的指令卡张数（一次只打一张，用它限流）。
var _ai_orders_played: int = 0
## 国情值 payoff 的结算深度。payoff 自己也会打 charge_event（枫丹「辩护」就会），
## 不挡就会出现「辩护 → +1 国情值 → 再触发辩护 → …」的无限递归，
## 实测直接把枫丹打成 0% 胜率（每局都在结算里炸掉）。
var _payoff_depth: int = 0
var _ai_done_phases: Array[String] = []


func setup(p_player: Unit, p_enemies: Array, p_deck: Array, table: ReactionTable, seed_value: int = 1,
		p_player_hq: Dictionary = {}, p_enemy_hq: Dictionary = {}, p_enemy_deck: Array = []) -> void:
	status_table.load_from_file(DATA_PATH)
	effect_engine = EffectEngine.new()
	effect_engine.load_from_file()
	board.setup(p_player_hq, p_enemy_hq)
	rng.seed = seed_value
	opening_phase = false
	fields = {"player": [], "enemy": []}
	turn = 0
	max_energy = 0
	hand.clear()
	energy = max_energy
	fatigue_cnt = 0
	discard.clear()
	log_lines.clear()
	mulligan_used = false
	player = p_player
	enemies = p_enemies
	deck.clear()
	for i in p_deck:
		deck.append(i)
	enemy_max_energy = 0
	enemy_energy = 0
	enemy_deck.clear()
	# 敌方牌库优先用传入的（双方可以不同牌组）；没传就沿用玩家牌库。
	var e_src: Array = p_enemy_deck if not p_enemy_deck.is_empty() else p_deck
	for i in e_src:
		enemy_deck.append(i)
	reaction_table = table
	enemy_discard.clear()
	enemy_fatigue_cnt = 0
	enemy_turns_taken = 0
	enemy_mulligan_used = false
	# M4 新增状态一并复位（否则同一 Battle 对象复用时会带着上一局的断抽计数）
	draw_blocked = {"player": 0, "enemy": 0}
	active_used = {"player": [], "enemy": []}
	coexist_settled.clear()
	turn_owner = "player"
	nation_table = NationTable.new()
	nation_table.load_from_file()
	nation_id = {"player": "", "enemy": ""}
	nation_charge = {"player": 0, "enemy": 0}
	insight = {"player": 0, "enemy": 0}
	akasha_rare = {"player": false, "enemy": false}
	grave.clear()
	draw_count = {"player": 0, "enemy": 0}
	discard_count = {"player": 0, "enemy": 0}
	counters = {"player": [], "enemy": []}
	equips = {"player": [], "enemy": []}
	turn_serial = 0
	_reset_ai_step()


func alive_enemies() -> Array[Unit]:
	var out: Array[Unit] = []
	for i in enemies:
		if i.hp > 0:
			out.append(i)
	return out


## 换掉敌方牌库（UI 侧不需要、也不允许直接碰 battle.enemy_deck）。
## 必须在 start_battle() 之前调用，否则已经抽到手牌的部分不会跟着变。
func replace_enemy_deck(cards: Array) -> bool:
	if turn > 0 or not enemy_hand.is_empty():
		return false
	enemy_deck.clear()
	for c in cards:
		enemy_deck.append(c)
	return true


## 棋盘上某方（"player"/"enemy"）的存活单位，给 UI 做展示用。
## 返回顺序稳定（按 Board.LINES 再按下标），UI 不要自己遍历 board。
func units_on_board(owner: String) -> Array[Unit]:
	var out: Array[Unit] = []
	for line in Board.LINES:
		for u in board.units_in(line):
			if u.owner == owner and u.is_alive():
				out.append(u)
	return out


func _hq_dead(line: String) -> bool:
	var hq := board.unit_at(line, Board.HQ_SLOT)
	return hq != null and hq.hp <= 0

func is_over() -> bool:
	return _hq_dead("enemy_support") or _hq_dead("player_support")


## 只读访问器：UI 判断「现在是不是换牌阶段」用。
## 不能让 src/ui 裸读 `battle.opening_phase` —— preflight [9] 把 Battle 的内部字段
## 列为 UI 禁读（分层铁律：UI 只通过 core 的公开接口取状态）。
# ================================================================ 反制牌（枫丹）

## 从手牌发动一张反制牌。成功返回 true。
## 「发动」这个动作本身不写战报 —— 用户明确要求敌方不能知道，
## 所以这里只 print 一条带 [hidden] 前缀的调试行（不进军 log_lines），
## 界面上也不会出现任何提示。这是**故意**的窥屏防护，不是漏写日志。
func play_counter(card: Card, owner: String = "player") -> bool:
	if card == null or card.type != "counter":
		return false
	var side: Array = counters.get(owner, [])
	if side.size() >= COUNTER_SLOTS:
		return false
	var cost := cost_of_order(card, owner)
	if _energy_of(owner) < cost:
		return false
	var eid := str(card.effect) if card.effect != "" else ("ct_" + card.id)
	var e := effect_engine.get_effect(eid)
	if e.is_empty():
		return false
	_spend(owner, cost)
	_hand_of(owner).erase(card)
	side.append({
		"card": card,
		"effect_id": eid,
		"cond": str(e.get("counter_cond", "enemy_order")),
		"armed_serial": turn_serial,
	})
	counters[owner] = side
	print("[hidden] %s 发动反制（%s）" % [owner, card.display_name])
	return true


## 关闭（取消）一张已发动的反制牌，**仅限自己的回合**，**全额返还**。
func disarm_counter(card: Card, owner: String = "player") -> bool:
	if turn_owner != owner:
		return false
	var side: Array = counters.get(owner, [])
	for i in range(side.size()):
		if (side[i].get("card") as Card) == card:
			var paid := cost_of_order(card, owner)
			_gain(owner, paid)
			_hand_of(owner).append(card)
			side.remove_at(i)
			counters[owner] = side
			return true
	return false


## 敌方回合里，在某个事件点检查该方的反制牌（只结算第一条命中的）。
## 返回是否触发。**只在下一个敌方回合生效**（armed_turn < 当前回合），
## 所以本回合刚发动的那张不会在同一个回合里被自己的动作触发。
func _fire_counters(owner: String, cond: String, ctx: Dictionary = {}) -> bool:
	var side: Array = counters.get(owner, [])
	if side.is_empty():
		return false
	for i in range(side.size()):
		var entry: Dictionary = side[i]
		# 只在「埋下之后的下一个半回合」才生效，且必须是对方回合
		# （调用方本来就只在自己的回合外调，这里再兜一层）。
		if int(entry.get("armed_serial", turn_serial)) >= turn_serial:
			continue
		if str(entry.get("cond", "")) != cond:
			continue
		var e := effect_engine.get_effect(str(entry.get("effect_id", "")))
		if e.is_empty():
			continue
		side.remove_at(i)
		counters[owner] = side
		var card: Card = entry.get("card")
		if card != null:
			_discard_of(owner).append(card)
		_log("%s的反制被触发了！" % ("我方" if owner == "player" else "敌方"))
		_apply_effect_on_targets(_hq_of(owner), e, ctx, str(e.get("name", "")))
		charge_event(owner, "counter_trigger")
		return true
	return false


## 敌方回合结束时：所有没触发的反制牌作废（进弃牌堆，**不返还**指挥点）。
func _expire_counters(owner: String) -> void:
	var side: Array = counters.get(owner, [])
	if side.is_empty():
		return
	for entry in side:
		var card: Card = entry.get("card")
		if card != null:
			_discard_of(owner).append(card)
	counters[owner] = []
	_log("%s未触发的反制牌作废" % ("我方" if owner == "player" else "敌方"))


## 该方已发动的反制牌（仅限自己看；UI 画图标用，纯读）。
## 敌方永远返回空数组 —— 界面上不留任何「对面有反制」的痕迹。
func counters_of(owner: String) -> Array:
	if owner != "player":
		return []
	var out: Array = []
	for e in counters.get("player", []):
		var c: Card = e.get("card")
		if c != null:
			out.append({"id": c.id, "name": c.display_name, "card": c})
	return out


## 设定某一方的主国（牌组主国）。必须在 start_battle() 之前调用。
## 只接受 nations.json 里存在的 id，写错不报错但国情值不会涨 —— 所以这里直接拒绝。
func set_nation(owner: String, p_nation: String) -> bool:
	if nation_table.get_nation(p_nation).is_empty():
		return false
	nation_id[owner] = p_nation
	return true


## 当前某方的国情值详情（给 UI 画点数条 / 流派按钮用，纯读）。
func nation_state(owner: String) -> Dictionary:
	var nid := str(nation_id.get(owner, ""))
	var n := nation_table.get_nation(nid)
	if n.is_empty():
		return {"id": "", "name": "", "charge": 0, "max": 6, "charge_name": "",
			"payoffs": [], "style_a": {}, "style_b": {}}
	var maxc := int(n.get("max_charge", 6))
	return {
		"id": nid,
		"name": str(n.get("name", nid)),
		"charge": int(nation_charge.get(owner, 0)),
		"max": maxc,
		"charge_name": str(n.get("charge_name", "")),
		"payoffs": n.get("payoffs", []),
		"style_a": _style_skill(owner, str(n.get("style_a", ""))),
		"style_b": _style_skill(owner, str(n.get("style_b", ""))),
	}


## 把总部上的一个流派技能 id 包成 UI 能直接用的字典。
func _style_skill(owner: String, effect_id: String) -> Dictionary:
	if effect_id == "":
		return {}
	var e := effect_engine.get_effect(effect_id)
	if e.is_empty():
		return {}
	var key := "%d:%s" % [_hq_of(owner).get_instance_id() if _hq_of(owner) != null else 0, effect_id]
	var used: Array = active_used.get(owner, [])
	var cost := int(e.get("cost", 0))
	var scope := str(e.get("scope", ""))
	return {
		"id": effect_id,
		"name": str(e.get("name", effect_id)),
		"desc": str(e.get("desc", "")),
		"cost": cost,
		"scope": scope,
		"needs_target": scope in ["enemy_unit", "friendly_unit", "ally_unit"],
		"ready": not used.has(key) and _energy_of(owner) >= cost,
		"reason": "used" if used.has(key) else ("energy" if _energy_of(owner) < cost else ""),
	}


## 国情值事件入口。每次「该涨国情值」的动作发生时由 core 内部调用，
## 也允许外部（UI / 测试）主动打点。未知事件名直接忽略，不报错 ——
## 这样七国可以分阶段接事件，不会因为某个事件还没接就把整局弄崩。
func charge_event(owner: String, event: String, amount: int = 1) -> void:
	var nid := str(nation_id.get(owner, ""))
	if nid == "":
		return
	var n := nation_table.get_nation(nid)
	if n.is_empty():
		return
	var maxc := int(n.get("max_charge", 6))
	var gained := 0
	for r in n.get("charge_rules", []):
		if typeof(r) != TYPE_DICTIONARY:
			continue
		if str(r.get("event", "")) != event:
			continue
		gained += int(r.get("value", 1)) * amount
	if gained == 0:
		return
	nation_charge[owner] = clampi(int(nation_charge.get(owner, 0)) + gained, 0, maxc)
	_check_payoffs(owner)


## 达到阈值就自动结算 payoff（从低到高，一次最多结算一条，避免 3+6 同时触发时刷屏）。
func _check_payoffs(owner: String) -> void:
	# 只允许「一次事件最多结算一层 payoff」——
	# 结算过程中打出来的国情值事件不会立刻再触发一轮，否则会递归。
	if _payoff_depth > 0:
		return
	var nid := str(nation_id.get(owner, ""))
	var n := nation_table.get_nation(nid)
	if n.is_empty():
		return
	var hq := _hq_of(owner)
	if hq == null or hq.hp <= 0:
		return
	var payoffs: Array = (n.get("payoffs", []) as Array).duplicate()
	payoffs.sort_custom(func(a, b): return int(a.get("threshold", 0)) < int(b.get("threshold", 0)))
	for p in payoffs:
		var th := int(p.get("threshold", 0))
		if th <= 0 or int(nation_charge.get(owner, 0)) < th:
			continue
		var shape: Dictionary = p.get("effect", {})
		if shape.is_empty():
			continue
		var e: Dictionary = (shape as Dictionary).duplicate()
		if not e.has("name"):
			e["name"] = str(p.get("name", ""))
		var also: Array = (p.get("also", []) as Array).duplicate()
		if not also.is_empty():
			e["also"] = also
		var who := "我方" if owner == "player" else "敌方"
		_log("%s国情值触发「%s」" % [who, str(p.get("name", ""))])
		_payoff_depth += 1
		_apply_effect_on_targets(hq, e, {}, str(p.get("name", "")))
		_payoff_depth -= 1
		if bool(p.get("clear", true)):
			nation_charge[owner] = maxi(0, int(nation_charge.get(owner, 0)) - th)
		return


func is_opening() -> bool:
	return opening_phase

func outcome() -> String:
	if _hq_dead("enemy_support"):
		return "WIN"
	if _hq_dead("player_support"):
		return "LOSE"
	return "RUNNING"


func get_log() -> String:
	return "\n".join(log_lines)


func start_battle() -> void:
	#_log("START enemies:%s" % _enemy_names())
	if first_move == "":
		first_move = "enemy" if rng.randi_range(0,1) else "player"
	# 【必须先洗牌再发牌】原实现直接按牌组文件顺序发牌 —— 牌组文件是「同名卡排在一起」的，
	# 于是每局起手都是同一批 footman/archer，玩家看到的就是「牌根本没洗过」。
	# 洗牌放在 first_move 定下来之后、发牌之前：同 seed 仍然可复现（rng 是同一台）。
	shuffle(deck)
	shuffle(enemy_deck)
	var phq := _hq_of("player")
	var ehq := _hq_of("enemy")
	_log("=== 对局开始：%s vs %s ===" % [
		player.display_name if player != null else "玩家",
		_enemy_names() if not enemies.is_empty() else "敌方"])
	_log("我方总部 %s（%d 防） / 敌方总部 %s（%d 防）" % [
		phq.display_name if phq != null else "-", phq.max_hp if phq != null else 0,
		ehq.display_name if ehq != null else "-", ehq.max_hp if ehq != null else 0])
	_log("%s先手" % ("我方" if first_move == "player" else "敌方"))
	_draw_into(first_move,FIRST_HAND)
	_draw_into(_opposite(first_move),SECOND_HAND)
	opening_phase = true


func begin_first_turn() -> void:
	opening_phase = false
	if first_move == "enemy":
		_enemy_turn()
		if is_over():
			return
	_begin_turn()


func _begin_turn() -> void:
	turn_owner = "player"
	turn_serial += 1
	_reset_ai_step()
	# 行动重置只给非 HQ；turn_start 特效则连 HQ 一起派发（§45.4.2 约定 2）。
	# 拆成两个判断，别写成 `if u.owner != "player" || u.is_hq: continue` ——
	# 那会让总部的 hq_fortify 永远不触发。
	for i in Board.LINES:
		for u in board.units_in(i):
			if u.owner != "player":
				continue
			if not u.is_hq:
				u.reset_actions()
	_settle_status("player")
	active_used["player"] = []
	coexist_settled.clear()
	insight["player"] = 0
	draw_count["player"] = 0
	discard_count["player"] = 0
	# 稻妻「永恒」：每回合开始自动 +1 雷罚（不靠操作）
	charge_event("player", "turn_start")
	max_energy = min(max_energy+1,KREDIT_CAP)
	turn += 1
	energy = max_energy
	# 回合开始的常态特效（回血 / 加攻 / 抽牌），总部也在内
	_dispatch_turn_start("player")
	if turn == 1 && first_move == "player":
		return
	_draw_into("player",1)


## 派发 turn_start 特效。只给该 owner 的单位；HQ 也包含。
##
## scope 的三种含义（这里只处理回合开始这一时机常见的三种）：
##   self            → 效果落在**携带者自己**身上（hq_fortify 回血、mobilize 加攻）
##   friendly_unit   → 落在**一个友军**身上（纳塔总部「战意燎原」随机强化一个友军）
##   all_friendly    → 落在全体友军（后续扩展用）
## ramp 这种「对玩家而非单位生效」的效果，无论 scope 是什么都直接给指挥点。
func _dispatch_turn_start(owner: String) -> void:
	_dispatch_field_turn(owner)
	for i in Board.LINES:
		for u in board.units_in(i):
			if u.owner != owner or u.hp <= 0:
				continue
			for e in effect_engine.effects_with_trigger(u, EffectEngine.TRIGGER_TURN_START):
				var kind := str(e.get("kind", ""))
				var val := int(e.get("value", 0))
				var scope := str(e.get("scope", "self"))
				# every：每 N 个「自己的回合」才生效一次（总部被动都靠它压强度）。
				# 用 _turn_of(owner) 而不是 turn —— turn 只在玩家回合 +1，
				# 拿它判敌方就会算错节奏。放在 kind 分派之前，ramp / stat_mod / heal 都能用。
				var every := maxi(1, int(e.get("every", 1)))
				if every > 1 and _turn_of(owner) % every != 0:
					continue
				if kind == "ramp":
					_gain(owner, val)
					continue
				if kind == "draw":
					_draw_into(owner, val)
					continue
				# 【scope 解析】原来是一串手写白名单，只认 5 个 scope；
				# enemy_hq / enemy_unit / all_enemy 一律落到空数组 —— 效果静默消失。
				# 现在统一走 _effect_targets（它 8 个 scope 全覆盖），
				# 只有「回合开始类特效作用在自己身上」的默认值需要保留。
				var targets: Array = []
				if scope == "self" or scope == "":
					targets = [u]
				else:
					targets = _effect_targets(u, scope, {})
					if targets.is_empty() and (scope == "friendly_unit" or scope == "adjacent_friendly"):
						var pick := _first_non_hq(owner)
						if pick != null:
							targets = [pick]
				for t in targets:
					if t == null or t.hp <= 0:
						continue
					match kind:
						"heal":
							t.heal(val)
						"shield":
							t.shield += val
						"stat_mod":
							if str(e.get("stat", "")) == "attack":
								t.attack += val
							var vd := int(e.get("value_defense", 0))
							if vd > 0:
								t.max_hp += vd
								t.hp += vd
						"damage":
							t.take_damage(val)


## 打出一张场地牌：槽满（4）则拒绝，否则进槽并立即结算 on_deploy 类特效。
func _play_field_card(card: Card, owner: String) -> bool:
	if card == null or card.type != "field":
		return false
	var side: Array = fields.get(owner, [])
	if side.size() >= FIELD_SLOTS:
		_log("%s：场地已满（%d/%d），无法再铺" % [card.display_name, side.size(), FIELD_SLOTS])
		return false
	# 必须走 _spend / _hand_of：这里写死 energy/hand 的话，
	# 敌方 AI 铺场地会去扣**玩家**的指挥点和手牌。
	_spend(owner, card.cost)
	_hand_of(owner).erase(card)
	side.append({
		"id": card.id, "name": card.display_name,
		"abilities": card.abilities.duplicate(),
		"turns": card.duration if card.duration > 0 else 2,
	})
	fields[owner] = side
	_log("%s铺开场地（持续%d回合）" % [card.display_name, card.duration if card.duration > 0 else 2])
	# on_deploy 类特效：打出时立即结算一次（如召唤/抽牌）。
	for eid in card.abilities:
		var e := effect_engine.get_effect(str(eid))
		if str(e.get("trigger", "")) == "on_deploy":
			_field_fire(owner, e)
	return true

## 场地的回合开始派发：先结算 turn_start 特效，再 tick 持续时间，到 0 清除。
func _dispatch_field_turn(owner: String) -> void:
	var side: Array = fields.get(owner, [])
	var keep: Array = []
	for f in side:
		for eid in f.get("abilities", []):
			var e := effect_engine.get_effect(str(eid))
			if str(e.get("trigger", "")) == "turn_start":
				_field_fire(owner, e)
		f["turns"] = int(f.get("turns", 0)) - 1
		if int(f["turns"]) <= 0:
			_log("%s场地失效" % str(f.get("name", "")))
		else:
			keep.append(f)
	fields[owner] = keep

## 场地单条特效的结算（turn_start / on_deploy 共用）。
func _field_fire(owner: String, e: Dictionary) -> void:
	if e.is_empty():
		return
	var kind := str(e.get("kind", ""))
	var val := int(e.get("value", 0))
	var scope := str(e.get("scope", "self"))
	match kind:
		"ramp":
			_gain(owner, val)
		"draw":
			_draw_into(owner, val)
		"heal":
			if scope == "friendly_hq":
				var hq := _hq_of(owner)
				if hq != null:
					hq.heal(val)
					_log("%s场地：总部恢复%d" % [str(e.get("name", "")), val])
			else:
				for t in _units_of(owner):
					t.heal(val)
		"damage":
			if scope == "enemy_hq":
				var foe := _opposite_hq(owner)
				if foe != null:
					foe.take_damage(val)
					_log("%s场地：敌方总部受%d伤" % [str(e.get("name", "")), val])
			else:
				var pick := _first_non_hq(_opposite(owner))
				if pick != null:
					_effect_damage(pick, val, str(e.get("element", "")), null,
						str(e.get("name", "")), "场地")
		"summon":
			# 【2026-12-08 修】原来 _field_fire 没有 summon 分支 ——
			# 9 张「召唤 1 个 N/N 召唤物」的场地牌（群玉阁 / 流泉之众 / 墨色酒馆 …）
			# 花 1 费铺下去，棋盘上什么都不出现。卡面写着召唤，玩家看不到任何东西。
			var spec := {"id": str(e.get("token", "token_%s" % str(e.get("name", "x")))),
				"name": str(e.get("token_name", str(e.get("name", "召唤物")))),
				"attack": int(e.get("token_attack", 1)),
				"hp": int(e.get("token_hp", 2)),
				"unit_class": str(e.get("token_class", "infantry"))}
			var ghost := _summon_token_owner(owner, spec)
			_log("%s：召唤 %s" % [str(e.get("name", "")), ghost.display_name if ghost != null else "（无空位）"])
		"tutor_type":
			_tutor_type(owner, str(e.get("card_type", "unit")), str(e.get("name", "")))
		"stat_mod":
			# passive 光环走 _field_stat_bonus，不在这里一次性加。
			pass
		"reduce_damage":
			pass
		"shield":
			for t in _units_of(owner):
				t.shield += val
		"smoke":
			# 锁国令：我方全体（含之后进场的）进入烟幕。
			for t in _units_of(owner):
				if t.is_hq:
					continue
				t.set_smoke(true)
			_log("%s：我方全体进入烟幕" % str(e.get("name", "")))
		"deny_draw":
			var blocked_side := owner if str(e.get("scope", "")) == "self" else _opposite(owner)
			draw_blocked[blocked_side] = int(draw_blocked.get(blocked_side, 0)) + val
			_log("%s：%s下回合少抽 %d 张" % [str(e.get("name", "")),
				"我方" if blocked_side == owner else "敌方", val])
		"bulwark":
			for t in _units_of(owner):
				if t.is_hq:
					continue
				t.bulwark = mini(2, t.bulwark + maxi(1, val))
				t.bulwark_enabled = true
			_log("%s：我方全体获得重嶂" % str(e.get("name", "")))
		"advocate":
			for t in _units_of(owner):
				if t.is_hq:
					continue
				t.advocate += maxi(1, val)
	# 【also 子效果】七圣的很多技能是两段的（「治疗并抽 2 张」/「烟幕并断抽」）。
	# 主结算 _apply_effect_on_targets 会处理 also，但场地走的是 _field_fire 自己的
	# match，于是 f37 霜月之坊的「also 抽 2」和 jp_sakoku 的「also 断抽」永不发生。
	# 这里补一个通用回路：also 里的每一条都当独立特效，交给同一条 _field_fire 递归结算
	# （深度 1 就够了 —— 数据里没有 also 套 also，加个上限防止脏数据打爆栈）。
	_fire_also_field(owner, e, 0)


## 场地特效的 also 子效果派发（深度上限 2，防脏数据无限递归）。
func _fire_also_field(owner: String, e: Dictionary, depth: int) -> void:
	if depth >= 2:
		return
	var also = e.get("also", [])
	# 数据里 rc1 / rc3 把 also 写成了 Dictionary（不是 Array），
	# 原来的 `var also: Array = e.get("also", [])` 会把它静默丢掉 ——
	# 「获得 1 点指挥点，并抽 1 张牌」的第二段就这么没了。两种形状都接纳。
	var items: Array = []
	if typeof(also) == TYPE_ARRAY:
		items = also
	elif typeof(also) == TYPE_DICTIONARY:
		items = [also]
	for sub in items:
		if typeof(sub) != TYPE_DICTIONARY:
			continue
		var se: Dictionary = (sub as Dictionary).duplicate()
		if not se.has("scope"):
			se["scope"] = str(e.get("scope", "self"))
		if not se.has("name"):
			se["name"] = str(e.get("name", ""))
		_field_fire(owner, se)


## 给指定 owner 召唤一个 token（场地的 summon 用；_summon_token 只接受 Unit 作源）。
func _summon_token_owner(owner: String, spec: Dictionary) -> Unit:
	var line := _line_of(owner)
	var slot := board.first_empty_unit_slot(line)
	if slot == -1:
		slot = board.first_empty_unit_slot("front")
		if slot == -1:
			return null
		line = "front"
	var ghost := Unit.from_dict({
		"id": str(spec.get("id", "token")),
		"name": str(spec.get("name", "召唤物")),
		"hp": int(spec.get("hp", 2)),
		"attack": int(spec.get("attack", 1)),
		"owner": owner,
		"unit_class": str(spec.get("unit_class", "infantry")),
		"element": str(spec.get("element", "none")),
	})
	ghost.block_actions()
	board.place(ghost, line, slot)
	return ghost


## 己方场上有没有「给全体烟幕」的场地（锁国令）。进场单位要据此决定是否在烟幕中。
func _field_grants_smoke(owner: String) -> bool:
	for f in fields.get(owner, []):
		for eid in f.get("abilities", []):
			var e := effect_engine.get_effect(str(eid))
			if str(e.get("kind", "")) == "smoke":
				return true
	return false


## 场地上 passive 类 stat_mod 的全体光环（stat_of 末尾调用）。
func _field_stat_bonus(owner: String, stat: String) -> int:
	var res := 0
	for f in fields.get(owner, []):
		for eid in f.get("abilities", []):
			var e := effect_engine.get_effect(str(eid))
			if str(e.get("trigger", "")) == "passive" and str(e.get("kind", "")) == "stat_mod" \
					and str(e.get("stat", "")) == stat:
				res += int(e.get("value", 0))
	return res

## 场地上 passive 类 reduce_damage 的减伤（attack_unit 里与单位特效并列）。
func _field_damage_reduction(owner: String) -> int:
	var res := 0
	for f in fields.get(owner, []):
		for eid in f.get("abilities", []):
			var e := effect_engine.get_effect(str(eid))
			if str(e.get("trigger", "")) == "passive" and str(e.get("kind", "")) == "reduce_damage":
				res += int(e.get("value", 0))
	return res

## 该 owner 场上的第一个非总部单位（回合开始类「强化一个友军」用它挑目标）。
func _first_non_hq(owner: String) -> Unit:
	for i in Board.LINES:
		for u in board.units_in(i):
			if u.owner == owner and not u.is_hq and u.hp > 0:
				return u
	return null


## 该 owner 场上的全部单位（含总部）。
func _units_of(owner: String) -> Array:
	var out: Array = []
	for i in Board.LINES:
		for u in board.units_in(i):
			if u.owner == owner and u.hp > 0:
				out.append(u)
	return out

func _ai(owner:String) -> void:#这是初版ai,后续会加入各种流派卡组专用的ai
	var utmp: Card = null
	for u in _hand_of(owner):
		# 【必须是 unit】原来只跳过 order，结果场地牌（type=field）和反制牌
		# （type=counter）会被当单位部署 —— 它们的 defense 是 0，于是棋盘上
		# 出现 hp=0 的幽灵单位（fuzz 30 seed 抓到 6 次，全是场地卡 id）。
		if u.type != "unit":
			continue
		if u.cost > _energy_of(owner): continue
		if utmp == null || utmp.cost <= u.cost:
			utmp = u
	if utmp != null:
		_deploy_unit(utmp,owner)
	
	if board.has_unit_of("front") != _opposite(owner):
		for u in board.units_in(_support_of(owner)):
			if u.is_hq || not u.can_move() || u.operation_cost > _energy_of(owner):
				continue
			move_unit(u,"front",board.first_empty_unit_slot("front"))
			
	for l in Board.LINES:
		for u in board.units_in(l):
			if u.owner != owner or u.is_hq:
				continue
			_ai_attack(u,owner)
			if is_over():
				return
	




func _enemy_turn(run_ai: bool = true) -> void:
	turn_owner = "enemy"
	turn_serial += 1
	_reset_ai_step()
	for i in Board.LINES:
		for u in board.units_in(i):
			if u.owner != "enemy":
				continue
			if not u.is_hq:
				u.reset_actions()
	_settle_status("enemy")
	active_used["enemy"] = []
	insight["enemy"] = 0
	draw_count["enemy"] = 0
	discard_count["enemy"] = 0
	charge_event("enemy", "turn_start")
	coexist_settled.clear()
	enemy_turns_taken += 1
	enemy_max_energy = min(enemy_max_energy + 1, KREDIT_CAP)
	enemy_energy = enemy_max_energy
	_dispatch_turn_start("enemy")
	if enemy_turns_taken != 1 || first_move != "enemy":
		_draw_into("enemy", 1)
	# 敌方回合结束（AI 跑完那一刻才叫结束）—— 未触发的反制牌作废、不返还。
	# 放在 run_ai 判断之后，保证单步模式也会在真正收尾时清理。
	if not bool(ai_sides.get("enemy", true)):
		_expire_counters("player")
		return
	if not run_ai:
		# 单步模式下由调用方一步一步推 ai_step()，这里只把敌方回合的开头摆好。
		return
	_ai("enemy")


func end_turn() -> void:
	_enemy_turn()
	if is_over():return
	_begin_turn()


## M4：只结束玩家回合、把敌方回合的开头摆好（重置行动、抽牌、能量），
## 敌方那三步留给调用方一步一步用 ai_step() 推。
## 【为什么单独开一个】end_turn() 会同步跑完整套敌方 AI，界面拿它做按钮回调会假死。
func end_player_turn() -> void:
	if is_over():
		return
	if turn_owner != "player":
		return
	_enemy_turn(false)


## 自动打完一整局（给测试和平衡模拟用）
## 现在走 ai_step()：两侧都交给 AI，每步只做一小段，直到分出胜负。
## 行为必须与改造前逐位一致（tests/pending/ui_ai_step_test.gd 的 BASELINE 表在盯着）。
func run_auto(max_turns: int = 200) -> String:
	ai_sides = {"player": true, "enemy": true}
	start_battle()
	begin_first_turn()
	var guard: int = 0
	# ai_step() 一次只做一个动作（用户要求 AI 出牌有间隔），
	# 所以一回合要几十次调用才走得完 —— cap 相应放大。
	var cap: int = max_turns * 60 + 600
	while not is_over() and turn < max_turns and guard < cap:
		if not ai_step():
			break
		guard += 1
	return outcome()


# ================================================================ M4：AI 单步
#
# 【为什么要把 _ai() 拆成单步】
# 在按钮回调里同步跑完整个 AI 回合 = 窗口假死，玩家看不到任何 AI 动作。
# 拆成「出兵 → 前压 → 攻击 → 交回合」四小步之后，UI 每帧推一小步就能看到动画。
#
# 【语义】让当前行动方的 AI 走**一个动作**，返回「是否还有后续步」。
#   - 对局已结束 → 恒返回 false（彻底 no-op）
#   - 当前方不受 AI 控制（ai_sides[x] == false）→ 返回 false 且不改任何状态
#   - **一次调用最多产生一个可见动作**（出一张牌 / 推一个单位 / 打一次 / 打一张指令）
#   - 四个相位都做完后再调一次，会执行「交回合」（玩家侧 → 摆好敌方回合开头）
#
# 【为什么一次只做一个动作】用户反馈「敌人出牌一次性全打出来」。
# 老版本 ai_step 一次把一个**整段**跑完（推线推全场、攻击打全场、指令连打 2 张），
# 就算界面每次调用之间插一帧，看上去也是「一口气全变」，看不到 AI 的动作节奏。
# 现在每个动作都要单独一次 ai_step()，UI 每次调用之间隔一段时间，玩家就能看清它在干什么。

func _reset_ai_step() -> void:
	_ai_side = ""
	_ai_phase = 0
	_ai_orders_played = 0


func ai_step() -> bool:
	if is_over():
		return false
	var side := turn_owner
	if not bool(ai_sides.get(side, false)):
		return false
	if _ai_side != side:
		_ai_side = side
		_ai_phase = 0
		_ai_orders_played = 0
	if _ai_phase >= 4:
		return _ai_end_phase(side)
	# 一次调用最多做一个可见动作：guard 只兜住「四个相位全空转」，
	# 一旦做了动作就立刻 return —— 绝不在一次调用里连做两个动作。
	var guard: int = 0
	while _ai_phase < 4 and guard < 8:
		guard += 1
		var did: bool = false
		match _ai_phase:
			0:
				did = _ai_deploy_best(side)
			1:
				did = _ai_advance_one(side)
			2:
				did = _ai_attack_one(side)
			3:
				did = _ai_order_once(side)
		if did:
			# 任何一次 AI 动作都可能通过某条伤害路径打死单位 → 统一清场一次。
			_sweep_dead()
			if is_over():
				_reset_ai_step()
				return false
			return true
		_ai_phase += 1
	# 四个相位全部无事可做 → 交回合
	return _ai_end_phase(side)


## 四段都走完：把回合交给对方。玩家侧调 _enemy_turn(false)（只摆开头、不跑 AI），
## 敌方侧调 _begin_turn()（把回合交回玩家）。
func _ai_end_phase(side: String) -> bool:
	_reset_ai_step()
	if side == "player":
		_enemy_turn(false)
	else:
		_begin_turn()
	return not is_over()


## _ai() 的第 1 段：出一张能量够得上的最大费单位卡（一回合最多一张）。
## 返回是否真的出了一张牌（没得打返回 false，让 ai_step 顺延到下一相位）。
func _ai_deploy_best(owner: String) -> bool:
	var utmp: Card = null
	for u in _hand_of(owner):
		# 同上：只有 type=="unit" 才能部署，场地/反制牌走各自的出口。
		if u.type != "unit":
			continue
		if u.cost > _energy_of(owner):
			continue
		if utmp == null || utmp.cost <= u.cost:
			utmp = u
	if utmp == null:
		return false
	return _deploy_unit(utmp, owner)


## _ai() 的第 4 段：打出一张指令卡（或先开一个技能）。
## 返回是否真的打出去了。**一次只打一张**，AI 打牌之间才有肉眼可见的间隔。
func _ai_order_once(owner: String) -> bool:
	# 总部流派技能优先：它不占行动、每回合一次，早用早吃收益。
	if _ai_use_hq_style(owner):
		return true
	# 先技能后指令：技能不消耗行动、只花能量，先开能吃到增益。
	if _ai_use_skills(owner):
		return true
	# 场地优先于指令：长线收益，越早铺越早吃（槽满或没钱就跳过）。
	if _ai_play_field(owner):
		return true
	if _energy_of(owner) <= 0:
		return false
	# 一回合最多打 3 张指令，免得把能量全烧光却看不出节奏。
	if _ai_orders_played >= 3:
		return false
	# 反制牌（枫丹）：AI 也会提前埋，但只在手里有富余时埋一张，避免把能量全压上去。
	if _ai_arm_counter(owner):
		return true
	var piece: Card = _ai_pick_order(owner)
	if piece == null:
		return false
	var tgt := _ai_order_target(owner, piece)
	if not _play_order_for(owner, piece, tgt):
		return false
	_ai_orders_played += 1
	return true


## AI 用主动技能：按「打得死 > 加血/护盾 > 其它」挑一个就开。
## 返回是否真的开了一个（_ai_order_once 用它判断「这一步做了事没有」）。
func _ai_use_skills(owner: String) -> bool:
	var foe := _opposite(owner)
	for u in units_on_board(owner):
		if u.is_hq or u.hp <= 0:
			continue
		for sk in active_skills_of(u):
			if not bool(sk.get("ready", false)):
				continue
			var eid := str(sk.get("id", ""))
			var e := effect_engine.get_effect(eid)
			if e.is_empty():
				continue
			var tgt2: Unit = null
			if bool(sk.get("needs_target", false)):
				if str(e.get("scope", "")) == "enemy_unit":
					tgt2 = _ai_order_target(owner, _skill_as_card(e, eid))
				else:
					tgt2 = _ai_order_target(owner, _skill_as_card(e, eid))
				if tgt2 == null:
					continue
			if use_unit_active(u, eid, tgt2):
				return true
	return false


## AI 用总部两个流派技能。挑目标复用 _ai_order_target（它已经懂 enemy/friendly）。
## 为什么放在最前：流派技能每回合回复、不消耗行动，AI 如果拖到最后才用，
## 经常因为能量被指令卡花光而永远用不出来 —— 七国的卖点就白设计了。
func _ai_use_hq_style(owner: String) -> bool:
	# 【先试总部的「本国被动/主动」】hq_<nation> 这条是各国总部的招牌能力
	# （蒙德 +2 攻、稻妻 4 伤、须弥 抽 1…）。它不在 nation_state 的 style_a/b 里，
	# 如果 AI 不主动找它，就只有璃月（turn_start 自动 ramp）白吃收益，
	# 别的国家的总部技能永远沉睡 —— 那等于给璃月送一个永久优势。
	if _ai_use_hq_basic(owner):
		return true
	var st := nation_state(owner)
	for key in ["style_a", "style_b"]:
		var sk = st.get(key, {})
		if typeof(sk) != TYPE_DICTIONARY or sk.is_empty():
			continue
		if not bool(sk.get("ready", false)):
			continue
		var eid := str(sk.get("id", ""))
		var e := effect_engine.get_effect(eid)
		if e.is_empty():
			continue
		var tgt: Unit = null
		if bool(sk.get("needs_target", false)):
			tgt = _ai_order_target(owner, _skill_as_card(e, eid))
			if tgt == null:
				continue
		return use_hq_active(owner, eid, tgt)
	return false


## 总部的招牌技能（hq_<nation>）。只挑 trigger=active 的那条；passive 的不用管
## （turn_start/passive 由 _dispatch_turn_start / stat_of 自动结算）。
func _ai_use_hq_basic(owner: String) -> bool:
	var hq := _hq_of(owner)
	if hq == null or hq.hp <= 0:
		return false
	for eid in hq.abilities:
		var key := str(eid)
		if key.begins_with("nat_"):
			continue        # 流派技能留给 _ai_use_hq_style 处理
		var e := effect_engine.get_effect(key)
		if e.is_empty() or str(e.get("trigger", "")) != "active":
			continue
		var need := str(e.get("scope", "")) in ["enemy_unit", "friendly_unit", "ally_unit"]
		var tgt: Unit = null
		if need:
			tgt = _ai_order_target(owner, _skill_as_card(e, key))
			if tgt == null:
				continue
		if use_hq_active(owner, key, tgt):
			return true
	return false


## AI 埋反制牌：手牌里有一张 => 且能量够、槽没满，就埋下去。
## 只在「本回合已经打过至少 1 张指令」之后才考虑，免得开局就把钱烧在赌注上。
func _ai_arm_counter(owner: String) -> bool:
	if _ai_orders_played < 1:
		return false
	var side: Array = counters.get(owner, [])
	if side.size() >= COUNTER_SLOTS:
		return false
	for c in _hand_of(owner):
		if c.type != "counter":
			continue
		if c.cost > _energy_of(owner):
			continue
		return play_counter(c, owner)
	return false


## 把一条特效包装成「假的 Card」只为了让 _ai_order_target 复用挑目标的逻辑。
func _skill_as_card(e: Dictionary, eid: String) -> Card:
	var c := Card.new()
	c.id = eid
	c.kind = str(e.get("kind", ""))
	c.power = int(e.get("value", 0))
	c.target = "enemy" if str(e.get("scope", "")) == "enemy_unit" else "self"
	return c


## 挑一张「现在打了不亏」的指令卡：按 kind 的优先级排队。
## AI 铺场地：挑手里最便宜的能打的场地牌（槽满返回 false）。
func _ai_play_field(owner: String) -> bool:
	var side: Array = fields.get(owner, [])
	if side.size() >= FIELD_SLOTS:
		return false
	var pick: Card = null
	for c in _hand_of(owner):
		if c.type == "field" and c.cost <= _energy_of(owner):
			if pick == null or c.cost < pick.cost:
				pick = c
	if pick == null:
		return false
	return _play_field_card(pick, owner)


func _ai_pick_order(owner: String) -> Card:
	var best: Card = null
	var best_score := -99.0
	for c in _hand_of(owner):
		if c.type != "order" or c.cost > _energy_of(owner):
			continue
		var sc := 0.0
		match str(c.kind):
			"damage":
				# 能打死东西的优先；打总部要能量富余
				var t := _ai_order_target(owner, c)
				if t != null and not t.is_hq and t.hp <= int(c.power):
					sc = 10.0
				else:
					sc = 4.0
			"execute":
				sc = 9.0
			"heal", "shield", "stat_mod", "buff":
				sc = 6.0
			"suppress", "bounce", "mill", "deny_draw":
				sc = 5.0
			"draw", "energy", "ramp":
				sc = 3.0
			_:
				sc = 2.0
		# 同分时便宜的优先（省能量去打别的牌）
		sc -= float(c.cost) * 0.1
		if sc > best_score:
			best_score = sc
			best = c
	return best


## 给一张指令卡挑目标。返回 null 表示这张卡这次不打。
func _ai_order_target(owner: String, card: Card) -> Unit:
	var foe := _opposite(owner)
	match str(card.kind):
		"damage", "suppress", "bounce", "execute":
			# 先找「一击能打死」或「威胁最大」的敌方单位
			var cand: Unit = null
			var best_hp := 9999
			for u in units_on_board(foe):
				if u.is_hq:
					continue
				if str(card.kind) == "execute" and u.attack > int(card.power):
					continue
				if u.hp < best_hp:
					best_hp = u.hp
					cand = u
			if cand != null:
				return cand
			# 没有单位可打就打总部（只在伤害类里允许）
			if str(card.kind) == "damage" and str(card.target) == "enemy":
				return _opposite_hq(owner)
			return null
		"heal", "shield", "stat_mod", "buff":
			var own_best: Unit = null
			var gap := -1
			for u in units_on_board(owner):
				if u.is_hq:
					continue
				var d := int(u.max_hp) - int(u.hp)
				if d > gap:
					gap = d
					own_best = u
			if own_best == null:
				for u in units_on_board(owner):
					if not u.is_hq:
						return u
			return own_best
		_:
			return null


## AI 出指令卡：和 player 的 play_card 同一套结算，只是「谁出」由 owner 决定。
## 返回是否真的打出去了。
func _play_order_for(owner: String, card: Card, target: Unit) -> bool:
	if card == null:
		return false
	var _pay: int = cost_of_order(card, owner)
	if _pay > _energy_of(owner):
		return false
	if not _hand_of(owner).has(card):
		return false
	# 反制牌（对手方视角）：命中则这张指令打空。
	if _fire_counters(_opposite(owner), "enemy_order", {"target": target}):
		_spend(owner, _pay)
		_hand_of(owner).erase(card)
		_discard_of(owner).append(card)
		_log("%s打出的指令被打空了（反制）" % ("我方" if owner == "player" else "敌方"))
		return true
	var e := effect_engine.get_effect(card.effect)
	var extra := {}
	if not e.is_empty():
		var need := str(e.get("scope", "")) in ["enemy_unit", "friendly_unit", "ally_unit"]
		if need:
			if target == null:
				return false
			extra["target"] = target
		var src := _hq_of(owner)
		if not _apply_effect_on_targets(src, e, extra, card.display_name):
			return false
		_spend(owner, _pay)
		_hand_of(owner).erase(card)
		_discard_of(owner).append(card)
		_sweep_dead()
		return true
	# 老式指令卡（只有 kind/power）：直接按 kind 结算
	match card.kind:
		"damage":
			if target == null:
				return false
			var hit := compute_damage(card.power, card.element, target)
			target.take_damage(hit["damage"])
			_log("%s对%s使用%s，造成%d伤害" % [
				"我方" if owner == "player" else "敌方", target.display_name,
				card.display_name, int(hit["damage"])])
		"heal":
			if target == null:
				return false
			target.heal(card.power)
		"shield":
			if target == null:
				return false
			target.shield += card.power
		"draw":
			_draw_into(owner, card.power)
		"energy":
			_gain(owner, card.power)
		_:
			return false
	_spend(owner, _pay)
	_hand_of(owner).erase(card)
	_discard_of(owner).append(card)
	_sweep_dead()
	return true


## _ai() 的第 2 段：前线没有敌人时，把**一个**支援线单位推到前线。
## 返回是否真的推进了（一次只推一个，玩家才看得清是哪个单位在动）。
func _ai_advance_one(owner: String) -> bool:
	if board.has_unit_of("front") == _opposite(owner):
		return false
	for u in board.ordered_units_in(_support_of(owner)):
		if u.is_hq or not u.can_move() or u.operation_cost > _energy_of(owner):
			continue
		var slot := board.first_empty_unit_slot("front")
		if slot < 0:
			return false
		if move_unit(u, "front", slot):
			return true
	return false


## _ai() 的第 3 段：让**一个**己方单位攻击一次。
## 返回是否真的打了一次（一次只打一下，界面上一拳一拳看得见）。
func _ai_attack_one(owner: String) -> bool:
	for l in Board.LINES:
		for u in board.ordered_units_in(l):
			if u.owner != owner or u.is_hq:
				continue
			if _ai_attack(u, owner):
				return true
			if is_over():
				return false
	return false


# ================================================================ M4：只读快照
#
# 【纯读铁律】UI 每次刷新都调 snapshot()。这里绝不能 tick buff、抽牌、改能量 ——
# 任何副作用都会变成「看一眼就改变游戏」。tests/pending/ui_snapshot_test.gd
# 会连调 100 次逐项比对。

func snapshot() -> Dictionary:
	var lines: Dictionary = {}
	# order：每线的**显示顺序**（不含 HQ）。界面按这个顺序从左到右摆，
	# 与 Board.order 是同一份语义 —— 不再用「座位下标」当显示顺序。
	var order_map: Dictionary = {}
	for line in Board.LINES:
		var arr: Array = []
		for i in range(Board.SLOT_COUNT):
			arr.append(board.unit_at(line, i))
		lines[line] = arr
		order_map[line] = board.ordered_units_in(line)
	var phq := _hq_of("player")
	var ehq := _hq_of("enemy")
	return {
		"hand": hand.duplicate(),
		"enemy_hand": enemy_hand.duplicate(),
		"lines": lines,
		"order": order_map,
		"player_hq_hp": phq.hp if phq != null else 0,
		"enemy_hq_hp": ehq.hp if ehq != null else 0,
		"player_hq_max": phq.max_hp if phq != null else 0,
		"enemy_hq_max": ehq.max_hp if ehq != null else 0,
		"energy": energy,
		"max_energy": max_energy,
		"enemy_energy": enemy_energy,
		"turn": turn,
		"opening_phase": opening_phase,
		"is_over": is_over(),
		"outcome": outcome(),
		"log": get_log(),
		"log_lines": log_lines.duplicate(),
		"turn_owner": turn_owner,
		"fields": fields.duplicate(true),
		"equips": equips.duplicate(true),
		"equip_slots": EQUIP_SLOTS,
		"first_move": first_move,
		"deck_left": deck.size(),
		"enemy_deck_left": enemy_deck.size(),
		"player_hq_abilities": phq.abilities.duplicate() if phq != null else [],
		"enemy_hq_abilities": ehq.abilities.duplicate() if ehq != null else [],
		"active_used": {"player": active_used.get("player", []).duplicate(), "enemy": active_used.get("enemy", []).duplicate()},
		"draw_blocked": draw_blocked.duplicate(),
		# 国家流派：两方各一份（纯读副本，UI 直接画点数条与两个流派按键）
		# 反制席：只暴露自己的数量，敌方给 -1（不发出去就等于不存在）。
		# 用户定稿：「发动不会有任何提示，敌方不知道，只知道你剩了指挥点没用」。
		"counter_slots": COUNTER_SLOTS,
		"counter_count": {
			"player": (counters.get("player", []) as Array).size(),
			"enemy": -1,
		},
		"nation": {
			"player": nation_state("player"),
			"enemy": nation_state("enemy"),
		},
		"insight": insight.duplicate(),
		"grave": grave.duplicate(true),
		# 牌库 / 弃牌堆的内容（给界面「看牌堆」用）。
		# 只复制数组壳子，元素仍是同一批 Card 对象 —— 只读，不会改动对局状态。
		"deck_cards": deck.duplicate(),
		"discard_cards": discard.duplicate(),
		"enemy_discard_cards": enemy_discard.duplicate(),
	}


## 这张卡现在能打哪些目标。单位卡返回空数组（部署不需要目标）。
func legal_targets(card: Card) -> Array[Unit]:
	var out: Array[Unit] = []
	if card == null:
		return out
	if card.type == "unit":
		return out
	# 能量不够时没有任何合法目标：这是 core 的判定，UI 只认这里给出的集合。
	if card.cost > energy:
		return out
	var want := str(card.target)
	for line in Board.LINES:
		for u in board.units_in(line):
			if u == null or u.hp <= 0:
				continue
			if want == "enemy" and u.owner != "enemy":
				continue
			if want == "self" and u.owner != "player":
				continue
			out.append(u)
	return out


## 这个单位现在能移动到哪些格子。元素是 [line, index]。
## 规则与 move_unit 保持一致：只有「支援线 → 前线」这一种移动，目标格必须空。
func legal_moves(unit: Unit) -> Array:
	var out: Array = []
	if unit == null:
		return out
	var pos := board.position_of(unit)
	if pos.is_empty():
		return out
	if not unit.can_move():
		return out
	if _energy_of(unit.owner) < unit.operation_cost:
		return out
	if str(pos[0]) != _line_of(unit.owner):
		return out
	for u in board.units_in("front"):
		if u != null and u.owner != unit.owner:
			return out
	for i in range(Board.SLOT_COUNT):
		if board.unit_at("front", i) == null:
			out.append(["front", i])
	return out


## 这个单位现在能攻击哪些目标（与 attack_unit 的接受条件一致）。
func legal_attacks(unit: Unit) -> Array[Unit]:
	var out: Array[Unit] = []
	if unit == null or not unit.can_attack():
		return out
	var pos := board.position_of(unit)
	if pos.is_empty():
		return out
	if _energy_of(unit.owner) < unit.operation_cost:
		return out
	for line in Board.LINES:
		for t in board.units_in(line):
			if t == null or t.hp <= 0 or t.owner == unit.owner:
				continue
			var tpos := board.position_of(t)
			if tpos.is_empty():
				continue
			if not _line_span_to(unit, pos[0], tpos[0]):
				continue
			if _is_guarded(t) and not unit.ignores_guard():
				continue
			if unit.is_bomber() and board.has_fighter(tpos[0]) and not t.is_fighter():
				continue
			out.append(t)
	return out


# ================================================================ M4：总部主动技能

## 发动总部主动技能（§45.8 第 4 步）。target 可选：炮击要目标，征召不需要。
## 蒙德「回手」动作：把己方一个单位收回手牌，代价 1 点指挥点。
## 为什么做成独立动作而不是只靠效果 kind="recall"：
##   1. 它是**玩家可主动做的动作**（和移动/攻击同级），不是某张卡的附带；
##   2. 指令卡里的 recall 走 _apply_one_effect，两者结算要一致，所以共用 _recall_to_hand()。
## 返回是否成功（手牌满 / 非己方 / 不在场上 / 能量不够 都会失败）。
func recall_unit(u: Unit, owner: String = "player") -> bool:
	if u == null or u.owner != owner or u.is_hq:
		return false
	if board.position_of(u).is_empty():
		return false
	if _hand_of(owner).size() >= MAX_HAND:
		_log("%s的「回手」失败：手牌已满" % ("我方" if owner == "player" else "敌方"))
		return false
	if _energy_of(owner) < 1:
		return false
	_spend(owner, 1)
	_recall_to_hand(u)
	return true


## 能不能回手（界面拖拽时用来点亮/变灰落点，避免松手才发现不行）。
func can_recall(u: Unit, owner: String = "player") -> bool:
	if u == null or u.owner != owner or u.is_hq:
		return false
	if board.position_of(u).is_empty():
		return false
	if _hand_of(owner).size() >= MAX_HAND:
		return false
	return _energy_of(owner) >= 1


## 回手的共用结算（动作与效果卡都走这里，避免两处行为不一致）。
## 注意：回手**不是阵亡** —— 不进墓地、不触发 on_destroyed，但要记一次「离场」。
func _recall_to_hand(u: Unit) -> bool:
	if u == null or u.is_hq or _hand_of(u.owner).size() >= MAX_HAND:
		return false
	var rc := _card_by_id(str(u.id))
	if rc == null:
		rc = Card.from_dict({
			"id": u.id, "name": u.display_name, "type": "unit",
			"cost": u.operation_cost, "attack": u.base_attack,
			"defense": u.max_hp, "element": u.element,
			"unit_class": u.unit_class, "keywords": u.keywords,
			"abilities": u.abilities, "count": 1,
		})
	board.remove(u)
	_hand_of(u.owner).append(rc)
	charge_event(u.owner, "recall")
	return true


func use_hq_active(owner: String, effect_id: String, target: Unit = null) -> bool:
	if is_over():
		return false
	var hq := _hq_of(owner)
	if hq == null or hq.hp <= 0:
		return false
	if not hq.has_ability(effect_id):
		return false
	var e := effect_engine.get_effect(effect_id)
	if e.is_empty() or str(e.get("trigger", "")) != EffectEngine.TRIGGER_ACTIVE:
		return false
	var used: Array = active_used.get(owner, [])
	if used.has(effect_id):
		return false
	var cost := int(e.get("cost", 0))
	if _energy_of(owner) < cost:
		return false
	# 目标需求按 scope 判（enemy_unit / friendly_unit / ally_unit 都要指人）
	var scope := str(e.get("scope", ""))
	var extra := {}
	if scope in ["enemy_unit", "friendly_unit", "ally_unit"]:
		if target == null or target.hp <= 0:
			return false
		if board.position_of(target).is_empty():
			return false
		if scope == "enemy_unit" and target.owner == owner:
			return false
		if scope != "enemy_unit" and target.owner != owner:
			return false
		extra["target"] = target
	elif str(e.get("kind", "")) == "add_card":
		if _card_by_id(str(e.get("card_id", ""))) == null:
			return false
	_spend(owner, cost)
	var who := "我方" if owner == "player" else "敌方"
	_log("%s总部发动「%s」" % [who, str(e.get("name", effect_id))])
	# 统一走特效结算：stat_mod / heal / draw / damage / suppress / ramp / shield
	# 都由 _apply_one_effect 处理，总部技能不再自己写一套 match。
	_apply_effect_on_targets(hq, e, extra, str(e.get("name", effect_id)))
	active_used[owner].append(effect_id)
	return true


## 单位主动技能（手牌上的单位牌部署后就能用）。
## 与总部技能的差别只有两点：施法者是单位本身；伤害类技能可以指向任意敌方单位。
func use_unit_active(unit: Unit, effect_id: String, target: Unit = null) -> bool:
	if is_over() or unit == null or unit.hp <= 0 or unit.is_hq:
		return false
	# 封印（眼狩令）：关键词与主动技能全部失效
	if unit.is_sealed():
		return false
	if not unit.has_ability(effect_id):
		return false
	var e := effect_engine.get_effect(effect_id)
	if e.is_empty() or str(e.get("trigger", "")) != EffectEngine.TRIGGER_ACTIVE:
		return false
	var key := "%d:%s" % [unit.get_instance_id(), effect_id]
	var used: Array = active_used.get(unit.owner, [])
	if used.has(key):
		return false
	var cost := int(e.get("cost", 0))
	if _energy_of(unit.owner) < cost:
		return false
	# 目标需求按 scope 判（enemy_unit / friendly_unit / ally_unit 都要指人）
	var scope := str(e.get("scope", ""))
	var extra := {}
	if scope in ["enemy_unit", "friendly_unit", "ally_unit"]:
		if target == null or target.hp <= 0:
			return false
		if board.position_of(target).is_empty():
			return false
		if scope == "enemy_unit" and target.owner == unit.owner:
			return false
		if scope != "enemy_unit" and target.owner != unit.owner:
			return false
		extra["target"] = target
	_spend(unit.owner, cost)
	var who := "我方" if unit.owner == "player" else "敌方"
	_log("%s%s发动「%s」" % [who, unit.display_name, str(e.get("name", effect_id))])
	_apply_effect_on_targets(unit, e, extra, unit.display_name)
	active_used[unit.owner].append(key)
	# 反制牌「谕示裁定」：对手使用主动技能 → 技能失效且本回合视为已用。
	# 注意这里只能"事后"结算（技能已经生效了），所以效果写成「封掉对手下个技能」，
	# 而不是「让这次技能无效」—— 前者做得到，后者要做到得把结算反着跑一遍。
	if unit.owner != "player":
		_fire_counters("player", "enemy_skill", {"target": unit, "unit": unit})
	# 放技能也暴露位置：掉烟幕（用户定稿）
	if unit.smoke:
		unit.break_smoke()
		_log("%s释放技能，烟幕消散" % unit.display_name)
	_sweep_dead()
	return true


## 这个单位这一回合能用哪些主动技能。给界面画技能按钮用（纯读）。
## 每条：{id, name, cost, ready, needs_target, reason}
func active_skills_of(unit: Unit) -> Array:
	var out: Array = []
	if unit == null or unit.hp <= 0:
		return out
	var used: Array = active_used.get(unit.owner, [])
	for e in effect_engine.actives_of(unit):
		var eid := str(e.get("id", ""))
		if eid == "":
			continue
		var key := "%d:%s" % [unit.get_instance_id(), eid]
		var cost := int(e.get("cost", 0))
		var ready := true
		var reason := ""
		if used.has(key):
			ready = false
			reason = "used"
		elif _energy_of(unit.owner) < cost:
			ready = false
			reason = "energy"
		out.append({
			"id": eid,
			"name": str(e.get("name", eid)),
			"cost": cost,
			"ready": ready,
			"reason": reason,
			"scope": str(e.get("scope", "")),
			"needs_target": str(e.get("scope", "")) in ["enemy_unit", "friendly_unit", "ally_unit"],
		})
	return out


## 按 id 从卡表造一张卡（add_card 类特效用）。找不到返回 null。
var _card_cache: Dictionary = {}

## 【指向性部署】UI 可以把「玩家侧部署特效」设为延迟结算：单位先上场，
## 特效等玩家点选目标后再结算（用户定稿：部署效果不随机，像指向性指令一样选目标）。
## 默认空字符串 = 不延迟，AI 与所有既有测试走原来的自动目标链路，一行都不受影响。
var defer_deploy_for: String = ""
## 待结算的部署特效：{"unit": Unit, "effects": Array[Dictionary]}
var pending_deploy: Dictionary = {}


func _card_by_id(card_id: String) -> Card:
	if card_id == "":
		return null
	if _card_cache.is_empty():
		for c in DataLoader.load_cards():
			if not _card_cache.has(c.id):
				_card_cache[c.id] = c
	if _card_cache.has(card_id):
		var proto: Card = _card_cache[card_id]
		return Card.from_dict({
			"id": proto.id, "name": proto.display_name, "type": proto.type,
			"cost": proto.cost, "element": proto.element, "kind": proto.kind,
			"power": proto.power, "target": proto.target,
			"attack": proto.attack, "defense": proto.defense,
			"unit_class": proto.unit_class, "keywords": proto.keywords,
			"abilities": proto.abilities, "operation_cost": proto.operation_cost,
		})
	return null



func _deploy_unit(card: Card, owner: String, at_pos: int = -1) -> bool:
	# 兜底：只有单位卡能上场。场地/指令/反制都有各自的出口，
	# 一旦从别的路径漏进来，会造出 hp=0 的幽灵单位并把棋盘占格。
	if card == null or card.type != "unit":
		return false
	if _energy_of(owner) < card.cost or board.first_empty_unit_slot(_line_of(owner)) == -1:
		return false
	_spend(owner,card.cost)
	var nu := Unit.new()
	nu = Unit.from_dict({
		"id":card.id,
		"name":card.display_name,
		"hp":card.defense,
		"attack":card.attack,
		"element":card.element,
		"owner":owner,
		"operation_cost":card.operation_cost,
		"keywords":card.keywords,
		"abilities":card.abilities,
		"unit_class":card.unit_class
		})
	if nu.is_blitz():nu.reset_actions()
	else:nu.block_actions()
	# 璃月「重嶂」是国情不是单位属性：只有璃月阵营的单位挨打才累计层数。
	# 重嶂只给「大件」（cost >= 5）：剧情上重嶂是千岩军重甲与仙人护体，
	# 小兵也挨打就涨层会让璃月的前期就变成打不穿（实测 deck_02 对快攻 92%）。
	nu.bulwark_enabled = str(nation_id.get(owner, "")) == "liyue" and card.cost >= 5
	# 锁国令：场地写着「我方全体获得烟幕」时，之后进场的单位也要在烟幕里，
	# 否则这条卡就只保护铺场那一刻在场的单位，跟卡面写的不一致。
	if _field_grants_smoke(owner):
		nu.set_smoke(true)
	# 情报：进场时看对手牌库顶 2 张（KARDS Intel）
	if nu.is_intel():
		charge_event(owner, "intel")
		var peek: Array = []
		var foe_deck: Array = _deck_of(_opposite(owner))
		for i in range(mini(2, foe_deck.size())):
			peek.append((foe_deck[i] as Card).display_name)
		if peek.is_empty():
			_log("%s的情报：对手牌库已空" % nu.display_name)
		else:
			_log("%s的情报：对手牌库顶是 %s" % [nu.display_name, "、".join(peek)])
	# 落点：UI 拖到两个单位中间时传 at_pos（该线的显示下标），
	# 用 insert_at 把新兵插到那里；否则（AI 部署 / 无落点）仍填第一个空格。
	if at_pos >= 0 and board.insert_at(nu, _line_of(owner), at_pos):
		pass
	else:
		var slot := board.first_empty_unit_slot(_line_of(owner))
		board.place(nu,_line_of(owner),slot)
	_hand_of(owner).erase(card)
	# 反制牌：对手部署单位 / 部署高费大件。
	# 「原始胎海」要的是「费用 ≥ 6」的大件，所以先判 high 再判普通，
	# 否则一张 6 费单位会先被「伪证」抢走，那就不叫溶解了。
	if _fire_counters(_opposite(owner), "enemy_deploy_high", {"target": nu, "unit": nu, "cost": card.cost}):
		if nu.hp > 0:
			nu.hp = 0
			_log("%s被反制溶解" % nu.display_name)
			_dispatch_effects(nu, EffectEngine.TRIGGER_ON_DESTROYED, {}, true)
			_remove_unit(nu)
		return true
	_fire_counters(_opposite(owner), "enemy_unit", {"target": nu, "unit": nu, "cost": card.cost})
	# 动员：进场时相邻友军攻击力 +1（KARDS Mobilize）。
	# 「相邻」按图上顺序算 —— 新单位落在该线末尾，所以它的邻居是末尾那个和（可能）HQ。
	if nu.is_mobilize_kw():
		var line := _line_of(owner)
		var buffed := 0
		var list := board.ordered_units_in(line)
		var me := list.find(nu)
		if me != -1:
			for step in range(-1, 2, 2):
				var j: int = me + int(step)
				if j < 0 or j >= list.size():
					continue
				var nb: Unit = list[j]
				if nb.owner == owner and not nb.is_hq:
					nb.attack += 1
					buffed += 1
		if buffed > 0:
			_log("%s的动员：%d 个相邻友军攻击力 +1" % [nu.display_name, buffed])
	# 至冬「体系作战」：同兵科凑到 2 个即算一个体系成型，推进军令。
	# 只在「刚好凑到 2」时给，避免每多一个同类就白拿一次。
	if str(nation_id.get(owner, "")) == "snezhnaya":
		var same_now := 0
		for u2 in units_on_board(owner):
			if u2 != null and u2.hp > 0 and u2.unit_class == nu.unit_class:
				same_now += 1
		if same_now == 2:
			_log("%s的体系作战成形（%s 编成完成）" % [
				"我方" if owner == "player" else "敌方", nu.unit_class])
			charge_event(owner, "doctrine")
	# 【指向性部署】玩家侧可以延迟结算：先上场，等 UI 点选目标后再放特效。
	# 只对「确实有单体目标 scope」的部署特效延迟；自目标/全体效果照旧立刻结算，
	# 否则玩家会被迫点一个根本不存在的目标。
	var deferred: Array = []
	if owner == defer_deploy_for:
		for e in effect_engine.effects_with_trigger(nu, EffectEngine.TRIGGER_ON_DEPLOY):
			if str(e.get("scope", "")) in ["enemy_unit", "friendly_unit", "ally_unit"]:
				deferred.append(e)
	if not deferred.is_empty():
		pending_deploy = {"unit": nu, "effects": deferred}
		for e in effect_engine.effects_with_trigger(nu, EffectEngine.TRIGGER_ON_DEPLOY):
			if not deferred.has(e):
				_apply_effect_on_targets(nu, e, {})
		_log("%s已部署，请选择「%s」的目标" % [nu.display_name, str(deferred[0].get("name", "部署特效"))])
	else:
		_dispatch_effects(nu, EffectEngine.TRIGGER_ON_DEPLOY)
	# 【passive 特效的 also】passive 类特效（如「受到伤害减 2」）从不进 _dispatch_effects，
	# 它只被 stat_bonus / damage_reduction 当查询读。于是它身上挂的 also
	# （14 张卡：诺艾尔 +1 攻、迪奥娜治疗 2、罗莎莉亚召唤 …）一次都不会结算。
	# 这类 also 是「这张牌本来还应该有的那部分」，在进场时一次性补齐最接近数据原意。
	_settle_passive_also(nu)
	return true



## 结算一个单位所有 passive 特效上的 also 子效果（进场时调一次）。
## 只处理「立刻可见」的 kind；纯查询型（reduce_damage/stat_mod 光环）由查询路径负责，
## 这里不再重复加，避免同一被动被算两遍。
func _settle_passive_also(u: Unit) -> void:
	if u == null:
		return
	for e in effect_engine.defs_of(u):
		if str(e.get("trigger", "")) != EffectEngine.TRIGGER_PASSIVE:
			continue
		var also_raw = e.get("also", [])
		var items: Array = []
		if typeof(also_raw) == TYPE_ARRAY:
			items = also_raw
		elif typeof(also_raw) == TYPE_DICTIONARY:
			items = [also_raw]
		for sub in items:
			if typeof(sub) != TYPE_DICTIONARY:
				continue
			var se: Dictionary = (sub as Dictionary).duplicate()
			var k := str(se.get("kind", ""))
			# stat_mod 的 attack 是永久强化，进场时加一次正好；
			# reduce_damage / forbid_move 之类是常驻查询，跳过。
			# stat_mod 已改由 effect_engine.stat_bonus 当常驻光环算（见那边的注释），
			# 这里再加一次就重复了。
			if not (k in ["heal", "shield", "draw", "ramp", "summon", "splash"]):
				continue
			if not se.has("scope"):
				se["scope"] = str(e.get("scope", "self"))
			if not se.has("name"):
				se["name"] = str(e.get("name", ""))
			_apply_one_effect(u, se, {})


## 当前是否有「等玩家点目标」的部署特效。
func has_pending_deploy() -> bool:
	return not pending_deploy.is_empty() and pending_deploy.get("unit") is Unit


## 待选目标的合法集合（纯读，给 UI 画红/灰箭头用）。
func pending_deploy_targets() -> Array[Unit]:
	var out: Array[Unit] = []
	if not has_pending_deploy():
		return out
	var src: Unit = pending_deploy["unit"]
	var effs: Array = pending_deploy.get("effects", [])
	if effs.is_empty():
		return out
	var scope: String = str((effs[0] as Dictionary).get("scope", ""))
	var want_enemy: bool = scope == "enemy_unit"
	for u in units_on_board(_opposite(src.owner) if want_enemy else src.owner):
		if u == null or u.hp <= 0 or u.is_hq:
			continue
		out.append(u)
	return out


## 玩家点选目标 → 结算刚才那批部署特效。目标非法时返回 false（UI 保持等待）。
func resolve_deploy_target(target: Unit) -> bool:
	if not has_pending_deploy():
		return false
	if target == null or target.hp <= 0:
		return false
	var legal: Array = pending_deploy_targets()
	if not legal.has(target):
		return false
	var src: Unit = pending_deploy["unit"]
	var effs: Array = pending_deploy.get("effects", [])
	var extra: Dictionary = {"target": target}
	for e in effs:
		if typeof(e) != TYPE_DICTIONARY:
			continue
		var fired: bool = _apply_effect_on_targets(src, e, extra, src.display_name)
		if fired:
			effect_engine.mark_fired_once(src, e)
	pending_deploy = {}
	_sweep_dead()
	return true


## 取消选择：用自动目标结算，保证效果不丢（AI 与旧行为一致）。
func cancel_pending_deploy() -> void:
	if not has_pending_deploy():
		return
	var src: Unit = pending_deploy["unit"]
	var effs: Array = pending_deploy.get("effects", [])
	for e in effs:
		if typeof(e) != TYPE_DICTIONARY:
			continue
		var fired: bool = _apply_effect_on_targets(src, e, {})
		if fired:
			effect_engine.mark_fired_once(src, e)
	pending_deploy = {}
	_sweep_dead()


## 【统一清场】把棋盘上所有 hp<=0 的非总部单位移除。
##
## 为什么需要这个「兜底扫描」而不是在每个伤害点各写一遍：
## 伤害入口有 10 多处（攻击/反击/指令/特效/场地/dot/反应波及/伏击/警戒/献祭…），
## 每一处都要判断「这次打死了没有 → 派发 on_destroyed → 移除」。
## 漏一处就会在棋盘上留一个 hp=0 的幽灵格：它还能被选中、还能挡伤害、还占格子，
## 而且**不会让任何既有测试变红**（fuzz 540 局抓到 8 次，全是某条路径漏了清理）。
## 现在每个可能致死的外部入口末尾都调一次，作为「不管哪条路打的，死了就得下场」的保证。
func _sweep_dead() -> void:
	for line in Board.LINES:
		# units_in 返回的是副本，可以边遍历边移除
		for u in board.units_in(line):
			if u == null or u.is_hq or u.hp > 0:
				continue
			_dispatch_effects(u, EffectEngine.TRIGGER_ON_DESTROYED, {}, true)
			if u.is_salvage():
				_draw_into(u.owner, 1)
				_log("%s的回收生效：抽 1 张牌" % u.display_name)
			_remove_unit(u)
			_log("%s退场" % u.display_name)


## 这张指令卡的 effect 是否必须指定一个单位目标。
## 只有 enemy_unit / friendly_unit / ally_unit 三种 scope 需要；其余（self / all_enemy /
## all_friendly / enemy_hq / friendly_hq / 空）都能无目标结算。
func _order_needs_target(card: Card) -> bool:
	if card == null:
		return false
	var e := effect_engine.get_effect(card.effect)
	if e.is_empty():
		# 老式卡（没有 effect 字段）：damage / shield / heal / buff 都要目标，
		# 只有 draw / energy 不需要。
		return not (str(card.kind) in ["draw", "energy"])
	return str(e.get("scope", "")) in ["enemy_unit", "friendly_unit", "ally_unit"]


## 无目标指令卡的结算路径（与带目标那条共用 _play_order_effect，只是 extra 里没有 target）。
func _play_order_no_target(card: Card) -> bool:
	if card == null:
		return false
	# 与 play_card 同一条规矩：价钱在结算前锁死（insight 类卡会给自己打折）。
	var _pay: int = cost_of_order(card, "player")
	_dispatch_enemy_order_hooks()
	if _fire_counters("enemy", "enemy_order", {"target": null}):
		energy -= _pay
		hand.erase(card)
		_discard_of("player").append(card)
		_note_discard("player")
		_log("这张指令被打空了（反制）")
		_sweep_dead()
		return true
	if card.effect != "":
		if not _play_order_effect(card, null):
			return false
		energy -= _pay
		hand.erase(card)
		_discard_of("player").append(card)
		_note_discard("player")
		charge_event("player", "order_played")
		_sweep_dead()
		return true
	# 老式卡：只有 draw / energy 能无目标
	match str(card.kind):
		"draw":
			_draw_into("player", card.power)
			_log("%s：抽 %d 张牌" % [card.display_name, card.power])
		"energy":
			_gain("player", card.power)
			_log("%s：本回合能量 +%d" % [card.display_name, card.power])
		_:
			return false
	energy -= _pay
	hand.erase(card)
	_discard_of("player").append(card)
	_note_discard("player")
	_sweep_dead()
	return true

## 这张指令卡现在实际要花多少指挥点（含「顿悟」-1，最低 0）。
func cost_of_order(card: Card, owner: String = "player") -> int:
	if card == null:
		return 0
	var c := card.cost
	if card.type == "order":
		c = maxi(0, c - int(insight.get(owner, 0)))
	return c


func play_card(card: Card, target: Unit, at_pos: int = -1) -> bool:
	if card == null:
		return false
	# 【价钱必须在结算之前锁死】"灵光乍现"（insight）这类卡的 effect 会把本回合
	# 指令折扣 +1，而扣费又用 cost_of_order 现算 —— 结果这张卡给自己打了折，
	# 花 2 费的卡只扣 1 点（全量指令审计 ao323 抓到）。先算再打。
	var _pay: int = cost_of_order(card, "player")
	if _pay > energy:
		return false
	# 单位卡不需要目标（部署只需要一个空格位置），指令卡才要。
	if card.type == "unit":
		var deployed := _deploy_unit(card, "player", at_pos)
		_sweep_dead()
		return deployed
	if card.type == "field":
		var laid := _play_field_card(card, "player")
		_sweep_dead()
		return laid
	# 【无目标指令卡】抽牌 / 获得指挥点 / 全场治疗 这类指令根本不需要指定目标。
	# 原来这里 `if target == null: return false` 一刀切，结果玩家在没有场上单位时
	# （或者只是没把牌拖到单位身上）**一张抽牌卡都打不出去** —— 拖到桌上空白处
	# 松手直接静默失败。现在先看这张卡的 effect 需不需要目标，不需要就允许 null。
	if target == null:
		if card.type == "order" and not _order_needs_target(card):
			return _play_order_no_target(card)
		return false
	elif card.type == "order":
		var on_board = board.position_of(target) != []
		var legacy = enemies.has(target) or target == player
		if not on_board and not legacy: return false
		if on_board:
			# 【阵营校验以 effect 的 scope 为准，card.target 只是老卡（无 effect）的兜底】
			# 数据里有相当一批卡 card.target 标的是 "self"（因为主效果是治疗自己），
			# 但它的 effect 是「对 1 个敌方单位造成伤害」的两段式 —— 用 card.target 去拦，
			# 这类卡永远打不出去（全量指令审计 ao037 抓到）。有 effect 就信 effect。
			var _e := effect_engine.get_effect(card.effect) if card.effect != "" else {}
			var _sc := str(_e.get("scope", ""))
			if _sc == "enemy_unit":
				if target.owner != "enemy": return false
			elif _sc == "friendly_unit" or _sc == "ally_unit":
				if target.owner != "player": return false
			elif _sc == "":
				if card.target == "enemy" and target.owner != "enemy":return false
				if card.target == "self" and target.owner != "player":return false
		# 敌方打出「指令卡」时触发 on_enemy_order 特效（反情报类）。
		# 注意：本函数目前只服务玩家方（§43.A.1），敌方 AI 走的还是 _ai()，
		# 所以下面这条派发写在真正打出的那一刻，两边将来都能复用。
		_dispatch_enemy_order_hooks()
		# 反制牌「敌方打出指令卡」：命中则这张指令打空（仍然扣费、仍然进弃牌堆）。
		if _fire_counters("enemy", "enemy_order", {"target": target}):
			energy -= _pay
			hand.erase(card)
			_discard_of("player").append(card)
			_note_discard("player")
			_log("这张指令被打空了（反制）")
			return true
		# 新卡池的指令卡都带 effect（指向 effects.json 的一条特效），统一走特效引擎；
		# 老卡没有 effect 时仍走下面的 kind/power 老分支，保持既有测试与数值不变。
		if card.effect != "":
			if _play_order_effect(card, target):
				energy -= _pay
				hand.erase(card)
				_discard_of("player").append(card)
				_note_discard("player")
				charge_event("player", "order_played")
				return true
			return false
		match card.kind:
			"damage":
				var hit := compute_damage(card.power,card.element,target)
				var disc:int = target.take_damage(hit["damage"])
				_log("%s对%s造成%d伤害" % [card.display_name,target.display_name,disc])
				if not hit.get("immune",false):
					# 结晶/超载等反应的附加效果在**主伤害之后**结算，日志顺序才读得顺
					_apply_aura(target,card.element,card.aura_amount,_hq_of("player"))
				if disc > 0:
					_dispatch_effects(target, EffectEngine.TRIGGER_ON_DAMAGED, {"target": target})
				if target.hp <= 0 && not target.is_hq:
					_dispatch_effects(target, EffectEngine.TRIGGER_ON_DESTROYED, {}, true)
					_log("%s退场"%target.display_name)
					_remove_unit(target)
			"shield":
				target.shield += card.power
				_log("%s对%s添加%d护盾" % [card.display_name,target.display_name,card.power])
			"heal":
				target.heal(card.power)
				_log("%s对%s治疗%d点生命" % [card.display_name,target.display_name,card.power])
			"draw":
				_draw_into("player", card.power)
				_log("%s：抽 %d 张牌" % [card.display_name, card.power])
			"buff":
				target.attack += card.power
				_log("%s：%s攻击 +%d" % [card.display_name, target.display_name, card.power])
			"energy":
				_gain("player", card.power)
				_log("%s：本回合能量 +%d" % [card.display_name, card.power])
			_:
				_log("未知卡牌类型:%s"%card.kind)
		energy -= _pay
		hand.erase(card)
		_discard_of("player").append(card)
		_note_discard("player")
		charge_event("player", "order_played")
		return true
	else:
		_log("未知类型%s"%card.type)
		return true


## 伤害计算：**具体算法在 src/core/damage.gd，这里只做转接**
## 为什么这样拆：M2 加棋盘后，"单位 A 打单位 B"也要用同一套伤害公式，
## 如果把算法写死在 battle.gd 里，M2 就得复制一遍。
## 打出一张「带 effect 的指令卡」：把 effects.json 里那条特效结算掉。
## 指令卡没有施法单位，所以把玩家总部当作 src（owner 正确、且不会被特效打掉）。
## 返回 false 表示这张卡这次打不出去（例如需要目标但没有合法目标）。
func _play_order_effect(card: Card, target: Unit) -> bool:
	var e := effect_engine.get_effect(card.effect)
	if e.is_empty():
		return false
	var extra := {}
	var need_target := str(e.get("scope", "")) in ["enemy_unit", "friendly_unit", "ally_unit"]
	if need_target:
		if target == null:
			return false
		var want_enemy := str(e.get("scope", "")) == "enemy_unit"
		if want_enemy and target.owner != "enemy":
			return false
		if not want_enemy and target.owner != "player":
			return false
		extra["target"] = target
	# 【玩家指定的目标对 also 子效果同样生效】
	# 组合卡主效果常常是 scope=self（抽牌），目标要给 also 里的 friendly_unit/enemy_unit 用。
	# 之前只塞进 extra["target"] 且 _fill_target 会自己挑自动目标 —— 玩家指了也白指。
	# 记在 _player_target，_fill_target 优先取它（合法性在下面按子效果 scope 复核）。
	if target != null:
		extra["_player_target"] = target
	var src := _hq_of("player")
	var _prev_playing: Card = _playing_card
	_playing_card = card
	# 镜像（mirror）要复制「对手上一张打出的指令卡」，所以每打一张就记一份原型。
	# 存字典而不是 Card 实例：Card 是引用类型，复制后改 cost 会污染牌库里的同一张。
	_last_order_card = card.to_dict() if card.has_method("to_dict") else {
		"id": card.id, "name": card.display_name, "type": card.type,
		"cost": card.cost, "element": card.element, "kind": card.kind,
		"target": card.target, "power": card.power, "effect": card.effect,
		"count": 1,
	}
	var ok := _apply_effect_on_targets(src, e, extra, card.display_name)
	_playing_card = _prev_playing if ok else _prev_playing
	if not ok:
		return false
	# 复合效果（七圣卡常见的「治疗 + 护盾」「抽牌 + 强化」）
	match str(e.get("extra", "")):
		"shield1":
			for t in _effect_targets(src, str(e.get("scope", "")), extra):
				t.shield += 1
			_log("%s：额外获得 1 点护盾" % card.display_name)
		"shield2":
			for t in _effect_targets(src, str(e.get("scope", "")), extra):
				t.shield += 2
			_log("%s：额外获得 2 点护盾" % card.display_name)
		"buff_attack":
			for t in _effect_targets(src, str(e.get("scope", "")), extra):
				t.attack += 1
			_log("%s：额外攻击力 +1" % card.display_name)
		"draw":
			_draw_into("player", 1)
			_log("%s：额外抽 1 张牌" % card.display_name)
		"ramp1":
			_gain("player", 1)
			_log("%s：额外获得 1 点指挥点" % card.display_name)
		"mill":
			var foe := _deck_of("enemy")
			if not foe.is_empty():
				_discard_of("enemy").append(foe.pop_back())
			_log("%s：对手额外弃 1 张牌" % card.display_name)
		"heal_all1":
			for t in units_on_board("player"):
				t.heal(1)
			_log("%s：额外全体恢复 1 点生命" % card.display_name)
		"suppress":
			if target != null:
				target.add_buff(Buff.make("suppressed", 1, 1))
				_log("%s：额外压制%s" % [card.display_name, target.display_name])
		_:
			pass
	# 召唤类可以一次叫多个（旁白的注脚 = 2 个积木小人）
	var n := int(e.get("count", 1))
	if str(e.get("kind", "")) == "summon" and n > 1:
		for i in range(n - 1):
			var again := _summon_token(src, e.get("unit", {}))
			if again == null:
				break
			_log("%s：又召唤了%s" % [card.display_name, again.display_name])
	return true


## 我方打出一张指令卡时，扫描敌方（以及任何挂着 on_enemy_order 的单位）触发特效。
## 「谁的视野里我打了指令」= 敌方单位的 on_enemy_order 全部触发。
func _dispatch_enemy_order_hooks() -> void:
	for u in units_on_board("enemy"):
		_dispatch_effects(u, EffectEngine.TRIGGER_ON_ENEMY_ORDER)


func compute_damage(base_power: int, element: String, target: Unit) -> Dictionary:
	var d := Damage.compute(base_power,element,target,reaction_table)
	if not d.get("immune",false):
		d["damage"] = max(0,int(d["damage"]-stat_of(target,"defense")))
	return d


func stat_of(unit:Unit, stat:String) -> int:
	var res:int = 0
	if stat == "attack":
		res = unit.attack
	elif stat == "defense":
		res = 0 
	for b in unit.buffs:
		var status:Dictionary = status_table.get_status(b.kind)
		for e in status.get("effects",[]):
			if str(e.get("kind","")) != "stat_mod" || str(e.get("stat","")) != stat:
				continue
			var timing := str(e.get("timing",""))
			if timing != "" and timing !="passive":
				continue
			res += int(round(float(e.get("value",0.0)))) * b.stacks
	# 场地（type=field）的 passive 光环：全体友军 stat_mod。
	if unit.owner != "":
		res += _field_stat_bonus(unit.owner, stat)
	# 常态特效的属性加成（§45.4.2：加在既有 buff 循环之后，defense 仍按上面的 0 起算）
	res += effect_engine.stat_bonus(board, unit, stat)
	# 重嶂（璃月专属）：受伤 -1（那半在 Unit.take_damage 里）。
	# 「攻击 +1」那半实测把璃月顶到 60%+ 平均胜率 —— 减伤本身就换来「多站一回合、多打一次」，
	# 再叠攻击等于同一层资源算两遍。只留减伤。
	if stat == "attack" and false:
		res += unit.bulwark_bonus()
	# 至冬「制式装备」：全军同兵科加成（走槽而不是走单个单位）。
	# 体系作战（同兵科 ≥2 → +1/+1）是至冬专属国情，别国不白给。
	if unit.owner != "" and str(nation_id.get(unit.owner, "")) == "snezhnaya":
		res += _doctrine_bonus(unit.owner, unit.unit_class, stat)
	if unit.owner != "":
		res += _equip_stat_bonus(unit.owner, unit.unit_class, stat)
	# 纳塔「夜魂」：承接/传递时直接 +1 攻（夜魂本身记在 Unit.nightsoul）。
	if stat == "attack":
		res += unit.nightsoul
	# 关键词的属性加成（羁绊 / 山地 / 钳击 / 固守），与特效分开算：
	# 关键词是「卡面上印着的那行字」，特效是「abilities 里挂的」。混在一起调平衡会互相看不见。
	res += _keyword_stat_bonus(unit, stat)
	return res


## 至冬「制式装备」加成：看槽里有没有同兵科的装备。
func _equip_stat_bonus(owner: String, unit_class: String, stat: String) -> int:
	var res := 0
	for e in equips.get(owner, []):
		if str(e.get("unit_class", "")) != unit_class:
			continue
		res += int(e.get(str(stat), 0))
	return res


## 装上/卸下一件制式装备（槽满 2 就拒绝，返回 false）。AI 与指令卡共用。
func add_equip(owner: String, spec: Dictionary) -> bool:
	var slot: Array = equips.get(owner, [])
	if slot.size() >= EQUIP_SLOTS:
		_log("%s的制式装备槽已满" % ("我方" if owner == "player" else "敌方"))
		return false
	slot.append(spec.duplicate(true))
	equips[owner] = slot
	_log("%s装上了「%s」（全体%s +%d攻/+%d防）" % [
		"我方" if owner == "player" else "敌方", str(spec.get("name", "")),
		str(spec.get("unit_class", "")), int(spec.get("attack", 0)), int(spec.get("defense", 0))])
	charge_event(owner, "equip")
	return true


## 体系作战（至冬）：场上同兵科友军 ≥2 个时，全体该兵科 +1 攻 +1 防。
## 这是 bond（羁绊，单体 +N 攻）的全军版 —— 单体看「有几个同类」，这里看「够不够成编」。
func _doctrine_bonus(owner: String, unit_class: String, stat: String) -> int:
	if unit_class == "":
		return 0
	var same := 0
	for u in units_on_board(owner):
		if u != null and u.hp > 0 and u.unit_class == unit_class:
			same += 1
	# 门槛从 2 提到 3：至冬单位 23 个步兵，>=2 等于「几乎全场 +1/+1」，
	# 实测七国矩阵里至冬平均 74.6%（最高的一个），是这套机制给过头了。
	if same < 3:
		return 0
	# 只加攻击不加防御：体系作战是「打法」，不该顺带把线焊死。
	if stat != "attack":
		return 0
	return 1


## 关键词给的减伤：重甲 N 级 + 己方在场的「集团军旗」光环。
func _keyword_damage_reduction(unit: Unit) -> int:
	if unit == null:
		return 0
	var red := unit.heavy_armor_level()
	# 光环式减伤：己方场上任何单位带 aura_armor 类特效时由 effect_engine 算，
	# 这里只管关键词本身（重甲）。上限 3 与 KARDS 一致。
	return mini(3, red)


## 关键词给的属性加成。只有 attack/defense 两类，别的 stat 直接 0。
func _keyword_stat_bonus(unit: Unit, stat: String) -> int:
	if unit == null:
		return 0
	var res := 0
	if stat == "attack":
		# 羁绊：己方每有另一个同兵科单位在场，+1（上限 3）
		if unit.is_bond():
			var same := 0
			for u in units_on_board(unit.owner):
				if u != unit and u.unit_class == unit.unit_class:
					same += 1
			res += mini(3, same)
		# 山地：在前线时 +2
		if unit.is_alpine():
			var pos: Array = board.position_of(unit)
			if not pos.is_empty() and str(pos[0]) == "front":
				res += 2
		# 钳击：同线左右两侧都有友军时 +2
		if unit.is_pincer():
			# 钳击要「左右各有一个友军」——左右按图上顺序算，
			# 所以取该线有序列表里它前后各一个（不是座位 ±1）。
			var line := str(board.position_of(unit)[0]) if not board.position_of(unit).is_empty() else ""
			if line != "":
				var list := board.ordered_units_in(line)
				var idx := list.find(unit)
				if idx > 0 and idx + 1 < list.size():
					var lft: Unit = list[idx - 1]
					var rgt: Unit = list[idx + 1]
					if lft.owner == unit.owner and rgt.owner == unit.owner:
						res += 2
		# 站位奖励（蒙德专属）：己方场上带 alpine / pincer 的单位 ≥3 个时全体 +1，
		# ≥5 个时 +2。这是用户点名的「钳击/山地够多应当具有奖励机制」。
		var stance := 0
		for u in units_on_board(unit.owner):
			if u != null and u.hp > 0 and (u.is_alpine() or u.is_pincer()):
				stance += 1
		# 【门槛为什么这么低】AI 不会主动摆位，要求 4~5 个 alpine/pincer 在场
		# 等于这套机制在 AI 手里永远不触发（实测蒙德因此只有 28% 平均）。
		# 玩家手摆时本来就能靠站位吃更多，门槛低一点不会让玩家变无敌。
		if stance >= 3:
			res += 2
		elif stance >= 1:
			res += 1
	elif stat == "defense":
		# 固守：防御 +2（它同时也被禁止移动）
		if unit.is_entrenched():
			res += 2
	return res


## 给目标挂上 incoming 元素。规则见 docs/element-reactions-v3.md §3：
##   1. NONE 不处理；2. 免疫该元素不处理；3. 按槽创建顺序找第一个能反应的槽；
##   4. 有反应 → 结算 status 效果 + 旧槽扣 consume（≤0 移除）+ 残留量入新槽；
##   5. 无反应 → 同元素叠加 / 否则新槽；6. 风、岩只参与反应、自身不附着。
## 反应里的 4 种效果全部在这里结算（§8 已知缺口第 1 条已补）：
##   status → 挂 Buff；damage → 打给**被击中的目标**；
##   shield / heal → 给**施加元素的一方**（source，结晶盾是给攻击者/施法者的）。
## source 缺省 null 时盾与治疗回落到 target（既有测试直接调本函数，不传 source）。
## **共存型反应（consume == 0）每回合每目标只结算一次 effects**，见 coexist_settled 的注释；
## 但被拦下的重复反应仍然照常扣 consume（0，等于没扣），所以共存状态不受影响。
func _apply_aura(target: Unit, element: String, amount: float, source: Unit = null) -> void:
	if target == null or element == Element.NONE:
		return
	if target.is_immune(element):
		return
	var idx := Damage.find_reaction_slot(element, target, reaction_table)
	var residual: float = amount
	if idx >= 0:
		var other := str(target.auras[idx].get("element", Element.NONE))
		var act := reaction_table.get_reaction(element, other)
		var owner_of_effect: Unit = target if source == null else source
		var consume := float(act.get("consume", 0.0))
		var reaction_name := str(act.get("name", "?"))
		# 共存型（consume == 0）每回合每目标只结算一次 effects —— 见 coexist_settled 的注释。
		# 消耗型（consume > 0）靠吃掉附着自我限制，不受此限。
		var body := true
		if consume <= 0.0:
			var key := target.get_instance_id()
			var done: Array = coexist_settled.get(key, [])
			if done.has(reaction_name):
				body = false
				_log("%s已在本回合结算过，不再重复生效" % reaction_name)
			else:
				done = done.duplicate()
				done.append(reaction_name)
				coexist_settled[key] = done
		if body:
			for e in act.get("effects", []):
				match str(e.get("kind", "")):
					"status":
						target.add_buff(Buff.make(str(e.get("id", "")), int(e.get("duration", 0))))
					"damage":
						# 剧变反应的额外伤害（v4：全部是固定值，没有倍率）。
						# scope 缺省 → 打在被击中的目标身上；"standby" → 打目标所在支援线的**其它**单位
						# （七圣召唤的「对备战角色各 1 点」在我们这里就是同线其它单位；不含目标自己、不含总部）。
						var extra := int(round(float(e.get("value", 0.0))))
						if extra > 0:
							if str(e.get("scope", "")) == "standby":
								_damage_standby(target, extra, reaction_name)
							else:
								var real: int = target.take_damage(extra)
								_log("%s反应追加%d点伤害" % [reaction_name, real])
					"shield":
						var amt := int(round(float(e.get("value", 0.0))))
						if amt > 0:
							owner_of_effect.shield += amt
							_log("%s反应给%s%+d护盾" % [reaction_name, owner_of_effect.display_name, amt])
					"heal":
						var hv := int(round(float(e.get("value", 0.0))))
						if hv > 0:
							owner_of_effect.heal(hv)
							_log("%s反应为%s回复%d点生命" % [reaction_name, owner_of_effect.display_name, hv])
					_:
						pass
		var left := float(target.auras[idx].get("amount", 0.0)) - consume
		if left <= 0.0:
			target.auras.remove_at(idx)
		else:
			target.auras[idx]["amount"] = left
		residual = amount - consume
	if residual <= 0.0:
		return
	if element == Element.WIND or element == Element.GEO:
		return
	target.add_or_refresh_aura(element, residual, Element.aura_duration(element, residual))


## 支援线穿透伤害（v4 七圣召唤表）：打「被击中目标所在支援线」的其它单位。
## 七圣召唤里叫「对备战角色各 1 点」，我们的战场是三条线 —— 前线单位被打时，
## 同线其它单位就是它的「备战角色」。不含目标自己、不含总部（总部不吃这种扩散伤害）。
## 穿透 = 不吃 Unit.shield、不吃 Heavy Armor 减伤；也不挂元素、不触发连锁反应。
func _damage_standby(hit_unit: Unit, amount: int, reaction_name: String) -> void:
	var pos := board.position_of(hit_unit)
	if pos.is_empty():
		# 不在棋盘上（M1 木桩路径）→ 没有备战区可言，只打目标自己
		hit_unit.take_damage(amount)
		_log("%s反应追加%d点伤害" % [reaction_name, amount])
		return
	var total := 0
	var names: Array[String] = []
	for u in board.units_in(str(pos[0])):
		if u == null or u == hit_unit or u.is_hq:
			continue
		if u.owner != hit_unit.owner:
			continue
		u.hp = max(0, u.hp - amount)
		total += amount
		names.append(u.display_name)
	if total > 0:
		_log("%s波及%s，各%d点穿透伤害" % [reaction_name, "、".join(names), amount])
	else:
		_log("%s反应未波及其它单位" % reaction_name)
	# 被打死的侍从要清场（和 attack_unit 的处理保持一致）
	for u in board.units_in(str(pos[0])):
		if u != null and not u.is_hq and u.hp <= 0 and u != hit_unit:
			_remove_unit(u)
			_log("%s退场" % u.display_name)


func move_unit(unit: Unit, to_line: String, to_index: int) -> bool:
	var pos := board.position_of(unit)
	if pos.is_empty() or pos[0] != _line_of(unit.owner) or to_line != "front":
		return false
	if not unit.can_move():
		return false
	if board.unit_at(to_line, to_index) != null:      # 目标格空，自己判
		return false
	var fee = unit.operation_cost
	if _energy_of(unit.owner) < fee:                                   # 能量够
		return false
	for u in board.units_in("front"):
		if u != null and u.owner != unit.owner:
			return false
	_spend(unit.owner,fee)
	if not board.move(_line_of(unit.owner), pos[1], "front", to_index):
		_gain(unit.owner,fee)                                  # 兜底回滚（理论上不会走到）
		return false
	unit.has_moved = true                              # ← 只有真成功了才标记
	# 烟幕是「藏起来」不是「无敌」：一动就暴露（用户 2026-12-06 定稿的 KARDS 语义）
	if unit.smoke:
		unit.break_smoke()
		_log("%s移动，烟幕消散" % unit.display_name)
	_log("%s移动到%s" % [unit.display_name, _line_label(to_line)])
	charge_event(unit.owner, "move_front")
	# 移动进前线 → 派发 on_enter_front（§45.4.2）
	if to_line == "front":
		_dispatch_on_enter_front(unit)
	# 警戒：敌方单位移动到它的射程内就挨一发（KARDS Overwatch）
	_dispatch_overwatch(unit)
	return true


## 警戒：某个单位刚移动完，检查「对面那些有警戒的」能不能打到它。
## 射程判定复用 _line_span_to（相邻线，或空军），另外要求有警戒的一方还有能量付出
## 警戒的代价 —— KARDS 里警戒是免费的反击，所以这里不扣能量、不计行动。
func _dispatch_overwatch(mover: Unit) -> void:
	if mover == null or mover.hp <= 0:
		return
	var pos := board.position_of(mover)
	if pos.is_empty():
		return
	for u in units_on_board(_opposite(mover.owner)):
		if u.is_hq or u.hp <= 0 or not u.is_overwatch():
			continue
		if not u.can_attack():
			continue                      # 自己已经动过/被打残，就不能再警戒
		var upos := board.position_of(u)
		if upos.is_empty():
			continue
		# 射程：同线（它就在旁边）或相邻线都算；空军无条件。
		# 不能直接用 _line_span_to —— 那个只认「相邻线」，同线返回 false，
		# 而警戒最常见的场景恰恰是「对手也推进到前线、和我同一条线」。
		var d := absi(Board.LINES.find(str(upos[0])) - Board.LINES.find(str(pos[0])))
		# 射程与普通攻击一致：炮兵和空军都能任意线警戒（不然"警戒炮兵"就是死词条）。
		if d > 1 and not (u.is_air() or u.is_artillery()):
			continue
		var hit := compute_damage(2, str(u.element), mover)
		var dealt := mover.take_damage(int(hit["damage"]))
		_log("%s的警戒：对%s造成%d点伤害" % [u.display_name, mover.display_name, dealt])
		if mover.hp <= 0:
			_dispatch_effects(mover, EffectEngine.TRIGGER_ON_DESTROYED, {}, true)
			_remove_unit(mover)
			return



## 战线 id → 战报里用的中文名。
## 战报是给玩家看的，「丘丘岩盔王移动到front 0」这种半中半英的日志读起来像 bug。
func _line_label(line: String) -> String:
	match line:
		"enemy_support":
			return "敌方支援阵线"
		"front":
			return "前线"
		"player_support":
			return "我方支援阵线"
	return line

## 派发「移动进前线」触发式特效。
## 注意只有**移动**算，从手牌部部署到支援线不算（豹式坦克的改动就是为这个）。
## 统一的特效派发入口（§45 的 trigger 全走这里）。
##
## 为什么做成一个通用函数而不是每个 trigger 抄一遍：
## 触发时机只决定「谁在什么时候触发」，效果种类（kind）的结算逻辑是一样的。
## 抄六份的结果一定是六份之间有细微不一致（比如某份忘了记日志）。
## extra 用来传「这次触发作用到谁」——目前只有 on_attack 需要（fury 打本次目标）。
func _dispatch_effects(src: Unit, trigger: String, extra: Dictionary = {},
		allow_dead: bool = false) -> void:
	# 【为什么需要 allow_dead】
	# 绝大多数触发都要求「源还活着」（死单位不该再出手）。
	# 但 on_destroyed 恰恰是在 hp 已经归零之后才调用的 —— 原来的
	# `if src.hp <= 0: return` 把每一个 on_destroyed 调用点全部掐死，
	# 于是「阵亡时 XXX」整条链路 100% 失效（优菈的全体 4 伤永不触发）。
	# 所以给 on_destroyed 开一个 allow_dead 通道，只在搬运伤口的时机用。
	if src == null:
		return
	if src.hp <= 0 and not allow_dead:
		return
	for e in effect_engine.effects_with_trigger(src, trigger):
		if not effect_engine.can_fire_once(src, e):
			continue
		var fired := _apply_effect_on_targets(src, e, extra)
		if fired:
			effect_engine.mark_fired_once(src, e)


## 把一条特效作用到它 scope 指向的目标上。返回是否真的结算了（写日志也算）。
## 单体特效没指定目标时挑一个「最合理」的目标，保证效果真的会发生。
## 为什么需要：部署/攻击触发的特效是自动结算的，没有人点目标；
## 若直接返回空集合，效果就静默消失了（重云部署打不出伤害）。
func _auto_target(src: Unit, scope: String) -> Unit:
	var want_enemy := scope == "enemy_unit"
	var pool := units_on_board(_opposite(src.owner) if want_enemy else src.owner)
	var best: Unit = null
	for u in pool:
		if u == null or u.hp <= 0 or u.is_hq:
			continue
		if best == null:
			best = u
			continue
		if want_enemy:
			# 敌方：优先能打死的，其次血最少的
			if u.hp < best.hp:
				best = u
		else:
			# 友方：优先伤得最重的
			if (u.max_hp - u.hp) > (best.max_hp - best.hp):
				best = u
	if best == null:
		# 敌方没有单位时允许砸总部（直伤类部署效果的唯一出口）
		if want_enemy:
			return _opposite_hq(src.owner)
	return best


## 单体 scope 但 extra 里没有目标 → 补一个自动目标。会原地修改 extra。
func _fill_target(src: Unit, scope: String, extra: Dictionary) -> void:
	if not (scope in ["enemy_unit", "friendly_unit", "ally_unit"]):
		return
	if extra.get("target") is Unit:
		return
	# 玩家在 UI 里指的目标优先于自动目标（指向性指令「松手即选中」）。
	# 只在 owner 与 scope 匹配时采纳，不匹配仍走自动 —— 防止指错阵营的脏数据。
	var pt = extra.get("_player_target")
	if pt is Unit:
		var want_enemy: bool = scope == "enemy_unit"
		var side_ok: bool = (pt as Unit).owner != src.owner if want_enemy else (pt as Unit).owner == src.owner
		if side_ok and (pt as Unit).hp > 0:
			extra["target"] = pt
			return
	var t := _auto_target(src, scope)
	if t != null:
		extra["target"] = t


func _apply_effect_on_targets(src: Unit, e: Dictionary, extra: Dictionary, caption: String = "") -> bool:
	# 一条特效 = 主效果 + 若干「追加效果」(e["also"])。
	# 七圣的很多技能是两段的（造成伤害并治疗自己 / 全体治疗并召唤），
	# 与其为每种组合新增 kind，不如让特效自己带一串追加项。
	_fill_target(src, str(e.get("scope", "")), extra)
	var ok := _apply_one_effect(src, e, extra, caption)
	# 【also 的两种形状】多数特效写成 Array，但 rc1 / rc3 写成了单个 Dictionary。
	# 原来 `var also: Array = e.get("also", [])` 直接把 Dictionary 判成类型不符、静默丢弃，
	# 于是「获得 1 点指挥点，并抽 1 张牌」的第二段永远不发生。
	var also_raw = e.get("also", [])
	var also: Array = []
	if typeof(also_raw) == TYPE_ARRAY:
		also = also_raw
	elif typeof(also_raw) == TYPE_DICTIONARY:
		also = [also_raw]
	for sub in also:
		if typeof(sub) != TYPE_DICTIONARY:
			continue
		var se: Dictionary = (sub as Dictionary).duplicate()
		if not se.has("scope"):
			se["scope"] = str(e.get("scope", ""))
		if not se.has("id"):
			se["id"] = str(e.get("id", ""))
		# 追加项通常只写 kind/value，没有 name —— 但战报模板是「%s的「%s」生效」，
		# 少一个 name 就会打出「黑蛇骑士的「」生效」这种半截话（截图里看到过）。
		if not se.has("name"):
			se["name"] = str(e.get("name", ""))
		var sub_extra: Dictionary = extra.duplicate()
		_fill_target(src, str(se.get("scope", "")), sub_extra)
		_apply_one_effect(src, se, sub_extra, caption)
	return ok


## 结算一条特效本身（不处理 also）。外部统一走 _apply_effect_on_targets。
func _apply_one_effect(src: Unit, e: Dictionary, extra: Dictionary, caption: String = "") -> bool:
	var kind := str(e.get("kind", ""))
	# 指令卡没有「施法单位」，借总部的 owner 结算；日志要显示卡名而不是总部名。
	var who_name: String = caption if caption != "" else src.display_name
	var value := int(e.get("value", 0))
	var scope := str(e.get("scope", ""))
	var foe := _opposite(src.owner)
	var who := "我方" if src.owner == "player" else "敌方"
	match kind:
		"draw":
			_draw_into(src.owner, value)
			_log("%s的「%s」生效：%s抽 %d 张牌" % [who_name, str(e.get("name", "")), who, value])
			return true
		"deny_draw":
			# scope == "self" 是「自断外通」（稻妻锁国令：我方下个回合少抽 1 张），
			# 缺省 scope 是「断对手抽」（反情报类）。两者语义相反，不能混。
			var blocked_side := src.owner if scope == "self" else foe
			draw_blocked[blocked_side] = int(draw_blocked.get(blocked_side, 0)) + value
			_log("%s的「%s」生效：%s下回合不抽牌" % [who_name, str(e.get("name", "")),
				"我方" if blocked_side == "player" else "敌方"])
			return true
		"add_card":
			var cid := str(e.get("card_id", ""))
			var proto := _card_by_id(cid)
			if proto == null:
				return false
			_hand_of(src.owner).append(proto)
			_log("%s的「%s」生效：%s获得 1 张卡" % [who_name, str(e.get("name", "")), who])
			return true
		"no_counter":
			# 本回合内该单位发起的下一次攻击不会被反击（KARDS 震慑的一次性版本）。
			# 原来和 reduce_damage 挤在同一分支、恒 return false —— 挂了这个 kind
			# 的特效就静默失效（卡打得出去但什么也没发生）。
			# 注意这是**全局分支**（不在目标循环里），所以要自己取目标集合。
			var nc_holders := _effect_targets(src, scope, extra)
			if nc_holders.is_empty() and scope == "self":
				nc_holders = [src]
			for h in nc_holders:
				if h == null or h.hp <= 0:
					continue
				(h as Unit).add_buff(Buff.make("no_counter", maxi(1, int(e.get("duration", 1))), 1))
				_log("%s的「%s」让%s的下次攻击不会被反击" % [
					who_name, str(e.get("name", "")), (h as Unit).display_name])
			return not nc_holders.is_empty()
		"forbid_move":
			# 不能移动（实验性场力发生装置的「重力锁定」）。Unit.can_move() 会查这个 buff。
			var fm_holders := _effect_targets(src, scope, extra)
			for h in fm_holders:
				if h == null or h.hp <= 0:
					continue
				(h as Unit).add_buff(Buff.make("forbid_move", maxi(1, int(e.get("duration", 1))), 1))
				_log("%s的「%s」让%s无法移动（%d 回合）" % [
					who_name, str(e.get("name", "")), (h as Unit).display_name,
					maxi(1, int(e.get("duration", 1)))])
			return not fm_holders.is_empty()
		"reduce_damage":
			# 常驻类：由 stat_of / damage_reduction / no_counter / can_move 查询，不在这里结算。
			#
			# 【但指令卡是例外】"本回合受到的伤害 -N" 这种是一次性效果：
			# 卡打出就要立刻生效，不能指望玩家身上本来就挂着光环。
			# 判据：e 带 order:true 或 scope 是具体单位（不是 all_friendly 光环）。
			# 做法：给目标挂 1 回合的临时减伤 buff（status "guard_up"），
			# effect_engine.damage_reduction 会把它算进去。
			# 光环型（adjacent_friendly / all_friendly）是常驻减伤，由
			# effect_engine.damage_reduction 查询，不走一次性 buff；但战报必须留一行，
			# 否则玩家看到的是「打了等于没打」的卡（全量单位审计 tank 的装甲掩护抓到）。
			if scope in ["adjacent_friendly", "all_friendly"]:
				var any_near := false
				for h in _effect_targets(src, scope, extra):
					if h != null and h.hp > 0 and not h.is_hq:
						any_near = true
						break
				_log("%s的「%s」生效（常驻光环：%s受伤 -%d）" % [
					who_name, str(e.get("name", "")),
					"相邻友军" if scope == "adjacent_friendly" else "全体友军", maxi(1, value)])
				return true
			if bool(e.get("order", false)) or scope in ["friendly_unit", "ally_unit", "self"]:
				var hold: int = maxi(1, int(e.get("duration", 1)))
				var holders := _effect_targets(src, scope, extra)
				# 光环型（adjacent_friendly / all_friendly）不在上面那条 if 里 —— 它们是
				# 常驻减伤，由 effect_engine.damage_reduction 查询，不需要一次性 buff。
				# 但**战报必须留一行**，否则玩家看到的是一张「打了等于没打」的卡
				# （全量单位审计 tank 的「装甲掩护」就是这么被抓到的）。
				if holders.is_empty():
					_log("%s的「%s」生效（常驻光环，无相邻友军时也持续）" % [
						who_name, str(e.get("name", ""))])
					return true
				for t in holders:
					if t == null or t.hp <= 0 or t.is_hq:
						continue
					t.add_buff(Buff.make("guard_up", hold, maxi(1, value)))
					_log("%s的「%s」让%s本回合受伤 -%d" % [
						who_name, str(e.get("name", "")), t.display_name, maxi(1, value)])
				return not holders.is_empty()
			return false
		"ramp":
			_gain(src.owner, value)
			_log("%s的「%s」生效：获得 %d 点指挥点" % [who_name, str(e.get("name", "")), value])
			return true
		"mill":
			var foe_owner := _opposite(src.owner)
			for i in range(maxi(1, value)):
				var dk: Array = _deck_of(foe_owner)
				if dk.is_empty():
					break
				var thrown: Card = dk.pop_back()
				_discard_of(foe_owner).append(thrown)
			_log("%s的「%s」生效：对手弃 %d 张牌库顶的牌" % [who_name, str(e.get("name", "")), value])
			return true
		"insight":
			insight[src.owner] = int(insight.get(src.owner, 0)) + 1
			akasha_rare[src.owner] = true
			_log("%s的「%s」生效：本回合指令 -1 费，下次虚空调取必出稀有" % [who_name, str(e.get("name", ""))])
			return true
		"swap_hand":
			# 蒙德的「手牌置换」：弃 1 抽 1。手牌空就什么都不做，不报错。
			if _hand_of(src.owner).is_empty():
				return false
			_discard_cheapest(src.owner)
			_draw_into(src.owner, 1)
			_log("%s的「%s」生效：置换 1 张手牌" % [who_name, str(e.get("name", ""))])
			charge_event(src.owner, "swap_hand")
			return true
		"tutor_type":
			return _tutor_type(src.owner, str(e.get("card_type", "unit")), str(e.get("name", "")))
		"akasha":
			return _akasha_pull(src.owner, str(e.get("name", "")))
		"tutor_high":
			return _tutor_high_cost(src.owner, str(e.get("name", "")))
		"resurrect":
			return _resurrect_one(src.owner, str(e.get("name", "")))
		"summon":
			var spec: Dictionary = e.get("unit", {})
			var summoned := _summon_token(src, spec)
			if summoned == null:
				return false
			_log("%s的「%s」召唤了%s" % [who_name, str(e.get("name", "")), summoned.display_name])
			return true
		"equip":
			# 至冬「制式装备」：不是给单个单位，是给全军同兵科加一个槽（走全局分支，
			# 因为 scope=self 时 src 是总部，而总部在目标循环里会被跳过）。
			return add_equip(src.owner, {
				"id": str(e.get("id", "")),
				"name": str(e.get("name", "")),
				"unit_class": str(e.get("unit_class", "infantry")),
				"attack": int(e.get("equip_attack", 1)),
				"defense": int(e.get("equip_defense", 0)),
			})
		"intel_pick":
			# 至冬「先遣情报」：看对手手牌 2 张，弃其中 1 张。
			# 玩家没有"选哪张"的交互，所以固定弃最贵的 —— 情报的意义是拆关键牌。
			var foe_hand: Array = _hand_of(foe)
			if foe_hand.is_empty():
				_log("%s的「%s」：对手没有手牌" % [who_name, str(e.get("name", ""))])
				return false
			var shown: Array = []
			for i in range(mini(2, foe_hand.size())):
				shown.append((foe_hand[i] as Card).display_name)
			var pick: Card = foe_hand[0]
			for c2 in foe_hand:
				if int(c2.cost) > int(pick.cost):
					pick = c2
			foe_hand.erase(pick)
			_discard_of(foe).append(pick)
			_note_discard(foe)
			_log("%s的「%s」：看到对手手牌 %s，弃掉「%s」" % [
				who_name, str(e.get("name", "")), "、".join(shown), pick.display_name])
			charge_event(src.owner, "intel")
			return true
	var targets := _effect_targets(src, scope, extra)
	if targets.is_empty():
		return false
	for t in targets:
		if t == null or t.hp <= 0:
			continue
		match kind:
			"damage":
				# 【2026-12-08 修】原来这里直接 `t.take_damage(value)`，三个后果：
				#   1. 特效伤害完全绕过减伤 —— 重甲 / 铁壁 / 场地减伤 / 「受到伤害减 N」
				#      这些被动只挂在 attack_unit 上，被指令卡或技能打中一点不减；
				#   2. element 字段被无视 —— 数据里 sk_g002 凯亚「3 点冰元素伤害」
				#      打出去既不挂冰、也不触发融化/冻结/超导，玩家看到的就是「说是冰伤却没反应」；
				#   3. 不派发 on_damaged —— 胡桃「受到伤害后 +2 攻」被技能打中永不触发。
				# 统一走 _effect_damage 一处结算，三条一起修好。
				_effect_damage(t, value, str(e.get("element", "")), src, str(e.get("name", "")), who_name)
			"heal":
				t.heal(value)
				_log("%s的「%s」为%s恢复 %d 点生命" % [who_name, str(e.get("name", "")), t.display_name, value])
			"shield":
				t.shield += value
				_log("%s的「%s」为%s添加 %d 点护盾" % [who_name, str(e.get("name", "")), t.display_name, value])
			"stat_mod":
				if str(e.get("stat", "")) == "attack":
					t.attack += value
				var vd := int(e.get("value_defense", 0))
				if vd > 0:
					t.max_hp += vd
					t.hp += vd
				_log("%s的「%s」强化了%s" % [who_name, str(e.get("name", "")), t.display_name])
			"suppress":
				# 压制 = 下回合不能行动（挂 action 时机的 disable，回合开始的 _settle_status 会 block_actions）
				t.add_buff(Buff.make("suppressed", 1, 1))
				_log("%s的「%s」压制了%s" % [who_name, str(e.get("name", "")), t.display_name])
			"bounce":
				# 【逼退规则（用户定稿）】
				#   · 目标是前线单位 → 退回它自己的支援阵线；支援阵线已满 → 退回所有者手牌
				#   · 目标是支援阵线单位 → 直接退回所有者手牌
				var bpos: Array = board.position_of(t)
				if bpos.is_empty():
					continue
				var back_line := _line_of(t.owner)
				var on_front := str(bpos[0]) == "front"
				var slit := board.first_empty_unit_slot(back_line)
				if on_front and slit != -1:
					board.move(str(bpos[0]), int(bpos[1]), back_line, slit)
					t.has_moved = false
					t.block_actions()
					_log("%s的「%s」把%s逼退回支援阵线" % [who_name, str(e.get("name", "")), t.display_name])
				else:
					# 支援阵线已满（或本来就在支援阵线）→ 回手牌
					var back_card := _card_by_id(str(t.id))
					if back_card == null:
						# 找不到原型（召唤物 / 测试造的单位）：用单位自身字段造一张，
						# 保证「回手牌」这条规则对任何单位都成立，而不是静默变成离场。
						back_card = Card.from_dict({
							"id": t.id, "name": t.display_name, "type": "unit",
							"cost": t.operation_cost, "attack": t.attack,
							"defense": t.max_hp, "element": t.element,
							"unit_class": t.unit_class, "keywords": t.keywords,
							"abilities": t.abilities, "count": 1,
						})
					_remove_unit(t)
					if _hand_of(t.owner).size() < MAX_HAND:
						_hand_of(t.owner).append(back_card)
						_log("%s的「%s」把%s退回手牌" % [who_name, str(e.get("name", "")), t.display_name])
					else:
						_log("%s的「%s」把%s逼退了（手牌已满，直接离场）" % [who_name, str(e.get("name", "")), t.display_name])
			"splash":
				# 穿透伤害：七圣的「对所有后台角色造成 N 点穿透伤害」。
				# 打到目标所在线的其它单位（不含目标自己、不含总部、不吃护盾）。
				var svalue := int(e.get("value", 1))
				var sname := str(e.get("name", ""))
				var starget: Unit = extra.get("target")
				if starget != null and starget is Unit:
					_damage_standby(starget, svalue, sname)
				else:
					for t2 in _effect_targets(src, "all_enemy", {}):
						if t2 != null and t2.hp > 0 and not t2.is_hq:
							_damage_standby(t2, svalue, sname)
				_log("%s的「%s」对同阵线的其它单位造成 %d 点穿透伤害" % [who_name, sname, svalue])
			"bulwark":
				if t.is_hq:
					continue
				var before_bw: int = t.bulwark
				t.bulwark = mini(2, t.bulwark + maxi(1, value))
				_log("%s的「%s」给%s重嶂（%d 层）" % [who_name, str(e.get("name", "")), t.display_name, t.bulwark])
				if t.bulwark == before_bw:
					_log("%s的重嶂已满" % t.display_name)
			"seal":
				if t.is_hq:
					continue
				t.add_buff(Buff.make("sealed", maxi(1, value), 1))
				_log("%s的「%s」封印了%s（%d 回合）" % [who_name, str(e.get("name", "")), t.display_name, maxi(1, value)])
				charge_event(src.owner, "seal_enemy")
			"advocate":
				t.advocate += maxi(1, value)
				_log("%s的「%s」为%s添加辩护（抵挡 %d 次伤害）" % [who_name, str(e.get("name", "")), t.display_name, t.advocate])
				charge_event(src.owner, "advocate")
			"nightsoul":
				# 纳塔「夜魂承接/传递」：给单位挂 1 点夜魂（+1 攻，阵亡还 1 魂火）。
				# 上限 2 点，防止把魂火全堆成一个免疫级大哥。
				if t.is_hq or t.nightsoul >= 2:
					continue
				t.nightsoul += maxi(1, value)
				_log("%s的「%s」把夜魂传给%s（夜魂 %d）" % [
					who_name, str(e.get("name", "")), t.display_name, t.nightsoul])
				charge_event(src.owner, "nightsoul")
			"drain":
				# 汲取（愚人众债务处理人 / 深渊使徒）：打出伤害并按实际伤害回血。
				var dn: int = _effect_damage(t, value, str(e.get("element", "")), src,
					str(e.get("name", "")), who_name)
				if dn > 0 and not src.is_hq:
					src.heal(dn)
					_log("%s汲取了 %d 点生命" % [who_name, dn])
			"taunt":
				# 守域（丘丘岩盔王 / 盾兵）：挂 N 回合的强制仇恨。
				# 数值就是回合数；AI 从此优先打它。
				t.taunt = maxi(1, value)
				_log("%s的「%s」立起守域（%d 回合）" % [who_name, str(e.get("name", "")), t.display_name, t.taunt])
			"element_shift":
				# 染色（温迪 / 万叶 / 砂糖）：把友军的攻击元素改成指定元素。
				var want := str(e.get("element", ""))
				if want == "" or Element.display_name(want) == "":
					continue
				var old_el: String = t.element
				t.element = want
				_log("%s的「%s」把%s的攻击染成%s（原 %s）" % [
					who_name, str(e.get("name", "")), t.display_name,
					Element.display_name(want), Element.display_name(old_el)])
			"aura_drain":
				# 元素汲取（无相之水 / 水形幻人）：抽走对方全部附着，每槽换 2 点护盾。
				var drained: int = (t.auras as Array).size()
				if drained <= 0:
					_log("%s的「%s」没有抽到%s身上的元素" % [who_name, str(e.get("name", "")), t.display_name])
					continue
				t.auras.clear()
				var gain_sh := drained * maxi(1, value)
				src.shield += gain_sh
				_log("%s的「%s」抽走%s的 %d 槽附着，自身获得 %d 护盾" % [
					who_name, str(e.get("name", "")), t.display_name, drained, gain_sh])
			"chain":
				# 连锁（无相之雷 / 雷电将军）：打中后，同元素附着的其它敌人各受 N-1 点。
				_effect_damage(t, value, str(e.get("element", "")), src,
					str(e.get("name", "")), who_name)
				var t_el := ""
				for a in (t.auras as Array):
					if typeof(a) == TYPE_DICTIONARY:
						t_el = str(a.get("element", ""))
						break
				if t_el != "":
					var splash_v := maxi(1, value - 1)
					var hit_any := false
					for other in units_on_board(_opposite(src.owner)):
						if other == null or other == t or other.hp <= 0 or other.is_hq:
							continue
						var has_same := false
						for a2 in (other.auras as Array):
							if typeof(a2) == TYPE_DICTIONARY and str(a2.get("element", "")) == t_el:
								has_same = true
								break
						if has_same:
							_effect_damage(other, splash_v, "", src, str(e.get("name", "")), who_name)
							hit_any = true
					if hit_any:
						_log("%s的「%s」引发%s连锁" % [who_name, str(e.get("name", "")),
							Element.display_name(t_el)])
			"mirror":
				# 镜像（藏镜仕女）：复制对手上一张打出的指令卡进我方手牌，费用归 0。
				if _last_order_card.is_empty():
					_log("%s的「%s」没有可复制的东西" % [who_name, str(e.get("name", ""))])
					continue
				if _hand_of(src.owner).size() >= MAX_HAND:
					_log("%s的「%s」失败：手牌已满" % [who_name, str(e.get("name", ""))])
					continue
				var copy: Card = Card.from_dict((_last_order_card as Dictionary).duplicate())
				copy.cost = 0
				_hand_of(src.owner).append(copy)
				_log("%s的「%s」复制了「%s」（费用 0）" % [
					who_name, str(e.get("name", "")), copy.display_name])
			"steal_buff":
				# 夺取（藏镜仕女 / 盗宝团）：把对方 1 个增益搬到自己身上。
				if t.buffs.is_empty():
					_log("%s的「%s」没偷到%s的增益" % [who_name, str(e.get("name", "")), t.display_name])
					continue
				var stolen: Buff = t.buffs.pop_back()
				src.add_buff(stolen)
				_log("%s的「%s」偷走了%s的「%s」" % [
					who_name, str(e.get("name", "")), t.display_name, str(stolen.kind)])
			"purge":
				# 净化（温迪 / 琴 / 白术）：清掉对方的增益与附着。
				var purged_b: int = t.buffs.size()
				var purged_a: int = (t.auras as Array).size()
				t.buffs.clear()
				t.auras.clear()
				t.smoke = false
				_log("%s的「%s」净化了%s（%d 个增益、%d 槽附着）" % [
					who_name, str(e.get("name", "")), t.display_name, purged_b, purged_a])
			"siphon":
				# 抽能（无相之雷 / 雷萤术士）：敌方 -N 指挥点，我方 +N。
				var loss := mini(maxi(0, _energy_of(t.owner)), maxi(1, value))
				if loss <= 0:
					continue
				_spend(t.owner, loss)
				_gain(src.owner, loss)
				_log("%s的「%s」抽走%s %d 点指挥点" % [
					who_name, str(e.get("name", "")), t.display_name, loss])
			"reflect":
				# 镜反（藏镜仕女 / 北斗）：本回合下一次受到的伤害原样奉还。
				t.reflect = maxi(1, value)
				t.reflect_used = false
				_log("%s的「%s」架起镜反" % [who_name, str(e.get("name", "")), t.display_name])
			"push_back":
				# 爆裂击退（可莉 / 烟绯 / 超载）：伤害 + 若在前线则逼回支援线。
				_effect_damage(t, value, str(e.get("element", "")), src, str(e.get("name", "")), who_name)
				var pb : Array = board.position_of(t)
				if not pb.is_empty() and str(pb[0]) == "front" and t.hp > 0 and not t.is_hq:
					var back := board.first_empty_unit_slot(_line_of(t.owner))
					if back != -1:
						board.move(str(pb[0]), int(pb[1]), _line_of(t.owner), back)
						t.block_actions()
						_log("%s的「%s」把%s炸回支援阵线" % [who_name, str(e.get("name", "")), t.display_name])
			"blood_pact":
				# 血契（胡桃 / 魈）：自身失血换友军攻击力。self 失去 N 点，目标 +2N。
				if src.is_hq or src.hp <= maxi(1, value):
					continue
				src.hp -= maxi(1, value)
				t.attack += maxi(1, value) * 2
				_log("%s的「%s」以 %d 点生命为代价，令%s攻击力 +%d" % [
					who_name, str(e.get("name", "")), maxi(1, value), t.display_name, maxi(1, value) * 2])
			"mark":
				t.marked = maxi(1, value)
				_log("%s的「%s」对%s立案" % [who_name, str(e.get("name", "")), t.display_name])
			"verdict":
				if t.is_hq:
					continue
				if t.marked <= 0:
					_log("%s的「%s」无法定罪%s（未立案）" % [who_name, str(e.get("name", "")), t.display_name])
					continue
				t.hp = maxi(0, t.hp - maxi(1, value))
				_log("%s的「%s」定罪%s，造成 %d 点伤害（无视护盾）" % [who_name, str(e.get("name", "")), t.display_name, maxi(1, value)])
			"sacrifice":
				if t.is_hq or t.owner != src.owner:
					continue
				# 献祭自己人：直接消灭，抽牌与国情值在下面统一给
				t.hp = 0
				_log("%s的「%s」献祭了%s" % [who_name, str(e.get("name", "")), t.display_name])
				charge_event(src.owner, "sacrifice", maxi(1, value))
				_draw_into(src.owner, 2)
			"recall":
				# 蒙德的「回手」：把友军收回手牌。再部署时 on_deploy 会重放一次 —— 这是 A 套的核心。
				if t.is_hq:
					continue
				if _hand_of(t.owner).size() >= MAX_HAND:
					_log("%s的「%s」失败：手牌已满" % [who_name, str(e.get("name", ""))])
					continue
				# 与 recall_unit（玩家动作）共用同一套结算，防止两处行为漂移。
				if _recall_to_hand(t):
					_log("%s的「%s」把%s收回手牌" % [who_name, str(e.get("name", "")), t.display_name])
			"smoke":
				if t.is_hq:
					continue
				t.set_smoke(true)
				_log("%s的「%s」让%s进入烟幕" % [who_name, str(e.get("name", "")), t.display_name])
			"reset_action":
				t.reset_actions()
				_log("%s的「%s」让%s重新蓄势" % [who_name, str(e.get("name", "")), t.display_name])
			"execute":
				# 处决：只看当前攻击力（不含 buff），够小就直接消灭
				if t.is_hq:
					continue
				if t.attack > value:
					_log("%s的「%s」无法处决%s（攻击力 %d 太高）" % [
						who_name, str(e.get("name", "")), t.display_name, t.attack])
					continue
				t.hp = 0
				_log("%s的「%s」消灭了%s" % [who_name, str(e.get("name", "")), t.display_name])
			_:
				pass
		# 被特效打死的单位要清场，否则棋盘上会留一个 hp<=0 的幽灵格
		if t.hp <= 0 and not t.is_hq:
			_dispatch_effects(t, EffectEngine.TRIGGER_ON_DESTROYED, {}, true)
			_remove_unit(t)
			_log("%s退场" % t.display_name)
	return true


## 虚空调取（须弥 A 套）：弃 1 张手牌 → 从「知识池」随机拿 1 张。
## 池子是**公开的**（用户拍板），所以这里用的是固定白名单，而不是"整个卡池"：
## 公开的意义在于玩家能算概率，如果池子是全部 700 张，公示了也没法规划。
## 池子定义在 data/tables/akasha_pool.json（id 数组），改池子不用改代码。
## 对手上一张打出的指令卡（镜像 mirror 复制用）。空字典 = 还没有人打过。
var _last_order_card: Dictionary = {}
## 正在结算的这张指令卡（"弃 1 张手牌"类效果必须跳过它，
## 否则会出现「卡把自己弃了、然后又被追加一次弃牌堆」→ 弃牌堆 +2 的怪象）。
var _playing_card: Card = null


const AKASHA_POOL_PATH := "res://data/tables/akasha_pool.json"
var _akasha_pool: Array = []


func akasha_pool() -> Array:
	if _akasha_pool.is_empty():
		var data := DataLoader.load_json(AKASHA_POOL_PATH)
		_akasha_pool = data.get("cards", [])
	return _akasha_pool


## 弃掉一张手牌（优先弃最便宜的，AI 与自动结算都用这个）。
func _discard_cheapest(owner: String) -> Card:
	var h := _hand_of(owner)
	# 跳过正在结算的这张卡本身：它不是「手牌里的另一张」。
	var pool: Array = []
	for c in h:
		if c == _playing_card:
			continue
		pool.append(c)
	if pool.is_empty():
		return null
	var worst: Card = pool[0]
	for c in pool:
		if c.cost < worst.cost:
			worst = c
	h.erase(worst)
	_discard_of(owner).append(worst)
	_note_discard(owner)
	_log("%s弃掉%s" % ["我方" if owner == "player" else "敌方", worst.display_name])
	return worst


## 虚空调取：弃 1 → 随机得 1。「禁忌知识」用 akasha_rare 标记保证必出稀有。
func _akasha_pull(owner: String, caption: String) -> bool:
	var pool := akasha_pool()
	if pool.is_empty():
		return false
	if _hand_of(owner).is_empty():
		return false
	_discard_cheapest(owner)
	var rare := []
	var common := []
	for entry in pool:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		if bool(entry.get("rare", false)):
			rare.append(entry)
		else:
			common.append(entry)
	var bucket: Array = rare if (bool(akasha_rare[owner]) and not rare.is_empty()) else pool
	var pick: Dictionary = bucket[rng.randi_range(0, bucket.size() - 1)]
	akasha_rare[owner] = false
	var card := _card_by_id(str(pick.get("id", "")))
	if card == null:
		return false
	_hand_of(owner).append(card)
	_log("%s的「%s」从知识池调取到「%s」" % ["我方" if owner == "player" else "敌方", caption, card.display_name])
	charge_event(owner, "akasha")
	return true


## 三奉行（稻妻）：从牌库里定向检索一张指定类型的卡（unit / order / field）。
## 与 tutor_high 的差别：那个按「费用最高」挑，这个按「类型」挑 ——
## 三奉行各自管一摊（天领=单位、勘定=指令、社奉行=场地），这是制度化的检索。
func _tutor_type(owner: String, card_type: String, caption: String) -> bool:
	var dk := _deck_of(owner)
	var idx := -1
	for i in range(dk.size()):
		if str((dk[i] as Card).type) == card_type:
			idx = i
			break
	if idx < 0:
		_log("%s的「%s」没找到%s类卡" % ["我方" if owner == "player" else "敌方",
			caption, card_type])
		return false
	var got: Card = dk[idx]
	dk.remove_at(idx)
	if _hand_of(owner).size() < MAX_HAND:
		_hand_of(owner).append(got)
		_log("%s的「%s」检索到「%s」" % ["我方" if owner == "player" else "敌方", caption, got.display_name])
	else:
		_discard_of(owner).append(got)
		_log("%s的「%s」检索到「%s」但手牌已满，进弃牌堆" % ["我方" if owner == "player" else "敌方", caption, got.display_name])
	return true


## 因论推演：弃 1 → 定向抽**费用最高**的那张（防关键卡沉底）。
func _tutor_high_cost(owner: String, caption: String) -> bool:
	if _hand_of(owner).is_empty():
		_log("%s的「%s」没有可弃的手牌" % ["我方" if owner == "player" else "敌方", caption])
		return true
	_discard_cheapest(owner)
	var dk := _deck_of(owner)
	if dk.is_empty():
		return false
	var best: Card = dk[0]
	for c in dk:
		if c.cost > best.cost:
			best = c
	dk.erase(best)
	if _hand_of(owner).size() < MAX_HAND:
		_hand_of(owner).append(best)
	else:
		_discard_of(owner).append(best)
	_log("%s的「%s」定向抽到「%s」" % ["我方" if owner == "player" else "敌方", caption, best.display_name])
	return true


## 还魂诗：把一个本场阵亡的友军以 1 血**部署**到己方支援线。
## 用户定稿：这里是「部署」不是「加入」—— 所以会派发 on_deploy、会占位、会吃召唤失调。
func _resurrect_one(owner: String, caption: String) -> bool:
	if grave.is_empty():
		_log("%s的「%s」没有可复活的单位" % ["我方" if owner == "player" else "敌方", caption])
		return true
	var idx := -1
	for i in range(grave.size() - 1, -1, -1):
		if str(grave[i].get("owner", "")) == owner:
			idx = i
			break
	if idx < 0:
		_log("%s的「%s」没有可复活的单位" % ["我方" if owner == "player" else "敌方", caption])
		return true
	var slot := board.first_empty_unit_slot(_line_of(owner))
	if slot == -1:
		_log("%s的「%s」失败：支援线已满" % ["我方" if owner == "player" else "敌方", caption])
		return true
	var spec: Dictionary = grave[idx].get("card", {})
	grave.remove_at(idx)
	var nu := Unit.from_dict({
		"id": str(spec.get("id", "")),
		"name": str(spec.get("name", "")),
		"hp": 1,
		"attack": int(spec.get("attack", 0)),
		"element": str(spec.get("element", Element.NONE)),
		"owner": owner,
		"operation_cost": int(spec.get("operation_cost", 1)),
		"keywords": spec.get("keywords", []),
		"abilities": spec.get("abilities", []),
		"unit_class": str(spec.get("unit_class", "infantry")),
	})
	# 1 血复活：max_hp 也跟着压到 1，否则下一次治疗会把它回满
	nu.max_hp = 1
	nu.hp = 1
	nu.bulwark_enabled = str(nation_id.get(owner, "")) == "liyue"
	# 用户定稿：还魂诗是「部署」—— 吃 blitz、吃部署特效，但否则吃召唤失调。
	if nu.is_blitz():
		nu.reset_actions()
	else:
		nu.block_actions()
	board.place(nu, _line_of(owner), slot)
	_log("%s的「%s」让%s以 1 点生命归来" % ["我方" if owner == "player" else "敌方", caption, nu.display_name])
	_dispatch_effects(nu, EffectEngine.TRIGGER_ON_DEPLOY)
	return true


## 召唤一个衍生物到我方支援阵线（满了就放弃）。返回召唤出来的 Unit 或 null。
func _summon_token(src: Unit, spec: Dictionary) -> Unit:
	var line := _line_of(src.owner)
	var slot := board.first_empty_unit_slot(line)
	if slot == -1:
		return null
	var u := Unit.from_dict({
		"id": str(spec.get("id", "token")),
		"name": str(spec.get("name", "援军")),
		"hp": int(spec.get("hp", 1)),
		"attack": int(spec.get("attack", 1)),
		"owner": src.owner,
		"operation_cost": 1,
		"element": "none",
		"unit_class": "infantry",
	})
	u.block_actions()
	if not board.place(u, line, slot):
		return null
	return u


## 按 scope 解析出这次特效要作用到哪些单位（都相对于 src.owner）。
func _effect_targets(src: Unit, scope: String, extra: Dictionary) -> Array:
	var out: Array = []
	var own := src.owner
	match scope:
		"self":
			out.append(src)
		"adjacent_friendly":
			var pos: Array = board.position_of(src)
			if not pos.is_empty():
				for u in board.units_in(str(pos[0])):
					if u == null or u == src or u.owner != own:
						continue
					var p2: Array = board.position_of(u)
					if not p2.is_empty() and absi(int(p2[1]) - int(pos[1])) == 1:
						out.append(u)
		"all_friendly":
			out = units_on_board(own)
		"all_enemy":
			out = units_on_board(_opposite(own))
		"enemy_unit":
			var et = extra.get("target")
			if et is Unit and et.owner == _opposite(own):
				out.append(et)
			# 没有明确目标时**绝不**回落成全体 —— 那会把「打 1 个」变成「打所有」。
			# 调用方（_apply_effect_on_targets）会先补一个自动目标再进来。
		"friendly_unit", "ally_unit":
			var ft = extra.get("target")
			if ft is Unit and ft.owner == own:
				out.append(ft)
		"enemy_hq":
			out.append(_opposite_hq(own))
		"friendly_hq":
			out.append(_hq_of(own))
	return out


func _dispatch_on_enter_front(unit: Unit) -> void:
	if unit == null or unit.hp <= 0:
		return
	for e in effect_engine.effects_with_trigger(unit, EffectEngine.TRIGGER_ON_ENTER_FRONT):
		if not effect_engine.can_fire_once(unit, e):
			continue
		match str(e.get("kind", "")):
			"deny_draw":
				# scope=all_enemy：对手被断抽 N 次
				var foe := _opposite(unit.owner)
				draw_blocked[foe] = int(draw_blocked.get(foe, 0)) + int(e.get("value", 1))
				_log("%s的「%s」生效：%s下回合不抽牌" % [unit.display_name, str(e.get("name", "")), "敌方" if foe == "enemy" else "我方"])
			"damage":
				var scope := str(e.get("scope", ""))
				if scope == "enemy_hq":
					var hq := _opposite_hq(unit.owner)
					var dealt := hq.take_damage(int(e.get("value", 0)))
					_log("%s的「%s」生效：%s总部受到%d伤害" % [unit.display_name, str(e.get("name", "")), "敌方" if unit.owner == "player" else "我方", dealt])
				elif scope == "enemy_unit":
					pass
			_:
				pass
		effect_engine.mark_fired_once(unit, e)


func attack_unit(attacker: Unit, target: Unit) -> bool:
	var at = board.position_of(attacker)
	var tar = board.position_of(target)
	if at.is_empty() or tar.is_empty() or not attacker.can_attack():
		return false
	if not _line_span_to(attacker,at[0],tar[0]):
		return false
	if _energy_of(attacker.owner) < attacker.operation_cost or attacker.owner == target.owner:
		return false
	if _is_guarded(target) and not attacker.ignores_guard(): return false
	if attacker.is_bomber() and board.has_fighter(tar[0]) and not target.is_fighter(): return false
	# 烟幕（用户 2026-12-06 定稿的 KARDS 语义）：单位带 smoke 标记时不能被攻击，
	# 但**指令卡照样能指向它**，而且它一旦攻击 / 放技能 / 移动就自己掉烟幕。
	# 标记存在 Unit.smoke（不是 keywords），因为它是会被消耗的状态而不是卡面词条。
	# 穿烟（pierce_smoke）：锁国令的专属解 —— 只有带这个词条的单位能打烟幕中的单位。
	if target.smoke and not attacker.has_keyword("pierce_smoke"): return false
	# 隐蔽：不能被主动选为目标（KARDS Covert）
	if target.is_covert() and not attacker.ignores_target(): return false
	# 【守域 taunt】敌方场上只要有守域单位，就不能越过它去打别人（含总部）。
	# 这是新特效「守域」的唯一强制点：数据侧只负责给 taunt 赋值，
	# 拦截统一放在这里，否则 AI / 玩家 / 反击三条路径各写一遍必然漂移。
	if attacker.owner != target.owner and not target.has_taunt():
		for l in Board.LINES:
			for guard_u in board.units_in(l):
				if guard_u.owner != target.owner or guard_u.is_hq or guard_u.hp <= 0:
					continue
				if guard_u.has_taunt():
					_log("%s的守域拦住了这次攻击（必须先解决%s）" % [guard_u.display_name, guard_u.display_name])
					return false
	_spend(attacker.owner,attacker.operation_cost)
	# 攻击也暴露位置：掉烟幕（用户定稿）
	if attacker.smoke:
		attacker.break_smoke()
		_log("%s攻击，烟幕消散" % attacker.display_name)
	# 狂怒可以攻击两次，所以这里累加而不是置 true；其余单位第二次也进不来（can_attack 挡住）
	attacker.has_attacked = true
	attacker.attack_count += 1
	# 老兵：首次出手后攻防各 +1（KARDS Veteran）
	if attacker.is_veteran() and not attacker.has_fired("kw_veteran"):
		attacker.fired_effects.append("kw_veteran")
		attacker.attack += 1
		attacker.max_hp += 1
		attacker.hp += 1
		_log("%s晋升为老兵（攻防 +1）" % attacker.display_name)
	# on_attack：只派发「号令」这类全局增益；fury 改成 passive（见 effects.json），
	# 所以这里不会出现「攻击时对自己造成伤害」这种荒唐结算。
	_dispatch_effects(attacker, EffectEngine.TRIGGER_ON_ATTACK, {"target": target})
	var dam:Dictionary = compute_damage(stat_of(attacker,"attack"),attacker.element,target)
	# 减伤只在这里生效，不进 compute_damage —— compute_damage 是纯公式，
	# 被 AI 评分 / 预览 / 指令卡共用；塞进去会让指令卡也吃 Heavy Armor（§45.4.2 约定 3）。
	if not dam.get("immune", false):
		var red := effect_engine.damage_reduction(target) + _keyword_damage_reduction(target) \
			+ _field_damage_reduction(target.owner)
		if red > 0:
			dam["damage"] = max(0, int(dam["damage"]) - red)
	# 伏击：被攻击的单位先来一下（KARDS Ambush），每场战斗一次
	if target.is_ambush() and not target.has_fired("kw_ambush"):
		target.fired_effects.append("kw_ambush")
		var amb: int = attacker.take_damage(maxi(1, stat_of(target, "attack")))
		_log("%s伏击，先对%s造成%d点伤害" % [target.display_name, attacker.display_name, amb])
		if attacker.hp <= 0:
			_dispatch_effects(attacker, EffectEngine.TRIGGER_ON_DESTROYED, {}, true)
			_remove_unit(attacker)
			_log("%s退场" % attacker.display_name)
			return true
	# 反制牌「休庭」：敌方单位攻击我方总部 → 该次攻击取消、攻击者本回合不能行动。
	if target.is_hq and attacker.owner != "player":
		if _fire_counters("player", "enemy_attack_hq", {"target": attacker, "unit": attacker}):
			attacker.block_actions()
			_log("这次攻击被反制取消了")
			return true
	# 【镜反 reflect】本回合第一次挨打时，把这一下的伤害原样交给攻击者。
	# 放在 take_damage 之前判、之后结算：被反的伤害不能再被别人镜反（reflect_used 只算一次）。
	if target.reflect > 0 and not target.reflect_used and int(dam["damage"]) > 0:
		target.reflect_used = true
		target.reflect -= 1
		var bounce: int = attacker.take_damage(int(dam["damage"]))
		_log("%s的镜反把 %d 点伤害还给%s" % [target.display_name, bounce, attacker.display_name])
		if attacker.hp <= 0:
			_dispatch_effects(attacker, EffectEngine.TRIGGER_ON_DESTROYED, {}, true)
			_remove_unit(attacker)
			_log("%s退场" % attacker.display_name)
			return true
	var disc:int = target.take_damage(dam["damage"])
	if not dam["immune"]:
		_log("%s攻击%s,造成%d%s元素伤害"%[attacker.display_name,target.display_name,disc,Element.display_name(attacker.element)])
		_apply_aura(target,attacker.element,1.0,attacker)
	else : _log("%s攻击%s,伤害被免疫"%[attacker.display_name,target.display_name])
	if disc > 0:
		_note_damaged(target, disc)
		_dispatch_effects(target, EffectEngine.TRIGGER_ON_DAMAGED, {"target": attacker})
	if target.is_hq:
		return true
	if not no_counter(attacker,target) and not attacker.no_counter_once():
		var hurt:Dictionary = compute_damage(stat_of(target,"attack"),target.element,attacker)
		var rdisc:int = attacker.take_damage(hurt["damage"])
		if not hurt["immune"]:
			_log("%s攻击%s,造成%d%s元素伤害"%[target.display_name,attacker.display_name,rdisc,Element.display_name(target.element)])
			_apply_aura(attacker,target.element,1.0,target)
		else : _log("%s攻击%s,伤害被免疫"%[target.display_name,attacker.display_name])
		if rdisc > 0:
			_note_damaged(attacker, rdisc)
			_dispatch_effects(attacker, EffectEngine.TRIGGER_ON_DAMAGED, {"target": target})
		if attacker.hp <= 0:
			_dispatch_effects(attacker, EffectEngine.TRIGGER_ON_DESTROYED, {}, true)
			_remove_unit(attacker)
			_log("%s退场"%attacker.display_name)
	if target.hp <= 0:
		_dispatch_effects(target, EffectEngine.TRIGGER_ON_DESTROYED, {}, true)
		# 回收：阵亡时抽 1 张（KARDS Salvage）
		if target.is_salvage():
			_draw_into(target.owner, 1)
			_log("%s的回收生效：抽 1 张牌" % target.display_name)
		_remove_unit(target)
		_log("%s退场"%target.display_name)
	return true


## 特效/指令造成的伤害的唯一结算口（2026-12-08）。
##
## 与 attack_unit 的区别只在于「谁打过来的」：减伤、护盾、重嶂、受击派发、
## 元素附着**全部一致**。之前特效伤害自己调 take_damage，于是减伤和元素像两套世界。
##
## 参数：
##   t        挨打的人
##   value    面板伤害（减伤前）
##   element  元素 id（空串 / "none" 表示物理）
##   src      伤害来源（可能为 null：场地 / 反应追加还没有具体单位）
##   e_name   特效名（进日志）
##   who_name 施法者显示名（进日志）
func _effect_damage(t: Unit, value: int, element: String, src: Unit,
		e_name: String, who_name: String) -> int:
	if t == null or t.hp <= 0 or value <= 0:
		return 0
	# 减伤三件套与 attack_unit:3026 保持完全一致，改一处必须同步另一处。
	var red := 0
	if not t.is_hq:
		red = effect_engine.damage_reduction(t) + _keyword_damage_reduction(t) \
			+ _field_damage_reduction(t.owner)
	var applied: int = maxi(0, value - red)
	var dealt: int = t.take_damage(applied)
	if red > 0 and applied >= 0:
		_log("%s的减伤抵消了 %d 点" % [t.display_name, mini(red, value)])
	_log("%s的「%s」对%s造成 %d 点伤害" % [who_name, e_name, t.display_name, dealt])
	# 元素伤害要挂附着 —— 否则「冰元素伤害」永远不反应。
	if element != "" and element != Element.NONE and t.hp > 0:
		_apply_aura(t, element, 1.0, src)
	if dealt > 0:
		_note_damaged(t, dealt)
	# 受击触发：被打中且还活着才派发（死了走 on_destroyed）。
	# 深度上限防「受击 → 打回去 → 再受击」的无限递归。
	if t.hp > 0 and _damaged_depth < 8:
		_damaged_depth += 1
		_dispatch_effects(t, EffectEngine.TRIGGER_ON_DAMAGED, {"target": src})
		_damaged_depth -= 1
	return dealt


## 受击派发递归深度（_effect_damage 用）。
var _damaged_depth: int = 0


## 记录「一个单位挨了实战伤害但还活着」——璃月「守约」国情值 + 重嶂战报都挂这里。
## 只统计活着的情况：死了的走 _remove_unit_impl（那边记 ally_death）。
func _note_damaged(u: Unit, dealt: int) -> void:
	if u == null or dealt <= 0:
		return
	if u.is_hq:
		return
	# 重嶂是 Unit.take_damage 里自动涨的，这里只负责把「拿到了」说给玩家看。
	if u.bulwark_gained:
		u.bulwark_gained = false
		_log("%s的「重嶂」凝聚成形（%d 层：受伤 -%d、攻击 +%d）" % [
			u.display_name, u.bulwark, u.bulwark_bonus(), u.bulwark_bonus()])
	if u.hp > 0:
		charge_event(u.owner, "survive")


## 记一次「弃牌」并推进须弥「每弃 2 张 +1 知识」。
func _note_discard(owner: String) -> void:
	discard_count[owner] = int(discard_count.get(owner, 0)) + 1
	if int(discard_count[owner]) % 2 == 0:
		charge_event(owner, "discard2")


## 记一次「抽牌」并推进须弥「每抽 2 张 +1 知识」。
func _note_draw(owner: String, n: int) -> void:
	for i in range(maxi(0, n)):
		draw_count[owner] = int(draw_count.get(owner, 0)) + 1
		if int(draw_count[owner]) % 2 == 0:
			charge_event(owner, "draw2")


func _draw_into(owner:String, n: int) -> void:
	if _turn_of(owner) == 1 && first_move == owner:
		return
	# 断抽（§45.4.2 约定 1）：整次抽牌作废，不是少抽 N 张。
	# 放在最前面，所以连「抽空牌库吃疲劳」也不发生 —— 断抽是完全跳过这一次抽牌。
	if int(draw_blocked.get(owner, 0)) > 0:
		draw_blocked[owner] = int(draw_blocked.get(owner, 0)) - 1
		_log("%s被断抽，本次不抽牌" % ("我方" if owner == "player" else "敌方"))
		return
	for i in range(n):
		if _deck_of(owner).is_empty():
			_hq_of(owner).hp = max(0,_hq_of(owner).hp-_fatigue_add(owner))
			continue
		if _hand_of(owner).size() < MAX_HAND:
			_hand_of(owner).append(_deck_of(owner).front())
		else :_discard_of(owner).append(_deck_of(owner).front())
		_deck_of(owner).pop_front()


func _enemy_names() -> String:
	var names:Array[String] = []
	for e in enemies:
		names.append(e.display_name)
	return "、".join(names)


## 单位离场（唯一出口）。除了从棋盘拿走，还要做两件记账，否则各种"阵亡时"机制都无处落脚：
##   1. 进墓地（还魂诗要按「本场阵亡的友军」复活，所以必须留一张原型卡）
##   2. 国情值「友军阵亡」事件（纳塔靠它攒魂火）
## 所有 core 内部移除单位的地方都必须走这里，不要直接 board.remove。
func _remove_unit(u: Unit) -> void:
	if u == null:
		return
	_remove_unit_impl(u)
	board.remove(u)


func _remove_unit_impl(u: Unit) -> void:
	if u.hp > 0:
		return
	if u.is_hq:
		return
	var proto := _card_by_id(str(u.id))
	var spec: Dictionary
	if proto != null:
		spec = {
			"id": proto.id, "name": proto.display_name, "type": "unit",
			"cost": proto.cost, "attack": proto.attack, "defense": proto.defense,
			"element": proto.element, "unit_class": proto.unit_class,
			"keywords": proto.keywords.duplicate(), "abilities": proto.abilities.duplicate(),
			"operation_cost": proto.operation_cost, "count": 1,
		}
	else:
		spec = {
			"id": u.id, "name": u.display_name, "type": "unit",
			"cost": u.operation_cost, "attack": u.base_attack if u.base_attack > 0 else u.attack,
			"defense": u.max_hp, "element": u.element, "unit_class": u.unit_class,
			"keywords": u.keywords.duplicate(), "abilities": u.abilities.duplicate(),
			"operation_cost": u.operation_cost, "count": 1,
		}
	grave.append({"owner": u.owner, "card": spec, "name": u.display_name})
	# 纳塔「夜魂」：承接了夜魂的单位阵亡，魂火回到总部（剧情里是"魂归圣火"）。
	if u.nightsoul > 0:
		_log("%s阵亡，夜魂归火（魂火 +%d）" % [u.display_name, u.nightsoul])
		charge_event(u.owner, "nightsoul_return", u.nightsoul)
	charge_event(u.owner, "ally_death")


func _log(line: String) -> void:
	log_lines.append(line)
	print(line)
	
func _line_of(owner:String) -> String:
	return "player_support" if owner == "player" else "enemy_support"

func _energy_of(owner:String) -> int:
	return energy if owner == "player" else enemy_energy

func _spend(owner:String, n:int) -> void:
	if owner == "player":
		energy -= n
	else :
		enemy_energy -= n

func _gain(owner:String, n:int) -> void:
	# 【必须封顶】KARDS 的 Kredit 上限是 12；之前这里只加不夹，
	# 靠「多张 ramp 卡叠起来」能攒到 13 以上（fuzz 540 局抓到 1 次），
	# 于是 UI 的 0~12 假设失效、平衡模拟里玩家能一次性甩出超出设计上限的牌。
	if owner == "player":
		energy = mini(KREDIT_CAP, energy + n)
	else:
		enemy_energy = mini(KREDIT_CAP, enemy_energy + n)

func _hand_of(owner:String) -> Array[Card]:
	return hand if owner == "player" else enemy_hand


func _discard_of(owner:String) -> Array[Card]:
	return discard if owner == "player" else enemy_discard


func _deck_of(owner:String) -> Array[Card]:
	return deck if owner == "player" else enemy_deck


func _support_of(owner:String) -> String:
	return "enemy_support" if owner == "enemy" else "player_support"


func _opposite(owner:String) -> String:
	return "player" if owner == "enemy" else "enemy"


func _opposite_hq(owner:String) -> Unit:
	return board.PLAYER_HQ if owner == "enemy" else board.ENEMY_HQ


func _hq_of(owner:String) -> Unit:
	return board.PLAYER_HQ if owner == "player" else board.ENEMY_HQ


func _fatigue_add(owner:String) -> int:
	if owner == "player":
		fatigue_cnt+=1
		return fatigue_cnt
	else: 
		enemy_fatigue_cnt+=1
		return enemy_fatigue_cnt


func _settle_status(owner:String) -> void:
	for l in Board.LINES:
		for u in board.units_in(l):
			if u.owner != owner || u.is_hq:
				continue
			for b in u.buffs:
				var status = status_table.get_status(b.kind)
				for e in status.get("effects",[]):
					match e["kind"]:
						"dot":
							if e.get("timing","") == "turn_start":
								var dot := u.take_damage(int(floor(e.get("value",0.0) * b.stacks)))
								_log("%s受到%d点dot伤害"%[u.display_name,dot])
								if u.hp <= 0 && not u.is_hq:
									_remove_unit(u)
						"disable":
							if e.get("timing","") == "action":
								u.block_actions()
								_log("%s冻结"%u.display_name)
						_:
							pass
			u.tick_buffs()
			if u.is_alive():
				var expired := u.tick_auras()
				for el in expired:
					_log("%s的%s附着结束" % [u.display_name, Element.display_name(el)])


func _mulligan_of(owner:String) -> bool:
	return mulligan_used if owner == "player" else enemy_mulligan_used


func _turn_of(owner:String) -> int:
	return turn if owner == "player" else enemy_turns_taken


func mulligan(owner: String, cards: Array) -> bool:
	if opening_phase == false || _mulligan_of(owner) == true || cards.is_empty():
		return false
	for c in cards:
		if not c in _hand_of(owner):
			return false
	var siz:int = cards.size()
	for c in cards: 
		_hand_of(owner).erase(c)
		_deck_of(owner).append(c)
	shuffle(_deck_of(owner))
	_draw_into(owner,siz)
	if owner == "player": mulligan_used = true
	else: enemy_mulligan_used = true
	return true


func shuffle(dck:Array[Card]) -> void:
	for i in range(dck.size()-1,0,-1):
		var j:int =rng.randi_range(0,i)
		var tmp = dck[i]
		dck[i] = dck[j]
		dck[j] = tmp


func _is_guarded(target:Unit) -> bool:
	if target == null: return false
	if target.is_guard(): return false
	var tmp = board.position_of(target)
	if tmp.is_empty(): return false
	# 「保护相邻」按图上顺序判定：战场上紧凑居中，屏幕挨着就是相邻。
	for u in board.units_in(str(tmp[0])):
		if u == null or u == target:
			continue
		if u.is_guard() and board.are_adjacent(u, target):
			return true
	return false


func no_counter(attacker:Unit, target:Unit) -> bool:
	if attacker.is_bomber() and not target.is_fighter():
		return true
	if attacker.is_artillery():
		return true
	if attacker.is_shock():
		return true      # 震慑：被它打的单位不反击（KARDS Shock）
	if target.is_bomber():
		return true
	return false


## 射程判定：能不能从 from 线打到 to 线。
##
## 【KARDS 规则】三种兵科能"跨线"：
##   · 空军（战斗机 / 轰炸机）：可以打任意线；
##   · **炮兵：可以打任意线**（原文 "Artillery can attack enemies on any line"，
##     即"可以攻击前线和支援战线的敌人"）—— 攻击时不受反击。
##   · 步兵 / 坦克：只能打**相邻线**（支援线 ⇄ 前线），不能支援线直接打支援线。
##
## 2026-12-06 修：原来这里只放行空军，炮兵被当成步兵 ——
## 支援线的炮兵打不到敌方支援线，等于把炮兵最核心的"远程"特性砍掉了。
## 用户点名的例子（"炮兵不能跨线射击"）就是这个 bug。
func _line_span_to(attacker:Unit, from:String, to:String) -> bool:
	if attacker == null:
		return false
	if abs(Board.LINES.find(from)-Board.LINES.find(to)) == 1:
		return true
	# 炮兵与空军可以越线（炮兵是"任何线"，空军也是"任何线"）
	if attacker.is_air() or attacker.is_artillery():
		return true
	return false


func _ai_attack_targets(owner:String) -> Array[Unit]:
	var out:Array[Unit] = []
	var fst:Array[Unit] = []
	var sec:Array[Unit] = []
	# 【总部不排第一】原来把敌方总部放在候选第一位，AI 一有机会就冲脸，
	# 打不死也照打 —— 等于每个回合白送一次攻击。现在只有「这一下能打死」
	# 才把总部放前面，否则先处理场上单位。
	# 【守域优先】敌方只要有守域单位，AI 必须先把目标指向它 —— 否则 AI 会一直
	# 试图打总部而被 attack_unit 全部拒绝，一个回合空转（玩家看到的就是「AI 不动了」）。
	var taunts: Array[Unit] = []
	for l in Board.LINES:
		for u in board.units_in(l):
			if u.owner == _opposite(owner) and not u.is_hq and u.hp > 0 and u.has_taunt():
				taunts.append(u)
	if not taunts.is_empty():
		return taunts
	var ehq := _opposite_hq(owner)
	if ehq != null and ehq.hp > 0:
		out.append(ehq)
	for l in Board.LINES:
		for u in board.units_in(l):
			if u == _opposite_hq(owner):continue
			if u.owner == _opposite(owner):
				if u.is_guard():
					sec.append(u)
				elif not _is_guarded(u):
					fst.append(u)
	for u in fst:out.append(u)
	for u in sec:out.append(u)
	# 【总部什么时候该打】纯「能打死才打」会让快攻牌组永远赢不了
	# （实测：低费蒙德对任何国家都只有 15%，回合数拖到 21+），
	# 但「一有机会就冲脸」又会让 AI 白送攻击、被护卫反杀。
	# 折中成四条：
	#   1. 这一下能打死 → 打；
	#   2. 对面场上没有可打单位 → 只能打总部；
	#   3. 我方场上单位比对面多 ≥2（换血换得过）→ 打总部施压；
	#   4. 敌方总部血量 ≤ 40% → 收尾。
	if ehq != null and ehq.hp > 0:
		var reach := 0
		for u2 in units_on_board(owner):
			if u2 != null and u2.hp > 0 and not u2.has_attacked:
				reach += maxi(0, stat_of(u2, "attack"))
		# 只数**非总部**单位：总部白占一个名额，会把「对面就剩 1 个兵」
		# 算成「对面有 2 个单位」→ 快攻永远不冲脸（实测蒙德 28% 平均胜率）。
		var my_n := 0
		for u3 in units_on_board(owner):
			if u3 != null and not u3.is_hq:
				my_n += 1
		var foe_n := 0
		for u3 in units_on_board(_opposite(owner)):
			if u3 != null and not u3.is_hq:
				foe_n += 1
		var max_hp := maxi(1, ehq.max_hp)
		var push := reach >= ehq.hp \
			or fst.is_empty() and sec.is_empty() \
			or my_n >= foe_n + 2 \
			or float(ehq.hp) <= 0.4 * float(max_hp) \
			or foe_n <= 1
		out.erase(ehq)
		if push:
			out.insert(0, ehq)
		else:
			out.append(ehq)
	return out


func _ai_attack(unit:Unit, owner:String) -> bool:
	if unit == null: return false
	if unit.owner != owner: return false
	if _energy_of(owner) < unit.operation_cost: return false
	if unit.has_attacked: return false
	var at:Array = board.position_of(unit)
	var avai:Array[Unit] = _ai_attack_targets(owner)
	if avai.is_empty(): return false
	for u in avai:
		var to:Array = board.position_of(u)
		if _line_span_to(unit,at[0],to[0]):
			if attack_unit(unit,u):
				return true
	return false
