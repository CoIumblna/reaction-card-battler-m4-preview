extends RefCounted
## AI 驱动子域：整回合同步壳、单步状态机、AIBrain/PlayerAgent 胶水、指令 AI 与候选目标查询。
## 从 battle.gd 拆出；保留 Battle 上的同名薄委托，外部调用方式不变。
## AI_PHASES / AI_HARD_CAPS 常量仍留在 Battle（测试与 tools 直接访问 Battle.AI_*），这里经 b 引用。

var _b_ref: WeakRef

## 【第三十三轮·AI 拟人扰动】噪声专用 RNG。与牌局 rng、AIBrain._rng 都分开：
## 只在 ai_noise > 0.0 时才会创建/消耗 → noise=0 时旧行为逐位不变（连 RNG 都不碰）。
## 一局一脑：AIBrain 每次 setup 重建（引用变）或 b.ai_seed 被改 → 按 b.ai_seed 重新播种。
var _noise_rng: RandomNumberGenerator = null
var _noise_brain: AIBrain = null
var _noise_rng_seed: int = 0

## 回指 Battle。用弱引用避免 RefCounted 强引用环导致整局 Battle 泄漏。
var b: Battle:
	get:
		return _b_ref.get_ref() if _b_ref != null else null
	set(value):
		_b_ref = weakref(value) if value != null else null


func run_auto(max_turns: int = 200) -> String:
	b.ai_sides = {"player": true, "enemy": true}
	b.start_battle()
	b.begin_first_turn()
	var guard: int = 0
	# ai_step() 一次只做一个动作（用户要求 AI 出牌有间隔），
	# 所以一回合要几十次调用才走得完 —— cap 相应放大。
	var cap: int = max_turns * 60 + 600
	while not b.is_over() and b.turn < max_turns and guard < cap:
		if not b.ai_step():
			break
		guard += 1
	return b.outcome()


func _ai_brain_for() -> AIBrain:
	if b._ai_brain == null:
		b._ai_brain = AIBrain.new(b.ai_seed)
	return b._ai_brain


func ai_usage() -> Dictionary:
	return b._ai_usage


func set_ai_profile(owner: String, profile_id: String) -> bool:
	if profile_id != "" and not AIBrain.PROFILE_META.has(profile_id):
		return false
	b.ai_profiles[owner] = profile_id
	# 判据变了 → 缓存作废（否则改完要等下一局才生效）。
	if b._ai_brain != null:
		b._ai_brain._profile_cache.erase(owner)
	return true


func ai_profile_of(owner: String) -> String:
	return b._ai_brain_for().resolve_profile(b, owner)


func _reset_ai_step() -> void:
	b._ai_side = ""
	b._ai_phase = 0
	b._ai_usage = {"hq_skills": 0, "payoffs": 0, "skills": 0, "orders": 0, "fields": 0, "counters": 0}
	if b._ai_brain != null:
		b._ai_brain.reset_turn_state()
	b.ai_rejected = []


func ai_step() -> bool:
	if b.is_over():
		return false
	var side := b.turn_owner
	if not bool(b.ai_sides.get(side, false)):
		return false
	# 【抉择优先】AI 打出的抉择牌必须先选完，否则它会卡在 pending_choice 上
	# 继续走别的阶段（牌已经打出去了、费用已扣，但效果永远不生效）。
	# 放在最前面：这是「未完成动作」的收尾，不属于任何阶段。
	if b.choice_pending() and b.choice_owner() == side:
		if b.ai_resolve_choice():
			b._sweep_dead()
			return true
	if b._ai_side != side:
		# 换边：重置本半回合的次数账本（技能/指令/场地的每回合上限靠它）。
		b._ai_side = side
		b._ai_phase = 0
		b._ai_usage = {"hq_skills": 0, "payoffs": 0, "skills": 0, "orders": 0, "fields": 0, "counters": 0}
		b._ai_brain_for().reset_turn_state()
	if b._ai_phase >= b.AI_PHASES.size():
		return b._ai_end_phase(side)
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
	if int(b._ai_usage.get("payoffs", 0)) < int(b.AI_HARD_CAPS["payoffs"]):
		if b._ai_do(b._ai_brain_for(), side, "payoff"):
			b._sweep_dead()
			if b.is_over():
				b._reset_ai_step()
				return false
			return true
	# 一次调用最多做一个可见动作：guard 只兜住「全部阶段都空转」，
	# 一旦做了动作就立刻 return —— 绝不在一次调用里连做两个动作。
	var guard: int = 0
	while b._ai_phase < b.AI_PHASES.size() and guard < b.AI_PHASES.size() * 2 + 4:
		guard += 1
		var did: bool = b._ai_do(b._ai_brain_for(), side, b.AI_PHASES[b._ai_phase])
		if did:
			# 任何一次 AI 动作都可能通过某条伤害路径打死单位 → 统一清场一次。
			b._sweep_dead()
			if b.is_over():
				b._reset_ai_step()
				return false
			return true
		b._ai_phase += 1
	# 全部阶段都无事可做 → 交回合
	return b._ai_end_phase(side)


