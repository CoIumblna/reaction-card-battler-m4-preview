# 任务卡：docs/implementation-tasks.md 第 5 节（要写什么 / 用什么手段 / 怎么验收）
class_name Unit
extends RefCounted
## 【你的任务】伤害/护盾/治疗/附着量/buff 结算
##
## 注意三个概念要分开：
##   element       —— 单位自带的攻击元素（来自卡牌数据，M2 才用到）
##   immunities    —— 免疫的元素列表（伤害为 0、不触发反应、不消耗附着）

const MAX_AMOUNT := 2.0
const MAX_AURAS := 3        # 最多同时存在几槽附着；槽满时替换最旧的一槽

## 魔物元素盾（§42）：auras 里 `innate: true` 的槽就是盾，槽的 amount 就是盾量（单位 U）。
## 它不是免疫 —— 免疫是属性（有/没有），盾是资源（还剩多少）。
const MAX_INNATE_AMOUNT := 20.0   # 盾量上限（不是 MAX_AMOUNT 的 2.0）
const SHIELD_HP_PER_U := 2.0      # 1U 盾量挡 2 点伤害（12U 盾 = 24 点吸收量）
const INNATE_REGEN_TURNS := 3     # 破盾后第 3 个回合开始重生

var id: String = ""
var display_name: String = ""
var max_hp: int = 30
var hp: int = 30
var shield: int = 0
var attack: int = 0
## 出生时的攻击力（唯一用途：界面判断「这个数字被 buff 改过没有」，
## 被改过就标黄，玩家才分得清卡面印的值和当前值）。
var base_attack: int = 0
var has_moved: bool = false
## 【为什么不把 has_attacked 改成 int】
## 狂怒（fury）要攻击两次，本来想直接把 has_attacked 改成计数 —— 但 bool 变量
## `int(x)+1` 赋回去会被强制转回 true，于是永远是 1，fury 的第二次判定永远不成立；
## 而把它改成 int 又会打断一堆写成 `== false` 的既有断言。
## 所以拆成两个字段：has_attacked 保持 bool（对外语义「这回合动过手了」），
## attack_count 专门给狂怒数次数。
var has_attacked: bool = false
var attack_count: int = 0
var is_hq: bool =false
var operation_cost: int = 1
var owner: String = ""
var unit_class: String = ""


var element: String = Element.NONE          # 自身攻击元素（M2 用）
var auras: Array = []       # 附着槽：[{ "element": String, "amount": float, "duration": int, "innate": bool }]，按创建顺序
var innate_template: Array = []   # from_dict 时把 innate 槽深拷贝一份，重生照它恢复
var innate_timer: int = INNATE_REGEN_TURNS   # 距重生还剩几回合；满盾时恒等于 INNATE_REGEN_TURNS
var immunities: Array[String] = []
var keywords: Array[String] = []
## 常态特效 id 列表（data/tables/effects.json 的 id）。见 docs/implementation-tasks.md §45。
var abilities: Array[String] = []
## 已经用掉的一次性特效（`once: true`，如 shock_first）。一生只触发一次。
var fired_effects: Array[String] = []
## 烟幕标记（用户 2026-12-06 定稿的 KARDS 语义）。**这是状态不是词条**：
## 带标记时不能被攻击，但指令卡可以指向它；它一旦攻击 / 放技能 / 移动就自己掉标记。
## 所以不能放进 keywords（keywords 是卡面印着的、永不消失的东西）。
var smoke: bool = false
## 重嶂层数（璃月专属特效）：每层受伤 -1、攻击 +1，最多 2 层。
var bulwark: int = 0
## 辩护层数（枫丹）：抵挡接下来 N 次伤害（整次抵消，不是护盾）。
var advocate: int = 0
## 被传唤 / 立案的回合数（枫丹）：>0 表示「已在案」，有罪判决只能打这样的人。
var marked: int = 0
## 累计受伤（璃月「契约」国情值与重嶂的前置）。只统计真掉到 HP 上的伤害。
var damage_taken: int = 0
## 距下一层重嶂还差几点（璃月：每累计受 3 点伤得 1 层，最多 2 层）。
var bulwark_progress: int = 0
## 这个单位是否适用「重嶂」自动成长。**必须由 Battle 按国家打标**：
## 重嶂是璃月专属国情，别的国家的单位挨打也会累计，那就不是专属了。
## Unit 自己不知道 battle/nation，所以不能在这里判断。
var bulwark_enabled: bool = false
## 刚刚拿到一层重嶂（battle 读它打一次战报，然后清掉；Unit 自己不打日志）。
var bulwark_gained: bool = false
## 夜魂（纳塔）：>0 表示该单位承接了夜魂，攻击力已 +1；阵亡时把魂火还给总部。
var nightsoul: int = 0
## 是否已经用过「还魂诗」（纳塔：一个单位本场只能被还魂一次）。
var reborn_once: bool = false
## 守域（taunt）：>0 表示该单位在场时强制吸引敌方攻击（丘丘岩盔王 / 钟离 / 盾兵）。
## 存的是剩余回合数；0 = 没有。AI 选攻击目标时优先它。
var taunt: int = 0
## 镜反（reflect）：>0 表示本回合下一次受到的伤害原样反弹给攻击者。
var reflect: int = 0
## 本回合是否已经反弹过（防止一次伤害反弹多次）。
var reflect_used: bool = false
## 反应档位（2026-12-10 用户需求：星烁 stellar / 月耀 lunar）。
##
## 这里的字段是「**显式覆盖**」：存档、测试、脚本可以直接指定；留空则由
## `ReactionTable.blessing_of()` 从 blessings 段声明的 keywords / abilities 推出来
## （例如带着词条 "lunar"，或带着哥伦比娅的常态特效 lk_g085_0）。
##
## 【为什么判定逻辑不写在 Unit 里】「哪张卡代表哪份祝福」是内容决定的事，
## 应该跟着数据走；Unit 只负责存「这个单位被显式指定成了什么档位」。
var reaction_tier: String = ""

