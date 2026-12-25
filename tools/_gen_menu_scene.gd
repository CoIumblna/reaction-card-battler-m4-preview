extends SceneTree
## 主菜单 .tscn 的初版生成器（留档 + 可选重建工具）：把静态骨架写进 scenes/main_menu.tscn。
## 运行：godot --headless --path . --script res://tools/_gen_menu_scene.gd
## 运行时不需要这个脚本（游戏只读 .tscn）。注意：重新运行会【覆盖】scenes/main_menu.tscn，
## 一旦你在编辑器里手工调过布局，就不要再跑它；要重建请先备份。

const W := 1280.0
const H := 800.0

var _root: Control
var font_bold: SystemFont
var font_regular: SystemFont


func _initialize() -> void:
	font_regular = SystemFont.new()
	font_regular.font_names = PackedStringArray(UiTheme.FONT_NAMES)
	font_regular.allow_system_fallback = true
	font_bold = SystemFont.new()
	font_bold.font_names = PackedStringArray(UiTheme.FONT_NAMES)
	font_bold.font_weight = 700
	font_bold.allow_system_fallback = true

	_root = Control.new()
	_root.name = "MainMenu"
	_root.set_script(load("res://src/ui/menu_screen.gd"))
	_root.anchor_right = 1.0
	_root.anchor_bottom = 1.0
	_root.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_root.grow_vertical = Control.GROW_DIRECTION_BOTH

	_build_background()
	_build_art()
	_build_header()
	_build_deck_panel()
	_build_level_panel()
	_build_right_buttons()

	_own(_root)
	var ps := PackedScene.new()
	var err := ps.pack(_root)
	if err != OK:
		printerr("[GEN] pack failed: ", err)
		quit(1)
		return
	err = ResourceSaver.save(ps, "res://scenes/main_menu.tscn")
	if err != OK:
		printerr("[GEN] save failed: ", err)
		quit(1)
		return
	_normalize_scene("res://scenes/main_menu.tscn")
	print("[GEN] saved res://scenes/main_menu.tscn")
	_root.free()
	quit(0)


# ---------------------------------------------------------------- helpers

func _add(parent: Node, n: Node, nm: String) -> Node:
	n.name = nm
	parent.add_child(n)
	return n


func _own(n: Node) -> void:
	for c in n.get_children():
		c.owner = _root
		_own(c)


func _fixed(c: Control, x: float, y: float, w: float, h: float) -> void:
	c.anchor_left = 0.0
	c.anchor_top = 0.0
	c.anchor_right = 0.0
	c.anchor_bottom = 0.0
	c.offset_left = x
	c.offset_top = y
	c.offset_right = x + w
	c.offset_bottom = y + h


func _full(c: Control) -> void:
	c.anchor_left = 0.0
	c.anchor_top = 0.0
	c.anchor_right = 1.0
	c.anchor_bottom = 1.0
	c.offset_left = 0.0
	c.offset_top = 0.0
	c.offset_right = 0.0
	c.offset_bottom = 0.0


func _radial_texture(c0: Color, c1: Color, c2: Color, mid: float,
		from: Vector2, to: Vector2, tw: int = 1280, th: int = 800) -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, mid, 1.0])
	g.colors = PackedColorArray([c0, c1, c2])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = tw
	t.height = th
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = from
	t.fill_to = to
	return t


# ---------------------------------------------------------------- 背景

