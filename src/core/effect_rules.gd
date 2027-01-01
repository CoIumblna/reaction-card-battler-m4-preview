extends RefCounted
## 特效结算子域：trigger 派发、作用目标解析/自动补目标、单条效果 kind 注册表分派、虚空牌库与衍生物/复活/教学。
## 从 battle.gd 拆出；保留 Battle 上的同名薄委托，外部调用/触发路径不变。
## 需要 Battle 状态的读取与写入全部通过 b（Battle），跨子域结算仍走 Battle 的唯一入口。

var _b_ref: WeakRef
const SaveStateScript := preload("res://src/core/save_state.gd")

## 回指 Battle。用弱引用避免 RefCounted 强引用环导致整局 Battle 泄漏。
var b: Battle:
	get:
		return _b_ref.get_ref() if _b_ref != null else null
	set(value):
		_b_ref = weakref(value) if value != null else null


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
	for e in b.effect_engine.effects_with_trigger(src, trigger):
		if not b.effect_engine.can_fire_once(src, e):
			continue
		var fired := b._apply_effect_on_targets(src, e, extra)
		if fired:
			b.effect_engine.mark_fired_once(src, e)


func _auto_target(src: Unit, scope: String) -> Unit:
	var want_enemy := scope == "enemy_unit"
	var pool := b.units_on_board(b._opposite(src.owner) if want_enemy else src.owner)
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
			return b._opposite_hq(src.owner)
	return best


## 这个目标能不能当这个 scope 的目标：活着 + 阵营对得上。
## enemy_unit 要对方的人；friendly_unit / ally_unit 要自己人（和旧 _fill_target 的判据逐字一致）。
func _target_fits_scope(src: Unit, scope: String, t: Unit) -> bool:
	if src == null or t == null or t.hp <= 0:
		return false
	var want_enemy: bool = scope == "enemy_unit"
	return (t.owner != src.owner) if want_enemy else (t.owner == src.owner)


## 玩家是否亲手为这个 scope 指过目标（多目标槽表 / 旧单目标 _player_target）。
## verdict 用它决定「要不要自动改判到已立案的人」—— 玩家自己点的目标不许偷偷换。
func _player_chose_scope(extra: Dictionary, scope: String) -> bool:
	if extra.get("_player_target") is Unit:
		return true
	var tb = extra.get("_target_by_scope")
	return tb is Dictionary and (tb as Dictionary).get(scope) is Unit


func _fill_target(src: Unit, scope: String, extra: Dictionary) -> void:
	if not (scope in ["enemy_unit", "friendly_unit", "ally_unit"]):
		return
	if extra.get("target") is Unit:
		return
	# 【多目标槽】玩家为这个 scope 单独选的目标最优先。
	# extra["_target_by_scope"] = {scope: Unit}（order_multi_target：一条指令 2 个槽各选各的）。
	var by_scope = extra.get("_target_by_scope")
	if by_scope is Dictionary:
		var st = (by_scope as Dictionary).get(scope)
		if st is Unit and _target_fits_scope(src, scope, st):
			extra["target"] = st
			return
	# 玩家在 UI 里指的目标优先于自动目标（指向性指令「松手即选中」）。
	# 只在 owner 与 scope 匹配时采纳，不匹配仍走自动 —— 防止指错阵营的脏数据。
	var pt = extra.get("_player_target")
	if pt is Unit and _target_fits_scope(src, scope, pt):
		extra["target"] = pt
		return
	var t := b._auto_target(src, scope)
	if t != null:
		extra["target"] = t


## 把一条特效定义展开成「主效果 + also 子效果」的扁平列表（只读，按结算顺序）。
## also 在数据里多数是 Array，rc1 / rc3 写成了单个 Dictionary —— 两种都认。
## 目标槽（order_target_slots）与结算（_apply_effect_on_targets）共用这一份展开，
## 两处对「这条特效树到底有哪些段」的口径不许出现第二份。
func _effect_tree_parts(e: Dictionary) -> Array:
	var parts: Array = [e]
	var also_raw = e.get("also", [])
	if typeof(also_raw) == TYPE_ARRAY:
		for sub in (also_raw as Array):
			if typeof(sub) == TYPE_DICTIONARY:
				parts.append(sub)
	elif typeof(also_raw) == TYPE_DICTIONARY:
		parts.append(also_raw)
	return parts


func _apply_effect_on_targets(src: Unit, e: Dictionary, extra: Dictionary, caption: String = "") -> bool:
	# 一条特效 = 主效果 + 若干「追加效果」(e["also"])。
	# 七圣的很多技能是两段的（造成伤害并治疗自己 / 全体治疗并召唤），
	# 与其为每种组合新增 kind，不如让特效自己带一串追加项。
	b._fill_target(src, str(e.get("scope", "")), extra)
	var ok := b._apply_one_effect(src, e, extra, caption)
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
		var sub_scope := str(se.get("scope", ""))
		# 【混 scope 的 also 不能再沿用主效果的 target】
		# extra["target"] 是 _fill_target 按主效果的 scope 填的（_play_order_effect 甚至
		# 在进来之前就写死了主目标）。子效果 scope 不同却继承同一个 Unit，_effect_targets
		# 会因为「阵营对不上」返回空数组 —— 整条子效果被静默吞掉（ao037 的治疗、
		# o022 的攻击力 +1 都是这么丢的）。换 scope 就丢掉继承来的 target，交给
		# _fill_target 按本 scope 重新取：_target_by_scope（多目标槽）→ _player_target → 自动目标。
		# 同 scope 的子效果保留 target：一张牌对同一个敌人「造成伤害并附着」共用一个人。
		if sub_scope != str(e.get("scope", "")):
			sub_extra.erase("target")
		b._fill_target(src, sub_scope, sub_extra)
		b._apply_one_effect(src, se, sub_extra, caption)
	return ok


func akasha_pool() -> Array:
	if b._akasha_pool.is_empty():
		var data := DataLoader.load_json(b.AKASHA_POOL_PATH)
		b._akasha_pool = data.get("cards", [])
	return b._akasha_pool


func _discard_cheapest(owner: String) -> Card:
	var h := b._hand_of(owner)
	# 跳过正在结算的这张卡本身：它不是「手牌里的另一张」。
	var pool: Array = []
	for c in h:
		if c == b._playing_card:
			continue
		pool.append(c)
	if pool.is_empty():
		return null
	var worst: Card = pool[0]
	for c in pool:
		if c.cost < worst.cost:
			worst = c
	h.erase(worst)
	b._discard_of(owner).append(worst)
	b._note_discard(owner)
	b._log("%s弃掉%s" % ["我方" if owner == "player" else "敌方", worst.display_name])
	return worst


func _akasha_pull(owner: String, caption: String) -> bool:
	var pool := b.akasha_pool()
	if pool.is_empty():
		return false
	if b._hand_of(owner).is_empty():
		return false
	b._discard_cheapest(owner)
	var rare := []
	var common := []
	for entry in pool:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		if bool(entry.get("rare", false)):
			rare.append(entry)
		else:
			common.append(entry)
	var bucket: Array = rare if (bool(b.akasha_rare[owner]) and not rare.is_empty()) else pool
	var pick: Dictionary = bucket[b.rng.randi_range(0, bucket.size() - 1)]
	b.akasha_rare[owner] = false
	var card := b._card_by_id(str(pick.get("id", "")))
	if card == null:
		return false
	b._hand_of(owner).append(card)
	b._log("%s的「%s」从知识池调取到「%s」" % ["我方" if owner == "player" else "敌方", caption, card.display_name])
	b.charge_event(owner, "akasha")
	return true


func _tutor_type(owner: String, card_type: String, caption: String) -> bool:
	var dk := b._deck_of(owner)
	var idx := -1
	for i in range(dk.size()):
		if str((dk[i] as Card).type) == card_type:
			idx = i
			break
	if idx < 0:
		b._log("%s的「%s」没找到%s类卡" % ["我方" if owner == "player" else "敌方",
			caption, card_type])
		return false
	var got: Card = dk[idx]
	dk.remove_at(idx)
	if b._hand_of(owner).size() < b.MAX_HAND:
		b._hand_of(owner).append(got)
		b._log("%s的「%s」检索到「%s」" % ["我方" if owner == "player" else "敌方", caption, got.display_name])
	else:
		b._discard_of(owner).append(got)
		b._log("%s的「%s」检索到「%s」但手牌已满，进弃牌堆" % ["我方" if owner == "player" else "敌方", caption, got.display_name])
	return true


func _tutor_high_cost(owner: String, caption: String) -> bool:
	if b._hand_of(owner).is_empty():
		b._log("%s的「%s」没有可弃的手牌" % ["我方" if owner == "player" else "敌方", caption])
		return true
	b._discard_cheapest(owner)
	var dk := b._deck_of(owner)
	if dk.is_empty():
		return false
	var best: Card = dk[0]
	for c in dk:
		if c.cost > best.cost:
			best = c
	dk.erase(best)
	if b._hand_of(owner).size() < b.MAX_HAND:
		b._hand_of(owner).append(best)
	else:
		b._discard_of(owner).append(best)
	b._log("%s的「%s」定向抽到「%s」" % ["我方" if owner == "player" else "敌方", caption, best.display_name])
	return true


