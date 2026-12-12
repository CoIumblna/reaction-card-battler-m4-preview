extends Control
## 主菜单界面：左侧选牌组，右侧选对手，底部开始战斗。
##
## 规格：docs/implementation-tasks.md §37.10
## 本文件里不许出现卡名 / 敌人名 / 牌组名 —— 一律从数据表读（ui_menu_test 会扫）。

var _menu = null
var _settings = null
var _deck_index: int = 0
var _level_index: int = 0
var _deck_buttons: Array = []
var _level_buttons: Array = []
var _deck_hint: Label
var _start_btn: Button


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

	# KARDS 风底纹（同战斗场景，主菜单用更暗的一版）
	var menu_bg_path := "res://assets/ui/bg_menu.png"
	if ResourceLoader.exists(menu_bg_path):
		var mres := load(menu_bg_path)
		if mres is Texture2D:
			var mt := TextureRect.new()
			mt.texture = mres
			mt.set_anchors_preset(Control.PRESET_FULL_RECT)
			mt.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			mt.stretch_mode = TextureRect.STRETCH_SCALE
			mt.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(mt)

	var title := UiTheme.label(UiText.t("game_title"), UiTheme.FONT_XXL, UiTheme.TEXT)
	title.position = Vector2(80, 46)
	add_child(title)

	var sub := UiTheme.label(UiText.t("menu_subtitle"), UiTheme.FONT_MD, UiTheme.TEXT_DIM)
	sub.position = Vector2(82, 92)
	add_child(sub)

	# ---- 左：牌组
	var decks: Array = _menu.call("deck_entries")
	_deck_hint = _make_deck_panel(Vector2(70, 140), Vector2(560, 470), decks)

	# ---- 中：对手
	_make_level_panel(Vector2(660, 140), Vector2(400, 470))

	# ---- 右：按钮
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	col.position = Vector2(1090, 150)
	col.size = Vector2(150, 420)
	add_child(col)

	var states: Dictionary = _menu.call("button_states")

	var cont := Button.new()
	cont.text = UiText.t("menu_continue")
	cont.custom_minimum_size = Vector2(150, 48)
	cont.disabled = not bool(states.get("continue", false))
	cont.pressed.connect(_on_continue)
	col.add_child(cont)

	var sg := Button.new()
	sg.text = UiText.t("menu_settings")
	sg.custom_minimum_size = Vector2(150, 48)
	sg.disabled = not bool(states.get("settings", true))
	sg.pressed.connect(func() -> void:
		get_tree().change_scene_to_file("res://scenes/settings.tscn"))
	col.add_child(sg)

	var ws := Button.new()
	ws.text = UiText.t("menu_workshop")
	ws.custom_minimum_size = Vector2(150, 48)
	ws.pressed.connect(_on_workshop)
	col.add_child(ws)

	# 局域网对战入口：进 PvP 大厅（创建房间 / 填 IP 加入）。
	# 独立场景而不是在战斗界面里开弹窗：联机的连接过程（等对手、超时、
	# 断线重排查）和单机战斗是两种状态机，混在一起最容易出「AI 抢方向盘」。
	var pvp_btn := Button.new()
	pvp_btn.text = UiText.t("menu_pvp")
	pvp_btn.custom_minimum_size = Vector2(150, 48)
	pvp_btn.pressed.connect(_on_pvp)
	col.add_child(pvp_btn)

	# 机制测试场：47 种特效/机制每样一个按钮，点一下就在最小战斗里真实触发一次。
	# 与正式对战分开成独立场景 —— 那里要「点哪个都立刻有结果」，不能被
	# 换牌阶段、敌方 AI、手牌费用这些东西挡住。
	var lab_btn := Button.new()
	lab_btn.text = UiText.t("menu_lab")
	lab_btn.custom_minimum_size = Vector2(150, 48)
	lab_btn.pressed.connect(_on_lab)
	col.add_child(lab_btn)

	var q := Button.new()
	q.text = UiText.t("menu_quit")
	q.custom_minimum_size = Vector2(150, 48)
	q.disabled = not bool(states.get("quit", true))
	q.pressed.connect(func() -> void: get_tree().quit())
	col.add_child(q)


## 牌组面板：一套牌组一行（名字 + 总部 + 张数）
## 打开卡牌制作器（tools/unit_maker.tscn，独立场景）。
## 与主程序同一套 UiTheme（unit_maker 自己也用 UiTheme），画风天然统一。
## 用 change_scene 而不是 OS.execute：同一窗口、能直接返回，路径不依赖打包方式。
func _on_workshop() -> void:
	get_tree().change_scene_to_file("res://scenes/workshop.tscn")


## 局域网对战大厅。
func _on_pvp() -> void:
	get_tree().change_scene_to_file("res://scenes/pvp.tscn")


## 机制测试场（47 种特效/机制的可点演示页）。
func _on_lab() -> void:
	get_tree().change_scene_to_file("res://scenes/mechanic_lab.tscn")


