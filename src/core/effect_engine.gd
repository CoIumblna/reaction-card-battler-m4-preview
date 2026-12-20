class_name EffectEngine
extends RefCounted
## 常态特效引擎：把 data/tables/effects.json 里的定义作用到棋盘上。
##
## 规格：docs/implementation-tasks.md §45（重点 §45.4.1 接口清单 / §45.4.2 四条落地约定）
##
## 设计上的两条硬约束：
##   1. 引擎**不存棋盘引用**。需要棋盘信息的查询（相邻友军 / 全体友军）一律由调用方
##      把 board 作为参数传进来。存引用会让引擎有状态：测试得先造整个 Battle，
##      棋盘重建忘了重新 bind 就会静默算错。
##   2. 引擎**不碰 Battle 的回合/能量**。它只回答「这个单位的这条特效对那个属性加多少」，
##      具体什么时候结算（回合开始 / 移动进前线 / 受击）由 Battle 决定。

const DEFAULT_PATH := "res://data/tables/effects.json"

const TRIGGER_PASSIVE := "passive"
const TRIGGER_ON_DEPLOY := "on_deploy"
const TRIGGER_ON_ENTER_FRONT := "on_enter_front"
const TRIGGER_ON_ATTACK := "on_attack"
const TRIGGER_ON_DAMAGED := "on_damaged"
const TRIGGER_ON_DESTROYED := "on_destroyed"
const TRIGGER_ON_ENEMY_ORDER := "on_enemy_order"
const TRIGGER_TURN_START := "turn_start"
const TRIGGER_TURN_END := "turn_end"
const TRIGGER_ACTIVE := "active"
## 反制牌专用（枫丹）：由 battle._fire_counters 按 counter_cond 匹配后主动结算，
## 不参与 effects_with_trigger 的常规派发 —— 所以它不会因为回合开始之类被误触发。
const TRIGGER_COUNTER := "counter"

var effects: Array = []
var _by_id: Dictionary = {}


func load_from_file(path: String = DEFAULT_PATH) -> bool:
	var d := DataLoader.load_json(path)
	if typeof(d) != TYPE_DICTIONARY or d.is_empty():
		return false
	var raw = d.get("effects", [])
	if typeof(raw) != TYPE_ARRAY:
		return false
	effects = []
	_by_id.clear()
	for e in raw:
		if typeof(e) != TYPE_DICTIONARY:
			continue
		var eid := str(e.get("id", ""))
		if eid == "":
			continue
		# 英文：用 desc_en 覆盖 desc（显示用；结算只读 kind/value 等，不受影响）。
		if DataLoader.language == "en":
			var de := str(e.get("desc_en", ""))
			var ne := str(e.get("name_en", ""))
			if de != "" or ne != "":
				e = e.duplicate()
				if de != "":
					e["desc"] = de
				if ne != "":
					e["name"] = ne
		effects.append(e)
		_by_id[eid] = e
	return not effects.is_empty()


## 运行时注入一条特效（测试 / 工坊 / 将来的自定义卡用）。
##
## 【为什么需要】测试不该依赖 effects.json 里「某条 id 恰好是想要的那个 scope」——
## 那份表由数据线在改，id 一变测试就假红。手工注射两条特效，夹具才稳定。
## 已存在同 id 时覆盖（先摘掉旧的那条，避免 effects 数组里出现两个同 id、
## 而 _by_id 只指向后一个 —— 那种半覆盖状态最难查）。
func put_effect(e: Dictionary) -> bool:
	var eid := str(e.get("id", ""))
	if eid == "":
		return false
	if _by_id.has(eid):
		var old: Dictionary = _by_id[eid]
		var idx := effects.find(old)
		if idx >= 0:
			effects.remove_at(idx)
	var copy: Dictionary = e.duplicate(true)
	effects.append(copy)
	_by_id[eid] = copy
	return true


func get_effect(id: String) -> Dictionary:
	var v = _by_id.get(id, {})
	if typeof(v) != TYPE_DICTIONARY:
		return {}
	return v


func has_effect(id: String) -> bool:
	return _by_id.has(id)


func effect_count() -> int:
	return effects.size()


