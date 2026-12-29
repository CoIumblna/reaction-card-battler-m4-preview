extends "res://src/ui/fx_order.gd"
## 演出层对外门面（第二十六轮拆分后）。
##
## 原 5013 行的单文件按内聚子域拆成继承链（不新增 class_name，全部用 preload/extends 路径）：
##   fx_base.gd    extends Control —— 常量、共享状态（_enabled / _stage / emit_count）、舞台机制、
##                 粒子贴图缓存、通用绘制工具（_bar/_stroke/_ring/_disc/_pill/_poly/_flash 等）
##   fx_deploy.gd  —— deploy_nation + 七国 _deploy_*
##   fx_attack.gd  —— attack_style + _atk_* + _fx_* + attack_signature/_sig_*、_glow_*、国家查表、
##                 warm_up，以及依赖这些工具的 damage/stat_change/heal/shield_break/shield/attack/
##                 death/attach/skill/card_draw
##   fx_effects.gd —— banner/card_fly/card_drop/move_trail/reaction/special_damage/combo/hq_hit/
##                 element_burst/damage_preview/clear_damage_previews 等其余通用对外演出
##   fx_order.gd   —— order_fx + _order_* / _overlay_*
##   fx_layer.gd   —— 本文件：只保留同名同签名的 thin delegate（super 转发），实现全在父链上。
##
## 继承链让 self 仍是同一个 Control 实例：create_tween()/add_child()/_host()/_stage 等
## 引擎与共享状态语义完全不变，节点命名、层级、时长、颜色、偏移与拆分前逐字等价。
##
## 铁律不变：动画只是事后演出；这里不读任何 core 字段，也不回调任何战斗逻辑 —— 纯展示。
## 所有函数立刻返回，Tween 由 Godot 自己驱动，播完自己 queue_free，绝不 await。


# ================================================================ 生命周期 / 开关 / 清场

## 预热：把三张粒子图 + 径向渐变一次性备好，并把粒子的着色器先编译一次。
func warm_up() -> void:
	super.warm_up()


func set_enabled(on: bool) -> void:
	super.set_enabled(on)


## 强制清场：把这层里所有演出节点立刻摘掉并释放，同时作废临时舞台引用。
func clear_all_fx() -> void:
	super.clear_all_fx()


func is_enabled() -> bool:
	return super.is_enabled()


# ================================================================ 基础反馈

## 回合横幅：整条滑入 → 停 → 淡出。text 由调用方查 UiText。
func banner(text: String, color: Color) -> void:
	super.banner(text, color)


## 受到伤害：飘红字 + 双层冲击环 + 命中闪 + 定向火花。amount<=0 时只闪一下环。
func damage(pos: Vector2, amount: int, color: Color = Color(1, 0.42, 0.34)) -> void:
	super.damage(pos, amount, color)


func stat_change(pos: Vector2, delta: int) -> void:
	super.stat_change(pos, delta)


func heal(pos: Vector2, amount: int) -> void:
	super.heal(pos, amount)


func shield_break(pos: Vector2, amount: int) -> void:
	super.shield_break(pos, amount)


func shield(pos: Vector2, amount: int) -> void:
	super.shield(pos, amount)


func attack(from: Vector2, to: Vector2, color: Color) -> void:
	super.attack(from, to, color)


func card_fly(from: Vector2, to: Vector2, color: Color) -> void:
	super.card_fly(from, to, color)


func card_drop(to: Vector2, color: Color) -> void:
	super.card_drop(to, color)


func move_trail(from: Vector2, to: Vector2) -> void:
	super.move_trail(from, to)


func reaction(pos: Vector2, name: String, color: Color) -> void:
	super.reaction(pos, name, color)


func death(pos: Vector2) -> void:
	super.death(pos)


func attach(pos: Vector2, color: Color) -> void:
	super.attach(pos, color)


func skill(pos: Vector2, color: Color) -> void:
	super.skill(pos, color)


# ================================================================ 国家部署

## 带国家特色的部署演出：一条「指向性指令」从 from 射向 to，落点按七国各有一套视觉。
func deploy_nation(from: Vector2, to: Vector2, nation_id: String, color: Color,
		land_delay: float = 0.0) -> void:
	super.deploy_nation(from, to, nation_id, color, land_delay)


# ================================================================ 其它表现力增强

## 致命一击：白闪 → 双层大环 → 放射裂纹 → 大粒子 → 大号红字（文案读 UiText 的 fx_crit_fmt：暴击/CRIT）。
func special_damage(pos: Vector2, amount: int, color: Color = Color(1.0, 0.28, 0.20)) -> void:
	super.special_damage(pos, amount, color)


func combo(pos: Vector2, count: int) -> void:
	super.combo(pos, count)


func hq_hit(pos: Vector2, color: Color = Color(1.0, 0.30, 0.22)) -> void:
	super.hq_hit(pos, color)


func card_draw(from: Vector2, to: Vector2, color: Color) -> void:
	super.card_draw(from, to, color)


# ================================================================ 攻击风格 / 角色彩蛋 / 指令卡 / 元素

## 单位攻击演出：按「风格 key」播不同的攻击表现。style: slash / thrust / blunt / arrow / magic / claw / fist。
func attack_style(from: Vector2, to: Vector2, style: String, color: Color,
		caster_id: String = "") -> void:
	super.attack_style(from, to, style, color, caster_id)


## 角色专属攻击彩蛋（SIGNATURES 表；不在表里的角色直接空转）。
func attack_signature(at: Vector2, dir: Vector2, caster_id: String, color: Color) -> void:
	super.attack_signature(at, dir, caster_id, color)


## 特色指令卡释放特效。rect 是效果影响区域的屏幕矩形。
func order_fx(rect: Rect2, kind: String, color: Color) -> void:
	super.order_fx(rect, kind, color)


## 元素图标迸发：从 at 撒出 n 个指定元素的小道具，随机方向/速度外扬并淡出。
func element_burst(at: Vector2, element: String, count: int = 10) -> void:
	super.element_burst(at, element, count)


# ================================================================ 悬停伤害预览（A7）

## 在 pos 处显示一个伤害预览徽标。
func damage_preview(pos: Vector2, amount: int, lethal: bool = false, from_side: bool = false) -> void:
	super.damage_preview(pos, amount, lethal, from_side)


## 清除所有伤害预览徽标（递归 + 认 meta）。
func clear_damage_previews() -> void:
	super.clear_damage_previews()
