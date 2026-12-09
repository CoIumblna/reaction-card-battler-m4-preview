class_name HudPanels
extends Control
## 战斗 HUD 容器（KARDS 式）：敌方手牌牌背 + 双方指挥点。
##
## 【自包含】不认识 Battle / BattleScreen / Board。数据全靠 set_xxx() 灌进来，
## new() 之后 add_child 就能工作（全部内容在 _init 里搭好，不依赖 _ready）。
##
## 子组件：
##   · 敌方手牌：一排接近真实尺寸的牌背（64x92，扇形微旋 + 弧线抬起 + 上下浮动），
##     超过 5 张折成末尾 +N
##   · 指挥点：92x92 方框 + 38px 大号当前值 + 小一号 /上限 + 框内一排点数小方块
##   · 场地展示区：FieldZone 是独立文件，这里只留 set_field_zone() 挂载点
##
## 文案：所有中文走 UiText.t()，本文件不含任何中文字符串字面量（ui_check [3]）。

# ---------------------------------------------------------------- 布局常量

## 敌方手牌区。
##
## 【为什么在这里】用 tools/_hud_probe2.gd / _hud_probe5.gd 打印真实 battle.tscn
## 的节点矩形后，屏幕被下面这几块占满了（均为实测值 —— 注意棋盘实际是 718 宽，
## 右沿在 998，不是文档里写的 670/950）：
##   顶栏     0..1280    x 0..64      —— 按钮横向排满 26..1254，只剩 894..963 的
##                                       69px 空隙（连一张牌背都放不下）；
##   棋盘     280..998   x 58..538    —— 三条战线，单位就摆在里面；
##   战报     1012..1264 x 58..254；
##   提示行   1012..1264 x 340..362；
##   制式装备 1012..1264 x 526..544；
##   我方手牌 0..1280    x 548..800；
##   左侧 x 0..190 是 2x2 场地展示区（7..183 x 178..428），夹在上下两个指挥点之间。
## 结论：KARDS 那种「顶部中央一大排」在这个 1280x800 布局里**不存在** ——
## 放 y<64 压顶栏，放 y>58 压棋盘。全屏唯一「够宽、四不压」的横向空白带是
## 棋盘右侧 x>998 那条：x 998..1280 / y 364..524。
## 手牌就放这里 —— 依然是一排真实尺寸的牌背（KARDS 的横排 + 扇形），
## 只是从原来角落里的 40x56 小图标升级成真正的一排大牌背。
##
## 【宽度取舍】282px 装不下 8 张 64 宽、重叠 10~14px 的牌
## （8 张要 64+7*50=414px）。这里选择「保住真实尺寸 + 14px 重叠」，可见张数
## 由 rect 宽度**自动算**（_max_backs()）：默认布局下 = 5（64+4*50=264 <= 274 ✓）。
## 超出的部分一律折成末尾 +N。若以后把这条带加宽到 ~430px，会自动回到 8 张 +N 的
## KARDS 观感 —— 不用改代码，只要 set_enemy_hand_rect() 换个更宽的矩形。
##
## 【已知重叠】指令卡展示窗（battle_screen 的 _cast_panel，x1012..1264 / y262..542）
## 默认隐藏，只在打出指令卡时短暂出现；它盖在手牌这块区域上，属于「出牌演出」，
## 与 KARDS 打出指令时把牌摊在桌面上的观感一致，不另行避让。
## 接入方改动了战报/手牌布局，直接调 set_enemy_hand_rect() 换位置即可。
## 【为什么 y 是 -38 而不是 lead 最初给的 -30】
## 棋盘 _board_view 顶边在 y=58（不是顶栏的 64）；牌背绕底边中点旋转 5.5° 后，
## 外张的那个角还会再往下探 (64/2)*sin(5.5°) ≈ 3.1px。
## 要满足 base_y + 92 + 3.1 <= 58，base_y 必须 <= -37.1。取 -38（最低点实测 57.07）。
## 用 -30 的话最低点到 65.07，会压进棋盘 7px —— hud_shot 的 overlap 断言会红。
## height = 96：rect 底边 -38+96 = 58，正好贴棋盘顶线，不进棋盘。
const HAND_RECT := Rect2(404.0, -38.0, 382.0, 96.0)
const BACK_W := 64.0             # 牌背宽（原 40）
const BACK_H := 92.0             # 牌背高（原 56）
const BACK_OVERLAP := 14.0       # 相邻重叠 14px（KARDS 那种叠放感，要求 10~14）
const MAX_BACKS := 8             # 绝对上限；370 宽实际放 6 张，其余折成 +N
const FAN_ANGLE := 11.0          # 扇形整排张角（度），两端各外张 5.5°
## 弧线抬升：中段比两端高。牌背是从顶边往下探的，抬升=更靠上（更多在屏幕外），
## 所以不能用原来右栏时的 22px —— 那会把中间那张整个顶出画面。12px 是实测兼顾
## 「看得出弧」和「中间那张还剩 ~50px 可见」的值。
const FAN_LIFT := 12.0
const FLOAT_AMP := 2.0           # 浮动幅度 2px
const FLOAT_TIME := 1.6          # 单程时长（秒）