func _resurrect_one(owner: String, caption: String) -> bool:
	if b.grave.is_empty():
		b._log("%s的「%s」没有可复活的单位" % ["我方" if owner == "player" else "敌方", caption])
		return true
	var idx := -1
	for i in range(b.grave.size() - 1, -1, -1):
		if str(b.grave[i].get("owner", "")) == owner:
			idx = i
			break
	if idx < 0:
		b._log("%s的「%s」没有可复活的单位" % ["我方" if owner == "player" else "敌方", caption])
		return true
	var slot := b.board.first_empty_unit_slot(b._line_of(owner))
	if slot == -1:
		b._log("%s的「%s」失败：支援线已满" % ["我方" if owner == "player" else "敌方", caption])
		return true
	var spec: Dictionary = b.grave[idx].get("card", {})
	b.grave.remove_at(idx)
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
	nu.bulwark_enabled = str(b.nation_id.get(owner, "")) == "liyue"
	# 用户定稿：还魂诗是「部署」—— 吃 blitz、吃部署特效，但否则吃召唤失调。
	if nu.is_blitz():
		nu.reset_actions()
	else:
		nu.block_actions()
	b.board.place(nu, b._line_of(owner), slot)
	b._log("%s的「%s」让%s以 1 点生命归来" % ["我方" if owner == "player" else "敌方", caption, nu.display_name])
	b._dispatch_effects(nu, EffectEngine.TRIGGER_ON_DEPLOY)
	return true


func _summon_token(src: Unit, spec: Dictionary) -> Unit:
	var line := b._line_of(src.owner)
	var slot := b.board.first_empty_unit_slot(line)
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
	if not b.board.place(u, line, slot):
		return null
	return u


func _effect_targets(src: Unit, scope: String, extra: Dictionary) -> Array:
	var out: Array = []
	var own := src.owner
	match scope:
		"self":
			out.append(src)
		"adjacent_friendly":
			var pos: Array = b.board.position_of(src)
			if not pos.is_empty():
				for u in b.board.units_in(str(pos[0])):
					if u == null or u == src or u.owner != own:
						continue
					var p2: Array = b.board.position_of(u)
					if not p2.is_empty() and absi(int(p2[1]) - int(pos[1])) == 1:
						out.append(u)
		"all_friendly":
			out = b.units_on_board(own)
		"all_enemy":
			out = b.units_on_board(b._opposite(own))
		"enemy_unit":
			var et = extra.get("target")
			if et is Unit and et.owner == b._opposite(own):
				out.append(et)
			# 没有明确目标时**绝不**回落成全体 —— 那会把「打 1 个」变成「打所有」。
			# 调用方（_apply_effect_on_targets）会先补一个自动目标再进来。
		"friendly_unit", "ally_unit":
			var ft = extra.get("target")
			if ft is Unit and ft.owner == own:
				out.append(ft)
		"enemy_hq":
			out.append(b._opposite_hq(own))
		"friendly_hq":
			out.append(b._hq_of(own))
	return out


func _dispatch_on_enter_front(unit: Unit) -> void:
	if unit == null or unit.hp <= 0:
		return
	for e in b.effect_engine.effects_with_trigger(unit, EffectEngine.TRIGGER_ON_ENTER_FRONT):
		if not b.effect_engine.can_fire_once(unit, e):
			continue
		match str(e.get("kind", "")):
			"deny_draw":
				# scope=all_enemy：对手被断抽 N 次
				var foe := b._opposite(unit.owner)
				b.draw_blocked[foe] = int(b.draw_blocked.get(foe, 0)) + int(e.get("value", 1))
				b._log("%s的「%s」生效：%s下回合不抽牌" % [unit.display_name, str(e.get("name", "")), "敌方" if foe == "enemy" else "我方"])
			"damage":
				var scope := str(e.get("scope", ""))
				if scope == "enemy_hq":
					var hq := b._opposite_hq(unit.owner)
					var dealt := hq.take_damage(int(e.get("value", 0)))
					b._log("%s的「%s」生效：%s总部受到%d伤害" % [unit.display_name, str(e.get("name", "")), "敌方" if unit.owner == "player" else "我方", dealt])
				elif scope == "enemy_unit":
					pass
			_:
				pass
		b.effect_engine.mark_fired_once(unit, e)


## ─────────────────────────── effect kind 注册表分派（第二十七轮） ───────────────────────────
## 原来 _apply_one_effect 是一个约 545 行的 `match kind`：新增 kind 要在枚举 / 白名单 / match 多处改。
## 现在 kind → 处理函数，分三段查表：
##   · KIND_GLOBAL_HANDLERS  : 在目标解析之前调用一次，返回值就是 _apply_one_effect 的返回值；
##   · KIND_TARGET_HANDLERS  : 对 _effect_targets() 的每个存活目标调用一次；
##   · KIND_TARGET_PRECHECKS : 目标循环前的前置判定（目前只有 verdict），返回 false → 整条返回 false。
## 新增 kind：写一个 `_apply_kind_<name>(ctx: Dictionary)`，在对应注册表加一行即可。
## handler 共用同一个 ctx（由 _apply_one_effect 的公共前导算出）：
##   src / e / extra / who_name / value / scope / foe / who / t（t 仅逐目标 handler 使用；
##   verdict 改判目标时把新目标写回 ctx["t"]，调度器据此对真正被打中的目标做退场清理）。
## 逐目标 handler 的返回码：KIND_TARGET_CONTINUE = 原分支里的 `continue`（跳过本目标的退场清理）；
##   KIND_TARGET_DONE = 正常结束（执行退场清理）。未知 kind 查不到 handler → 不做任何事、只做清理，
##   与原 `_: pass` 等价。
## 注意：kind 字面量必须留在本文件（tests/effect_kinds_test.gd [6] 扫的是 core 源文本）。
const KIND_TARGET_CONTINUE := 0
const KIND_TARGET_DONE := 1

const KIND_GLOBAL_HANDLERS := {
	"reduce_damage": "_apply_kind_reduce_damage",
	"deny_draw": "_apply_kind_deny_draw",
	"draw": "_apply_kind_draw",
	"add_card": "_apply_kind_add_card",
	"no_counter": "_apply_kind_no_counter",
	"forbid_move": "_apply_kind_forbid_move",
	"ramp": "_apply_kind_ramp",
	"mill": "_apply_kind_mill",
	"summon": "_apply_kind_summon",
	"insight": "_apply_kind_insight",
	"akasha": "_apply_kind_akasha",
	"tutor_high": "_apply_kind_tutor_high",
	"resurrect": "_apply_kind_resurrect",
	"swap_hand": "_apply_kind_swap_hand",
	"tutor_type": "_apply_kind_tutor_type",
	"equip": "_apply_kind_equip",
	"intel_pick": "_apply_kind_intel_pick",
	"discard_random": "_apply_kind_discard_random",
	"credit_freeze": "_apply_kind_credit_freeze",
	"copy_card": "_apply_kind_copy_card",
	"steal_card": "_apply_kind_steal_card",
}

const KIND_TARGET_HANDLERS := {
	"stat_mod": "_apply_kind_stat_mod",
	"damage": "_apply_kind_damage",
	"heal": "_apply_kind_heal",
	"shield": "_apply_kind_shield",
	"suppress": "_apply_kind_suppress",
	"bounce": "_apply_kind_bounce",
	"execute": "_apply_kind_execute",
	"splash": "_apply_kind_splash",
	"bulwark": "_apply_kind_bulwark",
	"seal": "_apply_kind_seal",
	"advocate": "_apply_kind_advocate",
	"mark": "_apply_kind_mark",
	"verdict": "_apply_kind_verdict",
	"sacrifice": "_apply_kind_sacrifice",
	"reset_action": "_apply_kind_reset_action",
	"smoke": "_apply_kind_smoke",
	"recall": "_apply_kind_recall",
	"nightsoul": "_apply_kind_nightsoul",
	"taunt": "_apply_kind_taunt",
	"drain": "_apply_kind_drain",
	"element_shift": "_apply_kind_element_shift",
	"aura_drain": "_apply_kind_aura_drain",
	"chain": "_apply_kind_chain",
	"mirror": "_apply_kind_mirror",
	"steal_buff": "_apply_kind_steal_buff",
	"purge": "_apply_kind_purge",
	"siphon": "_apply_kind_siphon",
	"reflect": "_apply_kind_reflect",
	"push_back": "_apply_kind_push_back",
	"blood_pact": "_apply_kind_blood_pact",
	"attach": "_apply_kind_attach",
	"grant_keyword": "_apply_kind_grant_keyword",
	"set_stat": "_apply_kind_set_stat",
	"clone_unit": "_apply_kind_clone_unit",
	"amplify": "_apply_kind_amplify",
	# 【第四十一轮】6 种新机制（copy_card / steal_card 是全局 handler，见上）
	"pull": "_apply_kind_pull",
	"silence": "_apply_kind_silence",
	"swap_attack": "_apply_kind_swap_attack",
	"swap_hp": "_apply_kind_swap_hp",
}

