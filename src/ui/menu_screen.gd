extends Control
## 主菜单界面。关卡列表来自 MainMenu（数据层），按钮状态同样来自它。
##
## 规格：docs/implementation-tasks.md §37.10
## 本文件里不许出现卡名 / 敌人名 —— 一律从数据表读（ui_menu_test 会扫）。

var _menu = null
var _settings = null


func _ready() -> void:
	theme = UiTheme.make_theme()
	_menu = load("res://src/ui/main_menu.gd").new()
	_settings = load("res://src/ui/settings.gd").new()
	_settings.call("load")
	_build()


func _build() -> void:
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = UiTheme.BG
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	var title := UiTheme.label(UiText.t("game_title"), UiTheme.FONT_XXL, UiTheme.TEXT)
	title.position = Vector2(80, 70)
	add_child(title)

	var sub := UiTheme.label(UiText.t("menu_subtitle"), UiTheme.FONT_MD, UiTheme.TEXT_DIM)
	sub.position = Vector2(80, 118)
	add_child(sub)

	# ---- 左：关卡列表
	var list_panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = UiTheme.PANEL
	sb.set_corner_radius_all(10)
	sb.set_border_width_all(1)
	sb.border_color = UiTheme.LINE
	sb.set_content_margin_all(16)
	list_panel.add_theme_stylebox_override("panel", sb)
	list_panel.position = Vector2(80, 170)
	list_panel.size = Vector2(560, 400)
	add_child(list_panel)

	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 10)
	list_panel.add_child(lv)

	var lv_title := UiTheme.label(UiText.t("menu_levels"), UiTheme.FONT_LG, UiTheme.ACCENT)
	lv.add_child(lv_title)

	var entries: Array = _menu.call("level_entries")
	for i in range(entries.size()):
		var e: Dictionary = entries[i]
		var b := Button.new()
		b.text = "  %s     HP %d     ATK %d" % [
			str(e.get("display_name", "")), int(e.get("hp", 0)), int(e.get("attack", 0))]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(0, 52)
		var idx: int = i
		b.pressed.connect(func() -> void: _start(idx))
		lv.add_child(b)

	# ---- 右：按钮
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	col.position = Vector2(700, 190)
	col.size = Vector2(320, 380)
	add_child(col)

	var states: Dictionary = _menu.call("button_states")

	var ng := Button.new()
	ng.text = UiText.t("menu_new_game")
	ng.custom_minimum_size = Vector2(320, 56)
	ng.disabled = not bool(states.get("new_game", true))
	ng.pressed.connect(func() -> void: _start(0))
	col.add_child(ng)

	var cont := Button.new()
	cont.text = UiText.t("menu_continue")
	cont.custom_minimum_size = Vector2(320, 56)
	cont.disabled = not bool(states.get("continue", false))
	cont.pressed.connect(_on_continue)
	col.add_child(cont)

	var sg := Button.new()
	sg.text = UiText.t("menu_settings")
	sg.custom_minimum_size = Vector2(320, 56)
	sg.disabled = not bool(states.get("settings", true))
	sg.pressed.connect(func() -> void:
		get_tree().change_scene_to_file("res://scenes/settings.tscn"))
	col.add_child(sg)

	var q := Button.new()
	q.text = UiText.t("menu_quit")
	q.custom_minimum_size = Vector2(320, 56)
	q.disabled = not bool(states.get("quit", true))
	q.pressed.connect(func() -> void: get_tree().quit())
	col.add_child(q)


func _start(level_index: int) -> void:
	# 关卡选择目前只影响敌人名（战斗内统一用训练假人数据），先把选择传进场景
	var entries: Array = _menu.call("level_entries")
	if level_index >= 0 and level_index < entries.size():
		GameState.selected_level = int(level_index)
	get_tree().change_scene_to_file("res://scenes/battle.tscn")


func _on_continue() -> void:
	# 存档恢复的是局面快照；M4 先按「重开一局」处理，读取进度走同一入口。
	get_tree().change_scene_to_file("res://scenes/battle.tscn")
