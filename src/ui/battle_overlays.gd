extends RefCounted
## battle_overlays.gd —— BattleScreen 的「抉择面板 / 结算面板」子域（自 battle_screen.gd 逐字搬出，行为不变）。
##
## 抉择面板与结算面板：_update_choice / _build_choice_card / _on_choice_pressed / _update_result。
## 两块都是按快照懒创建的整屏浮层，销毁与重建时机原样保留。
##
## 【接入】battle_screen.gd 的 _ready() 里 `_h_overlays = BattleOverlays.new(self)` 组合进来；不新增节点、不新增信号。
## 所有状态与节点都经 `screen`（BattleScreen 实例，静态类型为基类 BattleScreenBase）读写；
## 对外入口仍是 BattleScreen 上同名的 thin delegate，`screen.call(...)` / `get("...")` 全部照旧。

const BattleScreenBase := preload("res://src/ui/battle_screen_base.gd")
const BattleViewScript := preload("res://src/core/battle_view.gd")

## 宿主 BattleScreen（由 battle_screen.gd 在 _ready() 里注入）。
var screen: BattleScreenBase


func _init(host: BattleScreenBase) -> void:
	screen = host


## 抉择面板：屏幕中央把选项各画成一张卡，玩家点一张生效。
##
## 【为什么是「复制的卡牌」】用户对研发牌的原话是「在屏幕中央复制三个该卡牌，
## 卡牌描述分别改为需要抉择的不同特效，玩家点选」。所以这里不是普通按钮列表：
## 每张都是一个立着的卡面（有名字 + 描述），横排居中，像三张牌摊在桌上。
func _update_choice(sheet: Dictionary) -> void:
	var v := BattleViewScript.of(sheet)
	var pc: Dictionary = v.pending_choice()
	var active := v.pending_choice_active() and str(pc.get("owner", "")) == "player"
	if not active:
		if screen._choice_layer != null and is_instance_valid(screen._choice_layer):
			screen._choice_layer.queue_free()
		screen._choice_layer = null
		return
	if screen._choice_layer != null and is_instance_valid(screen._choice_layer):
		return   # 已经画好了就别每帧重建（会被玩家点到一半的 tween 重置）
	var opts: Array = v.pending_choice_options()
	if opts.is_empty():
		return
	screen._choice_layer = Control.new()
	screen._choice_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	screen._choice_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	screen.add_child(screen._choice_layer)

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.52)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	screen._choice_layer.add_child(dim)

	var title := UiTheme.label(screen.U("choice_title"), UiTheme.FONT_LG, UiTheme.ACCENT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.position = Vector2(0, 150)
	title.size = Vector2(screen.size.x, 26)
	screen._choice_layer.add_child(title)

	var sub := UiTheme.label(str(pc.get("source_name", "")), UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.position = Vector2(0, 176)
	sub.size = Vector2(screen.size.x, 20)
	screen._choice_layer.add_child(sub)

	# 横排居中：卡宽 200，间距 24
	var card_w := 200.0
	var gap := 24.0
	var total := float(opts.size()) * card_w + float(maxi(0, opts.size() - 1)) * gap
	var x0 := (screen.size.x - total) * 0.5
	var row_y := 216.0
	for i in range(opts.size()):
		var o: Dictionary = opts[i]
		var holder := Control.new()
		holder.position = Vector2(x0 + float(i) * (card_w + gap), row_y)
		holder.custom_minimum_size = Vector2(card_w, 300)
		holder.size = Vector2(card_w, 300)
		screen._choice_layer.add_child(holder)
		screen._build_choice_card(holder, i, o, card_w)


## 画一张抉择选项卡（立牌样式，点击生效）。
func _build_choice_card(holder: Control, index: int, opt: Dictionary, w: float) -> void:
	var btn := Button.new()
	btn.flat = true
	btn.position = Vector2.ZERO
	btn.size = Vector2(w, 300)
	btn.focus_mode = Control.FOCUS_NONE
	btn.pressed.connect(func() -> void: screen._on_choice_pressed(index))
	holder.add_child(btn)

	var panel := PanelContainer.new()
	panel.position = Vector2.ZERO
	panel.size = Vector2(w, 300)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = UiTheme.PANEL
	sb.border_color = UiTheme.ACCENT
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(12)
	panel.add_theme_stylebox_override("panel", sb)
	holder.add_child(panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(col)

	var nm := UiTheme.label(str(opt.get("label", "")), UiTheme.FONT_LG, UiTheme.TEXT)
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nm.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(nm)

	var sep := HSeparator.new()
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(sep)

	var ds := UiTheme.label(str(opt.get("desc", "")), UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	ds.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	ds.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ds.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(ds)

	# 悬停整张卡微微抬起来，给出「这是可以点的牌」的反馈
	btn.mouse_entered.connect(func() -> void:
		if is_instance_valid(holder):
			holder.position.y -= 10.0)
	btn.mouse_exited.connect(func() -> void:
		if is_instance_valid(holder):
			holder.position.y += 10.0)


func _on_choice_pressed(index: int) -> void:
	if screen.battle == null:
		return
	if not screen.battle.resolve_choice(index):
		screen._say(screen.U("choice_failed"))
		return
	if screen._choice_layer != null and is_instance_valid(screen._choice_layer):
		screen._choice_layer.queue_free()
		screen._choice_layer = null
	screen._fx_layer.call("card_drop", Vector2(screen.size.x * 0.5, 300.0), Color(1, 1, 1, 1))
	screen._refresh()


func _update_result(sheet: Dictionary) -> void:
	var v := BattleViewScript.of(sheet)
	var over := bool(screen.turn_ctl.call("should_show_result", sheet))
	if not over:
		if screen._result_layer != null and is_instance_valid(screen._result_layer):
			screen._result_layer.queue_free()
			screen._result_layer = null
		return
	if screen._result_layer != null and is_instance_valid(screen._result_layer):
		screen._result_label.text = str(screen.turn_ctl.call("result_text", sheet))
		return
	# 胜负音只在「第一次弹出结算」时响（_result_layer 空 → 新建）。
	AudioBus.instance().play("win" if v.outcome() == "WIN" else "lose")
	# 【剧情模式】胜利时把这一章记进进度（mark_cleared 幂等；重刷不会重复写）。
	if v.outcome() == "WIN" and GameState.story_chapter != "":
		StoryState.mark_cleared(GameState.story_chapter)
	screen._result_layer = Control.new()
	screen._result_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	screen._result_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	screen.add_child(screen._result_layer)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0, 0, 0, 0.62)
	screen._result_layer.add_child(dim)

	screen._result_box = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = UiTheme.PANEL
	sb.set_corner_radius_all(12)
	sb.set_border_width_all(2)
	sb.border_color = UiTheme.ACCENT
	sb.set_content_margin_all(28)
	screen._result_box.add_theme_stylebox_override("panel", sb)
	screen._result_box.position = Vector2(400, 280)
	screen._result_box.custom_minimum_size = Vector2(480, 200)
	screen._result_box.pivot_offset = Vector2(240, 100)
	screen._result_box.scale = Vector2(0.86, 0.86)
	var btw := screen.create_tween()
	btw.tween_property(screen._result_box, "scale", Vector2.ONE, 0.30)\
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	screen._result_layer.add_child(screen._result_box)
	# 【结算也要有出场】原来面板是「下一帧就整个怼在屏幕上」，和别的演出完全脱节：
	# 玩家刚打赢，画面先静一帧再突然黑掉一半。这里给整层一个淡入 + 给面板一个
	# 从 0.86 倍弹到 1.0 的缩放（BACK/EASE_OUT，和手牌、展示窗同一套手感）。
	screen._result_layer.modulate = Color(1, 1, 1, 0.0)
	var rtw := screen.create_tween()
	rtw.set_parallel(true)
	rtw.tween_property(screen._result_layer, "modulate:a", 1.0, 0.26)\
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 18)
	screen._result_box.add_child(col)

	screen._result_label = UiTheme.label(str(screen.turn_ctl.call("result_text", sheet)), UiTheme.FONT_XL, UiTheme.TEXT)
	screen._result_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(screen._result_label)

	# 【剧情模式】通关时把这一章的收束文案贴出来，让「打赢一场」有剧情落点。
	if GameState.story_chapter != "" and v.outcome() == "WIN":
		var ch: Dictionary = StoryState.chapter_by_id(GameState.story_chapter)
		if not ch.is_empty():
			var vl := UiTheme.label(StoryState.localized(ch, "victory"), UiTheme.FONT_MD, UiTheme.TEXT_DIM)
			vl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			vl.custom_minimum_size = Vector2(424, 0)
			col.add_child(vl)
			col.move_child(vl, 1)

	var btns := HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_CENTER
	btns.add_theme_constant_override("separation", 16)
	col.add_child(btns)

	var again := Button.new()
	again.text = screen.U("result_restart")
	again.pressed.connect(screen._on_restart)
	btns.add_child(again)

	# 【剧情模式】结算里多一个「返回剧情」的回程口（普通对战没有这个按钮）。
	if GameState.story_chapter != "":
		var story_back := Button.new()
		story_back.text = screen.U("result_story_back")
		story_back.pressed.connect(func() -> void:
			GameState.story_chapter = ""
			screen.get_tree().change_scene_to_file("res://scenes/story.tscn"))
		btns.add_child(story_back)

	# 【玩法教学】结算里多一个「返回教学列表」的回程口。
	if GameState.tutorial_deck != "":
		var lesson_back := Button.new()
		lesson_back.text = screen.U("result_tutorial_back")
		lesson_back.pressed.connect(func() -> void:
			GameState.tutorial_deck = ""
			screen.get_tree().change_scene_to_file("res://scenes/tutorials.tscn"))
		btns.add_child(lesson_back)

	var menu := Button.new()
	menu.text = screen.U("result_main_menu")
	menu.pressed.connect(func() -> void:
		GameState.story_chapter = ""
		screen.get_tree().change_scene_to_file("res://scenes/main_menu.tscn"))
	btns.add_child(menu)