const KIND_TARGET_PRECHECKS := {
	"verdict": "_precheck_verdict",
}


func _apply_one_effect(src: Unit, e: Dictionary, extra: Dictionary, caption: String = "") -> bool:
	var kind := str(e.get("kind", ""))
	# 指令卡没有「施法单位」，借总部的 owner 结算；日志要显示卡名而不是总部名。
	var who_name: String = caption if caption != "" else src.display_name
	var value := int(e.get("value", 0))
	var scope := str(e.get("scope", ""))
	var foe := b._opposite(src.owner)
	var who := "我方" if src.owner == "player" else "敌方"
	var ctx := {
		"src": src, "e": e, "extra": extra, "who_name": who_name,
		"value": value, "scope": scope, "foe": foe, "who": who, "t": null,
	}
	# 第一段：全局分支（draw / summon / tutor_type …）—— 不进目标循环，直接返回。
	var global_handler: String = KIND_GLOBAL_HANDLERS.get(kind, "")
	if global_handler != "":
		return bool(call(global_handler, ctx))
	var targets := b._effect_targets(src, scope, extra)
	if targets.is_empty():
		return false
	# 第二段：逐目标分支。前置判定（verdict）在进入循环前做一次，不通过 → 整条 false。
	var target_handler: String = KIND_TARGET_HANDLERS.get(kind, "")
	var precheck: String = KIND_TARGET_PRECHECKS.get(kind, "")
	if precheck != "" and not bool(call(precheck, ctx)):
		return false
	for t in targets:
		if t == null or t.hp <= 0:
			continue
		if target_handler != "":
			ctx["t"] = t
			var rc: int = int(call(target_handler, ctx))
			# verdict 可能改判到另一个已立案目标：以 handler 写回的 ctx["t"] 为准。
			t = ctx["t"]
			if rc == KIND_TARGET_CONTINUE:
				continue
		# 被特效打死的单位要清场，否则棋盘上会留一个 hp<=0 的幽灵格
		if t.hp <= 0 and not t.is_hq:
			b._dispatch_effects(t, EffectEngine.TRIGGER_ON_DESTROYED, {}, true)
			b._remove_unit(t)
			b._log("%s退场" % t.display_name)
	return true


## verdict 的「有没有真打中」前置判定（原样保留）：一个已立案的敌方单位都没有就直接 false
## （→ 触发消耗式 payoff 的退款）。只拦「没有可定罪对象」这一种，不改变其它语义。
func _precheck_verdict(ctx: Dictionary) -> bool:
	var src: Unit = ctx["src"]
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var has_marked := false
	for cand in b.units_on_board(b._opposite(src.owner)):
		if cand == null or cand.hp <= 0 or cand.is_hq or cand.marked <= 0:
			continue
		has_marked = true
		break
	if not has_marked:
		b._log("%s的「%s」无法定罪（场上没有已立案的敌方单位）" % [
			who_name, str(e.get("name", ""))])
		return false
	return true



# ─────────────────────────── kind handler：全局分支（目标解析前调用一次，返回 bool） ───────────────────────────


func _apply_kind_reduce_damage(ctx: Dictionary) -> bool:
	var src: Unit = ctx["src"]
	var e: Dictionary = ctx["e"]
	var extra: Dictionary = ctx["extra"]
	var who_name: String = ctx["who_name"]
	var value: int = ctx["value"]
	var scope: String = ctx["scope"]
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
		for h in b._effect_targets(src, scope, extra):
			if h != null and h.hp > 0 and not h.is_hq:
				any_near = true
				break
		b._log("%s的「%s」生效（常驻光环：%s受伤 -%d）" % [
			who_name, str(e.get("name", "")),
			"相邻友军" if scope == "adjacent_friendly" else "全体友军", maxi(1, value)])
		return true
	if bool(e.get("order", false)) or scope in ["friendly_unit", "ally_unit", "self"]:
		var hold: int = maxi(1, int(e.get("duration", 1)))
		var holders := b._effect_targets(src, scope, extra)
		# 光环型（adjacent_friendly / all_friendly）不在上面那条 if 里 —— 它们是
		# 常驻减伤，由 effect_engine.damage_reduction 查询，不需要一次性 buff。
		# 但**战报必须留一行**，否则玩家看到的是一张「打了等于没打」的卡
		# （全量单位审计 tank 的「装甲掩护」就是这么被抓到的）。
		if holders.is_empty():
			b._log("%s的「%s」生效（常驻光环，无相邻友军时也持续）" % [
				who_name, str(e.get("name", ""))])
			return true
		for t in holders:
			if t == null or t.hp <= 0 or t.is_hq:
				continue
			t.add_buff(Buff.make("guard_up", hold, maxi(1, value)))
			b._log("%s的「%s」让%s本回合受伤 -%d" % [
				who_name, str(e.get("name", "")), t.display_name, maxi(1, value)])
		return not holders.is_empty()
	return false


func _apply_kind_deny_draw(ctx: Dictionary) -> bool:
	var src: Unit = ctx["src"]
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var value: int = ctx["value"]
	var scope: String = ctx["scope"]
	var foe: String = ctx["foe"]
	# scope == "self" 是「自断外通」（稻妻锁国令：我方下个回合少抽 1 张），
	# 缺省 scope 是「断对手抽」（反情报类）。两者语义相反，不能混。
	var blocked_side := src.owner if scope == "self" else foe
	b.draw_blocked[blocked_side] = int(b.draw_blocked.get(blocked_side, 0)) + value
	b._log("%s的「%s」生效：%s下回合不抽牌" % [who_name, str(e.get("name", "")),
		"我方" if blocked_side == "player" else "敌方"])
	return true


func _apply_kind_draw(ctx: Dictionary) -> bool:
	var src: Unit = ctx["src"]
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var value: int = ctx["value"]
	var who: String = ctx["who"]
	b._draw_into(src.owner, value)
	b._log("%s的「%s」生效：%s抽 %d 张牌" % [who_name, str(e.get("name", "")), who, value])
	return true


func _apply_kind_add_card(ctx: Dictionary) -> bool:
	var src: Unit = ctx["src"]
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var who: String = ctx["who"]
	var cid := str(e.get("card_id", ""))
	var proto := b._card_by_id(cid)
	if proto == null:
		return false
	b._hand_of(src.owner).append(proto)
	b._log("%s的「%s」生效：%s获得 1 张卡" % [who_name, str(e.get("name", "")), who])
	return true


func _apply_kind_no_counter(ctx: Dictionary) -> bool:
	var src: Unit = ctx["src"]
	var e: Dictionary = ctx["e"]
	var extra: Dictionary = ctx["extra"]
	var who_name: String = ctx["who_name"]
	var scope: String = ctx["scope"]
	# 本回合内该单位发起的下一次攻击不会被反击（KARDS 震慑的一次性版本）。
	# 原来和 reduce_damage 挤在同一分支、恒 return false —— 挂了这个 kind
	# 的特效就静默失效（卡打得出去但什么也没发生）。
	# 注意这是**全局分支**（不在目标循环里），所以要自己取目标集合。
	var nc_holders := b._effect_targets(src, scope, extra)
	if nc_holders.is_empty() and scope == "self":
		nc_holders = [src]
	for h in nc_holders:
		if h == null or h.hp <= 0:
			continue
		(h as Unit).add_buff(Buff.make("no_counter", maxi(1, int(e.get("duration", 1))), 1))
		b._log("%s的「%s」让%s的下次攻击不会被反击" % [
			who_name, str(e.get("name", "")), (h as Unit).display_name])
	return not nc_holders.is_empty()


func _apply_kind_forbid_move(ctx: Dictionary) -> bool:
	var src: Unit = ctx["src"]
	var e: Dictionary = ctx["e"]
	var extra: Dictionary = ctx["extra"]
	var who_name: String = ctx["who_name"]
	var scope: String = ctx["scope"]
	# 不能移动（实验性场力发生装置的「重力锁定」）。Unit.can_move() 会查这个 buff。
	var fm_holders := b._effect_targets(src, scope, extra)
	for h in fm_holders:
		if h == null or h.hp <= 0:
			continue
		(h as Unit).add_buff(Buff.make("forbid_move", maxi(1, int(e.get("duration", 1))), 1))
		b._log("%s的「%s」让%s无法移动（%d 回合）" % [
			who_name, str(e.get("name", "")), (h as Unit).display_name,
			maxi(1, int(e.get("duration", 1)))])
	return not fm_holders.is_empty()


func _apply_kind_ramp(ctx: Dictionary) -> bool:
	var src: Unit = ctx["src"]
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var value: int = ctx["value"]
	b._gain(src.owner, value)
	# 【bug 修复】nations.json 里璃月的 charge_rules 有 {"event":"ramp","value":1}，
	# 但这条分支以前从不打点 → 璃月永远只能靠 turn_start 涨国情值，6 点档
	# 「千岩不移」在一局 10 回合内根本到不了。这里补上打点。
	b.charge_event(src.owner, "ramp")
	b._log("%s的「%s」生效：获得 %d 点指挥点" % [who_name, str(e.get("name", "")), value])
	return true


