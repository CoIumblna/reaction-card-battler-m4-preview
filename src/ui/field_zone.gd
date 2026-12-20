class_name FieldZone
extends Control
## 场地牌专属展示区（2x2 四槽）。
##
## 【需求来源】用户原话：
##   「场地牌在战斗区域左侧单开一个区域展示（卡牌改为微缩版，点击要能够查看效果），
##     只展示卡面，不显示单位类型血量攻击力，总共四个槽位，正方形排列，
##     卡面比例和正常单位相同，右上角计数器标出持续时间。」
##
## 【为什么用成品卡面而不是自己画】
##   场地牌（type=field）在 assets/cards_full/<id>.webp 里用的是「指令牌卡框」——
##   卡框本身没有攻/御那三个数字槽（见 tools/gen_card_art.py:348 的注释），
##   所以整张贴上去天然就是「只有卡面、没有单位类型/血量/攻击力」。
##   也正因为它已经是成品 2:3 卡面，缩放进 2:3 的槽位不会变形、不需要再叠任何文字。
##
## 【自包含】不认识 Battle / BattleScreen，数据全靠 set_fields() 灌进来。

## 点某个槽（有牌的）→ 把卡 id 抛出去，由外部接详情浮窗。
signal card_clicked(id: String)

const SLOT_W := 80.0        # 槽位卡面宽（2:3 里的 2）
const SLOT_H := 120.0       # 槽位卡面高（2:3 里的 3）
const GAP := 8.0            # 槽距
const COLS := 2
const ROWS := 2
const SLOTS := 4
const AREA_W := 176.0       # 2*80 + 8 = 168，留 4px 边
const AREA_H := 250.0       # 2*120 + 8 = 248，留 1px 边
const CORNER := 6           # 圆角
const BADGE := 22.0         # 右上角持续回合数标签直径
const BADGE_INSET := 3.0

const FULL_DIR := "res://assets/cards_full/"
const FULL_DIR_EN := "res://assets/cards_full_en/"
const ART_DIR := "res://assets/cards/"

static var _tex_cache: Dictionary = {}

var _slot_nodes: Array = []
var _arts: Array = []
var _badges: Array = []
var _badge_labels: Array = []
var _paints: Array = []
var _tweens: Array = []
var _ids: Array[String] = ["", "", "", ""]
var _turns: Array[int] = [0, 0, 0, 0]


func _init() -> void:
	custom_minimum_size = Vector2(AREA_W, AREA_H)
	size = Vector2(AREA_W, AREA_H)
	# 本控件只做摆放，自己在槽位上收鼠标
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_slots()


func _build_slots() -> void:
	var ox: float = (AREA_W - (float(COLS) * SLOT_W + float(COLS - 1) * GAP)) * 0.5
	var oy: float = (AREA_H - (float(ROWS) * SLOT_H + float(ROWS - 1) * GAP)) * 0.5
	for r in range(ROWS):
		for c in range(COLS):
			var i: int = r * COLS + c
			var s := Control.new()
			s.name = "Slot%d" % i
			s.position = Vector2(ox + float(c) * (SLOT_W + GAP), oy + float(r) * (SLOT_H + GAP))
			s.size = Vector2(SLOT_W, SLOT_H)
			s.custom_minimum_size = Vector2(SLOT_W, SLOT_H)
			s.pivot_offset = Vector2(SLOT_W, SLOT_H) * 0.5
			s.mouse_filter = Control.MOUSE_FILTER_STOP
			s.clip_contents = true
			add_child(s)

			# ---- 卡面（成品图整张铺进去，不叠任何文字）
			var art := TextureRect.new()
			art.set_anchors_preset(Control.PRESET_FULL_RECT)
			art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			art.mouse_filter = Control.MOUSE_FILTER_IGNORE
			art.visible = false
			s.add_child(art)

			# ---- 右上角持续回合数
			var badge := Panel.new()
			badge.size = Vector2(BADGE, BADGE)
			badge.position = Vector2(SLOT_W - BADGE - BADGE_INSET, BADGE_INSET)
			badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
			badge.visible = false
			s.add_child(badge)
			var bl := Label.new()
			bl.set_anchors_preset(Control.PRESET_FULL_RECT)
			bl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			bl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			bl.add_theme_font_override("font", UiTheme.make_font())
			bl.add_theme_font_size_override("font_size", 12)
			bl.add_theme_color_override("font_color", Color(1, 1, 1, 1))
			bl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			badge.add_child(bl)

			# ---- 描边 / 空槽虚线（画在最上层，否则会被卡面盖住）
			var paint := SlotPaint.new()
			paint.set_anchors_preset(Control.PRESET_FULL_RECT)
			paint.mouse_filter = Control.MOUSE_FILTER_IGNORE
			s.add_child(paint)

			s.mouse_entered.connect(_on_slot_enter.bind(i))
			s.mouse_exited.connect(_on_slot_exit.bind(i))
			s.gui_input.connect(_on_slot_input.bind(i))

			_slot_nodes.append(s)
			_arts.append(art)
			_badges.append(badge)
			_badge_labels.append(bl)
			_paints.append(paint)
			_tweens.append(null)


