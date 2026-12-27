class_name PlayerAgent
extends RefCounted
## PvP / AI 统一操作代理：代表「一个玩家」。
##
## 设计目标（用户原话）：
##   「准备一下写 pvp 模式的接口，以后 ai 可能直接使用 pvp 模式进行测试
##     （要能和玩家一样操控游戏，而不是直接从底层修改牌桌状态）」
##
## ================================================================ 三条铁律
##
## 1) **只走动作入口，不碰数据**。
##    本类绝不写 board.slots / unit.hp / battle.energy 这类状态字段。
##    每一个动作最终都落到 core 已有的结算函数上（和 UI 完全同一条路径）：
##      play_card / move_unit / attack_unit / use_unit_active / use_hq_active /
##      recall_unit / play_counter / end_player_turn（敌方侧是 _begin_turn）。
##
## 2) **先验证，再执行**。
##    do_action() 不做「试了才知道」：它先把请求拿去和 legal_actions() 当前返回的
##    合法动作集逐条比对（legal_actions 内部会调 battle.snapshot() 与
##    legal_moves / legal_attacks / active_skills_of / cost_of_order 这些只读查询），
##    对不上就直接返回 {"ok": false, "reason": ...}，core 一次都不会被调用。
##
## 3) **view() 是纯读**。
##    连调两次必须完全一致。这一点被 tools/pvp_check.gd 逐步断言。
##    另外 view() 只给「这一方该看到的东西」：对手手牌不可见，
##    对手反制席也不可见（core 的 snapshot 已经把 counter_count.enemy 置 -1）。
##
## ================================================================ 单步模式
##
## core 里原本写死了 AI（Battle._ai / ai_step）。PvP 走的是**另一条路**：
##   battle.ai_sides = {"player": false, "enemy": false}
## 两个玩家都交给外部驱动，ai_step() 对两边都恒为 no-op（见 battle.gd:938 的守卫）。
## 于是节奏完全由调用方掌握：
##   谁 is_my_turn() 为真，谁就从 legal_actions() 里挑一个 do_action()。
##
## ================================================================ 敌方侧的一个已知 API 缺口
##
## Battle.play_card() 在 battle.gd:1982 把 owner 硬编码成了 "player"，
## 所以「敌方玩家」没有等价的公开入口。本类对敌方侧用 battle.call() 调 core 的
## 同名结算函数（_deploy_unit / _play_field_card / _play_order_for），
## 那是 _ai() 自己也在走的那条路 —— 仍然是「动作入口」，不是「改数据」。
## 真正干净的解法是给 play_card 加一个 owner 参数（见 docs/pvp-api.md 第 8 节）。

## 该代理代表哪一方："player"（默认，真人位）或 "enemy"（PvP 的对手位）。
var _side: String = "player"
var _battle = null
var _last_error: String = ""
## do_action() 被调用过多少次（计数，只增）。
##
## 【为什么要有这个计数】「AI 必须走玩家同一条路径」是一条**架构约束**，
## 而架构约束光靠注释是守不住的 —— 有人图省事在 battle.gd 里直接调
## _deploy_unit() 也不会让任何功能测试变红。这个计数器让
## tools/check_ai_agent_path.gd 能直接断言「AI 做的每个动作都经过本类」，
## 把约束变成会变红的检查。
var do_action_calls: int = 0
## do_action() 里请求被 legal_actions() 拒绝的次数（正常应为 0）。
var do_action_rejects: int = 0


## side = "player"（默认，真人位）或 "enemy"（PvP 的对手位）。
## 传错值不报错，静默回落到 "player"（PvP 控制器不该因为一个字符串把整局打断）。
func _init(battle_ref, side: String = "player") -> void:
	_battle = battle_ref
	_side = "enemy" if side == "enemy" else "player"


# ================================================================ 只读视图

