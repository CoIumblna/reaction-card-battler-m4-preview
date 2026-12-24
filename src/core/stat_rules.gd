extends RefCounted
## 属性与伤害修正子域：属性查询、装备/流派/关键词加成、伤害公式、护盾吸收与元素附着/反应层级。
## 从 battle.gd 拆出；保留 Battle 上的同名薄委托，外部调用方式不变。

var _b_ref: WeakRef

## 回指 Battle。用弱引用避免 RefCounted 强引用环导致整局 Battle 泄漏。
var b: Battle:
	get:
		return _b_ref.get_ref() if _b_ref != null else null
	set(value):
		_b_ref = weakref(value) if value != null else null


func _absorb_by_shield(target: Unit, damage: int, element: String, reaction_type: String) -> int:
	if target == null or damage <= 0:
		return maxi(0, damage)
	var r := target.absorb_elemental_shield(damage, element, reaction_type)
	if int(r.get("absorbed", 0)) > 0:
		if bool(r.get("broken", false)):
			b._log("%s的元素盾被打破（吸收 %d 点）" % [target.display_name, int(r.get("absorbed", 0))])
		else:
			b._log("%s的元素盾吸收 %d 点，盾量 → %.2f" % [
				target.display_name, int(r.get("absorbed", 0)), float(r.get("shield_left", 0.0))])
	return int(r.get("hp_damage", damage))


func _shield_reaction_type(d: Dictionary) -> String:
	var name := str(d.get("reaction", ""))
	if name == "":
		return ""
	if float(d.get("consume", 0.0)) <= 0.0:
		return "coexist"
	return str(d.get("reaction_type", ""))


func compute_damage(base_power: int, element: String, target: Unit, source: Unit = null) -> Dictionary:
	var d := Damage.compute(base_power,element,target,b.reaction_table,b._reaction_tiers(source,target))
	if not d.get("immune",false):
		d["damage"] = max(0,int(d["damage"]-b.stat_of(target,"defense")))
	return d


func stat_of(unit:Unit, stat:String) -> int:
	var res:int = 0
	if stat == "attack":
		res = unit.attack
	elif stat == "defense":
		res = 0 
	for _buff in unit.buffs:
		var status:Dictionary = b.status_table.get_status(_buff.kind)
		for e in status.get("effects",[]):
			if str(e.get("kind","")) != "stat_mod" || str(e.get("stat","")) != stat:
				continue
			var timing := str(e.get("timing",""))
			if timing != "" and timing !="passive":
				continue
			res += int(round(float(e.get("value",0.0)))) * _buff.stacks
	# 场地（type=field）的 passive 光环：全体友军 stat_mod。
	if unit.owner != "":
		res += b._field_stat_bonus(unit.owner, stat)
	# 常态特效的属性加成（§45.4.2：加在既有 buff 循环之后，defense 仍按上面的 0 起算）
	res += b.effect_engine.stat_bonus(b.board, unit, stat)
	# 重嶂（璃月专属）：受伤 -1（那半在 Unit.take_damage 里）。
	# 「攻击 +1」那半实测把璃月顶到 60%+ 平均胜率 —— 减伤本身就换来「多站一回合、多打一次」，
	# 再叠攻击等于同一层资源算两遍。只留减伤。
	if stat == "attack" and false:
		res += unit.bulwark_bonus()
	# 至冬「制式装备」：全军同兵科加成（走槽而不是走单个单位）。
	# 体系作战（同兵科 ≥2 → +1/+1）是至冬专属国情，别国不白给。
	if unit.owner != "" and str(b.nation_id.get(unit.owner, "")) == "snezhnaya":
		res += b._doctrine_bonus(unit.owner, unit.unit_class, stat)
	if unit.owner != "":
		res += b._equip_stat_bonus(unit.owner, unit.unit_class, stat)
	# 纳塔「夜魂」：承接/传递时直接 +1 攻（夜魂本身记在 Unit.nightsoul）。
	if stat == "attack":
		res += unit.nightsoul
	# 关键词的属性加成（羁绊 / 山地 / 钳击 / 固守），与特效分开算：
	# 关键词是「卡面上印着的那行字」，特效是「abilities 里挂的」。混在一起调平衡会互相看不见。
	res += b._keyword_stat_bonus(unit, stat)
	# 钳击的 X（kind == stat_mod 时）。放在最后、且**每次查询都重新判定搭档在不在场**，
	# 所以「搭档离场 → 属性立刻回落」是自动成立的，不需要任何离场钩子。
	res += b._pincer_stat_bonus(unit, stat)
	return res


