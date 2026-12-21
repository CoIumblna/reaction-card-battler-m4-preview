extends RefCounted
## 钳击（pincer）子域：卡面 X 的解析/缓存、双向链接的唯一判定点、待指定状态与 AI 自动挑搭档。
## 从 battle.gd 拆出；保留 Battle 上的同名薄委托，外部调用方式不变。

var _b_ref: WeakRef

## 回指 Battle。用弱引用避免 RefCounted 强引用环导致整局 Battle 泄漏。
var b: Battle:
	get:
		return _b_ref.get_ref() if _b_ref != null else null
	set(value):
		_b_ref = weakref(value) if value != null else null


## 卡面印了 pincer 但数据里还没补 X 时的兜底（向后兼容 a008 这类老卡）。
const DEFAULT_PINCER_SPEC := {"kind": "stat_mod", "stat": "attack", "value": 2}

## 原始 cards.json 条目缓存（静态，跨 Battle 实例共享；与原 Battle 静态字段语义一致）。
static var _pincer_raw_loaded: bool = false
static var _pincer_raw_cache: Dictionary = {}


func _pincer_spec_of(unit: Unit) -> Dictionary:
	if unit == null:
		return {}
	var key := str(unit.id)
	if b._pincer_spec_cache.has(key):
		return b._pincer_spec_cache[key]
	# Card.from_dict 不认 pincer 字段（keywords 是 Array[String]，装不下字典），
	# 所以这里回到 cards.json 原始字典里读 —— 数据侧不用为了这个机制改 Card 类。
	# 读一次就缓存：stat_of 是热路径，每次属性查询都重读 JSON 会肉眼可见地变卡。
	var spec: Dictionary = b._pincer_spec_from_raw(key)
	b._pincer_spec_cache[key] = spec
	return spec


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
		var e := b.effect_engine.get_effect(eid) if b.effect_engine != null else {}
		return e.duplicate(true) if not e.is_empty() else {}
	# 形状二：字典 → 直接用，但必须自带 kind，否则「效果」是什么都不知道。
	if typeof(raw) == TYPE_DICTIONARY:
		var d: Dictionary = (raw as Dictionary).duplicate(true)
		return d if str(d.get("kind", "")) != "" else {}
	return {}


func register_pincer_spec(card_id: String, spec: Dictionary) -> bool:
	if card_id == "":
		return false
	if spec.is_empty():
		b._pincer_spec_cache.erase(card_id)
		return true
	if str(spec.get("kind", "")) == "":
		return false
	b._pincer_spec_cache[card_id] = spec.duplicate(true)
	return true


func pincer_active(unit: Unit) -> Dictionary:
	if unit == null or unit.hp <= 0 or unit.is_hq:
		return {}
	var partner = b.pincer_links.get(unit.get_instance_id(), null)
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
	if p.hp <= 0 or b.board.position_of(p).is_empty():
		return {}
	if b.board.position_of(unit).is_empty():
		return {}
	var spec: Dictionary = b.pincer_specs.get(unit.get_instance_id(), {})
	if spec.is_empty():
		spec = b._pincer_spec_of(unit)
	return spec


func _pincer_stat_bonus(unit: Unit, stat: String) -> int:
	var spec := b.pincer_active(unit)
	if spec.is_empty():
		return 0
	if str(spec.get("kind", "")) != "stat_mod":
		return 0
	if str(spec.get("stat", "attack")) != stat:
		return 0
	return int(spec.get("value", 0))


func _pincer_damage_reduction(unit: Unit) -> int:
	var spec := b.pincer_active(unit)
	if spec.is_empty() or str(spec.get("kind", "")) != "reduce_damage":
		return 0
	return int(spec.get("value", 0))


func _pincer_extra_attack_damage(unit: Unit) -> int:
	var spec := b.pincer_active(unit)
	if spec.is_empty():
		return 0
	if str(spec.get("kind", "")) not in ["damage", "damage_on_attack"]:
		return 0
	return int(spec.get("value", 0))


func pincer_needs_target(owner: String) -> bool:
	var u = b.pincer_pending.get(owner, null)
	if u == null or not (u is Unit):
		return false
	var pu: Unit = u
	# 等待期间本单位可能已经被打死了（对面有反制/冲击）——那时就不该再让玩家点。
	if pu.hp <= 0 or pu.owner != owner:
		b.pincer_pending.erase(owner)
		return false
	return true


func pincer_pending_unit(owner: String) -> Unit:
	if not b.pincer_needs_target(owner):
		return null
	var u = b.pincer_pending.get(owner, null)
	return u if u is Unit else null


func pincer_targets(owner: String) -> Array:
	var out: Array = []
	var u = b.pincer_pending.get(owner, null)
	if u == null or not (u is Unit):
		return out
	var self_u: Unit = u
	if self_u.hp <= 0:
		return out
	for cand in b.units_on_board(owner):
		if cand == null or cand.hp <= 0:
			continue
		if cand.is_hq:
			continue          # 「友方单位」不含总部
		if cand == self_u:
			continue          # 不能指定自己
		out.append(cand)
	return out


func set_pincer_partner(unit_id: String, partner_id: String) -> bool:
	var u := b._find_pincer_pending_unit(unit_id)
	if u == null:
		return false
	var p := b._find_unit_by_any_id(u.owner, partner_id)
	if p == null:
		return false
	return b._link_pincer(u, p)


func set_pincer_partner_unit(unit: Unit, partner: Unit) -> bool:
	if unit == null or partner == null:
		return false
	return b._link_pincer(unit, partner)


func cancel_pincer() -> void:
	b.pincer_pending.clear()