## 指挥点方框：92x92 的框 + 下面一行小字标签（原 66x66）
const ENERGY_W := 92.0
const ENERGY_H := 92.0
const ENERGY_LABEL_H := 18.0
const ENERGY_BOX_R := 8          # 圆角
const ENERGY_DOTS_MAX := 12

## 双方指挥点：敌方在上、我方在下，夹着中间的场地展示区，三者关于 y=303 对称。
const ENEMY_ENERGY_POS := Vector2(8.0, 64.0)     # 敌方（上），贴顶栏下沿
const PLAYER_ENERGY_POS := Vector2(8.0, 432.0)   # 我方（下），贴我方手牌上沿

## 场地展示区默认落点（在敌我两个指挥点之间，左侧 x 0..190 带内）
const FIELD_ZONE_POS := Vector2(7.0, 178.0)

const CARD_BACK_PATH := "res://assets/ui/card_back.png"

# ---------------------------------------------------------------- 状态

var _hand_rect := HAND_RECT
var _hand_root: Control = null
var _hand_count := 0
var _hand_back_path := ""

var _enemy_energy: EnergyFace = null
var _player_energy: EnergyFace = null

var _field_zone: Control = null


func _init() -> void:
	name = "HudPanels"
	size = Vector2(1280, 800)
	custom_minimum_size = Vector2(1280, 800)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()


func _build() -> void:
	_hand_root = _make_hand_root()
	add_child(_hand_root)

	_enemy_energy = EnergyFace.new()
	_enemy_energy.name = "EnemyEnergy"
	_enemy_energy.side = "enemy"
	_enemy_energy.position = ENEMY_ENERGY_POS
	add_child(_enemy_energy)

	_player_energy = EnergyFace.new()
	_player_energy.name = "PlayerEnergy"
	_player_energy.side = "player"
	_player_energy.position = PLAYER_ENERGY_POS
	add_child(_player_energy)


func _make_hand_root() -> Control:
	var root := Control.new()
	root.name = "EnemyHand"
	root.position = _hand_rect.position
	root.size = _hand_rect.size
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.clip_contents = false
	return root


# ================================================================ 1a. 敌方手牌牌背

## 画一排敌方手牌牌背。
## back_tex_path 留空 = 用 assets/ui/card_back.png；文件不存在则程序化画一个深蓝金纹章牌背。
func set_enemy_hand(count: int, back_tex_path: String = "") -> void:
	var c := maxi(0, count)
	# 每帧被 _refresh_hud 调用也不重建（重建会打断浮动 Tween，且同帧出现双份）。
	if c == _hand_count and back_tex_path == _hand_back_path and _hand_root != null:
		return
	_hand_count = c
	_hand_back_path = back_tex_path
	_rebuild_hand()


## 换位置（给的矩形必须不压住棋盘/战报/手牌/顶栏；高度建议 >= BACK_H + 40）。
func set_enemy_hand_rect(r: Rect2) -> void:
	_hand_rect = r
	if _hand_root != null:
		_hand_root.position = r.position
		_hand_root.size = r.size
		_rebuild_hand()


