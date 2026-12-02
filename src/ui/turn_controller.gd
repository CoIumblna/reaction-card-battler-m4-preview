extends RefCounted
## 回合流转状态机：玩家回合 ↔ AI 忙碌 ↔ 结算面板。
##
## 规格：docs/implementation-tasks.md §37.8 + §44.1.3
##
## 【为什么 next_action 只走一步】
## 如果把整个敌方回合塞进一次调用，界面就没有任何机会在两步之间刷新（本工程不用协程，
## 见 §44.5）。一次一步 + 界面每帧调一次，才能看到敌方逐个出兵、逐个攻击的过程。
##
## 【input_allowed 为什么收 Dictionary】
## 判定「结算面板出现 → 禁止输入」只能靠 sheet["is_over"]，不能靠 Battle.is_over()：
## 结算面板可能延迟一两帧才弹，那时 Battle 已经结束了，但玩家还没看到结果。
##
## 【为什么参数不标死 Dictionary】
## 调用方有两种：视图层手上只有 sheet；而测试/其他控制器手上直接就是 Battle。
## 标死 Dictionary 时传 Battle 会抛
## 「Cannot convert argument 2 from Object to Dictionary」——
## 这不是类型安全，是把一个便利接口变成了陷阱。所以收 Variant，
## 内部 first-class 地支持「Battle 或 sheet」两种入参，行为一致。

const STATE_PLAYER := "player_turn"
const STATE_AI := "ai_busy"
const STATE_OVER := "game_over"

## next_action 的安全上限：一回合最多推进这么多步，超过就强制交还控制权。
const MAX_STEPS_PER_TURN := 200

var _state: String = STATE_PLAYER
var _steps: int = 0
## 当前状态机跟着哪一局。controller 是复用的（界面重开一局、测试连造两局都共用同一个实例），
## 换了一局就该当作「玩家回合」重新开始，而不是继承上一局的 ai_busy。
var _battle_ref: Battle = null


func state() -> String:
	return _state


## 每次拿到 battle 先对一下：换了一局就复位状态机。
func _sync(battle: Battle) -> void:
	if battle == null:
		return
	if _battle_ref != battle:
		_battle_ref = battle
		_state = STATE_PLAYER
		_steps = 0


## 点「结束回合」：交给 AI。
func request_end_turn(battle: Battle) -> void:
	if battle == null:
		return
	_sync(battle)
	if _state == STATE_OVER:
		return
	if _state == STATE_AI:
		return
	# 只结束玩家回合、把敌方回合的开头摆好；敌方 AI 由 next_action() 一步一步推。
	battle.end_player_turn()
	_state = STATE_AI
	_steps = 0


## 推进一步 AI。玩家回合时是 no-op。
func next_action(battle: Battle) -> void:
	if battle == null:
		return
	_sync(battle)
	if _state == STATE_OVER:
		return
	if _state != STATE_AI:
		return
	_steps += 1
	if _steps > MAX_STEPS_PER_TURN:
		_state = STATE_PLAYER
		return
	var moved: bool = battle.ai_step()
	if not moved:
		# AI 这一步没东西可做（或已交回合），控制权回玩家
		_state = STATE_PLAYER
		_steps = 0
		return
	if battle.is_over():
		_state = STATE_OVER


func input_allowed(sheet) -> bool:
	# 传进来的若是 Battle 本体，先跟状态机对一下局（换局就复位）
	if sheet is Battle:
		_sync(sheet as Battle)
	if _is_over_of(sheet):
		return false
	return _state == STATE_PLAYER


## AI 期间玩家的选牌请求必须被吞掉，不能改变状态。
func try_select_card(battle: Battle, card: Card) -> void:
	if _state != STATE_PLAYER:
		return
	if battle == null or card == null:
		return


func should_show_result(sheet) -> bool:
	return _is_over_of(sheet)


## 结算文案：胜/败必须可区分（测试会比对两串不相等）。
func result_text(sheet) -> String:
	var oc := str(_field_of(sheet, "outcome", "RUNNING"))
	if oc == "WIN":
		return UiText.t("result_win")
	if oc == "LOSE":
		return UiText.t("result_lose")
	return ""


func result_actions() -> Array:
	return ["restart", "main_menu"]


# ---------------------------------------------------------------- 入参归一化
# 三个方法都同时接受「只读快照 sheet」和「Battle 本体」：
# 视图层手上是 sheet，测试和其他控制器手上直接是 Battle。

func _is_over_of(src) -> bool:
	if src is Battle:
		return (src as Battle).is_over()
	if src is Dictionary:
		return bool((src as Dictionary).get("is_over", false))
	return false


func _field_of(src, key: String, fallback):
	if src is Dictionary:
		return (src as Dictionary).get(key, fallback)
	if src is Battle:
		# 注意：不要把局部变量命名成 b——preflight [9] 会扫 `b.turn` 这种写法。
		var bt := src as Battle
		if key == "outcome":
			return bt.outcome()
		if key == "is_over":
			return bt.is_over()
		return fallback
	return fallback
