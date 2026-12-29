extends RefCounted
## 战局存档状态：把一局 Battle 拍成 JSON 可序列化的字典（capture），再灌回一个刚 setup() 过的
## Battle（apply）。第三十七轮「自动存档 → 主菜单继续 → 回到上一回合的战场」。
##
## 【为什么不在 Battle 里加 to_dict / from_dict】
## Battle 里有 Card / Unit / Board 三层引用；纯值快照放这里，core 不用知道存档格式。
## 由 battle_screen._refresh() 在玩家回合开始时调 capture()，主菜单「继续」把 load_game() 的
## 结果交给 GameState.resume_state，battle_screen._new_battle() 建完局（同牌组/同关卡/同 seed、
## start_battle() 之后）调 apply()。
##
## 【字段形状】
##   · 必带 SaveSystem.REQUIRED_KEYS：turn / energy / player_hq_hp / enemy_hq_hp / hand / deck
##     （hand / deck 等牌堆 = Card id 的字符串数组；顺序就是抽牌/手牌顺序）
##   · <zone>_override：与 ids 同下标的数组。普通卡是 null；被改过的卡（如「镜像」复制的
##     cost=0 指令）存完整 Card 字段，重建时优先用它。这样普通卡只存 id（数据改了能跟着变），
##     动态改过的卡又不会丢字段。
##   · board：三条线 × 5 个座位，每格 null 或完整 Unit 字典（HQ 在支援线 0 号格）。
##   · avatars：battle.player / battle.enemies（化身 Unit，不在棋盘上但可能带 buff）。
##   · rng：{"seed": 十进制字符串, "state": 十进制字符串}。64 位整数进 JSON 会被当 double
##     丢精度，所以存字符串；apply 时 int(str) 原样还原。
##   · ai_seed：同样存十进制字符串（seed_value * 7919 + 13 仍可能超过 2^53）。
##   · coexist_settled：原始 key 是目标的 instance_id；capture 时换成稳定的单位引用键
##     （"front:2" / "player_support:0" / "avatar:player"），apply 时换回新对象的 instance_id。
##   · pincer_links / pincer_specs / pincer_pending / pending_deploy / pending_choice：
##     按稳定引用键或完整字典保存，apply 映射回新对象。
##   · meta：capture 先放空 {}；battle_screen 写入 {deck_path, level_index, seed}，
##     apply 不消费它（只给「继续」重建同一局用）。
##
## 不保存：_ai_brain（AI 决策缓存，apply 后置空、按 ai_seed 重建）、_card_cache / _pincer_spec_cache
## （纯缓存，可从数据表重算）、_payoff_depth / _ai_side / _ai_phase / _ai_usage（只在一次结算/一步
## AI 动作内有效，存档点永远在玩家回合的空闲时刻）、诊断流水 *_agent_calls / ai_rejected /
## ai_action_log。

const CARDS_JSON := "res://data/tables/cards.json"
const OWNERS := ["player", "enemy"]


# ================================================================ Unit（公开：tests 可直接单测）

## Unit 全部可变字段 → 纯字典（不含任何对象引用）。
static func unit_to_dict(u: Unit) -> Dictionary:
	if u == null:
		return {}
	var auras_out: Array = []
	for a in u.auras:
		if typeof(a) == TYPE_DICTIONARY:
			auras_out.append(_aura_to_dict(a))
	var tpl_out: Array = []
	for a in u.innate_template:
		if typeof(a) == TYPE_DICTIONARY:
			tpl_out.append(_aura_to_dict(a))
	var buffs_out: Array = []
	for bf in u.buffs:
		if bf == null:
			continue
		buffs_out.append({
			"kind": str(bf.kind),
			"stacks": int(bf.stacks),
			"duration": int(bf.duration),
		})
	return {
		"id": u.id,
		"name": u.display_name,
		"max_hp": u.max_hp,
		"hp": u.hp,
		"shield": u.shield,
		"attack": u.attack,
		"base_attack": u.base_attack,
		"has_moved": u.has_moved,
		"has_attacked": u.has_attacked,
		"attack_count": u.attack_count,
		"is_hq": u.is_hq,
		"operation_cost": u.operation_cost,
		"owner": u.owner,
		"unit_class": u.unit_class,
		"element": u.element,
		"auras": auras_out,
		"innate_template": tpl_out,
		"innate_timer": u.innate_timer,
		"immunities": _str_array(u.immunities),
		"keywords": _str_array(u.keywords),
		"abilities": _str_array(u.abilities),
		"fired_effects": _str_array(u.fired_effects),
		"smoke": u.smoke,
		"bulwark": u.bulwark,
		"advocate": u.advocate,
		"marked": u.marked,
		"damage_taken": u.damage_taken,
		"bulwark_progress": u.bulwark_progress,
		"bulwark_enabled": u.bulwark_enabled,
		"bulwark_gained": u.bulwark_gained,
		"nightsoul": u.nightsoul,
		"reborn_once": u.reborn_once,
		"taunt": u.taunt,
		"reflect": u.reflect,
		"reflect_used": u.reflect_used,
		"reaction_tier": u.reaction_tier,
		"buffs": buffs_out,
	}


