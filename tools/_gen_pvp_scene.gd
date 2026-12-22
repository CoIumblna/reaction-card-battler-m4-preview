extends SceneTree
## 局域网对战大厅 scenes/pvp.tscn 的初版生成器（留档 + 可选重建工具）。
##
## 运行：godot --headless --path . --script res://tools/_gen_pvp_scene.gd
## 运行时不需要这个脚本（游戏只读 .tscn）。
## 注意：重新运行会【覆盖】scenes/pvp.tscn；在编辑器里手工调过布局后就不要再跑它。
##
## 结构来源：迁移前 src/ui/pvp_screen.gd 的 _build()。
## 静态骨架：底色 / 标题副标题 / 大厅面板（IP、端口、创建/加入、状态）/ 返回按钮 /
##           牌桌读数区（BoardBox、HQ、能量、手牌、操作列、日志）全部进 .tscn 并命名；
## 运行时脚本只做 @onready 绑定 + 当前语言文案 + 端口初值 + 信号连接。
## 数据驱动、运行时才出现在场景里的：BoardBox/ActionBox 里的行与动作按钮、状态文本、牌桌读数文本、日志。

const SCENE_PATH := "res://scenes/pvp.tscn"

var _root: Control


func _initialize() -> void:
	_root = Control.new()
	_root.name = "PvpScreen"
	_root.set_script(load("res://src/ui/pvp_screen.gd"))
	_root.anchor_right = 1.0
	_root.anchor_bottom = 1.0
	_root.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_root.grow_vertical = Control.GROW_DIRECTION_BOTH
	# 编辑器预览用：把 UiTheme.make_theme() 的结果烘进场景（运行时脚本 _ready 里仍会重新 make_theme()）。
	_root.theme = UiTheme.make_theme()

	_build_static()
	_own(_root)

	var ps := PackedScene.new()
	var err := ps.pack(_root)
	if err != OK:
		printerr("[GEN] pack failed: ", err)
		quit(1)
		return
	err = ResourceSaver.save(ps, SCENE_PATH)
	if err != OK:
		printerr("[GEN] save failed: ", err)
		quit(1)
		return
	_normalize_scene(SCENE_PATH)
	print("[GEN] saved ", SCENE_PATH)
	_root.free()
	quit(0)


func _own(n: Node) -> void:
	for c in n.get_children():
		c.owner = _root
		_own(c)


# ---------------------------------------------------------------- 静态骨架（逐行对应旧 _build()）

