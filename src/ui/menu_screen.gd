extends Control
## 主菜单界面（编辑器模式）：静态骨架 = scenes/main_menu.tscn，脚本只做数据绑定与动态行。
##
## 规格：docs/implementation-tasks.md §37.10；docs/编辑器模式.md
## 本文件里不许出现卡名 / 敌人名 / 牌组名 —— 一律从数据表读（ui_menu_test 扫 main_menu.gd；ui_check [3] 扫 src/ui/*.gd 的中文字面量）。
##
## 【节点在哪】
##   背景 / 装饰：BackgroundTint、Background、BackdropGlow、BackdropVignette、ArtShowcase/*
##   标题区：    Header/{Band,Trim,TitleBar,Title,Subtitle,ElementRow/*}
##   牌组面板：  DeckPanel/DeckVBox/{DeckTitle,DeckRule,DeckScroll/DeckList,DeckHint}
##   对手面板：  LevelPanel/LevelVBox/{LevelTitle,LevelRule,LevelList,LevelOrnament,StartButton}
##   右侧按钮：  RightButtons/{ContinueButton,StoryButton,SettingsButton,WorkshopButton,PvpButton,LabButton,QuitButton}
## 静态骨架（底色、标题、面板、按钮）全部在 .tscn 里，可以在 Godot 编辑器里直接选中/拖动/改属性；
## 本脚本只负责：按路径取节点、填当前语言文案、连信号、把数据驱动的牌组行 / 对手行塞进 DeckList / LevelList。
## 改动节点名时要同步改下面 @onready 的路径。

const ROW_HEIGHT := 44
const ROW_FONT_SIZE := 15

var _menu = null
var _settings = null
var _deck_index: int = 0
var _level_index: int = 0
var _deck_buttons: Array = []
var _deck_entries: Array = []
var _level_buttons: Array = []

# ---- 场景节点（全部来自 scenes/main_menu.tscn）
@onready var _title: Label = $Header/Title
@onready var _subtitle: Label = $Header/Subtitle
@onready var _deck_title: Label = $DeckPanel/DeckVBox/DeckTitle
@onready var _deck_list: VBoxContainer = $DeckPanel/DeckVBox/DeckScroll/DeckList
@onready var _deck_hint: Label = $DeckPanel/DeckVBox/DeckHint
@onready var _level_title: Label = $LevelPanel/LevelVBox/LevelTitle
@onready var _level_list: VBoxContainer = $LevelPanel/LevelVBox/LevelList
@onready var _start_btn: Button = $LevelPanel/LevelVBox/StartButton
@onready var _continue_btn: Button = $RightButtons/ContinueButton
@onready var _story_btn: Button = $RightButtons/StoryButton
@onready var _settings_btn: Button = $RightButtons/SettingsButton
@onready var _workshop_btn: Button = $RightButtons/WorkshopButton
@onready var _pvp_btn: Button = $RightButtons/PvpButton
@onready var _lab_btn: Button = $RightButtons/LabButton
@onready var _quit_btn: Button = $RightButtons/QuitButton
@onready var _tutorial_btn: Button = $TutorialButton


func _ready() -> void:
	# 回到主菜单 = 离开剧情：清掉残留的剧情章节（战斗顶栏 / 结算 / 剧情界面三条返回路径统一在这里兜底）。
	GameState.story_chapter = ""
	# 同理：回到主菜单 = 离开玩法教学。
	GameState.tutorial_deck = ""
	# 运行时主题仍由 UiTheme 生成（.tscn 里静态节点的字体/配色/样式是显式 override，编辑器里看到的即所得）
	theme = UiTheme.make_theme()
	_menu = load("res://src/ui/main_menu.gd").new()
	_settings = load("res://src/ui/settings.gd").new()
	_settings.call("load")
	_bind_texts()
	_bind_actions()
	_populate_decks()
	_populate_levels()


## 把 .tscn 里的占位文案换成当前语言的文案；按钮可用性也从 main_menu.gd 的 button_states() 来。
func _bind_texts() -> void:
	var states: Dictionary = _menu.call("button_states")
	_title.text = UiText.t("game_title")
	_subtitle.text = UiText.t("menu_subtitle")
	_deck_title.text = UiText.t("menu_decks")
	_deck_hint.text = UiText.t("menu_deck_hint")
	_level_title.text = UiText.t("menu_levels")
	_start_btn.text = UiText.t("menu_start")
	_continue_btn.text = UiText.t("menu_continue")
	_story_btn.text = UiText.t("menu_story")
	_settings_btn.text = UiText.t("menu_settings")
	_workshop_btn.text = UiText.t("menu_workshop")
	_pvp_btn.text = UiText.t("menu_pvp")
	_lab_btn.text = UiText.t("menu_lab")
	_quit_btn.text = UiText.t("menu_quit")
	_tutorial_btn.text = UiText.t("menu_tutorial")
	_continue_btn.disabled = not bool(states.get("continue", false))
	_story_btn.disabled = not bool(states.get("story", true))
	_settings_btn.disabled = not bool(states.get("settings", true))
	_quit_btn.disabled = not bool(states.get("quit", true))