## 该玩家能看到的全部信息（手牌 / 能量 / 场面 / 合法动作）。
##
## 返回字典的键（**稳定契约**，AI 与测试可以直接依赖）：
##   side                 "player" / "enemy"
##   my_turn              现在是不是轮到这一方
##   turn / turn_owner    公开的回合信息
##   opening_phase        是否还在换牌阶段
##   is_over / outcome    core 原始结论（outcome 是「玩家视角」的 WIN/LOSE）
##   result               **本代理视角**的结论：WIN / LOSE / RUNNING
##   energy / max_energy  自己的指挥点（敌方侧 max 未知时等于 energy，见 docs）
##   hand / hand_size     自己的手牌（对手手牌永远不出现）
##   opponent_hand_size   对手手牌**张数**（这是公开信息：桌面上的牌背）
##   deck_left            自己牌库剩余张数
##   discard              自己的弃牌堆
##   lines                三条阵线的完整陈列（这里面的 Unit 是活对象，只读）
##   my_units/ enemy_units 双方场上单位（含总部，顺序稳定）
##   hq_hp / hq_max / opponent_hq_hp / opponent_hq_max
##   nation               自己的国情包（对手的 charge 数值不暴露）
##   fields               自己的场地
##   counter_count        自己的反制席张数
##   active_used          自己本回合已用的主动技能 key
##   log_lines            战报（对手看不到的那部分本来就不进 log_lines）
##   legal_actions        == legal_actions()（方便 AI 一次拿全）
func view() -> Dictionary:
	if _battle == null:
		return {
			"side": _side, "my_turn": false, "turn": 0, "turn_owner": "",
			"opening_phase": false, "is_over": true, "outcome": "RUNNING",
			"result": "RUNNING", "energy": 0, "max_energy": 0,
			"hand": [], "hand_size": 0, "opponent_hand_size": 0,
			"deck_left": 0, "discard": [], "lines": {},
			"my_units": [], "enemy_units": [],
			"hq_hp": 0, "hq_max": 0, "opponent_hq_hp": 0, "opponent_hq_max": 0,
			"nation": {}, "fields": [], "counter_count": 0,
			"active_used": [], "log_lines": [], "legal_actions": [],
		}
	var sheet: Dictionary = _battle.snapshot()
	var is_p: bool = _side == "player"
	var foe: String = "enemy" if is_p else "player"

	# ---- 手牌：只给自己的
	var my_hand: Array = (sheet.get("hand", []) as Array) if is_p else (sheet.get("enemy_hand", []) as Array)
	var foe_hand: Array = (sheet.get("enemy_hand", []) as Array) if is_p else (sheet.get("hand", []) as Array)

	# ---- 能量
	var my_energy: int = int(sheet.get("energy", 0)) if is_p else int(sheet.get("enemy_energy", 0))
	# core 的 snapshot 没有导出 enemy_max_energy（见 docs/pvp-api.md 第 8 节）。
	# 敌方侧先用「当前值」顶上：AI 真正关心的是「还够不够付这张卡」，那用当前值就够。
	var my_max: int = int(sheet.get("max_energy", 0)) if is_p else my_energy

	# ---- 总部
	var hq_hp: int = int(sheet.get("player_hq_hp", 0)) if is_p else int(sheet.get("enemy_hq_hp", 0))
	var hq_max: int = int(sheet.get("player_hq_max", 0)) if is_p else int(sheet.get("enemy_hq_max", 0))
	var foe_hq_hp: int = int(sheet.get("enemy_hq_hp", 0)) if is_p else int(sheet.get("player_hq_hp", 0))
	var foe_hq_max: int = int(sheet.get("enemy_hq_max", 0)) if is_p else int(sheet.get("player_hq_max", 0))

	# ---- 国情：只给自己的那一包（对手在攒多少是暗信息）
	var nation_all: Dictionary = sheet.get("nation", {}) as Dictionary
	var my_nation: Dictionary = nation_all.get(_side, {}) as Dictionary
	if typeof(my_nation) != TYPE_DICTIONARY:
		my_nation = {}

	var fields_all: Dictionary = sheet.get("fields", {}) as Dictionary
	var my_fields: Array = fields_all.get(_side, []) as Array
	if typeof(my_fields) != TYPE_ARRAY:
		my_fields = []

	var used_all: Dictionary = sheet.get("active_used", {}) as Dictionary
	var my_used: Array = used_all.get(_side, []) as Array
	if typeof(my_used) != TYPE_ARRAY:
		my_used = []

	var counters: Dictionary = sheet.get("counter_count", {}) as Dictionary
	var my_counters: int = int(counters.get(_side, 0))

	var raw_outcome: String = str(sheet.get("outcome", "RUNNING"))
	var my_result: String = _flip_outcome(raw_outcome)

	return {
		"side": _side,
		"my_turn": is_my_turn(),
		"turn": int(sheet.get("turn", 0)),
		"turn_owner": str(sheet.get("turn_owner", "")),
		"opening_phase": bool(sheet.get("opening_phase", false)),
		"is_over": bool(sheet.get("is_over", false)),
		"outcome": raw_outcome,
		"result": my_result,
		"energy": my_energy,
		"max_energy": my_max,
		"hand": my_hand.duplicate(),
		"hand_size": my_hand.size(),
		"opponent_hand_size": foe_hand.size(),
		"deck_left": int(sheet.get("deck_left", 0)) if is_p else int(sheet.get("enemy_deck_left", 0)),
		"discard": _own_discard(sheet, is_p),
		"lines": sheet.get("lines", {}),
		"my_units": _units_side(sheet, _side),
		"enemy_units": _units_side(sheet, foe),
		"hq_hp": hq_hp,
		"hq_max": hq_max,
		"opponent_hq_hp": foe_hq_hp,
		"opponent_hq_max": foe_hq_max,
		"nation": my_nation,
		"fields": my_fields.duplicate(),
		"counter_count": my_counters,
		"active_used": my_used.duplicate(),
		"log_lines": (sheet.get("log_lines", []) as Array).duplicate(),
		"legal_actions": legal_actions(),
	}


## core 的 outcome() 是玩家视角；敌方代理要把它翻过来。
func _flip_outcome(raw: String) -> String:
	if _side == "player":
		return raw
	if raw == "WIN":
		return "LOSE"
	if raw == "LOSE":
		return "WIN"
	return raw


func _own_discard(sheet: Dictionary, is_p: bool) -> Array:
	var key := "discard_cards" if is_p else "enemy_discard_cards"
	var arr: Array = sheet.get(key, []) as Array
	return arr.duplicate()


## 把 snapshot 的 lines 展平成某一方的存活单位（顺序 = Board.LINES 再按下标）。
func _units_side(sheet: Dictionary, side: String) -> Array:
	var out: Array = []
	var lines: Dictionary = sheet.get("lines", {}) as Dictionary
	for line in Board.LINES:
		var arr: Array = lines.get(line, []) as Array
		for u in arr:
			if u is Unit and (u as Unit).owner == side and (u as Unit).is_alive():
				out.append(u)
	return out


# ================================================================ 合法动作枚举