## 纯字典 → 新 Unit（等价于「逐字段灌回」，不是 Unit.from_dict：后者不认 has_moved 等运行时字段）。
static func unit_from_dict(d: Dictionary) -> Unit:
	var u := Unit.new()
	_apply_unit_fields(u, d)
	return u


## 把 unit_to_dict 的结果写进任意 Unit（原地覆盖所有字段；已存在的对象引用保持有效）。
static func _apply_unit_fields(u: Unit, d: Dictionary) -> void:
	u.id = str(d.get("id", u.id))
	u.display_name = str(d.get("name", u.display_name))
	u.max_hp = int(d.get("max_hp", u.max_hp))
	u.hp = int(d.get("hp", u.hp))
	u.shield = int(d.get("shield", u.shield))
	u.attack = int(d.get("attack", u.attack))
	u.base_attack = int(d.get("base_attack", u.base_attack))
	u.has_moved = bool(d.get("has_moved", false))
	u.has_attacked = bool(d.get("has_attacked", false))
	u.attack_count = int(d.get("attack_count", 0))
	u.is_hq = bool(d.get("is_hq", u.is_hq))
	u.operation_cost = int(d.get("operation_cost", u.operation_cost))
	u.owner = str(d.get("owner", u.owner))
	u.unit_class = str(d.get("unit_class", u.unit_class))
	u.element = str(d.get("element", u.element))
	u.auras.clear()
	for a in _as_array(d.get("auras", [])):
		u.auras.append(_aura_from(a))
	u.innate_template.clear()
	for a in _as_array(d.get("innate_template", [])):
		u.innate_template.append(_aura_from(a))
	u.innate_timer = int(d.get("innate_timer", Unit.INNATE_REGEN_TURNS))
	_fill_str_array(u.immunities, d.get("immunities", []))
	_fill_str_array(u.keywords, d.get("keywords", []))
	_fill_str_array(u.abilities, d.get("abilities", []))
	_fill_str_array(u.fired_effects, d.get("fired_effects", []))
	u.smoke = bool(d.get("smoke", false))
	u.bulwark = int(d.get("bulwark", 0))
	u.advocate = int(d.get("advocate", 0))
	u.marked = int(d.get("marked", 0))
	u.damage_taken = int(d.get("damage_taken", 0))
	u.bulwark_progress = int(d.get("bulwark_progress", 0))
	u.bulwark_enabled = bool(d.get("bulwark_enabled", false))
	u.bulwark_gained = bool(d.get("bulwark_gained", false))
	u.nightsoul = int(d.get("nightsoul", 0))
	u.reborn_once = bool(d.get("reborn_once", false))
	u.taunt = int(d.get("taunt", 0))
	u.reflect = int(d.get("reflect", 0))
	u.reflect_used = bool(d.get("reflect_used", false))
	u.reaction_tier = str(d.get("reaction_tier", ""))
	u.buffs.clear()
	for bd in _as_array(d.get("buffs", [])):
		if typeof(bd) != TYPE_DICTIONARY:
			continue
		var bf := Buff.new()
		bf.kind = str(bd.get("kind", ""))
		bf.stacks = int(bd.get("stacks", 1))
		bf.duration = int(bd.get("duration", 1))
		u.buffs.append(bf)


static func _aura_to_dict(a: Dictionary) -> Dictionary:
	return {
		"element": str(a.get("element", Element.NONE)),
		"amount": float(a.get("amount", 0.0)),
		"duration": int(a.get("duration", 0)),
		"innate": bool(a.get("innate", false)),
	}


static func _aura_from(a) -> Dictionary:
	if typeof(a) != TYPE_DICTIONARY:
		return {"element": Element.NONE, "amount": 0.0, "duration": 0, "innate": false}
	return _aura_to_dict(a)


# ================================================================ Card