func _apply_kind_mill(ctx: Dictionary) -> bool:
	var src: Unit = ctx["src"]
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var value: int = ctx["value"]
	var foe_owner := b._opposite(src.owner)
	for i in range(maxi(1, value)):
		var dk: Array = b._deck_of(foe_owner)
		if dk.is_empty():
			break
		var thrown: Card = dk.pop_back()
		b._discard_of(foe_owner).append(thrown)
	b._log("%s的「%s」生效：对手弃 %d 张牌库顶的牌" % [who_name, str(e.get("name", "")), value])
	return true


func _apply_kind_summon(ctx: Dictionary) -> bool:
	var src: Unit = ctx["src"]
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var spec: Dictionary = e.get("unit", {})
	var summoned := b._summon_token(src, spec)
	if summoned == null:
		return false
	b._log("%s的「%s」召唤了%s" % [who_name, str(e.get("name", "")), summoned.display_name])
	return true


func _apply_kind_insight(ctx: Dictionary) -> bool:
	var src: Unit = ctx["src"]
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	# 【第三十轮】value 生效（原来固定 +1）：data 里的 value 就是本回合指令卡减免的指挥点数。
	b.insight[src.owner] = int(b.insight.get(src.owner, 0)) + maxi(1, int(ctx["value"]))
	b.akasha_rare[src.owner] = true
	b._log("%s的「%s」生效：本回合指令 -%d 费，下次虚空调取必出稀有" % [who_name, str(e.get("name", "")), maxi(1, int(ctx["value"]))])
	return true


func _apply_kind_akasha(ctx: Dictionary) -> bool:
	var src: Unit = ctx["src"]
	var e: Dictionary = ctx["e"]
	return b._akasha_pull(src.owner, str(e.get("name", "")))


func _apply_kind_tutor_high(ctx: Dictionary) -> bool:
	var src: Unit = ctx["src"]
	var e: Dictionary = ctx["e"]
	return b._tutor_high_cost(src.owner, str(e.get("name", "")))


func _apply_kind_resurrect(ctx: Dictionary) -> bool:
	var src: Unit = ctx["src"]
	var e: Dictionary = ctx["e"]
	return b._resurrect_one(src.owner, str(e.get("name", "")))


func _apply_kind_swap_hand(ctx: Dictionary) -> bool:
	var src: Unit = ctx["src"]
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	# 蒙德的「手牌置换」：弃 1 抽 1。手牌空就什么都不做，不报错。
	if b._hand_of(src.owner).is_empty():
		return false
	b._discard_cheapest(src.owner)
	b._draw_into(src.owner, 1)
	b._log("%s的「%s」生效：置换 1 张手牌" % [who_name, str(e.get("name", ""))])
	b.charge_event(src.owner, "swap_hand")
	return true


func _apply_kind_tutor_type(ctx: Dictionary) -> bool:
	var src: Unit = ctx["src"]
	var e: Dictionary = ctx["e"]
	return b._tutor_type(src.owner, str(e.get("card_type", "unit")), str(e.get("name", "")))


func _apply_kind_equip(ctx: Dictionary) -> bool:
	var src: Unit = ctx["src"]
	var e: Dictionary = ctx["e"]
	# 至冬「制式装备」：不是给单个单位，是给全军同兵科加一个槽（走全局分支，
	# 因为 scope=self 时 src 是总部，而总部在目标循环里会被跳过）。
	return b.add_equip(src.owner, {
		"id": str(e.get("id", "")),
		"name": str(e.get("name", "")),
		"unit_class": str(e.get("unit_class", "infantry")),
		"attack": int(e.get("equip_attack", 1)),
		"defense": int(e.get("equip_defense", 0)),
	})


func _apply_kind_intel_pick(ctx: Dictionary) -> bool:
	var src: Unit = ctx["src"]
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var foe: String = ctx["foe"]
	# 至冬「先遣情报」：看对手手牌 2 张，弃其中 1 张。
	# 玩家没有"选哪张"的交互，所以固定弃最贵的 —— 情报的意义是拆关键牌。
	var foe_hand: Array = b._hand_of(foe)
	if foe_hand.is_empty():
		b._log("%s的「%s」：对手没有手牌" % [who_name, str(e.get("name", ""))])
		return false
	var shown: Array = []
	for i in range(mini(2, foe_hand.size())):
		shown.append((foe_hand[i] as Card).display_name)
	var pick: Card = foe_hand[0]
	for c2 in foe_hand:
		if int(c2.cost) > int(pick.cost):
			pick = c2
	foe_hand.erase(pick)
	b._discard_of(foe).append(pick)
	b._note_discard(foe)
	b._log("%s的「%s」：看到对手手牌 %s，弃掉「%s」" % [
		who_name, str(e.get("name", "")), "、".join(shown), pick.display_name])
	b.charge_event(src.owner, "intel")
	return true


# ─────────────────────────── kind handler：逐目标分支（每个存活目标调用一次，返回 KIND_TARGET_*） ───────────────────────────


func _apply_kind_stat_mod(ctx: Dictionary) -> int:
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var value: int = ctx["value"]
	var t: Unit = ctx["t"]
	# 【临时攻击力】写 duration 的就是「鼓舞」：不写死 t.attack，而是挂一个
	# rally buff（每层 +1 攻、到期自动消失）。这不是装饰 ——
	# 永久 +攻在 stat_of 里每回合都吃一次，等于滚雪球，七国里所有
	# 「T3/T6 全体 +1 攻」的 payoff 都是这么把胜率顶到 70%+ 的。
	# 不写 duration 的（老卡、武器、动员）行为完全不变。
	var dur := int(e.get("duration", 0))
	if str(e.get("stat", "")) == "attack" and dur > 0:
		b._add_rally(t, value, dur)
	elif str(e.get("stat", "")) == "attack":
		t.attack += value
	var vd := int(e.get("value_defense", 0))
	if vd > 0:
		t.max_hp += vd
		t.hp += vd
	b._log("%s的「%s」强化了%s" % [who_name, str(e.get("name", "")), t.display_name])
	return KIND_TARGET_DONE


func _apply_kind_damage(ctx: Dictionary) -> int:
	var src: Unit = ctx["src"]
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var value: int = ctx["value"]
	var t: Unit = ctx["t"]
	# 【第三十轮】value_from == "attack"：实际数值取此刻 src 的攻击力（含增益），
	# 用于「对敌方总部 / 全体敌人造成等同于其攻击力的伤害」（雷羽武士·雷罚、炽魂战士·焚灭）。
	# data 里的 value 仍保留一个近似整数（AI 评分用），真正结算以这里为准。
	if str(e.get("value_from", "")) == "attack":
		value = maxi(0, b.stat_of(src, "attack"))
	# 【2026-12-08 修】原来这里直接 `t.take_damage(value)`，三个后果：
	#   1. 特效伤害完全绕过减伤 —— 重甲 / 铁壁 / 场地减伤 / 「受到伤害减 N」
	#      这些被动只挂在 attack_unit 上，被指令卡或技能打中一点不减；
	#   2. element 字段被无视 —— 数据里 sk_g002 凯亚「3 点冰元素伤害」
	#      打出去既不挂冰、也不触发融化/冻结/超导，玩家看到的就是「说是冰伤却没反应」；
	#   3. 不派发 on_damaged —— 胡桃「受到伤害后 +2 攻」被技能打中永不触发。
	# 统一走 _effect_damage 一处结算，三条一起修好。
	b._effect_damage(t, value, str(e.get("element", "")), src, str(e.get("name", "")),
		who_name, float(e.get("aura_amount", 1.0)), bool(e.get("pierce", false)))
	return KIND_TARGET_DONE


func _apply_kind_heal(ctx: Dictionary) -> int:
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var value: int = ctx["value"]
	var t: Unit = ctx["t"]
	t.heal(value)
	b._log("%s的「%s」为%s恢复 %d 点生命" % [who_name, str(e.get("name", "")), t.display_name, value])
	return KIND_TARGET_DONE


func _apply_kind_shield(ctx: Dictionary) -> int:
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var value: int = ctx["value"]
	var t: Unit = ctx["t"]
	t.shield += value
	b._log("%s的「%s」为%s添加 %d 点护盾" % [who_name, str(e.get("name", "")), t.display_name, value])
	return KIND_TARGET_DONE


func _apply_kind_suppress(ctx: Dictionary) -> int:
	var src: Unit = ctx["src"]
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var t: Unit = ctx["t"]
	# 压制 = 下回合不能行动（挂 action 时机的 disable，回合开始的 _settle_status 会 block_actions）
	t.add_buff(Buff.make("suppressed", 1, 1))
	# 【bug 修复】枫丹的 charge_rules 里写了 {"event":"suppress_enemy"}，
	# 但压制从来不打点 → 枫丹五条涨点规则里有一条是死的。只在压到敌人时记。
	if t.owner != src.owner:
		b.charge_event(src.owner, "suppress_enemy")
	b._log("%s的「%s」压制了%s" % [who_name, str(e.get("name", "")), t.display_name])
	return KIND_TARGET_DONE