func _build_background() -> void:
	var tint := ColorRect.new()
	tint.color = UiTheme.BG
	tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_full(tint)
	_add(_root, tint, "BackgroundTint")

	var bg := TextureRect.new()
	bg.texture = load("res://assets/ui/bg_menu.png")
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_full(bg)
	_add(_root, bg, "Background")

	# 左上角一束暖光（像台灯照在旧木桌上）
	var glow := TextureRect.new()
	glow.texture = _radial_texture(
		Color(0.93, 0.70, 0.40, 0.30), Color(0.52, 0.36, 0.19, 0.10), Color(0, 0, 0, 0),
		0.50, Vector2(0.30, 0.06), Vector2(0.94, 0.06))
	glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glow.stretch_mode = TextureRect.STRETCH_SCALE
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_full(glow)
	_add(_root, glow, "BackdropGlow")

	# 四周压暗（暗角），把视线收到中间的牌桌
	var vig := TextureRect.new()
	vig.texture = _radial_texture(
		Color(0.02, 0.016, 0.012, 0.0), Color(0.02, 0.016, 0.012, 0.10), Color(0.02, 0.016, 0.012, 0.62),
		0.55, Vector2(0.5, 0.46), Vector2(1.0, 0.46))
	vig.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	vig.stretch_mode = TextureRect.STRETCH_SCALE
	vig.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_full(vig)
	_add(_root, vig, "BackdropVignette")


# ---------------------------------------------------------------- 右下角的三张「手牌」装饰

func _build_art() -> void:
	var art := Control.new()
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_full(art)
	_add(_root, art, "ArtShowcase")

	# 牌堆下的柔影
	var sh := TextureRect.new()
	sh.texture = _radial_texture(
		Color(0, 0, 0, 0.66), Color(0, 0, 0, 0.36), Color(0, 0, 0, 0.0),
		0.55, Vector2(0.5, 0.5), Vector2(1.0, 0.5), 400, 200)
	sh.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sh.stretch_mode = TextureRect.STRETCH_SCALE
	sh.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fixed(sh, 1000, 684, 320, 140)
	_add(art, sh, "FanShadow")

	_add_fan_card(art, "CardLeft", "res://assets/mini/g015.webp", Vector2(1106, 722), 0.58, -0.28)
	_add_fan_card(art, "CardRight", "res://assets/mini/g046.webp", Vector2(1198, 722), 0.58, 0.28)
	_add_fan_card(art, "CardCenter", "res://assets/mini/g034.webp", Vector2(1152, 708), 0.62, 0.0)


func _add_fan_card(parent: Node, nm: String, tex_path: String, center: Vector2, sc: float, rot: float) -> void:
	var tex: Texture2D = load(tex_path)
	var sz := tex.get_size() * sc
	var pos := center - sz * 0.5

	var shadow := TextureRect.new()
	shadow.texture = tex
	shadow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shadow.stretch_mode = TextureRect.STRETCH_SCALE
	shadow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shadow.modulate = Color(0, 0, 0, 0.5)
	_fixed(shadow, pos.x + 5, pos.y + 7, sz.x, sz.y)
	shadow.pivot_offset = sz * 0.5
	shadow.rotation = rot
	_add(parent, shadow, nm + "Shadow")

	var card := TextureRect.new()
	card.texture = tex
	card.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	card.stretch_mode = TextureRect.STRETCH_SCALE
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.modulate = Color(0.96, 0.94, 0.90, 1.0)
	_fixed(card, pos.x, pos.y, sz.x, sz.y)
	card.pivot_offset = sz * 0.5
	card.rotation = rot
	_add(parent, card, nm)


# ---------------------------------------------------------------- 顶部金属横梁 + 标题

