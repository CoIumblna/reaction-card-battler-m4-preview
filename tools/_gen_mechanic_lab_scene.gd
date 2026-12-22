extends SceneTree
## 机制测试场 scenes/mechanic_lab.tscn 的初版生成器（留档 + 可选重建工具）。
##
## 运行：godot --headless --path . --script res://tools/_gen_mechanic_lab_scene.gd
## 运行时不需要这个脚本（游戏只读 .tscn）。
## 注意：重新运行会【覆盖】scenes/mechanic_lab.tscn；在编辑器里手工调过布局后就不要再跑它。
##
## 结构来源：迁移前 src/ui/mechanic_lab.gd 的 _build_ui() / _build_sidebar() /
##           _build_topbar() / _build_stage() / _build_log_panel() / _box_style()。
##
## 静态骨架（都进 .tscn，有名字）：
##   Background / BackgroundTex / InfoCard/InfoCol/{CurrentTitle, CurLabel} / StateLabel /
##   Side/SideCol/{SideTitle, SideHint, SideScroll/SideList/...} / TopBar/TopRow/... / LogPanel/LogVBox/...
##   SideList 下 5 组 Head_<cat> + Grid_<cat>，47 个按钮 Btn_<kind>（两列）。
## 运行时才挂进树的节点（脚本按旧顺序插回 / 追加）：
##   BoardView（src/ui/board_view.gd，位置 330,62；必须排在面板/左栏之前，否则它的命中区会吃掉左栏点击）
##   FxLayer  （src/ui/fx_layer.gd，最后追加，z_index 自己给 65）
##
## CATEGORIES 与 mechanic_lab.gd 的 const CATEGORIES 必须一致（分组 / 成员 / 顺序）：
## 运行时 _bind_texts() 按 CATEGORIES 找 Head_<cat> / Grid_<cat> / Btn_<kind> 并连信号。
## 改了运行时常量后重跑本生成器（或在编辑器里同步改节点名）。

const SCENE_PATH := "res://scenes/mechanic_lab.tscn"

# ---- 版面常量（与 mechanic_lab.gd 同名同值）
const SIDE_W := 300.0
const TOP_H := 54.0
const BOARD_POS := Vector2(330.0, 62.0)
const RIGHT_X := 1002.0
const RIGHT_W := 270.0
const INFO_Y := 62.0
const INFO_H := 300.0
const STATE_Y := 372.0
const STATE_H := 168.0
const LOG_X := 330.0
const LOG_Y := 552.0
const LOG_W := 942.0
const LOG_H := 236.0

## 分组（与 mechanic_lab.gd 的 CATEGORIES 完全一致）
const CATEGORIES := [
	{"key": "lab_cat_damage", "members": [
		"damage", "splash", "drain", "reflect", "push_back",
		"blood_pact", "verdict", "execute"]},
	{"key": "lab_cat_heal", "members": [
		"heal", "shield", "stat_mod", "bulwark", "advocate",
		"nightsoul", "reduce_damage"]},
	{"key": "lab_cat_element", "members": [
		"element_shift", "aura_drain", "chain", "purge"]},
	{"key": "lab_cat_summon", "members": [
		"summon", "resurrect", "equip"]},
	{"key": "lab_cat_mechanic", "members": [
		"draw", "deny_draw", "add_card", "no_counter", "forbid_move",
		"ramp", "mill", "insight", "swap_hand", "tutor_type",
		"akasha", "tutor_high", "intel_pick", "suppress", "bounce",
		"seal", "taunt", "mirror", "steal_buff", "siphon",
		"mark", "sacrifice", "recall", "smoke", "reset_action"]},
]

var _root: Control


func _initialize() -> void:
	_root = Control.new()
	_root.name = "MechanicLab"
	_root.set_script(load("res://src/ui/mechanic_lab.gd"))
	_root.anchor_right = 1.0
	_root.anchor_bottom = 1.0
	_root.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_root.grow_vertical = Control.GROW_DIRECTION_BOTH
	# 编辑器预览用：把 UiTheme.make_theme() 的结果烘进场景（运行时脚本 _ready 里仍会重新 make_theme()）。
	_root.theme = UiTheme.make_theme()

	_build_background()
	_build_info_card()      # 旧 _build_stage() 的右栏
	_build_state_label()    # 旧 _build_stage() 的局面读数（紧跟 InfoCard 之后、Side 之前）
	_build_sidebar()
	_build_topbar()
	_build_log_panel()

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