var buffs: Array[Buff] = []


static func from_dict(d: Dictionary) -> Unit:
	var newu := Unit.new()
	newu.id = str(d.get("id",""))
	newu.display_name = str(d.get("name",newu.id))
	newu.max_hp = int(d.get("hp",0))
	newu.attack = int(d.get("attack",0))
	newu.base_attack = newu.attack
	newu.is_hq = bool(d.get("is_hq",false))
	newu.hp = newu.max_hp
	newu.owner = str(d.get("owner",""))
	newu.unit_class = str(d.get("unit_class",""))
	newu.shield = int(d.get("shield",0))
	newu.element = str(d.get("element",Element.NONE))
	newu.auras.clear()
	for a in d.get("auras", []):
		if typeof(a) != TYPE_DICTIONARY:
			continue
		newu.auras.append({
			"element": str(a.get("element", Element.NONE)),
			"amount": float(a.get("amount", 0.0)),
			"duration": int(a.get("duration", 0)),
			"innate": bool(a.get("innate", false)),
		})
	# 盾的模板要深拷贝：重生时照它把槽补回来，模板本身永不参与结算。
	newu.innate_template.clear()
	for a in newu.auras:
		if bool(a.get("innate", false)):
			newu.innate_template.append(a.duplicate(true))
	newu.innate_timer = INNATE_REGEN_TURNS
	newu.immunities.clear()
	newu.operation_cost = int(d.get("operation_cost",1))
	for e in d.get("immunities", []):
		newu.immunities.append(str(e))
	newu.buffs.clear()
	for b in d.get("buffs", []):
		newu.buffs.append(str(b))
	newu.keywords.clear()
	for k in d.get("keywords",[]):
		newu.keywords.append(str(k))
	newu.abilities.clear()
	for a in d.get("abilities", []):
		newu.abilities.append(str(a))
	# 烟幕是「状态」：卡面带 smokescreen 词条的单位进场即处于烟幕中，
	# 之后攻击 / 放技能 / 移动会把它破掉（用户 2026-12-06 定稿）。
	newu.smoke = bool(d.get("smoke", "smokescreen" in newu.keywords))
	newu.bulwark = int(d.get("bulwark", 0))
	newu.advocate = int(d.get("advocate", 0))
	newu.marked = int(d.get("marked", 0))
	newu.damage_taken = int(d.get("damage_taken", 0))
	newu.bulwark_progress = int(d.get("bulwark_progress", 0))
	newu.nightsoul = int(d.get("nightsoul", 0))
	newu.taunt = int(d.get("taunt", 0))
	newu.reflect = int(d.get("reflect", 0))
	newu.reaction_tier = str(d.get("reaction_tier", ""))
	newu.fired_effects.clear()
	for f in d.get("fired_effects", []):
		newu.fired_effects.append(str(f))
	return newu