## 这一方当前能做的所有动作（供 AI / UI 枚举）。
##
## 每条都是一个可以直接喂回 do_action() 的字典：
##   {"action":"play_card",   "card_id":String, "hand_index":int, "card":Card,
##                            "target":Unit|null, "at_pos":int}
##   {"action":"play_counter","card_id":String, "card":Card}
##   {"action":"move",        "unit":Unit, "to_line":String, "to_index":int}
##   {"action":"attack",      "attacker":Unit, "target":Unit}
##   {"action":"skill",       "unit":Unit, "skill_id":String, "target":Unit|null}
##   {"action":"hq_skill",    "skill_id":String, "target":Unit|null}
##   {"action":"recall",      "unit":Unit}
##   {"action":"payoff",      "threshold":int}      # 国情消耗：花点数换效果
##   {"action":"end"}
##
## 不是自己回合 / 换牌阶段 / 对局已结束 → 返回空数组（连 "end" 都不给：
## 「现在轮不到你」是一种状态，不该伪装成一个可执行动作）。
func legal_actions() -> Array:
	var out: Array = []
	if not _can_act():
		return out
	# 【抉择（pending_choice）】有待抉择时只有「选选项」是合法动作 —— core 的 _choice_blocks()
	# 会把其余动作全拒（play_card / use_*_active 回 false）。这里必须最先拦，否则代理打出
	# 抉择牌（研发/自由风纪…）之后还会拿到一堆「看着合法」的动作，do_action 全被 core 拒。
	if _battle.choice_pending():
		if _battle.choice_owner() != _side:
			return out
		var copts: Array = _battle.choice_options()
		for ci in range(copts.size()):
			if typeof(copts[ci]) != TYPE_DICTIONARY:
				continue
			out.append({"action": "resolve_choice", "index": ci,
				"label": str((copts[ci] as Dictionary).get("label", ""))})
		return out
	var sheet: Dictionary = _battle.snapshot()
	var energy: int = _energy_from_sheet(sheet)
	var my_hand: Array = _hand_from_sheet(sheet)
	var sup: String = _support_line()

	# ---------------------------------------------------------- 手牌
	for i in range(my_hand.size()):
		var card = my_hand[i]
		if card == null:
			continue
		var ctype := str(card.type)
		if ctype == "unit":
			# 部署：能量够 + 支援线还有空位（HQ 占 0 号格，所以空位 = 该线 null 槽位）
			if int(card.cost) > energy:
				continue
			if _first_empty_slot(sheet, sup) < 0:
				continue
			out.append({
				"action": "play_card", "card_id": str(card.id), "hand_index": i,
				"card": card, "target": null, "at_pos": -1,
			})
		elif ctype == "field":
			if int(card.cost) > energy:
				continue
			if _own_field_count(sheet) >= int(Battle.FIELD_SLOTS):
				continue
			out.append({
				"action": "play_card", "card_id": str(card.id), "hand_index": i,
				"card": card, "target": null, "at_pos": -1,
			})
		elif ctype == "counter":
			if _battle.cost_of_order(card, _side) > energy:
				continue
			var cap := int(sheet.get("counter_slots", Battle.COUNTER_SLOTS))
			if _own_counter_count(sheet) >= cap:
				continue
			out.append({
				"action": "play_counter", "card_id": str(card.id), "hand_index": i,
				"card": card,
			})
		else:
			# 指令卡：费用用 cost_of_order（含「顿悟」折扣），别自己算。
			if _battle.cost_of_order(card, _side) > energy:
				continue
			# 【召唤类指令必须有空位，否则 core 会拒收】
			# 53 张指令卡的主特效是 summon：它们结算时要去支援线找空槽，
			# 线满了就 `_summon_token` 返回 null → `_play_order_for` 返回 false。
			# 不在这里过滤掉的话，代理会一直选中这张最高分的牌、一直失败，
			# pvp_check 实测 4000 步里 3961 个非法动作、对局永远打不完。
			if _order_needs_free_slot(card) and _first_empty_slot(sheet, sup) < 0:
				continue
			# 制式装备槽（2 个）满了 → core 会拒（stat_rules.add_equip）。剔除，别死循环。
			if _order_is_equip(card) and _own_equip_count(sheet) >= int(Battle.EQUIP_SLOTS):
				continue
			if _order_needs_target(card):
				var ts: Array = _order_targets(card)
				for t in ts:
					out.append({
						"action": "play_card", "card_id": str(card.id), "hand_index": i,
						"card": card, "target": t, "at_pos": -1,
					})
			else:
				out.append({
					"action": "play_card", "card_id": str(card.id), "hand_index": i,
					"card": card, "target": null, "at_pos": -1,
				})

	# ---------------------------------------------------------- 场上单位
	for u in _battle.units_on_board(_side):
		if u == null or u.is_hq:
			continue
		# 移动：core 只允许「支援线 → 前线」，合法格子由 legal_moves 给。
		for m in _battle.legal_moves(u):
			if typeof(m) != TYPE_ARRAY or (m as Array).size() < 2:
				continue
			out.append({
				"action": "move", "unit": u,
				"to_line": str(m[0]), "to_index": int(m[1]),
			})
		# 攻击：候选**直接**来自 legal_attacks() —— 它就是单一真源。
		# 【历史】上一轮这里还要再过一遍 _attack_is_accepted()，因为 legal_attacks()
		# 和 attack_unit() 各写了一份判据、漂移出三条（烟幕 / 隐蔽 / 守域 taunt），
		# 代理会反复挑中 core 必然拒绝的目标，变成死循环（pvp_check --seed 5：3845 次空转）。
		# 本轮把判据收敛进 battle._can_attack()，两边共用同一份实现，
		# 所以这里的第二层过滤已无必要 —— 删掉，避免出现「第三份判据」再漂移。
		for t in _battle.legal_attacks(u):
			out.append({"action": "attack", "attacker": u, "target": t})
		# 主动技能：每个单位本回合能用的都在 active_skills_of 里（ready/reason 已算好）
		for sk in _battle.active_skills_of(u):
			if typeof(sk) != TYPE_DICTIONARY or not bool(sk.get("ready", false)):
				continue
			var sid := str(sk.get("id", ""))
			if sid == "":
				continue
			if bool(sk.get("needs_target", false)):
				for t in _skill_targets(str(sk.get("scope", "")), sid):
					out.append({"action": "skill", "unit": u, "skill_id": sid, "target": t})
			else:
				out.append({"action": "skill", "unit": u, "skill_id": sid, "target": null})
		# 回手（蒙德总部的动作）
		if _battle.can_recall(u, _side):
			out.append({"action": "recall", "unit": u})

	# ---------------------------------------------------------- 总部主动技能
	var used: Array = _own_used(sheet)
	for eid in _hq_abilities(sheet):
		var key := str(eid)
		var e: Dictionary = _battle.effect_engine.get_effect(key)
		if e.is_empty() or str(e.get("trigger", "")) != EffectEngine.TRIGGER_ACTIVE:
			continue
		if used.has(key):
			continue
		if int(e.get("cost", 0)) > energy:
			continue
		var scope := str(e.get("scope", ""))
		if scope in ["enemy_unit", "friendly_unit", "ally_unit"]:
			for t in _skill_targets(scope, key):
				out.append({"action": "hq_skill", "skill_id": key, "target": t})
		else:
			out.append({"action": "hq_skill", "skill_id": key, "target": null})

	# ---------------------------------------------------------- 国情消耗（payoff）
	# 与 UI 的国情按键同源：payoff_options() 里 affordable 的档位都是合法动作。
	# 第二十六轮补：此前 _ai_exec_payoff 直接调 use_nation_payoff()，绕过了代理，
	# 被 tools/check_ai_agent_path.gd 抓到「做了动作却没经过代理」。
	for po in _battle.payoff_options(_side):
		if typeof(po) != TYPE_DICTIONARY:
			continue
		if not bool(po.get("affordable", false)):
			continue
		var th := int(po.get("threshold", 0))
		if th <= 0:
			continue
		# affordable 只看点数；use_nation_payoff 在目标集为空时会退款并返回 false。
		# 若这里照样把这种档位报成合法，选动作的一方会反复挑中它（pvp_check seed 7 实测
		# 3984 个 core_rejected 的空转）→ 用「目标存不存在」先过滤。
		if not _payoff_would_land(th):
			continue
		out.append({"action": "payoff", "threshold": th})

	# 「交回合」永远可用（只要轮到你、且对局没结束）。
	out.append({"action": "end"})
	return out


