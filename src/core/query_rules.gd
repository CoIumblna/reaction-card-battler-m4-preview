extends RefCounted
## 只读查询子域：UI 快照与合法目标/移动/攻击查询。保持纯读，不改动任何战斗状态。
## 从 battle.gd 拆出；保留 Battle 上的同名薄委托，外部调用方式不变。

var _b_ref: WeakRef

## 回指 Battle。用弱引用避免 RefCounted 强引用环导致整局 Battle 泄漏。
var b: Battle:
	get:
		return _b_ref.get_ref() if _b_ref != null else null
	set(value):
		_b_ref = weakref(value) if value != null else null


func snapshot() -> Dictionary:
	var lines: Dictionary = {}
	# order：每线的**显示顺序**（不含 HQ）。界面按这个顺序从左到右摆，
	# 与 Board.order 是同一份语义 —— 不再用「座位下标」当显示顺序。
	var order_map: Dictionary = {}
	for line in Board.LINES:
		var arr: Array = []
		for i in range(Board.SLOT_COUNT):
			arr.append(b.board.unit_at(line, i))
		lines[line] = arr
		order_map[line] = b.board.ordered_units_in(line)
	var phq := b._hq_of("player")
	var ehq := b._hq_of("enemy")
	return {
		"hand": b.hand.duplicate(),
		"enemy_hand": b.enemy_hand.duplicate(),
		"lines": lines,
		"order": order_map,
		"player_hq_hp": phq.hp if phq != null else 0,
		"enemy_hq_hp": ehq.hp if ehq != null else 0,
		"player_hq_max": phq.max_hp if phq != null else 0,
		"enemy_hq_max": ehq.max_hp if ehq != null else 0,
		"energy": b.energy,
		"max_energy": b.max_energy,
		"enemy_energy": b.enemy_energy,
		# 敌方指挥点上限。UI 的 KARDS 式指挥点框要显示「当前/上限」，
		# 之前 snapshot 里只有值没有上限，battle_screen 只好拿我方上限顶上 —— 
		# 双方上限不同时（AI 侧 ramp 过）就会显示错的数字。
		"enemy_max_energy": b.enemy_max_energy,
		"turn": b.turn,
		"opening_phase": b.opening_phase,
		"is_over": b.is_over(),
		"outcome": b.outcome(),
		"log": b.get_log(),
		"log_lines": b.log_lines.duplicate(),
		"turn_owner": b.turn_owner,
		"fields": b.fields.duplicate(true),
		"equips": b.equips.duplicate(true),
		"equip_slots": b.EQUIP_SLOTS,
		"first_move": b.first_move,
		"deck_left": b.deck.size(),
		"enemy_deck_left": b.enemy_deck.size(),
		"player_hq_abilities": phq.abilities.duplicate() if phq != null else [],
		"enemy_hq_abilities": ehq.abilities.duplicate() if ehq != null else [],
		"active_used": {"player": b.active_used.get("player", []).duplicate(), "enemy": b.active_used.get("enemy", []).duplicate()},
		"draw_blocked": b.draw_blocked.duplicate(),
		# 国家流派：两方各一份（纯读副本，UI 直接画点数条与两个流派按键）
		# 反制席：只暴露自己的数量，敌方给 -1（不发出去就等于不存在）。
		# 用户定稿：「发动不会有任何提示，敌方不知道，只知道你剩了指挥点没用」。
		"counter_slots": b.COUNTER_SLOTS,
		"counter_count": {
			"player": (b.counters.get("player", []) as Array).size(),
			"enemy": -1,
		},
		"nation": {
			"player": b.nation_state("player"),
			"enemy": b.nation_state("enemy"),
		},
		"insight": b.insight.duplicate(),
		"grave": b.grave.duplicate(true),
		# 【阵线容量】UI 需要知道「这条线还能不能再放一个单位」。
		# 以前只有 core 内部用 first_empty_unit_slot() 判定，满了就直接拒绝部署，
		# 而界面照样高亮落点、照样让位提示 —— 玩家松手后被静默拒绝，只觉得
		# 「点了没反应」。这里把容量与占用一起发出去，让 UI 能提前把满员线画灰。
		"line_capacity": {
			"player_support": b.board.capacity_of("player_support"),
			"front": b.board.capacity_of("front"),
			"enemy_support": b.board.capacity_of("enemy_support"),
		},
		"line_used": {
			"player_support": (b.board.ordered_units_in("player_support") as Array).size(),
			"front": (b.board.ordered_units_in("front") as Array).size(),
			"enemy_support": (b.board.ordered_units_in("enemy_support") as Array).size(),
		},
		# 牌库 / 弃牌堆的内容（给界面「看牌堆」用）。
		# 只复制数组壳子，元素仍是同一批 Card 对象 —— 只读，不会改动对局状态。
		# 【抉择】待选的选项表。UI 要画「屏幕中央复制三张卡」就得知道选项内容，
		# 而选项是打出时才生成的（不是卡面静态字段），必须从这里发出去。
		"pending_choice": {
			"active": not b.pending_choice.is_empty(),
			"owner": str(b.pending_choice.get("owner", "")),
			"source_name": str((b.pending_choice.get("source_card") as Card).display_name)
				if b.pending_choice.get("source_card") is Card else "",
			"options": b.choice_options(),
		},
		"deck_cards": b.deck.duplicate(),
		"discard_cards": b.discard.duplicate(),
		"enemy_discard_cards": b.enemy_discard.duplicate(),
	}