## Card 全部字段 → 纯字典（键名与 cards.json 一致，Card.from_dict 可直接吃回去）。
static func card_to_dict(c: Card) -> Dictionary:
	if c == null:
		return {}
	return {
		"id": c.id,
		"name": c.display_name,
		"type": c.type,
		"cost": c.cost,
		"operation_cost": c.operation_cost,
		"element": c.element,
		"unit_class": c.unit_class,
		"keywords": _str_array(c.keywords),
		"abilities": _str_array(c.abilities),
		"attack": c.attack,
		"defense": c.defense,
		"kind": c.kind,
		"power": c.power,
		"aura_amount": c.aura_amount,
		"target": c.target,
		"effect": c.effect,
		"duration": c.duration,
		"desc": c.desc,
		"choice": c.choice.duplicate(true),
		"limit": c.limit,
		"rarity": c.rarity,
		"nation": c.nation,
	}


## cards.json 原始条目：卡 id -> 原始字典（保留 pincer 等 Card 类不认识的字段）。
static func _catalog_raw() -> Dictionary:
	var out: Dictionary = {}
	var data := DataLoader.load_json(CARDS_JSON)
	for item in data.get("cards", []):
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var cid := str((item as Dictionary).get("id", ""))
		if cid != "" and not out.has(cid):
			out[cid] = item
	return out


## 这张卡是否已偏离卡表原型（例如被改成 cost=0）。普通卡返回 false。
static func _card_differs(c: Card, cat: Dictionary) -> bool:
	if c == null or c.id == "" or not cat.has(c.id):
		return true
	var proto := Card.from_dict(cat[c.id])
	return JSON.stringify(card_to_dict(c), "", true) != JSON.stringify(card_to_dict(proto), "", true)


## 从 id（+ 可选完整字段覆盖）重建一张 Card。
static func _card_from(id: String, override, cat: Dictionary) -> Card:
	if typeof(override) == TYPE_DICTIONARY:
		var c := Card.from_dict(override)
		if c.id == "":
			c.id = id
		return c
	if cat.has(id):
		return Card.from_dict(cat[id])
	# 数据表里找不到（旧存档 / 被删的卡）：造占位卡，保证牌堆张数不静默缩水。
	return Card.from_dict({"id": id, "name": id, "type": "order", "cost": 0})


static func _pack_zone(out: Dictionary, zone: String, cards, cat: Dictionary) -> void:
	var ids: Array = []
	var ovs: Array = []
	if typeof(cards) == TYPE_ARRAY:
		for c in cards:
			if c == null or not (c is Card):
				continue
			var card: Card = c
			ids.append(card.id)
			ovs.append(card_to_dict(card) if _card_differs(card, cat) else null)
	out[zone] = ids
	out[zone + "_override"] = ovs


static func _restore_zone(target_arr: Array, ids, overrides, cat: Dictionary) -> void:
	target_arr.clear()
	if typeof(ids) != TYPE_ARRAY:
		return
	var ovs: Array = overrides if typeof(overrides) == TYPE_ARRAY else []
	for i in range((ids as Array).size()):
		var id := str(ids[i])
		if id == "":
			continue
		var ov = ovs[i] if i < ovs.size() else null
		target_arr.append(_card_from(id, ov, cat))


# ================================================================ capture