## payoff 这一档「打了会不会真的落地」的只读预判。
## 只处理最确定的一种空目标：scope 为 unit 级别、场上没有可选目标（_auto_target 返回 null）。
func _payoff_would_land(threshold: int) -> bool:
	if _battle == null:
		return false
	var nid := str(_battle.nation_id.get(_side, ""))
	var n: Dictionary = _battle.nation_table.get_nation(nid)
	if n.is_empty():
		return false
	for p in n.get("payoffs", []):
		if typeof(p) != TYPE_DICTIONARY or int(p.get("threshold", 0)) != threshold:
			continue
		var e: Dictionary = p.get("effect", {})
		if e.is_empty():
			return false
		var scope := str(e.get("scope", ""))
		if scope in ["enemy_unit", "friendly_unit", "ally_unit"]:
			var hq = _battle.call("_hq_of", _side)
			if hq == null:
				return false
			return _battle.call("_auto_target", hq, scope) != null
		return true
	return false


# ================================================================ 执行动作

## 执行一个动作。返回 {"ok": bool, "reason": String, "detail": ...}。
##
## 失败时 reason 是给机器判分支的短码（"not_your_turn" / "illegal" /
## "core_rejected" / "no_battle" / ...），detail 里带更具体的现场信息。
func do_action(a: Dictionary) -> Dictionary:
	_last_error = ""
	do_action_calls += 1
	if _battle == null:
		return _fail("no_battle", {})
	if typeof(a) != TYPE_DICTIONARY:
		return _fail("bad_action", {})
	var act := str(a.get("action", ""))
	if act == "":
		return _fail("bad_action", {"hint": "missing 'action'"})

	# 【先验证再执行】把请求拿去和当前合法集比对。
	# legal_actions() 内部只调 snapshot() / legal_* / active_skills_of / cost_of_order，
	# 全是纯读；比对不上就一次 core 都不碰。
	var hit: Dictionary = _find_legal(a)
	if hit.is_empty():
		do_action_rejects += 1
		return _fail("illegal", {
			"action": act,
			"why": _why_illegal(a),
			"legal_count": legal_actions().size(),
		})

	match act:
		"end":
			return _do_end()
		"play_card":
			return _do_play_card(hit)
		"play_counter":
			return _do_play_counter(hit)
		"move":
			return _do_move(hit)
		"attack":
			return _do_attack(hit)
		"skill":
			return _do_skill(hit)
		"hq_skill":
			return _do_hq_skill(hit)
		"recall":
			return _do_recall(hit)
		"resolve_choice":
			return _do_resolve_choice(hit)
		"payoff":
			return _do_payoff(hit)
	return _fail("unknown_action", {"action": act})


