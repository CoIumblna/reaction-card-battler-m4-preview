extends Control
## 玩法教学界面：15 套牌组各一节教学关卡（数据：data/tables/deck_tutorials.json）。
##
## 进战斗：GameState.tutorial_deck = 本节牌组路径 → change_scene_to_file(battle.tscn)；
##          battle_screen 用这套牌组、按 lesson.enemy 取 enemies.json 里的对手；
##          战斗内右侧「教学面板」由 src/ui/battle_lesson.gd 渲染，步骤自动推进；
##          打赢后 battle_lesson 调 TutorialState.mark_cleared(lesson.id) 落盘（user://tutorial_progress.json）。
##
## 界面代码搭建（不走编辑器 .tscn）：列表是数据驱动的动态节点，scenes/tutorials.tscn
## 只是一个挂了本脚本的空 Control 根（与 story.tscn / battle.tscn 同一套路）。

const BATTLE_SCENE := "res://scenes/battle.tscn"
const MENU_SCENE := "res://scenes/main_menu.tscn"

var _lessons: Array = []
var _selected: int = 0
var _lesson_btns: Array = []

var _progress: Label
var _title: Label
var _enemy_line: Label
var _summary: Label
var _state_line: Label
var _steps_box: VBoxContainer
var _start_btn: Button


func _ready() -> void:
	theme = UiTheme.make_theme()
	_lessons = TutorialState.lessons()
	_build()
	_refresh_list()
	var pick := 0
	var nx: Dictionary = TutorialState.next_lesson()
	if not nx.is_empty():
		for i in range(_lessons.size()):
			if str(_lessons[i].get("id", "")) == str(nx.get("id", "")):
				pick = i
				break
	_select(pick)


func _build() -> void:
	var bg := ColorRect.new()
	bg.color = UiTheme.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var head := UiTheme.label(UiText.t("tutorials_title"), UiTheme.FONT_XXL, UiTheme.ACCENT)
	head.position = Vector2(44, 20)
	add_child(head)
	var sub := UiTheme.label(UiText.t("tutorials_subtitle"), UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	sub.position = Vector2(44, 70)
	sub.size = Vector2(860, 58)
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(sub)

	_progress = UiTheme.label("", UiTheme.FONT_LG, UiTheme.ACCENT)
	_progress.position = Vector2(940, 30)
	_progress.size = Vector2(296, 30)
	_progress.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_progress)

	# ---- 左：牌组列表
	var left := PanelContainer.new()
	left.position = Vector2(40, 138)
	left.size = Vector2(400, 610)
	left.add_theme_stylebox_override("panel", UiTheme.paper_box())
	add_child(left)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 8)
	left.add_child(lv)
	var lh := UiTheme.label(UiText.t("tutorials_list_title"), UiTheme.FONT_LG, UiTheme.ACCENT)
	lv.add_child(lh)
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(0, 528)
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lv.add_child(sc)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 4)
	sc.add_child(list)
	for i in range(_lessons.size()):
		var b := Button.new()
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(0, 40)
		b.add_theme_font_size_override("font_size", 13)
		b.toggle_mode = true
		var idx: int = i
		b.pressed.connect(func() -> void: _select(idx))
		list.add_child(b)
		_lesson_btns.append(b)

	# ---- 右：教学详情
	var right := PanelContainer.new()
	right.position = Vector2(460, 138)
	right.size = Vector2(780, 610)
	right.add_theme_stylebox_override("panel", UiTheme.paper_box())
	add_child(right)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 10)
	right.add_child(rv)

	_title = UiTheme.label("", UiTheme.FONT_XL, UiTheme.TEXT)
	rv.add_child(_title)

	_enemy_line = UiTheme.label("", UiTheme.FONT_SM, UiTheme.WARN)
	rv.add_child(_enemy_line)

	_summary = UiTheme.label("", UiTheme.FONT_MD, UiTheme.TEXT)
	_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_summary.custom_minimum_size = Vector2(0, 48)
	rv.add_child(_summary)

	_state_line = UiTheme.label("", UiTheme.FONT_SM, UiTheme.OK)
	rv.add_child(_state_line)

	var sh := UiTheme.label(UiText.t("tutorials_steps_title"), UiTheme.FONT_MD, UiTheme.ACCENT)
	rv.add_child(sh)

	var ssc := ScrollContainer.new()
	ssc.custom_minimum_size = Vector2(0, 316)
	ssc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ssc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rv.add_child(ssc)
	_steps_box = VBoxContainer.new()
	_steps_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_steps_box.add_theme_constant_override("separation", 6)
	ssc.add_child(_steps_box)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	rv.add_child(row)

	_start_btn = Button.new()
	_start_btn.custom_minimum_size = Vector2(200, 44)
	_start_btn.pressed.connect(_on_start)
	row.add_child(_start_btn)

	var back := Button.new()
	back.text = UiText.t("tutorials_back")
	back.custom_minimum_size = Vector2(200, 44)
	back.pressed.connect(func() -> void:
		GameState.tutorial_deck = ""
		get_tree().change_scene_to_file(MENU_SCENE))
	row.add_child(back)