func is_alive() -> bool:
	return hp>0


func is_immune(element_id: String) -> bool:
	for i in immunities:
		if i == element_id:
			return true
	return false


## 返回实际掉的血（被护盾吸收的不算）。
##
## 两套「减免」在这里统一处理，因为伤害有 6 个入口（攻击/反击/指令/特效/场地/dot），
## 分散到每个入口去查会漏。注意它们和重甲/场地减伤是**乘加关系**，不是互斥：
##   1. 辩护（advocate）：整次伤害直接抵消，消耗 1 层。它在这里而不是在外面，
##      是因为「抵挡下一次伤害」必须对所有伤害来源都成立。
##   2. 重嶂（bulwark）：每层 -1（最多 2 层）。
func take_damage(amount: int) -> int:
	if amount <= 0:
		return 0
	if advocate > 0:
		advocate -= 1
		return 0
	# guard_up：一次性减伤 buff（来源是「本回合受伤 -N」这类指令卡/特效）。
	# 与重嶂并列而不是合并：重嶂是璃月国情的层数，这个东西是普通 buff、会自然到期。
	for b in buffs:
		if str(b.kind) == "guard_up":
			amount = maxi(0, amount - b.stacks)
	var reduc := bulwark_bonus()
	if reduc > 0:
		amount = maxi(0, amount - reduc)
		if amount <= 0:
			return 0
	if shield >= amount:
		shield -= amount
		return 0
	else:
		amount -=shield
		shield = 0
		hp -= amount
		hp = max(0,hp)
		# 【第三十九轮】不屈：每局首次受到致命伤害时保留 1 点生命（写进 fired_effects 防重复）。
		# 放在 hp 归零之后、璃月重嶂累计之前 —— 这一下仍然算「受过伤」，可正常累计重嶂。
		if hp <= 0 and not is_hq and has_keyword("undying") and not has_fired("kw_undying"):
			fired_effects.append("kw_undying")
			hp = 1
		# 【璃月·契约】累计受伤 4 点 → 1 层重嶂（上限 1 层）。
		# 口径见 docs/七国流派设计.md §2「专属特效·重嶂」与 §552 的实装记录：
		# **1 层、只受伤 -1、不加攻击**。2 层版本实测把璃月顶到 74%，已砍掉。
		# 放在这里而不是 battle 的 6 个伤害入口，是因为「受了多少伤」只有这里知道真值
		# （护盾吸收、辩护抵消、重嶂减免都已经算过，进不来就不会误记）。
		# 总部不吃重嶂（HQ 没有 bulwark 语义），所以跳过 is_hq。
		#
		# 【2026-12-12 修 bug】这里原来写 `while progress >= 4: progress -= 3`——
		# 门槛与消耗不一致，白送 1 点进度（每次只需再挨 3 点就能多攒一层）。
		# 上限 1 层时这个 bug 不会显形（拿到第 1 层就不再累计），但它是个定时炸弹：
		# 谁把上限改到 2 就会立刻变成「3 点一层」。现在扣满阈值。
		if bulwark_enabled and not is_hq and bulwark < 1:
			damage_taken += amount
			bulwark_progress += amount
			while bulwark_progress >= 4 and bulwark < 1:
				bulwark_progress -= 4
				bulwark += 1
				bulwark_gained = true
		return amount


func heal(amount: int) -> void:
	hp += amount
	hp = min(max_hp,hp)


func add_buff(buff: Buff) -> void:
	for b in buffs:
		if b.kind == buff.kind:
			# 【必须加 buff.stacks 而不是 +1】「鼓舞」这类一次加 N 点攻击的临时 buff
			# 会把数值放在 stacks 里（N 层 = +N 攻）；写死 +1 的话 value=2 只能加 1，
			# 数据里写多少都白写。既有的 buff 全部用 stacks=1，改成 += buff.stacks 不改变行为。
			b.stacks += maxi(1, buff.stacks)
			b.duration = max(b.duration,buff.duration)
			return
	buffs.append(buff)


func tick_buffs() -> void:
	var next_buffs:Array[Buff] = []
	for i in range(0,buffs.size()):
		buffs[i].duration -= 1
		if buffs[i].duration > 0:
			next_buffs.append(buffs[i])
	buffs = next_buffs