# ---------------------------------------------------------------- 便捷包装

## 出牌。card_id 可以是手牌里任意一张同名卡的 id（取第一张）。
## target_unit 只在带目标的指令卡 / 技能卡上需要；单位卡部署传 null。
func play_card(card_id: String, target_unit = null) -> Dictionary:
	return do_action({
		"action": "play_card", "card_id": card_id, "target": target_unit,
	})


## 移动到某条线。to_line 目前只有 "front" 是合法目标（core 的规则）。
func move_unit(unit, to_line: String, to_index: int = -1) -> Dictionary:
	return do_action({
		"action": "move", "unit": unit, "to_line": to_line, "to_index": to_index,
	})


## 攻击。
func attack(attacker, target) -> Dictionary:
	return do_action({"action": "attack", "attacker": attacker, "target": target})


## 单位主动技能。
func use_unit_skill(unit, skill_id: String, target = null) -> Dictionary:
	return do_action({
		"action": "skill", "unit": unit, "skill_id": skill_id, "target": target,
	})


## 总部主动技能。
func use_hq_skill(skill_id: String, target = null) -> Dictionary:
	return do_action({"action": "hq_skill", "skill_id": skill_id, "target": target})


## 收一个单位回手（蒙德总部的动作）。
func recall(unit) -> Dictionary:
	return do_action({"action": "recall", "unit": unit})


## 发动一张反制牌（枫丹）。
func play_counter(card_id: String) -> Dictionary:
	return do_action({"action": "play_counter", "card_id": card_id})


## 交回合。玩家侧走 end_player_turn()；敌方侧走 _begin_turn()（见文件头第 4 节）。
func end_turn() -> Dictionary:
	return do_action({"action": "end"})


# ---------------------------------------------------------------- 动作落地

func _do_end() -> Dictionary:
	if _battle.is_over():
		return _fail("game_over", {})
	if _side == "player":
		_battle.end_player_turn()
	else:
		# 敌方侧没有公开的「交回合」入口：end_turn() 会先重跑一遍 _enemy_turn()
		# （会重置行动、多抽一张），不能拿来用。core 自己把玩家回合交回去用的就是
		# _begin_turn()，这里调同一个原语。
		_battle.call("_begin_turn")
	return {
		"ok": true, "reason": "", "detail": {
			"turn_owner": str(_battle.snapshot().get("turn_owner", "")),
			"is_over": _battle.is_over(),
		},
	}


func _do_play_card(hit: Dictionary) -> Dictionary:
	var card = hit.get("card")
	if card == null:
		return _fail("bad_action", {"hint": "card object missing"})
	var target = hit.get("target")
	var at_pos := int(hit.get("at_pos", -1))
	var ok: bool = false
	if _side == "player":
		# 玩家侧：UI 的同一个入口（battle_screen._play → battle.play_card）。
		ok = _battle.play_card(card, target, at_pos)
	else:
		# 敌方侧：play_card 把 owner 写死成 "player"，改用 core 的同名结算函数
		# —— 也就是 _ai() 自己走的那条路。依然只调动作入口，不写任何状态字段。
		var ctype := str(card.type)
		if ctype == "unit":
			ok = bool(_battle.call("_deploy_unit", card, _side, at_pos))
		elif ctype == "field":
			ok = bool(_battle.call("_play_field_card", card, _side))
		elif ctype == "order":
			ok = bool(_battle.call("_play_order_for", _side, card, target))
		else:
			return _fail("bad_action", {"hint": "unsupported card type: " + ctype})
	if not ok:
		return _fail("core_rejected", {"action": "play_card", "card_id": str(card.id)})
	return {
		"ok": true, "reason": "", "detail": {
			"card_id": str(card.id),
			"is_over": _battle.is_over(),
			"pending_deploy": _battle.has_pending_deploy(),
		},
	}


func _do_play_counter(hit: Dictionary) -> Dictionary:
	var card = hit.get("card")
	if card == null:
		return _fail("bad_action", {"hint": "card object missing"})
	if not _battle.play_counter(card, _side):
		return _fail("core_rejected", {"action": "play_counter", "card_id": str(card.id)})
	return {"ok": true, "reason": "", "detail": {"card_id": str(card.id)}}


func _do_move(hit: Dictionary) -> Dictionary:
	var u = hit.get("unit")
	if u == null:
		return _fail("bad_action", {"hint": "unit missing"})
	if not _battle.move_unit(u, str(hit.get("to_line", "")), int(hit.get("to_index", -1))):
		return _fail("core_rejected", {"action": "move"})
	return {
		"ok": true, "reason": "", "detail": {
			"unit": u, "to_line": str(hit.get("to_line", "")),
			"to_index": int(hit.get("to_index", -1)),
		},
	}


func _do_attack(hit: Dictionary) -> Dictionary:
	var a = hit.get("attacker")
	var t = hit.get("target")
	if a == null or t == null:
		return _fail("bad_action", {"hint": "attacker/target missing"})
	if not _battle.attack_unit(a, t):
		return _fail("core_rejected", {"action": "attack"})
	return {
		"ok": true, "reason": "", "detail": {
			"attacker": a, "target": t,
			"target_hp": int((t as Unit).hp),
			"is_over": _battle.is_over(),
		},
	}


func _do_skill(hit: Dictionary) -> Dictionary:
	var u = hit.get("unit")
	if u == null:
		return _fail("bad_action", {"hint": "unit missing"})
	var target = hit.get("target")
	if not _battle.use_unit_active(u, str(hit.get("skill_id", "")), target):
		return _fail("core_rejected", {"action": "skill"})
	return {"ok": true, "reason": "", "detail": {"skill_id": str(hit.get("skill_id", ""))}}


