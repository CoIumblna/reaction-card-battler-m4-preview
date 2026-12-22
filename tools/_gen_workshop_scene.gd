extends SceneTree
## 卡牌工坊壳 scenes/workshop.tscn 的初版生成器（留档 + 可选重建工具）。
##
## 运行：godot --headless --path . --script res://tools/_gen_workshop_scene.gd
## 运行时不需要这个脚本（游戏只读 .tscn）。
## 注意：重新运行会【覆盖】scenes/workshop.tscn；在编辑器里手工调过布局后就不要再跑它。
##
## 结构来源：迁移前 src/ui/workshop_shell.gd 的 _ready() / _add_tab()。
## 静态骨架 = 顶栏（返回按钮 + 两个页签 + 提示） + 内嵌区 Holder + 原 workshop.tscn 里的 Maker 实例；
## 运行时脚本只负责：绑节点、填当前语言文案、连信号、懒加载工具场景塞进 Holder。
## 与旧版的唯一差别：节点有了名字、进了 .tscn；子节点顺序 / 锚点 / 属性与原 _ready() 逐个一致。

const SCENE_PATH := "res://scenes/workshop.tscn"

var _root: Control


func _initialize() -> void:
	_root = Control.new()
	_root.name = "Workshop"
	_root.set_script(load("res://src/ui/workshop_shell.gd"))
	_root.anchor_right = 1.0
	_root.anchor_bottom = 1.0

	# ---- 原 workshop.tscn 里就有的内嵌实例：保留（脚本不看它，但它原本就在树里，行为等价要留）
	var maker_ps: PackedScene = load("res://tools/unit_maker.tscn")
	var maker: Control = maker_ps.instantiate()
	maker.name = "Maker"
	maker.anchor_right = 1.0
	maker.anchor_bottom = 1.0
	_root.add_child(maker)
	maker.owner = _root

	# ---- TopBar: 原 _ready() 里的 bar（PanelContainer, TOP_WIDE, 高 44）
	var bar := PanelContainer.new()
	bar.name = "TopBar"
	bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	bar.custom_minimum_size = Vector2(0, 44)
	_root.add_child(bar)

	var row := HBoxContainer.new()
	row.name = "Row"
	row.add_theme_constant_override("separation", 12)
	bar.add_child(row)

	var back := Button.new()
	back.name = "BackButton"
	back.text = UiText.t("menu_back")
	back.custom_minimum_size = Vector2(120, 32)
	row.add_child(back)

	_add_tab(row, "TabMaker", "workshop_tab_maker", "maker")
	_add_tab(row, "TabDeck", "workshop_tab_deck", "deck")

	var hint := UiTheme.label(UiText.t("menu_workshop_hint"), UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	hint.name = "Hint"
	hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(hint)

	# ---- Holder: 内嵌区（原 _ready() 里 add_child 后再设 FULL_RECT + offset_top=44）
	var holder := Control.new()
	holder.name = "Holder"
	_root.add_child(holder)
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.offset_top = 44.0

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


## 原 _add_tab(row, key, tab_id) 的静态版：两个页签按钮的 toggle_mode / 初始按下态照旧。
func _add_tab(row: Node, node_name: String, key: String, tab_id: String) -> void:
	var b := Button.new()
	b.name = node_name
	b.text = UiText.t(key)
	b.toggle_mode = true
	b.custom_minimum_size = Vector2(120, 32)
	b.button_pressed = (tab_id == "maker")
	row.add_child(b)


## 只把「自己的」节点挂到根 owner 上；内嵌实例（Maker）的内部子节点 owner 是实例根，跳过。
func _own(n: Node) -> void:
	for c in n.get_children():
		if c.owner != null:
			continue
		c.owner = _root
		_own(c)


func _normalize_scene(path: String) -> void:
	var f := FileAccess.open(path, FileAccess.READ)
	var t := f.get_as_text()
	f.close()
	var re := RegEx.new()
	re.compile(" unique_id=\\d+")
	t = re.sub(t, "", true)
	# Maker 实例是原样引入的，不需要在实例节点上重复写一遍 script（原 workshop.tscn 里也没有）
	# 这个 id 是脚本资源，不稳定；只删紧跟 Maker 节点段里、tools/unit_maker.gd 的那条
	var lines := t.split("\n")
	var out: Array = []
	var in_maker := false
	var maker_script_res := ""
	for i in range(lines.size()):
		var ln := str(lines[i])
		if ln.begins_with("[ext_resource") and ln.find("res://tools/unit_maker.gd") >= 0:
			var m := RegEx.new()
			m.compile("id=\"([^\"]+)\"")
			var mm := m.search(ln)
			if mm != null:
				maker_script_res = mm.get_string(1)
			continue
		if ln.begins_with("[node "):
			in_maker = ln.find("name=\"Maker\"") >= 0 and ln.find("instance=") >= 0
		if in_maker and maker_script_res != "" and ln == "script = ExtResource(\"%s\")" % maker_script_res:
			continue
		out.append(ln)
	t = "\n".join(out)
	# 自由摆位的节点标成编辑器 Anchors 模式（数值不变）
	t = t.replace("layout_mode = 0\n", "layout_mode = 1\n")
	# 根节点：按原 .tscn 的写法标全屏锚点预设
	t = t.replace("[node name=\"Workshop\" type=\"Control\"]\nlayout_mode = 3\nanchors_preset = 0\n",
		"[node name=\"Workshop\" type=\"Control\"]\nlayout_mode = 3\nanchors_preset = 15\n")
	# TopBar：原 bar.set_anchors_preset(TOP_WIDE) → 编辑器里的 TOP_WIDE 预设（10）
	t = t.replace("[node name=\"TopBar\" type=\"PanelContainer\" parent=\".\"]\ncustom_minimum_size = Vector2(0, 44)\nlayout_mode = 1\nanchor_right = 1.0\n",
		"[node name=\"TopBar\" type=\"PanelContainer\" parent=\".\"]\ncustom_minimum_size = Vector2(0, 44)\nlayout_mode = 1\nanchors_preset = 10\nanchor_right = 1.0\n")
	# Holder：原 set_anchors_and_offsets_preset(FULL_RECT) + offset_top=44 → Full Rect 预设
	t = t.replace("[node name=\"Holder\" type=\"Control\" parent=\".\"]\nanchors_preset = 0\nanchor_right = 1.0\nanchor_bottom = 1.0\noffset_top = 44.0\n",
		"[node name=\"Holder\" type=\"Control\" parent=\".\"]\nlayout_mode = 1\nanchors_preset = 15\nanchor_right = 1.0\nanchor_bottom = 1.0\noffset_top = 44.0\n")
	var out2 := FileAccess.open(path, FileAccess.WRITE)
	out2.store_string(t)
	out2.close()
	print("[GEN] normalized ", path)
