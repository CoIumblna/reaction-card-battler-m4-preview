class_name UiTheme
extends RefCounted
## 【M4 界面基座】全局主题：中文字体 + 配色 + 控件样式。
##
## 为什么需要这个文件：
##   Godot 内置默认字体（Open Sans SemiBold）**没有中日韩字形**，
##   直接显示中文会变成一排方块（实测 ThemeDB.fallback_font.has_char("中") == false）。
##   解决办法是从系统里挑一款中文字体：SystemFont 会按 font_names 顺序
##   去操作系统里找第一个存在的字体（Windows 上通常是 Microsoft YaHei）。
##
## 为什么做成「静态函数」而不是 .tres 资源文件：
##   项目里还没有任何资源文件（没有 .tscn / .tres），M4 才建。
##   用代码生成主题的好处是：字体名列表能集中在这一处维护，
##   以后要换字体只改 FONT_NAMES，不用去编辑器里点。
##
## M4 的每一个场景都应该 `theme = UiTheme.make_theme()`，
## 这样配色和字体只有一处定义。

# ---------------------------------------------------------------- 配色

# 【配色：KARDS 那套「旧地图 + 黄铜 + 暖白」】
# 原来是冷灰蓝的现代 Dark UI，和 KARDS 的材质感差得远。
# 现在整体偏暖：底是地图纸的深棕，面板是压暗的皮革，强调色换成黄铜，
# 文字用做旧白（纯白在暖底上会发灰、刺眼）。
const BG := Color(0.098, 0.094, 0.086)          # 窗口底色（深棕）
const PANEL := Color(0.157, 0.145, 0.129)       # 面板底色（皮革）
const PANEL_HI := Color(0.212, 0.196, 0.173)    # 面板高亮（悬停/选中）
const LINE := Color(0.329, 0.302, 0.255)        # 分隔线（暗铜）
const TEXT := Color(0.910, 0.878, 0.808)        # 主文字（做旧白）
const TEXT_DIM := Color(0.616, 0.580, 0.514)    # 次要文字
const ACCENT := Color(0.784, 0.635, 0.290)      # 主强调色（黄铜）
const OK := Color(0.494, 0.671, 0.361)          # 通过 / 成功（军绿）
const WARN := Color(0.851, 0.627, 0.235)        # 警告（琥珀）
const ERR := Color(0.706, 0.282, 0.235)         # 错误（暗红）

## 卡牌元素配色：只有 6 个基础元素可选
const ELEMENT_COLORS := {
	"none": Color(0.478, 0.459, 0.416),      # 灰（暖灰，不是冷灰）
	"fire": Color(0.827, 0.333, 0.243),      # 红
	"water": Color(0.290, 0.518, 0.741),     # 蓝
	"lightning": Color(0.588, 0.392, 0.780), # 紫
	"ice": Color(0.404, 0.702, 0.749),       # 青
	"wind": Color(0.427, 0.686, 0.478),      # 绿
	"geo": Color(0.741, 0.596, 0.365),       # 土黄
	"dendro": Color(0.62, 0.78, 0.25),       # 叶绿（和风的深绿区分）
}

# ---------------------------------------------------------------- 字号

const FONT_SM := 13
const FONT_MD := 15
const FONT_LG := 18
const FONT_XL := 22
const FONT_XXL := 30

## 中文字体候选：按顺序找第一个系统里存在的。
## Microsoft YaHei 是 Win7+ 自带；SimHei / SimSun 是老系统兜底；
## Noto Sans CJK / Source Han Sans 是 Linux/跨平台兜底。
const FONT_NAMES: Array[String] = [
	"Microsoft YaHei UI",
	"Microsoft YaHei",
	"SimHei",
	"Noto Sans CJK SC",
	"Source Han Sans SC",
	"PingFang SC",
	"sans-serif",
]


# ---------------------------------------------------------------- 字体

## 造一个能吃中文的字体对象
static func make_font() -> SystemFont:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(FONT_NAMES)
	f.allow_system_fallback = true
	return f


