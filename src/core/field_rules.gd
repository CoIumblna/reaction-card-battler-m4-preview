extends RefCounted
## 场地牌子域：铺设、回合开始派发、单条场地特效与 also 递归、场地光环查询。
## 从 battle.gd 拆出；保留 Battle 上的同名薄委托，外部调用方式不变。

var _b_ref: WeakRef

## 回指 Battle。用弱引用避免 RefCounted 强引用环导致整局 Battle 泄漏。
var b: Battle:
	get:
		return _b_ref.get_ref() if _b_ref != null else null
	set(value):
		_b_ref = weakref(value) if value != null else null


func _play_field_card(card: Card, owner: String) -> bool:
	if card == null or card.type != "field":
		return false
	var side: Array = b.fields.get(owner, [])
	if side.size() >= b.FIELD_SLOTS:
		b._log("%s：场地已满（%d/%d），无法再铺" % [card.display_name, side.size(), b.FIELD_SLOTS])
		return false
	# 必须走 _spend / _hand_of：这里写死 energy/hand 的话，
	# 敌方 AI 铺场地会去扣**玩家**的指挥点和手牌。
	b._spend(owner, card.cost)
	b._hand_of(owner).erase(card)
	side.append({
		"id": card.id, "name": card.display_name,
		"abilities": card.abilities.duplicate(),
		"turns": card.duration if card.duration > 0 else 2,
	})
	b.fields[owner] = side
	b._log("%s铺开场地（持续%d回合）" % [card.display_name, card.duration if card.duration > 0 else 2])
	# on_deploy 类特效：打出时立即结算一次（如召唤/抽牌）。
	for eid in card.abilities:
		var e := b.effect_engine.get_effect(str(eid))
		if str(e.get("trigger", "")) == "on_deploy":
			b._field_fire(owner, e)
	return true


func _dispatch_field_turn(owner: String) -> void:
	var side: Array = b.fields.get(owner, [])
	var keep: Array = []
	for f in side:
		for eid in f.get("abilities", []):
			var e := b.effect_engine.get_effect(str(eid))
			if str(e.get("trigger", "")) == "turn_start":
				b._field_fire(owner, e)
		f["turns"] = int(f.get("turns", 0)) - 1
		if int(f["turns"]) <= 0:
			b._log("%s场地失效" % str(f.get("name", "")))
		else:
			keep.append(f)
	b.fields[owner] = keep


func _field_fire(owner: String, e: Dictionary) -> void:
	if e.is_empty():
		return
	var kind := str(e.get("kind", ""))
	var val := int(e.get("value", 0))
	var scope := str(e.get("scope", "self"))
	match kind:
		"ramp":
			b._gain(owner, val)
		"draw":
			b._draw_into(owner, val)
		"heal":
			if scope == "friendly_hq":
				var hq := b._hq_of(owner)
				if hq != null:
					hq.heal(val)
					b._log("%s场地：总部恢复%d" % [str(e.get("name", "")), val])
			else:
				for t in b._units_of(owner):
					t.heal(val)
		"damage":
			if scope == "enemy_hq":
				var foe := b._opposite_hq(owner)
				if foe != null:
					foe.take_damage(val)
					b._log("%s场地：敌方总部受%d伤" % [str(e.get("name", "")), val])
			else:
				var pick := b._first_non_hq(b._opposite(owner))
				if pick != null:
					b._effect_damage(pick, val, str(e.get("element", "")), null,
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
			var ghost := b._summon_token_owner(owner, spec)
			b._log("%s：召唤 %s" % [str(e.get("name", "")), ghost.display_name if ghost != null else "（无空位）"])
		"tutor_type":
			b._tutor_type(owner, str(e.get("card_type", "unit")), str(e.get("name", "")))
		"stat_mod":
			# passive 光环走 _field_stat_bonus，不在这里一次性加。
			pass
		"reduce_damage":
			pass
		"shield":
			for t in b._units_of(owner):
				t.shield += val
		"smoke":
			# 锁国令：我方全体（含之后进场的）进入烟幕。
			for t in b._units_of(owner):
				if t.is_hq:
					continue
				t.set_smoke(true)
			b._log("%s：我方全体进入烟幕" % str(e.get("name", "")))
		"deny_draw":
			var blocked_side := owner if str(e.get("scope", "")) == "self" else b._opposite(owner)
			b.draw_blocked[blocked_side] = int(b.draw_blocked.get(blocked_side, 0)) + val
			b._log("%s：%s下回合少抽 %d 张" % [str(e.get("name", "")),
				"我方" if blocked_side == owner else "敌方", val])
		"bulwark":
			for t in b._units_of(owner):
				if t.is_hq:
					continue
				t.bulwark = mini(2, t.bulwark + maxi(1, val))
				t.bulwark_enabled = true
			b._log("%s：我方全体获得重嶂" % str(e.get("name", "")))
		"advocate":
			for t in b._units_of(owner):
				if t.is_hq:
					continue
				t.advocate += maxi(1, val)
	# 【also 子效果】七圣的很多技能是两段的（「治疗并抽 2 张」/「烟幕并断抽」）。
	# 主结算 _apply_effect_on_targets 会处理 also，但场地走的是 _field_fire 自己的
	# match，于是 f37 霜月之坊的「also 抽 2」和 jp_sakoku 的「also 断抽」永不发生。
	# 这里补一个通用回路：also 里的每一条都当独立特效，交给同一条 _field_fire 递归结算
	# （深度 1 就够了 —— 数据里没有 also 套 also，加个上限防止脏数据打爆栈）。
	b._fire_also_field(owner, e, 0)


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
		b._field_fire(owner, se)


func _summon_token_owner(owner: String, spec: Dictionary) -> Unit:
	var line := b._line_of(owner)
	var slot := b.board.first_empty_unit_slot(line)
	if slot == -1:
		slot = b.board.first_empty_unit_slot("front")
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
	b.board.place(ghost, line, slot)
	return ghost


func _field_grants_smoke(owner: String) -> bool:
	for f in b.fields.get(owner, []):
		for eid in f.get("abilities", []):
			var e := b.effect_engine.get_effect(str(eid))
			if str(e.get("kind", "")) == "smoke":
				return true
	return false


func _field_stat_bonus(owner: String, stat: String) -> int:
	var res := 0
	for f in b.fields.get(owner, []):
		for eid in f.get("abilities", []):
			var e := b.effect_engine.get_effect(str(eid))
			if str(e.get("trigger", "")) == "passive" and str(e.get("kind", "")) == "stat_mod" \
					and str(e.get("stat", "")) == stat:
				res += int(e.get("value", 0))
	return res


func _field_damage_reduction(owner: String) -> int:
	var res := 0
	for f in b.fields.get(owner, []):
		for eid in f.get("abilities", []):
			var e := b.effect_engine.get_effect(str(eid))
			if str(e.get("trigger", "")) == "passive" and str(e.get("kind", "")) == "reduce_damage":
				res += int(e.get("value", 0))
	return res