## 这条 rect 在「真实尺寸 + 固定重叠」下最多能放几张牌背。
## 左右各留 9px 余量给扇形的旋出部分 —— 旋转是绕底边中点转的，外张的角会探出去。
## 370 宽：avail = 352，1 + floor((352-64)/50) = 6 张（7 张要 364 > 352，放不下）。
func _max_backs() -> int:
	var pitch: float = BACK_W - BACK_OVERLAP
	var avail: float = _hand_rect.size.x - 18.0
	if avail <= BACK_W:
		return 1
	var fit: int = 1 + int(floor((avail - BACK_W) / pitch))
	return clampi(fit, 1, MAX_BACKS)


func _rebuild_hand() -> void:
	# 必须先 remove_child 再 queue_free：queue_free 是延迟到帧末执行的，
	# 只 queue_free 的话新一排会和旧一排同帧并存（重设手牌数会看到双份）。
	if _hand_root != null and is_instance_valid(_hand_root):
		remove_child(_hand_root)
		_hand_root.queue_free()
	_hand_root = _make_hand_root()
	add_child(_hand_root)

	if _hand_count <= 0:
		return

	var tex := _load_back_tex()
	var shown: int = mini(_hand_count, _max_backs())
	var overflow := _hand_count - shown
	var pitch: float = BACK_W - BACK_OVERLAP
	var row_w: float = BACK_W + float(shown - 1) * pitch if shown > 1 else BACK_W
	var x0: float = (_hand_rect.size.x - row_w) * 0.5
	# 【H1】牌背顶端 = 本排容器的局部 y 0（也就是 rect 的顶边）。
	# 注意：_hand_root 的 position 已经等于 _hand_rect.position，所以这里必须用 0.0，
	# 不能再加一次 _hand_rect.position.y —— 那会把负的 y 叠两遍，
	# 牌背会掉到 y=-76，屏幕上只剩 16px 一条缝（实测踩过这个坑）。
	# 也不做垂直居中：居中的话负 y 会被抵消，「从顶边探出」的观感就没了。
	var base_y: float = 0.0

	for i in range(shown):
		var t: float = 0.0 if shown <= 1 else float(i) / float(shown - 1)
		var back := CardBack.new()
		back.name = "Back%d" % i
		back.texture = tex
		back.size = Vector2(BACK_W, BACK_H)
		back.custom_minimum_size = Vector2(BACK_W, BACK_H)
		back.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# 扇形：绕牌底边中点旋转，两端外张、中间正立；再叠一条弧线让中段抬起。
		back.pivot_offset = Vector2(BACK_W * 0.5, BACK_H)
		back.rotation = deg_to_rad((t - 0.5) * FAN_ANGLE)
		var arc: float = -FAN_LIFT * (1.0 - pow(2.0 * t - 1.0, 2.0))
		back.position = Vector2(x0 + float(i) * pitch, base_y + arc)
		# 后加的盖前面的，视觉上就是「往右叠」
		back.z_index = i
		_hand_root.add_child(back)
		_start_float(back, i, base_y + arc)

	if overflow > 0:
		# 末尾的 +N：做成贴在最后一张牌背「右下角」的计数角标。
		# 为什么不能放到牌背下沿之外 —— rect 底边正好压在棋盘顶线上（y=58），
		# 再往下 20px 就进了棋盘，会违反「HUD 不压棋盘」。所以角标压在最后一张
		# 牌背的下缘内侧（KARDS 也是这么挂张数），既不压棋盘也不盖住牌面主体。
		var lbl := Label.new()
		lbl.name = "Overflow"
		lbl.text = "+%d" % overflow
		lbl.add_theme_font_override("font", UiTheme.make_font())
		lbl.add_theme_font_size_override("font_size", UiTheme.FONT_LG)
		lbl.add_theme_color_override("font_color", UiTheme.ACCENT)
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		lbl.position = Vector2(x0 + row_w - 34.0, base_y + BACK_H - 28.0)
		lbl.size = Vector2(30.0, 22.0)
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# 盖在最后一张牌背之上
		lbl.z_index = shown + 1
		_hand_root.add_child(lbl)


## 细微上下浮动：每张牌错开相位，Tween 循环（纯 Tween，不做协程等待）。
func _start_float(node: Control, index: int, base_y: float) -> void:
	var delay: float = float(index) * 0.12
	var tw := node.create_tween()
	tw.tween_interval(delay)
	tw.tween_property(node, "position:y", base_y - FLOAT_AMP, FLOAT_TIME * 0.5) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(node, "position:y", base_y + FLOAT_AMP, FLOAT_TIME) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(node, "position:y", base_y, FLOAT_TIME * 0.5) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.set_loops()