## 自检：这个字体真的能画中文吗？
## 返回空字符串 = 正常；否则返回人话原因。
##
## 注意：这里 **不能写中文字面量**。ui_check.ps1 [3] 扫的是 src/ui 下所有 .gd 的字面量，
## 注释会被切掉但字符串不会——这条自检本身也要守规矩，所以字形用码位 0x4E2D（「中」）判断，
## 报错文案用 ASCII 描述（真正给人看的提示由调用方走 UiText 拼）。
static func font_health() -> String:
	var f := make_font()
	if not f.has_char(0x4E2D):
		return "font " + f.get_font_name() + " has no CJK glyph (UI would show tofu boxes)"
	return ""


## 元素配色。v3 起只有 6 个基础元素（复合元素 id 已删除，反应产物改成「两槽共存 + 状态」），
## 所以查不到的一律回落到灰。
static func element_color(element: String) -> Color:
	return ELEMENT_COLORS.get(element, ELEMENT_COLORS["none"])


# ---------------------------------------------------------------- 材质贴图

## KARDS 的界面不是纯色块，是「纸 + 金属 + 皮革」的材质。
## 这几张图都是从真 KARDS 素材里裁出来的（tools/gen_card_art.py 的同源下载）：
##   panel_paper  卡面米色说明区的一块净纸 —— 面板底
##   strip_metal  金属板 —— 顶栏 / 分隔
##   btn_paper    压暗的纸 —— 按钮底
## 缺图时全部自动退回纯色，所以删掉 assets/ui 也能跑。
const TEX_PAPER := "res://assets/ui/panel_paper.png"
const TEX_METAL := "res://assets/ui/strip_metal.png"
const TEX_BTN := "res://assets/ui/btn_paper.png"

static var _tex_cache: Dictionary = {}

static func _tex(path: String) -> Texture2D:
	if _tex_cache.has(path):
		return _tex_cache[path]
	var out: Texture2D = null
	if ResourceLoader.exists(path):
		var res := load(path)
		if res is Texture2D:
			out = res
	_tex_cache[path] = out
	return out


## 造一个「贴图 + 着色」的 StyleBox。缺图返回 null（调用方回落纯色）。
static func _tex_sb(path: String, tint: Color, radius: int = 4,
		border: int = 1, border_color: Color = LINE) -> StyleBox:
	var tex := _tex(path)
	if tex == null:
		return null
	var sb := StyleBoxTexture.new()
	sb.texture = tex
	sb.modulate_color = tint
	sb.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	sb.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	# StyleBoxTexture 没有圆角，靠一层细描边贴合 KARDS 的硬边纸感
	if border > 0:
		var outer := StyleBoxFlat.new()
		outer.bg_color = Color(0, 0, 0, 0)
		outer.set_corner_radius_all(radius)
		outer.set_border_width_all(border)
		outer.border_color = border_color
		outer.content_margin_left = 10
		outer.content_margin_right = 10
		outer.content_margin_top = 6
		outer.content_margin_bottom = 6
		sb.set_meta("_outline", outer)
	return sb


## 面板底（纸）。拿不到贴图就退回纯色皮革。
static func paper_box(tint: Color = Color(1, 1, 1, 1), radius: int = 4) -> StyleBox:
	# 默认压暗成「旧纸垫在暗处」——KARDS 的面板都是深色底配浅字，
	# 直接用原色纸（接近米白）会让浅色正文看不清。
	var sb := _tex_sb(TEX_PAPER, Color(0.33, 0.295, 0.255, 0.95) * tint, radius, 1, LINE)
	if sb != null:
		return sb
	return _sb(PANEL, radius, 1, LINE)


## 金属条（顶栏）。
static func metal_box(tint: Color = Color(1, 1, 1, 1)) -> StyleBox:
	var sb := _tex_sb(TEX_METAL, Color(0.55, 0.52, 0.47, 0.92) * tint, 0, 0)
	if sb != null:
		return sb
	var fb := StyleBoxFlat.new()
	fb.bg_color = PANEL
	return fb