## 单位身上挂的全部特效定义（按 abilities 里的顺序；不存在的 id 静默跳过）。
func defs_of(unit) -> Array:
	var out: Array = []
	if unit == null:
		return out
	var v = unit.get("abilities")
	if typeof(v) != TYPE_ARRAY:
		return out
	for id in v:
		var e := get_effect(str(id))
		if not e.is_empty():
			out.append(e)
	return out


## 常驻 / 触发式（trigger != "active"）。
func passives_of(unit) -> Array:
	var out: Array = []
	for e in defs_of(unit):
		if str(e.get("trigger", "")) != TRIGGER_ACTIVE:
			out.append(e)
	return out


## 主动技能（trigger == "active"）。
func actives_of(unit) -> Array:
	var out: Array = []
	for e in defs_of(unit):
		if str(e.get("trigger", "")) == TRIGGER_ACTIVE:
			out.append(e)
	return out


## 某个单位身上有没有指定 trigger 的特效定义。
func effects_with_trigger(unit, trigger: String) -> Array:
	var out: Array = []
	for e in passives_of(unit):
		if str(e.get("trigger", "")) == trigger:
			out.append(e)
	return out


## 属性加成总和。board 必须显式传入（见文件头约束 1）。
func stat_bonus(board, unit, stat: String) -> int:
	if board == null or unit == null:
		return 0
	var total: int = 0
	for line in Board.LINES:
		for src in board.units_in(line):
			for e in passives_of(src):
				# 一条 passive 可以是「主效果 + 追加效果」两段（如「受伤 -2」同时「攻击 +1」）。
				# 追加段里的 stat_mod 也是**常驻光环**，必须在查询里算，不能只在进场时加一次
				# （进场加一次的话，单位被打死复活、被回手再登场都会叠加）。
				var parts: Array = [e]
				var al = e.get("also", [])
				if typeof(al) == TYPE_ARRAY:
					for sub in al:
						parts.append(sub)
				elif typeof(al) == TYPE_DICTIONARY:
					parts.append(al)
				for pe in parts:
					if typeof(pe) != TYPE_DICTIONARY:
						continue
					var pd: Dictionary = pe
					if str(pd.get("kind", "")) != "stat_mod":
						continue
					if str(pd.get("stat", "")) != stat:
						continue
					if not _applies(board, src, pd, unit):
						continue
					total += int(pd.get("value", 0))
	return total


## 减伤总量（reduce_damage）。scope 只有 self，所以不需要 board。
func damage_reduction(unit) -> int:
	if unit == null:
		return 0
	var total: int = 0
	for e in passives_of(unit):
		if str(e.get("kind", "")) != "reduce_damage":
			continue
		total += int(e.get("value", 0))
	return total


## once=true 的特效每个单位一生只有一次。
## 非 once 的特效永远返回 true（调用方不需要先判断 once 字段）。
func can_fire_once(unit, effect: Dictionary) -> bool:
	if unit == null or effect.is_empty():
		return false
	if not bool(effect.get("once", false)):
		return true
	var eid := str(effect.get("id", ""))
	if eid == "":
		return false
	return not unit.has_fired(eid)


func mark_fired_once(unit, effect: Dictionary) -> void:
	if unit == null or effect.is_empty():
		return
	var eid := str(effect.get("id", ""))
	if eid == "":
		return
	if not unit.has_fired(eid):
		unit.fired_effects.append(eid)


## 这条特效（挂载在 src 上）对 target 这个属性查询是否生效。
func _applies(board, src, e: Dictionary, target) -> bool:
	var scope := str(e.get("scope", ""))
	match scope:
		"self":
			return src == target
		"adjacent_friendly":
			if src.owner != target.owner or src == target:
				return false
			# 「相邻」按**图上顺序**判定（KARDS 的战线是紧凑居中的，
			# 屏幕挨着就是相邻），不再看座位下标差。见 Board.are_adjacent()。
			return board.are_adjacent(src, target)
		"all_friendly":
			if src.owner != target.owner:
				return false
			return _condition_ok(board, src, e)
		_:
			return false


## 目前只支持 condition == "self_in_front"（greyhound 的写法）；没写 condition 视为恒真。
func _condition_ok(board, src, e: Dictionary) -> bool:
	var cond := str(e.get("condition", ""))
	if cond == "":
		return true
	if cond == "self_in_front":
		var pos: Array = board.position_of(src)
		return not pos.is_empty() and str(pos[0]) == "front"
	return false