func _link_pincer(u: Unit, p: Unit) -> bool:
	if u == null or p == null or u == p:
		return false
	if p.hp <= 0 or p.is_hq or u.is_hq:
		return false
	if p.owner != u.owner:
		return false
	# 必须真的在场上（防止 UI 传进来一个已经死掉/回手的引用）
	if not b.units_on_board(u.owner).has(p) or not b.units_on_board(u.owner).has(u):
		return false
	var ui := u.get_instance_id()
	var pi := p.get_instance_id()
	# 数据没配 X 时用兜底 +2 攻：卡面印着「钳击」却完全没效果是最糟的手感。
	var spec := b._pincer_spec_of(u)
	if spec.is_empty():
		spec = DEFAULT_PINCER_SPEC.duplicate(true)
	# 先把双方身上可能存在的旧链接拆干净（换搭档 / 重复指定都不会留下悬空引用）
	b._forget_pincer(u)
	b._forget_pincer(p)
	# 【双向都写】A 的搭档是 B、B 的搭档是 A。
	# 只写一边的话「B 离场 → A 失效」能生效，但「A 离场 → B 失效」会漏掉 ——
	# 而用户明确要求「任意一方离场，效果消失」是对称的。
	b.pincer_links[ui] = p
	b.pincer_links[pi] = u
	b.pincer_specs[ui] = spec.duplicate(true)
	b.pincer_specs[pi] = spec.duplicate(true)
	b.pincer_pending.erase(u.owner)
	b._log("%s与%s结成钳击" % [u.display_name, p.display_name])
	return true


func _find_pincer_pending_unit(unit_id: String) -> Unit:
	for owner in b.pincer_pending.keys():
		var u = b.pincer_pending[owner]
		if u is Unit and b._unit_id_matches(u, unit_id):
			return u
	return null


func _find_unit_by_any_id(owner: String, unit_id: String) -> Unit:
	for u in b.units_on_board(owner):
		if b._unit_id_matches(u, unit_id):
			return u
	return null


func _unit_id_matches(u: Unit, unit_id: String) -> bool:
	if u == null or unit_id == "":
		return false
	if str(u.id) == unit_id:
		return true
	return str(u.get_instance_id()) == unit_id


func _on_deploy_pincer(nu: Unit) -> void:
	if nu == null or nu.is_hq:
		return
	# 只有卡面带 pincer 关键词、或数据里配了 pincer 字段的单位才走这套。
	var spec := b._pincer_spec_of(nu)
	if not nu.is_pincer() and spec.is_empty():
		return
	# 先清掉「本方上一个还挂着的待指定状态」：一次只允许有一个待指定单位，
	# 否则后一次部署会静默覆盖前一次，前一个单位永远拿不到效果也没有任何提示。
	if b.pincer_pending.has(nu.owner):
		var old = b.pincer_pending[nu.owner]
		if old is Unit and old != nu:
			# 不静默吞掉：写进战报，玩家才知道「上一张的钳击因为没指定搭档而作废了」。
			b._log("%s的钳击未指定搭档，已失效" % (old as Unit).display_name)
	b.pincer_pending.erase(nu.owner)
	var cands := b._pincer_candidates(nu)
	if cands.is_empty():
		# 场上只有它自己 → 直接不获得效果，也不进待指定状态（不报错、不弹窗）。
		return
	# AI 自己挑：见 _ai_pick_pincer_partner 的注释（选攻击最高的那个）。
	if bool(b.ai_sides.get(nu.owner, false)):
		var pick: Unit = b._ai_pick_pincer_partner(nu, cands)
		if pick != null:
			b._link_pincer(nu, pick)
		return
	# 人类玩家：挂起等 UI 点目标。
	#
	# 【和 pending_deploy（指向性部署特效）的关系】两套状态互不相干、可以同时存在：
	# 一张卡既带「部署：为 1 个友军提供护盾」又带钳击时，UI 应当先把 deploy 那个
	# 目标点完（has_pending_deploy / resolve_deploy_target），再处理钳击
	# （pincer_needs_target / set_pincer_partner）。顺序反了也不会崩 ——
	# 两个字典各记各的，只是玩家的操作流会别扭。
	b.pincer_pending[nu.owner] = nu
	b._log("%s已部署，请选择钳击搭档" % nu.display_name)


func _pincer_candidates(nu: Unit) -> Array:
	var out: Array = []
	if nu == null:
		return out
	for cand in b.units_on_board(nu.owner):
		if cand == null or cand.hp <= 0 or cand.is_hq or cand == nu:
			continue
		out.append(cand)
	return out


func _ai_pick_pincer_partner(nu: Unit, cands: Array) -> Unit:
	var best: Unit = null
	for c in cands:
		var cu: Unit = c
		if best == null:
			best = cu
			continue
		var ca := b.stat_of(cu, "attack")
		var ba := b.stat_of(best, "attack")
		if ca > ba:
			best = cu
		elif ca == ba and cu.hp > best.hp:
			best = cu
	return best


func _forget_pincer(u: Unit) -> void:
	if u == null:
		return
	var ui := u.get_instance_id()
	var partner = b.pincer_links.get(ui, null)
	if partner is Unit:
		# 搭档那边也要断开 —— 单向清理会留下「B 指向已死的 A」，
		# 虽然 pincer_active 会挡住（查不到 A 就返回 {}），但那是一条依赖额外判定的隐式约束。
		b.pincer_links.erase((partner as Unit).get_instance_id())
	b.pincer_links.erase(ui)
	b.pincer_specs.erase(ui)
	for owner in b.pincer_pending.keys():
		if b.pincer_pending[owner] == u:
			b.pincer_pending.erase(owner)