func _do_hq_skill(hit: Dictionary) -> Dictionary:
	var target = hit.get("target")
	if not _battle.use_hq_active(_side, str(hit.get("skill_id", "")), target):
		return _fail("core_rejected", {"action": "hq_skill"})
	return {"ok": true, "reason": "", "detail": {"skill_id": str(hit.get("skill_id", ""))}}


func _do_recall(hit: Dictionary) -> Dictionary:
	var u = hit.get("unit")
	if u == null:
		return _fail("bad_action", {"hint": "unit missing"})
	if not _battle.recall_unit(u, _side):
		return _fail("core_rejected", {"action": "recall"})
	return {"ok": true, "reason": "", "detail": {"unit": u}}


func _do_resolve_choice(hit: Dictionary) -> Dictionary:
	var idx := int(hit.get("index", -1))
	if not _battle.resolve_choice(idx):
		return _fail("core_rejected", {"action": "resolve_choice", "index": idx})
	return {"ok": true, "reason": "", "detail": {"index": idx}}


func _do_payoff(hit: Dictionary) -> Dictionary:
	var th := int(hit.get("threshold", 0))
	if th <= 0:
		return _fail("bad_action", {"hint": "threshold missing"})
	if not _battle.use_nation_payoff(_side, th):
		return _fail("core_rejected", {"action": "payoff", "threshold": th})
	return {"ok": true, "reason": "", "detail": {"threshold": th}}


# ================================================================ 状态

## 现在是不是轮到这一方。换牌阶段 / 对局结束都算「不是」。
func is_my_turn() -> bool:
	if _battle == null:
		return false
	if _battle.is_over():
		return false
	if _battle.is_opening():
		return false
	return str(_battle.snapshot().get("turn_owner", "")) == _side


## 最近一次 do_action 失败的原因短码（成功会清空）。
func last_error() -> String:
	return _last_error


## 本代理代表哪一方（"player" / "enemy"）。
func side() -> String:
	return _side


## 能不能动（自己回合 + 没结束 + 不在换牌）。
func _can_act() -> bool:
	if _battle == null:
		return false
	if _battle.is_over():
		return false
	if _battle.is_opening():
		return false
	var sheet: Dictionary = _battle.snapshot()
	return str(sheet.get("turn_owner", "")) == _side


# ================================================================ 请求匹配（先验证再执行）

## 在 legal_actions() 里找一条和请求等价的动作。找不到 = 非法。
func _find_legal(a: Dictionary) -> Dictionary:
	var act := str(a.get("action", ""))
	for cand in legal_actions():
		if typeof(cand) != TYPE_DICTIONARY:
			continue
		if str(cand.get("action", "")) != act:
			continue
		if _same_request(a, cand):
			return cand
	return {}


func _same_request(req: Dictionary, cand: Dictionary) -> bool:
	match str(req.get("action", "")):
		"end":
			return true
		"play_card":
			if not _same_card(req, cand):
				return false
			return _iid(req.get("target")) == _iid(cand.get("target"))
		"play_counter":
			return _same_card(req, cand)
		"move":
			if _iid(req.get("unit")) != _iid(cand.get("unit")):
				return false
			if str(req.get("to_line", "")) != str(cand.get("to_line", "")):
				return false
			var want := int(req.get("to_index", -1))
			# 不指定落点 = 接受任意合法落点（由 core 的 legal_moves 决定）
			return want < 0 or want == int(cand.get("to_index", -1))
		"attack":
			return _iid(req.get("attacker")) == _iid(cand.get("attacker")) \
				and _iid(req.get("target")) == _iid(cand.get("target"))
		"skill":
			return _iid(req.get("unit")) == _iid(cand.get("unit")) \
				and str(req.get("skill_id", "")) == str(cand.get("skill_id", "")) \
				and _iid(req.get("target")) == _iid(cand.get("target"))
		"hq_skill":
			return str(req.get("skill_id", "")) == str(cand.get("skill_id", "")) \
				and _iid(req.get("target")) == _iid(cand.get("target"))
		"recall":
			return _iid(req.get("unit")) == _iid(cand.get("unit"))
		"payoff":
			return int(req.get("threshold", 0)) == int(cand.get("threshold", 0))
		"resolve_choice":
			return int(req.get("index", -1)) == int(cand.get("index", -2))
	return false


func _same_card(req: Dictionary, cand: Dictionary) -> bool:
	if req.has("hand_index") and int(req.get("hand_index", -1)) >= 0:
		return int(req.get("hand_index", -1)) == int(cand.get("hand_index", -2))
	var want_id := str(req.get("card_id", ""))
	if want_id == "":
		return false
	return want_id == str(cand.get("card_id", ""))


