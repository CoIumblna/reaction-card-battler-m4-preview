extends Control
## 剧情模式界面「圣土化 · 救赎试炼」：九章章节选择 + 章节叙述 + 开始试炼。
##
## 数据：data/tables/story_chapters.json（StoryState 读）
## 进度：user://story_progress.json（StoryState 读/写；通关后由 battle_overlays 记）
## 进战斗：GameState.story_chapter = 本章 id，然后 change_scene_to_file( battle.tscn )。
##          battle_screen 在 story_chapter 非空时用该章的 enemy 当对手；
##          胜利后 battle_overlays 调 StoryState.mark_cleared()，结算里多一个「返回剧情」。
##
## 界面由代码搭建（不走编辑器 .tscn）：章节列表是数据驱动的动态节点、正文是长文自换行，
## 和 battle_screen 同一套路（scenes/story.tscn 只是一个挂了本脚本的空 Control 根）。

const BATTLE_SCENE := "res://scenes/battle.tscn"
const MENU_SCENE := "res://scenes/main_menu.tscn"

var _chapters: Array = []
var _selected: int = 0
var _chapter_btns: Array = []

var _title: Label
var _place: Label
var _epigraph: Label
var _story: Label
var _enemy_line: Label
var _state_line: Label
var _start_btn: Button
var _progress: Label
var _deck_line: Label
var _ending_btn: Button
var _reset_btn: Button
var _ending_layer: Control = null
var _reset_armed: bool = false


func _ready() -> void:
	theme = UiTheme.make_theme()
	_chapters = StoryState.chapters()
	_build()
	_refresh_list()
	var pick: int = 0
	var nx: Dictionary = StoryState.next_chapter()
	if not nx.is_empty():
		pick = max(0, StoryState.chapter_index(str(nx.get("id", ""))))
	_select(pick)