## 取某个元素的附着槽（返回的是数组里的那个字典本身，改它就是改状态）；没有返回 {}。
func get_aura(element_id: String) -> Dictionary:
	for a in auras:
		if str(a.get("element", "")) == element_id:
			return a
	return {}


## 加一槽或刷新已有槽：同元素 → 量相加封顶 MAX_AMOUNT、duration 取两者最大值；
## 不同元素 → 新槽（槽满先删最旧那一槽）。
## 这里只做机械的记账，不判断元素能不能附着（风/岩不附着由调用方决定）。
func add_or_refresh_aura(element_id: String, amount: float, duration: int) -> void:
	if element_id == Element.NONE:
		return
	var cur := get_aura(element_id)
	# 【同元素不能和 innate 槽合并】否则会出一个 innate:false 的合并槽，把盾变成普通附着。
	# 命中 innate 槽时走「新槽」路径（盾的 amount 只有 absorb_elemental_shield 能改）。
	if not cur.is_empty() and not bool(cur.get("innate", false)):
		cur["amount"] = min(MAX_AMOUNT, float(cur.get("amount", 0.0)) + amount)
		cur["duration"] = max(int(cur.get("duration", 0)), duration)
		return
	if auras.size() >= MAX_AURAS:
		# 只挤最旧的**普通**槽；三槽全是 innate → 放弃这次附着（盾优先）。
		var evict := -1
		for i in range(auras.size()):
			if not bool(auras[i].get("innate", false)):
				evict = i
				break
		if evict < 0:
			return
		auras.remove_at(evict)
	auras.append({
		"element": element_id,
		"amount": min(MAX_AMOUNT, amount),
		"duration": max(1, duration),
		"innate": false,
	})


## 移除某个元素的槽，返回是否真的移除了。
func remove_aura(element_id: String) -> bool:
	for i in range(auras.size()):
		if str(auras[i].get("element", "")) == element_id:
			auras.remove_at(i)
			return true
	return false


## 回合开始结算：每槽 duration -= 1，归零的移除。返回被移除的元素 id（给战斗日志用，按入槽顺序）。
func tick_auras() -> Array[String]:
	var expired: Array[String] = []
	for i in range(auras.size() - 1, -1, -1):
		var a: Dictionary = auras[i]
		# 【continue 不是 break】innate 槽 duration 恒 0，不参与倒计时；用 break 会让
		# 它后面的普通槽永远不衰减。
		if bool(a.get("innate", false)):
			continue
		a["duration"] = int(a.get("duration", 0)) - 1
		if int(a["duration"]) <= 0:
			expired.append(str(a.get("element", "")))
			auras.remove_at(i)
	expired.reverse()
	return expired


# ================================================================ 魔物元素盾（§42）

## 取某个元素的**盾**槽（innate:true）；没有返回 {}。
func get_innate_shield(element_id: String) -> Dictionary:
	for a in auras:
		if bool(a.get("innate", false)) and str(a.get("element", "")) == element_id:
			return a
	return {}


func has_innate_shield(element_id: String) -> bool:
	return not get_innate_shield(element_id).is_empty()


## 当前所有盾槽的元素 id（按槽序），给 UI / 日志用。
func active_innate_shields() -> Array[String]:
	var out: Array[String] = []
	for a in auras:
		if bool(a.get("innate", false)):
			out.append(str(a.get("element", Element.NONE)))
	return out


## 破盾系数（§42.3 唯一依据）。
## 【判定顺序】先看「有没有元素」→ 再看「有没有反应」→ 再看「是不是共存型」→ 最后按 type。
## 先判 consume == 0 的共存型，否则感电会走 transformative 的 2.0，克制关系就反了。
func shield_break_rate(element_id: String, reaction_type: String) -> float:
	if element_id == Element.NONE or element_id == "":
		return 0.25                      # 物理：少量削盾
	if reaction_type == "":
		return 0.0                       # 有元素但没触发反应（含同元素）→ 一分不削
	if reaction_type == "coexist":
		return 0.5                       # 感电 / 冻结：能磨，很慢
	match reaction_type:
		"amplify":
			return 3.0                   # 蒸发 / 融化：克制元素，最快
		"transformative":
			return 2.0                   # 超载 / 超导 / 扩散
		"crystallize":
			return 1.5                   # 结晶
	return 0.0