## 把一局 Battle 的可恢复状态拍成 JSON 可序列化字典。
## 不修改 b（纯读）；不依赖 b.snapshot()（那里的 lines 元素是 Unit 引用）。
static func capture(b) -> Dictionary:
	var out: Dictionary = {}
	if b == null or b.board == null:
		return out
	var phq: Unit = b.board.unit_at("player_support", Board.HQ_SLOT)
	var ehq: Unit = b.board.unit_at("enemy_support", Board.HQ_SLOT)
	out["turn"] = int(b.turn)
	out["energy"] = int(b.energy)
	out["max_energy"] = int(b.max_energy)
	out["enemy_energy"] = int(b.enemy_energy)
	out["enemy_max_energy"] = int(b.enemy_max_energy)
	out["player_hq_hp"] = int(phq.hp) if phq != null else 0
	out["enemy_hq_hp"] = int(ehq.hp) if ehq != null else 0

	# ---- 牌堆（id 数组 + 被改过的卡覆盖）
	var cat := _catalog_raw()
	_pack_zone(out, "hand", b.hand, cat)
	_pack_zone(out, "deck", b.deck, cat)
	_pack_zone(out, "discard", b.discard, cat)
	_pack_zone(out, "enemy_hand", b.enemy_hand, cat)
	_pack_zone(out, "enemy_deck", b.enemy_deck, cat)
	_pack_zone(out, "enemy_discard", b.enemy_discard, cat)

	# ---- 单位引用表：稳定键 -> Unit（棋盘座位 + 化身）
	var refs: Dictionary = {}
	_collect_refs(b, refs)
	var inst_keys: Dictionary = {}
	for key in refs.keys():
		inst_keys[(refs[key] as Unit).get_instance_id()] = str(key)

	# ---- 棋盘（三线 × 5 座，null 或完整 Unit）
	var board_data: Dictionary = {}
	for line in Board.LINES:
		var arr: Array = []
		for i in range(Board.SLOT_COUNT):
			var u: Unit = b.board.unit_at(str(line), i)
			arr.append(unit_to_dict(u) if u != null else null)
		board_data[str(line)] = arr
	out["board"] = board_data

	# ---- 化身（battle.player / battle.enemies）
	var avatars: Dictionary = {}
	avatars["player"] = unit_to_dict(b.player) if b.player != null else null
	var em: Array = []
	if b.enemies != null:
		for e in b.enemies:
			em.append(unit_to_dict(e) if e != null else null)
	avatars["enemies"] = em
	out["avatars"] = avatars

	# ---- 场地 / 装备 / 墓地 / 反制
	out["fields"] = _clean_fields(b.fields)
	out["equips"] = _clean_equips(b.equips)
	out["grave"] = _clean_grave(b.grave)
	var cts: Dictionary = {"player": [], "enemy": []}
	for owner in OWNERS:
		for entry in _as_array(b.counters.get(owner, [])):
			if typeof(entry) != TYPE_DICTIONARY:
				continue
			var card = entry.get("card")
			var cid := ""
			var cov = null
			if card is Card:
				cid = (card as Card).id
				if _card_differs(card, cat):
					cov = card_to_dict(card)
			cts[owner].append({
				"card": cid,
				"card_override": cov,
				"effect_id": str(entry.get("effect_id", "")),
				"cond": str(entry.get("cond", "enemy_order")),
				"armed_serial": int(entry.get("armed_serial", 0)),
			})
	out["counters"] = cts

	# ---- 标量 / 按方分桶的字典
	out["turn_owner"] = str(b.turn_owner)
	out["turn_serial"] = int(b.turn_serial)
	out["opening_phase"] = bool(b.opening_phase)
	out["first_move"] = str(b.first_move)
	out["fatigue_cnt"] = int(b.fatigue_cnt)
	out["enemy_fatigue_cnt"] = int(b.enemy_fatigue_cnt)
	out["enemy_turns_taken"] = int(b.enemy_turns_taken)
	out["mulligan_used"] = bool(b.mulligan_used)
	out["enemy_mulligan_used"] = bool(b.enemy_mulligan_used)
	out["draw_blocked"] = _owner_ints(b.draw_blocked)
	out["active_used"] = _owner_str_arrays(b.active_used)
	out["nation_id"] = _owner_strings(b.nation_id)
	out["nation_charge"] = _owner_ints(b.nation_charge)
	out["nation_claimed"] = _owner_int_arrays(b.nation_claimed)
	out["insight"] = _owner_ints(b.insight)
	out["akasha_rare"] = _owner_bools(b.akasha_rare)
	out["draw_count"] = _owner_ints(b.draw_count)
	out["discard_count"] = _owner_ints(b.discard_count)
	out["team_blessings"] = _owner_str_arrays(b.team_blessings)
	out["ai_noise"] = float(b.ai_noise)
	out["ai_seed"] = str(int(b.ai_seed))
	out["ai_profiles"] = _owner_strings(b.ai_profiles)
	out["ai_sides"] = _owner_bools(b.ai_sides)
	out["defer_deploy_for"] = str(b.defer_deploy_for)

	# ---- 共存型反应已结算表：instance_id -> 稳定引用键
	var cs: Dictionary = {}
	for inst in b.coexist_settled.keys():
		var ck := str(inst_keys.get(int(inst), ""))
		if ck == "":
			continue
		var names: Array = []
		for n in _as_array(b.coexist_settled[inst]):
			names.append(str(n))
		cs[ck] = names
	out["coexist_settled"] = cs

	# ---- 随机数：64 位整数用十进制字符串，避免 JSON double 丢精度
	out["rng"] = {"seed": str(b.rng.seed), "state": str(b.rng.state)}

	# ---- 钳击 / 待结算目标 / 待抉择 / 镜像原型
	var links: Dictionary = {}
	for inst in b.pincer_links.keys():
		var partner = b.pincer_links[inst]
		var k1 := str(inst_keys.get(int(inst), ""))
		var k2 := str(inst_keys.get((partner as Unit).get_instance_id(), "")) if partner is Unit else ""
		if k1 != "" and k2 != "":
			links[k1] = k2
	out["pincer_links"] = links
	var specs: Dictionary = {}
	for inst in b.pincer_specs.keys():
		var sk := str(inst_keys.get(int(inst), ""))
		if sk == "":
			continue
		var sp = b.pincer_specs[inst]
		if typeof(sp) == TYPE_DICTIONARY:
			specs[sk] = (sp as Dictionary).duplicate(true)
	out["pincer_specs"] = specs
	var pending_pincer: Dictionary = {}
	for owner in b.pincer_pending.keys():
		var pu = b.pincer_pending[owner]
		if pu is Unit:
			var pk := str(inst_keys.get((pu as Unit).get_instance_id(), ""))
			if pk != "":
				pending_pincer[str(owner)] = pk
	out["pincer_pending"] = pending_pincer

	var pending_deploy: Dictionary = {}
	if typeof(b.pending_deploy) == TYPE_DICTIONARY and not (b.pending_deploy as Dictionary).is_empty():
		var pdu = b.pending_deploy.get("unit")
		if pdu is Unit:
			var dk := str(inst_keys.get((pdu as Unit).get_instance_id(), ""))
			if dk != "":
				var effs: Array = []
				for e in _as_array(b.pending_deploy.get("effects", [])):
					if typeof(e) == TYPE_DICTIONARY:
						effs.append((e as Dictionary).duplicate(true))
				pending_deploy = {"unit": dk, "effects": effs}
	out["pending_deploy"] = pending_deploy

	var pending_choice: Dictionary = {}
	if typeof(b.pending_choice) == TYPE_DICTIONARY and not (b.pending_choice as Dictionary).is_empty():
		pending_choice["owner"] = str(b.pending_choice.get("owner", "player"))
		var sc = b.pending_choice.get("source_card")
		pending_choice["source_card"] = card_to_dict(sc) if sc is Card else null
		var opts: Array = []
		for op in _as_array(b.pending_choice.get("options", [])):
			if typeof(op) == TYPE_DICTIONARY:
				opts.append((op as Dictionary).duplicate(true))
		pending_choice["options"] = opts
	out["pending_choice"] = pending_choice

	out["last_order_card"] = (b._last_order_card as Dictionary).duplicate(true) \
		if typeof(b._last_order_card) == TYPE_DICTIONARY else {}

	# ---- 日志（存起来不崩：ui_snapshot / 战报面板续上最后 14 行）
	out["log_lines"] = _str_array(b.log_lines)

	# ---- meta 由调用方（battle_screen）填：deck_path / level_index / seed
	out["meta"] = {}
	return out