func _build() -> void:
	var bg := ColorRect.new()
	bg.color = UiTheme.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var data: Dictionary = StoryState.story()
	var head := UiTheme.label(StoryState.localized(data, "title"), UiTheme.FONT_XXL, UiTheme.ACCENT)
	head.position = Vector2(44, 20)
	add_child(head)
	var sub := UiTheme.label(StoryState.localized(data, "subtitle"), UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	sub.position = Vector2(44, 70)
	sub.size = Vector2(860, 58)
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(sub)

	_progress = UiTheme.label("", UiTheme.FONT_LG, UiTheme.ACCENT)
	_progress.position = Vector2(940, 30)
	_progress.size = Vector2(296, 30)
	_progress.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_progress)

	# ---- 左：章节列表
	var left := PanelContainer.new()
	left.position = Vector2(40, 138)
	left.size = Vector2(360, 610)
	left.add_theme_stylebox_override("panel", UiTheme.paper_box())
	add_child(left)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 8)
	left.add_child(lv)
	var lh := UiTheme.label(UiText.t("story_chapters"), UiTheme.FONT_LG, UiTheme.ACCENT)
	lv.add_child(lh)
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(0, 428)
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lv.add_child(sc)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 4)
	sc.add_child(list)
	for i in range(_chapters.size()):
		var b := Button.new()
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(0, 40)
		b.add_theme_font_size_override("font_size", 13)
		b.toggle_mode = true
		var idx: int = i
		b.pressed.connect(func() -> void: _select(idx))
		list.add_child(b)
		_chapter_btns.append(b)
	# 章节列表下方：重看结局 / 重来一周目（两个都是「危险或回顾」性质的小按钮）
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 8)
	lv.add_child(row2)
	_ending_btn = Button.new()
	_ending_btn.custom_minimum_size = Vector2(0, 32)
	_ending_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ending_btn.add_theme_font_size_override("font_size", 12)
	_ending_btn.pressed.connect(_on_ending_pressed)
	row2.add_child(_ending_btn)
	_reset_btn = Button.new()
	_reset_btn.custom_minimum_size = Vector2(0, 32)
	_reset_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_reset_btn.add_theme_font_size_override("font_size", 12)
	_reset_btn.pressed.connect(_on_reset_pressed)
	row2.add_child(_reset_btn)

	# ---- 右：章节详情
	var right := PanelContainer.new()
	right.position = Vector2(420, 138)
	right.size = Vector2(820, 610)
	right.add_theme_stylebox_override("panel", UiTheme.paper_box())
	add_child(right)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 10)
	right.add_child(rv)

	_title = UiTheme.label("", UiTheme.FONT_XL, UiTheme.TEXT)
	rv.add_child(_title)

	_place = UiTheme.label("", UiTheme.FONT_MD, UiTheme.ACCENT)
	rv.add_child(_place)

	_epigraph = UiTheme.label("", UiTheme.FONT_MD, UiTheme.TEXT_DIM)
	_epigraph.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_epigraph.custom_minimum_size = Vector2(0, 24)
	rv.add_child(_epigraph)

	_story = UiTheme.label("", UiTheme.FONT_MD, UiTheme.TEXT)
	_story.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_story.custom_minimum_size = Vector2(0, 300)
	_story.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rv.add_child(_story)

	_enemy_line = UiTheme.label("", UiTheme.FONT_MD, UiTheme.WARN)
	rv.add_child(_enemy_line)

	_state_line = UiTheme.label("", UiTheme.FONT_MD, UiTheme.TEXT)
	_state_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_state_line.custom_minimum_size = Vector2(0, 24)
	rv.add_child(_state_line)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	rv.add_child(row)

	_start_btn = Button.new()
	_start_btn.custom_minimum_size = Vector2(200, 44)
	_start_btn.pressed.connect(_on_start)
	row.add_child(_start_btn)

	var back := Button.new()
	back.text = UiText.t("story_back")
	back.custom_minimum_size = Vector2(200, 44)
	back.pressed.connect(func() -> void:
		GameState.story_chapter = ""
		get_tree().change_scene_to_file(MENU_SCENE))
	row.add_child(back)

	# ---- 底部：当前牌组
	_deck_line = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	_deck_line.position = Vector2(44, 756)
	_deck_line.size = Vector2(800, 24)
	add_child(_deck_line)

	var hint := UiTheme.label(UiText.t("story_deck_hint"), UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	hint.position = Vector2(760, 756)
	hint.size = Vector2(480, 24)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(hint)


func _refresh_list() -> void:
	for i in range(_chapter_btns.size()):
		var ch: Dictionary = _chapters[i]
		var cid := str(ch.get("id", ""))
		var tag_key := "story_tag_locked"
		if StoryState.is_cleared(cid):
			tag_key = "story_tag_cleared"
		elif StoryState.is_unlocked(cid):
			tag_key = "story_tag_open"
		(_chapter_btns[i] as Button).text = UiText.tf("story_chapter_line_fmt", [
			StoryState.localized(ch, "title"), UiText.t(tag_key)])


func _select(i: int) -> void:
	if i < 0 or i >= _chapters.size():
		return
	_selected = i
	_reset_armed = false
	for k in range(_chapter_btns.size()):
		(_chapter_btns[k] as Button).button_pressed = (k == i)
	_refresh()


func _refresh() -> void:
	if _chapters.is_empty():
		return
	var ch: Dictionary = _chapters[_selected]
	var cid := str(ch.get("id", ""))
	var cleared := StoryState.is_cleared(cid)
	var unlocked := StoryState.is_unlocked(cid)

	_title.text = StoryState.localized(ch, "title")
	var place := StoryState.localized(ch, "place")
	var principle := StoryState.localized(ch, "principle")
	if principle == "":
		_place.text = place
	else:
		_place.text = "%s   %s%s" % [place, UiText.t("story_principle_prefix"), principle]
	_epigraph.text = UiText.tf("story_epigraph_fmt", [StoryState.localized(ch, "epigraph")])
	_story.text = "\n\n".join(PackedStringArray(StoryState.story_paragraphs(ch)))

	var e = ch.get("enemy", {})
	if typeof(e) == TYPE_DICTIONARY:
		# 只显示「总部防御」：enemies.json 的 attack 在现版本只是展示字段（总部不参与攻击行动），
		# 剧情敌人同理——显示攻击力会让玩家按错数值评估难度。
		_enemy_line.text = UiText.tf("story_enemy_fmt", [
			StoryState.localized(e, "name"), int(e.get("hp", 0))])
	else:
		_enemy_line.text = ""

	if cleared:
		_state_line.text = UiText.t("story_cleared_msg")
		_state_line.add_theme_color_override("font_color", UiTheme.OK)
	elif unlocked:
		_state_line.text = UiText.t("story_open_msg")
		_state_line.add_theme_color_override("font_color", UiTheme.TEXT)
	else:
		_state_line.text = UiText.t("story_locked_msg")
		_state_line.add_theme_color_override("font_color", UiTheme.WARN)

	_start_btn.disabled = not unlocked
	_start_btn.text = UiText.t("story_retry") if cleared else UiText.t("story_start")
	var cleared_n := StoryState.cleared_count()
	_progress.text = UiText.tf("story_progress_fmt", [cleared_n, StoryState.total()])
	_deck_line.text = _deck_text()
	_ending_btn.text = UiText.t("story_ending")
	_ending_btn.disabled = not StoryState.is_cleared("finale")
	_reset_btn.text = UiText.t("story_reset_confirm") if _reset_armed else UiText.t("story_reset")
	_reset_btn.disabled = cleared_n == 0 and not _reset_armed


func _deck_text() -> String:
	var path := str(GameState.selected_deck)
	if path == "" or not FileAccess.file_exists(path):
		return UiText.tf("story_deck_fmt", [UiText.t("story_deck_default")])
	var d: Dictionary = DataLoader.load_json(path)
	var nm := str(d.get("name", ""))
	if DataLoader.language == "en" and str(d.get("name_en", "")) != "":
		nm = str(d.get("name_en", ""))
	return UiText.tf("story_deck_fmt", [nm])


func _on_start() -> void:
	if _chapters.is_empty():
		return
	var ch: Dictionary = _chapters[_selected]
	var cid := str(ch.get("id", ""))
	if not StoryState.is_unlocked(cid):
		return
	GameState.story_chapter = cid
	# 真随机种子（和主菜单「开始战斗」同一套口径；测试用 seed_locked 锁住）
	if not GameState.seed_locked:
		GameState.seed_value = int(Time.get_unix_time_from_system() * 1000.0) % 1000000007
	get_tree().change_scene_to_file(BATTLE_SCENE)


## 「重来一周目」：第一次点只是「上膛」（按钮换成确认文案），再点一次才真的清进度。
func _on_reset_pressed() -> void:
	if not _reset_armed:
		if StoryState.cleared_count() == 0:
			return
		_reset_armed = true
		_refresh()
		return
	_reset_armed = false
	StoryState.reset_progress()
	_close_ending()
	_refresh_list()
	_select(0)


## 「重看结局」：仅终章已通关时可用 → 弹一个回顾层（终章全文 + victory）。
func _on_ending_pressed() -> void:
	if not StoryState.is_cleared("finale"):
		return
	_show_ending()


func _show_ending() -> void:
	_close_ending()
	var ch: Dictionary = StoryState.chapter_by_id("finale")
	if ch.is_empty():
		return
	var layer := Control.new()
	layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(layer)
	_ending_layer = layer
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0, 0, 0, 0.62)
	layer.add_child(dim)
	var box := PanelContainer.new()
	box.position = Vector2(300, 70)
	box.size = Vector2(680, 660)
	box.add_theme_stylebox_override("panel", UiTheme.paper_box())
	layer.add_child(box)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	box.add_child(v)
	v.add_child(UiTheme.label(UiText.t("story_ending_title"), UiTheme.FONT_LG, UiTheme.ACCENT))
	v.add_child(UiTheme.label(StoryState.localized(ch, "title"), UiTheme.FONT_XL, UiTheme.TEXT))
	var sub := StoryState.localized(ch, "place")
	var principle := StoryState.localized(ch, "principle")
	if principle != "":
		sub = "%s   %s%s" % [sub, UiText.t("story_principle_prefix"), principle]
	v.add_child(UiTheme.label(sub, UiTheme.FONT_MD, UiTheme.ACCENT))
	v.add_child(UiTheme.label(
		UiText.tf("story_epigraph_fmt", [StoryState.localized(ch, "epigraph")]),
		UiTheme.FONT_MD, UiTheme.TEXT_DIM))
	var body := UiTheme.label("", UiTheme.FONT_MD, UiTheme.TEXT)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.text = "\n\n".join(PackedStringArray(StoryState.story_paragraphs(ch)))\
		+ "\n\n" + StoryState.localized(ch, "victory")
	v.add_child(body)
	var close := Button.new()
	close.text = UiText.t("story_ending_close")
	close.custom_minimum_size = Vector2(160, 40)
	close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close.pressed.connect(_close_ending)
	v.add_child(close)


func _close_ending() -> void:
	if _ending_layer != null and is_instance_valid(_ending_layer):
		_ending_layer.queue_free()
	_ending_layer = null