## 一次受击的元素盾结算（§42.3，签名写死）。
## 返回 { absorbed, hp_damage, break_u, broken, shield_element, shield_left }。
## 调用方拿到 hp_damage 再去 take_damage —— 盾在时全挡，不分元素。
func absorb_elemental_shield(damage: int, element_id: String, reaction_type: String) -> Dictionary:
	var res := {
		"absorbed": 0, "hp_damage": maxi(0, damage), "break_u": 0.0,
		"broken": false, "shield_element": "", "shield_left": 0.0,
	}
	if damage <= 0:
		return res
	# 取第一槽盾（数据上通常只有一槽；多槽时按槽序先挡）
	var slot: Dictionary = {}
	var slot_idx := -1
	for i in range(auras.size()):
		if bool(auras[i].get("innate", false)):
			slot = auras[i]
			slot_idx = i
			break
	if slot_idx < 0:
		return res                     # 没有盾 → 原样返回
	var amount := float(slot.get("amount", 0.0))
	var cap := int(ceil(amount * SHIELD_HP_PER_U))
	var absorbed: int = mini(damage, maxi(0, cap))
	var break_u := (float(absorbed) / SHIELD_HP_PER_U) * shield_break_rate(element_id, reaction_type)
	var left := snappedf(amount - break_u, 0.01)
	res["absorbed"] = absorbed
	res["hp_damage"] = maxi(0, damage - absorbed)
	res["break_u"] = snappedf(break_u, 0.01)
	res["shield_element"] = str(slot.get("element", ""))
	if left <= 0.0:
		auras.remove_at(slot_idx)
		res["broken"] = true
		res["shield_left"] = 0.0
		innate_timer = INNATE_REGEN_TURNS   # 破盾那一刻才开始倒计时
	else:
		slot["amount"] = left
		res["shield_left"] = left
	return res


## 回合开始的盾重生（§42.6）。返回是否真的补回了盾（给 battle.gd 记日志）。
## 顺序：dot → 死亡 → disable → tick_buffs → tick_auras → **tick_innate_shield**。
func tick_innate_shield() -> bool:
	if innate_template.is_empty():
		return false
	# 当前 innate 槽齐不齐
	var have := 0
	for a in auras:
		if bool(a.get("innate", false)):
			have += 1
	if have >= innate_template.size():
		innate_timer = INNATE_REGEN_TURNS   # 满盾不倒计时
		return false
	innate_timer -= 1
	if innate_timer > 0:
		return false
	# 按模板把缺的槽补回去；槽满时**挤普通槽让位**（重生优先）
	for t in innate_template:
		if has_innate_shield(str(t.get("element", ""))):
			continue
		if auras.size() >= MAX_AURAS:
			var evict := -1
			for i in range(auras.size()):
				if not bool(auras[i].get("innate", false)):
					evict = i
					break
			if evict >= 0:
				auras.remove_at(evict)
		auras.append(t.duplicate(true))
	innate_timer = INNATE_REGEN_TURNS
	return true


## 给日志/测试看的人类可读形式，例如 `火1U(2) 水2U(1)`；没有附着返回 `无`。
func describe_auras() -> String:
	if auras.is_empty():
		return "无"
	var parts: Array[String] = []
	for a in auras:
		parts.append("%s%dU(%d)" % [
			Element.display_name(str(a.get("element", ""))),
			int(a.get("amount", 0.0)),
			int(a.get("duration", 0)),
		])
	return " ".join(parts)


func describe() -> String:
	return "%s HP: %d/%d 元素附着: %s 护盾: %d" % [
		display_name,
		hp,
		max_hp,
		describe_auras(),
		shield
	]


func has_keyword(kw:String) -> bool:
	return kw in keywords


func has_ability(effect_id: String) -> bool:
	return effect_id in abilities


func has_fired(effect_id: String) -> bool:
	return effect_id in fired_effects


func is_tank() -> bool:
	return unit_class == "tank"


func is_artillery() -> bool:
	return unit_class == "artillery"


func is_fighter() -> bool:
	return unit_class == "fighter"


func is_bomber() -> bool:
	return unit_class == "bomber"


func is_air() -> bool:
	return unit_class == "bomber" || unit_class == "fighter"


func ignores_guard() -> bool:
	return unit_class == "artillery" || unit_class == "bomber"

