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
var auras: Array = []       # 附着槽：[{ "element": String, "amount": float, "duration": int }]，按创建顺序
var immunities: Array[String] = []
var keywords: Array[String] = []
## 常态特效 id 列表（data/tables/effects.json 的 id）。见 docs/implementation-tasks.md §45。
var abilities: Array[String] = []
## 已经用掉的一次性特效（`once: true`，如 shock_first）。一生只触发一次。
var fired_effects: Array[String] = []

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
		})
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


## 返回实际掉的血（被护盾吸收的不算）
func take_damage(amount: int) -> int:
	if shield >= amount:
		shield -= amount
		return 0
	else:
		amount -=shield
		shield = 0
		hp -= amount
		hp = max(0,hp)
		return amount


func heal(amount: int) -> void:
	hp += amount
	hp = min(max_hp,hp)


func add_buff(buff: Buff) -> void:
	for b in buffs:
		if b.kind == buff.kind:
			b.stacks += 1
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
	if not cur.is_empty():
		cur["amount"] = min(MAX_AMOUNT, float(cur.get("amount", 0.0)) + amount)
		cur["duration"] = max(int(cur.get("duration", 0)), duration)
		return
	if auras.size() >= MAX_AURAS:
		auras.pop_front()
	auras.append({
		"element": element_id,
		"amount": min(MAX_AMOUNT, amount),
		"duration": max(1, duration),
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
		a["duration"] = int(a.get("duration", 0)) - 1
		if int(a["duration"]) <= 0:
			expired.append(str(a.get("element", "")))
			auras.remove_at(i)
	expired.reverse()
	return expired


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

func is_blitz() -> bool:
	return "blitz" in keywords


func is_guard() -> bool:
	return "guard" in keywords


## 以下关键词是 M4 新增的 12 条（见 data/tables/keywords.json）。
## 每个都只做「读属性」这一件事，具体怎么结算在 battle.gd 里 —— 关键词存在 Unit 上，
## 规则存在 Battle 上，这样同一张卡放进不同模式还能复用。
func is_smokescreen() -> bool:
	return "smokescreen" in keywords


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
