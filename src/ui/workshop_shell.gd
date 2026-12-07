extends Control
## 卡牌工坊壳：顶部一条「返回主菜单」+ 两个页签（卡片制作 / 牌组构筑）。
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
var _holder: Control = null
var _tab_buttons: Array = []
var _tab := "maker"


func _ready() -> void:
	var bar := PanelContainer.new()
	bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	bar.custom_minimum_size = Vector2(0, 44)
	add_child(bar)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	bar.add_child(row)

	var back := Button.new()
	back.text = UiText.t("menu_back")
	back.custom_minimum_size = Vector2(120, 32)
	back.pressed.connect(func() -> void:
		get_tree().change_scene_to_file("res://scenes/main_menu.tscn"))
	row.add_child(back)

	_add_tab(row, "workshop_tab_maker", "maker")
	_add_tab(row, "workshop_tab_deck", "deck")

	var hint := UiTheme.label(UiText.t("menu_workshop_hint"), UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(hint)

	# 内嵌区（占余下全部空间）
	_holder = Control.new()
	# 先 add_child 再定 anchor —— set_anchors_preset 只改 anchor 不动 offset，
	# 父子尺寸都还没算出来时 size 会停在 (0,0)，内嵌工具就会被压成 0 高。
	add_child(_holder)
	_holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_holder.offset_top = 44.0

	_show_tab("maker")


func _add_tab(row: Node, key: String, tab_id: String) -> void:
	var b := Button.new()
	b.text = UiText.t(key)
	b.toggle_mode = true
	b.custom_minimum_size = Vector2(120, 32)
	b.button_pressed = (tab_id == _tab)
	b.pressed.connect(func() -> void: _show_tab(tab_id))
	row.add_child(b)
	_tab_buttons.append({"id": tab_id, "btn": b})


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
