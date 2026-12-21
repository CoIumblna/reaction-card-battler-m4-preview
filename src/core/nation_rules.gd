extends RefCounted
## 国家/流派子域：主国、国情值、payoff 的只读查询与消耗式结算。
## 从 battle.gd 拆出；所有跨子域调用经 b（Battle）的公开薄委托完成。

var _b_ref: WeakRef

## 回指 Battle。用弱引用避免 RefCounted 强引用环导致整局 Battle 泄漏。
var b: Battle:
	get:
		return _b_ref.get_ref() if _b_ref != null else null
	set(value):
		_b_ref = weakref(value) if value != null else null


func set_nation(owner: String, p_nation: String) -> bool:
	if b.nation_table.get_nation(p_nation).is_empty():
		return false
	b.nation_id[owner] = p_nation
	return true


func _loc_field(d: Dictionary, key: String, fallback: String) -> String:
	if DataLoader.language == "en":
		var v := str(d.get(key + "_en", ""))
		if v != "":
			return v
	return fallback


func nation_state(owner: String) -> Dictionary:
	var nid := str(b.nation_id.get(owner, ""))
	var n := b.nation_table.get_nation(nid)
	if n.is_empty():
		return {"id": "", "name": "", "charge": 0, "max": 6, "charge_name": "",
			"claimed": [], "payoffs": [], "style_a": {}, "style_b": {}}
	var maxc := int(n.get("max_charge", 6))
	return {
		"id": nid,
		"name": b._loc_field(n, "name", str(n.get("name", nid))),
		"charge": int(b.nation_charge.get(owner, 0)),
		"max": maxc,
		"charge_name": b._loc_field(n, "charge_name", str(n.get("charge_name", ""))),
		# 【2026-12-13 消耗式】payoffs 现在每一档都带 affordable / times，
		# 界面据此点亮「能花的那几档」，而不是显示一条只进不出的进度条。
		"payoffs": b.payoff_options(owner),
		"claimed": (b.nation_claimed.get(owner, []) as Array).duplicate(),
		"style_a": b._style_skill(owner, str(n.get("style_a", ""))),
		"style_b": b._style_skill(owner, str(n.get("style_b", ""))),
	}


func _style_skill(owner: String, effect_id: String) -> Dictionary:
	if effect_id == "":
		return {}
	var e := b.effect_engine.get_effect(effect_id)
	if e.is_empty():
		return {}
	# 【键格式必须和 use_hq_active 一致】这里原来用「hq 实例 id:effect_id」的复合键，
	# 而 use_hq_active 里查/写的是裸 effect_id。于是同一个技能两套账：
	# 放完之后 _style_skill 认为「还没用过」→ 按钮照样亮着、提示可点，
	# 玩家再点一次 core 直接 return false，界面一句话都不给 ——
	# 用户感受到的就是「技能开不出来」。统一成裸 id（每个 HQ 的两把流派技能 id 本身唯一）。
	var key := effect_id
	var used: Array = b.active_used.get(owner, [])
	var cost := int(e.get("cost", 0))
	var scope := str(e.get("scope", ""))
	return {
		"id": effect_id,
		"name": str(e.get("name", effect_id)),
		"desc": str(e.get("desc", "")),
		"cost": cost,
		"scope": scope,
		"needs_target": scope in ["enemy_unit", "friendly_unit", "ally_unit"],
		"ready": not used.has(key) and b._energy_of(owner) >= cost,
		"reason": "used" if used.has(key) else ("energy" if b._energy_of(owner) < cost else ""),
	}


func charge_event(owner: String, event: String, amount: int = 1) -> void:
	var nid := str(b.nation_id.get(owner, ""))
	if nid == "":
		return
	var n := b.nation_table.get_nation(nid)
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
	b.nation_charge[owner] = clampi(int(b.nation_charge.get(owner, 0)) + gained, 0, maxc)


func payoff_options(owner: String) -> Array:
	var nid := str(b.nation_id.get(owner, ""))
	var n := b.nation_table.get_nation(nid)
	if n.is_empty():
		return []
	var cur := int(b.nation_charge.get(owner, 0))
	var claimed: Array = b.nation_claimed.get(owner, [])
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
			"name": b._loc_field(p, "name", str(p.get("name", ""))),
			"desc": b._loc_field(p, "desc", str(p.get("desc", ""))),
			"affordable": cur >= th,
			"times": times,
		})
	return out


func use_nation_payoff(owner: String, threshold: int) -> bool:
	if b.is_over():
		return false
	var nid := str(b.nation_id.get(owner, ""))
	var n := b.nation_table.get_nation(nid)
	if n.is_empty():
		return false
	var hq := b._hq_of(owner)
	if hq == null or hq.hp <= 0:
		return false
	var cur := int(b.nation_charge.get(owner, 0))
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
	b.nation_charge[owner] = clampi(cur - threshold, 0, int(n.get("max_charge", 6)))
	var claimed: Array = b.nation_claimed.get(owner, [])
	claimed.append(threshold)
	b.nation_claimed[owner] = claimed
	var who := "我方" if owner == "player" else "敌方"
	b._log("%s消耗 %d 点%s，发动「%s」" % [who, threshold,
		str(n.get("charge_name", "")), str(hit.get("name", ""))])
	b._payoff_depth += 1
	var applied: bool = b._apply_effect_on_targets(hq, e, {}, str(hit.get("name", "")))
	b._payoff_depth -= 1
	if not applied:
		# 没打到任何目标 → 全额退还（含它自己在这期间涨的点），当作没发生过。
		b.nation_charge[owner] = clampi(cur, 0, int(n.get("max_charge", 6)))
		var back: Array = b.nation_claimed.get(owner, [])
		if not back.is_empty() and int(back[back.size() - 1]) == threshold:
			back.remove_at(back.size() - 1)
		b.nation_claimed[owner] = back
		return false
	return true


func _check_payoffs(_owner: String) -> void:
	pass