func _add_rally(t: Unit, value: int, duration: int) -> void:
	if t == null or t.hp <= 0:
		return
	# 总部没有攻击力，挂鼓舞只会在战报里刷「强化了沫芒宫」这种噪音。
	if t.is_hq:
		return
	var v := maxi(1, value)
	var d := maxi(1, duration)
	var cur := 0
	for _buff in t.buffs:
		if str(_buff.kind) == "rally":
			cur = int(_buff.stacks)
			break
	var add := mini(v, maxi(0, 5 - cur))
	if add <= 0:
		return
	t.add_buff(Buff.make("rally", d, add))


func _equip_stat_bonus(owner: String, unit_class: String, stat: String) -> int:
	var res := 0
	for e in b.equips.get(owner, []):
		if str(e.get("unit_class", "")) != unit_class:
			continue
		res += int(e.get(str(stat), 0))
	return res


func add_equip(owner: String, spec: Dictionary) -> bool:
	var slot: Array = b.equips.get(owner, [])
	if slot.size() >= b.EQUIP_SLOTS:
		b._log("%s的制式装备槽已满" % ("我方" if owner == "player" else "敌方"))
		return false
	slot.append(spec.duplicate(true))
	b.equips[owner] = slot
	b._log("%s装上了「%s」（全体%s +%d攻/+%d防）" % [
		"我方" if owner == "player" else "敌方", str(spec.get("name", "")),
		str(spec.get("unit_class", "")), int(spec.get("attack", 0)), int(spec.get("defense", 0))])
	b.charge_event(owner, "equip")
	return true


func _doctrine_bonus(owner: String, unit_class: String, stat: String) -> int:
	if unit_class == "":
		return 0
	var same := 0
	for u in b.units_on_board(owner):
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


func _keyword_damage_reduction(unit: Unit) -> int:
	if unit == null:
		return 0
	var red := unit.heavy_armor_level()
	# 光环式减伤：己方场上任何单位带 aura_armor 类特效时由 effect_engine 算，
	# 这里只管关键词本身（重甲）。上限 3 与 KARDS 一致。
	red = mini(3, red)
	# 钳击的 X 也可能是减伤（kind == reduce_damage）。同样每次现算：
	# 搭档一离场，下一次挨打时这条就自动不生效了。
	red += b._pincer_damage_reduction(unit)
	return red


func _keyword_stat_bonus(unit: Unit, stat: String) -> int:
	if unit == null:
		return 0
	var res := 0
	if stat == "attack":
		# 羁绊：己方每有另一个同兵科单位在场，+1（上限 3）
		if unit.is_bond():
			var same := 0
			for u in b.units_on_board(unit.owner):
				if u != unit and u.unit_class == unit.unit_class:
					same += 1
			res += mini(3, same)
		# 山地：在前线时 +2
		if unit.is_alpine():
			var pos: Array = b.board.position_of(unit)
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
		if str(b.nation_id.get(unit.owner, "")) == "mondstadt" and unit.is_alpine():
			var stance := 0
			for u in b.units_on_board(unit.owner):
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


func _reaction_tiers(source: Unit, target: Unit) -> Array:
	# 【第三十一轮·星/月反应接入】祝福是**队伍级光环**，不是「这一击的攻守方」的属性。
	#   官方：拥有月兆的一方，使敌方受到的感电 / 绽放 / 结晶(水) 改为月曜版；
	#   星烁同理（丝柯克在场，冰+雷 → 星超导、冰+风 → 星扩散）。
	# 旧实现只查 [target, source] 两个单位 → 必须让载体本人去攻击 / 挨打才触发，
	# 卡组里永远做不出「体系」（这就是之前「做了数据但没接入」的根因）。
	# 现在扫**全场双方**所有单位的 blessing（载体在场即生效），再补上传入的
	# source / target（可能还没上棋盘，如测试里直接调 compute_damage）。
	var out: Array = []
	# 【第三十一轮·星/月反应接入】队伍级祝福：牌组里带着祝福卡 → 开局即生效
	# （`Battle._refresh_team_blessings()` 在 setup 时扫双方牌组，见 battle.gd）。
	if b != null and b.team_blessings != null:
		for owner in ["player", "enemy"]:
			for t in b.team_blessings.get(owner, []):
				if str(t) != "" and not out.has(str(t)):
					out.append(str(t))
	for line in Board.LINES:
		for u in b.board.units_in(line):
			# 祝福由数据声明（reactions.json 的 blessings 段），可以挂在词条或常态特效上，
			# 也可以由脚本/测试直接写 unit.reaction_tier 指定。见 ReactionTable.blessing_of。
			var t := b.reaction_table.blessing_of(u)
			if t != "" and not out.has(t):
				out.append(t)
	for u in [target, source]:
		if u == null:
			continue
		var t2 := b.reaction_table.blessing_of(u)
		if t2 != "" and not out.has(t2):
			out.append(t2)
	return out


