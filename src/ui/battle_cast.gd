extends RefCounted
## battle_cast.gd —— BattleScreen 的「指令卡展示窗（右侧竖卡 + 入场/退场 tween）」子域（自 battle_screen.gd 逐字搬出，行为不变）。
##
## 指令卡展示窗：弃牌堆增量检测（_check_cast）、_show_cast 与入场/退场 tween。
## 节点仍是 _build 里建好的 _cast_panel 等，本类只改它们的属性。
##
## 【接入】battle_screen.gd 的 _ready() 里 `_h_cast = BattleCast.new(self)` 组合进来；不新增节点、不新增信号。
## 所有状态与节点都经 `screen`（BattleScreen 实例，静态类型为基类 BattleScreenBase）读写；
## 对外入口仍是 BattleScreen 上同名的 thin delegate，`screen.call(...)` / `get("...")` 全部照旧。

const BattleScreenBase := preload("res://src/ui/battle_screen_base.gd")

## 宿主 BattleScreen（由 battle_screen.gd 在 _ready() 里注入）。
var screen: BattleScreenBase


func _init(host: BattleScreenBase) -> void:
	screen = host


## 有人打出指令卡 → 在左侧竖起来展示（双方都算）。
## 判据用弃牌堆增量：指令卡打完一定进弃牌堆，而这条路径对玩家/AI 完全一致，
## 不用在 core 里埋任何回调，也不破坏分层。
func _check_cast(sheet: Dictionary) -> void:
	var pc: Array = sheet.get("discard_cards", [])
	var ec: Array = sheet.get("enemy_discard_cards", [])
	if screen._last_p_discard < 0:
		screen._last_p_discard = pc.size()
	if screen._last_e_discard < 0:
		screen._last_e_discard = ec.size()
	var shown: Card = null
	var side: String = ""
	if pc.size() > screen._last_p_discard:
		shown = pc[pc.size() - 1]
		side = "player"
	if ec.size() > screen._last_e_discard:
		shown = ec[ec.size() - 1]
		side = "enemy"
	screen._last_p_discard = pc.size()
	screen._last_e_discard = ec.size()
	if shown == null or screen._cast_panel == null:
		return
	if str(shown.type) != "order":
		return
	screen._show_cast(shown, side)


## 把一张指令卡竖到左侧展示 CAST_SECONDS 秒。
func _show_cast(card: Card, side: String = "") -> void:
	if screen._cast_panel == null or card == null:
		return
	screen._cast_card.call("set_card", {
		"id": card.id, "name": card.display_name, "type": card.type,
		"cost": card.cost, "element": card.element, "attack": card.attack,
		"defense": card.defense, "keywords": card.keywords,
		"unit_class": card.unit_class, "kind": card.kind, "power": card.power,
		"target": card.target, "count": 1, "desc": card.desc,
		"abilities": card.abilities, "operation_cost": card.operation_cost,
	})
	screen._cast_title.text = str(card.display_name)
	screen._cast_side.text = screen.U("cast_by_enemy") if side == "enemy" else screen.U("cast_by_player")
	var csb := StyleBoxFlat.new()
	csb.bg_color = Color(0.55, 0.16, 0.14, 0.95) if side == "enemy" else Color(0.14, 0.38, 0.55, 0.95)
	csb.set_corner_radius_all(3)
	screen._cast_side.add_theme_stylebox_override("normal", csb)
	screen._cast_text.text = str(card.desc)
	screen._cast_panel.visible = true
	screen._cast_timer = screen.CAST_SECONDS
	screen._animate_cast_in()


## 【A3 指令卡过渡】打出指令时不再「瞬现瞬消」。
## 用户原话：「打出的指令卡应该有一个过渡动画，不要瞬间出现又瞬间消失」。
## 入场：从左侧屏幕外滑入 + 淡入（KARDS 那种「牌从手里甩到侧边」的观感）。
## 出场：淡出 + 轻微左移。两段都用 Tween，不阻塞任何逻辑（规范禁 await）。
func _animate_cast_in() -> void:
	if screen._cast_panel == null:
		return
	var home_x := screen.CAST_X
	screen._cast_panel.position = Vector2(home_x - 46.0, screen.CAST_Y)
	screen._cast_panel.modulate = Color(1, 1, 1, 0.0)
	screen._cast_panel.pivot_offset = Vector2(screen.CAST_W * 0.5, screen.CAST_H * 0.5)
	screen._cast_panel.scale = Vector2(0.94, 0.94)
	var tw := screen.create_tween()
	tw.set_parallel(true)
	tw.tween_property(screen._cast_panel, "position:x", home_x, 0.20).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(screen._cast_panel, "modulate:a", 1.0, 0.16)
	tw.tween_property(screen._cast_panel, "scale", Vector2.ONE, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _animate_cast_out() -> void:
	if screen._cast_panel == null:
		return
	var tw := screen.create_tween()
	tw.set_parallel(true)
	tw.tween_property(screen._cast_panel, "modulate:a", 0.0, 0.22)
	tw.tween_property(screen._cast_panel, "position:x", screen.CAST_X - 30.0, 0.22)
	tw.chain().tween_callback(func() -> void:
		if screen._cast_panel != null:
			screen._cast_panel.visible = false
			screen._cast_panel.position = Vector2(screen.CAST_X, screen.CAST_Y)
			screen._cast_panel.modulate = Color(1, 1, 1, 1)
			screen._cast_panel.scale = Vector2.ONE)