# ---------------------------------------------------------------- 主题

static func make_theme() -> Theme:
	var t := Theme.new()
	t.default_font = make_font()
	t.default_font_size = FONT_MD

	# 面板：优先用纸材质，缺图退回皮革色
	var panel_sb := paper_box()
	t.set_stylebox("panel", "PanelContainer", panel_sb)
	var p2 := paper_box(Color(0.92, 0.90, 0.86, 1.0), 6)
	t.set_stylebox("panel", "Panel", p2)

	# 按钮：压暗的纸 + 金属描边
	var btn_n := _tex_sb(TEX_BTN, Color(0.62, 0.57, 0.50, 0.92), 3, 1, LINE)
	if btn_n == null:
		btn_n = _sb(PANEL_HI, 3, 1, LINE)
	t.set_stylebox("normal", "Button", btn_n)
	t.set_stylebox("hover", "Button", _sb(_mix(PANEL_HI, ACCENT, 0.24), 3, 1, ACCENT))
	t.set_stylebox("pressed", "Button", _sb(_mix(PANEL_HI, ACCENT, 0.44), 3, 2, ACCENT))
	t.set_stylebox("disabled", "Button", _sb(_mix(PANEL, BG, 0.5), 3, 1, LINE))
	t.set_stylebox("focus", "Button", _sb(Color(0, 0, 0, 0), 3, 1, ACCENT))
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", TEXT_DIM)

	# 输入框
	t.set_stylebox("normal", "LineEdit", _sb(BG, 5, 1, LINE))
	t.set_stylebox("focus", "LineEdit", _sb(BG, 5, 1, ACCENT))
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("font_placeholder_color", "LineEdit", TEXT_DIM)
	t.set_color("caret_color", "LineEdit", ACCENT)

	# 数字框
	t.set_stylebox("normal", "SpinBox", _sb(BG, 5, 1, LINE))
	t.set_color("font_color", "SpinBox", TEXT)

	# 列表
	t.set_stylebox("panel", "ItemList", _sb(BG, 6, 1, LINE))
	t.set_stylebox("selected", "ItemList", _sb(_mix(PANEL_HI, ACCENT, 0.35), 4, 0, LINE))
	t.set_stylebox("selected_focus", "ItemList", _sb(_mix(PANEL_HI, ACCENT, 0.45), 4, 0, ACCENT))
	t.set_stylebox("hovered", "ItemList", _sb(PANEL_HI, 4, 0, LINE))
	t.set_color("font_color", "ItemList", TEXT)
	t.set_color("font_selected_color", "ItemList", Color.WHITE)

	# 标签
	t.set_color("font_color", "Label", TEXT)

	# 选项按钮
	t.set_stylebox("normal", "OptionButton", _sb(BG, 5, 1, LINE))
	t.set_stylebox("hover", "OptionButton", _sb(PANEL_HI, 5, 1, ACCENT))
	t.set_stylebox("pressed", "OptionButton", _sb(PANEL_HI, 5, 1, ACCENT))
	t.set_stylebox("focus", "OptionButton", _sb(Color(0, 0, 0, 0), 5, 1, ACCENT))
	t.set_color("font_color", "OptionButton", TEXT)

	# 勾选框
	t.set_color("font_color", "CheckBox", TEXT)
	t.set_color("font_hover_color", "CheckBox", Color.WHITE)

	# 复选类控件用到的弹窗
	t.set_stylebox("panel", "PopupMenu", _sb(PANEL, 6, 1, LINE))
	t.set_color("font_color", "PopupMenu", TEXT)

	return t


static func _sb(fill: Color, radius: int, border: int, border_color: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.set_corner_radius_all(radius)
	if border > 0:
		sb.set_border_width_all(border)
		sb.border_color = border_color
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb


static func _mix(a: Color, b: Color, t: float) -> Color:
	return a.lerp(b, t)


## 给「一个普通 Label」套上主题（构建代码里高频用到）
static func label(text: String, size: int = FONT_MD, color: Color = TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l