func _ai_note(owner: String, phase: String, detail: String) -> void:
	b.ai_action_log.append({"owner": owner, "phase": phase, "turn": b.turn, "detail": detail})


func _ai_do(brain: AIBrain, side: String, phase: String) -> bool:
	var act: Dictionary = brain.decide_phase(b, side, phase)
	if act.is_empty():
		return false
	# 【第三十三轮·拟人扰动】拿着 act 之后、翻译成请求之前掷骰打岔。
	# ai_noise == 0.0 时整段跳过：不建 RNG、不消耗随机数、act 原样往下走。
	if b.ai_noise > 0.0:
		act = _ai_noise_inject(brain, side, act)
		if act.is_empty():
			return false
	var req := b._brain_to_request(act)
	if req.is_empty():
		return false
	match str(act.get("action", "")):
		"hq_skill":
			return b._ai_exec_hq_skill(side, req, act)
		"payoff":
			return b._ai_exec_payoff(side, req, act)
		"skill":
			return b._ai_exec_skill(side, req, act)
		"deploy":
			return b._ai_exec_deploy(side, req, act)
		"field":
			return b._ai_exec_field(side, req, act)
		"order":
			return b._ai_exec_order(side, req, act)
		"counter":
			return b._ai_exec_counter(side, req, act)
		"move":
			return b._ai_exec_move(side, req, act)
		"attack":
			return b._ai_exec_attack(side, req, act)
	return false


## 【第三十三轮·拟人扰动】噪声 RNG 的懒创建 / 重播种。
## 固定盐把 ai_seed 打散；同一 seed + 同一 noise 的随机序列完全可复现。
func _ai_noise_rng_for(brain: AIBrain) -> RandomNumberGenerator:
	if _noise_rng == null or brain != _noise_brain or b.ai_seed != _noise_rng_seed:
		_noise_rng = RandomNumberGenerator.new()
		_noise_rng.seed = (b.ai_seed * 2654435761 + 0x9E37) & 0x7FFFFFFFFFFFFFFF
		_noise_brain = brain
		_noise_rng_seed = b.ai_seed
	return _noise_rng


## 【第三十三轮·拟人扰动】打岔判定（只有 ai_noise > 0.0 时才会被 _ai_do 调到）。
##   第 1 次 randf() < ai_noise → 这一步「打岔」；否则原样返回 act。
##   打岔后第 2 次 randf() < 0.5 → 尝试「换一个操作」（目前只支持 attack，见 _ai_noise_swap_attack）；
##                              否则 → 这次不做了。
## 返回：非空字典 = 本步要执行的动作（原 act 或换过的 act）；空字典 = 这次不做了（调用方 return false，
##       ai_step 会自然推进到下一阶段，不会死循环）。
func _ai_noise_inject(brain: AIBrain, side: String, act: Dictionary) -> Dictionary:
	var rng := _ai_noise_rng_for(brain)
	if rng.randf() >= b.ai_noise:
		return act
	if rng.randf() >= 0.5:
		return {}
	return _ai_noise_swap_attack(brain, side, act, rng)