static func _collect_refs(b, refs: Dictionary) -> void:
	if b.player is Unit:
		refs["avatar:player"] = b.player
	if b.enemies != null:
		for i in range(b.enemies.size()):
			if b.enemies[i] is Unit:
				refs["avatar:enemy:%d" % i] = b.enemies[i]
	for line in Board.LINES:
		for i in range(Board.SLOT_COUNT):
			var u: Unit = b.board.unit_at(str(line), i)
			if u != null:
				refs["%s:%d" % [str(line), i]] = u


# ================================================================ apply

## 把 capture() 的字典（可以是 JSON 读回来的：数字是 float）灌回一个刚 setup() 过的 Battle。
## 返回 true = 已按存档覆盖；false = 字典不合法 / 棋盘没 setup，此时可能已改了一部分，不要当成成功。
static func apply(b, data: Dictionary) -> bool:
	if b == null or typeof(data) != TYPE_DICTIONARY or data.is_empty():
		return false
	if b.board == null:
		return false
	for k in SaveSystem.REQUIRED_KEYS:
		if not data.has(k):
			return false
	if typeof(data.get("board", null)) != TYPE_DICTIONARY:
		return false
	for line in Board.LINES:
		if not b.board.slots.has(line):
			return false

	var cat := _catalog_raw()
	var refs: Dictionary = {}

	# ---- 1) 棋盘：HQ / 已有单位原地覆盖（保持 board.ENEMY_HQ / PLAYER_HQ 引用），否则新建
	var board_data: Dictionary = data["board"]
	for line in Board.LINES:
		var lname := str(line)
		var slots: Array = b.board.slots[lname]
		var arr = board_data.get(lname, [])
		if typeof(arr) != TYPE_ARRAY:
			arr = []
		var hq_seat: bool = (lname == "enemy_support" or lname == "player_support")
		for i in range(Board.SLOT_COUNT):
			var d = arr[i] if i < (arr as Array).size() else null
			var cur = slots[i]
			if typeof(d) == TYPE_DICTIONARY:
				if cur is Unit:
					_apply_unit_fields(cur, d)
					refs["%s:%d" % [lname, i]] = cur
				else:
					var nu := unit_from_dict(d)
					slots[i] = nu
					refs["%s:%d" % [lname, i]] = nu
			elif hq_seat and i == Board.HQ_SLOT and cur is Unit:
				# 总部座位永远不清空：存档缺这一项时保留 setup() 造的总部
				refs["%s:%d" % [lname, i]] = cur
			else:
				slots[i] = null
		b.board._rebuild_order(lname)
	var ehq_u: Unit = b.board.unit_at("enemy_support", Board.HQ_SLOT)
	if ehq_u != null:
		b.board.ENEMY_HQ = ehq_u
	var phq_u: Unit = b.board.unit_at("player_support", Board.HQ_SLOT)
	if phq_u != null:
		b.board.PLAYER_HQ = phq_u

	# ---- 2) 化身：原地覆盖（battle.player / battle.enemies[i] 引用不变）
	var avatars = data.get("avatars", {})
	if typeof(avatars) == TYPE_DICTIONARY:
		var pd_u = avatars.get("player")
		if typeof(pd_u) == TYPE_DICTIONARY and b.player is Unit:
			_apply_unit_fields(b.player, pd_u)
			refs["avatar:player"] = b.player
		var en = avatars.get("enemies", [])
		if typeof(en) == TYPE_ARRAY and b.enemies != null:
			for i in range(mini(b.enemies.size(), (en as Array).size())):
				var ed = en[i]
				if typeof(ed) == TYPE_DICTIONARY and b.enemies[i] is Unit:
					_apply_unit_fields(b.enemies[i], ed)
					refs["avatar:enemy:%d" % i] = b.enemies[i]

	# ---- 3) 牌堆
	_restore_zone(b.hand, data.get("hand", []), data.get("hand_override", []), cat)
	_restore_zone(b.deck, data.get("deck", []), data.get("deck_override", []), cat)
	_restore_zone(b.discard, data.get("discard", []), data.get("discard_override", []), cat)
	_restore_zone(b.enemy_hand, data.get("enemy_hand", []), data.get("enemy_hand_override", []), cat)
	_restore_zone(b.enemy_deck, data.get("enemy_deck", []), data.get("enemy_deck_override", []), cat)
	_restore_zone(b.enemy_discard, data.get("enemy_discard", []), data.get("enemy_discard_override", []), cat)

	# ---- 4) 标量 / 按方分桶字典
	b.turn = int(data.get("turn", 0))
	b.energy = int(data.get("energy", 0))
	b.max_energy = int(data.get("max_energy", 0))
	b.enemy_energy = int(data.get("enemy_energy", 0))
	b.enemy_max_energy = int(data.get("enemy_max_energy", 0))
	b.turn_owner = str(data.get("turn_owner", "player"))
	b.turn_serial = int(data.get("turn_serial", 0))
	b.opening_phase = bool(data.get("opening_phase", false))
	b.first_move = str(data.get("first_move", ""))
	b.fatigue_cnt = int(data.get("fatigue_cnt", 0))
	b.enemy_fatigue_cnt = int(data.get("enemy_fatigue_cnt", 0))
	b.enemy_turns_taken = int(data.get("enemy_turns_taken", 0))
	b.mulligan_used = bool(data.get("mulligan_used", false))
	b.enemy_mulligan_used = bool(data.get("enemy_mulligan_used", false))
	b.draw_blocked = _owner_ints(data.get("draw_blocked", {}))
	b.active_used = _owner_str_arrays(data.get("active_used", {}))
	b.nation_id = _owner_strings(data.get("nation_id", {}))
	b.nation_charge = _owner_ints(data.get("nation_charge", {}))
	b.nation_claimed = _owner_int_arrays(data.get("nation_claimed", {}))
	b.insight = _owner_ints(data.get("insight", {}))
	b.akasha_rare = _owner_bools(data.get("akasha_rare", {}))
	b.draw_count = _owner_ints(data.get("draw_count", {}))
	b.discard_count = _owner_ints(data.get("discard_count", {}))
	b.team_blessings = _owner_str_arrays(data.get("team_blessings", {}))
	b.ai_noise = float(data.get("ai_noise", 0.0))
	b.ai_seed = int(str(data.get("ai_seed", str(b.ai_seed))))
	if typeof(data.get("ai_profiles", null)) == TYPE_DICTIONARY:
		b.ai_profiles = _owner_strings(data["ai_profiles"])
	if typeof(data.get("ai_sides", null)) == TYPE_DICTIONARY:
		b.ai_sides = _owner_bools(data["ai_sides"])
	b.defer_deploy_for = str(data.get("defer_deploy_for", b.defer_deploy_for))
	b.fields = _clean_fields(data.get("fields", {}))
	b.equips = _clean_equips(data.get("equips", {}))
	b.grave = _clean_grave(data.get("grave", []))

	# ---- 5) 反制席：card -> id（+覆盖）→ 新 Card
	var counters: Dictionary = {"player": [], "enemy": []}
	var cdata = data.get("counters", {})
	if typeof(cdata) == TYPE_DICTIONARY:
		for owner in OWNERS:
			for e in _as_array(cdata.get(owner, [])):
				if typeof(e) != TYPE_DICTIONARY:
					continue
				var cid := str(e.get("card", ""))
				if cid == "":
					continue
				var card := _card_from(cid, e.get("card_override"), cat)
				counters[owner].append({
					"card": card,
					"effect_id": str(e.get("effect_id", "")),
					"cond": str(e.get("cond", "enemy_order")),
					"armed_serial": int(e.get("armed_serial", 0)),
				})
	b.counters = counters

	# ---- 6) 引用型状态：coexist_settled / 钳击 / 待结算
	b.coexist_settled.clear()
	var cs = data.get("coexist_settled", {})
	if typeof(cs) == TYPE_DICTIONARY:
		for key in (cs as Dictionary).keys():
			var cu = refs.get(str(key), null)
			if not (cu is Unit):
				continue
			var names: Array = []
			for n in _as_array(cs[key]):
				names.append(str(n))
			b.coexist_settled[(cu as Unit).get_instance_id()] = names

	b.pincer_links.clear()
	b.pincer_specs.clear()
	b.pincer_pending.clear()
	var pl = data.get("pincer_links", {})
	if typeof(pl) == TYPE_DICTIONARY:
		for k in (pl as Dictionary).keys():
			var a = refs.get(str(k), null)
			var c = refs.get(str(pl[k]), null)
			if a is Unit and c is Unit:
				b.pincer_links[(a as Unit).get_instance_id()] = c
	var ps = data.get("pincer_specs", {})
	if typeof(ps) == TYPE_DICTIONARY:
		for k in (ps as Dictionary).keys():
			var a2 = refs.get(str(k), null)
			var spec = ps[k]
			if a2 is Unit and typeof(spec) == TYPE_DICTIONARY:
				b.pincer_specs[(a2 as Unit).get_instance_id()] = (spec as Dictionary).duplicate(true)
	var pp = data.get("pincer_pending", {})
	if typeof(pp) == TYPE_DICTIONARY:
		for owner in (pp as Dictionary).keys():
			var pu = refs.get(str(pp[owner]), null)
			if pu is Unit:
				b.pincer_pending[str(owner)] = pu

	b.pending_deploy = {}
	var pd = data.get("pending_deploy", {})
	if typeof(pd) == TYPE_DICTIONARY and not (pd as Dictionary).is_empty():
		var pdu = refs.get(str((pd as Dictionary).get("unit", "")), null)
		if pdu is Unit:
			var effs: Array = []
			for e in _as_array((pd as Dictionary).get("effects", [])):
				if typeof(e) == TYPE_DICTIONARY:
					effs.append((e as Dictionary).duplicate(true))
			b.pending_deploy = {"unit": pdu, "effects": effs}

	b.pending_choice = {}
	var pc = data.get("pending_choice", {})
	if typeof(pc) == TYPE_DICTIONARY and not (pc as Dictionary).is_empty():
		var sc_card: Card = null
		if typeof(pc.get("source_card")) == TYPE_DICTIONARY:
			sc_card = Card.from_dict(pc["source_card"])
		var opts: Array = []
		for op in _as_array(pc.get("options", [])):
			if typeof(op) == TYPE_DICTIONARY:
				opts.append((op as Dictionary).duplicate(true))
		b.pending_choice = {
			"owner": str(pc.get("owner", "player")),
			"source_card": sc_card,
			"options": opts,
		}

	var loc = data.get("last_order_card", {})
	b._last_order_card = (loc as Dictionary).duplicate(true) if typeof(loc) == TYPE_DICTIONARY else {}

	# ---- 7) 日志 + 随机数
	b.log_lines.clear()
	for line in _as_array(data.get("log_lines", [])):
		b.log_lines.append(str(line))
	var rngd = data.get("rng", {})
	if typeof(rngd) == TYPE_DICTIONARY:
		if (rngd as Dictionary).has("seed"):
			b.rng.seed = int(str(rngd["seed"]))
		if (rngd as Dictionary).has("state"):
			b.rng.state = int(str(rngd["state"]))

	# ---- 8) AI 瞬时态：决策脑置空（按 ai_seed 重建），分步状态归零
	b._ai_brain = null
	b._reset_ai_step()
	return true