## 与 mechanic_lab.gd 的 _box_style() 完全一致的深色面板底。
func _box_style(fill: Color, alpha: float, border: int, radius: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(fill.r, fill.g, fill.b, alpha)
	sb.set_corner_radius_all(radius)
	sb.set_border_width_all(border)
	sb.border_color = UiTheme.LINE
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb


# ---------------------------------------------------------------- 背景（旧 _build_ui 开头）

func _build_background() -> void:
	var bg := ColorRect.new()
	bg.name = "Background"
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = UiTheme.BG
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(bg)

	# 旧版：bg_battle.png 存在才挂贴图节点（仓库里有这张图，所以静态烘成 BackgroundTex）
	var bg_path := "res://assets/ui/bg_battle.png"
	if ResourceLoader.exists(bg_path):
		var res := load(bg_path)
		if res is Texture2D:
			var tex := TextureRect.new()
			tex.name = "BackgroundTex"
			tex.texture = res
			tex.set_anchors_preset(Control.PRESET_FULL_RECT)
			tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tex.stretch_mode = TextureRect.STRETCH_SCALE
			tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_root.add_child(tex)


# ---------------------------------------------------------------- 右侧舞台：当前机制（旧 _build_stage）

func _build_info_card() -> void:
	var card := Panel.new()
	card.name = "InfoCard"
	card.position = Vector2(RIGHT_X, INFO_Y)
	card.size = Vector2(RIGHT_W, INFO_H)
	card.add_theme_stylebox_override("panel", _box_style(UiTheme.PANEL, 0.92, 1, 6))
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(card)

	var ccol := VBoxContainer.new()
	ccol.name = "InfoCol"
	ccol.position = Vector2(8, 8)
	ccol.size = Vector2(RIGHT_W - 16.0, INFO_H - 16.0)
	ccol.add_theme_constant_override("separation", 6)
	card.add_child(ccol)

	var cur_title := UiTheme.label(UiText.t("lab_current"), UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	cur_title.name = "CurrentTitle"
	ccol.add_child(cur_title)

	var cur_label := UiTheme.label(UiText.t("lab_hint_pick"), UiTheme.FONT_MD, UiTheme.TEXT)
	cur_label.name = "CurLabel"
	cur_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	cur_label.custom_minimum_size = Vector2(RIGHT_W - 16.0, 120)
	ccol.add_child(cur_label)


func _build_state_label() -> void:
	var state_label := UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT)
	state_label.name = "StateLabel"
	state_label.position = Vector2(RIGHT_X, STATE_Y)
	state_label.size = Vector2(RIGHT_W, STATE_H)
	state_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_root.add_child(state_label)


# ---------------------------------------------------------------- 左侧：标题 + 5 组 + 47 个按钮（旧 _build_sidebar）

func _build_sidebar() -> void:
	var side := Panel.new()
	side.name = "Side"
	side.position = Vector2(0, 0)
	side.size = Vector2(SIDE_W, 800)
	side.add_theme_stylebox_override("panel", _box_style(UiTheme.PANEL, 0.96, 0, 8))
	side.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(side)

	var col := VBoxContainer.new()
	col.name = "SideCol"
	col.position = Vector2(12, 10)
	col.size = Vector2(SIDE_W - 24.0, 780)
	col.add_theme_constant_override("separation", 6)
	side.add_child(col)

	var title := UiTheme.label(UiText.t("lab_title"), UiTheme.FONT_LG, UiTheme.ACCENT)
	title.name = "SideTitle"
	col.add_child(title)

	var hint := UiTheme.label(UiText.t("lab_hint"), UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	hint.name = "SideHint"
	hint.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	hint.custom_minimum_size = Vector2(SIDE_W - 24.0, 34)
	col.add_child(hint)

	var scroll := ScrollContainer.new()
	scroll.name = "SideScroll"
	scroll.custom_minimum_size = Vector2(SIDE_W - 24.0, 690)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)

	var list := VBoxContainer.new()
	list.name = "SideList"
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	scroll.add_child(list)

	for cat in CATEGORIES:
		var key := str(cat.get("key", ""))
		var suffix := key.trim_prefix("lab_cat_")
		var head := UiTheme.label(UiText.t(key), UiTheme.FONT_MD, UiTheme.WARN)
		head.name = "Head_" + suffix
		head.custom_minimum_size = Vector2(SIDE_W - 32.0, 22)
		list.add_child(head)
		var grid := GridContainer.new()
		grid.name = "Grid_" + suffix
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 6)
		grid.add_theme_constant_override("v_separation", 5)
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		list.add_child(grid)
		for k in cat.get("members", []):
			var kind := str(k)
			var btn := Button.new()
			btn.name = "Btn_" + kind
			btn.text = UiText.t("lab_m_" + kind)
			btn.tooltip_text = kind
			btn.add_theme_font_size_override("font_size", UiTheme.FONT_SM)
			btn.custom_minimum_size = Vector2(128, 30)
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			grid.add_child(btn)


# ---------------------------------------------------------------- 顶栏（旧 _build_topbar）

