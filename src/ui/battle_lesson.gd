extends RefCounted
## battle_lesson.gd —— BattleScreen 的「牌组玩法教学」子域（RefCounted helper，组合进 BattleScreen）。
##
## 数据：data/tables/deck_tutorials.json（每套牌组一节：TutorialState）。
## 进度：TutorialState（user://tutorial_progress.json）。
## 呈现：右侧信息栏（战报面板下方）一块常驻面板 —— 标题 / 第 i/N 步 / 当前步骤文字 /
##       步骤进度点 / 下一步预览 / 「跳过教学」按钮。**不遮挡棋盘、不阻塞输入**，
##       玩家照常拖牌/点牌，文字与操作并行；做对了动作 current step 自动打勾进入下一步。
##
## 步骤自动推进靠两类来源：
##   1) note(kind)：battle_screen 在玩家动作落地后调（play_unit / play_order / play_field /
##      move / attack / end_turn / mulligan）—— screen 的 thin delegate 里各加一行调用；
##   2) observe(sheet)：每次 _refresh() 调一次，只看「胜负」——is_over + outcome == "WIN"
##      且当前步的 check == "win" → 记通关（TutorialState.mark_cleared）。
##   约定：check == "any" 接受任何 note；check == "win" 只由 observe 判。
##
## 失败不记通关；面板给出「本局失败」提示，玩家点结算里的「再来一局」重试。

const BattleScreenBase := preload("res://src/ui/battle_screen_base.gd")

## 面板位置：右侧信息栏（LOG_X=1012 / LOG_W=252）在 hint 之下、手牌区之上。
const PANEL_POS := Vector2(1012.0, 272.0)
const PANEL_W := 252.0

var screen: BattleScreenBase

var lesson: Dictionary = {}
var steps: Array = []
var index: int = 0
var active: bool = false
var done: bool = false

var _panel: PanelContainer = null
var _title: Label = null
var _count: Label = null
var _text: Label = null
var _dots: Label = null
var _next: Label = null
var _skip_btn: Button = null


func _init(host: BattleScreenBase) -> void:
	screen = host


# ================================================================ 生命周期

## 开一局时调：lesson_dict 非空则起面板并从第 0 步开始；空字典 = 关掉教学（普通对局）。
func start(lesson_dict: Dictionary) -> void:
	lesson = lesson_dict
	steps = []
	for s in lesson.get("steps", []):
		if typeof(s) == TYPE_DICTIONARY:
			steps.append(s)
	index = 0
	done = false
	active = not steps.is_empty()
	_clear_panel()
	if active:
		_build()
		_update()


## 普通对局 / 离开教学：拆面板、清状态。
func stop() -> void:
	active = false
	done = false
	lesson = {}
	steps = []
	index = 0
	_clear_panel()


func _clear_panel() -> void:
	if _panel != null and is_instance_valid(_panel):
		_panel.queue_free()
	_panel = null
	_title = null
	_count = null
	_text = null
	_dots = null
	_next = null
	_skip_btn = null


# ================================================================ 玩家动作 → 步骤推进

## 玩家完成了一个动作（battle_screen 的 _play / _move / _attack / _on_end_turn / _on_mulligan 里调）。
func note(kind: String) -> void:
	if not active or done or steps.is_empty():
		return
	if index < 0 or index >= steps.size():
		return
	var check := str(steps[index].get("check", "any"))
	if check == "win":
		return                    # 胜负由 observe() 判
	if check == "any" or check == kind:
		_advance()


## 每次 _refresh() 末尾调：只看胜负（win 步）与失败提示。
func observe(sheet: Dictionary) -> void:
	if not active:
		return
	if bool(sheet.get("is_over", false)):
		var outcome := str(sheet.get("outcome", ""))
		if outcome == "WIN":
			if not done:
				# 没走完前面的步骤也把「通关」算上（玩家可能不按教学提示自己打赢了）
				index = steps.size()
				_finish()
		else:
			if _text != null and _text.text != UiText.t("lesson_lost"):
				_text.text = UiText.t("lesson_lost")
				_text.modulate = UiTheme.TEXT_DIM
		return
	# 回合推进兜底：check == "turn_n" 之类的扩展留空（当前数据集不用）。


func _advance() -> void:
	index += 1
	if index >= steps.size():
		_finish()
	else:
		_update()


func _finish() -> void:
	if done:
		return
	done = true
	active = false
	if not lesson.is_empty():
		TutorialState.mark_cleared(str(lesson.get("id", "")))
	if _count != null:
		_count.text = UiText.t("lesson_done")
	if _next != null:
		_next.text = ""
	if _dots != null:
		_dots.text = _dots_text()


# ================================================================ 面板

func _build() -> void:
	_panel = PanelContainer.new()
	_panel.position = PANEL_POS
	_panel.custom_minimum_size = Vector2(PANEL_W, 0.0)
	_panel.z_index = 61
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.add_theme_stylebox_override("panel", UiTheme.paper_box())
	screen.add_child(_panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	_panel.add_child(v)

	_title = UiTheme.label("", UiTheme.FONT_MD, UiTheme.ACCENT)
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_title.custom_minimum_size = Vector2(PANEL_W - 24.0, 0.0)
	v.add_child(_title)

	_count = UiTheme.label("", 12, UiTheme.TEXT_DIM)
	v.add_child(_count)

	_text = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT)
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.custom_minimum_size = Vector2(PANEL_W - 24.0, 0.0)
	v.add_child(_text)

	_dots = UiTheme.label("", 12, UiTheme.TEXT_DIM)
	v.add_child(_dots)

	_next = UiTheme.label("", 11, UiTheme.TEXT_DIM)
	_next.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_next.custom_minimum_size = Vector2(PANEL_W - 24.0, 0.0)
	v.add_child(_next)

	_skip_btn = Button.new()
	_skip_btn.text = UiText.t("lesson_skip")
	_skip_btn.custom_minimum_size = Vector2(0.0, 22.0)
	_skip_btn.add_theme_font_size_override("font_size", 11)
	_skip_btn.pressed.connect(_on_skip)
	v.add_child(_skip_btn)


func _update() -> void:
	if _panel == null:
		return
	_title.text = TutorialState.localized(lesson, "title")
	var n: int = steps.size()
	_count.text = UiText.tf("lesson_step_fmt", [index + 1, n]) if n > 0 else ""
	if index >= 0 and index < n:
		_text.text = TutorialState.step_text(steps[index])
		_text.modulate = Color(1, 1, 1, 1)
	if index + 1 < n:
		_next.text = UiText.tf("lesson_next_fmt", [TutorialState.step_text(steps[index + 1])])
	else:
		_next.text = ""
	_dots.text = _dots_text()


func _dots_text() -> String:
	var out := ""
	for i in range(steps.size()):
		var mark := "●" if i <= index else "○"
		out += mark
	return out


func _on_skip() -> void:
	active = false
	done = false
	lesson = {}
	steps = []
	_clear_panel()
	GameState.tutorial_deck = ""
	screen.get_tree().change_scene_to_file("res://scenes/tutorials.tscn")