## 【第三十三轮·拟人扰动】「换一个操作」——目前只有 attack 有候选集。
## 候选池：所有己方非 HQ 存活单位 × 它的 ordered_attack_candidates（= legal_attacks 的合法目标，
## 与 AIBrain._pick_attack 同一来源），且：
##   · 跳过 _failed_attackers（本半回合试过打不出去的攻击手，与 AIBrain._pick_attack 同规则）；
##   · 目标是活着的、不是攻击者自己、不是我方单位、确实在 legal_attacks 里；
##   · 排除原动作的 (attacker, target) —— 要「换一个」，原样不算换。
## 从候选池等概率随机挑一对。非 attack 动作、或池子为空 → 返回 {} → 调用方退回「这次不做了」。
func _ai_noise_swap_attack(brain: AIBrain, side: String, act: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	if str(act.get("action", "")) != "attack":
		return {}
	var old_attacker: Unit = act.get("attacker")
	var old_target: Unit = act.get("target")
	var pairs: Array = []
	for u in b.units_on_board(side):
		if u == null or u.is_hq or u.hp <= 0:
			continue
		if brain._failed_attackers.has(u.get_instance_id()):
			continue
		var legal: Array[Unit] = b.legal_attacks(u)
		if legal.is_empty():
			continue
		for t in brain.ordered_attack_candidates(b, u, side):
			var tu: Unit = t
			if tu == null or tu.hp <= 0 or tu == u or tu.owner == side:
				continue
			if not legal.has(tu):
				continue
			if u == old_attacker and tu == old_target:
				continue
			pairs.append([u, tu])
	if pairs.is_empty():
		return {}
	var pick: Array = pairs[rng.randi_range(0, pairs.size() - 1)]
	return {"action": "attack", "attacker": pick[0], "target": pick[1]}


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


func _ai_agent_for(side: String) -> PlayerAgent:
	return PlayerAgent.new(b, "enemy" if side == "enemy" else "player")


func _ai_exec_hq_skill(side: String, req: Dictionary, act: Dictionary) -> bool:
	if int(b._ai_usage.get("hq_skills", 0)) >= int(b.AI_HARD_CAPS["hq_skills"]):
		return false
	if not b._ai_act(side, req, "hq_skill"):
		return false
	b._ai_usage["hq_skills"] = int(b._ai_usage.get("hq_skills", 0)) + 1
	b._ai_note(side, "hq_skill", str(act.get("effect_id", "")))
	return true


func _ai_exec_payoff(side: String, req: Dictionary, _act: Dictionary) -> bool:
	if int(b._ai_usage.get("payoffs", 0)) >= int(b.AI_HARD_CAPS["payoffs"]):
		return false
	var th := int(req.get("threshold", 0))
	if th <= 0:
		return false
	# 必须走 _ai_act()（经 PlayerAgent.do_action）—— 与其它 AI 动作同一个落地口。
	# 直接调 use_nation_payoff() 会绕过代理（第二十六轮 check_ai_agent_path 抓到）。
	if not b._ai_act(side, req, "payoff"):
		return false
	b._ai_usage["payoffs"] = int(b._ai_usage.get("payoffs", 0)) + 1
	b._ai_note(side, "payoff", str(th))
	return true


func _ai_exec_skill(side: String, req: Dictionary, act: Dictionary) -> bool:
	if int(b._ai_usage.get("skills", 0)) >= int(b.AI_HARD_CAPS["skills"]):
		return false
	if not b._ai_act(side, req, "skill"):
		return false
	b._ai_usage["skills"] = int(b._ai_usage.get("skills", 0)) + 1
	b._ai_note(side, "skill", str(act.get("effect_id", "")))
	return true


func _ai_exec_deploy(side: String, req: Dictionary, act: Dictionary) -> bool:
	if not b._ai_act(side, req, "deploy"):
		return false
	var card: Card = act.get("card")
	b._ai_note(side, "deploy", card.id if card != null else "")
	return true


func _ai_exec_field(side: String, req: Dictionary, act: Dictionary) -> bool:
	if int(b._ai_usage.get("fields", 0)) >= int(b.AI_HARD_CAPS["fields"]):
		return false
	if not b._ai_act(side, req, "field"):
		return false
	b._ai_usage["fields"] = int(b._ai_usage.get("fields", 0)) + 1
	var fcard: Card = act.get("card")
	b._ai_note(side, "field", fcard.id if fcard != null else "")
	return true


func _ai_exec_order(side: String, req: Dictionary, act: Dictionary) -> bool:
	if int(b._ai_usage.get("orders", 0)) >= int(b.AI_HARD_CAPS["orders"]):
		return false
	if not b._ai_act(side, req, "order"):
		return false
	b._ai_usage["orders"] = int(b._ai_usage.get("orders", 0)) + 1
	var ocard: Card = act.get("card")
	b._ai_note(side, "order", ocard.id if ocard != null else "")
	return true


func _ai_exec_counter(side: String, req: Dictionary, act: Dictionary) -> bool:
	if int(b._ai_usage.get("counters", 0)) >= int(b.AI_HARD_CAPS["counters"]):
		return false
	if not b._ai_act(side, req, "counter"):
		return false
	b._ai_usage["counters"] = int(b._ai_usage.get("counters", 0)) + 1
	var ccard: Card = act.get("card")
	b._ai_note(side, "counter", ccard.id if ccard != null else "")
	return true


func _ai_exec_move(side: String, req: Dictionary, act: Dictionary) -> bool:
	if not b._ai_act(side, req, "move"):
		return false
	var u: Unit = act.get("unit")
	b._ai_note(side, "move", u.display_name if u != null else "")
	return true


func _ai_exec_attack(side: String, req: Dictionary, act: Dictionary) -> bool:
	var attacker: Unit = act.get("attacker")
	if attacker == null:
		return false
	var brain := b._ai_brain_for()
	var cands: Array = brain.ordered_attack_candidates(b, attacker, side)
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
		if b._ai_act(side, {"action": "attack", "attacker": attacker, "target": t}, "attack"):
			b._ai_note(side, "attack", "%s→%s" % [attacker.display_name, t.display_name])
			return true
	brain.mark_attack_failed(attacker)
	return false


func _ai_act(side: String, req: Dictionary, label: String) -> bool:
	if req.is_empty():
		return false
	var agent := b._ai_agent_for(side)
	if agent == null:
		return false
	var r: Dictionary = agent.do_action(req)
	b._ai_agent_calls += 1
	if bool(r.get("ok", false)):
		return true
	b._ai_agent_rejects += 1
	b.ai_rejected.append({
		"side": side, "phase": label, "turn": b.turn,
		"reason": str(r.get("reason", "")),
	})
	return false


func _ai_end_phase(side: String) -> bool:
	b._reset_ai_step()
	if side == "player":
		b._enemy_turn(false)
	else:
		b._begin_turn()
	return not b.is_over()


func _pick_order_target(card: Card, owner: String) -> Unit:
	if card == null:
		return null
	var e := b.effect_engine.get_effect(card.effect) if card.effect != "" else {}
	var kind := str(card.kind)
	var scope := ""
	var value := int(card.power)
	if not e.is_empty():
		kind = str(e.get("kind", kind))
		scope = str(e.get("scope", ""))
		value = int(e.get("value", value))
	# 需要敌方单位的
	if scope == "enemy_unit" or (scope == "" and kind in ["damage", "suppress", "bounce", "execute", "seal"]):
		var foe := b._best_damage_target(owner, value)
		if foe != null:
			return foe
		# 场上没有可打单位 → 打敌方总部（§43.A.1 规则 3）
		return b._opposite_hq(owner)
	# 需要己方单位的
	if scope in ["friendly_unit", "ally_unit"] or kind in ["heal", "shield", "stat_mod", "buff"]:
		return b._best_friendly_target(owner, kind, value)
	return null


func _best_damage_target(owner: String, value: int) -> Unit:
	var foe := b._opposite(owner)
	var killable: Unit = null
	var weakest: Unit = null
	for u in b.units_on_board(foe):
		if u == null or u.hp <= 0 or u.is_hq:
			continue
		if weakest == null or u.hp < weakest.hp:
			weakest = u
		if u.hp <= value:
			# 能击杀：取「最便宜」（血量最低 = 需要的伤害最少）
			if killable == null or u.hp < killable.hp:
				killable = u
	return killable if killable != null else weakest


func _best_friendly_target(owner: String, kind: String, value: int) -> Unit:
	var best: Unit = null
	var best_gap := 0
	for u in b.units_on_board(owner):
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


func _score_order(card: Card, target: Unit) -> int:
	if card == null or target == null:
		return 0
	var e := b.effect_engine.get_effect(card.effect) if card.effect != "" else {}
	var kind := str(card.kind)
	var value := int(card.power)
	if not e.is_empty():
		kind = str(e.get("kind", kind))
		value = int(e.get("value", value))
	match kind:
		"damage":
			var d := b.compute_damage(value, card.element, target)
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


func _play_order_for(owner: String, card: Card, target: Unit) -> bool:
	if card == null:
		return false
	var _pay: int = b.cost_of_order(card, owner)
	if _pay > b._energy_of(owner):
		return false
	if not b._hand_of(owner).has(card):
		return false
	# 反制牌（对手方视角）：命中则这张指令打空。
	if b._fire_counters(b._opposite(owner), "enemy_order", {"target": target}):
		b._spend(owner, _pay)
		b._hand_of(owner).erase(card)
		b._discard_of(owner).append(card)
		b._log("%s打出的指令被打空了（反制）" % ("我方" if owner == "player" else "敌方"))
		return true
	# 【抉择卡】敌方侧（AI / PlayerAgent）也必须和玩家路径（battle.play_card）一样：
	# 扣费、进弃牌堆、把选项挂到 pending_choice，等 resolve_choice 结算。
	# 原来这里没有这条分支 —— 抉择牌掉进下面「老式指令卡」按 kind=draw/power=0 静默结算：
	# 3 费拍出去什么也没发生，也不留 pending_choice。玩家侧却有（battle.gd:2005）。
	# 第三十四轮「自己和自己玩」里，蓝方（玩家侧）打出研发牌后卡住才顺带查到这一条：
	# 同一条规则换个人打效果就没了 —— 正是 §43.A.1「两条路径必须同一套结算」要消灭的漂移。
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
		b._spend(owner, _pay)
		b._hand_of(owner).erase(card)
		b._discard_of(owner).append(card)
		b.pending_choice = {
			"owner": owner,
			"source_card": card,
			"options": opts,
		}
		b._log("「%s」等待抉择" % card.display_name)
		return true
	var e := b.effect_engine.get_effect(card.effect)
	var extra := {}
	if not e.is_empty():
		var need := str(e.get("scope", "")) in ["enemy_unit", "friendly_unit", "ally_unit"]
		if need:
			if target == null:
				return false
			extra["target"] = target
		var src := b._hq_of(owner)
		# 玩家在 UI 里指定的目标对 also 子效果同样生效（与 _play_order_effect 对齐）。
		if target != null:
			extra["_player_target"] = target
		if not b._apply_effect_on_targets(src, e, extra, card.display_name):
			return false
		# 【A7】第二段效果（effect.extra）必须和玩家路径完全一致 —— 见 _apply_extra。
		b._apply_extra(src, card, target, e, extra)
		b._spend(owner, _pay)
		b._hand_of(owner).erase(card)
		b._discard_of(owner).append(card)
		b._sweep_dead()
		return true
	# 老式指令卡（只有 kind/power）：直接按 kind 结算
	match card.kind:
		"damage":
			if target == null:
				return false
			var hit := b.compute_damage(card.power, card.element, target)
			target.take_damage(hit["damage"])
			b._log("%s对%s使用%s，造成%d伤害" % [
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
			b._draw_into(owner, card.power)
		"energy":
			b._gain(owner, card.power)
		_:
			return false
	b._spend(owner, _pay)
	b._hand_of(owner).erase(card)
	b._discard_of(owner).append(card)
	b._sweep_dead()
	return true


func _ai(owner: String) -> void:
	# 【绝不能走 ai_step()】ai_step() 的收尾动作是 _ai_end_phase()，那一步会把回合
	# 交给对方。_enemy_turn() 的调用方（end_turn）后面还会自己 _begin_turn()，
	# 两条路都推进回合 → 一次 end_turn 走掉两个回合（实测 turn 1 直接跳到 3）。
	# 所以这里只跑阶段本体，收尾交给调用方。
	var brain := b._ai_brain_for()
	b._ai_side = owner
	b._ai_phase = 0
	b._ai_usage = {"hq_skills": 0, "payoffs": 0, "skills": 0, "orders": 0, "fields": 0, "counters": 0}
	brain.reset_turn_state()
	var guard: int = 0
	var cap: int = 240
	while guard < cap:
		var did_any := false
		for phase in b.AI_PHASES:
			var inner: int = 0
			# 同一阶段连做多件事（例如连打两张指令、多个单位依次攻击），
			# 但每阶段每轮最多 12 件 —— 防止任何一条没限流住的分支把这里转死。
			while inner < 12:
				inner += 1
				guard += 1
				if guard >= cap or b.is_over() or b.turn_owner != owner:
					b._reset_ai_step()
					return
				if not b._ai_do(brain, owner, phase):
					break
				b._sweep_dead()
				did_any = true
		if not did_any:
			b._reset_ai_step()
			return
	b._reset_ai_step()
	print("[warn] %s 的 AI 单回合动作超过 %d 步，强制收工" % [owner, cap])


func _ai_attack_targets(owner:String) -> Array[Unit]:
	var out: Array[Unit] = []
	var ranked: Array = b._ai_brain_for().rank_attack_targets(b, owner)
	for u in ranked:
		if u is Unit and (u as Unit).hp > 0:
			out.append(u)
	return out
