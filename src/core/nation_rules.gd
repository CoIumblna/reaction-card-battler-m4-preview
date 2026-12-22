extends RefCounted
## 国家/流派子域：主国、国情值、payoff 的只读查询与消耗式结算。
## 从 battle.gd 拆出；所有跨子域调用经 b（Battle）的公开薄委托完成。

var _b_ref: WeakRef

## 【第二十七轮 · payoff 显式事务】结算期间 `charge_event` 的暂存帧栈。
## 每层 `use_nation_payoff` 一帧（与 `b._payoff_depth` 一一对应），帧形如
## `{"events": [[owner, gained, maxc], ...]}`。
## 为什么必须暂存：payoff 自己结算时会打 `charge_event`（例如须弥 6 点档「智慧之冠」
## 的追加效果 `ramp` 会打 `charge_event(owner, "ramp")`，枫丹「辩护」同理）。
## 若直接写进 `nation_charge`：① 失败时要把已经涨上去的点连本带利扣干净很绕；
## ② 涨点会先在效果内部可见。所以结算期间只记账不落地，成功 commit 才按原顺序回放，
## 失败 rollback 连暂存一起丢弃。
## 用数组帧而不是单个字典，是为了「payoff 里再触发 payoff」的嵌套调用也能各管各的账。
var _payoff_frames: Array = []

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
	# 【事务化 · 暂存再落地】payoff 结算中（正在执行 effect、b._payoff_depth > 0）：
	# 本次涨点不写 nation_charge，只把「这次 charge_event 本应加多少、当时的 maxc」记进当前帧。
	# commit 时逐条回放 clampi(cur + gained, 0, maxc)：与立即加的最终结果逐项相同
	# （含多条事件、越界夹紧、负值等情况，因为回放的顺序与每条的夹紧点都和原先一致）。
	# 条件同时要求帧栈非空：depth 若被外部置成 >0 而没有事务帧（异常态），退回立即写，绝不吞点。
	if b._payoff_depth > 0 and not _payoff_frames.is_empty():
		var frame: Dictionary = _payoff_frames[_payoff_frames.size() - 1]
		(frame["events"] as Array).append([owner, gained, maxc])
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
	# 【第二十七轮 · 显式事务】校验全部通过后才 begin：快照国情账本
	# （nation_charge / nation_claimed / _payoff_depth / 暂存帧栈），
	# 然后在事务里「先扣点、记 claimed、写日志、effect 结算」。
	#   · applied == false → rollback：账本逐项还原到进入前，期间暂存的 charge_event 涨点整帧丢弃；
	#   · applied == true  → commit：弹出本层暂存帧，把期间 charge_event 的涨点按原顺序落地。
	# 为什么必须暂存扣点与涨点：扣点放在结算之后，花掉的点会被 effect 自己 charge_event 赚回来
	# （等于白嫖）；扣点放在结算之前，又必须保证失败时「花出去的点」和「它赚回来的点」都能精确退回。
	# 事务把两边都收进一个快照里，顺序只有一处、回滚不会漏。
	var txn := _payoff_txn_begin()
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
		# 没打到任何目标 → 整笔回滚，当作没发生过。
		# 注意：日志按既有契约不回收（tools/verdict_check 依赖失败时仍留有「无法定罪」战报）；
		# effect 在失败前已经改掉的账本外状态（手牌/牌堆/血量/能量/日志…）也不在本事务内，
		# 详见 docs/第二十七轮-国情事务化.md「回滚覆盖面与盲区」。
		_payoff_txn_rollback(txn)
		return false
	_payoff_txn_commit(txn)
	return true


## 开启一次 payoff 事务：对「国情账本」做全量快照，并压入本层的暂存帧。
## 覆盖：nation_charge 全部键、nation_claimed 全部键（含数组元素顺序与数组对象身份）、
## _payoff_depth、暂存帧栈深度。调用方负责：成功后 `_payoff_txn_commit(txn)`，
## 失败后 `_payoff_txn_rollback(txn)`；两者都会弹出本层帧并把 _payoff_depth 还原。
func _payoff_txn_begin() -> Dictionary:
	var charge_snap: Dictionary = {}
	for k in b.nation_charge.keys():
		charge_snap[k] = b.nation_charge[k]
	var claimed_snap: Dictionary = {}
	var claimed_live: Dictionary = {}
	for k in b.nation_claimed.keys():
		var v = b.nation_claimed[k]
		if v is Array:
			# 快照内容；同时记住活数组对象 —— rollback 时原地还回去，
			# 这样调用前就持有的数组别名（外部引用）看到的内容也会逐项复原。
			claimed_snap[k] = (v as Array).duplicate()
			claimed_live[k] = v
		else:
			claimed_snap[k] = v
	var txn: Dictionary = {
		"charge": charge_snap,
		"claimed": claimed_snap,
		"claimed_live": claimed_live,
		"depth": b._payoff_depth,
		"frames": _payoff_frames.size(),
	}
	_payoff_frames.append({"events": []})
	return txn


## 提交：弹出本层暂存帧，把期间 charge_event 记下的涨点按事件发生顺序回放到 nation_charge。
## 回放使用与 charge_event 完全相同的 `clampi(cur + gained, 0, maxc)`，
## 因此成功路径的最终点数、claimed 顺序、日志、返回时点都与事务化之前逐项一致。
func _payoff_txn_commit(txn: Dictionary) -> void:
	var base_frames := int(txn.get("frames", 0))
	var events: Array = []
	if _payoff_frames.size() > base_frames:
		var frame: Dictionary = _payoff_frames.pop_back()
		events = frame.get("events", [])
	b._payoff_depth = int(txn.get("depth", 0))
	for ev in events:
		var ow := str(ev[0])
		var gained := int(ev[1])
		var maxc := int(ev[2])
		b.nation_charge[ow] = clampi(int(b.nation_charge.get(ow, 0)) + gained, 0, maxc)


## 回滚：把国情账本（charge / claimed）、_payoff_depth、暂存帧栈全部还原到 begin 时的快照。
## 本层（以及其内层若还留着）的暂存涨点整帧丢弃，绝不落地。
func _payoff_txn_rollback(txn: Dictionary) -> void:
	var base_frames := int(txn.get("frames", 0))
	if _payoff_frames.size() > base_frames:
		_payoff_frames.resize(base_frames)
	b._payoff_depth = int(txn.get("depth", 0))
	# nation_charge：先删事务期间新增的键，再把快照里的键值逐个放回（int 值类型，直接赋回即可）。
	var charge_snap: Dictionary = txn.get("charge", {})
	for k in b.nation_charge.keys():
		if not charge_snap.has(k):
			b.nation_charge.erase(k)
	for k in charge_snap.keys():
		b.nation_charge[k] = charge_snap[k]
	# nation_claimed：同样先删新增键；原有数组优先「原地」清空再回填快照内容（保序、保别名）。
	var claimed_snap: Dictionary = txn.get("claimed", {})
	var claimed_live: Dictionary = txn.get("claimed_live", {})
	for k in b.nation_claimed.keys():
		if not claimed_snap.has(k):
			b.nation_claimed.erase(k)
	for k in claimed_snap.keys():
		var want = claimed_snap[k]
		if claimed_live.has(k) and want is Array:
			var live: Array = claimed_live[k]
			live.clear()
			live.append_array(want as Array)
			b.nation_claimed[k] = live
		elif want is Array:
			b.nation_claimed[k] = (want as Array).duplicate()
		else:
			b.nation_claimed[k] = want


func _check_payoffs(_owner: String) -> void:
	pass