func _build_header() -> void:
	var header := Control.new()
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fixed(header, 0, 0, W, 122)
	_add(_root, header, "Header")

	var band := TextureRect.new()
	band.texture = load("res://assets/ui/strip_metal.png")
	band.modulate = Color(0.72, 0.65, 0.56, 0.96)
	band.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	band.stretch_mode = TextureRect.STRETCH_SCALE
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fixed(band, 0, 0, W, 118)
	_add(header, band, "Band")

	# 横梁下缘的黄铜线 + 投影
	var trim := ColorRect.new()
	trim.color = Color(0.72, 0.58, 0.32, 0.85)
	trim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fixed(trim, 0, 118, W, 2)
	_add(header, trim, "Trim")

	var trim_shadow := ColorRect.new()
	trim_shadow.color = Color(0, 0, 0, 0.55)
	trim_shadow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fixed(trim_shadow, 0, 120, W, 2)
	_add(header, trim_shadow, "TrimShadow")

	# 标题左侧的黄铜竖条
	var bar := Panel.new()
	var bar_sb := StyleBoxFlat.new()
	bar_sb.bg_color = Color(0.86, 0.69, 0.36, 1.0)
	bar_sb.set_corner_radius_all(3)
	bar_sb.shadow_color = Color(0, 0, 0, 0.5)
	bar_sb.shadow_size = 6
	bar_sb.shadow_offset = Vector2(0, 2)
	bar.add_theme_stylebox_override("panel", bar_sb)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fixed(bar, 48, 23, 6, 72)
	_add(header, bar, "TitleBar")

	var title := Label.new()
	title.text = "共鸣卡牌战"
	title.add_theme_font_override("font", font_bold)
	title.add_theme_font_size_override("font_size", 46)
	title.add_theme_color_override("font_color", Color(0.96, 0.92, 0.82))
	title.add_theme_color_override("font_outline_color", Color(0.05, 0.04, 0.03, 0.95))
	title.add_theme_constant_override("outline_size", 8)
	title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.65))
	title.add_theme_constant_override("shadow_offset_x", 0)
	title.add_theme_constant_override("shadow_offset_y", 5)
	title.add_theme_constant_override("shadow_outline_size", 8)
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fixed(title, 70, 12, 620, 66)
	_add(header, title, "Title")

	var sub := Label.new()
	sub.text = "选择对手开始一局"
	sub.add_theme_font_override("font", font_regular)
	sub.add_theme_font_size_override("font_size", 17)
	sub.add_theme_color_override("font_color", Color(0.78, 0.72, 0.60))
	sub.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	sub.add_theme_constant_override("shadow_offset_x", 1)
	sub.add_theme_constant_override("shadow_offset_y", 2)
	sub.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fixed(sub, 74, 82, 500, 26)
	_add(header, sub, "Subtitle")

	# 右上角一排元素徽记（火 / 水 / 雷 / 冰 / 风 / 岩 / 草）
	var elems := HBoxContainer.new()
	elems.add_theme_constant_override("separation", 10)
	elems.alignment = BoxContainer.ALIGNMENT_END
	elems.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fixed(elems, 902, 41, 332, 38)
	_add(header, elems, "ElementRow")
	for id in ["fire", "water", "lightning", "ice", "wind", "geo", "dendro"]:
		var ic := TextureRect.new()
		ic.texture = load("res://assets/ui/elem/%s.png" % id)
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ic.custom_minimum_size = Vector2(36, 36)
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ic.modulate = Color(1, 1, 1, 0.94)
		_add(elems, ic, "Elem_" + id)


# ---------------------------------------------------------------- 面板底样式

func _panel_sb() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.118, 0.106, 0.090, 0.955)
	sb.border_color = Color(0.46, 0.38, 0.26, 0.9)
	sb.set_border_width_all(1)
	sb.border_width_top = 2
	sb.set_corner_radius_all(8)
	sb.shadow_color = Color(0, 0, 0, 0.5)
	sb.shadow_size = 12
	sb.shadow_offset = Vector2(0, 5)
	sb.content_margin_left = 16.0
	sb.content_margin_right = 16.0
	sb.content_margin_top = 14.0
	sb.content_margin_bottom = 14.0
	return sb


func _section_title(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font_bold)
	l.add_theme_font_size_override("font_size", 22)
	l.add_theme_color_override("font_color", UiTheme.ACCENT)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.5))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 2)
	return l


func _rule() -> ColorRect:
	var r := ColorRect.new()
	r.color = Color(0.784, 0.635, 0.290, 0.32)
	r.custom_minimum_size = Vector2(0, 1)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