## 失败时给一条「为什么非法」的短码（只在失败路径上算，不在快路径上）。
func _why_illegal(a: Dictionary) -> String:
	if _battle == null:
		return "no_battle"
	if _battle.is_over():
		return "game_over"
	if _battle.is_opening():
		return "opening_phase"
	var sheet: Dictionary = _battle.snapshot()
	if str(sheet.get("turn_owner", "")) != _side:
		return "not_your_turn"
	match str(a.get("action", "")):
		"play_card", "play_counter":
			var card = _find_hand_card(_hand_from_sheet(sheet), a)
			if card == null:
				return "card_not_in_hand"
			var e := _energy_from_sheet(sheet)
			if _battle.cost_of_order(card, _side) > e:
				return "not_enough_energy"
			if str(card.type) == "unit" and _first_empty_slot(sheet, _support_line()) < 0:
				return "support_line_full"
			if str(card.type) == "field" and _own_field_count(sheet) >= int(Battle.FIELD_SLOTS):
				return "field_full"
			return "target_illegal"
		"move":
			var u = a.get("unit")
			if u == null or not (u is Unit):
				return "unit_missing"
			if not ((u as Unit).owner == _side and not (u as Unit).is_hq):
				return "not_your_unit"
			return "move_illegal"
		"attack":
			var atk = a.get("attacker")
			var tgt = a.get("target")
			if atk == null or tgt == null:
				return "target_missing"
			if not (atk is Unit) or not (tgt is Unit):
				return "target_missing"
			if not ((atk as Unit).owner == _side and not (atk as Unit).is_hq):
				return "not_your_unit"
			return "attack_illegal"
		"skill":
			if a.get("unit") == null:
				return "unit_missing"
			return "skill_not_ready"
		"hq_skill":
			return "hq_skill_not_ready"
		"recall":
			return "recall_illegal"
		"payoff":
			return "payoff_not_available"
	return "unknown_action"


func _find_hand_card(hand: Array, a: Dictionary) -> Variant:
	var idx := int(a.get("hand_index", -1))
	if idx >= 0 and idx < hand.size():
		return hand[idx]
	var cid := str(a.get("card_id", ""))
	if cid == "":
		return null
	for c in hand:
		if c != null and str(c.id) == cid:
			return c
	return null


# ================================================================ 小工具（全部纯读）

func _iid(x) -> int:
	if x is Object:
		return (x as Object).get_instance_id()
	return 0


func _fail(code: String, detail: Dictionary) -> Dictionary:
	_last_error = code
	return {"ok": false, "reason": code, "detail": detail}


func _support_line() -> String:
	return "player_support" if _side == "player" else "enemy_support"


func _energy_from_sheet(sheet: Dictionary) -> int:
	return int(sheet.get("energy", 0)) if _side == "player" else int(sheet.get("enemy_energy", 0))


func _hand_from_sheet(sheet: Dictionary) -> Array:
	var a: Array = (sheet.get("hand", []) as Array) if _side == "player" else (sheet.get("enemy_hand", []) as Array)
	return a


func _own_used(sheet: Dictionary) -> Array:
	var used_all: Dictionary = sheet.get("active_used", {}) as Dictionary
	var arr: Array = used_all.get(_side, []) as Array
	return arr if typeof(arr) == TYPE_ARRAY else []


func _own_field_count(sheet: Dictionary) -> int:
	var fields_all: Dictionary = sheet.get("fields", {}) as Dictionary
	var arr: Array = fields_all.get(_side, []) as Array
	return arr.size() if typeof(arr) == TYPE_ARRAY else 0


func _own_counter_count(sheet: Dictionary) -> int:
	var counters: Dictionary = sheet.get("counter_count", {}) as Dictionary
	var n := int(counters.get(_side, 0))
	return maxi(n, 0)


func _own_equip_count(sheet: Dictionary) -> int:
	var all: Dictionary = sheet.get("equips", {}) as Dictionary
	var arr: Array = all.get(_side, []) as Array
	return arr.size() if typeof(arr) == TYPE_ARRAY else 0


func _hq_abilities(sheet: Dictionary) -> Array:
	var key := "player_hq_abilities" if _side == "player" else "enemy_hq_abilities"
	var arr: Array = sheet.get(key, []) as Array
	return arr


## 某条线上第一个空槽位下标（-1 = 满了）。只用 snapshot 的 lines，不碰 board。
func _first_empty_slot(sheet: Dictionary, line: String) -> int:
	var lines: Dictionary = sheet.get("lines", {}) as Dictionary
	var arr: Array = lines.get(line, []) as Array
	for i in range(arr.size()):
		if arr[i] == null:
			return i
	return -1


## 指令卡是否需要指定目标（镜像 core 的 _order_needs_target，但按「本代理视角」判）。
func _order_needs_target(card) -> bool:
	var scope := _order_scope(card)
	if scope != "":
		return scope in ["enemy_unit", "friendly_unit", "ally_unit"]
	# 老式卡（没有 effect 字段）：damage / heal / shield / buff 要目标，draw / energy 不要。
	return not (str(card.kind) in ["draw", "energy"])


## 指令卡主特效是不是「要往场上放东西」（summon / 召唤类）。
## 这类指令在支援线满时必须从合法动作里剔除 —— 见 legal_actions 里的说明。
func _order_needs_free_slot(card) -> bool:
	if card == null:
		return false
	var eid := str(card.effect)
	if eid == "":
		return false
	var e: Dictionary = _battle.effect_engine.get_effect(eid)
	if e.is_empty():
		return false
	return str(e.get("kind", "")) == "summon"


## 这张指令卡是不是「装制式装备」类（kind == equip）？这类牌在装备槽（EQUIP_SLOTS=2）
## 满时 core 会拒绝结算（stat_rules.add_equip 返回 false）。legal_actions 必须把它们
## 剔除 —— 否则代理会一直挑中它、一直被拒（第三十四轮自己和自己玩第 4 局实测：
## 红方回合 14 连挑「制式装备·步兵」被拒 → 对局 RUNNING 卡死）。
func _order_is_equip(card) -> bool:
	if card == null:
		return false
	var eid := str(card.effect)
	if eid == "":
		return false
	var e: Dictionary = _battle.effect_engine.get_effect(eid)
	if e.is_empty():
		return false
	return str(e.get("kind", "")) == "equip"


