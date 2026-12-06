extends Control
## 卡牌工坊壳：内嵌 tools/unit_maker.tscn，顶部一条「返回主菜单」。
##
## 为什么套壳而不是直接把 unit_maker.tscn 设为主场景：
##   unit_maker 是独立调试工具，没有回程入口；套一层壳给玩家「进得来、出得去」，
##   且不用改 unit_maker 自身（它已被 13 项自检锁死，动它会连锁红）。

const MAKER_SCENE := "res://tools/unit_maker.tscn"

var _maker: Control = null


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

	var hint := UiTheme.label(UiText.t("menu_workshop_hint"), UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(hint)

	# 内嵌制作器（占余下全部空间）
	var holder := Control.new()
	holder.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.set_anchor_and_offset(SIDE_TOP, 44.0, 0.0)
	add_child(holder)

	var packed: PackedScene = load(MAKER_SCENE)
	if packed != null:
		_maker = packed.instantiate()
		_maker.set_anchors_preset(Control.PRESET_FULL_RECT)
		holder.add_child(_maker)
	else:
		var err := UiTheme.label(UiText.t("card_unnamed"), UiTheme.FONT_LG, UiTheme.ERR)
		holder.add_child(err)