func _load_back_tex() -> Texture2D:
	var path := _hand_back_path
	if path == "":
		path = CARD_BACK_PATH
	if not ResourceLoader.exists(path):
		return null
	var res := load(path)
	if res is Texture2D:
		return res
	return null


# ================================================================ 1b. 指挥点

## 我方/敌方指挥点。cur 是剩余，max 是上限。
func set_energy(player_cur: int, player_max: int, enemy_cur: int, enemy_max: int) -> void:
	_player_energy.set_value(player_cur, player_max)
	_enemy_energy.set_value(enemy_cur, enemy_max)


# ================================================================ 1c. 场地展示区挂载点

## 把 FieldZone（或任意 Control）挂进来。不传位置就用左侧默认落点。
func set_field_zone(node: Control, at_position: Vector2 = FIELD_ZONE_POS) -> void:
	if _field_zone != null and is_instance_valid(_field_zone) and _field_zone != node:
		_field_zone.queue_free()
	_field_zone = node
	if node == null:
		return
	node.position = at_position
	if node.get_parent() != null:
		node.get_parent().remove_child(node)
	add_child(node)


func field_zone() -> Control:
	return _field_zone


# ---- 只读几何（自检工具用来断言「没压住棋盘/战报」，也方便接入方对齐）

func enemy_hand_rect() -> Rect2:
	return Rect2(_hand_root.position, _hand_rect.size) if _hand_root != null else _hand_rect


func player_energy_rect() -> Rect2:
	return Rect2(_player_energy.position, _player_energy.custom_minimum_size)


func enemy_energy_rect() -> Rect2:
	return Rect2(_enemy_energy.position, _enemy_energy.custom_minimum_size)


# ================================================================ 内部：牌背 / 能量框

## 一张牌背。有素材就贴素材，没素材就程序化画「深蓝底 + 金色纹章 + 圆角内描边 + 中间菱形」。
class CardBack extends Control:
	var texture: Texture2D = null

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		# 一层投影，让叠放的牌背之间有层次（不至于糊成一片）
		draw_rect(Rect2(Vector2(2.0, 3.0), size), Color(0, 0, 0, 0.35), true)
		if texture != null:
			draw_texture_rect(texture, r, false)
			# 一层暗角，让一排牌背在浅色桌布上不刺眼
			draw_rect(r, Color(0, 0, 0, 0.10), true)
			return
		var rad := 5
		var bg := StyleBoxFlat.new()
		bg.bg_color = Color(0.075, 0.106, 0.196, 1.0)      # 深蓝
		bg.set_corner_radius_all(rad)
		bg.set_border_width_all(2)
		bg.border_color = Color(0.102, 0.141, 0.251, 1.0)
		draw_style_box(bg, r)

		var inner := StyleBoxFlat.new()
		inner.bg_color = Color(0, 0, 0, 0)
		inner.set_corner_radius_all(rad - 1)
		inner.set_border_width_all(2)
		inner.border_color = Color(0.784, 0.635, 0.290, 0.85)   # 金
		draw_style_box(inner, r.grow(-5.0))

		# 中间菱形纹章
		var cx := size.x * 0.5
		var cy := size.y * 0.5
		var hw := size.x * 0.22
		var hh := size.y * 0.16
		var pts := PackedVector2Array([
			Vector2(cx, cy - hh), Vector2(cx + hw, cy),
			Vector2(cx, cy + hh), Vector2(cx - hw, cy),
		])
		draw_colored_polygon(pts, Color(0.784, 0.635, 0.290, 0.55))
		var outline := PackedVector2Array([
			Vector2(cx, cy - hh), Vector2(cx + hw, cy),
			Vector2(cx, cy + hh), Vector2(cx - hw, cy),
			Vector2(cx, cy - hh),
		])
		draw_polyline(outline, Color(0.902, 0.784, 0.463, 0.95), 2.0, true)