# ================================================================ 数据 → 外观

## entries: [{id, name, desc, turns, nation, element}, ...]（最多 4 个，多余忽略）
func set_fields(entries: Array) -> void:
	var list: Array = []
	for e in entries:
		if typeof(e) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = e
		if str(d.get("id", "")) == "":
			continue
		list.append(d)
	for i in range(SLOTS):
		if i < list.size():
			_fill_slot(i, list[i])
		else:
			_empty_slot(i)


func _fill_slot(i: int, d: Dictionary) -> void:
	var id := str(d.get("id", ""))
	_ids[i] = id
	_turns[i] = int(d.get("turns", 0))
	# 复用一个曾经悬停过的槽：先清掉残留的放大/tween，否则会停在 1.06 倍
	_kill_tween(i)
	(_slot_nodes[i] as Control).scale = Vector2.ONE
	(_paints[i] as SlotPaint).hover = 0.0

	# 静态缓存里查（同一张卡重复灌不会反复 load）
	var tex := _texture_of(id)
	_arts[i].texture = tex
	_arts[i].visible = tex != null

	var badge: Panel = _badges[i]
	var bl: Label = _badge_labels[i]
	if _turns[i] > 0:
		badge.visible = true
		bl.text = str(_turns[i])
		var col := _turn_color(_turns[i])
		var sb := StyleBoxFlat.new()
		sb.bg_color = col.darkened(0.18)
		sb.set_corner_radius_all(int(BADGE * 0.5))
		sb.set_border_width_all(1)
		sb.border_color = Color(1, 1, 1, 0.55)
		badge.add_theme_stylebox_override("panel", sb)
	else:
		badge.visible = false

	var paint: SlotPaint = _paints[i]
	paint.empty = false
	# 描边按元素色微调，保留黄铜主调
	var el := str(d.get("element", "none"))
	paint.edge = UiTheme.ACCENT.lerp(UiTheme.element_color(el), 0.45) if el != "none" else UiTheme.ACCENT
	paint.queue_redraw()

	var nm := str(d.get("name", ""))
	var ds := str(d.get("desc", ""))
	var slot: Control = _slot_nodes[i]
	slot.tooltip_text = nm if ds == "" else (nm + "\n" + ds)
	slot.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND


func _empty_slot(i: int) -> void:
	_ids[i] = ""
	_turns[i] = 0
	_arts[i].texture = null
	_arts[i].visible = false
	_badges[i].visible = false
	_kill_tween(i)
	var slot_node: Control = _slot_nodes[i]
	slot_node.scale = Vector2.ONE
	var paint: SlotPaint = _paints[i]
	paint.empty = true
	paint.hover = 0.0
	paint.queue_redraw()
	var slot: Control = _slot_nodes[i]
	slot.tooltip_text = ""
	slot.mouse_default_cursor_shape = Control.CURSOR_ARROW


func _kill_tween(i: int) -> void:
	if i < 0 or i >= _tweens.size():
		return
	var tw = _tweens[i]
	if tw != null and is_instance_valid(tw) and (tw as Tween).is_running():
		(tw as Tween).kill()
	_tweens[i] = null


func _turn_color(turns: int) -> Color:
	if turns >= 3:
		return UiTheme.OK
	if turns == 2:
		return UiTheme.WARN
	return UiTheme.ERR


## 卡 id → 成品卡面。优先 cards_full/<id>.webp（成品 2:3 卡框）；
## 没有就退回 cards/<id>.png 立绘裁剪版；都没有则返回 null（槽里只剩空框）。
func _texture_of(id: String) -> Texture2D:
	if DataLoader.language == "en":
		var te := _load_tex(FULL_DIR_EN + id + ".webp")
		if te != null:
			return te
	var full := FULL_DIR + id + ".webp"
	var t := _load_tex(full)
	if t != null:
		return t
	return _load_tex(ART_DIR + id + ".png")