# ---------------------------------------------------------------- 左：牌组面板

func _build_deck_panel() -> void:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _panel_sb())
	_fixed(panel, 48, 140, 530, 620)
	_add(_root, panel, "DeckPanel")

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	_add(panel, col, "DeckVBox")

	_add(col, _section_title("牌组"), "DeckTitle")
	_add(col, _rule(), "DeckRule")

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	_add(col, scroll, "DeckScroll")

	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6)
	_add(scroll, list, "DeckList")

	var hint := Label.new()
	hint.text = "选一套牌组，再选对手开始"
	hint.add_theme_font_override("font", font_regular)
	hint.add_theme_font_size_override("font_size", 14)
	hint.add_theme_color_override("font_color", Color(0.68, 0.62, 0.50))
	_add(col, hint, "DeckHint")


# ---------------------------------------------------------------- 中：对手面板

func _build_level_panel() -> void:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _panel_sb())
	_fixed(panel, 594, 140, 468, 620)
	_add(_root, panel, "LevelPanel")

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	_add(panel, col, "LevelVBox")

	_add(col, _section_title("对手"), "LevelTitle")
	_add(col, _rule(), "LevelRule")

	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 6)
	_add(col, list, "LevelList")

	# 列表与开始按钮之间的留白：一个黄铜菱形分隔纹章（占据剩余高度）
	var orn := CenterContainer.new()
	orn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	orn.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_add(col, orn, "LevelOrnament")

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_add(orn, row, "OrnamentRow")

	var line_l := ColorRect.new()
	line_l.color = Color(0.784, 0.635, 0.290, 0.35)
	line_l.custom_minimum_size = Vector2(64, 1)
	line_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_add(row, line_l, "LineLeft")

	var diamond := Panel.new()
	diamond.custom_minimum_size = Vector2(9, 9)
	diamond.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	diamond.rotation = deg_to_rad(45.0)
	diamond.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var dsb := StyleBoxFlat.new()
	dsb.bg_color = Color(0.784, 0.635, 0.290, 0.7)
	dsb.set_corner_radius_all(1)
	diamond.add_theme_stylebox_override("panel", dsb)
	_add(row, diamond, "Diamond")

	var line_r := ColorRect.new()
	line_r.color = Color(0.784, 0.635, 0.290, 0.35)
	line_r.custom_minimum_size = Vector2(64, 1)
	line_r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line_r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_add(row, line_r, "LineRight")

	# 主行动按钮：黄铜主色，比其他按钮更亮、更高
	var start := Button.new()
	start.text = "开始战斗"
	start.custom_minimum_size = Vector2(0, 62)
	start.add_theme_font_override("font", font_bold)
	start.add_theme_font_size_override("font_size", 22)
	start.add_theme_stylebox_override("normal", _cta_sb(Color(0.47, 0.365, 0.165, 0.98), Color(0.92, 0.76, 0.42, 0.95), 2, true))
	start.add_theme_stylebox_override("hover", _cta_sb(Color(0.59, 0.465, 0.22, 0.99), Color(1.0, 0.86, 0.55, 1.0), 2, true))
	start.add_theme_stylebox_override("pressed", _cta_sb(Color(0.36, 0.28, 0.125, 0.99), Color(0.96, 0.8, 0.46, 1.0), 2, true))
	start.add_theme_stylebox_override("disabled", _cta_sb(Color(0.20, 0.17, 0.12, 0.9), Color(0.40, 0.35, 0.26, 0.8), 2, false))
	start.add_theme_stylebox_override("focus", _cta_sb(Color(0, 0, 0, 0), Color(1.0, 0.88, 0.55, 0.85), 2, false, 3.0))
	start.add_theme_color_override("font_color", Color(1.0, 0.95, 0.84))
	start.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 0.96))
	start.add_theme_color_override("font_pressed_color", Color(1.0, 0.97, 0.88))
	start.add_theme_color_override("font_focus_color", Color(1.0, 0.95, 0.84))
	start.add_theme_color_override("font_hover_pressed_color", Color(1.0, 0.97, 0.88))
	start.add_theme_color_override("font_disabled_color", Color(0.6, 0.55, 0.46))
	_add(col, start, "StartButton")


