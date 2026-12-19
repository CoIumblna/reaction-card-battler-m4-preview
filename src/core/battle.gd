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
## 国情值 0~max_charge（默认 6）。
## 【2026-12-13 用户定稿：国情值改为**消耗式**】
## 攒够某个档位的阈值就能**主动花掉**，换取该档的 payoff 效果 —— 不是攒到就白送。
##   · 每档都是「花掉 threshold 点，换那一条效果」，攒得够就能点；
##   · 花掉之后进度回落，可以重新攒（所以同一个 payoff 一局里能用很多次，只要付得起）；
##   · 6 点档是「爆发档」：付 6 点换全场效果，付完清零，节奏上等于一局开一次。
## 为什么改：旧版是「只增不减 + 每个阈值一生只结算一次」的进度条，于是 3 点档
## 本质是「一次性白送的被动」，谁涨得快谁白拿得多，七国胜率被这条隐形的免费收益
## 拉到 74%/25% 这种极端（见 docs/七国流派设计.md §583）。改成消耗式之后，
## 「涨得快」变成「能反复花」，是一条**主动的、要付机会成本的**收益线。
var nation_charge: Dictionary = {"player": 0, "enemy": 0}
## 已经结算过的 payoff 阈值（每方一个 int 数组）。
## 【2026-12-13 消耗式之后这个字段只剩「战绩留痕」用途】
## 旧语义下它防「不清空 → 每回合重复白拿」，是平衡的保命阀；
## 现在每次结算都要真的扣掉点数，重复领取本身就要重新攒，所以**不再用它拦重复**。
## 保留它只是为了 UI 能显示「这一档我领过几次」，以及存档/报告的兼容。
var nation_claimed: Dictionary = {"player": [], "enemy": []}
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

# ---------------------------------------------------------------- 流派 AI（C1 / C2）
#
# 【分层】"怎么打"全部在 src/core/ai_brain.gd 里，这里只留**状态**和**执行胶水**。
# battle.gd 已经 3800+ 行，策略再塞进来会和结算逻辑搅在一起：调平衡的人改不动，
# 查结算 bug 的人又会被一堆权重干扰。
#
# 【为什么 AI 的动作要分阶段而不是一步做完】用户点名「敌人出牌一次性全打出来」，
# 所以 ai_step() 一次只产生一个可见动作；阶段列表见 AI_PHASES。

## 每一方显式指定的流派（"" = 不指定，让 AIBrain 自己按 enemies.json / 卡组特征推断）。
## 测试工具（tools/ai_profile_check.gd）与未来的 PvP 选流派靠它强推。
var ai_profiles: Dictionary = {"player": "", "enemy": ""}
## AI 自己的随机种子（**和 rng 分开**）。用同一个 rng 会让「AI 想不想做某件事」的
## 随机数消耗改变发牌顺序 —— 那样同一个 seed 的复现性和平衡数据全都会漂。
var ai_seed: int = 1
## 决策脑（RefCounted）。懒创建 —— 见 _ai_brain_for()。
var _ai_brain: AIBrain = null
## 本半回合各类动作的已执行次数。技能/指令/场地/反制的「每回合上限」全靠它，
## 也是 ai_step() 不会卡在同一个阶段空转的原因（上限到了 → 该阶段直接返回空）。
var _ai_usage: Dictionary = {"hq_skills": 0, "skills": 0, "orders": 0, "fields": 0, "counters": 0}
## AI 动作经过代理的次数（跨全场累计，只增）。
## 【为什么记在 Battle 上而不是代理上】代理不缓存（见 _ai_agent_for 的循环引用说明），
## 所以计数必须由一个活得比代理久的对象来攒。这个字段也是
## tools/check_ai_agent_path.gd 断言「AI 真的走了玩家入口」的依据。
var _ai_agent_calls: int = 0
## 代理拒绝了 AI 请求的次数（正常应为 0）。
var _ai_agent_rejects: int = 0
## brain 决策了、但代理认为不合法的请求流水（诊断用；正常应为空）。
var ai_rejected: Array = []
## AI 动作流水（只读，给 tools/ai_profile_check.gd 与调试用）。
## 每条：{"owner", "phase", "turn", "detail"}。**只记成功的动作**，
## 所以「不同 profile 前 20 个动作不同」这类断言可以直接拿它比对。
var ai_action_log: Array = []