func _apply_aura(target: Unit, element: String, amount: float, source: Unit = null) -> void:
	if target == null or element == Element.NONE:
		return
	if target.is_immune(element):
		return
	var tiers := b._reaction_tiers(source, target)
	var idx := Damage.find_reaction_slot(element, target, b.reaction_table, tiers)
	var residual: float = amount
	if idx >= 0:
		var other := str(target.auras[idx].get("element", Element.NONE))
		var act := Damage.pick_reaction(element, other, b.reaction_table, tiers)
		var owner_of_effect: Unit = target if source == null else source
		var consume := float(act.get("consume", 0.0))
		var reaction_name := str(act.get("name", "?"))
		# 共存型（consume == 0）每回合每目标只结算一次 effects —— 见 coexist_settled 的注释。
		# 消耗型（consume > 0）靠吃掉附着自我限制，不受此限。
		var body := true
		if consume <= 0.0:
			var key := target.get_instance_id()
			var done: Array = b.coexist_settled.get(key, [])
			if done.has(reaction_name):
				body = false
				b._log("%s已在本回合结算过，不再重复生效" % reaction_name)
			else:
				done = done.duplicate()
				done.append(reaction_name)
				b.coexist_settled[key] = done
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
								b._damage_standby(target, extra, reaction_name)
							else:
								# 【反应附加伤害也必须过盾】§42.4 坑：直接 take_damage 会绕过盾，
								# 导致「一发蒸发把 12U 盾只削 6」而不是 9。
								var rtype := "coexist" if consume <= 0.0 else str(act.get("type", ""))
								var real: int = target.take_damage(
									b._absorb_by_shield(target, extra, element, rtype))
								b._log("%s反应追加%d点伤害" % [reaction_name, real])
					"shield":
						var amt := int(round(float(e.get("value", 0.0))))
						if amt > 0:
							owner_of_effect.shield += amt
							b._log("%s反应给%s%+d护盾" % [reaction_name, owner_of_effect.display_name, amt])
					"heal":
						var hv := int(round(float(e.get("value", 0.0))))
						if hv > 0:
							owner_of_effect.heal(hv)
							b._log("%s反应为%s回复%d点生命" % [reaction_name, owner_of_effect.display_name, hv])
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


func _damage_standby(hit_unit: Unit, amount: int, reaction_name: String) -> void:
	var pos := b.board.position_of(hit_unit)
	if pos.is_empty():
		# 不在棋盘上（M1 木桩路径）→ 没有备战区可言，只打目标自己
		hit_unit.take_damage(amount)
		b._log("%s反应追加%d点伤害" % [reaction_name, amount])
		return
	var total := 0
	var names: Array[String] = []
	for u in b.board.units_in(str(pos[0])):
		if u == null or u == hit_unit or u.is_hq:
			continue
		if u.owner != hit_unit.owner:
			continue
		u.hp = max(0, u.hp - amount)
		total += amount
		names.append(u.display_name)
	if total > 0:
		b._log("%s波及%s，各%d点穿透伤害" % [reaction_name, "、".join(names), amount])
	else:
		b._log("%s反应未波及其它单位" % reaction_name)
	# 被打死的侍从要清场（和 attack_unit 的处理保持一致）
	for u in b.board.units_in(str(pos[0])):
		if u != null and not u.is_hq and u.hp <= 0 and u != hit_unit:
			b._remove_unit(u)
			b._log("%s退场" % u.display_name)
