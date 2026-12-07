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
## 其余光效（冲击环、斩击线、飘字、横幅、国家部署特效）都是程序化画的，不依赖任何外部图。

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


## 程序化绘制的一条带圆点的折线（雷光 / 冰棱 / 风刃都用它拼）。
## 返回 Line2D，调用方可再决定怎么动画；不依赖任何外部素材。
func _poly_line(points: PackedVector2Array, color: Color, width: float = 3.0) -> Line2D:
	var line := Line2D.new()
	line.width = width
	line.default_color = color
	line.antialiased = true
	line.points = points
	# Line2D 继承 Node2D，没有 mouse_filter 属性；Node2D 本身也不会吃鼠标事件。
	add_child(line)
	return line


## 在一条折线上撒几个小亮点（雷闪的碎光、冰晶的寒星）。
func _sparkle(points: PackedVector2Array, color: Color, radius: float = 3.0, delay: float = 0.0) -> void:
	for i in range(points.size()):
		var d := _bar(color, radius * 2.0, radius * 2.0)
		d.position = points[i] - Vector2(radius, radius)
		_fade_out(d, 0.24, delay + 0.03 * float(i))


# ================================================================ 对外接口

## 回合横幅：整条滑入 → 停 → 淡出。text 由调用方查 UiText。
func banner(text: String, color: Color) -> void:
	if not _enabled:
		return
	var band := ColorRect.new()
	band.color = Color(0.05, 0.045, 0.04, 0.80)
	band.size = Vector2(1280, 44)
	band.position = Vector2(-1280, 58)
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(band)
	var edge := ColorRect.new()
	edge.color = color
	edge.size = Vector2(1280, 2)
	edge.position = Vector2(-1280, 58)
	edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(edge)
	var edge2 := ColorRect.new()
	edge2.color = color
	edge2.size = Vector2(1280, 2)
	edge2.position = Vector2(-1280, 100)
	edge2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(edge2)

	var l := UiTheme.label(text, UiTheme.FONT_LG, color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.size = Vector2(1280, 44)
	l.position = Vector2(-1280, 58)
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


## 攻击力变化飘字（KARDS 规范：降低红 / 升高绿）。
func stat_change(pos: Vector2, delta: int) -> void:
	if not _enabled or delta == 0:
		return
	if delta > 0:
		_float_text(pos, "+%d" % delta, UiTheme.OK)
	else:
		_float_text(pos, "%d" % delta, Color(1.0, 0.36, 0.30))


## 治疗：绿色飘字 + 微弱绿环。
func heal(pos: Vector2, amount: int) -> void:
	if not _enabled:
		return
	_ring(pos, UiTheme.OK, 22.0)
	_float_text(pos, "+%d" % amount, UiTheme.OK)


## 护盾被打破：灰蓝色飘字（不带冲击环，避免和「受到伤害」混在一起）。
func shield_break(pos: Vector2, amount: int) -> void:
	if not _enabled or amount <= 0:
		return
	_float_text(pos, "-%d" % amount, Color(0.62, 0.74, 0.88))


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


## 部署下落：一张与格子同尺寸的卡影从「放大 1.6 倍 + 高 60px」落到落点，
## 落地瞬间缩到 1.0 并弹一下 —— KARDS 部署的手感（卡牌由大变小落到桌上）。
func card_drop(to: Vector2, color: Color) -> void:
	if not _enabled:
		return
	var card := Panel.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.size = Vector2(112, 152)
	card.pivot_offset = Vector2(56, 76)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(color.r, color.g, color.b, 0.42)
	sb.set_border_width_all(3)
	sb.border_color = color
	sb.set_corner_radius_all(8)
	card.add_theme_stylebox_override("panel", sb)
	card.position = to - Vector2(56, 76) - Vector2(0, 60)
	card.scale = Vector2(1.6, 1.6)
	card.modulate.a = 0.0
	add_child(card)

	var tw := create_tween()
	# 淡入 + 下落（由大变小）
	tw.set_parallel(true)
	tw.tween_property(card, "modulate:a", 1.0, 0.08)
	tw.tween_property(card, "scale", Vector2.ONE, 0.22)\
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tw.tween_property(card, "position", to - Vector2(56, 76), 0.22)\
		.set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	# 落地：闪一下就散
	tw.chain().tween_property(card, "modulate:a", 0.0, 0.12).set_delay(0.04)
	tw.chain().tween_callback(card.queue_free)
	tw.chain().tween_callback(func() -> void: _ring(to, color, 34.0))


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


# ================================================================ 国家特色部署特效

## 带国家特色的部署演出：一条「指向性指令」从 from 射向 to，落点按七国各有一套视觉。
## 效果完全由玩家指定的 from/to 决定 —— 与随机数无关；颜色可用 nation 色兜底。
## 所有节点 Tween 自驱、播完 queue_free；_enabled=false 时什么也不做。
## land_delay > 0 时先等落地动画（card_drop 约 0.26s）走完再放国家特效：
## 用户要求「先落地、再释放特效」，两段演出是串行关系而不是同时起跑。
func deploy_nation(from: Vector2, to: Vector2, nation_id: String, color: Color,
		land_delay: float = 0.0) -> void:
	if not _enabled:
		return
	if land_delay > 0.0:
		var wait := create_tween()
		wait.tween_interval(land_delay)
		wait.tween_callback(func() -> void: deploy_nation(from, to, nation_id, color, 0.0))
		return
	var nid := nation_id.strip_edges().to_lower()
	# ---- 共通：一条从手牌区指向落点的「指令射线」，强调这是玩家指向的目标
	var dir := to - from
	var len := dir.length()
	if len > 1.0:
		var guide := _poly_line(PackedVector2Array([from, to]),
			Color(color.r, color.g, color.b, 0.75), 2.0)
		_fade_out(guide, 0.34, 0.08)
		var n := int(clampf(len / 22.0, 4.0, 18.0))
		for i in range(n):
			var t := float(i + 1) / float(n + 1)
			var d := _bar(Color(color.r, color.g, color.b, 0.9), 4, 4)
			d.position = from.lerp(to, t) - Vector2(2, 2)
			_fade_out(d, 0.28, 0.30 * t)
	# ---- 各国落地演出
	match nid:
		"mondstadt":
			_deploy_mondstadt(to, color)
		"liyue":
			_deploy_liyue(to, color)
		"inazuma":
			_deploy_inazuma(to, color)
		"sumeru":
			_deploy_sumeru(to, color)
		"fontaine":
			_deploy_fontaine(to, color)
		"natlan":
			_deploy_natlan(to, color)
		"snezhnaya":
			_deploy_snezhnaya(to, color)
		_:
			# 未知国家：干净的通用落点冲击，不挑色也不报错
			_ring(to, color, 34.0)
			_burst(to, color, ART_SPARK, 14, 150.0, 0.9)


## 蒙德：风元素漩涡 —— 三个旋转的风刃弧 + 淡绿粒子外扬。
func _deploy_mondstadt(at: Vector2, color: Color) -> void:
	var wind := Color(0.56, 0.90, 0.70)
	var core := Color(wind.r, wind.g, wind.b, 0.9)
	for i in range(3):
		var arc := PackedVector2Array()
		var phase := float(i) * TAU / 3.0
		for s in range(9):
			var a := phase + float(s) / 8.0 * 2.2
			var r := 16.0 + float(s) * 3.2
			arc.append(Vector2(cos(a), sin(a)) * r)
		var line := _poly_line(arc, core, 3.0)
		# 折线的旋转围绕节点原点，把原点挪到落点才会「原地打转」
		line.position = at
		var tw := create_tween()
		tw.tween_property(line, "rotation", TAU * 0.6, 0.46)\
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(line, "modulate:a", 0.0, 0.46)
		tw.tween_callback(line.queue_free)
	# 风眼与外扩的风环
	var eye := _bar(Color(0.90, 1.0, 0.92, 0.9), 6, 6)
	eye.position = at - Vector2(3, 3)
	_fade_out(eye, 0.40)
	_fade_out(_ring_panel(at, wind, 30.0), 0.45)
	_burst(at, wind, ART_SPARK, 12, 150.0, 0.8)


## 璃月：岩晶拔地 —— 金色晶柱从下方升起，落点炸开岩屑。
func _deploy_liyue(at: Vector2, color: Color) -> void:
	var gold := Color(0.96, 0.78, 0.30)
	var widths: Array[float] = [14.0, 9.0, 5.0]
	var heights: Array[float] = [54.0, 42.0, 30.0]
	for i in range(3):
		var w: float = widths[i]
		var h: float = heights[i]
		var spire := _bar(Color(gold.r, gold.g, gold.b, 0.75 - 0.15 * float(i)), w, h)
		spire.position = at + Vector2(float(i - 1) * 15.0 - w * 0.5, 20.0)
		spire.pivot_offset = Vector2(w * 0.5, h)
		spire.scale = Vector2(1.0, 0.05)
		var tw := create_tween()
		tw.tween_property(spire, "scale:y", 1.0, 0.26)\
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(spire, "modulate:a", 0.0, 0.34).set_delay(0.14)
		tw.tween_callback(spire.queue_free)
	var shock := _bar(Color(gold.r, gold.g, gold.b, 0.6), 90, 4)
	shock.position = at + Vector2(-45, 20)
	_fade_out(shock, 0.32)
	_ring(at, gold, 30.0)
	_burst(at, gold, ART_SPARK, 14, 130.0, 0.9)


## 稻妻：雷光瞬闪 —— 紫白折线从天而降，快速频闪。
func _deploy_inazuma(at: Vector2, color: Color) -> void:
	var violet := Color(0.76, 0.56, 1.0)
	var white := Color(0.94, 0.90, 1.0)
	for i in range(2):
		var pts := PackedVector2Array()
		var x := at.x + float(i - 1) * 14.0
		pts.append(Vector2(x + 10, at.y - 74))
		pts.append(Vector2(x - 8, at.y - 34))
		pts.append(Vector2(x + 6, at.y - 8))
		pts.append(Vector2(x - 4, at.y + 16))
		var line := _poly_line(pts, white if i == 0 else violet, 3.0 if i == 0 else 2.0)
		var tw := create_tween()
		tw.tween_property(line, "modulate:a", 0.0, 0.16).set_delay(0.12)
		tw.tween_callback(line.queue_free)
		_sparkle(pts, white if i == 0 else violet, 3.0, 0.0)
	# 两次频闪：亮 → 暗 → 亮 → 暗
	var flash := _bar(Color(0.92, 0.86, 1.0, 0.85), 64, 64)
	flash.position = at - Vector2(32, 32)
	var tf := create_tween()
	tf.tween_property(flash, "modulate:a", 0.15, 0.06)
	tf.tween_property(flash, "modulate:a", 0.9, 0.06)
	tf.tween_property(flash, "modulate:a", 0.0, 0.12)
	tf.tween_callback(flash.queue_free)
	_ring(at, violet, 28.0)


## 须弥：草叶藤蔓 —— 绿色螺旋攀上落点，叶片粒子飘散。
func _deploy_sumeru(at: Vector2, color: Color) -> void:
	var green := Color(0.42, 0.82, 0.40)
	var pts := PackedVector2Array()
	for i in range(26):
		var t := float(i) / 25.0
		var a := t * TAU * 2.4
		var r := 5.0 + t * 32.0
		pts.append(at + Vector2(cos(a), sin(a)) * r + Vector2(0, 18.0 - t * 36.0))
	var vine := _poly_line(pts, green, 2.5)
	var tw := create_tween()
	tw.tween_property(vine, "modulate:a", 0.0, 0.42).set_delay(0.14)
	tw.tween_callback(vine.queue_free)
	# 叶片：沿螺旋撒一圈小绿方块，外扬后淡出
	for i in range(10):
		var a := float(i) / 10.0 * TAU
		var leaf := _bar(Color(green.r, green.g, green.b, 0.9), 6, 3)
		leaf.position = at - Vector2(3, 1)
		leaf.rotation = a
		var tl := create_tween()
		tl.set_parallel(true)
		tl.tween_property(leaf, "position", at + Vector2(cos(a), sin(a)) * 46.0, 0.44)\
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tl.tween_property(leaf, "modulate:a", 0.0, 0.44)
		tl.chain().tween_callback(leaf.queue_free)
	_ring(at, green, 30.0)
	_burst(at, green, ART_SPARK, 10, 120.0, 0.75)


## 枫丹：水花绽放 —— 蓝色水环 + 上涌气泡。
func _deploy_fontaine(at: Vector2, color: Color) -> void:
	var aqua := Color(0.38, 0.76, 0.98)
	_ring(at, aqua, 38.0)
	var inner := _bar(Color(0.85, 0.96, 1.0, 0.55), 26, 26)
	inner.position = at - Vector2(13, 13)
	_fade_out(inner, 0.30)
	for i in range(12):
		var a := float(i) / 12.0 * TAU
		var bubble := _bar(Color(0.70, 0.92, 1.0, 0.85), 5, 5)
		bubble.position = at + Vector2(cos(a) * 14.0 - 2.5, sin(a) * 14.0 - 2.5)
		var tw := create_tween()
		tw.set_parallel(true)
		tw.tween_property(bubble, "position", at + Vector2(cos(a) * 44.0, sin(a) * 44.0 - 14.0), 0.42)\
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(bubble, "modulate:a", 0.0, 0.42)
		tw.chain().tween_callback(bubble.queue_free)
	_burst(at, aqua, ART_SPARK, 12, 140.0, 0.8)


## 纳塔：火焰迸发 —— 橙红火柱 + 火星四溅。
func _deploy_natlan(at: Vector2, color: Color) -> void:
	var flame := Color(1.0, 0.42, 0.16)
	var ember := Color(1.0, 0.78, 0.26)
	var widths: Array[float] = [16.0, 10.0, 5.0]
	var heights: Array[float] = [62.0, 48.0, 32.0]
	for i in range(3):
		var w: float = widths[i]
		var h: float = heights[i]
		var col := _bar(Color(flame.r, flame.g, flame.b, 0.72 - 0.12 * float(i)), w, h)
		col.position = at + Vector2(float(i - 1) * 12.0 - w * 0.5, 18.0)
		col.pivot_offset = Vector2(w * 0.5, h)
		col.scale = Vector2(1.0, 0.06)
		var tw := create_tween()
		tw.set_parallel(true)
		tw.tween_property(col, "scale:y", 1.0, 0.24)\
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(col, "modulate:a", 0.0, 0.32).set_delay(0.10)
		tw.chain().tween_callback(col.queue_free)
	_ring(at, ember, 34.0)
	_burst(at, ember, ART_FIRE, 18, 190.0, 1.0)
	_burst(at, flame, ART_SPARK, 10, 150.0, 0.8)


## 至冬：冰晶碎裂 —— 青白冰棱放射 + 寒气碎点。
func _deploy_snezhnaya(at: Vector2, color: Color) -> void:
	var ice := Color(0.62, 0.91, 1.0)
	var white := Color(0.92, 0.98, 1.0)
	for i in range(6):
		var a := float(i) / 6.0 * TAU + 0.26
		var tip := at + Vector2(cos(a), sin(a)) * (38.0 + float(i % 2) * 10.0)
		var shard := _poly_line(PackedVector2Array([at, tip]), white if i % 2 == 0 else ice, 3.0)
		var tw := create_tween()
		tw.tween_property(shard, "modulate:a", 0.0, 0.38).set_delay(0.10)
		tw.tween_callback(shard.queue_free)
		var glint := _bar(ice, 4, 4)
		glint.position = tip - Vector2(2, 2)
		_fade_out(glint, 0.32, 0.06)
	_ring(at, ice, 36.0)
	_burst(at, white, ART_SPARK, 14, 170.0, 0.9)


## 内部：返回一个「正在扩大的圆」节点（_ring 的形态），让调用方能自定义淡出时长。
func _ring_panel(pos: Vector2, color: Color, radius: float) -> Panel:
	var p := Panel.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size = Vector2(8, 8)
	p.pivot_offset = Vector2(4, 4)
	p.position = pos - Vector2(4, 4)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(color.r, color.g, color.b, 0.0)
	sb.set_border_width_all(2)
	sb.border_color = color
	sb.set_corner_radius_all(240)
	p.add_theme_stylebox_override("panel", sb)
	add_child(p)
	var grown := Vector2(radius, radius) * 2.0
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(p, "size", grown, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(p, "position", pos - grown * 0.5, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	return p


# ================================================================ 其它表现力增强

## 致命一击：裂地重击 + 大号红字「暴击」，比普通伤害更醒目。
func special_damage(pos: Vector2, amount: int, color: Color = Color(1.0, 0.28, 0.20)) -> void:
	if not _enabled:
		return
	_ring(pos, color, 52.0)
	var flash := _bar(Color(1.0, 0.94, 0.78, 0.85), 74, 74)
	flash.position = pos - Vector2(37, 37)
	var tf := create_tween()
	tf.tween_property(flash, "modulate:a", 0.0, 0.22)
	tf.tween_callback(flash.queue_free)
	_burst(pos, color, ART_SPARK, 24, 230.0, 1.15)
	_float_text(pos, "!%d" % amount, color, true)
	# 冲击裂纹
	for a in [0.0, TAU * 0.33, TAU * 0.66]:
		var d := Vector2(cos(a), sin(a))
		var crack := _poly_line(PackedVector2Array([pos + d * 12.0,
			pos + d * 44.0 + d.orthogonal() * 6.0, pos + d * 64.0]), color, 2.0)
		_fade_out(crack, 0.28)


## 连击：连击数递增飘字 + 星环，数字越大越靠上、越偏金。
func combo(pos: Vector2, count: int) -> void:
	if not _enabled:
		return
	var n := maxi(1, count)
	var c := Color(1.0, 0.84 - min(float(n) * 0.04, 0.34), 0.34)
	_ring(pos, c, 30.0 + min(float(n) * 2.0, 24.0))
	var l := UiTheme.label("x%d" % n, UiTheme.FONT_XL, c)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.size = Vector2(90, 28)
	l.position = pos - Vector2(45, 32)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("outline_size", 5)
	add_child(l)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(l, "position:y", l.position.y - 44.0, 0.5)\
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "scale", Vector2(1.25, 1.25), 0.18)\
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "modulate:a", 0.0, 0.42).set_delay(0.12)
	tw.chain().tween_callback(l.queue_free)
	_burst(pos, c, ART_SPARK, 10 + mini(n * 2, 14), 150.0, 0.8)


## 总部受击：红黑冲击波 + 震屏式裂纹，提示这是「输不起」的核心目标。
func hq_hit(pos: Vector2, color: Color = Color(1.0, 0.30, 0.22)) -> void:
	if not _enabled:
		return
	_ring(pos, color, 58.0)
	_ring(pos, Color(color.r, color.g, color.b, 0.6), 40.0)
	var pulse := _bar(Color(color.r, color.g, color.b, 0.55), 110, 8)
	pulse.position = pos - Vector2(55, 4)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(pulse, "scale:x", 1.7, 0.34).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(pulse, "modulate:a", 0.0, 0.34)
	tw.chain().tween_callback(pulse.queue_free)
	_burst(pos, color, ART_FIRE, 16, 180.0, 1.0)


## 抽牌：一张卡影从牌库区翻入手牌区，带一道金色尾迹。
func card_draw(from: Vector2, to: Vector2, color: Color) -> void:
	if not _enabled:
		return
	var card := Panel.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.size = Vector2(42, 60)
	card.pivot_offset = Vector2(21, 30)
	card.position = from - Vector2(21, 30)
	card.rotation = -0.3
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(color.r, color.g, color.b, 0.28)
	sb.set_border_width_all(2)
	sb.border_color = color
	sb.set_corner_radius_all(5)
	card.add_theme_stylebox_override("panel", sb)
	add_child(card)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(card, "position", to - Vector2(21, 30), 0.30)\
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(card, "rotation", 0.0, 0.30)\
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(card, "modulate:a", 0.0, 0.12).set_delay(0.22)
	tw.chain().tween_callback(card.queue_free)
	var n := 6
	for i in range(n):
		var t := float(i) / float(n)
		var d := _bar(Color(color.r, color.g, color.b, 0.7), 3, 3)
		d.position = from.lerp(to, t) - Vector2(1.5, 1.5)
		_fade_out(d, 0.24, 0.12 * t)