## 一个指挥点方框：92x92 圆角描边框 + 38px 大号当前值 + 20px 的 /上限 +
## 框内底部一排点数小方块 + 框下方一行小字标签。我方金色、敌方暗红。
class EnergyFace extends Control:
	const BOX := 92.0
	const LABEL_SIZE := 11
	const NUM_SIZE := 38
	const MAX_SIZE := 20

	var side := "player"
	var cur := 0
	var max_v := 0

	var _font: Font = null

	# 在 _init 里就把尺寸定下来：new() 之后、add_child 之前就能读到
	# custom_minimum_size，只读几何（player_energy_rect 等）不依赖 _ready 是否跑过。
	func _init() -> void:
		custom_minimum_size = Vector2(BOX, BOX + HudPanels.ENERGY_LABEL_H)
		size = custom_minimum_size
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _ensure_font() -> Font:
		if _font == null:
			_font = UiTheme.make_font()
		return _font

	func set_value(c: int, m: int) -> void:
		cur = maxi(0, c)
		max_v = maxi(0, m)
		queue_redraw()

	func _tint() -> Color:
		return UiTheme.ACCENT if side == "player" else Color(0.78, 0.32, 0.28)

	func _draw() -> void:
		var f := _ensure_font()
		var box := Rect2(Vector2.ZERO, Vector2(BOX, BOX))
		var col := _tint()

		# 底 + 双层描边（外亮内暗，KARDS 的金属框感）
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.055, 0.052, 0.047, 0.92)
		sb.set_corner_radius_all(HudPanels.ENERGY_BOX_R)
		sb.set_border_width_all(3)
		sb.border_color = col
		draw_style_box(sb, box)

		var sb2 := StyleBoxFlat.new()
		sb2.bg_color = Color(0, 0, 0, 0)
		sb2.set_corner_radius_all(HudPanels.ENERGY_BOX_R - 2)
		sb2.set_border_width_all(1)
		sb2.border_color = Color(col.r, col.g, col.b, 0.35)
		draw_style_box(sb2, box.grow(-6.0))

		# 大号当前值 + 小一号 /上限，整体水平居中
		var num_big := str(cur)
		var num_small := "/%d" % max_v
		var num_col := UiTheme.TEXT
		if max_v > 0 and cur <= 0:
			num_col = Color(0.72, 0.45, 0.40)
		var wb: float = f.get_string_size(num_big, HORIZONTAL_ALIGNMENT_LEFT, -1, NUM_SIZE).x
		var ws: float = f.get_string_size(num_small, HORIZONTAL_ALIGNMENT_LEFT, -1, MAX_SIZE).x
		var nx: float = (BOX - (wb + ws)) * 0.5
		var baseline := 58.0
		draw_string(f, Vector2(nx, baseline), num_big, HORIZONTAL_ALIGNMENT_LEFT, -1,
			NUM_SIZE, num_col)
		draw_string(f, Vector2(nx + wb, baseline), num_small, HORIZONTAL_ALIGNMENT_LEFT, -1,
			MAX_SIZE, Color(col.r, col.g, col.b, 0.95))

		# 框内底部：一排点数小方块（最多 12 个）：已用的暗，可用的亮
		var n: int = mini(max_v, HudPanels.ENERGY_DOTS_MAX)
		if n > 0:
			var dot := 5.0
			var gap := 2.0
			var total: float = float(n) * dot + float(n - 1) * gap
			var dx: float = (BOX - total) * 0.5
			var dy: float = BOX - 18.0
			for i in range(n):
				var on := i < cur
				var c := col if on else Color(0.28, 0.27, 0.25, 0.95)
				draw_rect(Rect2(Vector2(dx + float(i) * (dot + gap), dy), Vector2(dot, dot)), c, true)

		# 框下方小字标签。主 key 还没进 ui_text.json 时退回已有的同类文案，
		# 避免界面上出现兜底符号「?」（文案由 lead 补进 json，代码只认 key）。
		var key := "hud_energy_player" if side == "player" else "hud_energy_enemy"
		var fallback := "battle_energy"
		var label := UiText.t(key)
		if label == UiText.FALLBACK:
			label = UiText.t(fallback)
		if label == UiText.FALLBACK:
			label = UiText.t("battle_energy")
		draw_string(f, Vector2(0, BOX + 14.0), label, HORIZONTAL_ALIGNMENT_CENTER,
			BOX, LABEL_SIZE, Color(col.r, col.g, col.b, 0.95))
