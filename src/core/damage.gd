# 任务卡：docs/implementation-tasks.md 第 2 节（要写什么 / 用什么手段 / 怎么验收）
class_name Damage
extends RefCounted
## 【你的任务】伤害与元素反应的结算 —— 全项目最核心的一段
##
## 纯函数：不改任何状态。它只读 target 的附着/免疫，返回"这次攻击造成什么"。
## M2 的"单位打单位"会原样复用它。

## 找出第一个"能和 incoming 反应"的附着槽下标（按槽的创建顺序，最早优先）；没有返回 -1。
## 反应判定规则只在这里写一次 —— Damage.compute 用它算伤害，Battle._apply_aura 用它决定消耗哪一槽，
## 两处各写一份的话迟早会分叉。
## 同元素槽跳过（同元素是叠加，不是反应）。
##
## tiers（2026-12-10 星烁/月耀）：按优先级排列的反应档位候选，如 ["stellar", "lunar"]。
## 带档位时还要认「只有 tiered 段有、基础段没有」的配对，否则星烁/月耀专属的新配对会被漏掉。
static func find_reaction_slot(element: String, target: Unit, table: ReactionTable,
		tiers: Array = []) -> int:
	if target == null or table == null:
		return -1
	if element == Element.NONE or element == "":
		return -1
	for i in range(target.auras.size()):
		var el := str(target.auras[i].get("element", Element.NONE))
		if el == Element.NONE or el == element:
			continue
		if table.has_reaction(element, el):
			return i
		for t in tiers:
			if table.has_reaction_tiered(element, el, str(t)):
				return i
	return -1


## 选出一条反应条目：先按 tiers 的顺序找升级版，都不命中就回落七圣召唤基础表。
## compute 与 _apply_aura 共用这一个入口，避免「算伤害用基础版、结算用升级版」这种分叉。
## 返回值是 reactions.json 里的条目本身（含 name/consume/effects），找不到返回 {}。
static func pick_reaction(element: String, other: String, table: ReactionTable,
		tiers: Array = []) -> Dictionary:
	if table == null:
		return {}
	for t in tiers:
		var tier := str(t)
		if tier == "":
			continue
		if table.has_reaction_tiered(element, other, tier):
			return table.get_reaction_tiered(element, other, tier)
	return table.get_reaction(element, other)


## 返回字典：
## {
##   "damage": int,       最终伤害（**主伤害，不含反应附加**）
##   "reaction": String,  反应名（无反应为 ""）
##   "tier": String,      走了哪一档升级反应（"" = 基础反应 / 无反应）
##   "multiplier": float, **恒为 1.0** —— v4（七圣召唤表）没有倍率概念，字段保留只为兼容旧调用方
##   "consume": float,    本次消耗的附着量（无反应为 0.0）
##   "effects": Array,    反应附带的效果列表（damage/status/aura/shield/heal）
##   "immune": bool       是否被免疫
##   "reaction_slot": int 参与反应的是第几槽附着（没有反应为 -1）
## }
##
## v4 关键变更（2026-12-03，用户拍板改用七圣召唤反应表）：
##   **主伤害永远等于 base_power**。反应不再乘倍率，而是改成 effects 里的固定追加值
##   （蒸发/融化/超载 各 +2，超导/扩散 各 +1 打支援线，结晶 +1 护盾）。
##   这是纯函数，附加效果由 Battle._apply_aura() 结算，这里只负责把 effects 拷出去。
##
## 2026-12-10（星烁 / 月耀）：多一个 tiers 参数，空数组 = 只看基础表（老行为，所有既有测试与
## UI 预览都走这条）。带档位时只换「查哪一条」，**数值口径不变**：仍然是固定整数追加 + status，
## 没有百分比 / 暴击 / 领域时长。
static func compute(base_power: int, element: String, target: Unit, table: ReactionTable,
		tiers: Array = []) -> Dictionary:
	var damage:int = base_power
	var immune:bool = false
	var reaction:String = ""
	var tier:String = ""
	var multiplier:float = 1.0
	var consume:float = 0.0
	var effects:Array = []
	var reaction_type:String = ""
	var reaction_slot:int = find_reaction_slot(element, target, table, tiers)
	if target.is_immune(element):
		immune = true
		damage = 0
		reaction_slot = -1
	elif reaction_slot < 0:
		damage = base_power
	else:
		var other := str(target.auras[reaction_slot].get("element", Element.NONE))
		var act = pick_reaction(element, other, table, tiers)
		reaction = act.get("name","")
		tier = str(act.get("tier", ""))
		consume = float(act.get("consume",0.0))
		# 元素盾（§42.3）要靠 type 查破盾系数，consume == 0 的共存型（感电/冻结）走另一档。
		reaction_type = str(act.get("type", ""))
		for i in act.get("effects",[]):
			effects.append(i)
	return {
		"damage": damage,
		"reaction": reaction,
		"tier": tier,
		"multiplier": multiplier,
		"consume": consume,
		"effects": effects,
		"immune": immune,
		"reaction_slot": reaction_slot,
		"reaction_type": reaction_type,
	}
