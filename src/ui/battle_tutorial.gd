extends RefCounted
## battle_tutorial.gd —— BattleScreen 的「G10 新手引导覆盖层」子域（自 battle_screen.gd 逐字搬出，行为不变）。
##
## G10 新手引导：3 步弹窗（TUTORIAL_STEPS、_build_tutorial_layer、_show_tutorial_step、_tutorial_next、_finish_tutorial）。
## 仅在窗口版且 settings.tutorial_done=false 时出现；headless / --demo 跳过。
##
## 【接入】battle_screen.gd 的 _ready() 里 `_h_tutorial = BattleTutorial.new(self)` 组合进来；不新增节点、不新增信号。
## 所有状态与节点都经 `screen`（BattleScreen 实例，静态类型为基类 BattleScreenBase）读写；
## 对外入口仍是 BattleScreen 上同名的 thin delegate，`screen.call(...)` / `get("...")` 全部照旧。

const BattleScreenBase := preload("res://src/ui/battle_screen_base.gd")

## 宿主 BattleScreen（由 battle_screen.gd 在 _ready() 里注入）。
var screen: BattleScreenBase


func _init(host: BattleScreenBase) -> void:
	screen = host


# ================================================================ G10 新手引导

const TUTORIAL_STEPS: Array[String] = ["tutorial_step1", "tutorial_step2", "tutorial_step3"]

## 首次开局弹 3 步提示。headless（测试 / 工具）与 --demo 都跳过：
## 测试是直接调回调不是点鼠标，但多一层覆盖在所有节点上的遮罩没有意义，还会误导。
func _maybe_show_tutorial() -> void:
	if DisplayServer.get_name() == "headless":
		return
	if screen._demo:
		return
	# 【玩法教学】教学关有自己的「教学面板」（battle_lesson.gd），不再叠 G10 新手引导弹窗。
	if GameState.tutorial_deck != "":
		return
	var sg = load("res://src/ui/settings.gd").new()
	sg.call("load")
	if bool(sg.get("tutorial_done")):
		return
	screen._tutorial_step = 0
	screen._build_tutorial_layer()
	screen._show_tutorial_step()


func _build_tutorial_layer() -> void:
	screen._tutorial_layer = Control.new()
	screen._tutorial_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	screen._tutorial_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	screen._tutorial_layer.z_index = 90
	screen.add_child(screen._tutorial_layer)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0, 0, 0, 0.55)
	screen._tutorial_layer.add_child(dim)

	var box := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = UiTheme.PANEL
	sb.set_corner_radius_all(12)
	sb.set_border_width_all(2)
	sb.border_color = UiTheme.ACCENT
	sb.set_content_margin_all(24)
	box.add_theme_stylebox_override("panel", sb)
	box.position = Vector2(300, 240)
	box.custom_minimum_size = Vector2(680, 260)
	box.pivot_offset = Vector2(340, 130)
	box.scale = Vector2(0.90, 0.90)
	screen._tutorial_layer.add_child(box)
	var tw := screen.create_tween()
	tw.tween_property(box, "scale", Vector2.ONE, 0.26).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	box.add_child(col)

	var head := HBoxContainer.new()
	col.add_child(head)
	var title := UiTheme.label(screen.U("tutorial_title"), UiTheme.FONT_XL, UiTheme.ACCENT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	screen._tutorial_num = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	head.add_child(screen._tutorial_num)

	screen._tutorial_text = UiTheme.label("", UiTheme.FONT_MD, UiTheme.TEXT)
	screen._tutorial_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	screen._tutorial_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	screen._tutorial_text.custom_minimum_size = Vector2(620, 90)
	col.add_child(screen._tutorial_text)

	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 12)
	btns.alignment = BoxContainer.ALIGNMENT_END
	col.add_child(btns)

	var skip := Button.new()
	skip.text = screen.U("tutorial_skip")
	skip.pressed.connect(screen._finish_tutorial)
	btns.add_child(skip)

	var nxt := Button.new()
	nxt.name = "TutorialNext"
	nxt.text = screen.U("tutorial_next")
	nxt.pressed.connect(screen._tutorial_next)
	btns.add_child(nxt)


func _show_tutorial_step() -> void:
	if screen._tutorial_text == null or not is_instance_valid(screen._tutorial_text):
		return
	var total := TUTORIAL_STEPS.size()
	screen._tutorial_text.text = screen.U(TUTORIAL_STEPS[screen._tutorial_step])
	screen._tutorial_num.text = UiText.tf("tutorial_progress", [screen._tutorial_step + 1, total])
	var nxt := screen._tutorial_layer.find_child("TutorialNext", true, false) as Button
	if nxt != null:
		nxt.text = screen.U("tutorial_next") if screen._tutorial_step < total - 1 else screen.U("tutorial_start")


func _tutorial_next() -> void:
	screen._tutorial_step += 1
	if screen._tutorial_step >= TUTORIAL_STEPS.size():
		screen._finish_tutorial()
		return
	screen._show_tutorial_step()


## 结束（点完最后一步 / 点跳过）：记到 settings.cfg，本机以后不再弹。
func _finish_tutorial() -> void:
	var sg = load("res://src/ui/settings.gd").new()
	sg.call("load")
	sg.call("set_tutorial_done", true)
	sg.call("save")
	if screen._tutorial_layer != null and is_instance_valid(screen._tutorial_layer):
		screen._tutorial_layer.queue_free()
	screen._tutorial_layer = null
	screen._tutorial_text = null
	screen._tutorial_num = null