func _apply_kind_bounce(ctx: Dictionary) -> int:
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var t: Unit = ctx["t"]
	# 【逼退规则（用户定稿）】
	#   · 目标是前线单位 → 退回它自己的支援阵线；支援阵线已满 → 退回所有者手牌
	#   · 目标是支援阵线单位 → 直接退回所有者手牌
	# 【bug 修复 · 第三道保险】总部不是「单位」，不能被逼退。
	# 这里必须自己再拦一次：bounce 还能从 on_deploy / 指令卡 / 自动选靶进来，
	# 不经过 use_hq_active / use_unit_active 的目标校验。总部一旦被 _remove_unit，
	# _hq_dead() 拿到 null → is_over() 永远 false（死局），所以宁可在最底层硬拦。
	if t.is_hq:
		b._log("%s的「%s」对总部无效" % [who_name, str(e.get("name", ""))])
		return KIND_TARGET_CONTINUE
	var bpos: Array = b.board.position_of(t)
	if bpos.is_empty():
		return KIND_TARGET_CONTINUE
	var back_line := b._line_of(t.owner)
	var on_front := str(bpos[0]) == "front"
	var slit := b.board.first_empty_unit_slot(back_line)
	if on_front and slit != -1:
		b.board.move(str(bpos[0]), int(bpos[1]), back_line, slit)
		t.has_moved = false
		t.block_actions()
		b._log("%s的「%s」把%s逼退回支援阵线" % [who_name, str(e.get("name", "")), t.display_name])
	else:
		# 支援阵线已满（或本来就在支援阵线）→ 回手牌
		var back_card := b._card_by_id(str(t.id))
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
		b._remove_unit(t)
		if b._hand_of(t.owner).size() < b.MAX_HAND:
			b._hand_of(t.owner).append(back_card)
			b._log("%s的「%s」把%s退回手牌" % [who_name, str(e.get("name", "")), t.display_name])
		else:
			b._log("%s的「%s」把%s逼退了（手牌已满，直接离场）" % [who_name, str(e.get("name", "")), t.display_name])
	return KIND_TARGET_DONE


func _apply_kind_execute(ctx: Dictionary) -> int:
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var value: int = ctx["value"]
	var t: Unit = ctx["t"]
	# 处决：只看当前攻击力（不含 buff），够小就直接消灭
	if t.is_hq:
		return KIND_TARGET_CONTINUE
	if t.attack > value:
		b._log("%s的「%s」无法处决%s（攻击力 %d 太高）" % [
			who_name, str(e.get("name", "")), t.display_name, t.attack])
		return KIND_TARGET_CONTINUE
	t.hp = 0
	b._log("%s的「%s」消灭了%s" % [who_name, str(e.get("name", "")), t.display_name])
	return KIND_TARGET_DONE


func _apply_kind_splash(ctx: Dictionary) -> int:
	var src: Unit = ctx["src"]
	var e: Dictionary = ctx["e"]
	var extra: Dictionary = ctx["extra"]
	var who_name: String = ctx["who_name"]
	var value: int = ctx["value"]
	# 穿透伤害：七圣的「对所有后台角色造成 N 点穿透伤害」。
	# 打到目标所在线的其它单位（不含目标自己、不含总部、不吃护盾）。
	var svalue := int(e.get("value", 1))
	var sname := str(e.get("name", ""))
	var starget: Unit = extra.get("target")
	if starget != null and starget is Unit:
		b._damage_standby(starget, svalue, sname)
	else:
		for t2 in b._effect_targets(src, "all_enemy", {}):
			if t2 != null and t2.hp > 0 and not t2.is_hq:
				b._damage_standby(t2, svalue, sname)
	b._log("%s的「%s」对同阵线的其它单位造成 %d 点穿透伤害" % [who_name, sname, svalue])
	return KIND_TARGET_DONE


func _apply_kind_bulwark(ctx: Dictionary) -> int:
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var value: int = ctx["value"]
	var t: Unit = ctx["t"]
	if t.is_hq:
		return KIND_TARGET_CONTINUE
	var before_bw: int = t.bulwark
	t.bulwark = mini(2, t.bulwark + maxi(1, value))
	b._log("%s的「%s」给%s重嶂（%d 层）" % [who_name, str(e.get("name", "")), t.display_name, t.bulwark])
	if t.bulwark == before_bw:
		b._log("%s的重嶂已满" % t.display_name)
	return KIND_TARGET_DONE


func _apply_kind_seal(ctx: Dictionary) -> int:
	var src: Unit = ctx["src"]
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var value: int = ctx["value"]
	var t: Unit = ctx["t"]
	if t.is_hq:
		return KIND_TARGET_CONTINUE
	t.add_buff(Buff.make("sealed", maxi(1, value), 1))
	b._log("%s的「%s」封印了%s（%d 回合）" % [who_name, str(e.get("name", "")), t.display_name, maxi(1, value)])
	b.charge_event(src.owner, "seal_enemy")
	return KIND_TARGET_DONE


func _apply_kind_advocate(ctx: Dictionary) -> int:
	var src: Unit = ctx["src"]
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var value: int = ctx["value"]
	var t: Unit = ctx["t"]
	t.advocate += maxi(1, value)
	b._log("%s的「%s」为%s添加辩护（抵挡 %d 次伤害）" % [who_name, str(e.get("name", "")), t.display_name, t.advocate])
	b.charge_event(src.owner, "advocate")
	return KIND_TARGET_DONE


func _apply_kind_mark(ctx: Dictionary) -> int:
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var value: int = ctx["value"]
	var t: Unit = ctx["t"]
	t.marked = maxi(1, value)
	b._log("%s的「%s」对%s立案" % [who_name, str(e.get("name", "")), t.display_name])
	return KIND_TARGET_DONE


func _apply_kind_verdict(ctx: Dictionary) -> int:
	var src: Unit = ctx["src"]
	var e: Dictionary = ctx["e"]
	var extra: Dictionary = ctx["extra"]
	var who_name: String = ctx["who_name"]
	var value: int = ctx["value"]
	var t: Unit = ctx["t"]
	if t.is_hq:
		return KIND_TARGET_CONTINUE
	# 【为什么要在结算里自己找目标】枫丹的「有罪判决」是**国情值 payoff**：
	# 达到阈值就自动结算，没有玩家点目标，extra 是空的 —— 而 _fill_target
	# 走的是 _auto_target（「血最少的敌方单位」），它**不保证**挑到已立案的那个人。
	# 不在这一层兜底，新 payoff 就会对着一个未立案单位放空炮、只写一行
	# 「无法定罪（未立案）」，这条流派专属特效等于不存在（独立复核 P1-2）。
	# 语义不放松：**只能打已立案的敌人**，找不到就跳过，绝不退化成「随便打一个」。
	# 例外：玩家在 UI 里亲手点了一个未立案目标时不改判 —— 那是他自己选的，
	# 把伤害偷偷挪到另一个单位身上比打空更难理解。
	if t.marked <= 0 and not _player_chose_scope(extra, "enemy_unit"):
		for cand in b.units_on_board(b._opposite(src.owner)):
			if cand == null or cand.hp <= 0 or cand.is_hq or cand.marked <= 0:
				continue
			t = cand
			ctx["t"] = t
			break
	if t.marked <= 0:
		b._log("%s的「%s」无法定罪%s（未立案）" % [who_name, str(e.get("name", "")), t.display_name])
		return KIND_TARGET_CONTINUE
	t.hp = maxi(0, t.hp - maxi(1, value))
	b._log("%s的「%s」定罪%s，造成 %d 点伤害（无视护盾）" % [who_name, str(e.get("name", "")), t.display_name, maxi(1, value)])
	return KIND_TARGET_DONE


func _apply_kind_sacrifice(ctx: Dictionary) -> int:
	var src: Unit = ctx["src"]
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var value: int = ctx["value"]
	var t: Unit = ctx["t"]
	if t.is_hq or t.owner != src.owner:
		return KIND_TARGET_CONTINUE
	# 献祭自己人：直接消灭，抽牌与国情值在下面统一给
	t.hp = 0
	b._log("%s的「%s」献祭了%s" % [who_name, str(e.get("name", "")), t.display_name])
	b.charge_event(src.owner, "sacrifice", maxi(1, value))
	b._draw_into(src.owner, 2)
	return KIND_TARGET_DONE


func _apply_kind_reset_action(ctx: Dictionary) -> int:
	var src: Unit = ctx["src"]
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var t: Unit = ctx["t"]
	# 【第三十轮】skip_self：on_attack 派发的「其他友军重新蓄势」要跳过攻击者自己 ——
	# 否则把自己也 reset 会把 has_attacked 清零 → 同一回合无限再动。
	if bool(e.get("skip_self", false)) and t == src:
		return KIND_TARGET_CONTINUE
	t.reset_actions()
	b._log("%s的「%s」让%s重新蓄势" % [who_name, str(e.get("name", "")), t.display_name])
	return KIND_TARGET_DONE