func legal_targets(card: Card) -> Array[Unit]:
	var out: Array[Unit] = []
	if card == null:
		return out
	if card.type == "unit":
		return out
	# 能量不够时没有任何合法目标：这是 core 的判定，UI 只认这里给出的集合。
	if card.cost > b.energy:
		return out
	# 【指令卡】旧版只看 card.target（"enemy"/"self"）—— 但 card.target 是按主效果 kind 推的
	# 默认值，数据里 95 张单槽卡的 card.target 与真正要指的那一侧对不上（如 o017 主效果是
	# 全体友军护盾 → target=self，但唯一要玩家选的是 also 里的敌方单位）。UI 的箭头按
	# effect scope 判合法、这里按 card.target 给集合 → 箭头红、松手打不出去。
	# 现在带 effect 的指令卡一律按 order_target_slots 的槽算：legal_targets 就是槽 0
	# （玩家要选的第一个目标）的合法集合，与 order_slot_targets(card, 0) 是同一份实现。
	if card.type == "order" and str(card.effect) != "" \
			and not b.effect_engine.get_effect(card.effect).is_empty():
		if b.order_target_slots(card).is_empty():
			return out
		return order_slot_targets(card, 0)
	var want := str(card.target)
	for line in Board.LINES:
		for u in b.board.units_in(line):
			if u == null or u.hp <= 0:
				continue
			if want == "enemy" and u.owner != "enemy":
				continue
			if want == "self" and u.owner != "player":
				continue
			out.append(u)
	return out


## 指令卡第 slot_idx 个「目标槽」的合法目标（玩家视角，纯读）。
## 槽的定义在 Battle.order_target_slots：effect 树里每种 scope（enemy_unit / friendly_unit /
## ally_unit）一个槽，按首次出现排序。判据：活着 + 在棋盘上 + 阵营对得上 + 不是 HQ 禁区
## （位移三兄弟不能指总部，和 UI _scope_ok / hq_target_forbidden 同一份 HQ_UNSAFE_KINDS）。
func order_slot_targets(card: Card, slot_idx: int = 0) -> Array[Unit]:
	var out: Array[Unit] = []
	if card == null:
		return out
	if card.cost > b.energy:
		return out
	if str(card.effect) == "":
		return out
	var slots: Array = b.order_target_slots(card)
	if slot_idx < 0 or slot_idx >= slots.size():
		return out
	var sl: Dictionary = slots[slot_idx]
	var scope := str(sl.get("scope", ""))
	var want_enemy: bool = scope == "enemy_unit"
	var hq_unsafe: bool = bool(sl.get("hq_unsafe", false))
	for line in Board.LINES:
		for u in b.board.units_in(line):
			if u == null or u.hp <= 0:
				continue
			if want_enemy and u.owner != "enemy":
				continue
			if not want_enemy and u.owner != "player":
				continue
			if u.is_hq and hq_unsafe:
				continue
			out.append(u)
	return out


func legal_moves(unit: Unit) -> Array:
	var out: Array = []
	if unit == null:
		return out
	var pos := b.board.position_of(unit)
	if pos.is_empty():
		return out
	if not unit.can_move():
		return out
	if b._energy_of(unit.owner) < unit.operation_cost:
		return out
	if str(pos[0]) != b._line_of(unit.owner):
		return out
	for u in b.board.units_in("front"):
		if u != null and u.owner != unit.owner:
			return out
	for i in range(Board.SLOT_COUNT):
		if b.board.unit_at("front", i) == null:
			out.append(["front", i])
	return out


func _kind_is_hq_unsafe(kind: String) -> bool:
	return kind in b.HQ_UNSAFE_KINDS


func hq_target_forbidden(e: Dictionary, target: Unit) -> bool:
	if target == null or not target.is_hq:
		return false
	return b._kind_is_hq_unsafe(str(e.get("kind", "")))


func _can_attack(attacker: Unit, target: Unit, log_reject: bool = false) -> bool:
	if attacker == null or target == null:
		return false
	if attacker.hp <= 0 or target.hp <= 0:
		return false
	if attacker.owner == target.owner:
		return false
	if not attacker.can_attack():
		return false
	var apos := b.board.position_of(attacker)
	var tpos := b.board.position_of(target)
	if apos.is_empty() or tpos.is_empty():
		return false
	if b._energy_of(attacker.owner) < attacker.operation_cost:
		return false
	# 【第四十一轮】狙击：无视相邻阵线限制，可攻击任意阵线的敌方单位。
	if not b._line_span_to(attacker, str(apos[0]), str(tpos[0])) and not attacker.has_keyword("sniper"):
		return false
	if b._is_guarded(target) and not attacker.ignores_guard():
		return false
	if attacker.is_bomber() and b.board.has_fighter(str(tpos[0])) and not target.is_fighter():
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
			for guard_u in b.board.units_in(l):
				if guard_u == null or guard_u.owner != target.owner \
						or guard_u.is_hq or guard_u.hp <= 0:
					continue
				if guard_u.has_taunt():
					if log_reject:
						b._log("%s的守域拦住了这次攻击（必须先解决%s）" % [
							guard_u.display_name, guard_u.display_name])
					return false
	return true


func legal_attacks(unit: Unit) -> Array[Unit]:
	var out: Array[Unit] = []
	if unit == null or not unit.can_attack():
		return out
	if b.board.position_of(unit).is_empty():
		return out
	if b._energy_of(unit.owner) < unit.operation_cost:
		return out
	for line in Board.LINES:
		for t in b.board.units_in(line):
			if t == null or t.owner == unit.owner:
				continue
			if b._can_attack(unit, t):
				out.append(t)
	return out