func _build_static() -> void:
	var bg := ColorRect.new()
	bg.name = "Background"
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = UiTheme.BG
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(bg)

	var title := UiTheme.label(UiText.t("pvp_title"), UiTheme.FONT_XXL, UiTheme.TEXT)
	title.name = "Title"
	title.position = Vector2(80, 44)
	_root.add_child(title)

	var sub := UiTheme.label(UiText.t("pvp_subtitle"), UiTheme.FONT_MD, UiTheme.TEXT_DIM)
	sub.name = "Subtitle"
	sub.position = Vector2(82, 88)
	_root.add_child(sub)

	# ---------------- 大厅面板
	var panel := PanelContainer.new()
	panel.name = "LobbyPanel"
	var sb := StyleBoxFlat.new()
	sb.bg_color = UiTheme.PANEL
	sb.set_corner_radius_all(10)
	sb.set_border_width_all(1)
	sb.border_color = UiTheme.LINE
	sb.set_content_margin_all(16)
	panel.add_theme_stylebox_override("panel", sb)
	panel.position = Vector2(80, 130)
	panel.size = Vector2(560, 250)
	_root.add_child(panel)

	var col := VBoxContainer.new()
	col.name = "LobbyCol"
	col.add_theme_constant_override("separation", 10)
	panel.add_child(col)

	var ip_row := HBoxContainer.new()
	ip_row.name = "IpRow"
	ip_row.add_theme_constant_override("separation", 8)
	col.add_child(ip_row)
	var ip_tag := UiTheme.label(UiText.t("pvp_ip"), UiTheme.FONT_MD, UiTheme.TEXT_DIM)
	ip_tag.name = "IpTag"
	ip_tag.custom_minimum_size = Vector2(120, 0)
	ip_row.add_child(ip_tag)
	var ip_edit := LineEdit.new()
	ip_edit.name = "IpEdit"
	ip_edit.text = "127.0.0.1"
	ip_edit.custom_minimum_size = Vector2(240, 36)
	ip_row.add_child(ip_edit)

	var port_row := HBoxContainer.new()
	port_row.name = "PortRow"
	port_row.add_theme_constant_override("separation", 8)
	col.add_child(port_row)
	var port_tag := UiTheme.label(UiText.t("pvp_port"), UiTheme.FONT_MD, UiTheme.TEXT_DIM)
	port_tag.name = "PortTag"
	port_tag.custom_minimum_size = Vector2(120, 0)
	port_row.add_child(port_tag)
	var port_edit := LineEdit.new()
	port_edit.name = "PortEdit"
	# 编辑器预览用当前配置端口；运行时 _bind_values() 会按 NetLink.configured_port() 重新填。
	port_edit.text = str(NetLink.configured_port())
	port_edit.custom_minimum_size = Vector2(120, 36)
	port_row.add_child(port_edit)

	var btn_row := HBoxContainer.new()
	btn_row.name = "ButtonRow"
	btn_row.add_theme_constant_override("separation", 10)
	col.add_child(btn_row)
	var host_btn := Button.new()
	host_btn.name = "HostButton"
	host_btn.text = UiText.t("pvp_button_host")
	host_btn.custom_minimum_size = Vector2(160, 44)
	btn_row.add_child(host_btn)
	var join_btn := Button.new()
	join_btn.name = "JoinButton"
	join_btn.text = UiText.t("pvp_button_join")
	join_btn.custom_minimum_size = Vector2(160, 44)
	btn_row.add_child(join_btn)

	var status_label := UiTheme.label(UiText.t("pvp_status_idle"), UiTheme.FONT_MD, UiTheme.WARN)
	status_label.name = "StatusLabel"
	col.add_child(status_label)

	var back_btn := Button.new()
	back_btn.name = "BackButton"
	back_btn.text = UiText.t("pvp_button_back")
	back_btn.custom_minimum_size = Vector2(150, 44)
	back_btn.position = Vector2(1090, 700)
	_root.add_child(back_btn)

	# ---------------- 牌桌区（连上之后才用；行/按钮/读数文本都是运行时填）
	var board_box := VBoxContainer.new()
	board_box.name = "BoardBox"
	board_box.add_theme_constant_override("separation", 6)
	board_box.position = Vector2(680, 130)
	board_box.size = Vector2(500, 320)
	_root.add_child(board_box)

	var hq_label := UiTheme.label("", UiTheme.FONT_LG, UiTheme.TEXT)
	hq_label.name = "HqLabel"
	hq_label.position = Vector2(680, 460)
	_root.add_child(hq_label)

	var energy_label := UiTheme.label("", UiTheme.FONT_MD, UiTheme.ACCENT)
	energy_label.name = "EnergyLabel"
	energy_label.position = Vector2(680, 492)
	_root.add_child(energy_label)

	var hand_label := UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	hand_label.name = "HandLabel"
	hand_label.position = Vector2(680, 520)
	_root.add_child(hand_label)

	var action_box := VBoxContainer.new()
	action_box.name = "ActionBox"
	action_box.add_theme_constant_override("separation", 6)
	action_box.position = Vector2(80, 400)
	action_box.size = Vector2(560, 340)
	_root.add_child(action_box)

	var log_label := UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	log_label.name = "LogLabel"
	log_label.position = Vector2(80, 750)
	log_label.size = Vector2(1160, 40)
	_root.add_child(log_label)


# ---------------------------------------------------------------- 保存后文本归一化

func _normalize_scene(path: String) -> void:
	var f := FileAccess.open(path, FileAccess.READ)
	var t := f.get_as_text()
	f.close()
	var re := RegEx.new()
	re.compile(" unique_id=\\d+")
	t = re.sub(t, "", true)
	t = t.replace("[gd_scene format=3]", "[gd_scene format=3 uid=\"uid://cpvpscene00001\"]")
	# 根节点：Full Rect 预设
	t = t.replace("[node name=\"PvpScreen\" type=\"Control\"]\nlayout_mode = 3\nanchors_preset = 0\n",
		"[node name=\"PvpScreen\" type=\"Control\"]\nlayout_mode = 3\nanchors_preset = 15\n")
	# 自由摆位 / 容器内节点：保持原数值，只把编辑器模式标成 Anchors（自由摆位）
	t = t.replace("layout_mode = 0\n", "layout_mode = 1\n")
	# 全屏铺满的 Background：原 set_anchors_preset(PRESET_FULL_RECT) → Full Rect 预设
	t = t.replace("[node name=\"Background\" type=\"ColorRect\" parent=\".\"]\nlayout_mode = 1\nanchor_right = 1.0\nanchor_bottom = 1.0\n",
		"[node name=\"Background\" type=\"ColorRect\" parent=\".\"]\nlayout_mode = 1\nanchors_preset = 15\nanchor_right = 1.0\nanchor_bottom = 1.0\n")
	var out := FileAccess.open(path, FileAccess.WRITE)
	out.store_string(t)
	out.close()
	print("[GEN] normalized ", path)
