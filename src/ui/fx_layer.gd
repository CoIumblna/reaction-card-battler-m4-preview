extends Control
## 演出层：战斗中的所有动画都在这里播。
##
## 【铁律：动画只是事后演出】
## 数据先由 core 改完，界面拿到「改之前 / 改之后」两份 snapshot，再调这里的 play_*。
## 所以动画被打断、被关掉、被切场景，都不会让数据停在半路。
## 这里不读任何 core 字段，也不回调任何战斗逻辑 —— 纯展示。
##
## 【为什么不用 await】
## 测试用 `extends SceneTree` 跑，主循环不推进；这里一旦 await，调用方就永远挂住。
## 所有函数立刻返回，Tween 由 Godot 自己驱动，播完自己 queue_free。
##
## 【素材】
## assets/fx/ 下的三张粒子贴图取自 Godot 官方 demo 仓库
## （godotengine/godot-demo-projects，2d/particles，MIT 许可）。
## 其余光效（冲击环、斩击线、飘字、横幅）都是程序化画的，不依赖任何外部图。

const NUM_LIFE := 0.85          # 飘字存活秒数
const NUM_RISE := 52.0          # 飘字上浮像素
const RING_LIFE := 0.34         # 冲击环扩散秒数
const SLASH_LIFE := 0.22        # 斩击线存活秒数
const BANNER_LIFE := 1.05       # 回合横幅停留秒数
const PARTICLE_LIFE := 0.55     # 反应粒子存活秒数

const ART_SPARK := "res://assets/fx/spark_particle2.png"
const ART_FIRE := "res://assets/fx/fire_particle.png"
const ART_SMOKE := "res://assets/fx/smoke_particle.png"

var _enabled: bool = true


func _ready() -> void:
	# 整层不吃鼠标：它盖在棋盘上，绝不能挡住点击
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 尺寸交给 anchors：这里显式写 size 会被引擎判成
	# 「Nodes with non-equal opposite anchors will have their size overridden」。
	set_anchors_preset(Control.PRESET_FULL_RECT)


func set_enabled(on: bool) -> void:
	_enabled = on
	if not on:
		# 立刻移除而不是 queue_free：关掉开关的当帧就该干净，
		# 否则「关动画」这个动作本身还会在屏幕上闪一帧残留（测试也会数到）。
		for c in get_children():
			if is_instance_valid(c):
				remove_child(c)
				c.queue_free()


func is_enabled() -> bool:
	return _enabled


# ================================================================ 通用小工具

## 一个纯色小方块（用来拼斩击线、冲击环、血条动画等）。
func _bar(color: Color, w: float, h: float) -> ColorRect:
	var r := ColorRect.new()
	if not _enabled:
		# 关掉动画时给个游离节点：调用方照样能安全地设置属性，但它不在树上、也永远看不到
		return r
	r.color = color
	r.size = Vector2(w, h)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(r)
	return r


## 把一条要淡出的节点挂到 Tween 上，播完自己删掉。
func _fade_out(node: CanvasItem, life: float, delay: float = 0.0) -> void:
	if not is_instance_valid(node):
		return
	if node.get_parent() == null:
		return   # 已经不在树上了（关动画时被摘掉），不用再挂 Tween
	var tw := create_tween()
	if delay > 0.0:
		tw.tween_interval(delay)
	tw.tween_property(node, "modulate:a", 0.0, life)
	tw.tween_callback(node.queue_free)


## 飘字：伤害红、治疗绿、护盾蓝、反应金。big=true 用于「大伤害」。
func _float_text(pos: Vector2, text: String, color: Color, big: bool = false) -> void:
	if not _enabled:
		return
	var size_px: int = UiTheme.FONT_XL if big else UiTheme.FONT_LG
	var l := UiTheme.label(text, size_px, color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.size = Vector2(120, 28)
	l.position = pos - Vector2(60, 14)
	# 描边让数字在任何卡图上都读得清
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", 5)
	add_child(l)

	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(l, "position:y", l.position.y - NUM_RISE, NUM_LIFE)\
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "modulate:a", 0.0, NUM_LIFE * 0.55).set_delay(NUM_LIFE * 0.45)
	tw.chain().tween_callback(l.queue_free)


## 冲击环：从一个小圆快速放大并淡出（命中/部署通用）。
func _ring(pos: Vector2, color: Color, radius: float = 30.0) -> void:
	if not _enabled:
		return
	var p := Panel.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size = Vector2(8, 8)
	p.pivot_offset = Vector2(4, 4)
	p.position = pos - Vector2(4, 4)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(color.r, color.g, color.b, 0.0)
	sb.set_border_width_all(2)
	sb.border_color = color
	# 圆角给一个远大于尺寸的值 → 被钳成半宽/半高 → 正圆（冲击环要是圆的，方框像 UI 框）
	sb.set_corner_radius_all(240)
	p.add_theme_stylebox_override("panel", sb)
	add_child(p)

	var grown := Vector2(radius, radius) * 2.0
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(p, "size", grown, RING_LIFE).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(p, "position", pos - grown * 0.5, RING_LIFE)\
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(p, "modulate:a", 0.0, RING_LIFE)
	tw.chain().tween_callback(p.queue_free)