func _apply_kind_smoke(ctx: Dictionary) -> int:
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var t: Unit = ctx["t"]
	if t.is_hq:
		return KIND_TARGET_CONTINUE
	t.set_smoke(true)
	b._log("%s的「%s」让%s进入烟幕" % [who_name, str(e.get("name", "")), t.display_name])
	return KIND_TARGET_DONE


func _apply_kind_recall(ctx: Dictionary) -> int:
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var t: Unit = ctx["t"]
	# 蒙德的「回手」：把友军收回手牌。再部署时 on_deploy 会重放一次 —— 这是 A 套的核心。
	if t.is_hq:
		return KIND_TARGET_CONTINUE
	if b._hand_of(t.owner).size() >= b.MAX_HAND:
		b._log("%s的「%s」失败：手牌已满" % [who_name, str(e.get("name", ""))])
		return KIND_TARGET_CONTINUE
	# 与 recall_unit（玩家动作）共用同一套结算，防止两处行为漂移。
	if b._recall_to_hand(t):
		b._log("%s的「%s」把%s收回手牌" % [who_name, str(e.get("name", "")), t.display_name])
	return KIND_TARGET_DONE


func _apply_kind_nightsoul(ctx: Dictionary) -> int:
	var src: Unit = ctx["src"]
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var value: int = ctx["value"]
	var t: Unit = ctx["t"]
	# 纳塔「夜魂承接/传递」：给单位挂 1 点夜魂（+1 攻，阵亡还 1 魂火）。
	# 上限 2 点，防止把魂火全堆成一个免疫级大哥。
	if t.is_hq or t.nightsoul >= 2:
		return KIND_TARGET_CONTINUE
	t.nightsoul += maxi(1, value)
	b._log("%s的「%s」把夜魂传给%s（夜魂 %d）" % [
		who_name, str(e.get("name", "")), t.display_name, t.nightsoul])
	b.charge_event(src.owner, "nightsoul")
	return KIND_TARGET_DONE


func _apply_kind_taunt(ctx: Dictionary) -> int:
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var value: int = ctx["value"]
	var t: Unit = ctx["t"]
	# 守域（丘丘岩盔王 / 盾兵）：挂 N 回合的强制仇恨。
	# 数值就是回合数；AI 从此优先打它。
	t.taunt = maxi(1, value)
	# 【fmt bug】占位符只有 3 个（%s「%s」…%d），参数却给了 4 个，
	# 于是 %d 吃到 t.display_name（字符串）→
	# "String formatting error: a number is required."，整行日志打不出来。
	# 修法：把单位名并进第二个 %s，数值留给 %d。
	b._log("%s的「%s」立起守域（%d 回合）" % [
		who_name, "%s·%s" % [str(e.get("name", "")), t.display_name], t.taunt])
	return KIND_TARGET_DONE


func _apply_kind_drain(ctx: Dictionary) -> int:
	var src: Unit = ctx["src"]
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var value: int = ctx["value"]
	var t: Unit = ctx["t"]
	# 汲取（愚人众债务处理人 / 深渊使徒）：打出伤害并按实际伤害回血。
	var dn: int = b._effect_damage(t, value, str(e.get("element", "")), src,
		str(e.get("name", "")), who_name)
	if dn > 0 and not src.is_hq:
		src.heal(dn)
		b._log("%s汲取了 %d 点生命" % [who_name, dn])
	return KIND_TARGET_DONE


func _apply_kind_element_shift(ctx: Dictionary) -> int:
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var t: Unit = ctx["t"]
	# 染色（温迪 / 万叶 / 砂糖）：把友军的攻击元素改成指定元素。
	var want := str(e.get("element", ""))
	if want == "" or Element.display_name(want) == "":
		return KIND_TARGET_CONTINUE
	var old_el: String = t.element
	t.element = want
	b._log("%s的「%s」把%s的攻击染成%s（原 %s）" % [
		who_name, str(e.get("name", "")), t.display_name,
		Element.display_name(want), Element.display_name(old_el)])
	return KIND_TARGET_DONE


func _apply_kind_aura_drain(ctx: Dictionary) -> int:
	var src: Unit = ctx["src"]
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var value: int = ctx["value"]
	var t: Unit = ctx["t"]
	# 元素汲取（无相之水 / 水形幻人）：抽走对方全部附着，每槽换 2 点护盾。
	var drained: int = (t.auras as Array).size()
	if drained <= 0:
		b._log("%s的「%s」没有抽到%s身上的元素" % [who_name, str(e.get("name", "")), t.display_name])
		return KIND_TARGET_CONTINUE
	t.auras.clear()
	var gain_sh := drained * maxi(1, value)
	src.shield += gain_sh
	b._log("%s的「%s」抽走%s的 %d 槽附着，自身获得 %d 护盾" % [
		who_name, str(e.get("name", "")), t.display_name, drained, gain_sh])
	return KIND_TARGET_DONE


func _apply_kind_chain(ctx: Dictionary) -> int:
	var src: Unit = ctx["src"]
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var value: int = ctx["value"]
	var t: Unit = ctx["t"]
	# 连锁（无相之雷 / 雷电将军）：打中后，同元素附着的其它敌人各受 N-1 点。
	b._effect_damage(t, value, str(e.get("element", "")), src,
		str(e.get("name", "")), who_name)
	var t_el := ""
	for a in (t.auras as Array):
		if typeof(a) == TYPE_DICTIONARY:
			t_el = str(a.get("element", ""))
			break
	if t_el != "":
		var splash_v := maxi(1, value - 1)
		var hit_any := false
		for other in b.units_on_board(b._opposite(src.owner)):
			if other == null or other == t or other.hp <= 0 or other.is_hq:
				continue
			var has_same := false
			for a2 in (other.auras as Array):
				if typeof(a2) == TYPE_DICTIONARY and str(a2.get("element", "")) == t_el:
					has_same = true
					break
			if has_same:
				b._effect_damage(other, splash_v, "", src, str(e.get("name", "")), who_name)
				hit_any = true
		if hit_any:
			b._log("%s的「%s」引发%s连锁" % [who_name, str(e.get("name", "")),
				Element.display_name(t_el)])
	return KIND_TARGET_DONE


func _apply_kind_mirror(ctx: Dictionary) -> int:
	var src: Unit = ctx["src"]
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	# 镜像（藏镜仕女）：复制对手上一张打出的指令卡进我方手牌，费用归 0。
	if b._last_order_card.is_empty():
		b._log("%s的「%s」没有可复制的东西" % [who_name, str(e.get("name", ""))])
		return KIND_TARGET_CONTINUE
	if b._hand_of(src.owner).size() >= b.MAX_HAND:
		b._log("%s的「%s」失败：手牌已满" % [who_name, str(e.get("name", ""))])
		return KIND_TARGET_CONTINUE
	var copy: Card = Card.from_dict((b._last_order_card as Dictionary).duplicate())
	copy.cost = 0
	b._hand_of(src.owner).append(copy)
	b._log("%s的「%s」复制了「%s」（费用 0）" % [
		who_name, str(e.get("name", "")), copy.display_name])
	return KIND_TARGET_DONE


func _apply_kind_steal_buff(ctx: Dictionary) -> int:
	var src: Unit = ctx["src"]
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var t: Unit = ctx["t"]
	# 夺取（藏镜仕女 / 盗宝团）：把对方 1 个增益搬到自己身上。
	if t.buffs.is_empty():
		b._log("%s的「%s」没偷到%s的增益" % [who_name, str(e.get("name", "")), t.display_name])
		return KIND_TARGET_CONTINUE
	var stolen: Buff = t.buffs.pop_back()
	src.add_buff(stolen)
	b._log("%s的「%s」偷走了%s的「%s」" % [
		who_name, str(e.get("name", "")), t.display_name, str(stolen.kind)])
	return KIND_TARGET_DONE


func _apply_kind_purge(ctx: Dictionary) -> int:
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var t: Unit = ctx["t"]
	# 净化（温迪 / 琴 / 白术）：清掉对方的增益与附着。
	var purged_b: int = t.buffs.size()
	var purged_a: int = (t.auras as Array).size()
	t.buffs.clear()
	t.auras.clear()
	t.smoke = false
	b._log("%s的「%s」净化了%s（%d 个增益、%d 槽附着）" % [
		who_name, str(e.get("name", "")), t.display_name, purged_b, purged_a])
	return KIND_TARGET_DONE


func _apply_kind_siphon(ctx: Dictionary) -> int:
	var src: Unit = ctx["src"]
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var value: int = ctx["value"]
	var t: Unit = ctx["t"]
	# 抽能（无相之雷 / 雷萤术士）：敌方 -N 指挥点，我方 +N。
	var loss := mini(maxi(0, b._energy_of(t.owner)), maxi(1, value))
	if loss <= 0:
		return KIND_TARGET_CONTINUE
	b._spend(t.owner, loss)
	b._gain(src.owner, loss)
	b._log("%s的「%s」抽走%s %d 点指挥点" % [
		who_name, str(e.get("name", "")), t.display_name, loss])
	return KIND_TARGET_DONE


