extends Control
## 卡牌工坊壳：顶部一条「返回主菜单」+ 两个页签（卡片制作 / 牌组构筑）。
##
## 编辑器模式（第二十七轮）：静态骨架全部在 scenes/workshop.tscn 里
##   TopBar/Row/{BackButton, TabMaker, TabDeck, Hint}  —— 顶栏 44 高的条、按钮、提示
##   Maker                                             —— 原 workshop.tscn 就有的 unit_maker 实例（保留原样）
##   Holder                                            —— 内嵌区（顶栏以下全屏铺满），运行时把工具场景塞进来
## 本脚本只负责：用 @onready 取节点、填当前语言文案、连信号、懒加载两个工具场景。
## 节点改名/移动时要同步改下面 @onready 的路径。
##
## 为什么套壳而不是直接把 unit_maker.tscn / deck_builder.tscn 设为主场景：
##   两个都是独立调试工具，没有回程入口；套一层壳给玩家「进得来、出得去」，
##   且不用改它们自身（unit_maker 已被 13 项自检锁死、deck_builder 38 项，
##   动它们会连锁红）。
##
## 用户要求（m32923）：「把 kards 的配卡界面和你自己做的单位生成器也集成到主程序」——
## 配卡界面就是 deck_builder（KARDS 式构筑：卡池/费用曲线/元素分布/39 张校验），
## 单位生成器就是 unit_maker（卡片/词条/特效/总部/牌组等 8 个页签）。
## 两者共用 UiTheme，画风天然统一。

const MAKER_SCENE := "res://tools/unit_maker.tscn"
const DECK_SCENE := "res://tools/deck_builder.tscn"

var _maker: Control = null
var _decks: Control = null
var _tab_buttons: Array = []
var _tab := "maker"

# ---- 场景节点（全部来自 scenes/workshop.tscn）
@onready var _back_btn: Button = $TopBar/Row/BackButton
@onready var _tab_maker_btn: Button = $TopBar/Row/TabMaker
@onready var _tab_deck_btn: Button = $TopBar/Row/TabDeck
@onready var _hint: Label = $TopBar/Row/Hint
@onready var _holder: Control = $Holder


func _ready() -> void:
	# 顶栏 / 页签 / 提示 / 内嵌区是 .tscn 里的静态节点（旧版在 _ready 里 new 出来，顺序与属性一致）。
	# 这里只填当前语言文案、连信号、按「卡片制作」页签起手。
	_tab_buttons = [
		{"id": "maker", "btn": _tab_maker_btn},
		{"id": "deck", "btn": _tab_deck_btn},
	]
	_bind_texts()
	_bind_actions()
	_show_tab(_tab)


## 把 .tscn 里的占位文案换成当前语言的文案（与旧 _ready / _add_tab 里 UiText.t 的 key 一一对应）。
func _bind_texts() -> void:
	_back_btn.text = UiText.t("menu_back")
	_tab_maker_btn.text = UiText.t("workshop_tab_maker")
	_tab_deck_btn.text = UiText.t("workshop_tab_deck")
	_hint.text = UiText.t("menu_workshop_hint")


## 信号连线（原来在 _ready / _add_tab 里创建按钮时 connect，现在绑到 .tscn 的固定节点上）。
func _bind_actions() -> void:
	_back_btn.pressed.connect(func() -> void:
		get_tree().change_scene_to_file("res://scenes/main_menu.tscn"))
	_tab_maker_btn.pressed.connect(func() -> void: _show_tab("maker"))
	_tab_deck_btn.pressed.connect(func() -> void: _show_tab("deck"))


## 切页签：真正懒加载 —— 第一次点才实例化那个场景，
## 避免一进来就把两个大工具都建出来（各自都要读全量数据表）。
func _show_tab(tab_id: String) -> void:
	_tab = tab_id
	for t in _tab_buttons:
		var d: Dictionary = t
		(d["btn"] as Button).button_pressed = (str(d["id"]) == tab_id)
	if _holder == null:
		return
	for c in _holder.get_children():
		(c as Node).visible = false
	var want: Control = _decks if tab_id == "deck" else _maker
	if want == null:
		want = _make_tool(tab_id)
		if want == null:
			return
		_holder.add_child(want)
		# 进树之后再铺满，否则拿到的是 (0,0) 的尺寸
		want.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		if tab_id == "deck":
			_decks = want
		else:
			_maker = want
	want.visible = true


func _make_tool(tab_id: String) -> Control:
	var path := DECK_SCENE if tab_id == "deck" else MAKER_SCENE
	var packed: PackedScene = load(path)
	if packed == null:
		var err := UiTheme.label(UiText.t("workshop_load_fail"), UiTheme.FONT_LG, UiTheme.ERR)
		err.set_anchors_preset(Control.PRESET_FULL_RECT)
		_holder.add_child(err)
		return null
	var node: Control = packed.instantiate()
	return node