## 重嶂的攻/防加成（battle.stat_of 调，层数最多 2）。
## 上限 1 层（原 2 层）：每层是「受伤 -1 + 攻击 +1」，2 层等于一件永久重甲 2，
## 七国里没有任何别的国情值能有这种量级的常驻收益。实测 2 层时璃月对全国家 74%。
func bulwark_bonus() -> int:
	return clampi(bulwark, 0, 1)


## 被封印（眼狩令）：关键词与主动技能全部失效。状态用 buff kind="sealed" 表示。
func is_sealed() -> bool:
	for b in buffs:
		if b.kind == "sealed":
			return true
	return false


func is_blitz() -> bool:
	return "blitz" in keywords


func is_guard() -> bool:
	return "guard" in keywords


## 以下关键词是 M4 新增的 12 条（见 data/tables/keywords.json）。
## 每个都只做「读属性」这一件事，具体怎么结算在 battle.gd 里 —— 关键词存在 Unit 上，
## 规则存在 Battle 上，这样同一张卡放进不同模式还能复用。
## 卡面关键词 smokescreen 保留（老的构筑器/卡面还在用它），
## 但真正参与规则判定的是 smoke 标记，见上方字段注释。
func is_smokescreen() -> bool:
	return smoke or "smokescreen" in keywords


## 上烟幕 / 掉烟幕。掉烟幕的时机由 battle 决定（攻击、放技能、移动）。
func set_smoke(on: bool) -> void:
	smoke = on


## 破除烟幕：单位自己的动作会掉烟幕（KARDS 语义）。
func break_smoke() -> void:
	if smoke:
		smoke = false


func is_fury_kw() -> bool:
	return "fury" in keywords


func is_ambush() -> bool:
	return "ambush" in keywords


func is_shock() -> bool:
	return "shock" in keywords


func is_bond() -> bool:
	return "bond" in keywords


func is_alpine() -> bool:
	return "alpine" in keywords


func is_pincer() -> bool:
	return "pincer" in keywords


func is_intel() -> bool:
	return "intel" in keywords


func is_covert() -> bool:
	return "covert" in keywords


func is_salvage() -> bool:
	return "salvage" in keywords


func is_mobilize_kw() -> bool:
	return "mobilize" in keywords


func is_veteran() -> bool:
	return "veteran" in keywords


func is_overwatch() -> bool:
	return "overwatch" in keywords


## 固守：不能移动（防御 +2 在 stat_of 里按关键词补）。
func is_entrenched() -> bool:
	return "entrench_kw" in keywords


## 能无视「隐蔽」的兵种：炮兵与轰炸机本来就是越过前排打的，看不见也能打。
func ignores_target() -> bool:
	return unit_class == "artillery" or unit_class == "bomber"


## 重甲档位：keywords 里 "heavy_armor" 存的是档位数字（1/2/3），
## 因为 KARDS 的重甲是分级词条（Heavy Armor 1/2/3），用同一个 id 会分不清强度。
func heavy_armor_level() -> int:
	for kw in keywords:
		if kw.begins_with("heavy_armor"):
			var n := kw.split(":")[1] if kw.contains(":") else "1"
			return maxi(0, int(n))
	return 0


## 守域：能不能吸引攻击（HQ 也可以有守域——总部的「护驾」）。
func has_taunt() -> bool:
	return taunt > 0


## 一次性「不被反击」（KARDS 震慑 / 某些特效给的一次机会）。
## 有就消耗掉并返回 true。
func no_counter_once() -> bool:
	for i in range(buffs.size()):
		if str(buffs[i].kind) == "no_counter":
			buffs.remove_at(i)
			return true
	return false


func reset_actions() -> void:
	has_attacked = false
	attack_count = 0
	has_moved = false


func block_actions() -> void:
	has_attacked = true
	attack_count = 1
	has_moved = true


func can_move() -> bool:
	if is_entrenched():
		return false
	# 重力锁定 / 束缚类：buff "forbid_move" 期间不能移动。
	for b in buffs:
		if str(b.kind) == "forbid_move":
			return false
	if has_moved:
		return false
	if has_attacked and not is_tank():
		return false
	return true

func can_attack() -> bool:
	# 狂怒每回合能攻击两次；其余一律一次
	if is_fury_kw():
		if attack_count >= 2:
			return false
	elif has_attacked:
		return false
	if has_moved and not is_tank():
		return false
	return true