func _make_deck_panel(pos: Vector2, sz: Vector2, decks: Array) -> Label:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = UiTheme.PANEL
	sb.set_corner_radius_all(10)
	sb.set_border_width_all(1)
	sb.border_color = UiTheme.LINE
	sb.set_content_margin_all(14)
	panel.add_theme_stylebox_override("panel", sb)
	panel.position = pos
	panel.size = sz
	add_child(panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	panel.add_child(col)

	var t := UiTheme.label(UiText.t("menu_decks"), UiTheme.FONT_LG, UiTheme.ACCENT)
	col.add_child(t)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)

	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 4)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)

	if decks.is_empty():
		var none := UiTheme.label(UiText.t("battle_detail_none"), UiTheme.FONT_MD, UiTheme.TEXT_DIM)
		list.add_child(none)
		return none

	for i in range(decks.size()):
		var d: Dictionary = decks[i]
		var b := Button.new()
		var nat_txt := str(d.get("nation_name", ""))
		var ally_txt := str(d.get("ally_name", ""))
		if ally_txt != "":
			nat_txt += "+" + ally_txt
		b.text = "  %s   [%s]   %s：%s   %d %s" % [
			str(d.get("name", "")), nat_txt, UiText.t("battle_hq_name"),
			str(d.get("hq_name", "")), int(d.get("size", 0)), UiText.t("battle_card_count")]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		# 38 高 + 4 间距 = 42/行：470 高的面板扣掉标题与提示能放 9~10 行，
		# 10 套牌组刚好一屏看得完，不用滚。
		b.custom_minimum_size = Vector2(0, 38)
		b.toggle_mode = true
		var idx: int = i
		b.pressed.connect(func() -> void: _pick_deck(idx))
		list.add_child(b)
		_deck_buttons.append(b)

	var hint := UiTheme.label(UiText.t("menu_deck_hint"), UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	col.add_child(hint)
	return hint


## 对手面板：一个对手一行（名字 + 总部防御 + 攻击），右下角「开始战斗」
func _make_level_panel(pos: Vector2, sz: Vector2) -> void:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = UiTheme.PANEL
	sb.set_corner_radius_all(10)
	sb.set_border_width_all(1)
	sb.border_color = UiTheme.LINE
	sb.set_content_margin_all(14)
	panel.add_theme_stylebox_override("panel", sb)
	panel.position = pos
	panel.size = sz
	add_child(panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	panel.add_child(col)

	var t := UiTheme.label(UiText.t("menu_levels"), UiTheme.FONT_LG, UiTheme.ACCENT)
	col.add_child(t)

	var entries: Array = _menu.call("level_entries")
	for i in range(entries.size()):
		var e: Dictionary = entries[i]
		var b := Button.new()
		b.text = "  %s  [%s]   %s %d   %s %d" % [
			str(e.get("display_name", "")), str(e.get("nation_name", "")),
			UiText.t("menu_level_hp"), int(e.get("hp", 0)),
			UiText.t("menu_level_atk"), int(e.get("attack", 0))]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		# 38 高 + 4 间距 = 42/行：470 高的面板扣掉标题与提示能放 9~10 行，
		# 10 套牌组刚好一屏看得完，不用滚。
		b.custom_minimum_size = Vector2(0, 38)
		b.toggle_mode = true
		var idx: int = i
		b.pressed.connect(func() -> void: _pick_level(idx))
		col.add_child(b)
		_level_buttons.append(b)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(spacer)

	_start_btn = Button.new()
	_start_btn.text = UiText.t("menu_start")
	_start_btn.custom_minimum_size = Vector2(0, 56)
	_start_btn.pressed.connect(func() -> void: _start())
	col.add_child(_start_btn)


func _pick_deck(i: int) -> void:
	_deck_index = i
	for k in range(_deck_buttons.size()):
		(_deck_buttons[k] as Button).button_pressed = (k == i)


func _pick_level(i: int) -> void:
	_level_index = i
	for k in range(_level_buttons.size()):
		(_level_buttons[k] as Button).button_pressed = (k == i)


func _start() -> void:
	var decks: Array = _menu.call("deck_entries")
	var entries: Array = _menu.call("level_entries")
	# deck_locked：测试要从「真实入口」进但指定牌组时必须锁住，
	# 否则这里会用当前高亮的 deck_01 覆盖掉调用方设好的路径。
	if not GameState.deck_locked and _deck_index >= 0 and _deck_index < decks.size():
		GameState.selected_deck = str((decks[_deck_index] as Dictionary).get("path", ""))
	if _level_index >= 0 and _level_index < entries.size():
		GameState.selected_level = int(_level_index)
	# 【真随机】每局用系统时间做种子。测试里要复现的话走 GameState.seed_value 的显式覆盖
	# （并且必须同时把 GameState.seed_locked 置 true，否则这一行会把你设的种子冲掉 ——
	# 自动化测试走「真实点开始战斗」这条路时，不做这一步每一局都不同）。
	if not GameState.seed_locked:
		GameState.seed_value = int(Time.get_unix_time_from_system() * 1000.0) % 1000000007
	get_tree().change_scene_to_file("res://scenes/battle.tscn")


func _on_continue() -> void:
	get_tree().change_scene_to_file("res://scenes/battle.tscn")
