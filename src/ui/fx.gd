extends RefCounted
## 动画开关 + 触发入口。所有 play_* 一律**同步返回 bool**，不是协程。
##
## 规格：docs/implementation-tasks.md §37.9
##
## 【为什么不是协程】
## 测试以 `extends SceneTree` 跑，主循环不推进；只要这里出现 `await`，调用方就会永远挂住，
## run_tests.bat 会判 [HUNG]。而动画本身是否需要播、能不能播，完全可以在调用时就决定，
## 真正的 Tween 由视图层（fx_layer.gd）在拿到 true 之后自己挂。
##
## 【为什么不在 core 里出现】
## ui_fx_test 会读 src/core/battle.gd 源码并断言不含 "fx.gd" / "Fx."。
## 动画绝不能反过来影响战斗结算。

var fx_enabled: bool = true
var _busy: bool = false


func set_enabled(enabled: bool) -> void:
	fx_enabled = enabled
	if not enabled:
		# 关掉时立刻结束「忙碌」，否则界面会永远等一个不会来的回调
		_busy = false


func is_enabled() -> bool:
	return fx_enabled


## 是否有动画正在播（防重入闸门）。
func busy() -> bool:
	return _busy


func play_damage(node, from_pos: Vector2, to_pos: Vector2, amount: int) -> bool:
	return _begin(node, "damage", from_pos, to_pos, amount)


func play_attack(node, from_pos: Vector2, to_pos: Vector2, amount: int) -> bool:
	return _begin(node, "attack", from_pos, to_pos, amount)


func play_card_fly(node, from_pos: Vector2, to_pos: Vector2, amount: int) -> bool:
	return _begin(node, "card_fly", from_pos, to_pos, amount)


## ---- 增强特效入口（全部同步返回 bool，开关关闭时一律 false） ----

## 国家特色部署演出：node 为 fx_layer，nation_id 为七国 id，color 用 ui_text 色或元素色兜底。
## amount 参数不参与视觉（保留第 4 参以统一批量派发签名）。
## 部署下落动画（KARDS 手感）。同步返回 bool，关动画 false。
func play_card_drop(node, to_pos: Vector2, color: Color) -> bool:
	_last_kind = "card_drop"
	if node == null or not fx_enabled:
		_last_text = ""
		return false
	node.call("card_drop", to_pos, color)
	_last_text = "card_drop"
	return true


func play_deploy_nation(node, from_pos: Vector2, to_pos: Vector2,
		nation_id: String, color: Color) -> bool:
	if not fx_enabled:
		return false
	_last_kind = "deploy_nation"
	_last_text = nation_id
	_busy = true
	return true


## 致命一击：amount 为暴击伤害，node 为 fx_layer。
func play_special_damage(node, from_pos: Vector2, to_pos: Vector2, amount: int) -> bool:
	return _begin(node, "special_damage", to_pos, to_pos, amount)


## 连击：amount 为连击数。
func play_combo(node, from_pos: Vector2, to_pos: Vector2, amount: int) -> bool:
	return _begin(node, "combo", to_pos, to_pos, amount)


## 总部受击：amount 为受到的伤害，可忽略。
func play_hq_hit(node, from_pos: Vector2, to_pos: Vector2, amount: int) -> bool:
	return _begin(node, "hq_hit", to_pos, to_pos, amount)


## 抽牌：from_pos 为牌库区，to_pos 为手牌区。
func play_card_draw(node, from_pos: Vector2, to_pos: Vector2, amount: int) -> bool:
	return _begin(node, "card_draw", from_pos, to_pos, amount)


## 回合横幅只用到文案；多出来的三个参数是为了让调用方统一按
## 「(node, from, to, amount)」的形式批量派发，不写分支。
## text 故意不标 String：批量调用时会传 null，标了类型会抛转换错误。
func play_turn_banner(text, _from_pos: Vector2 = Vector2.ZERO,
		_to_pos: Vector2 = Vector2.ZERO, _amount: int = 0) -> bool:
	if not fx_enabled:
		return false
	_busy = true
	_last_kind = "turn_banner"
	_last_text = "" if text == null else str(text)
	return true


## 视图层播完调一次，解除闸门。
func finish() -> void:
	_busy = false


var _last_kind: String = ""
var _last_text: String = ""


func last_kind() -> String:
	return _last_kind


func last_text() -> String:
	return _last_text


func _begin(node, kind: String, from_pos: Vector2, to_pos: Vector2, amount: int) -> bool:
	if not fx_enabled:
		return false
	_last_kind = kind
	_last_text = str(amount)
	_busy = true
	return true