func setup(p_player: Unit, p_enemies: Array, p_deck: Array, table: ReactionTable, seed_value: int = 1,
		p_player_hq: Dictionary = {}, p_enemy_hq: Dictionary = {}, p_enemy_deck: Array = []) -> void:
	status_table.load_from_file(DATA_PATH)
	effect_engine = EffectEngine.new()
	effect_engine.load_from_file()
	board.setup(p_player_hq, p_enemy_hq)
	rng.seed = seed_value
	# AI 的随机数与牌局 rng 分开（见 ai_seed 注释）：同一 seed 下 AI 的
	# "要不要漏一手" 消耗不会反过来改变发牌顺序，平衡数据才可复现。
	ai_seed = seed_value * 7919 + 13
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
	nation_claimed = {"player": [], "enemy": []}
	insight = {"player": 0, "enemy": 0}
	akasha_rare = {"player": false, "enemy": false}
	grave.clear()
	pending_choice = {}
	pending_deploy = {}
	draw_count = {"player": 0, "enemy": 0}
	discard_count = {"player": 0, "enemy": 0}
	counters = {"player": [], "enemy": []}
	equips = {"player": [], "enemy": []}
	turn_serial = 0
	# 流派 AI：一局一换脑（profile 缓存与牌库快照都绑在这个 Battle 上）。
	# ai_profiles 不在这里清 —— 它是「配置」不是「对局状态」，UI / 测试在建局前设好。
	_ai_brain = null
	ai_action_log = []
	# 钳击状态一并复位：同一个 Battle 对象会被复用（run_auto 多局 / 测试多次 setup），
	# 不清的话第二局会带着上一局的 instance_id 链接 —— 那些 Unit 早就没人引用了，
	# 但字典还占着，而且 pincer_needs_target 会返回上一局留下的幽灵状态。
	pincer_pending.clear()
	pincer_links.clear()
	pincer_specs.clear()
	_pincer_spec_cache.clear()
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
			"claimed": [], "payoffs": [], "style_a": {}, "style_b": {}}
	var maxc := int(n.get("max_charge", 6))
	return {
		"id": nid,
		"name": str(n.get("name", nid)),
		"charge": int(nation_charge.get(owner, 0)),
		"max": maxc,
		"charge_name": str(n.get("charge_name", "")),
		# 【2026-12-13 消耗式】payoffs 现在每一档都带 affordable / times，
		# 界面据此点亮「能花的那几档」，而不是显示一条只进不出的进度条。
		"payoffs": payoff_options(owner),
		"claimed": (nation_claimed.get(owner, []) as Array).duplicate(),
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
	# 【键格式必须和 use_hq_active 一致】这里原来用「hq 实例 id:effect_id」的复合键，
	# 而 use_hq_active 里查/写的是裸 effect_id。于是同一个技能两套账：
	# 放完之后 _style_skill 认为「还没用过」→ 按钮照样亮着、提示可点，
	# 玩家再点一次 core 直接 return false，界面一句话都不给 ——
	# 用户感受到的就是「技能开不出来」。统一成裸 id（每个 HQ 的两把流派技能 id 本身唯一）。
	var key := effect_id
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
##
## 【2026-12-13 消耗式】这里**只负责攒点**，不再自动结算 payoff。
## 攒够了要由玩家（或 AI）显式调 use_nation_payoff() 花掉换效果。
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


## 当前可花的国情值档位（按阈值升序）。UI 据此点亮按钮 / AI 据此挑档。
## 每项：{threshold, name, desc, affordable}。已花的次数另有 times 字段。
func payoff_options(owner: String) -> Array:
	var nid := str(nation_id.get(owner, ""))
	var n := nation_table.get_nation(nid)
	if n.is_empty():
		return []
	var cur := int(nation_charge.get(owner, 0))
	var claimed: Array = nation_claimed.get(owner, [])
	var out: Array = []
	var payoffs: Array = (n.get("payoffs", []) as Array).duplicate()
	payoffs.sort_custom(func(a, b): return int(a.get("threshold", 0)) < int(b.get("threshold", 0)))
	for p in payoffs:
		if typeof(p) != TYPE_DICTIONARY:
			continue
		var th := int(p.get("threshold", 0))
		if th <= 0:
			continue
		var times := 0
		for c in claimed:
			if int(c) == th:
				times += 1
		out.append({
			"threshold": th,
			"name": str(p.get("name", "")),
			"desc": str(p.get("desc", "")),
			"affordable": cur >= th,
			"times": times,
		})
	return out


## 花掉国情值换 payoff。`threshold` 是要花的那一档（必须正好等于某个 payoff 的阈值）。
## 返回是否真的花掉了。这是消耗式国情值的唯一出口 —— 攒点本身不再产生任何收益。
func use_nation_payoff(owner: String, threshold: int) -> bool:
	if is_over():
		return false
	var nid := str(nation_id.get(owner, ""))
	var n := nation_table.get_nation(nid)
	if n.is_empty():
		return false
	var hq := _hq_of(owner)
	if hq == null or hq.hp <= 0:
		return false
	var cur := int(nation_charge.get(owner, 0))
	if cur < threshold:
		return false
	var hit: Dictionary = {}
	for p in n.get("payoffs", []):
		if typeof(p) == TYPE_DICTIONARY and int(p.get("threshold", 0)) == threshold:
			hit = p
			break
	if hit.is_empty():
		return false
	var shape: Dictionary = hit.get("effect", {})
	if shape.is_empty():
		return false
	var e: Dictionary = (shape as Dictionary).duplicate()
	if not e.has("name"):
		e["name"] = str(hit.get("name", ""))
	var also: Array = (hit.get("also", []) as Array).duplicate()
	if not also.is_empty():
		e["also"] = also
	# 【先干跑一遍再扣点】旧写法无条件扣点、然后忽略 _apply_effect_on_targets 的返回值。
	# 而它对「场上没有非 HQ 友军」的 friendly_unit / all_friendly 档位会返回 false
	# （目标集为空 → 中途 return），于是玩家点了按钮、点数照扣、**效果一点没发生**。
	# 实测：璃月/至冬/纳塔的 3 点档在开局前两回合（还没出兵）都是亮的，一点就白扔。
	#
	# 正确顺序：先结算 → 成功才落地扣点。但「枫丹的辩护」这种 payoff 自己会打
	# charge_event，若真把扣点放到结算之后，花掉的点会被自己赚回来（等于白嫖）。
	# 所以用 _payoff_depth 把它自己涨的点**暂存**，结算完再一起落地。
	nation_charge[owner] = clampi(cur - threshold, 0, int(n.get("max_charge", 6)))
	var claimed: Array = nation_claimed.get(owner, [])
	claimed.append(threshold)
	nation_claimed[owner] = claimed
	var who := "我方" if owner == "player" else "敌方"
	_log("%s消耗 %d 点%s，发动「%s」" % [who, threshold,
		str(n.get("charge_name", "")), str(hit.get("name", ""))])
	_payoff_depth += 1
	var applied: bool = _apply_effect_on_targets(hq, e, {}, str(hit.get("name", "")))
	_payoff_depth -= 1
	if not applied:
		# 没打到任何目标 → 全额退还（含它自己在这期间涨的点），当作没发生过。
		nation_charge[owner] = clampi(cur, 0, int(n.get("max_charge", 6)))
		var back: Array = nation_claimed.get(owner, [])
		if not back.is_empty() and int(back[back.size() - 1]) == threshold:
			back.remove_at(back.size() - 1)
		nation_claimed[owner] = back
		return false
	return true


## 兼容旧调用：过去 charge_event 会顺带结算 payoff，现在改由 use_nation_payoff 显式花。
## 保留这个空壳是防「某处还在调它」时直接报错；它**不产生任何效果**。
func _check_payoffs(_owner: String) -> void:
	pass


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
	# 【D2】每回合开始时重灌 passive 的 taunt / no_counter。
	# no_counter_once() 是「吃一次就把 buff 整个删掉」，不重灌的话第二次被攻击就恢复反击；
	# taunt 同理，没有别的续期点。放在 turn_start 最前面，与其它常态特效同序。
	for i2 in Board.LINES:
		for u2 in board.units_in(i2):
			if u2.owner == owner:
				_sync_passive_flags(u2)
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
							var t_dur := int(e.get("duration", 0))
							if str(e.get("stat", "")) == "attack" and t_dur > 0:
								_add_rally(t, val, t_dur)
							elif str(e.get("stat", "")) == "attack":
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

## 同步跑完一整回合的 AI（_enemy_turn(run_ai=true) 与旧调用方用）。
##
## 【2026-12-09 起它只是 ai_step() 的循环壳】原来这里是一整套"挑最贵的兵 → 全体前压
## → 全体攻击"，和 ai_step() 的第二套实现并存，两边行为不一致（用户点名「AI 不用主动技能」
## 就是因为这条路径根本不调技能）。现在两个入口共用同一个状态机，行为不可能分叉。
##
## 注意：ai_step() 一次只做一个可见动作，所以这里要循环到它返回 false。
## guard 用「每回合动作数上限」兜底 —— 任何一个阶段没限流住，也不至于转死在库里。
func _ai(owner: String) -> void:
	# 【绝不能走 ai_step()】ai_step() 的收尾动作是 _ai_end_phase()，那一步会把回合
	# 交给对方。_enemy_turn() 的调用方（end_turn）后面还会自己 _begin_turn()，
	# 两条路都推进回合 → 一次 end_turn 走掉两个回合（实测 turn 1 直接跳到 3）。
	# 所以这里只跑阶段本体，收尾交给调用方。
	var brain := _ai_brain_for()
	_ai_side = owner
	_ai_phase = 0
	_ai_orders_played = 0
	_ai_usage = {"hq_skills": 0, "payoffs": 0, "skills": 0, "orders": 0, "fields": 0, "counters": 0}
	brain.reset_turn_state()
	var guard: int = 0
	var cap: int = 240
	while guard < cap:
		var did_any := false
		for phase in AI_PHASES:
			var inner: int = 0
			# 同一阶段连做多件事（例如连打两张指令、多个单位依次攻击），
			# 但每阶段每轮最多 12 件 —— 防止任何一条没限流住的分支把这里转死。
			while inner < 12:
				inner += 1
				guard += 1
				if guard >= cap or is_over() or turn_owner != owner:
					_reset_ai_step()
					return
				if not _ai_do(brain, owner, phase):
					break
				_sweep_dead()
				did_any = true
		if not did_any:
			_reset_ai_step()
			return
	_reset_ai_step()
	print("[warn] %s 的 AI 单回合动作超过 %d 步，强制收工" % [owner, cap])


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
	if _choice_blocks():
		return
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

## ai_step() 的阶段顺序（**与 AIBrain.ACTION_ORDER 必须逐字一致**，
## tools/ai_profile_check.gd 会校验两边，防止以后只改一头）。
## 技能排在部署/移动/攻击**之前**：技能不消耗行动、只花能量，早用早收益；
## 拖到最后用，能量常被指令卡花光，于是永远用不出来（用户点名的老问题）。
## 【attack 在 move 之前】单位移动与攻击互斥（见 Unit.can_move / can_attack），
## 先移动会让能打的单位白丢一次攻击。先攻击、再让打不到的单位前压。
const AI_PHASES: Array[String] = [
	"hq_skill", "payoff", "skill", "counter", "attack", "move", "deploy", "order", "field",
]
## AI 每半回合的硬上限（兜底，真正的节奏旋钮在 AIBrain.PROFILE_META 里）。
## 这里是**防死循环**的最后一道闸：任何一条没被 brain 限流住的分支，
## 撞到这张表就停，不会让 ai_step 在同一阶段空转到天荒地老。
const AI_HARD_CAPS := {
	"hq_skills": 1, "payoffs": 2, "skills": 2, "orders": 3, "fields": 1, "counters": 1,
}


## 取（或惰性创建）决策脑。一个 Battle 一局一个，profile 缓存与「开战牌库快照」
## 都绑在它上面 —— 每步重建会让 AI 每回合换一次人格。
func _ai_brain_for() -> AIBrain:
	if _ai_brain == null:
		_ai_brain = AIBrain.new(ai_seed)
	return _ai_brain


## 本半回合各类动作的已执行次数（只读给 AIBrain 限流用）。
func ai_usage() -> Dictionary:
	return _ai_usage


## 显式指定某一方的流派（"" = 交还给 AIBrain 自动判定）。
## 测试工具与未来的 PvP 选流派走这个口子；不写就按 enemies.json / 卡组特征推断。
func set_ai_profile(owner: String, profile_id: String) -> bool:
	if profile_id != "" and not AIBrain.PROFILE_META.has(profile_id):
		return false
	ai_profiles[owner] = profile_id
	# 判据变了 → 缓存作废（否则改完要等下一局才生效）。
	if _ai_brain != null:
		_ai_brain._profile_cache.erase(owner)
	return true


## 这一方当前用的流派 id（纯读，UI / 工具展示用）。
func ai_profile_of(owner: String) -> String:
	return _ai_brain_for().resolve_profile(self, owner)


func _reset_ai_step() -> void:
	_ai_side = ""
	_ai_phase = 0
	_ai_orders_played = 0
	_ai_usage = {"hq_skills": 0, "payoffs": 0, "skills": 0, "orders": 0, "fields": 0, "counters": 0}
	if _ai_brain != null:
		_ai_brain.reset_turn_state()
	ai_rejected = []


func ai_step() -> bool:
	if is_over():
		return false
	var side := turn_owner
	if not bool(ai_sides.get(side, false)):
		return false
	# 【抉择优先】AI 打出的抉择牌必须先选完，否则它会卡在 pending_choice 上
	# 继续走别的阶段（牌已经打出去了、费用已扣，但效果永远不生效）。
	# 放在最前面：这是「未完成动作」的收尾，不属于任何阶段。
	if choice_pending() and choice_owner() == side:
		if ai_resolve_choice():
			_sweep_dead()
			return true
	if _ai_side != side:
		# 换边：重置本半回合的次数账本（技能/指令/场地的每回合上限靠它）。
		_ai_side = side
		_ai_phase = 0
		_ai_orders_played = 0
		_ai_usage = {"hq_skills": 0, "payoffs": 0, "skills": 0, "orders": 0, "fields": 0, "counters": 0}
		_ai_brain_for().reset_turn_state()
	if _ai_phase >= AI_PHASES.size():
		return _ai_end_phase(side)
	# 【消耗式国情值的「提前插入」】
	# 阶段指针是**单调前进**的：payoff 阶段问完「花不花」就再也不会回头。
	# 但国情值是 AI 自己在这一回合里涨起来的（移动/回手/指令都会打点），
	# 于是「回合开始时攒不够 → 跳过 payoff → 后来攒够了 → 永远不再问」，
	# 实测 92 步的整局一次都不花。
	#
	# 【为什么不把指针拨回 payoff】试过，会把 attack / move 也一起回卷 ——
	# AI 于是在同一半回合里多打好几轮，直接变成「凭空多行动」的作弊。
	# 正确做法是**不碰指针**，在每次 ai_step 开头先给一次独立的「花钱」机会：
	# 花了就作为本步唯一的可见动作返回；不花就照常往下推进阶段。
	if int(_ai_usage.get("payoffs", 0)) < int(AI_HARD_CAPS["payoffs"]):
		if _ai_do(_ai_brain_for(), side, "payoff"):
			_sweep_dead()
			if is_over():
				_reset_ai_step()
				return false
			return true
	# 一次调用最多做一个可见动作：guard 只兜住「全部阶段都空转」，
	# 一旦做了动作就立刻 return —— 绝不在一次调用里连做两个动作。
	var guard: int = 0
	while _ai_phase < AI_PHASES.size() and guard < AI_PHASES.size() * 2 + 4:
		guard += 1
		var did: bool = _ai_do(_ai_brain_for(), side, AI_PHASES[_ai_phase])
		if did:
			# 任何一次 AI 动作都可能通过某条伤害路径打死单位 → 统一清场一次。
			_sweep_dead()
			if is_over():
				_reset_ai_step()
				return false
			return true
		_ai_phase += 1
	# 全部阶段都无事可做 → 交回合
	return _ai_end_phase(side)


## 记一条 AI 动作流水（只记成功的，见 ai_action_log 注释）。
func _ai_note(owner: String, phase: String, detail: String) -> void:
	ai_action_log.append({"owner": owner, "phase": phase, "turn": turn, "detail": detail})


## 在某一个阶段里问 AIBrain「要不要做点什么」，做了返回 true。
## 阶段名与返回动作名一一对应（brain 侧用同一套字符串，不会错位）。
##
## 【本轮改造 · AI 走玩家同一条路径】
## 以前这里按 action 名分派到 8 个 _ai_exec_*，每个执行器直接调 core 的结算函数
## （_deploy_unit / _play_order_for / attack_unit ...）。那是「AI 有特权通道」：
## 它可以做任何 core 内部允许的事，而人类只能做 legal_actions() 里的事，
## 两条路径迟早会漂 —— 历史上 legal_attacks / attack_unit 的判据漂移就是这么埋下的。
##
## 现在改成：AIBrain 仍然是**唯一决策源**（decide_phase 一个字没改），
## 决策出来的动作字典经 _brain_to_request() 翻译成 PlayerAgent 的请求，
## 由 do_action() 走「先验证再执行」：请求必须先在 legal_actions() 里匹配上，
## 匹配不上 core 一次都不会被调用。于是 AI 与人类走的是**同一条路**。
func _ai_do(brain: AIBrain, side: String, phase: String) -> bool:
	var act: Dictionary = brain.decide_phase(self, side, phase)
	if act.is_empty():
		return false
	var req := _brain_to_request(act)
	if req.is_empty():
		return false
	match str(act.get("action", "")):
		"hq_skill":
			return _ai_exec_hq_skill(side, req, act)
		"payoff":
			return _ai_exec_payoff(side, req, act)
		"skill":
			return _ai_exec_skill(side, req, act)
		"deploy":
			return _ai_exec_deploy(side, req, act)
		"field":
			return _ai_exec_field(side, req, act)
		"order":
			return _ai_exec_order(side, req, act)
		"counter":
			return _ai_exec_counter(side, req, act)
		"move":
			return _ai_exec_move(side, req, act)
		"attack":
			return _ai_exec_attack(side, req, act)
	return false


# ---------------------------------------------------------------- AI ↔ 代理的翻译层
#
# 【只此一处】brain 的动作字典（effect_id / card / index / effect 对象）与
# PlayerAgent 的请求字典（skill_id / card_id / to_index / 目标单位）字段名不同。
# 这层翻译只写在这里，绝不允许散落到各分支 —— 否则又是一个「三份判据」的温床。

## brain 的动作字典 → PlayerAgent 请求字典。
## 返回 {} 表示这个动作没法翻译（调用方当作「本阶段无事可做」）。
##
## 字段对应关系：
##   effect_id → skill_id      （hq_skill / skill）
##   card      → card_id       （deploy / field / order / counter，按 id 而不是对象）
##   index     → to_index      （move，落到 "front" 这条线）
##   unit / attacker / target  → 原样传递（单位对象两边是同一批实例，无需编码）
func _brain_to_request(act: Dictionary) -> Dictionary:
	match str(act.get("action", "")):
		"hq_skill":
			return {
				"action": "hq_skill",
				"skill_id": str(act.get("effect_id", "")),
				"target": act.get("target"),
			}
		"payoff":
			return {
				"action": "payoff",
				"threshold": int(act.get("threshold", 0)),
			}
		"skill":
			return {
				"action": "skill",
				"unit": act.get("unit"),
				"skill_id": str(act.get("effect_id", "")),
				"target": act.get("target"),
			}
		"deploy", "field", "order":
			var card: Card = act.get("card")
			if card == null:
				return {}
			return {
				"action": "play_card",
				"card_id": str(card.id),
				"target": act.get("target"),
			}
		"counter":
			var ccard: Card = act.get("card")
			if ccard == null:
				return {}
			return {"action": "play_counter", "card_id": str(ccard.id)}
		"move":
			return {
				"action": "move",
				"unit": act.get("unit"),
				"to_line": "front",
				"to_index": int(act.get("index", -1)),
			}
		"attack":
			return {
				"action": "attack",
				"attacker": act.get("attacker"),
				"target": act.get("target"),
			}
	return {}


## 取某一方的 AI 代理。
##
## 【为什么每次新建，而不像 brain 那样缓存】
## `Battle` 和 `PlayerAgent` 都是 `RefCounted`，而代理手里握着 `_battle` 引用。
## 一旦把代理**存回** Battle 的字段，就形成引用环
## （Battle → 某个 Dictionary 字段 → PlayerAgent → _battle → Battle）。
## Godot 的 RefCounted 不做循环回收，这个环会让**整局对弈连同棋盘一起泄漏**——
## 实测：缓存版本跑 30 局后 `ObjectDB instances were leaked` 从 0 变成 25376；
## 改成每次新建后归零。玩家 PvP 那边是外部持有引用，不构成环，所以不受影响。
##
## 新建的成本可以忽略（`_init` 只赋两个字段），而 legal_actions() 本来每步都要算一遍。
func _ai_agent_for(side: String) -> PlayerAgent:
	return PlayerAgent.new(self, "enemy" if side == "enemy" else "player")


# ---------------------------------------------------------------- 各阶段执行器
#
# 【分工铁律】AIBrain 只回答"做什么"，翻译层只做字段改名，
# 真正落地的永远是 PlayerAgent.do_action() —— 也就是人类玩家走的那条路。
# 每半回合的次数上限（AI_HARD_CAPS）仍然留在这里：它描述的是「AI 的节奏旋钮」，
# 不是 core 规则，人类玩家不受它限制。

func _ai_exec_hq_skill(side: String, req: Dictionary, act: Dictionary) -> bool:
	if int(_ai_usage.get("hq_skills", 0)) >= int(AI_HARD_CAPS["hq_skills"]):
		return false
	if not _ai_act(side, req, "hq_skill"):
		return false
	_ai_usage["hq_skills"] = int(_ai_usage.get("hq_skills", 0)) + 1
	_ai_note(side, "hq_skill", str(act.get("effect_id", "")))
	return true


## 【2026-12-13 消耗式国情值】AI 花国情值。
## 与人类走同一个出口 use_nation_payoff()：AI 也必须是「先攒够、再花掉」，
## 不允许走任何直接改 nation_charge 的特权路径。
func _ai_exec_payoff(side: String, req: Dictionary, _act: Dictionary) -> bool:
	if int(_ai_usage.get("payoffs", 0)) >= int(AI_HARD_CAPS["payoffs"]):
		return false
	var th := int(req.get("threshold", 0))
	if th <= 0:
		return false
	if not use_nation_payoff(side, th):
		return false
	_ai_usage["payoffs"] = int(_ai_usage.get("payoffs", 0)) + 1
	_ai_note(side, "payoff", str(th))
	return true


func _ai_exec_skill(side: String, req: Dictionary, act: Dictionary) -> bool:
	if int(_ai_usage.get("skills", 0)) >= int(AI_HARD_CAPS["skills"]):
		return false
	if not _ai_act(side, req, "skill"):
		return false
	_ai_usage["skills"] = int(_ai_usage.get("skills", 0)) + 1
	_ai_note(side, "skill", str(act.get("effect_id", "")))
	return true


func _ai_exec_deploy(side: String, req: Dictionary, act: Dictionary) -> bool:
	if not _ai_act(side, req, "deploy"):
		return false
	var card: Card = act.get("card")
	_ai_note(side, "deploy", card.id if card != null else "")
	return true


func _ai_exec_field(side: String, req: Dictionary, act: Dictionary) -> bool:
	if int(_ai_usage.get("fields", 0)) >= int(AI_HARD_CAPS["fields"]):
		return false
	if not _ai_act(side, req, "field"):
		return false
	_ai_usage["fields"] = int(_ai_usage.get("fields", 0)) + 1
	var fcard: Card = act.get("card")
	_ai_note(side, "field", fcard.id if fcard != null else "")
	return true


func _ai_exec_order(side: String, req: Dictionary, act: Dictionary) -> bool:
	if int(_ai_usage.get("orders", 0)) >= int(AI_HARD_CAPS["orders"]):
		return false
	if not _ai_act(side, req, "order"):
		return false
	_ai_usage["orders"] = int(_ai_usage.get("orders", 0)) + 1
	_ai_orders_played += 1
	var ocard: Card = act.get("card")
	_ai_note(side, "order", ocard.id if ocard != null else "")
	return true


func _ai_exec_counter(side: String, req: Dictionary, act: Dictionary) -> bool:
	if int(_ai_usage.get("counters", 0)) >= int(AI_HARD_CAPS["counters"]):
		return false
	if not _ai_act(side, req, "counter"):
		return false
	_ai_usage["counters"] = int(_ai_usage.get("counters", 0)) + 1
	var ccard: Card = act.get("card")
	_ai_note(side, "counter", ccard.id if ccard != null else "")
	return true


func _ai_exec_move(side: String, req: Dictionary, act: Dictionary) -> bool:
	if not _ai_act(side, req, "move"):
		return false
	var u: Unit = act.get("unit")
	_ai_note(side, "move", u.display_name if u != null else "")
	return true


## 攻击执行：按 brain 给的优先级**依次试打**。
## 为什么要试多个：首选目标可能被烟幕 / 潜伏 / 守域挡掉（do_action 会拒），
## 只试一个就等于白扔一次攻击 —— 那正是老 AI「一个回合空转」的根因。
## 现在候选序列来自 legal_attacks()（单一真源），所以正常情况下第一个就能过；
## 这里保留「依次试」是为了兜住 core 在一次结算里改写了后续候选的极端情况。
func _ai_exec_attack(side: String, req: Dictionary, act: Dictionary) -> bool:
	var attacker: Unit = act.get("attacker")
	if attacker == null:
		return false
	var brain := _ai_brain_for()
	var cands: Array = brain.ordered_attack_candidates(self, attacker, side)
	var first: Unit = act.get("target")
	if first != null:
		# 首选放最前，其余保持 brain 的顺序。
		cands.erase(first)
		cands.push_front(first)
	for c in cands:
		var t: Unit = c
		if t == null or t.hp <= 0:
			continue
		# 必须走 _ai_act()（而不是直接 do_action）—— 它是**唯一**的落地口，
		# 计数与拒绝诊断都挂在那里。攻击是第一版改造里唯一绕过它的分支，
		# tools/check_ai_agent_path.gd 抓到过（日志 110 行、代理调用只有 90 次）。
		if _ai_act(side, {"action": "attack", "attacker": attacker, "target": t}, "attack"):
			_ai_note(side, "attack", "%s→%s" % [attacker.display_name, t.display_name])
			return true
	brain.mark_attack_failed(attacker)
	return false


## 把一条请求交给该方的 AI 代理执行。返回是否真的落地（ok == true）。
##
## 【为什么代理会拒】代理是「先验证再执行」的：它会拿请求去和
## legal_actions() 逐条比对，对不上就 return {"ok": false, "reason": "illegal"}，
## core 一次都不会被调用。所以这里返回 false 等于「本阶段这次决策无效」，
## ai_step 会跳到下一个阶段（不会卡死在同一个阶段）。
##
## label 只用于调试：把它记在 ai_rejected 里，方便以后抓「brain 想做的事
## 代理认为不合法」这种漂移 —— 那正是需要人来修的地方，不该静默吞掉。
func _ai_act(side: String, req: Dictionary, label: String) -> bool:
	if req.is_empty():
		return false
	var agent := _ai_agent_for(side)
	if agent == null:
		return false
	var r: Dictionary = agent.do_action(req)
	_ai_agent_calls += 1
	if bool(r.get("ok", false)):
		return true
	_ai_agent_rejects += 1
	ai_rejected.append({
		"side": side, "phase": label, "turn": turn,
		"reason": str(r.get("reason", "")),
	})
	return false


## 全部阶段走完：把回合交给对方。玩家侧调 _enemy_turn(false)（只摆开头、不跑 AI），
## 敌方侧调 _begin_turn()（把回合交回玩家）。
func _ai_end_phase(side: String) -> bool:
	_reset_ai_step()
	if side == "player":
		_enemy_turn(false)
	else:
		_begin_turn()
	return not is_over()


# ---------------------------------------------------------------- 兼容层
#
# 下面这几个是拆分前的老名字。保留成「单阶段薄包装」有两个原因：
#   ① 文档 / 旧笔记里引用了它们（`_ai_deploy_best` 等），改名会让人找不到；
#   ② 单阶段调试时直接调它们比调 ai_step() 方便得多。
# 真正的逻辑一概不在这里 —— 全部转发给 AIBrain，避免出现第二份策略。

func _ai_deploy_best(owner: String) -> bool:
	return _ai_do(_ai_brain_for(), owner, "deploy")


func _ai_advance_one(owner: String) -> bool:
	return _ai_do(_ai_brain_for(), owner, "move")


func _ai_attack_one(owner: String) -> bool:
	return _ai_do(_ai_brain_for(), owner, "attack")


func _ai_use_hq_style(owner: String) -> bool:
	return _ai_do(_ai_brain_for(), owner, "hq_skill")


func _ai_use_skills(owner: String) -> bool:
	return _ai_do(_ai_brain_for(), owner, "skill")


func _ai_play_field(owner: String) -> bool:
	return _ai_do(_ai_brain_for(), owner, "field")


func _ai_arm_counter(owner: String) -> bool:
	return _ai_do(_ai_brain_for(), owner, "counter")


## 给一张指令卡挑目标。返回 null 表示这张卡这次不打。
func _ai_order_target(owner: String, card: Card) -> Unit:
	return _pick_order_target(card, owner)


## §43.A 契约实现（tests/ai_order_test.gd 的判据）。签名按规格写死：**owner 在后**。
## 与 AIBrain.pick_order_target 的区别：这里**不做风格加权**，只回答「有没有合法目标」，
## 因此 heal 卡在「己方全员满血」时要老实返回 null（AI 不该硬打一张白卡）。
func _pick_order_target(card: Card, owner: String) -> Unit:
	if card == null:
		return null
	var e := effect_engine.get_effect(card.effect) if card.effect != "" else {}
	var kind := str(card.kind)
	var scope := ""
	var value := int(card.power)
	if not e.is_empty():
		kind = str(e.get("kind", kind))
		scope = str(e.get("scope", ""))
		value = int(e.get("value", value))
	# 需要敌方单位的
	if scope == "enemy_unit" or (scope == "" and kind in ["damage", "suppress", "bounce", "execute", "seal"]):
		var foe := _best_damage_target(owner, value)
		if foe != null:
			return foe
		# 场上没有可打单位 → 打敌方总部（§43.A.1 规则 3）
		return _opposite_hq(owner)
	# 需要己方单位的
	if scope in ["friendly_unit", "ally_unit"] or kind in ["heal", "shield", "stat_mod", "buff"]:
		return _best_friendly_target(owner, kind, value)
	return null


## 「能击杀的最便宜目标 → 否则血最少的目标」（§43.A.1 规则 3）。只挑非 HQ。
func _best_damage_target(owner: String, value: int) -> Unit:
	var foe := _opposite(owner)
	var killable: Unit = null
	var weakest: Unit = null
	for u in units_on_board(foe):
		if u == null or u.hp <= 0 or u.is_hq:
			continue
		if weakest == null or u.hp < weakest.hp:
			weakest = u
		if u.hp <= value:
			# 能击杀：取「最便宜」（血量最低 = 需要的伤害最少）
			if killable == null or u.hp < killable.hp:
				killable = u
	return killable if killable != null else weakest


## heal / shield 的己方目标。**没有收益就返回 null**（不是随便挑一个）。
##   heal  → 只挑 hp < max_hp 的（回满血的单位毫无意义）
##   shield→ 只挑「血+盾」还没满的
func _best_friendly_target(owner: String, kind: String, value: int) -> Unit:
	var best: Unit = null
	var best_gap := 0
	for u in units_on_board(owner):
		if u == null or u.hp <= 0 or u.is_hq:
			continue
		var gap := 0
		if kind == "heal":
			gap = int(u.max_hp) - int(u.hp)
		elif kind == "shield":
			gap = int(u.max_hp) - int(u.hp) - int(u.shield)
		else:
			gap = 1
		if gap > best_gap:
			best_gap = gap
			best = u
	return best


## §43.A 契约：一张指令卡对某个目标的评分，<= 0 表示不该打。
## 【公式按规格写死，别在这里加风格权重】风格在 AIBrain._order_score 里。
##   damage: useful = min(dmg, hp)；能击杀 ×2；再减过量惩罚 (dmg - useful)
##   heal  : min(power, max_hp - hp)
##   shield: min(power, max_hp - hp - shield)
## 【不要再减防御】compute_damage 已经减过。
func _score_order(card: Card, target: Unit) -> int:
	if card == null or target == null:
		return 0
	var e := effect_engine.get_effect(card.effect) if card.effect != "" else {}
	var kind := str(card.kind)
	var value := int(card.power)
	if not e.is_empty():
		kind = str(e.get("kind", kind))
		value = int(e.get("value", value))
	match kind:
		"damage":
			var d := compute_damage(value, card.element, target)
			if bool(d.get("immune", false)):
				return 0
			var dmg := int(d["damage"])
			if dmg <= 0:
				return 0
			var useful: int = mini(dmg, int(target.hp))
			var score := useful
			if useful >= int(target.hp):
				score *= 2
			score -= (dmg - useful)
			return score
		"heal":
			return mini(value, int(target.max_hp) - int(target.hp))
		"shield":
			return mini(value, int(target.max_hp) - int(target.hp) - int(target.shield))
		"buff", "stat_mod":
			return value
	return 0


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
		# 玩家在 UI 里指定的目标对 also 子效果同样生效（与 _play_order_effect 对齐）。
		if target != null:
			extra["_player_target"] = target
		if not _apply_effect_on_targets(src, e, extra, card.display_name):
			return false
		# 【A7】第二段效果（effect.extra）必须和玩家路径完全一致 —— 见 _apply_extra。
		_apply_extra(src, card, target, e, extra)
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
		# 敌方指挥点上限。UI 的 KARDS 式指挥点框要显示「当前/上限」，
		# 之前 snapshot 里只有值没有上限，battle_screen 只好拿我方上限顶上 —— 
		# 双方上限不同时（AI 侧 ramp 过）就会显示错的数字。
		"enemy_max_energy": enemy_max_energy,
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
		# 【阵线容量】UI 需要知道「这条线还能不能再放一个单位」。
		# 以前只有 core 内部用 first_empty_unit_slot() 判定，满了就直接拒绝部署，
		# 而界面照样高亮落点、照样让位提示 —— 玩家松手后被静默拒绝，只觉得
		# 「点了没反应」。这里把容量与占用一起发出去，让 UI 能提前把满员线画灰。
		"line_capacity": {
			"player_support": board.capacity_of("player_support"),
			"front": board.capacity_of("front"),
			"enemy_support": board.capacity_of("enemy_support"),
		},
		"line_used": {
			"player_support": (board.ordered_units_in("player_support") as Array).size(),
			"front": (board.ordered_units_in("front") as Array).size(),
			"enemy_support": (board.ordered_units_in("enemy_support") as Array).size(),
		},
		# 牌库 / 弃牌堆的内容（给界面「看牌堆」用）。
		# 只复制数组壳子，元素仍是同一批 Card 对象 —— 只读，不会改动对局状态。
		# 【抉择】待选的选项表。UI 要画「屏幕中央复制三张卡」就得知道选项内容，
		# 而选项是打出时才生成的（不是卡面静态字段），必须从这里发出去。
		"pending_choice": {
			"active": not pending_choice.is_empty(),
			"owner": str(pending_choice.get("owner", "")),
			"source_name": str((pending_choice.get("source_card") as Card).display_name)
				if pending_choice.get("source_card") is Card else "",
			"options": choice_options(),
		},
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


## 这三个特效 kind 的语义是「把目标挪走」，对总部没有意义，而且实现上会
## `board.remove()` / 移出阵线 —— 总部被摘掉就是死局（见 use_hq_active 注释）。
## 判据集中在这里，避免每个入口各写一份字符串数组。
const HQ_UNSAFE_KINDS := ["bounce", "recall", "push_back"]


func _kind_is_hq_unsafe(kind: String) -> bool:
	return kind in HQ_UNSAFE_KINDS


## 「这条特效能不能拿总部当目标」——**两个入口（use_hq_active / use_unit_active）
## 共用同一份判据**，和 _can_attack 对攻击判据做的是同一件事：一处定义、多处复用。
##
## 【为什么不是「scope 是 unit 就一律拒总部」】
## 直觉修法是「scope ∈ {enemy_unit, friendly_unit, ally_unit} 时 target.is_hq → false」，
## 但它会误杀**合法的总部加强技能**：蒙德总部「千风万福」(hq_mondstadt) 就是
## kind=stat_mod / scope=friendly_unit、目标正是自己的总部（给总部 +身材）。
## 实测这条一刀切会让 tools/pvp_check.gd 直接崩：18 检查里有 11 条 FAIL、
## 4000 次 hq_skill 被 core 拒（工具因此永远打不完一局）。
## 真正会摘掉总部的只有「位移三兄弟」bounce / recall / push_back，
## 所以判据收敛为：**kind 属于 HQ_UNSAFE_KINDS 且目标是总部 → 拒**。
## 这仍然是「一处定义」的单一真源，只是比按 scope 一刀切更精确。
func hq_target_forbidden(e: Dictionary, target: Unit) -> bool:
	if target == null or not target.is_hq:
		return false
	return _kind_is_hq_unsafe(str(e.get("kind", "")))


## 「attacker 能不能打 target」——**攻击判据的唯一真源**。
##
## legal_attacks()（给 UI 高亮 / AI 枚举 / PlayerAgent.legal_actions 用）与
## attack_unit()（真正结算）都必须调它，**绝不允许两处各写一遍**。
##
## 【为什么必须抽出来】历史上这两处各写一份，legal_attacks 漏了三条判据：
##   ① 目标带烟幕 smoke（除非攻击者有 pierce_smoke）
##   ② 目标隐蔽 is_covert()（除非攻击者有 ignores_target()）
##   ③ 守域 taunt 的强制拦截（目标方场上有守域单位就不能越过它打别人）
## 于是调用方（AI / PlayerAgent / UI 点击）会反复挑中 core 必然拒绝的目标 ——
## 不是报错而是**静默空转**：tools/pvp_check.gd --seed 5 实测 3845 次空转卡在 turn 14。
##
## 纯读：不花能量、不写任何状态、不打日志（log_reject=true 时才记「守域拦截」）。
func _can_attack(attacker: Unit, target: Unit, log_reject: bool = false) -> bool:
	if attacker == null or target == null:
		return false
	if attacker.hp <= 0 or target.hp <= 0:
		return false
	if attacker.owner == target.owner:
		return false
	if not attacker.can_attack():
		return false
	var apos := board.position_of(attacker)
	var tpos := board.position_of(target)
	if apos.is_empty() or tpos.is_empty():
		return false
	if _energy_of(attacker.owner) < attacker.operation_cost:
		return false
	if not _line_span_to(attacker, str(apos[0]), str(tpos[0])):
		return false
	if _is_guarded(target) and not attacker.ignores_guard():
		return false
	if attacker.is_bomber() and board.has_fighter(str(tpos[0])) and not target.is_fighter():
		return false
	# 烟幕（用户 2026-12-06 定稿的 KARDS 语义）：单位带 smoke 标记时不能被攻击，
	# 但**指令卡照样能指向它**，而且它一旦攻击 / 放技能 / 移动就自己掉烟幕。
	# 标记存在 Unit.smoke（不是 keywords），因为它是会被消耗的状态而不是卡面词条。
	# 穿烟（pierce_smoke）：锁国令的专属解 —— 只有带这个词条的单位能打烟幕中的单位。
	if target.smoke and not attacker.has_keyword("pierce_smoke"):
		return false
	# 隐蔽：不能被主动选为目标（KARDS Covert）
	if target.is_covert() and not attacker.ignores_target():
		return false
	# 【守域 taunt】敌方场上只要有守域单位，就不能越过它去打别人（含总部）。
	# 这是新特效「守域」的唯一强制点：数据侧只负责给 taunt 赋值，
	# 拦截统一放在这里，否则 AI / 玩家 / 反击三条路径各写一遍必然漂移。
	if not target.has_taunt():
		for l in Board.LINES:
			for guard_u in board.units_in(l):
				if guard_u == null or guard_u.owner != target.owner \
						or guard_u.is_hq or guard_u.hp <= 0:
					continue
				if guard_u.has_taunt():
					if log_reject:
						_log("%s的守域拦住了这次攻击（必须先解决%s）" % [
							guard_u.display_name, guard_u.display_name])
					return false
	return true


## 这个单位现在能攻击哪些目标。
## 判据**全部**委托给 _can_attack()（单一真源），这里只负责枚举候选。
func legal_attacks(unit: Unit) -> Array[Unit]:
	var out: Array[Unit] = []
	if unit == null or not unit.can_attack():
		return out
	if board.position_of(unit).is_empty():
		return out
	if _energy_of(unit.owner) < unit.operation_cost:
		return out
	for line in Board.LINES:
		for t in board.units_in(line):
			if t == null or t.owner == unit.owner:
				continue
			if _can_attack(unit, t):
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
	# 回手也是「离场」：效果由 pincer_active 动态判定会自动失效，
	# 但链接字典里那条引用要主动清掉，否则手牌里那一张和场上的旧 Unit 对象
	# 会一直互相引用着（回手后重新部署是新 Unit，旧链接永远不可能再匹配上）。
	_forget_pincer(u)
	_hand_of(u.owner).append(rc)
	charge_event(u.owner, "recall")
	return true


func use_hq_active(owner: String, effect_id: String, target: Unit = null) -> bool:
	if _choice_blocks():
		return false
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
	# 【bug 修复 · 第一道保险】总部**绝不能**被逼退/收回/推回。
	# 原来这里只查「活着 / 在场上 / owner 对」，总部三条全满足，于是 bounce 会
	# `board.remove(hq)` 把 slots["player_support"][0] 摘掉：之后 _hq_dead() 拿到 null
	# → is_over() 永远 false、总部技能全被拒、outcome() 永远 RUNNING，而总部血量仍显示 20。
	# 这是**静默死局**：界面看起来一切正常，但这一局再也不可能结束。
	if hq_target_forbidden(e, target):
		return false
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
	if _choice_blocks():
		return false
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
	# 【bug 修复 · 第一道保险之二】与 use_hq_active **共用同一个 hq_target_forbidden()**。
	# 触发点不止「玩家主动指总部」——自动选靶、追加效果、指令卡都会走到这里。
	if hq_target_forbidden(e, target):
		return false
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

# ---------------------------------------------------------------- 钳击（pincer）
#
# 【2026-12-13 用户定稿语义，替换掉旧的「同线左右有友军 +2」站位加成】
#   「钳击：X 表示部署时指定一个友方单位，当该单位和指定友方单位同时处于场上时，
#     两者均具有 X 效果，当任意一方离场，效果消失。」
#
# 三块状态，缺一不可：
#   pincer_pending   owner -> Unit      等待玩家指定搭档的钳击单位（AI 不会留在这里）
#   pincer_links     instance_id -> Unit 双向链接（A→B 与 B→A 两条都写）
#   pincer_specs     instance_id -> Dictionary  这个单位「具有的 X」
#
# 【为什么不在部署时把 X 加到 attack 上】那是「一次性加属性」的写法：
# 搭档一死，加出去的攻击力不会自己还回来 —— 用户点名要求的
# 「任意一方离场效果消失」会立刻变成 bug。所以链接只记「谁跟谁配对」，
# 属性/减伤/追加伤害全部在 stat_of / 伤害结算时**现算现查**（见 pincer_active）。
# 这样离场点一个都不用改（死亡、回手、逼退、召唤物消失…全部自动失效）。
#
# 【为什么用 instance_id 而不是卡 id】同一张卡场上可能有两张（limit 2+），
# 用卡 id 会把两张的链接串在一起。instance_id 在一次对局内唯一。
var pincer_pending: Dictionary = {}
var pincer_links: Dictionary = {}
var pincer_specs: Dictionary = {}
## 卡 id -> 归一化后的 X（从 cards.json 的 "pincer" 字段读，读一次缓存住）。
var _pincer_spec_cache: Dictionary = {}
## 卡 id -> cards.json 里原始的 "pincer" 值（整份文件只解析一次）。
##
## 【为什么要两层缓存】stat_of 是热路径，每个单位每次属性查询都会问「我有钳击吗」。
## 如果每次都去 DataLoader.load_json 读一遍 100+ 张卡的 cards.json，一局下来是几千次
## 文件 IO —— 实测会让 run_auto 的 40 局平衡跑从秒级掉到分钟级。
## _pincer_spec_cache 缓存「归一化后的结果」，这个静态缓存缓存「原始条目」，
## 于是整份 cards.json 一局只解析一次，之后全是字典查找。
static var _pincer_raw_loaded: bool = false
static var _pincer_raw_cache: Dictionary = {}

## 卡面印了 pincer 但数据里还没补 X 时的兜底（向后兼容 a008 这类老卡）。
## 取 +2 攻：旧实现也是 +2 攻，数据补齐前玩家的手感不变，补齐后自动走新值。
const DEFAULT_PINCER_SPEC := {"kind": "stat_mod", "stat": "attack", "value": 2}


func _card_by_id(card_id: String) -> Card:
	if card_id == "":
		return null
	if _card_cache.is_empty():
		for c in DataLoader.load_cards():
			if not _card_cache.has(c.id):
				_card_cache[c.id] = c
	if _card_cache.has(card_id):
		var proto: Card = _card_cache[card_id]
		# 【必须带全字段】原来这里只拷了「战斗用得上的」那十来个字段，
		# desc / effect / choice / nation / rarity / limit / duration 全丢了。
		# 后果：靠 add_card 或抉择拿到的牌，**描述是空的、effect 是空的**，
		# 打出去只会走老的 kind/power 分支 —— 研发衍生卡（完全依赖 effect 与 choice）
		# 到手就是一张废纸。这是本轮「抉择/研发」必须先修的前置 bug。
		return Card.from_dict({
			"id": proto.id, "name": proto.display_name, "type": proto.type,
			"cost": proto.cost, "element": proto.element, "kind": proto.kind,
			"power": proto.power, "target": proto.target,
			"attack": proto.attack, "defense": proto.defense,
			"unit_class": proto.unit_class, "keywords": proto.keywords,
			"abilities": proto.abilities, "operation_cost": proto.operation_cost,
			"aura_amount": proto.aura_amount, "desc": proto.desc,
			"effect": proto.effect, "duration": proto.duration,
			"rarity": proto.rarity, "limit": proto.limit, "nation": proto.nation,
			"choice": proto.choice,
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
	# 【D2】passive 的 taunt / no_counter 从特效灌进单位字段（见 _sync_passive_flags）。
	_sync_passive_flags(nu)
	# 【钳击】放在最后：此时单位已经确认站稳（没被反制溶解、落点已定），
	# 场上友军名单也是最终状态，这时候算「有没有搭档可选」才准。
	# 放在前面的话，如果这一发被反制溶解了（上面那个 return true），
	# 就已经给玩家挂上一个「请选择钳击搭档」的死状态，而单位根本不在了。
	_on_deploy_pincer(nu)
	return true



## 把 passive 特效里的「状态型」标记灌进单位字段：守域(taunt) 与 不触发反击(no_counter)。
##
## 【为什么需要这条通路】passive trigger 只被 effect_engine.stat_bonus（认 stat_mod）
## 与 damage_reduction（认 reduce_damage）当查询读，**其它 kind 的 passive 永远不会
## 进 _apply_one_effect**。于是这 10 条特效是纯死数据：
##   · taunt 6 条（丘丘岩盔王 / 法尔伽 / 翠翎恐蕈 / 钟离 / 步兵 / 若陀龙王）
##     —— 卡面写「守域」，实战 unit.taunt 恒为 0，AI 完全不理会；
##   · no_counter 4 条（丝柯克 / 深渊咏者·紫电 / 黑蛇骑士·斩风之剑 / 忍犬）
##     —— 卡面写「不触发反击」，实战照常被反击。
## 引擎本来就有 taunt 字段（消费点 _can_attack）和 no_counter buff（消费点 attack_unit），
## 缺的只是「从 passive 特效灌进去」这一段 —— 补它比删卡面文字安全得多。
##
## 【为什么每回合都要重灌】Unit.no_counter_once() 是把 buff **整个移除**并返回 true
## （一次性消耗），所以打一次反击就没了；taunt 也在 _settle_status 之外没有续期。
## 放在 _dispatch_turn_start 里按自己回合重灌，语义正好是「这个被动一直在」。
func _sync_passive_flags(u: Unit) -> void:
	if u == null or u.hp <= 0:
		return
	for e in effect_engine.defs_of(u):
		if str(e.get("trigger", "")) != EffectEngine.TRIGGER_PASSIVE:
			continue
		var kind := str(e.get("kind", ""))
		if kind == "taunt":
			# 数值缺省 1；只在比现有值大时抬，不覆盖更强的守域。
			u.taunt = maxi(u.taunt, maxi(1, int(e.get("value", 1))))
		elif kind == "no_counter":
			# 已有就不再叠（add_buff 对同 kind 会 stacks+=1，没必要堆栈）。
			var has_nc := false
			for b in u.buffs:
				if str(b.kind) == "no_counter":
					has_nc = true
					b.duration = maxi(b.duration, 1)
					break
			if not has_nc:
				u.add_buff(Buff.make("no_counter", 1, 1))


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


## 待抉择（抉择关键词 / 研发牌）：{"owner","source_card","options"}，空 = 没有。
## 【为什么用卡牌引用而不是 id】抉择选项里「把某张牌加入手牌」需要 Card 原型，
## 而选项本身只在打出时才知道，存 id 再查一次会多一条可能失败的分支。
var pending_choice: Dictionary = {}


## 当前是否有待抉择。
func choice_pending() -> bool:
	return not pending_choice.is_empty()


## 待抉择的选项（UI 直接拿去渲染「三张复制的卡牌」）。
func choice_options() -> Array:
	return (pending_choice.get("options", []) as Array).duplicate(true)


## 等待抉择的是哪一方（UI 判「要不要拦输入」）。
func choice_owner() -> String:
	return str(pending_choice.get("owner", ""))


## 玩家点选第 index 个选项。越界返回 false 且不清空（UI 不会误把面板关掉）。
func resolve_choice(index: int) -> bool:
	if pending_choice.is_empty():
		return false
	var opts: Array = pending_choice.get("options", [])
	if index < 0 or index >= opts.size():
		return false
	var opt: Dictionary = opts[index]
	var owner := str(pending_choice.get("owner", "player"))
	var caption := str(opt.get("label", ""))
	# 先把状态清掉再结算：选项本身可能又打出另一张带抉择的卡（研发二阶/三阶），
	# 不清的话下一张卡的抉择会把这一张的 pending 覆盖掉，玩家看到的和结算的不是同一张。
	pending_choice = {}
	if opt.has("add_card"):
		var cid := str(opt.get("add_card", ""))
		var proto := _card_by_id(cid)
		if proto == null:
			_log("[抉择] 找不到卡 %s" % cid)
			return false
		if _hand_of(owner).size() >= MAX_HAND:
			_log("[抉择] 手牌已满，%s 进不来" % proto.display_name)
			return false
		# 【必须复制】_card_by_id 返回的是牌库里的同一份引用，
		# 直接塞进手牌会让「手里撕掉一张」连带删掉牌库/收藏里的那一张。
		_hand_of(owner).append(proto)
		_log("%s抉择「%s」：获得「%s」" % ["我方" if owner == "player" else "敌方",
			caption, proto.display_name])
	elif opt.has("effect"):
		var eid := str(opt.get("effect", ""))
		var e := effect_engine.get_effect(eid)
		if e.is_empty():
			_log("[抉择] 找不到特效 %s" % eid)
			return false
		_apply_effect_on_targets(_hq_of(owner), e, {}, caption)
		_log("%s抉择「%s」" % ["我方" if owner == "player" else "敌方", caption])
	else:
		_log("[抉择] 选项没有内容：%s" % caption)
	return true


## AI 的抉择：挑第一个能生效的（AI 的行为可预期性比最优性重要，
## 而且研发链的选项本来就是「拿更高级的研发」优先，第一个就是对的）。
func ai_resolve_choice() -> bool:
	var opts: Array = pending_choice.get("options", [])
	for i in range(opts.size()):
		if resolve_choice(i):
			return true
	return false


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


## 第 i 条待选部署特效的合法集合（i 从 0 起）。
##
## 【为什么必须有这个】旧的 pending_deploy_targets() 只按 effects[0] 的 scope 算。
## 真实数据里有 32 张单位带两条 scope 不同的部署特效（例如 a021「冰萤附身」点友军、
## 「霜封」点敌军）。拿 effects[0] 的集合去校验第 2 个目标，玩家点对了也会被判非法
## ——这正是「收齐两个目标但第二个特效没生效」的根因（独立复核 report 记过一条）。
func pending_deploy_targets_at(i: int) -> Array[Unit]:
	var out: Array[Unit] = []
	if not has_pending_deploy():
		return out
	var src: Unit = pending_deploy["unit"]
	var effs: Array = pending_deploy.get("effects", [])
	if i < 0 or i >= effs.size():
		return out
	var scope: String = str((effs[i] as Dictionary).get("scope", ""))
	var want_enemy: bool = scope == "enemy_unit"
	for u in units_on_board(_opposite(src.owner) if want_enemy else src.owner):
		if u == null or u.hp <= 0 or u.is_hq:
			continue
		out.append(u)
	return out


## 多目标版：targets[i] 作用于第 i 条待选特效。
##
## 【语义】一条特效对一个目标，按顺序配对；第 i 个目标只按第 i 条特效的 scope 校验。
## 少给目标不报错（缺的那些走自动目标），多给的目标忽略 —— UI 正常不会出现这两种，
## 但 API 层不应该因为差一个就整批失败（AI/脚本调用方不该为 UI 的计数负责）。
## 校验失败（目标已死 / 阵营不对）时返回 false 且**不动 pending**，UI 可以继续等。
func resolve_deploy_targets(targets: Array) -> bool:
	if not has_pending_deploy():
		return false
	var src: Unit = pending_deploy["unit"]
	var effs: Array = pending_deploy.get("effects", [])
	var n: int = mini(effs.size(), targets.size())
	for i in range(n):
		var t = targets[i]
		if not (t is Unit) or (t as Unit).hp <= 0:
			return false
		if not pending_deploy_targets_at(i).has(t):
			return false
	for i in range(effs.size()):
		var e: Dictionary = effs[i]
		var extra: Dictionary = {}
		if i < targets.size() and targets[i] is Unit:
			extra["target"] = targets[i]
		var fired: bool = _apply_effect_on_targets(src, e, extra, src.display_name)
		if fired:
			effect_engine.mark_fired_once(src, e)
	pending_deploy = {}
	_sweep_dead()
	return true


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


# ================================================================ 钳击（pincer）
#
# 【机制一句话】部署时指定一个友方单位当搭档；两者同时在场的期间，
# **双方都获得 X**；任意一方离场，双方同时失去 X。
#
# 【为什么状态记在 Battle 而不是 Unit】
# 链接天然是「两个单位之间」的关系，记在任何一方身上都要同步两份（必然不同步）。
# 放 Battle 里 + instance_id 做键，是唯一一份真相；Unit 一个字段都不用加，
# 于是 save/序列化/UI 快照全都不受牵连（它们本来也不序列化 buff 细节）。
#
# 【数据形态】cards.json 的单位卡写：
#   "pincer": "eff_xxx"                                   ← 字符串 = effects.json 的 effect id
#   "pincer": {"kind": "stat_mod", "stat": "attack", "value": 2}   ← 字典 = 直接给特效体
# 两种形状都吃（见 _pincer_spec_of）。字符串形状方便复用特效表、也方便配文案；
# 字典形状方便这种一次性的小加成，不用为了 +2 攻去 effects.json 里加一条。

## 把数据里的 pincer 字段归一化成一个特效字典；没有/不合法返回 {}。
##
## 归一化在读取时做一次、缓存住：stat_of 每次属性查询都会问一遍，
## 不要在热路径上反复查 effect_engine 的哈希表 + 做类型判断。
func _pincer_spec_of(unit: Unit) -> Dictionary:
	if unit == null:
		return {}
	var key := str(unit.id)
	if _pincer_spec_cache.has(key):
		return _pincer_spec_cache[key]
	# Card.from_dict 不认 pincer 字段（keywords 是 Array[String]，装不下字典），
	# 所以这里回到 cards.json 原始字典里读 —— 数据侧不用为了这个机制改 Card 类。
	# 读一次就缓存：stat_of 是热路径，每次属性查询都重读 JSON 会肉眼可见地变卡。
	var spec: Dictionary = _pincer_spec_from_raw(key)
	_pincer_spec_cache[key] = spec
	return spec


## 从 cards.json 的原始条目里取 "pincer"，两种形状都归一化成字典。
func _pincer_spec_from_raw(card_id: String) -> Dictionary:
	if not _pincer_raw_loaded:
		_pincer_raw_loaded = true
		_pincer_raw_cache.clear()
		var data := DataLoader.load_json("res://data/tables/cards.json")
		for item in data.get("cards", []):
			if typeof(item) != TYPE_DICTIONARY:
				continue
			var cid := str(item.get("id", ""))
			# 只留真的写了 pincer 的条目：绝大多数卡没有这个字段，
			# 全表塞进字典纯属浪费内存（100+ 条 vs 实际几条）。
			if cid != "" and item.has("pincer"):
				_pincer_raw_cache[cid] = item["pincer"]
	if not _pincer_raw_cache.has(card_id):
		return {}
	var raw = _pincer_raw_cache[card_id]
	# 形状一：字符串 → 当作 effects.json 的 effect id 去查。
	if typeof(raw) == TYPE_STRING:
		var eid := str(raw)
		if eid == "":
			return {}
		var e := effect_engine.get_effect(eid) if effect_engine != null else {}
		return e.duplicate(true) if not e.is_empty() else {}
	# 形状二：字典 → 直接用，但必须自带 kind，否则「效果」是什么都不知道。
	if typeof(raw) == TYPE_DICTIONARY:
		var d: Dictionary = (raw as Dictionary).duplicate(true)
		return d if str(d.get("kind", "")) != "" else {}
	return {}


## 运行时登记一张卡的钳击 X（覆盖 cards.json 里的值）。
##
## 存在的理由有两个，都不是「测试专用后门」：
##   ① 召唤物 / 令牌单位（`_summon_token_owner` 造出来的那些）不在 cards.json 里，
##      它们要表达「带钳击的召唤物」只能靠运行时登记；
##   ② 数据作者改完 cards.json 想立刻试效果时，不必重启，测试也能直接构造各种 X
##      （stat_mod / reduce_damage / damage_on_attack）验证三条消费路径都通。
## 传空字典等于注销。返回是否登记成功（spec 必须带 kind）。
func register_pincer_spec(card_id: String, spec: Dictionary) -> bool:
	if card_id == "":
		return false
	if spec.is_empty():
		_pincer_spec_cache.erase(card_id)
		return true
	if str(spec.get("kind", "")) == "":
		return false
	_pincer_spec_cache[card_id] = spec.duplicate(true)
	return true


## 该单位此刻**实际具有**的 X（没有就返回 {}）。
## 判定链：它自己有没有钳击链接 → 搭档是否仍在本方场上且活着 → 是则返回 X。
##
## 【这是整个机制的唯一判定点】所有消费方（属性/减伤/追加伤害）都从这里问，
## 于是「任意一方离场效果消失」只需要保证一件事：搭档查不到就返回 {}。
## 离场路径（阵亡 _sweep_dead / 回手 _recall_to_hand / 逼退 bounce）一条都不用改 ——
## 它们做完之后 board 里自然就没有这个单位了。
func pincer_active(unit: Unit) -> Dictionary:
	if unit == null or unit.hp <= 0 or unit.is_hq:
		return {}
	var partner = pincer_links.get(unit.get_instance_id(), null)
	if partner == null or not (partner is Unit):
		return {}
	var p: Unit = partner
	if p == unit or p.hp <= 0 or p.owner != unit.owner:
		return {}
	# 「同时处于场上」= 两个人都还插在棋盘格子里且 hp>0。
	# 【为什么用 position_of 而不是 units_on_board().has()】stat_of 是热路径：
	# AI 评分一个回合里会调它上千次，而 units_on_board 每次都要新建一个 Array
	# 再把三条线的单位全遍历一遍（这里要判两个人 = 两遍）。
	# position_of 只是 3×5 个引用比较、不分配，代价低一个量级。
	# 语义上等价：所有上场的单位（含召唤物）都走过 board.place。
	if p.hp <= 0 or board.position_of(p).is_empty():
		return {}
	if board.position_of(unit).is_empty():
		return {}
	var spec: Dictionary = pincer_specs.get(unit.get_instance_id(), {})
	if spec.is_empty():
		spec = _pincer_spec_of(unit)
	return spec


## 钳击给的属性加成（给 stat_of 调）。X 不是 stat_mod 时返回 0 ——
## 非属性类 X（damage-on-attack / shield）在各自的结算点处理，见 _pincer_extra_attack_damage。
func _pincer_stat_bonus(unit: Unit, stat: String) -> int:
	var spec := pincer_active(unit)
	if spec.is_empty():
		return 0
	if str(spec.get("kind", "")) != "stat_mod":
		return 0
	if str(spec.get("stat", "attack")) != stat:
		return 0
	return int(spec.get("value", 0))


## 钳击给的减伤（X 的 kind == reduce_damage 时）。
func _pincer_damage_reduction(unit: Unit) -> int:
	var spec := pincer_active(unit)
	if spec.is_empty() or str(spec.get("kind", "")) != "reduce_damage":
		return 0
	return int(spec.get("value", 0))


## 钳击给的「攻击时追加伤害」（X 的 kind == damage 或 damage_on_attack）。
## 返回追加的伤害点数，攻击结算里直接加到这一下上面。
func _pincer_extra_attack_damage(unit: Unit) -> int:
	var spec := pincer_active(unit)
	if spec.is_empty():
		return 0
	if str(spec.get("kind", "")) not in ["damage", "damage_on_attack"]:
		return 0
	return int(spec.get("value", 0))


## 该方现在是否有「等玩家指定钳击搭档」的单位。
## UI 轮询它决定要不要弹「选一个友军当钳击搭档」的面板。
func pincer_needs_target(owner: String) -> bool:
	var u = pincer_pending.get(owner, null)
	if u == null or not (u is Unit):
		return false
	var pu: Unit = u
	# 等待期间本单位可能已经被打死了（对面有反制/冲击）——那时就不该再让玩家点。
	if pu.hp <= 0 or pu.owner != owner:
		pincer_pending.erase(owner)
		return false
	return true


## 给 UI 用：当前正在等玩家指定搭档的那个单位（没有就返回 null）。
## UI 需要它的名字来画提示条「钳击：为 XX 指定搭档」，光有 bool 不够。
func pincer_pending_unit(owner: String) -> Unit:
	if not pincer_needs_target(owner):
		return null
	var u = pincer_pending.get(owner, null)
	return u if u is Unit else null


## 可选的搭档列表：本方存活单位，**排除总部、排除自己**。
## 返回 Array[Unit]（按 Board.LINES + 座位顺序），UI 直接拿去画高亮。
func pincer_targets(owner: String) -> Array:
	var out: Array = []
	var u = pincer_pending.get(owner, null)
	if u == null or not (u is Unit):
		return out
	var self_u: Unit = u
	if self_u.hp <= 0:
		return out
	for cand in units_on_board(owner):
		if cand == null or cand.hp <= 0:
			continue
		if cand.is_hq:
			continue          # 「友方单位」不含总部
		if cand == self_u:
			continue          # 不能指定自己
		out.append(cand)
	return out


## 执行「指定钳击搭档」。unit_id / partner_id 都接受单位 id（Unit.id，即卡 id）
## 或 instance_id 的字符串形式；UI 手上通常只有 Unit 引用，所以另外给了
## set_pincer_partner_unit() 的 Unit 版重载用法（见下）。
##
## 返回 false 的三种情况：找不到这个待指定单位 / 找不到这个搭档 / 搭档不合法。
func set_pincer_partner(unit_id: String, partner_id: String) -> bool:
	var u := _find_pincer_pending_unit(unit_id)
	if u == null:
		return false
	var p := _find_unit_by_any_id(u.owner, partner_id)
	if p == null:
		return false
	return _link_pincer(u, p)


## UI 更常用的入口：手上已经有 Unit 引用，直接传对象，省一次查找。
func set_pincer_partner_unit(unit: Unit, partner: Unit) -> bool:
	if unit == null or partner == null:
		return false
	return _link_pincer(unit, partner)


## 放弃指定：这个单位就是「没有钳击效果」—— 不报错、不补默认搭档、不留半截状态。
## 【为什么不自动给一个搭档】用户要的是「部署时指定」，玩家放弃就是放弃；
## 自动指派会让「指定」这个动作变得没有意义（也和小队里其它「可跳过」的部署效果口径一致）。
func cancel_pincer() -> void:
	pincer_pending.clear()


## 内部：真正建立双向链接 + 清掉待指定状态。
##
## 【X 取谁的】取**发起方**（部署出来的那个钳击单位）的 X，双方都吃这一个。
## 理由就是用户原话：「钳击：X 表示部署时指定一个友方单位…两者均具有 X 效果」——
## X 定义在钳击单位身上，搭档只是被指定的人，它不该把自己卡面上的东西再带进来。
## 一条链接上只有一个 X，判定点（pincer_active）读的也就是这一个，不会出现
## 「A 觉得自己有 +2 攻、B 觉得自己有减伤」这种两边各说各话的状态。
##
## 【为什么要先 _forget_pincer 双方】允许玩家给已经配对的单位换搭档（想改主意是合理的），
## 但必须先明确拆掉旧链接 —— 否则旧搭档会一直指着一个已经改嫁的单位，
## 它会「不知道自己已经没搭档了」，效果凭空继续存在（这正是最难查的那类 bug）。
func _link_pincer(u: Unit, p: Unit) -> bool:
	if u == null or p == null or u == p:
		return false
	if p.hp <= 0 or p.is_hq or u.is_hq:
		return false
	if p.owner != u.owner:
		return false
	# 必须真的在场上（防止 UI 传进来一个已经死掉/回手的引用）
	if not units_on_board(u.owner).has(p) or not units_on_board(u.owner).has(u):
		return false
	var ui := u.get_instance_id()
	var pi := p.get_instance_id()
	# 数据没配 X 时用兜底 +2 攻：卡面印着「钳击」却完全没效果是最糟的手感。
	var spec := _pincer_spec_of(u)
	if spec.is_empty():
		spec = DEFAULT_PINCER_SPEC.duplicate(true)
	# 先把双方身上可能存在的旧链接拆干净（换搭档 / 重复指定都不会留下悬空引用）
	_forget_pincer(u)
	_forget_pincer(p)
	# 【双向都写】A 的搭档是 B、B 的搭档是 A。
	# 只写一边的话「B 离场 → A 失效」能生效，但「A 离场 → B 失效」会漏掉 ——
	# 而用户明确要求「任意一方离场，效果消失」是对称的。
	pincer_links[ui] = p
	pincer_links[pi] = u
	pincer_specs[ui] = spec.duplicate(true)
	pincer_specs[pi] = spec.duplicate(true)
	pincer_pending.erase(u.owner)
	_log("%s与%s结成钳击" % [u.display_name, p.display_name])
	return true


## 在待指定池里按 id 找单位（接受 Unit.id 或 instance_id 字符串）。
func _find_pincer_pending_unit(unit_id: String) -> Unit:
	for owner in pincer_pending.keys():
		var u = pincer_pending[owner]
		if u is Unit and _unit_id_matches(u, unit_id):
			return u
	return null


## 在某一方的场上按 id 找单位（接受 Unit.id 或 instance_id 字符串）。
func _find_unit_by_any_id(owner: String, unit_id: String) -> Unit:
	for u in units_on_board(owner):
		if _unit_id_matches(u, unit_id):
			return u
	return null


func _unit_id_matches(u: Unit, unit_id: String) -> bool:
	if u == null or unit_id == "":
		return false
	if str(u.id) == unit_id:
		return true
	return str(u.get_instance_id()) == unit_id


## 部署时调用：这个单位带 pincer 吗？带的话决定「是进待指定状态」还是「直接放弃」。
##
## 【为什么 AI 不走待指定状态】AI 没有 UI 循环去点目标，挂在 pending 里会永远卡住
## （下一次部署还会把状态覆盖掉）。所以 AI 侧在这里当场挑搭档并立即 link。
##
## 【为什么场上没有合法搭档就不进待指定状态】
## 用户要求：「若没有合法搭档（场上只有它自己），则该单位部署时不进入待指定状态、
## 直接不获得钳击效果」。让玩家点一个空列表是最典型的无效交互。
func _on_deploy_pincer(nu: Unit) -> void:
	if nu == null or nu.is_hq:
		return
	# 只有卡面带 pincer 关键词、或数据里配了 pincer 字段的单位才走这套。
	var spec := _pincer_spec_of(nu)
	if not nu.is_pincer() and spec.is_empty():
		return
	# 先清掉「本方上一个还挂着的待指定状态」：一次只允许有一个待指定单位，
	# 否则后一次部署会静默覆盖前一次，前一个单位永远拿不到效果也没有任何提示。
	if pincer_pending.has(nu.owner):
		var old = pincer_pending[nu.owner]
		if old is Unit and old != nu:
			# 不静默吞掉：写进战报，玩家才知道「上一张的钳击因为没指定搭档而作废了」。
			_log("%s的钳击未指定搭档，已失效" % (old as Unit).display_name)
	pincer_pending.erase(nu.owner)
	var cands := _pincer_candidates(nu)
	if cands.is_empty():
		# 场上只有它自己 → 直接不获得效果，也不进待指定状态（不报错、不弹窗）。
		return
	# AI 自己挑：见 _ai_pick_pincer_partner 的注释（选攻击最高的那个）。
	if bool(ai_sides.get(nu.owner, false)):
		var pick: Unit = _ai_pick_pincer_partner(nu, cands)
		if pick != null:
			_link_pincer(nu, pick)
		return
	# 人类玩家：挂起等 UI 点目标。
	#
	# 【和 pending_deploy（指向性部署特效）的关系】两套状态互不相干、可以同时存在：
	# 一张卡既带「部署：为 1 个友军提供护盾」又带钳击时，UI 应当先把 deploy 那个
	# 目标点完（has_pending_deploy / resolve_deploy_target），再处理钳击
	# （pincer_needs_target / set_pincer_partner）。顺序反了也不会崩 ——
	# 两个字典各记各的，只是玩家的操作流会别扭。
	pincer_pending[nu.owner] = nu
	_log("%s已部署，请选择钳击搭档" % nu.display_name)


## 可选搭档（部署时用）：本方存活单位，排除总部与自己。
## 与 pincer_targets 的唯一区别是不依赖 pending 状态（部署瞬间就要算）。
func _pincer_candidates(nu: Unit) -> Array:
	var out: Array = []
	if nu == null:
		return out
	for cand in units_on_board(nu.owner):
		if cand == null or cand.hp <= 0 or cand.is_hq or cand == nu:
			continue
		out.append(cand)
	return out


## AI 挑搭档的规则：**场上攻击最高的友军**（同攻时取血量最高的，再同则取先入列的）。
##
## 为什么选攻击而不是血量：
##   X 的默认形态是 +攻，攻击高的单位再叠攻击，边际收益是「能否一击打死对面的大哥」，
##   这个门槛效应比「血厚再多扛一下」在实战里更值钱（AI 也更容易把它滚成胜势）。
##   血量高作 tie-break 是为了让同样攻击的两个兵里，活得久的那个拿加成 —— 少浪费。
func _ai_pick_pincer_partner(nu: Unit, cands: Array) -> Unit:
	var best: Unit = null
	for c in cands:
		var cu: Unit = c
		if best == null:
			best = cu
			continue
		var ca := stat_of(cu, "attack")
		var ba := stat_of(best, "attack")
		if ca > ba:
			best = cu
		elif ca == ba and cu.hp > best.hp:
			best = cu
	return best


## 内部：单位离场时清掉它的钳击链接与待指定状态。
##
## 【注意分工】「效果消失」**不靠**这里 —— 靠 pincer_active 每次现查搭档在不在场。
## 这里只做两件收尾：
##   ① 拆掉双向链接，让搭档那边也不再指向一个已经离场的对象（省内存、也让日志可读）；
##   ② 如果离场的正是「等玩家点搭档」的那个单位，把待指定状态一并清掉，
##      否则 UI 会一直显示一个可选列表，而列表的主人已经不在了。
func _forget_pincer(u: Unit) -> void:
	if u == null:
		return
	var ui := u.get_instance_id()
	var partner = pincer_links.get(ui, null)
	if partner is Unit:
		# 搭档那边也要断开 —— 单向清理会留下「B 指向已死的 A」，
		# 虽然 pincer_active 会挡住（查不到 A 就返回 {}），但那是一条依赖额外判定的隐式约束。
		pincer_links.erase((partner as Unit).get_instance_id())
	pincer_links.erase(ui)
	pincer_specs.erase(ui)
	for owner in pincer_pending.keys():
		if pincer_pending[owner] == u:
			pincer_pending.erase(owner)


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


# 【抉择拦截】有待抉择时，除了 resolve_choice 之外的玩家动作一律非法。
# 与 pending_deploy 的区别：pending_deploy 是「还能继续做别的、目标可以再点」，
# 抉择是「必须先把这一张选完」—— 牌已经打出去了、费用已扣、选项已经摆在桌上，
# 这时如果还能出别的牌，玩家会以为「这两个选项都不要了」，而那张牌其实已经没了。
func _choice_blocks() -> bool:
	return choice_pending()


func play_card(card: Card, target: Unit, at_pos: int = -1) -> bool:
	if card == null:
		return false
	if _choice_blocks():
		return false
	# 【价钱必须在结算之前锁死】"灵光乍现"（insight）这类卡的 effect 会把本回合
	# 指令折扣 +1，而扣费又用 cost_of_order 现算 —— 结果这张卡给自己打了折，
	# 花 2 费的卡只扣 1 点（全量指令审计 ao323 抓到）。先算再打。
	var _pay: int = cost_of_order(card, "player")
	if _pay > energy:
		return false
	# 【抉择卡】打出后不立刻生效：先扣费、进弃牌堆，然后把选项挂到 pending_choice 上，
	# 等玩家点选后由 resolve_choice 结算。没有目标参数的概念（选项自己决定作用于谁）。
	# 这段必须放在「单位卡/无目标指令卡」分支之前，否则抉择牌会被当成普通卡直接结算。
	if card.type == "order" and not card.choice.is_empty():
		var opts: Array = []
		for raw in card.choice:
			if typeof(raw) != TYPE_DICTIONARY:
				continue
			var o: Dictionary = (raw as Dictionary).duplicate(true)
			if not o.has("label"):
				o["label"] = card.display_name
			opts.append(o)
		if opts.is_empty():
			return false
		energy -= _pay
		hand.erase(card)
		_discard_of("player").append(card)
		_note_discard("player")
		pending_choice = {
			"owner": "player",
			"source_card": card,
			"options": opts,
		}
		_log("「%s」等待抉择" % card.display_name)
		return true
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
				# 【过盾】§42.4：主伤害先过元素盾，再 take_damage。
				var hp_hit: int = _absorb_by_shield(target, int(hit["damage"]),
					card.element, _shield_reaction_type(hit))
				var disc:int = target.take_damage(hp_hit)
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
	# 【抽成公共函数】原来这段 match 只写在这里，于是 `_play_order_for`（AI / PlayerAgent
	# 打指令卡的路径）永远拿不到第二段效果：o015 攻击力不 +1、o034 不弃对手牌库顶、
	# o054/o055/o059 不加护盾。现在两处都调 _apply_extra，行为完全一致。
	_apply_extra(src, card, target, e, extra)
	# 召唤类可以一次叫多个（旁白的注脚 = 2 个积木小人）
	var n := int(e.get("count", 1))
	if str(e.get("kind", "")) == "summon" and n > 1:
		for i in range(n - 1):
			var again := _summon_token(src, e.get("unit", {}))
			if again == null:
				break
			_log("%s：又召唤了%s" % [card.display_name, again.display_name])
	return true


## 结算指令卡的第二段效果（`effect.extra` 字段：shield1 / shield2 / buff_attack /
## draw / ramp1 / mill / heal_all1 / suppress）。
##
## 【为什么必须是公共函数】玩家路径 `_play_order_effect` 一直有这段，
## AI / PlayerAgent 走的 `_play_order_for` 却没有 —— 同一张卡换个人打，效果就少一段。
## 现在两处共用同一份实现，越改越不会分叉。
##
## 【为什么不写死 "player"】`src` 是施法方的总部，AI 打牌时它是敌方总部。
## 原来写死 "player" 的话，AI 打「额外抽 1 张牌」会给我方抽牌。一律用 src.owner 推。
func _apply_extra(src: Unit, card: Card, target: Unit, e: Dictionary, extra: Dictionary) -> void:
	var who: String = src.owner if src != null else "player"
	var foe: String = _opposite(who)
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
			_draw_into(who, 1)
			_log("%s：额外抽 1 张牌" % card.display_name)
		"ramp1":
			_gain(who, 1)
			_log("%s：额外获得 1 点指挥点" % card.display_name)
		"mill":
			var deck := _deck_of(foe)
			if not deck.is_empty():
				_discard_of(foe).append(deck.pop_back())
			_log("%s：对手额外弃 1 张牌" % card.display_name)
		"heal_all1":
			for t in units_on_board(who):
				t.heal(1)
			_log("%s：额外全体恢复 1 点生命" % card.display_name)
		"suppress":
			if target != null:
				target.add_buff(Buff.make("suppressed", 1, 1))
				# 【bug 修复】这里原来写的是 card.owner —— Card 类**没有 owner 属性**
				# （它是牌库里的数据对象，不是场上的 Unit），于是带目标打出
				# o011「愚人众的阴谋」直接抛
				# `Invalid access to property or key 'owner' on RefCounted (Card)`，
				# 卡留在手里打不出去。施法者归属要用 src（= 我方总部 Unit）。
				if src != null and target.owner != src.owner:
					charge_event(src.owner, "suppress_enemy")
				_log("%s：额外压制%s" % [card.display_name, target.display_name])
		_:
			pass


## 我方打出一张指令卡时，扫描敌方（以及任何挂着 on_enemy_order 的单位）触发特效。
## 「谁的视野里我打了指令」= 敌方单位的 on_enemy_order 全部触发。
func _dispatch_enemy_order_hooks() -> void:
	for u in units_on_board("enemy"):
		_dispatch_effects(u, EffectEngine.TRIGGER_ON_ENEMY_ORDER)


## source 可选：传入「谁打的」后，星烁/月耀祝福才判得全（攻守双方的祝福都算）。
## 不传时只看目标身上的祝福 —— 这正是七圣召唤官方月曜的判据（「敌方**受到**…反应时」），
## 所以 UI 的伤害预览（src/ui/battle_screen.gd 只传目标）不会算错基础反应，
## 只是在「我方带祝福、目标不带」时看不到升级版，属于显示的保守估计。
## 元素盾（§42.4）的唯一吸收口：三个伤害入口都必须走这里，不许各写一份。
## 返回**真正打到血上**的伤害；盾在时全挡、不分元素，只按系数削盾。
## 【顺序】compute_damage 已扣完防御 → 这里过盾 → 调用方 take_damage（先数值盾后 HP）。
func _absorb_by_shield(target: Unit, damage: int, element: String, reaction_type: String) -> int:
	if target == null or damage <= 0:
		return maxi(0, damage)
	var r := target.absorb_elemental_shield(damage, element, reaction_type)
	if int(r.get("absorbed", 0)) > 0:
		if bool(r.get("broken", false)):
			_log("%s的元素盾被打破（吸收 %d 点）" % [target.display_name, int(r.get("absorbed", 0))])
		else:
			_log("%s的元素盾吸收 %d 点，盾量 → %.2f" % [
				target.display_name, int(r.get("absorbed", 0)), float(r.get("shield_left", 0.0))])
	return int(r.get("hp_damage", damage))


## 从 compute_damage 的返回里取出「给盾用的反应类型」。
## 【为什么不能直接用 reaction_type】感电/冻结在 reactions.json 里 type 写的是
## transformative，但 consume == 0（共存型）—— 盾表里它走 0.5 那一档，不是 2.0。
func _shield_reaction_type(d: Dictionary) -> String:
	var name := str(d.get("reaction", ""))
	if name == "":
		return ""
	if float(d.get("consume", 0.0)) <= 0.0:
		return "coexist"
	return str(d.get("reaction_type", ""))


func compute_damage(base_power: int, element: String, target: Unit, source: Unit = null) -> Dictionary:
	var d := Damage.compute(base_power,element,target,reaction_table,_reaction_tiers(source,target))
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
	# 钳击的 X（kind == stat_mod 时）。放在最后、且**每次查询都重新判定搭档在不在场**，
	# 所以「搭档离场 → 属性立刻回落」是自动成立的，不需要任何离场钩子。
	res += _pincer_stat_bonus(unit, stat)
	return res


## 临时攻击力「鼓舞」：挂 rally buff（每层 +1 攻，duration 回合后自动消失）。
## 为什么不写 t.attack：永久加攻在 stat_of 里每回合都吃一遍，会滚雪球；
## 七国所有「全体 +1/+2 攻」的 payoff 原先都是永久，这是胜率被顶高的根因。
## 单点上限 5 层，防止「每回合 +2 攻」在同一个人身上堆成免疫级大哥。
func _add_rally(t: Unit, value: int, duration: int) -> void:
	if t == null or t.hp <= 0:
		return
	# 总部没有攻击力，挂鼓舞只会在战报里刷「强化了沫芒宫」这种噪音。
	if t.is_hq:
		return
	var v := maxi(1, value)
	var d := maxi(1, duration)
	var cur := 0
	for b in t.buffs:
		if str(b.kind) == "rally":
			cur = int(b.stacks)
			break
	var add := mini(v, maxi(0, 5 - cur))
	if add <= 0:
		return
	t.add_buff(Buff.make("rally", d, add))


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
	red = mini(3, red)
	# 钳击的 X 也可能是减伤（kind == reduce_damage）。同样每次现算：
	# 搭档一离场，下一次挨打时这条就自动不生效了。
	red += _pincer_damage_reduction(unit)
	return red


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
		# 【钳击已从这里移走】
		# 旧实现是「同线左右两侧都有友军 → 本人 +2 攻」，那只是站位加成，
		# 和用户要的「部署时指定一个搭档、两者共享 X、任意一方离场即消失」不是一回事。
		# 两套语义叠在一起玩家根本读不懂，所以整块删掉，改由 _pincer_stat_bonus 结算。
		# 新实现必须在 stat_of 里**动态**问一次搭档是否还在场 —— 不能部署时一次性加属性，
		# 否则搭档死了加出去的攻击力不会还回来（那正是用户点名要避免的 bug）。
		# 站位奖励（蒙德专属）：己方场上带 alpine / pincer 的单位 ≥1 个时它们自己 +1，
		# ≥3 个时 +2。这是用户点名的「钳击/山地够多应当具有奖励机制」。
		#
		# 【2026-12-12 两个 bug 一起修】
		#  1. **没有国家门禁**。注释写着「蒙德专属」，代码却对七国一视同仁 ——
		#     任何国家场上只要有 1 个山地/钳击单位，全军每个单位都白拿 +1 攻。
		#     这是 deck_01 在牌组矩阵里打出 86%、蒙德 92% 的主因（不是国情值）。
		#  2. **加成发给了所有人**。设计文档写的是「全体**这些**单位攻击力 +1」，
		#     即只有带 alpine/pincer 的单位自己吃。发给全军等于一个 1 费单位
		#     给全场永久 +1，比任何总部技能都强。
		# 现在：只有蒙德、且只有本人带 alpine/pincer 才吃。
		#
		# 【2026-12-13 钳击重做后的收窄】统计口径里不再算 pincer，只看 alpine。
		# 理由：pincer 现在是一个「两两配对、共享 X」的机制，它的强度已经由 X 自己表达；
		# 再让「场上有几个带钳击的单位」给本人发 +1/+2，等于同一张卡吃两遍收益，
		# 而且玩家看到「钳击」时无法预期还有一笔暗账。这条奖励回归它的本意：山地流。
		if str(nation_id.get(unit.owner, "")) == "mondstadt" and unit.is_alpine():
			var stance := 0
			for u in units_on_board(unit.owner):
				if u != null and u.hp > 0 and u.is_alpine():
					stance += 1
			# 门槛低是对的（AI 不会主动摆位），但只对本人生效后不再超模。
			if stance >= 3:
				res += 2
			elif stance >= 1:
				res += 1
	elif stat == "defense":
		# 固守：防御 +2（它同时也被禁止移动）
		if unit.is_entrenched():
			res += 2
	return res


## 反应档位解析（2026-12-10：星烁 stellar / 月耀 lunar）。
##
## 把攻守双方的祝福合成一份「查表优先级」交给 Damage：先目标、后施加方。
## 为什么目标优先：七圣召唤官方的月曜原文是「**敌方受到**感电/绽放/结晶(水)反应时改为月曜版」——
## 转换的判据是挨打的一方身处该祝福的领域；而施加方自带祝福时打出的反应也该升级，
## 所以两边都算，只是先看目标。
##
## 返回空数组 = 没有任何祝福 → Damage 只查 reactions 基础表，与改动前逐字节一致。
## 传 null 也安全（特效伤害 / 场地伤害可能没有 source）。
func _reaction_tiers(source: Unit, target: Unit) -> Array:
	var out: Array = []
	for u in [target, source]:
		if u == null:
			continue
		# 祝福由数据声明（reactions.json 的 blessings 段），可以挂在词条或常态特效上，
		# 也可以由脚本/测试直接写 unit.reaction_tier 指定。见 ReactionTable.blessing_of。
		var t := reaction_table.blessing_of(u)
		if t != "" and not out.has(t):
			out.append(t)
	return out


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
##
## 2026-12-10：查表改成「先档位、后基础」（Damage.pick_reaction）。
## 档位来自攻守双方的祝福；没有祝福时 pick_reaction 落回 get_reaction，
## 所以老反应（19 条）的结算路径完全没有变化。
func _apply_aura(target: Unit, element: String, amount: float, source: Unit = null) -> void:
	if target == null or element == Element.NONE:
		return
	if target.is_immune(element):
		return
	var tiers := _reaction_tiers(source, target)
	var idx := Damage.find_reaction_slot(element, target, reaction_table, tiers)
	var residual: float = amount
	if idx >= 0:
		var other := str(target.auras[idx].get("element", Element.NONE))
		var act := Damage.pick_reaction(element, other, reaction_table, tiers)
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
								# 【反应附加伤害也必须过盾】§42.4 坑：直接 take_damage 会绕过盾，
								# 导致「一发蒸发把 12U 盾只削 6」而不是 9。
								var rtype := "coexist" if consume <= 0.0 else str(act.get("type", ""))
								var real: int = target.take_damage(
									_absorb_by_shield(target, extra, element, rtype))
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
		# 【innate 槽不许在这里扣 consume】盾量只由 absorb_elemental_shield 管，
		# 否则一发反应会被算两遍（盾被扣两次）。反应本身照常触发。
		if bool(target.auras[idx].get("innate", false)):
			residual = 0.0 if consume > 0.0 else amount
		else:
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
	if _choice_blocks():
		return false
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
			# 【bug 修复】nations.json 里璃月的 charge_rules 有 {"event":"ramp","value":1}，
			# 但这条分支以前从不打点 → 璃月永远只能靠 turn_start 涨国情值，6 点档
			# 「千岩不移」在一局 10 回合内根本到不了。这里补上打点。
			charge_event(src.owner, "ramp")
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
	# 【verdict 的「有没有真打中」前置判定】
	# verdict 分支在「目标未立案」时会 `continue` 跳过 —— 但循环照常走完、函数照常
	# 返回 true。对 auto-payoff 时代无所谓（白送的效果，打空也无所谓），
	# 但对**消耗式**是致命的：玩家花 4 点，场上没有任何已立案敌人，点数照扣、
	# 效果零，然后 `use_nation_payoff` 看到 true 就不退款。
	# 这里提前判一次：一个已立案的敌方单位都没有就直接 false（→ 触发退款）。
	# 注意只拦「没有可定罪对象」这一种，不改变「有对象但被跳过」之外的语义。
	if kind == "verdict":
		var has_marked := false
		for cand in units_on_board(_opposite(src.owner)):
			if cand == null or cand.hp <= 0 or cand.is_hq or cand.marked <= 0:
				continue
			has_marked = true
			break
		if not has_marked:
			_log("%s的「%s」无法定罪（场上没有已立案的敌方单位）" % [
				who_name, str(e.get("name", ""))])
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
				_effect_damage(t, value, str(e.get("element", "")), src, str(e.get("name", "")),
					who_name, float(e.get("aura_amount", 1.0)), bool(e.get("pierce", false)))
			"heal":
				t.heal(value)
				_log("%s的「%s」为%s恢复 %d 点生命" % [who_name, str(e.get("name", "")), t.display_name, value])
			"shield":
				t.shield += value
				_log("%s的「%s」为%s添加 %d 点护盾" % [who_name, str(e.get("name", "")), t.display_name, value])
			"stat_mod":
				# 【临时攻击力】写 duration 的就是「鼓舞」：不写死 t.attack，而是挂一个
				# rally buff（每层 +1 攻、到期自动消失）。这不是装饰 ——
				# 永久 +攻在 stat_of 里每回合都吃一次，等于滚雪球，七国里所有
				# 「T3/T6 全体 +1 攻」的 payoff 都是这么把胜率顶到 70%+ 的。
				# 不写 duration 的（老卡、武器、动员）行为完全不变。
				var dur := int(e.get("duration", 0))
				if str(e.get("stat", "")) == "attack" and dur > 0:
					_add_rally(t, value, dur)
				elif str(e.get("stat", "")) == "attack":
					t.attack += value
				var vd := int(e.get("value_defense", 0))
				if vd > 0:
					t.max_hp += vd
					t.hp += vd
				_log("%s的「%s」强化了%s" % [who_name, str(e.get("name", "")), t.display_name])
			"suppress":
				# 压制 = 下回合不能行动（挂 action 时机的 disable，回合开始的 _settle_status 会 block_actions）
				t.add_buff(Buff.make("suppressed", 1, 1))
				# 【bug 修复】枫丹的 charge_rules 里写了 {"event":"suppress_enemy"}，
				# 但压制从来不打点 → 枫丹五条涨点规则里有一条是死的。只在压到敌人时记。
				if t.owner != src.owner:
					charge_event(src.owner, "suppress_enemy")
				_log("%s的「%s」压制了%s" % [who_name, str(e.get("name", "")), t.display_name])
			"bounce":
				# 【逼退规则（用户定稿）】
				#   · 目标是前线单位 → 退回它自己的支援阵线；支援阵线已满 → 退回所有者手牌
				#   · 目标是支援阵线单位 → 直接退回所有者手牌
				# 【bug 修复 · 第三道保险】总部不是「单位」，不能被逼退。
				# 这里必须自己再拦一次：bounce 还能从 on_deploy / 指令卡 / 自动选靶进来，
				# 不经过 use_hq_active / use_unit_active 的目标校验。总部一旦被 _remove_unit，
				# _hq_dead() 拿到 null → is_over() 永远 false（死局），所以宁可在最底层硬拦。
				if t.is_hq:
					_log("%s的「%s」对总部无效" % [who_name, str(e.get("name", ""))])
					continue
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
				# 【fmt bug】占位符只有 3 个（%s「%s」…%d），参数却给了 4 个，
				# 于是 %d 吃到 t.display_name（字符串）→
				# "String formatting error: a number is required."，整行日志打不出来。
				# 修法：把单位名并进第二个 %s，数值留给 %d。
				_log("%s的「%s」立起守域（%d 回合）" % [
					who_name, "%s·%s" % [str(e.get("name", "")), t.display_name], t.taunt])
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
			"attach":
				# 【2026-12-13 新增】纯元素附着（不带伤害）。
				# 用户原话：「体现不出来元素反应的特性，可以给予更多的元素附着类buff，
				# 削弱一点伤害类buff」。之前要让一个单位挂上元素，唯一途径是打一次
				# 带 element 的伤害 —— 也就是必须先掉血。附着型 buff 的语义是
				# 「只挂元素、不掉血」，这正是让元素反应真能打出来的关键：
				# 先手贴一个水，下回合火伤直接蒸发，而不是两边一见面就互相秒杀。
				#
				# element 缺省取施法者自己的元素（这样最符合直觉：
				# 「火法师给队友挂火」不需要在数据里重复写 element）。
				var a_el := str(e.get("element", ""))
				if a_el == "":
					a_el = src.element
				if a_el == "" or a_el == Element.NONE:
					_log("%s的「%s」没有可附着的元素" % [who_name, str(e.get("name", ""))])
					continue
				# 风/岩不附着（原神规则：风岩是「扩散/结晶」的介质，自己不残留）。
				# 这条过滤本来在 Unit.add_or_refresh_aura 里也有一份，但那里是静默
				# 返回，玩家只会看到「技能放了但什么都没发生」。这里提前判一次并写日志。
				if a_el == Element.WIND or a_el == Element.GEO:
					_log("%s的「%s」：%s不能附着，改为直接结算反应" % [
						who_name, str(e.get("name", "")), Element.display_name(a_el)])
				_apply_aura(t, a_el, maxf(1.0, float(e.get("aura_amount", value if value > 0 else 1))), src)
				_log("%s的「%s」为%s附着%s" % [
					who_name, str(e.get("name", "")), t.display_name, Element.display_name(a_el)])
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
				# 【fmt bug】占位符 2 个（%s「%s」），参数给了 3 个 → 多一个未使用参数，
				# 引擎报 "not all arguments converted during string formatting"。
				_log("%s的「%s」架起镜反" % [
					who_name, "%s·%s" % [str(e.get("name", "")), t.display_name]])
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
				# 【为什么要在结算里自己找目标】枫丹的「有罪判决」是**国情值 payoff**：
				# 达到阈值就自动结算，没有玩家点目标，extra 是空的 —— 而 _fill_target
				# 走的是 _auto_target（「血最少的敌方单位」），它**不保证**挑到已立案的那个人。
				# 不在这一层兜底，新 payoff 就会对着一个未立案单位放空炮、只写一行
				# 「无法定罪（未立案）」，这条流派专属特效等于不存在（独立复核 P1-2）。
				# 语义不放松：**只能打已立案的敌人**，找不到就跳过，绝不退化成「随便打一个」。
				# 例外：玩家在 UI 里亲手点了一个未立案目标时不改判 —— 那是他自己选的，
				# 把伤害偷偷挪到另一个单位身上比打空更难理解。
				if t.marked <= 0 and not (extra.get("_player_target") is Unit):
					for cand in units_on_board(_opposite(src.owner)):
						if cand == null or cand.hp <= 0 or cand.is_hq or cand.marked <= 0:
							continue
						t = cand
						break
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
	if _choice_blocks():
		return false
	if attacker == null or target == null:
		return false
	# 【单一真源】全部判据都在 _can_attack()，legal_attacks() 用的是同一份实现。
	# 原来这里自己写了一份，和 legal_attacks 的版本漂移出三条判据（烟幕/隐蔽/守域），
	# 见 _can_attack 的注释。现在只留这一行，两边不可能再分叉。
	# log_reject=true：只有真正尝试攻击时才把「守域拦截」写进战报；
	# UI 每次刷新都会调 legal_attacks，那里不能刷日志。
	if not _can_attack(attacker, target, true):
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
	# 钳击的 X 如果是「攻击时追加伤害」（kind == damage_on_attack / damage），
	# 这里把它并进这一下的面板攻击力。为什么并进 base_power 而不是打完再补一刀：
	# 并进来它就和普通攻击走同一条公式（元素、反应、减伤、过盾全都一致），
	# 打完再补一刀会绕过反应与盾，卡面写着「攻击 +N」实际却是「额外 N 点穿透」。
	var pincer_atk: int = _pincer_extra_attack_damage(attacker)
	if pincer_atk > 0:
		_log("%s的钳击生效：本次攻击 +%d" % [attacker.display_name, pincer_atk])
	var dam:Dictionary = compute_damage(stat_of(attacker,"attack") + pincer_atk,
		attacker.element, target, attacker)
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
	# 【过盾】§42.4 入口 2：attack_unit 主伤害
	var main_hit: int = _absorb_by_shield(target, int(dam["damage"]), attacker.element, _shield_reaction_type(dam))
	var disc:int = target.take_damage(main_hit)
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
		var hurt:Dictionary = compute_damage(stat_of(target,"attack"),target.element,attacker,target)
		# 【过盾】§42.4 入口 3：反击
		var counter_hit: int = _absorb_by_shield(attacker, int(hurt["damage"]), target.element, _shield_reaction_type(hurt))
		var rdisc:int = attacker.take_damage(counter_hit)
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
## aura_amount：本次伤害附带多少元素附着（缺省 1U = 普通附着）。
## 数据里 ord_fire_burst「造成 5 点伤害并附着 2U 火元素」要靠它，否则卡面写 2U、
## 实际只挂 1U —— 正是「卡面与实际不符」那类 bug 的源头。
func _effect_damage(t: Unit, value: int, element: String, src: Unit,
		e_name: String, who_name: String, aura_amount: float = 1.0,
		pierce: bool = false) -> int:
	if t == null or t.hp <= 0 or value <= 0:
		return 0
	# 【穿透（pierce）】七圣的「穿透伤害」定义就是「护盾/减伤都挡不住，直接掉血」。
	# 引擎里原来只有 splash（反应波及，只打同线其它单位、打不到目标自己）和
	# _damage_standby —— 没有一个能表达「对所有敌方单位造成 N 点穿透伤害」。
	# 所以给特效加 pierce 标记（g026 甘雨的降众天华），在这里跳过减伤三件套与元素盾，
	# 直接扣 hp：否则 1 点护盾就能把 2 点穿透伤害全吃掉，卡面承诺当场失效。
	if pierce:
		var pierced: int = mini(value, t.hp)
		t.hp = maxi(0, t.hp - value)
		_log("%s的「%s」对%s造成 %d 点穿透伤害" % [who_name, e_name, t.display_name, pierced])
		if element != "" and element != Element.NONE and t.hp > 0:
			_apply_aura(t, element, maxf(1.0, aura_amount), src)
		if pierced > 0:
			_note_damaged(t, pierced)
		if t.hp > 0 and _damaged_depth < 8:
			_damaged_depth += 1
			_dispatch_effects(t, EffectEngine.TRIGGER_ON_DAMAGED, {"target": src})
			_damaged_depth -= 1
		return pierced
	# 减伤三件套与 attack_unit:3026 保持完全一致，改一处必须同步另一处。
	var red := 0
	if not t.is_hq:
		red = effect_engine.damage_reduction(t) + _keyword_damage_reduction(t) \
			+ _field_damage_reduction(t.owner)
	var applied: int = maxi(0, value - red)
	# 【过盾】特效/技能伤害也走元素盾（盾挡的是「全部伤害」，不分来源）
	var shield_hit: int = _absorb_by_shield(t, applied, element, "")
	var dealt: int = t.take_damage(shield_hit)
	if red > 0 and applied >= 0:
		_log("%s的减伤抵消了 %d 点" % [t.display_name, mini(red, value)])
	_log("%s的「%s」对%s造成 %d 点伤害" % [who_name, e_name, t.display_name, dealt])
	# 元素伤害要挂附着 —— 否则「冰元素伤害」永远不反应。
	if element != "" and element != Element.NONE and t.hp > 0:
		_apply_aura(t, element, maxf(1.0, aura_amount), src)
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
	# 钳击：把这条链接拆掉。**不是**为了「效果消失」（那个由 pincer_active 动态判定），
	# 而是为了不把死单位一直挂在字典里 —— RefCounted 会被引用住，整局跑下来是纯泄漏。
	_forget_pincer(u)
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
				# 【盾重生放最后】§42.6：这回合刚回来的盾不会被同一回合的 dot 再打掉。
				if u.tick_innate_shield():
					_log("%s的元素盾重新凝聚" % u.display_name)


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


## 攻击目标的**全量候选序列**（无攻击者上下文，所以只能做粗排）。
##
## 历史上的语义（tests/ai_guard_test.gd 的三档清单）必须保留：
##   守域单位（有就只给它）> 未被守护的普通单位 > Guard 单位 > 总部（按需前插）。
## 现在排序细节（威胁分、总部什么时候压血）交给 AIBrain，这里只做类型转换 +
## 兜住"必须只剩一个能打的也得能打"的边界。
##
## tools/unit_audit.gd 直接调它并断言"炮兵够得着的玩家支援线在候选里"，
## 所以它必须仍然返回**所有**可达目标，不能只返回最优的一个。
func _ai_attack_targets(owner:String) -> Array[Unit]:
	var out: Array[Unit] = []
	var ranked: Array = _ai_brain_for().rank_attack_targets(self, owner)
	for u in ranked:
		if u is Unit and (u as Unit).hp > 0:
			out.append(u)
	return out


## 让一个单位打一次（兼容层）。目标序列来自 AIBrain，依次试打 ——
## 首选被烟幕/守域挡掉时自动退到次选，不白扔攻击。
func _ai_attack(unit:Unit, owner:String) -> bool:
	if unit == null: return false
	if unit.owner != owner: return false
	if _energy_of(owner) < unit.operation_cost: return false
	if unit.has_attacked: return false
	var brain := _ai_brain_for()
	var cands: Array = brain.ordered_attack_candidates(self, unit, owner)
	for c in cands:
		var t: Unit = c
		if t == null or t.hp <= 0:
			continue
		if attack_unit(unit, t):
			return true
	brain.mark_attack_failed(unit)
	return false