# ================================================================ 清洗 / 规整小工具

static func _as_array(v) -> Array:
	return v if typeof(v) == TYPE_ARRAY else []


static func _str_array(arr) -> Array:
	var out: Array = []
	if typeof(arr) == TYPE_ARRAY:
		for s in arr:
			out.append(str(s))
	return out


static func _fill_str_array(target: Array, src) -> void:
	target.clear()
	if typeof(src) != TYPE_ARRAY:
		return
	for s in src:
		target.append(str(s))


static func _owner_ints(v) -> Dictionary:
	var out: Dictionary = {"player": 0, "enemy": 0}
	if typeof(v) == TYPE_DICTIONARY:
		for k in OWNERS:
			out[k] = int((v as Dictionary).get(k, 0))
	return out


static func _owner_int_arrays(v) -> Dictionary:
	var out: Dictionary = {"player": [], "enemy": []}
	if typeof(v) == TYPE_DICTIONARY:
		for k in OWNERS:
			var arr: Array = []
			for n in _as_array((v as Dictionary).get(k, [])):
				arr.append(int(n))
			out[k] = arr
	return out


static func _owner_strings(v) -> Dictionary:
	var out: Dictionary = {"player": "", "enemy": ""}
	if typeof(v) == TYPE_DICTIONARY:
		for k in OWNERS:
			out[k] = str((v as Dictionary).get(k, ""))
	return out


