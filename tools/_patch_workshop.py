import io
import json

# ============================================================
# 修 6：主菜单加「卡牌工坊」入口 —— 集成 unit_maker（制作器）进主程序
# 用户：「把kards的配卡界面和你自己做的单位生成器也集成到主程序，并统一一下ui画风」
# ============================================================
p = 'data/tables/ui_text.json'
d = json.load(io.open(p, encoding='utf-8'))
d['texts']['menu_workshop'] = '卡牌工坊'
d['texts']['menu_workshop_hint'] = '打开卡牌制作器（独立窗口，改完回车刷新数据）'
io.open(p, 'w', encoding='utf-8', newline='\n').write(json.dumps(d, ensure_ascii=False, indent=2) + '\n')

p = 'src/ui/menu_screen.gd'
s = io.open(p, encoding='utf-8').read()

old = '''\tvar q := Button.new()
\tq.text = UiText.t("menu_quit")
'''
new = '''\tvar ws := Button.new()
\tws.text = UiText.t("menu_workshop")
\tws.custom_minimum_size = Vector2(150, 48)
\tws.pressed.connect(_on_workshop)
\tcol.add_child(ws)

\tvar q := Button.new()
\tq.text = UiText.t("menu_quit")
'''
assert old in s, 'quit button anchor'
s = s.replace(old, new, 1)

anchor = '''func _make_deck_panel(pos: Vector2, sz: Vector2, decks: Array) -> Label:'''
helper = '''## 打开卡牌制作器（tools/unit_maker.tscn，独立场景）。
## 与主程序同一套 UiTheme（unit_maker 自己也用 UiTheme），画风天然统一。
## 用 change_scene 而不是 OS.execute：同一窗口、能直接返回，路径不依赖打包方式。
func _on_workshop() -> void:
\tget_tree().change_scene_to_file("res://scenes/workshop.tscn")


'''
assert anchor in s
s = s.replace(anchor, helper + anchor, 1)
io.open(p, 'w', encoding='utf-8', newline='').write(s)
print('menu workshop button added')

# workshop 场景 = 包一层「返回主菜单」的壳，内嵌 unit_maker 场景
shell = '''[gd_scene load_steps=3 format=3]

[ext_resource type="Script" path="res://src/ui/workshop_shell.gd" id="1"]
[ext_resource type="PackedScene" path="res://tools/unit_maker.tscn" id="2"]

[node name="Workshop" type="Control"]
layout_mode = 3
anchors_preset = 15
anchor_right = 1.0
anchor_bottom = 1.0
script = ExtResource("1")

[node name="Maker" parent="." instance=ExtResource("2")]
layout_mode = 1
anchors_preset = 15
anchor_right = 1.0
anchor_bottom = 1.0
'''
io.open('scenes/workshop.tscn', 'w', encoding='utf-8', newline='\n').write(shell)
print('scenes/workshop.tscn written')

shell_gd = '''extends Control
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
'''
io.open('src/ui/workshop_shell.gd', 'w', encoding='utf-8', newline='\n').write(shell_gd)
print('src/ui/workshop_shell.gd written')

# ui_text 加 menu_back
d = json.load(io.open(p, encoding='utf-8'))
d['texts']['menu_back'] = '返回主菜单'
io.open(p, 'w', encoding='utf-8', newline='\n').write(json.dumps(d, ensure_ascii=False, indent=2) + '\n')
print('menu_back added')