func _build_topbar() -> void:
	var top := Panel.new()
	top.name = "TopBar"
	top.position = Vector2(SIDE_W, 0)
	top.size = Vector2(1280.0 - SIDE_W, TOP_H)
	top.add_theme_stylebox_override("panel", _box_style(UiTheme.PANEL_HI, 0.97, 0, 0))
	_root.add_child(top)

	var row := HBoxContainer.new()
	row.name = "TopRow"
	row.position = Vector2(14, 10)
	row.size = Vector2(1280.0 - SIDE_W - 28.0, 34)
	row.add_theme_constant_override("separation", 14)
	top.add_child(row)

	var t := UiTheme.label(UiText.t("lab_title"), UiTheme.FONT_LG, UiTheme.TEXT)
	t.name = "TopTitle"
	row.add_child(t)

	var fired_label := UiTheme.label("", UiTheme.FONT_MD, UiTheme.ACCENT)
	fired_label.name = "FiredLabel"
	row.add_child(fired_label)

	var spacer := Control.new()
	spacer.name = "TopSpacer"
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	var reset_btn := Button.new()
	reset_btn.name = "ResetButton"
	reset_btn.text = UiText.t("lab_reset")
	reset_btn.custom_minimum_size = Vector2(120, 32)
	row.add_child(reset_btn)

	var back := Button.new()
	back.name = "BackButton"
	back.text = UiText.t("lab_back")
	back.custom_minimum_size = Vector2(130, 32)
	row.add_child(back)


# ---------------------------------------------------------------- 战报面板（旧 _build_log_panel）

func _build_log_panel() -> void:
	var panel := PanelContainer.new()
	panel.name = "LogPanel"
	panel.add_theme_stylebox_override("panel",
		_box_style(UiTheme.PANEL, 0.94, 1, 6))
	panel.position = Vector2(LOG_X, LOG_Y)
	panel.size = Vector2(LOG_W, LOG_H)
	_root.add_child(panel)

	var col := VBoxContainer.new()
	col.name = "LogVBox"
	col.add_theme_constant_override("separation", 6)
	panel.add_child(col)

	var log_title := UiTheme.label(UiText.t("lab_log"), UiTheme.FONT_MD, UiTheme.ACCENT)
	log_title.name = "LogTitle"
	col.add_child(log_title)

	var log_scroll := ScrollContainer.new()
	log_scroll.name = "LogScroll"
	log_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(log_scroll)

	var log_label := UiTheme.label("", UiTheme.FONT_SM, Color(0.88, 0.85, 0.78, 1.0))
	log_label.name = "LogLabel"
	log_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	log_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	log_scroll.add_child(log_label)


# ---------------------------------------------------------------- 保存后文本归一化

func _normalize_scene(path: String) -> void:
	var f := FileAccess.open(path, FileAccess.READ)
	var t := f.get_as_text()
	f.close()
	var re := RegEx.new()
	re.compile(" unique_id=\\d+")
	t = re.sub(t, "", true)
	t = t.replace("[gd_scene format=3]", "[gd_scene format=3 uid=\"uid://cmechlabscene01\"]")
	# 根节点：Full Rect 预设
	t = t.replace("[node name=\"MechanicLab\" type=\"Control\"]\nlayout_mode = 3\nanchors_preset = 0\n",
		"[node name=\"MechanicLab\" type=\"Control\"]\nlayout_mode = 3\nanchors_preset = 15\n")
	# 自由摆位 / 容器内节点：保持原数值，只把编辑器模式标成 Anchors（自由摆位）
	t = t.replace("layout_mode = 0\n", "layout_mode = 1\n")
	# 全屏铺满的 Background / BackgroundTex：原 set_anchors_preset(PRESET_FULL_RECT) → Full Rect 预设
	t = t.replace("[node name=\"Background\" type=\"ColorRect\" parent=\".\"]\nlayout_mode = 1\nanchor_right = 1.0\nanchor_bottom = 1.0\n",
		"[node name=\"Background\" type=\"ColorRect\" parent=\".\"]\nlayout_mode = 1\nanchors_preset = 15\nanchor_right = 1.0\nanchor_bottom = 1.0\n")
	t = t.replace("[node name=\"BackgroundTex\" type=\"TextureRect\" parent=\".\"]\nlayout_mode = 1\nanchor_right = 1.0\nanchor_bottom = 1.0\n",
		"[node name=\"BackgroundTex\" type=\"TextureRect\" parent=\".\"]\nlayout_mode = 1\nanchors_preset = 15\nanchor_right = 1.0\nanchor_bottom = 1.0\n")
	var out := FileAccess.open(path, FileAccess.WRITE)
	out.store_string(t)
	out.close()
	print("[GEN] normalized ", path)