static func _load_tex(path: String) -> Texture2D:
	if _tex_cache.has(path):
		return _tex_cache[path]
	var out: Texture2D = null
	if ResourceLoader.exists(path):
		var res := load(path)
		if res is Texture2D:
			out = res
	_tex_cache[path] = out
	return out


# ================================================================ 悬停 / 点击

func _on_slot_enter(i: int) -> void:
	_animate_slot(i, true)


func _on_slot_exit(i: int) -> void:
	_animate_slot(i, false)


## 悬停：轻微放大 + 描边变亮（纯 Tween，不做协程等待）
func _animate_slot(i: int, on: bool) -> void:
	if i < 0 or i >= _slot_nodes.size():
		return
	if _ids[i] == "":
		return
	# 同一槽位的旧 tween 必须先杀掉：鼠标快速进出时两条 tween 会互相拉扯，
	# 最后停在中间值（既不是 1.0 也不是 1.06）。
	var old = _tweens[i]
	if old != null and is_instance_valid(old) and (old as Tween).is_running():
		(old as Tween).kill()
	var s: Control = _slot_nodes[i]
	var paint: SlotPaint = _paints[i]
	var end_scale := 1.06 if on else 1.0
	var tw := s.create_tween().set_parallel(true)
	tw.tween_property(s, "scale", Vector2(end_scale, end_scale), 0.12) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_method(_set_hover.bind(i), float(paint.hover), 1.0 if on else 0.0, 0.12)
	_tweens[i] = tw


func _set_hover(v: float, i: int) -> void:
	if i < 0 or i >= _paints.size():
		return
	var paint: SlotPaint = _paints[i]
	paint.hover = v
	paint.queue_redraw()


func _on_slot_input(event: InputEvent, i: int) -> void:
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	var id := _ids[i]
	if id != "":
		card_clicked.emit(id)


# ================================================================ 绘制（描边 / 空槽）

## 只画「装饰」：已有卡的圆角描边、空槽的虚线方框 + 淡「+」。
## 单独一层子节点，保证画在卡面之上（父 Control 自己的 _draw 在子节点之下）。
class SlotPaint extends Control:
	var empty := true
	var hover := 0.0
	var edge: Color = Color(0.784, 0.635, 0.290)

	func _draw() -> void:
		var w := size.x
		var h := size.y
		if w <= 1.0 or h <= 1.0:
			return
		var r := Rect2(Vector2.ZERO, size)
		if empty:
			var bg := StyleBoxFlat.new()
			bg.bg_color = Color(0.07, 0.075, 0.085, 0.55)
			bg.set_corner_radius_all(6)
			bg.set_border_width_all(0)
			draw_style_box(bg, r)
			_dash_rect(r.grow(-1.5), Color(0.62, 0.58, 0.50, 0.55), 5.0, 4.0)
			# 中间淡「+」
			var cx := w * 0.5
			var cy := h * 0.5
			var arm: float = minf(w, h) * 0.13
			var pc := Color(0.90, 0.86, 0.76, 0.22)
			draw_line(Vector2(cx - arm, cy), Vector2(cx + arm, cy), pc, 2.0, true)
			draw_line(Vector2(cx, cy - arm), Vector2(cx, cy + arm), pc, 2.0, true)
		else:
			var k: float = clampf(hover, 0.0, 1.0)
			var col: Color = edge.lerp(Color(1, 1, 1, 1), k * 0.7)
			var sb := StyleBoxFlat.new()
			sb.bg_color = Color(0, 0, 0, 0)
			sb.set_corner_radius_all(6)
			sb.set_border_width_all(2)
			sb.border_color = col
			draw_style_box(sb, r)

	func _dash_rect(r: Rect2, col: Color, dash: float, gap: float) -> void:
		var p0 := r.position
		var p1 := Vector2(r.end.x, r.position.y)
		var p2 := r.end
		var p3 := Vector2(r.position.x, r.end.y)
		_dash_seg(p0, p1, col, dash, gap)
		_dash_seg(p1, p2, col, dash, gap)
		_dash_seg(p2, p3, col, dash, gap)
		_dash_seg(p3, p0, col, dash, gap)

	func _dash_seg(a: Vector2, b: Vector2, col: Color, dash: float, gap: float) -> void:
		var d := b - a
		var total := d.length()
		if total <= 0.001:
			return
		var dir := d / total
		var t := 0.0
		while t < total:
			var e: float = minf(t + dash, total)
			draw_line(a + dir * t, a + dir * e, col, 1.0, true)
			t = e + gap