func _apply_kind_reflect(ctx: Dictionary) -> int:
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var value: int = ctx["value"]
	var t: Unit = ctx["t"]
	# 镜反（藏镜仕女 / 北斗）：本回合下一次受到的伤害原样奉还。
	t.reflect = maxi(1, value)
	t.reflect_used = false
	# 【fmt bug】占位符 2 个（%s「%s」），参数给了 3 个 → 多一个未使用参数，
	# 引擎报 "not all arguments converted during string formatting"。
	b._log("%s的「%s」架起镜反" % [
		who_name, "%s·%s" % [str(e.get("name", "")), t.display_name]])
	return KIND_TARGET_DONE


func _apply_kind_push_back(ctx: Dictionary) -> int:
	var src: Unit = ctx["src"]
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var value: int = ctx["value"]
	var t: Unit = ctx["t"]
	# 爆裂击退（可莉 / 烟绯 / 超载）：伤害 + 若在前线则逼回支援线。
	b._effect_damage(t, value, str(e.get("element", "")), src, str(e.get("name", "")), who_name)
	var pb : Array = b.board.position_of(t)
	if not pb.is_empty() and str(pb[0]) == "front" and t.hp > 0 and not t.is_hq:
		var back := b.board.first_empty_unit_slot(b._line_of(t.owner))
		if back != -1:
			b.board.move(str(pb[0]), int(pb[1]), b._line_of(t.owner), back)
			t.block_actions()
			b._log("%s的「%s」把%s炸回支援阵线" % [who_name, str(e.get("name", "")), t.display_name])
	return KIND_TARGET_DONE


func _apply_kind_blood_pact(ctx: Dictionary) -> int:
	var src: Unit = ctx["src"]
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var value: int = ctx["value"]
	var t: Unit = ctx["t"]
	# 血契（胡桃 / 魈）：自身失血换友军攻击力。self 失去 N 点，目标 +2N。
	if src.is_hq or src.hp <= maxi(1, value):
		return KIND_TARGET_CONTINUE
	src.hp -= maxi(1, value)
	t.attack += maxi(1, value) * 2
	b._log("%s的「%s」以 %d 点生命为代价，令%s攻击力 +%d" % [
		who_name, str(e.get("name", "")), maxi(1, value), t.display_name, maxi(1, value) * 2])
	return KIND_TARGET_DONE


func _apply_kind_attach(ctx: Dictionary) -> int:
	var src: Unit = ctx["src"]
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var value: int = ctx["value"]
	var t: Unit = ctx["t"]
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
		b._log("%s的「%s」没有可附着的元素" % [who_name, str(e.get("name", ""))])
		return KIND_TARGET_CONTINUE
	# 风/岩不附着（原神规则：风岩是「扩散/结晶」的介质，自己不残留）。
	# 这条过滤本来在 Unit.add_or_refresh_aura 里也有一份，但那里是静默
	# 返回，玩家只会看到「技能放了但什么都没发生」。这里提前判一次并写日志。
	if a_el == Element.WIND or a_el == Element.GEO:
		b._log("%s的「%s」：%s不能附着，改为直接结算反应" % [
			who_name, str(e.get("name", "")), Element.display_name(a_el)])
	b._apply_aura(t, a_el, maxf(1.0, float(e.get("aura_amount", value if value > 0 else 1))), src)
	b._log("%s的「%s」为%s附着%s" % [
		who_name, str(e.get("name", "")), t.display_name, Element.display_name(a_el)])
	return KIND_TARGET_DONE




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
		b._log("%s的「%s」对%s造成 %d 点穿透伤害" % [who_name, e_name, t.display_name, pierced])
		if element != "" and element != Element.NONE and t.hp > 0:
			b._apply_aura(t, element, maxf(1.0, aura_amount), src)
		if pierced > 0:
			b._note_damaged(t, pierced)
		if t.hp > 0 and b._damaged_depth < 8:
			b._damaged_depth += 1
			b._dispatch_effects(t, EffectEngine.TRIGGER_ON_DAMAGED, {"target": src})
			b._damaged_depth -= 1
		return pierced
	# 减伤三件套与 attack_unit:3026 保持完全一致，改一处必须同步另一处。
	var red := 0
	if not t.is_hq:
		red = b.effect_engine.damage_reduction(t) + b._keyword_damage_reduction(t) \
			+ b._field_damage_reduction(t.owner)
	var applied: int = maxi(0, value - red)
	# 【过盾】特效/技能伤害也走元素盾（盾挡的是「全部伤害」，不分来源）
	var shield_hit: int = b._absorb_by_shield(t, applied, element, "")
	var dealt: int = t.take_damage(shield_hit)
	if red > 0 and applied >= 0:
		b._log("%s的减伤抵消了 %d 点" % [t.display_name, mini(red, value)])
	b._log("%s的「%s」对%s造成 %d 点伤害" % [who_name, e_name, t.display_name, dealt])
	# 元素伤害要挂附着 —— 否则「冰元素伤害」永远不反应。
	if element != "" and element != Element.NONE and t.hp > 0:
		b._apply_aura(t, element, maxf(1.0, aura_amount), src)
	if dealt > 0:
		b._note_damaged(t, dealt)
	# 受击触发：被打中且还活着才派发（死了走 on_destroyed）。
	# 深度上限防「受击 → 打回去 → 再受击」的无限递归。
	if t.hp > 0 and b._damaged_depth < 8:
		b._damaged_depth += 1
		b._dispatch_effects(t, EffectEngine.TRIGGER_ON_DAMAGED, {"target": src})
		b._damaged_depth -= 1
	return dealt


# ───────────────────────────── 第三十九轮 · 6 种新机制 ─────────────────────────────
# 目标：不是「现有 kind 的排列组合」，而是 6 类 engine 里此前没有的语义。
#   grant_keyword  赋词：把一条关键词（闪击/护卫/狂怒/新增词条…）教给友军。
#   set_stat       定值：把攻击力「设为」某个数（不是加减，能被缴械/蓄力）。
#   discard_random 拆牌：直接动对手手牌（此前只有断抽/窥牌选最贵）。
#   credit_freeze  冻点：扣的是「下回合指挥点」这个资源，不是血也不是牌。
#   clone_unit     复制：在支援线召唤目标的复制体（当前攻/血/关键词/元素附着）。
#   amplify        倍增：攻击力乘以倍数（区别于 stat_mod 的加法）。

## 赋词：给目标友军永久获得一条关键词（离场即消失，因为关键词挂在 Unit 上）。
## 设计边界：只复制「词条字符串」，不复制任何依赖额外字段的机制（如 heavy_armor 档位）。
## 因此数据侧只能传单 id 词条；validate_data 会校验 keyword 必须在 keywords.json 里。
func _apply_kind_grant_keyword(ctx: Dictionary) -> int:
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var t: Unit = ctx["t"]
	var kw := str(e.get("keyword", ""))
	if kw == "" or t.has_keyword(kw):
		return KIND_TARGET_CONTINUE
	t.keywords.append(kw)
	if kw == "smokescreen":
		t.smoke = true
	b._log("%s的「%s」为%s赋予词条「%s」" % [who_name, str(e.get("name", "")), t.display_name, kw])
	return KIND_TARGET_DONE


## 定值：把目标的攻击力（stat=attack）或最大生命（stat=hp）设为固定值。
## 注意：只改 attack 字段，不走 stat_of 的加成（那些照常叠加）。设为 0 = 缴械，
## 但目标仍能用技能/指令，只是普通攻击打不出血 —— 这才是「缴械」该有的样子。
func _apply_kind_set_stat(ctx: Dictionary) -> int:
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var t: Unit = ctx["t"]
	var value: int = ctx["value"]
	if t.is_hq:
		return KIND_TARGET_CONTINUE
	var stat := str(e.get("stat", "attack"))
	if stat == "attack":
		t.attack = maxi(0, value)
		b._log("%s的「%s」将%s的攻击力定为 %d" % [who_name, str(e.get("name", "")), t.display_name, t.attack])
		return KIND_TARGET_DONE
	if stat == "hp":
		t.max_hp = maxi(1, value)
		t.hp = mini(t.hp, t.max_hp)
		b._log("%s的「%s」将%s的最大生命定为 %d" % [who_name, str(e.get("name", "")), t.display_name, t.max_hp])
		return KIND_TARGET_DONE
	return KIND_TARGET_CONTINUE


## 拆牌：令对手随机弃掉 value 张手牌（落进弃牌堆）。
## 与 intel_pick 的区别：那个固定弃最贵（情报）、这个随机且可多张（干扰）。
func _apply_kind_discard_random(ctx: Dictionary) -> bool:
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var foe: String = str(ctx["foe"])
	var value: int = maxi(1, int(ctx["value"]))
	var foe_hand: Array = b._hand_of(foe)
	var removed := 0
	for i in range(value):
		if foe_hand.is_empty():
			break
		var idx: int = b.rng.randi_range(0, foe_hand.size() - 1)
		var card = foe_hand[idx]
		foe_hand.remove_at(idx)
		b._discard_of(foe).append(card)
		removed += 1
	if removed == 0:
		b._log("%s的「%s」落空（对手没有手牌）" % [who_name, str(e.get("name", ""))])
		return false
	b._log("%s的「%s」令%s随机弃掉 %d 张手牌" % [
		who_name, str(e.get("name", "")),
		"我方" if foe == "player" else "敌方", removed])
	return true