## 指令卡主特效的 scope（空字符串 = 无 effect 或没有 scope）。
func _order_scope(card) -> String:
	if card == null:
		return ""
	var eid := str(card.effect)
	if eid == "":
		return ""
	var e: Dictionary = _battle.effect_engine.get_effect(eid)
	if e.is_empty():
		return ""
	return str(e.get("scope", ""))


## 指令卡的合法目标集合（按本代理视角）。
## 注意：core 的 legal_targets() 在 battle.gd:1398 把「敌方」写死成 owner=="enemy"，
## 那是玩家视角的实现，敌方代理用会拿到自家单位。所以这里按 scope 自己判。
func _order_targets(card) -> Array:
	var scope := _order_scope(card)
	var want_own: bool = false
	if scope == "enemy_unit":
		want_own = false
	elif scope in ["friendly_unit", "ally_unit"]:
		want_own = true
	else:
		want_own = str(card.target) == "self"
	return _targets_on_board(want_own, not _kind_is_hq_unsafe(str(card.effect)))


## 技能目标的合法集合（scope 判据与 use_unit_active / use_hq_active 完全一致）。
## allow_hq：位移类效果（bounce/recall/push_back）会把总部从棋盘上摘掉 → 死局，
## 所以那几种 kind 一律不提供总部目标（详见 _targets_on_board 的长注释）。
func _skill_targets(scope: String, effect_id: String = "") -> Array:
	var own: bool
	if scope == "enemy_unit":
		own = false
	elif scope in ["friendly_unit", "ally_unit"]:
		own = true
	else:
		return []
	return _targets_on_board(own, not _kind_is_hq_unsafe(effect_id))


## 这个 effect 的 kind 是否属于「指向总部会出死局」的那几类。
func _kind_is_hq_unsafe(effect_id: String) -> bool:
	if effect_id == "":
		return false
	var e: Dictionary = _battle.effect_engine.get_effect(effect_id)
	if e.is_empty():
		return false
	return _battle._kind_is_hq_unsafe(str(e.get("kind", "")))


## want_own=true → 自己场上单位；false → 对手场上单位。
## 只返回「活着 + 在棋盘上 + 不是总部」的单位。
##
## 【为什么不把总部列进去】core 的 use_unit_active() 只检查「目标活着、在盘上、
## owner 对得上」，总部全部满足 —— 于是「逼退（bounce）」类技能可以把**总部**
## 当目标，而 bounce 对支援线单位的处理是「退回手牌」，那会用 board.remove() 把总部
## 从 slots 里摘掉。后果不是报错，是**静默的死局**：
##   · _hq_dead() 查 slots[HQ_SLOT]，拿到 null → is_over() 永远 false
##   · use_hq_active() 发现总部 position_of() 为空 → 之后的动作全被拒
##   · 对局永远打不完（tools/pvp_check.gd --seed 5 就卡在这里）
## 总部该吃的伤害/治疗都由 scope=enemy_hq / friendly_hq / all_enemy 自动派发，
## 不需要「显式指向总部」这个动作，所以代理层干脆不提供它。
## 这是一个 core 侧的真 bug，见 docs/pvp-api.md 第 9 节。
func _targets_on_board(want_own: bool, allow_hq: bool = false) -> Array:
	var side: String = _side if want_own else ("enemy" if _side == "player" else "player")
	var out: Array = []
	for u in _battle.units_on_board(side):
		if u == null or u.hp <= 0:
			continue
		if (u as Unit).is_hq and not allow_hq:
			continue
		out.append(u)
	return out


## 「不能指总部」的位移类效果（bounce / recall / push_back）的判定**唯一真源在
## battle.gd 的 HQ_UNSAFE_KINDS + _kind_is_hq_unsafe()**；这里只把 effect_id 翻成 kind，
## 不再自己维护一份字符串数组（两份判据漂移正是本次 bug A 的成因）。
## 代理层保留这层过滤属于**纵深防御**：core 已经会拒（battle.use_hq_active /
## use_unit_active 的 _hq_target_forbidden），但代理不该先生成一个注定被拒的动作。


# ================================================================ PvP 开局

## PvP 开场：把「换牌阶段」推进到「某一方开始行动」。返回谁先手。
##
## 为什么不直接让调用方调 battle.begin_first_turn()：
## core 的 begin_first_turn() 是为单机流程写的 —— 它里面 `if first_move == "enemy": _enemy_turn()`
## 紧接着无条件 `_begin_turn()`（battle.gd:490-497），
## 于是「敌方先手」时会把回合直接交给玩家，把敌方的第一个回合整个吃掉。
## PvP 需要的是：清掉换牌阶段 + 摆好先手方的回合。
## 这里用 core 自己的两个原语复现那个收尾，不碰任何数值字段。
func begin_pvp() -> Dictionary:
	if _battle == null:
		return _fail("no_battle", {})
	if not _battle.is_opening():
		return {"ok": true, "reason": "", "detail": {"first": str(_battle.snapshot().get("first_move", ""))}}
	var first := str(_battle.snapshot().get("first_move", ""))
	if first == "player" or first == "":
		_battle.begin_first_turn()
	else:
		# 只清「换牌阶段」这一个流程标记（is_opening() 的公开语义就是这个），
		# 然后按 core 自己的顺序摆好敌方回合的开头（run_ai=false：不跑内置 AI）。
		_battle.set("opening_phase", false)
		_battle.call("_enemy_turn", false)
	return {"ok": true, "reason": "", "detail": {"first": first}}