## 粒子爆开（元素反应 / 阵亡）。用 CPUParticles2D，兼容 gl_compatibility。
func _burst(pos: Vector2, color: Color, tex_path: String, count: int = 18,
		speed: float = 170.0, scale_px: float = 0.9) -> void:
	if not _enabled:
		return
	var p := CPUParticles2D.new()
	if ResourceLoader.exists(tex_path):
		var res := load(tex_path)
		if res is Texture2D:
			p.texture = res
	if p.texture == null:
		# 没素材时退回一个纯色小方块，效果差一点但不会崩
		var img := Image.create(8, 8, false, Image.FORMAT_RGBA8)
		img.fill(color)
		p.texture = ImageTexture.create_from_image(img)
	p.position = pos
	p.amount = count
	p.lifetime = PARTICLE_LIFE
	p.one_shot = true
	p.explosiveness = 0.95
	p.direction = Vector2(0, -1)
	p.spread = 180.0
	p.initial_velocity_min = speed * 0.35
	p.initial_velocity_max = speed
	p.gravity = Vector2(0, 220)
	# smoke_particle 是 64x64 的软团，直接按 1.0 铺会糊满整个格子（150px），
	# 显得像卡面破了。按纹理尺寸折算出「占格子的比例」再乘调用方给的倍率。
	var tex_px: float = 16.0
	if p.texture != null:
		tex_px = float(maxi(1, p.texture.get_width()))
	var fit: float = 46.0 / tex_px
	p.scale_amount_min = scale_px * fit * 0.55
	p.scale_amount_max = scale_px * fit * 1.15
	p.color = color
	p.modulate = Color(1, 1, 1, 1)
	add_child(p)
	p.emitting = true
	_fade_out(p, PARTICLE_LIFE, 0.0)


# ================================================================ 对外接口