func _cta_sb(bg: Color, border: Color, bw: int, shadow: bool, expand: float = 0.0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 16.0
	sb.content_margin_right = 16.0
	sb.content_margin_top = 10.0
	sb.content_margin_bottom = 10.0
	if shadow:
		sb.shadow_color = Color(0, 0, 0, 0.5)
		sb.shadow_size = 10
		sb.shadow_offset = Vector2(0, 4)
	if expand > 0.0:
		sb.expand_margin_left = expand
		sb.expand_margin_right = expand
		sb.expand_margin_top = expand
		sb.expand_margin_bottom = expand
	return sb


# ---------------------------------------------------------------- 右：功能按钮列

func _menu_btn_sb(bg: Color, border: Color, shadow: bool, expand: float = 0.0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(5)
	sb.content_margin_left = 12.0
	sb.content_margin_right = 12.0
	sb.content_margin_top = 6.0
	sb.content_margin_bottom = 6.0
	if shadow:
		sb.shadow_color = Color(0, 0, 0, 0.35)
		sb.shadow_size = 4
		sb.shadow_offset = Vector2(0, 2)
	if expand > 0.0:
		sb.expand_margin_left = expand
		sb.expand_margin_right = expand
		sb.expand_margin_top = expand
		sb.expand_margin_bottom = expand
	return sb


func _build_right_buttons() -> void:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	_fixed(col, 1078, 152, 156, 434)
	_add(_root, col, "RightButtons")

	var normal := _menu_btn_sb(Color(0.125, 0.113, 0.096, 0.94), Color(0.43, 0.36, 0.25, 0.85), true)
	var hover := _menu_btn_sb(Color(0.235, 0.195, 0.14, 0.98), Color(0.784, 0.635, 0.290, 0.95), true)
	var pressed := _menu_btn_sb(Color(0.33, 0.265, 0.15, 0.98), Color(0.92, 0.76, 0.42, 0.95), false)
	var disabled := _menu_btn_sb(Color(0.098, 0.092, 0.084, 0.75), Color(0.30, 0.275, 0.235, 0.7), false)
	var focus_sb := _menu_btn_sb(Color(0, 0, 0, 0), Color(0.92, 0.78, 0.48, 0.75), false, 2.0)

	var defs := [
		["ContinueButton", "继续游戏"],
		["StoryButton", "剧情模式"],
		["SettingsButton", "设置"],
		["WorkshopButton", "卡牌工坊"],
		["PvpButton", "局域网对战"],
		["LabButton", "机制测试场"],
		["QuitButton", "退出"],
	]
	for d in defs:
		var b := Button.new()
		b.text = str(d[1])
		b.custom_minimum_size = Vector2(156, 50)
		b.add_theme_font_override("font", font_regular)
		b.add_theme_font_size_override("font_size", 15)
		b.add_theme_stylebox_override("normal", normal)
		b.add_theme_stylebox_override("hover", hover)
		b.add_theme_stylebox_override("pressed", pressed)
		b.add_theme_stylebox_override("disabled", disabled)
		b.add_theme_stylebox_override("focus", focus_sb)
		b.add_theme_color_override("font_color", Color(0.93, 0.89, 0.82))
		b.add_theme_color_override("font_hover_color", Color(1.0, 0.965, 0.88))
		b.add_theme_color_override("font_pressed_color", Color(1.0, 0.96, 0.86))
		b.add_theme_color_override("font_focus_color", Color(0.93, 0.89, 0.82))
		b.add_theme_color_override("font_hover_pressed_color", Color(1.0, 0.96, 0.86))
		b.add_theme_color_override("font_disabled_color", Color(0.48, 0.45, 0.40, 0.85))
		_add(col, b, str(d[0]))

	# ---- 玩法教学：单独一个按钮放在按钮列下方（列内 7 个 × 50 + 6 × 12 = 422 已占满 434 高）
	var tb := Button.new()
	tb.text = "玩法教学"
	tb.custom_minimum_size = Vector2(156, 48)
	tb.add_theme_font_override("font", font_regular)
	tb.add_theme_font_size_override("font_size", 15)
	tb.add_theme_stylebox_override("normal", normal)
	tb.add_theme_stylebox_override("hover", hover)
	tb.add_theme_stylebox_override("pressed", pressed)
	tb.add_theme_stylebox_override("disabled", disabled)
	tb.add_theme_stylebox_override("focus", focus_sb)
	tb.add_theme_color_override("font_color", Color(0.93, 0.89, 0.82))
	tb.add_theme_color_override("font_hover_color", Color(1.0, 0.965, 0.88))
	tb.add_theme_color_override("font_pressed_color", Color(1.0, 0.96, 0.86))
	tb.add_theme_color_override("font_focus_color", Color(0.93, 0.89, 0.82))
	tb.add_theme_color_override("font_hover_pressed_color", Color(1.0, 0.96, 0.86))
	tb.add_theme_color_override("font_disabled_color", Color(0.48, 0.45, 0.40, 0.85))
	_fixed(tb, 1078, 600, 156, 48)
	_add(_root, tb, "TutorialButton")

## 保存后的文本归一化（只在生成时做一次）：
## - 去掉 pack 写出的 unique_id 噪音；
## - 把手工摆位 / 全屏铺满的节点标成编辑器的 Anchors 模式（layout_mode = 1 + anchors_preset），
##   这样在 Godot 编辑器里选中它们时 Inspector 显示的是正常的 Anchors/Offsets，而不是 Position。
func _normalize_scene(path: String) -> void:
	var f := FileAccess.open(path, FileAccess.READ)
	var t := f.get_as_text()
	f.close()
	var re := RegEx.new()
	re.compile(" unique_id=\\d+")
	t = re.sub(t, "", true)
	t = t.replace("[gd_scene format=3]", "[gd_scene format=3 uid=\"uid://cmenuscene0001\"]")
	# 根节点：Full Rect 预设
	t = t.replace("layout_mode = 3\nanchors_preset = 0\n", "layout_mode = 3\nanchors_preset = 15\n")
	# BackgroundTint / Background / BackdropGlow / BackdropVignette：锚点铺满父级
	var re_full := RegEx.new()
	re_full.compile("(?m)^layout_mode = 0\nanchor_right = 1\\.0\nanchor_bottom = 1\\.0\n")
	t = re_full.sub(t, "layout_mode = 1\nanchors_preset = 15\nanchor_right = 1.0\nanchor_bottom = 1.0\ngrow_horizontal = 2\ngrow_vertical = 2\n", true)
	# ArtShowcase 生成时没显式写 layout_mode，同样补成 Full Rect
	t = t.replace("[node name=\"ArtShowcase\" type=\"Control\" parent=\".\"]\nanchors_preset = 0\nanchor_right = 1.0\nanchor_bottom = 1.0\n", "[node name=\"ArtShowcase\" type=\"Control\" parent=\".\"]\nlayout_mode = 1\nanchors_preset = 15\nanchor_right = 1.0\nanchor_bottom = 1.0\ngrow_horizontal = 2\ngrow_vertical = 2\n")
	# 其余手工摆位的节点（layout_mode = 0）统一标成 Anchors 模式，offset 数值不变
	t = t.replace("layout_mode = 0\n", "layout_mode = 1\n")
	var out := FileAccess.open(path, FileAccess.WRITE)
	out.store_string(t)
	out.close()
	print("[GEN] normalized ", path)