## 冻点：令对手下个回合的指挥点少 value 点（一次性）。
## 由 battle._begin_turn / _enemy_turn 在算完 max_energy 之后扣除并清零。
func _apply_kind_credit_freeze(ctx: Dictionary) -> bool:
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var foe: String = str(ctx["foe"])
	var value: int = maxi(1, int(ctx["value"]))
	b.credit_freeze[foe] = int(b.credit_freeze.get(foe, 0)) + value
	b._log("%s的「%s」令%s下回合指挥点 -%d" % [
		who_name, str(e.get("name", "")),
		"我方" if foe == "player" else "敌方", value])
	return true


## 复制：在目标友军的支援线空位召唤一个复制体。
## 复制体现值：攻击/最大生命取目标当前值，继承关键词/元素/兵科/操作费与当前元素附着；
## 不复制 abilities（否则 on_deploy 会递归复制，且会放大成滚雪球）。
func _apply_kind_clone_unit(ctx: Dictionary) -> int:
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var t: Unit = ctx["t"]
	if t.is_hq:
		return KIND_TARGET_CONTINUE
	var line := b._line_of(t.owner)
	var slot := b.board.first_empty_unit_slot(line)
	if slot == -1:
		b._log("%s的「%s」失败：支援阵线没有空位" % [who_name, str(e.get("name", ""))])
		return KIND_TARGET_CONTINUE
	var dup := Unit.from_dict({
		"id": t.id,
		"name": t.display_name,
		"hp": t.max_hp,
		"attack": t.attack,
		"owner": t.owner,
		"element": t.element,
		"unit_class": t.unit_class,
		"keywords": t.keywords.duplicate(),
		"operation_cost": t.operation_cost,
	})
	if not b.board.place(dup, line, slot):
		return KIND_TARGET_CONTINUE
	dup.block_actions()
	for a in t.auras:
		if typeof(a) == TYPE_DICTIONARY and not bool(a.get("innate", false)):
			dup.auras.append((a as Dictionary).duplicate())
	b._log("%s的「%s」复制了%s（%d/%d）" % [
		who_name, str(e.get("name", "")), t.display_name, dup.attack, dup.max_hp])
	return KIND_TARGET_DONE


## 倍增：把目标友军的攻击力乘以 multiplier（缺省 2）。
## 与 stat_mod 的加法不同：这是乘法（可被后续 +攻再次放大），所以数值要克制。
func _apply_kind_amplify(ctx: Dictionary) -> int:
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var t: Unit = ctx["t"]
	if t.is_hq:
		return KIND_TARGET_CONTINUE
	var mult: int = maxi(2, int(e.get("multiplier", 2)))
	var before: int = t.attack
	t.attack = maxi(0, before * mult)
	b._log("%s的「%s」令%s的攻击力变为 %d 倍（%d → %d）" % [
		who_name, str(e.get("name", "")), t.display_name, mult, before, t.attack])
	return KIND_TARGET_DONE

# ───────────────────────────── 第四十一轮 · 6 种新机制 ─────────────────────────────
# pull        拉拽：把前线的敌方单位拉回其支援阵线（与 push_back 相反方向）。
# silence     沉默：清除目标单位的全部词条（词条越多越疼，专打词条怪）。
# copy_card   拓印：复制对手牌库顶的 1 张牌进自己手牌（偷看/复制，不动对手牌库）。
# steal_card  夺取：从对手手牌随机夺走 1 张（真的换主人，不是复制）。
# swap_attack 换攻：与目标交换攻击力（把「缴械」变成自己的增益）。
# swap_hp     换血：与目标交换当前生命值（残血翻身 / 满血换残）。

## 拉拽：把前线的目标单位拉回其拥有者的支援阵线（支援线要有空位），并封住它本回合的行动。
func _apply_kind_pull(ctx: Dictionary) -> int:
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var t: Unit = ctx["t"]
	if t == null or t.is_hq or t.hp <= 0:
		return KIND_TARGET_CONTINUE
	var pos: Array = b.board.position_of(t)
	if pos.is_empty() or str(pos[0]) != "front":
		return KIND_TARGET_CONTINUE
	var back: String = b._line_of(t.owner)
	var slot: int = b.board.first_empty_unit_slot(back)
	if slot == -1:
		b._log("%s的「%s」落空：%s的支援阵线没有空位" % [who_name, str(e.get("name", "")), t.display_name])
		return KIND_TARGET_CONTINUE
	if not b.board.move("front", int(pos[1]), back, slot):
		return KIND_TARGET_CONTINUE
	t.block_actions()
	b._log("%s的「%s」把%s拉回支援阵线" % [who_name, str(e.get("name", "")), t.display_name])
	return KIND_TARGET_DONE


## 沉默：清掉目标身上的全部词条（smoke 标记一并熄掉；taunt 等独立字段不动）。
func _apply_kind_silence(ctx: Dictionary) -> int:
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var t: Unit = ctx["t"]
	if t == null or t.is_hq:
		return KIND_TARGET_CONTINUE
	if t.keywords.is_empty():
		return KIND_TARGET_CONTINUE
	var n: int = t.keywords.size()
	t.keywords.clear()
	t.smoke = false
	b._log("%s的「%s」沉默了%s（清除 %d 条词条）" % [
		who_name, str(e.get("name", "")), t.display_name, n])
	return KIND_TARGET_DONE


## 拓印：复制对手牌库顶的 1 张牌，加入己方手牌（对手牌库不变）。
func _apply_kind_copy_card(ctx: Dictionary) -> bool:
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var src: Unit = ctx["src"]
	var foe: String = str(ctx["foe"])
	var foe_deck: Array = b._deck_of(foe)
	if foe_deck.is_empty():
		b._log("%s的「%s」落空：对手牌库已空" % [who_name, str(e.get("name", ""))])
		return false
	if b._hand_of(src.owner).size() >= b.MAX_HAND:
		b._log("%s的「%s」落空：己方手牌已满" % [who_name, str(e.get("name", ""))])
		return false
	var top: Card = foe_deck[0]
	var cp := Card.from_dict(SaveStateScript.card_to_dict(top))
	b._hand_of(src.owner).append(cp)
	b._log("%s的「%s」复制了对手牌库顶的「%s」" % [who_name, str(e.get("name", "")), top.display_name])
	return true


## 夺取：从对手手牌随机拿走 1 张，加入己方手牌（真换主人）。
func _apply_kind_steal_card(ctx: Dictionary) -> bool:
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var src: Unit = ctx["src"]
	var foe: String = str(ctx["foe"])
	var foe_hand: Array = b._hand_of(foe)
	if foe_hand.is_empty():
		b._log("%s的「%s」落空：对手没有手牌" % [who_name, str(e.get("name", ""))])
		return false
	if b._hand_of(src.owner).size() >= b.MAX_HAND:
		b._log("%s的「%s」落空：己方手牌已满" % [who_name, str(e.get("name", ""))])
		return false
	var idx: int = b.rng.randi_range(0, foe_hand.size() - 1)
	var card: Card = foe_hand[idx]
	foe_hand.remove_at(idx)
	b._hand_of(src.owner).append(card)
	b._log("%s的「%s」夺走了%s的「%s」" % [
		who_name, str(e.get("name", "")), "我方" if foe == "player" else "敌方", card.display_name])
	return true


## 换攻：与目标交换攻击力（HQ 不参与）。
func _apply_kind_swap_attack(ctx: Dictionary) -> int:
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var src: Unit = ctx["src"]
	var t: Unit = ctx["t"]
	if t == null or t.is_hq or src == null or src.is_hq or t == src:
		return KIND_TARGET_CONTINUE
	var before_a: int = src.attack
	var before_t: int = t.attack
	src.attack = before_t
	t.attack = before_a
	b._log("%s的「%s」交换了%s（%d）与自己的攻击力（%d）" % [
		who_name, str(e.get("name", "")), t.display_name, before_t, before_a])
	return KIND_TARGET_DONE


## 换血：与目标交换当前生命值（超过各自上限时压回上限）。
func _apply_kind_swap_hp(ctx: Dictionary) -> int:
	var e: Dictionary = ctx["e"]
	var who_name: String = ctx["who_name"]
	var src: Unit = ctx["src"]
	var t: Unit = ctx["t"]
	if t == null or t.is_hq or src == null or src.is_hq or t == src:
		return KIND_TARGET_CONTINUE
	var before_s: int = src.hp
	var before_t: int = t.hp
	src.hp = mini(before_t, src.max_hp)
	t.hp = mini(before_s, t.max_hp)
	b._log("%s的「%s」交换了%s（%d）与自己的生命值（%d）" % [
		who_name, str(e.get("name", "")), t.display_name, before_t, before_s])
	return KIND_TARGET_DONE
