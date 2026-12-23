extends RefCounted
## battle_skills.gd —— BattleScreen 的「单位 / 总部主动技能查询与释放」子域（自 battle_screen.gd 逐字搬出，行为不变）。
##
## 主动技能：_skill_of / _hq_skill_of 查询、_cast_hq_skill 释放总部技能、_skill_flash 播放技能闪光。
##
## 【接入】battle_screen.gd 的 _ready() 里 `_h_skills = BattleSkills.new(self)` 组合进来；不新增节点、不新增信号。
## 所有状态与节点都经 `screen`（BattleScreen 实例，静态类型为基类 BattleScreenBase）读写；
## 对外入口仍是 BattleScreen 上同名的 thin delegate，`screen.call(...)` / `get("...")` 全部照旧。

const BattleScreenBase := preload("res://src/ui/battle_screen_base.gd")
const BattleViewScript := preload("res://src/core/battle_view.gd")

## 宿主 BattleScreen（由 battle_screen.gd 在 _ready() 里注入）。
var screen: BattleScreenBase


func _init(host: BattleScreenBase) -> void:
	screen = host


## 主动技能：每个单位最多一个，所以不画技能条 —— 直接用**右键拖动**释放。
## 与左键的移动/攻击共用同一套拖拽状态机（见下面「拖拽」一节）。
func _skill_of(unit: Unit) -> Dictionary:
	if screen.battle == null or unit == null:
		return {}
	var skills: Array = screen.battle.active_skills_of(unit)
	if skills.is_empty():
		return {}
	return skills[0]


## 总部的主动技能（形状和单位技能一致，好让拖拽状态机复用）。
## 为什么单独写：总部不在 board 的「单位」遍历里，core 有独立入口 use_hq_active()。
func _hq_skill_of(hq: Unit) -> Dictionary:
	if screen.battle == null or hq == null:
		return {}
	var sheet := screen.battle.snapshot()
	var v := BattleViewScript.of(sheet)
	var ids: Array = v.player_hq_abilities()
	if hq.owner != "player":
		return {}
	for eid in ids:
		var e := screen.battle.effect_engine.get_effect(str(eid))
		if e.is_empty() or str(e.get("trigger", "")) != "active":
			continue
		# 【bug 修复】只认「总部自己的招牌技能」（id 以 hq_ 开头）。
		# 原来这里返回 abilities 列表里**第一个**主动技能 —— 而璃月/纳塔的招牌是
		# 被动（ramp / turn_start），列表里第一个主动技能其实是流派 A 的
		# nat_liyue_a / nat_natlan_a，等于把已经摆在 A 按钮上的技能又给了右键一份，
		# 而且盖住了「这个总部没有主动技能」的事实。
		if not str(eid).begins_with("hq_"):
			continue
		var used: Array = v.active_used_of("player")
		var ready: bool = not used.has(str(eid)) and v.energy() >= int(e.get("cost", 0))
		return {
			"id": str(eid),
			"name": str(e.get("name", eid)),
			"cost": int(e.get("cost", 0)),
			"ready": ready,
			"scope": str(e.get("scope", "")),
			"needs_target": str(e.get("scope", "")) in ["enemy_unit", "friendly_unit", "ally_unit"],
			"desc": str(e.get("desc", "")),
		}
	return {}


func _skill_flash(unit: Unit) -> void:
	if unit == null or screen._fx_layer == null:
		return
	var sheet := screen.battle.snapshot()
	var v := BattleViewScript.of(sheet)
	var p: Vector2 = screen._board_view.call("unit_center", unit, v.lines())
	if p != Vector2.ZERO:
		screen._fx_layer.call("skill", screen._to_fx(p), UiTheme.element_color(str(unit.element)))


func _cast_hq_skill(effect_id: String, target: Unit = null) -> void:
	var before := screen._fx_state()
	var ok := screen.battle.use_hq_active("player", effect_id, target)
	if ok:
		screen._animate(before, screen._fx_state(), target)
		var hq_pos: Vector2 = screen._board_view.call("hq_center", "player_support")
		if hq_pos != Vector2.ZERO:
			screen._fx_layer.call("skill", screen._to_fx(hq_pos), UiTheme.ACCENT)
	screen._refresh()


func _pick_enemy_target() -> Unit:
	# 不直接遍历 battle.board（preflight [9] 禁止 src/ui 碰 board），改问 core。
	for u in screen.battle.units_on_board("enemy"):
		if not u.is_hq:
			return u
	return null