## 回合横幅：整条滑入 → 停 → 淡出。text 由调用方查 UiText。
func banner(text: String, color: Color) -> void:
	if not _enabled:
		return
	var band := ColorRect.new()
	band.color = Color(0.05, 0.045, 0.04, 0.82)
	band.size = Vector2(1280, 64)
	band.position = Vector2(-1280, 250)
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(band)
	var edge := ColorRect.new()
	edge.color = color
	edge.size = Vector2(1280, 2)
	edge.position = Vector2(-1280, 250)
	edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(edge)
	var edge2 := ColorRect.new()
	edge2.color = color
	edge2.size = Vector2(1280, 2)
	edge2.position = Vector2(-1280, 312)
	edge2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(edge2)

	var l := UiTheme.label(text, UiTheme.FONT_XXL, color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.size = Vector2(1280, 64)
	l.position = Vector2(-1280, 250)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("outline_size", 6)
	add_child(l)

	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(band, "position:x", 0.0, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(edge, "position:x", 0.0, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(edge2, "position:x", 0.0, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "position:x", 0.0, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.chain().tween_interval(BANNER_LIFE)
	tw.chain().set_parallel(true)
	tw.tween_property(band, "modulate:a", 0.0, 0.3)
	tw.tween_property(edge, "modulate:a", 0.0, 0.3)
	tw.tween_property(edge2, "modulate:a", 0.0, 0.3)
	tw.tween_property(l, "modulate:a", 0.0, 0.3)
	tw.chain().tween_callback(band.queue_free)
	tw.chain().tween_callback(edge.queue_free)
	tw.chain().tween_callback(edge2.queue_free)
	tw.chain().tween_callback(l.queue_free)


## 受到伤害：飘红字 + 冲击环。amount<=0 时只闪一下环（表示被挡了）。
func damage(pos: Vector2, amount: int, color: Color = Color(1, 0.42, 0.34)) -> void:
	if not _enabled:
		return
	_ring(pos, color, 26.0)
	if amount > 0:
		_float_text(pos, "-%d" % amount, color, amount >= 5)


## 治疗：绿色飘字 + 微弱绿环。
func heal(pos: Vector2, amount: int) -> void:
	if not _enabled:
		return
	_ring(pos, UiTheme.OK, 22.0)
	_float_text(pos, "+%d" % amount, UiTheme.OK)


## 护盾：蓝色飘字。
func shield(pos: Vector2, amount: int) -> void:
	if not _enabled:
		return
	_ring(pos, Color(0.45, 0.72, 0.95), 24.0)
	_float_text(pos, "+%d" % amount, Color(0.55, 0.80, 1.0))


## 攻击：一条从攻方斩向守方的亮线 + 命中环。
func attack(from: Vector2, to: Vector2, color: Color) -> void:
	if not _enabled:
		return
	# 斩击：一条主线 + 两条偏移的细线，形成「刀光」的层次感。
	# 线一次画满再淡出（不是逐点长出来——那样短促的一瞬间只看到一小段）。
	var spread := (to - from).normalized().orthogonal() * 5.0
	for i in range(3):
		var line := Line2D.new()
		line.width = 5.0 if i == 0 else 1.5
		line.default_color = color if i == 0 else Color(color.r, color.g, color.b, 0.55)
		line.antialiased = true
		var off := spread * float(i - 1)
		line.add_point(from + off)
		line.add_point(to + off)
		add_child(line)
		var tw := create_tween()
		tw.set_parallel(true)
		# 起点先亮一下再整体淡出，读起来像「擦过去」
		tw.tween_property(line, "modulate:a", 0.0, SLASH_LIFE * 0.85).set_delay(SLASH_LIFE * 0.25)
		tw.chain().tween_callback(line.queue_free)
	_ring(to, color, 30.0)


## 部署 / 出牌：一张小卡影从起点飞到落点。
func card_fly(from: Vector2, to: Vector2, color: Color) -> void:
	if not _enabled:
		return
	var card := Panel.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.size = Vector2(56, 80)
	card.pivot_offset = Vector2(28, 40)
	card.position = from - Vector2(28, 40)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(color.r, color.g, color.b, 0.30)
	sb.set_border_width_all(2)
	sb.border_color = color
	sb.set_corner_radius_all(6)
	card.add_theme_stylebox_override("panel", sb)
	add_child(card)

	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(card, "position", to - Vector2(28, 40), 0.24)\
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(card, "scale", Vector2(1.35, 1.35), 0.24)\
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(card, "modulate:a", 0.0, 0.10).set_delay(0.18)
	tw.chain().tween_callback(card.queue_free)
	tw.chain().tween_callback(func() -> void: _ring(to, color, 28.0))


## 移动：从旧格滑到新格的虚线痕。
func move_trail(from: Vector2, to: Vector2) -> void:
	if not _enabled:
		return
	var n := 7
	for i in range(n):
		var t := float(i) / float(max(1, n - 1))
		var p := _bar(Color(0.78, 0.88, 1.0, 0.55), 5, 5)
		p.position = from.lerp(to, t) - Vector2(2.5, 2.5)
		_fade_out(p, 0.30, 0.02 * float(i))
	_ring(to, Color(0.70, 0.85, 1.0), 20.0)


## 元素反应：金色/元素色爆发 + 反应名飘字。
func reaction(pos: Vector2, name: String, color: Color) -> void:
	if not _enabled:
		return
	_burst(pos, color, ART_SPARK, 22, 190.0, 1.0)
	_ring(pos, color, 34.0)
	var l := UiTheme.label(name, UiTheme.FONT_MD, color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.size = Vector2(160, 22)
	l.position = pos - Vector2(80, 46)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("outline_size", 5)
	add_child(l)
	_fade_out(l, 0.45, 0.30)


## 阵亡：灰烟 + 缩小的暗块。
func death(pos: Vector2) -> void:
	if not _enabled:
		return
	_burst(pos, Color(0.62, 0.60, 0.58), ART_SMOKE, 14, 110.0, 1.1)
	var ghost := _bar(Color(0.02, 0.02, 0.02, 0.55), 92, 76)
	ghost.position = pos - Vector2(46, 38)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(ghost, "scale", Vector2(0.55, 0.55), 0.30)
	tw.tween_property(ghost, "modulate:a", 0.0, 0.30)
	tw.chain().tween_callback(ghost.queue_free)


## 元素附着：小色点绕圈提示（保留接口，暂时用轻量版）。
func attach(pos: Vector2, color: Color) -> void:
	if not _enabled:
		return
	_ring(pos, color, 18.0)


## 技能施放：从单位身上向上的一道光柱。
func skill(pos: Vector2, color: Color) -> void:
	if not _enabled:
		return
	var beam := _bar(Color(color.r, color.g, color.b, 0.55), 10, 6)
	beam.position = pos - Vector2(5, 3)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(beam, "size:y", 96.0, 0.26).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(beam, "position:y", pos.y - 99.0, 0.26)\
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(beam, "modulate:a", 0.0, 0.26).set_delay(0.10)
	tw.chain().tween_callback(beam.queue_free)
	_ring(pos, color, 26.0)