## 信号连线（原来在 _build() 里每个按钮 `pressed.connect(...)`，现在绑到 .tscn 的固定节点上）。
func _bind_actions() -> void:
	_continue_btn.pressed.connect(_on_continue)
	# 剧情模式（对抗圣土化）：章节选择界面
	_story_btn.pressed.connect(func() -> void:
		get_tree().change_scene_to_file("res://scenes/story.tscn"))
	_settings_btn.pressed.connect(func() -> void:
		get_tree().change_scene_to_file("res://scenes/settings.tscn"))
	_workshop_btn.pressed.connect(_on_workshop)
	_pvp_btn.pressed.connect(_on_pvp)
	_lab_btn.pressed.connect(_on_lab)
	_tutorial_btn.pressed.connect(func() -> void:
		get_tree().change_scene_to_file("res://scenes/tutorials.tscn"))
	_quit_btn.pressed.connect(func() -> void: get_tree().quit())
	_start_btn.pressed.connect(func() -> void: _start())


## 牌组面板：一套牌组一行（名字 + 总部 + 张数）。行按钮是动态的，装进 .tscn 的 DeckList。
func _populate_decks() -> void:
	var decks: Array = _menu.call("deck_entries")
	_deck_entries = decks
	if decks.is_empty():
		var none := UiTheme.label(UiText.t("battle_detail_none"), UiTheme.FONT_MD, UiTheme.TEXT_DIM)
		_deck_list.add_child(none)
		return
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
		# 44 高 + 6 间距 = 50/行：620 高的面板扣掉标题 / 分隔 / 提示后列表区约 518，
		# 10 套牌组（494）刚好一屏看得完，不用滚。
		b.custom_minimum_size = Vector2(0, ROW_HEIGHT)
		b.add_theme_font_size_override("font_size", ROW_FONT_SIZE)
		b.toggle_mode = true
		var idx: int = i
		b.pressed.connect(func() -> void: _pick_deck(idx))
		_deck_list.add_child(b)
		_deck_buttons.append(b)
	# 初始高亮第一行（_deck_index 的初始值就是 0），让「当前选中」一眼可见
	if not _deck_buttons.is_empty():
		_pick_deck(0)


## 对手面板：一个对手一行（名字 + 国家 + 总部防御 / 总部攻击）。行按钮装进 .tscn 的 LevelList。
func _populate_levels() -> void:
	var entries: Array = _menu.call("level_entries")
	for i in range(entries.size()):
		var e: Dictionary = entries[i]
		var b := Button.new()
		b.text = "  %s  [%s]   %s %d   %s %d" % [
			str(e.get("display_name", "")), str(e.get("nation_name", "")),
			UiText.t("menu_level_hp"), int(e.get("hp", 0)),
			UiText.t("menu_level_atk"), int(e.get("attack", 0))]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		# 44 高 + 6 间距 = 50/行，和牌组行一致；列表与开始按钮之间的留白由 LevelOrnament 撑开
		b.custom_minimum_size = Vector2(0, ROW_HEIGHT)
		b.add_theme_font_size_override("font_size", ROW_FONT_SIZE)
		b.toggle_mode = true
		var idx: int = i
		b.pressed.connect(func() -> void: _pick_level(idx))
		_level_list.add_child(b)
		_level_buttons.append(b)
	if not _level_buttons.is_empty():
		_pick_level(0)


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


func _pick_deck(i: int) -> void:
	_deck_index = i
	for k in range(_deck_buttons.size()):
		(_deck_buttons[k] as Button).button_pressed = (k == i)
	# 剧情模式不经过「开始战斗」按钮（它自己进 battle.tscn），所以牌组一选中就写进 GameState，
	# 让「剧情模式」也用当前高亮的这套牌。deck_locked 时别抢测试设好的值。
	if not GameState.deck_locked and i >= 0 and i < _deck_entries.size():
		GameState.selected_deck = str((_deck_entries[i] as Dictionary).get("path", ""))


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
	# 从主菜单「开始战斗」进的是普通自由对战，别带着上次剧情章节的残留。
	GameState.story_chapter = ""
	get_tree().change_scene_to_file("res://scenes/battle.tscn")


func _on_continue() -> void:
	# 【第三十七轮 · 自动存档】「继续」= 读槽位 1 的自动存档，回到上一回合的战场。
	# 没有存档 / 坏档（load_game 返回空）→ 什么都不做（按钮本应已禁用，这里再兜一层）。
	var st: Dictionary = SaveSystem.load_game(1)
	if st.is_empty():
		return
	# 关卡 / 牌组 / 种子存在 meta 里，存在才写回；不存在就沿用当前选择。
	var meta = st.get("meta", {})
	if typeof(meta) == TYPE_DICTIONARY:
		if meta.has("deck_path"):
			GameState.selected_deck = str(meta.get("deck_path", ""))
		if meta.has("level_index"):
			GameState.selected_level = int(meta.get("level_index", 0))
		if meta.has("seed"):
			GameState.seed_value = int(meta.get("seed", GameState.seed_value))
	GameState.resume_state = st
	# 「继续」也是普通对局入口（不是接着上次剧情/教学），清掉剧情与教学标记。
	GameState.story_chapter = ""
	GameState.tutorial_deck = ""
	get_tree().change_scene_to_file("res://scenes/battle.tscn")