static func _owner_bools(v) -> Dictionary:
	var out: Dictionary = {"player": false, "enemy": false}
	if typeof(v) == TYPE_DICTIONARY:
		for k in OWNERS:
			out[k] = bool((v as Dictionary).get(k, false))
	return out


static func _owner_str_arrays(v) -> Dictionary:
	var out: Dictionary = {"player": [], "enemy": []}
	if typeof(v) == TYPE_DICTIONARY:
		for k in OWNERS:
			out[k] = _str_array((v as Dictionary).get(k, []))
	return out


## 场地：{"player": [{id,name,abilities,turns}], "enemy": [...]}，turns 规整回 int。
static func _clean_fields(v) -> Dictionary:
	var out: Dictionary = {"player": [], "enemy": []}
	if typeof(v) != TYPE_DICTIONARY:
		return out
	for owner in OWNERS:
		for f in _as_array((v as Dictionary).get(owner, [])):
			if typeof(f) != TYPE_DICTIONARY:
				continue
			out[owner].append({
				"id": str(f.get("id", "")),
				"name": str(f.get("name", "")),
				"abilities": _str_array(f.get("abilities", [])),
				"turns": int(f.get("turns", 0)),
			})
	return out


## 制式装备：{"player": [{id,name,unit_class,attack,defense,...}], "enemy": [...]}。
static func _clean_equips(v) -> Dictionary:
	var out: Dictionary = {"player": [], "enemy": []}
	if typeof(v) != TYPE_DICTIONARY:
		return out
	for owner in OWNERS:
		for e in _as_array((v as Dictionary).get(owner, [])):
			if typeof(e) != TYPE_DICTIONARY:
				continue
			var d: Dictionary = (e as Dictionary).duplicate(true)
			if d.has("attack"):
				d["attack"] = int(d["attack"])
			if d.has("defense"):
				d["defense"] = int(d["defense"])
			if d.has("unit_class"):
				d["unit_class"] = str(d["unit_class"])
			out[owner].append(d)
	return out


## 墓地：每条 {owner, name, card: {id,name,type,cost,attack,defense,...}}。
static func _clean_grave(v) -> Array:
	var out: Array = []
	for e in _as_array(v):
		if typeof(e) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = (e as Dictionary).duplicate(true)
		d["owner"] = str(d.get("owner", ""))
		d["name"] = str(d.get("name", ""))
		var card = d.get("card", {})
		d["card"] = (card as Dictionary).duplicate(true) if typeof(card) == TYPE_DICTIONARY else {}
		out.append(d)
	return out