func _refresh_list() -> void:
	for i in range(_lesson_btns.size()):
		var ls: Dictionary = _lessons[i]
		var lid := str(ls.get("id", ""))
		var tag := UiText.t("tutorials_tag_cleared") if TutorialState.is_cleared(lid) else UiText.t("tutorials_tag_open")
		(_lesson_btns[i] as Button).text = UiText.tf("tutorials_lesson_line_fmt", [
			TutorialState.localized(ls, "name"), tag])


func _select(i: int) -> void:
	if i < 0 or i >= _lessons.size():
		return
	_selected = i
	for k in range(_lesson_btns.size()):
		(_lesson_btns[k] as Button).button_pressed = (k == i)
	_refresh()


func _refresh() -> void:
	if _lessons.is_empty():
		return
	var ls: Dictionary = _lessons[_selected]
	var lid := str(ls.get("id", ""))
	var cleared := TutorialState.is_cleared(lid)

	_title.text = TutorialState.localized(ls, "title")
	_summary.text = TutorialState.localized(ls, "summary")

	# 对手行：enemy 是 enemies.json 的 id；显示名字与总部防御（与 story 同一口径）。
	var eid := str(ls.get("enemy", ""))
	var ename := eid
	var ehp := 0
	for r in DataLoader.load_json("res://data/tables/enemies.json").get("enemies", []):
		if typeof(r) == TYPE_DICTIONARY and str(r.get("id", "")) == eid:
			ename = str(r.get("name_en", "")) if (DataLoader.language == "en" and str(r.get("name_en", "")) != "") else str(r.get("name", eid))
			ehp = int(r.get("hp", 0))
			break
	_enemy_line.text = UiText.tf("tutorials_enemy_fmt", [ename, ehp])

	if cleared:
		_state_line.text = UiText.t("tutorials_cleared_msg")
		_state_line.add_theme_color_override("font_color", UiTheme.OK)
	else:
		_state_line.text = UiText.t("tutorials_open_msg")
		_state_line.add_theme_color_override("font_color", UiTheme.TEXT_DIM)

	# 步骤预览：清空重建。
	for c in _steps_box.get_children():
		c.queue_free()
	var steps: Array = ls.get("steps", [])
	for i in range(steps.size()):
		var st: Dictionary = steps[i]
		var lb := UiTheme.label("%d. %s" % [i + 1, TutorialState.step_text(st)], UiTheme.FONT_SM, UiTheme.TEXT_DIM)
		lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lb.custom_minimum_size = Vector2(0, 0)
		_steps_box.add_child(lb)

	_start_btn.disabled = false
	_start_btn.text = UiText.t("tutorials_retry") if cleared else UiText.t("tutorials_start")
	_progress.text = UiText.tf("tutorials_progress_fmt", [TutorialState.cleared_count(), TutorialState.total()])
	_refresh_list()


func _on_start() -> void:
	if _lessons.is_empty():
		return
	var ls: Dictionary = _lessons[_selected]
	var deck := str(ls.get("deck", ""))
	if deck == "" or not FileAccess.file_exists(deck):
		return
	GameState.story_chapter = ""
	GameState.tutorial_deck = deck
	if not GameState.seed_locked:
		GameState.seed_value = int(Time.get_unix_time_from_system() * 1000.0) % 1000000007
	get_tree().change_scene_to_file(BATTLE_SCENE)
