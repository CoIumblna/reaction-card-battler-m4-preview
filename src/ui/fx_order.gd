extends "res://src/ui/fx_effects.gd"
## 指令卡释放特效：国家底形 + 六种招牌卡型叠加层 + 通用兜底。
## 依赖 fx_attack.gd 的 _glow_pool 与 fx_deploy.gd 的形状语言（经继承链可见）。

# ---------------------------------------------------------------- 对外：指令卡释放

## 特色指令卡释放特效。rect 是效果影响区域的屏幕矩形；
## 传 Rect2() / 宽高为 0 时按「一个点」处理：以 rect.position 为中心临时撑出一个默认范围。
##
## 【kind 的四种写法】由调用方（battle_screen）决定拼哪种：
##   1) "<nation>:<shape>:<cardtype>" —— 三段式：国家形状语言画底形，卡型再叠一层；
##   2) "<nation>:<shape>"  例如 "liyue:carpet_bomb" —— 两段式，shape 同时当卡型叠加层；
##                           shape 为空串或未知时，「该国默认形状 + 无叠加层」；
##   3) "<nation>"          例如 "liyue" —— 直接用该国默认形状，不叠卡型；
##   4) "<shape>"           例如 "carpet_bomb" / "meteor" / "storm" / "tide" /
##                          "quake" / "blizzard" —— 走通用 6 种；未知走 _order_generic_big。
##
## 【为什么分两层】国家形状语言是「谁放的这张卡」，卡型符号是「这张卡干什么」，
## 两个信息都得说清楚。所以底形（国家）压到 0.85 不透明度当背景，卡型叠加层
## 按 1.0 不透明度、内缩 6% 画在上面 —— 于是「璃月的地毯式轰炸」
## = 方棱落地的厚重感 + 一整片方格落点，两者同时可读。
## 【底形为什么不缩放】试过缩到 0.8 倍 + 压到 0.55：叠加层会把底形整条轮廓盖掉，
## 截图交给 vision 判读时「蒙德/璃月两格看不出国家形状」。现在只压暗不缩放。
func order_fx(rect: Rect2, kind: String, color: Color) -> void:
	if not _enabled:
		return
	var r := rect
	if r.size.x < 4.0 or r.size.y < 4.0:
		r = Rect2(rect.position - Vector2(120, 86), Vector2(240, 172))
	# 【r19 提亮】指令特效的落区是「一整片区域」，不是一条线 —— 先铺一层按 rect 尺寸
	# 定半径的环境光。半径取 rect 短边的一半左右，光斑刚好罩住落区、不外溢到棋盘其它格。
	_glow_pool(r.get_center(), r.get_center(), color,
		clampf(minf(r.size.x, r.size.y) * 0.62, 90.0, 190.0))
	var parts := _order_split_kind(kind)
	var nation := str(parts[0])
	var shape := str(parts[1])
	var card_type := str(parts[2])
	# 叠加层用哪个卡型：优先第三段；两段式时第二段兼任卡型（它就是卡型名）。
	var overlay := card_type
	if overlay == "":
		overlay = shape
	if not OVERLAY_SHAPES.has(overlay):
		overlay = ""
	# ---- 1) 带国家：先用该国的形状语言铺底形，再叠卡型
	if nation != "":
		# 底形**保持原尺寸**（只压暗到 0.85）：之前缩到 0.8 倍、压到 0.55，
		# 底形被叠加层完全盖住，vision 判读时蒙德/璃月两格「看不出国家形状」。
		_with_stage(r.get_center(), 1.0, 0.85)
		var handled := _order_nation_fx(nation, shape, r, color)
		_end_stage()
		if handled:
			if overlay != "":
				_order_overlay(overlay, r, color)
			return
		# 国家 id 认不出（或没给国家）→ 只画卡型符号，绝不留空
	if overlay != "":
		_order_overlay(overlay, r, color)
		return
	# 卡型也不是六种招牌之一 → 通用大特效兜底
	_order_generic_big(r, color)


## 六种「招牌卡型」——只有它们才配叠加层。其余卡型只有国家底形。
const OVERLAY_SHAPES := {
	"carpet_bomb": true,
	"meteor": true,
	"storm": true,
	"tide": true,
	"quake": true,
	"blizzard": true,
}


## 画卡型叠加层。**卡型符号只保留一套形状语言**（六种招牌卡型各一个符号），
## 国家底形负责区分「谁放的」。两者叠起来 = 「哪个国家的哪张卡」。
## 叠加层按原尺寸 1.0 不透明度画（底形是 0.8 倍 / 0.55 不透明），所以主次分明：
## 玩家先看到「这张卡干了什么」，再读出「是哪个国家放的」。
func _order_overlay(shape: String, r: Rect2, color: Color) -> void:
	# 叠加层稍微内缩 6%：让它不要正好压在底形的边框上。
	# 不内缩的话，叠加层会把国家底形的轮廓整条盖掉，「两层」就退化成「一层」。
	var rr := Rect2(r.position + r.size * 0.06, r.size * 0.88)
	match shape:
		"carpet_bomb":
			_overlay_carpet_bomb(rr, color)
		"meteor":
			_overlay_meteor(rr, color)
		"storm":
			_overlay_storm(rr, color)
		"tide":
			_overlay_tide(rr, color)
		"quake":
			_overlay_quake(rr, color)
		"blizzard":
			_overlay_blizzard(rr, color)
		_:
			_order_generic_big(rr, color)


# ---------------------------------------------------------------- 卡型叠加层
# 六种「招牌卡型」的符号。要求：单看一格也能说出这是「地毯轰炸 / 陨石 / 雷暴 /
# 潮汐 / 地震 / 暴风雪」，且不依赖颜色（全部用形状说话）。
# 一律 add_child（不经 _host）：叠加层不进缩放舞台，保持原尺寸与全不透明度。

## 地毯式轰炸：一整片方格落点，按「从左到右」的顺序逐格亮起并爆开，
## 形成一条横向推进的轰炸波 —— 一眼就是「一片区域被逐格犁过去」。
func _overlay_carpet_bomb(r: Rect2, _color: Color) -> void:
	# 特意用「红橙」而不是金色：璃月的国家底形就是金色方框，
	# 两者同色时 vision 会判定「第2格只有网格、没有国家形状」。
	var hot := Color(1.0, 0.34, 0.10)
	var warm := Color(1.0, 0.62, 0.28)
	var cols := 5
	var rows := 3
	var cw := r.size.x / float(cols)
	var ch := r.size.y / float(rows)
	for cx in range(cols):
		for cy in range(rows):
			# 每格中心；列优先 → 波从左边整列开始往右推
			var at := Vector2(
				r.position.x + cw * (float(cx) + 0.5),
				r.position.y + ch * (float(cy) + 0.5))
			var delay := 0.10 * float(cx) + 0.03 * float(cy)
			# 层1：方格落点标记（空心方框，先亮后灭）
			var half := Vector2(cw * 0.32, ch * 0.32)
			var marker := _stroke(PackedVector2Array([
				Vector2(-half.x, -half.y), Vector2(half.x, -half.y),
				Vector2(half.x, half.y), Vector2(-half.x, half.y),
				Vector2(-half.x, -half.y)]), Color(warm.r, warm.g, warm.b, 0.95), 5.0)
			if marker.get_parent() != null:
				marker.position = at
				marker.scale = Vector2(0.4, 0.4)
				# 旧时间线：interval(delay) → alpha 0.10s 与 scale 0.16s 并行（组 .16s）
				# → alpha 淡出 .22s（.16~.38s）→ 释放。
				var tm := _batch()
				tm.tween_property(marker, "modulate:a", 1.0, 0.10).set_delay(delay)
				tm.tween_property(marker, "scale", Vector2.ONE, 0.16).set_delay(delay)\
					.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
				tm.tween_property(marker, "modulate:a", 0.0, 0.22).set_delay(delay + 0.16)
				tm.tween_callback(marker.queue_free).set_delay(delay + 0.38)
			# 层2：格子里的爆点（小圆 + 放射十字）
			_batch().tween_callback(func() -> void: _overlay_pop(at, hot, warm)).set_delay(delay + 0.12)
	# 层3：一条从左扫到右的火线，把整片串起来
	var sweep := _bar(Color(hot.r, hot.g, hot.b, 0.85), 10.0, r.size.y * 0.86)
	if sweep.get_parent() != null:
		sweep.position = Vector2(r.position.x, r.position.y + r.size.y * 0.07)
		var ts := _batch()
		ts.tween_property(sweep, "position:x", r.position.x + r.size.x - 10.0, 0.52)\
			.set_trans(Tween.TRANS_SINE)
		ts.tween_property(sweep, "modulate:a", 0.0, 0.52)
		ts.tween_callback(sweep.queue_free).set_delay(0.52)


## 一格被炸开：小白闪 + 火环 + 四向短线。
func _overlay_pop(at: Vector2, hot: Color, warm: Color) -> void:
	_flash(at, 16.0, Color(warm.r, warm.g, warm.b, 0.96), 0.14)
	_ring(at, hot, 30.0)
	for i in range(4):
		var a := float(i) / 4.0 * TAU + 0.4
		var d := Vector2(cos(a), sin(a))
		var seg := _poly_line(PackedVector2Array([d * 8.0, d * 26.0]),
			Color(warm.r, warm.g, warm.b, 0.95), 5.0)
		if seg.get_parent() == null:
			continue
		seg.position = at
		var tw := _batch()
		tw.tween_property(seg, "scale", Vector2(1.5, 1.5), 0.20)
		tw.tween_property(seg, "modulate:a", 0.0, 0.20)
		tw.tween_callback(seg.queue_free).set_delay(0.20)


## 陨石：单颗巨大的岩石 + 一条又长又粗的燃烧拖尾，从右上斜贯入 rect 中心。
func _overlay_meteor(r: Rect2, _color: Color) -> void:
	var c := r.get_center()
	var fire := Color(1.0, 0.52, 0.14)
	var start := c + Vector2(r.size.x * 0.62, -r.size.y * 0.92)
	var holder := Node2D.new()
	add_child(holder)
	holder.position = start
	# 旋转成「朝右上倾」：本地 +x 是拖尾方向，要指向它来的方向（右上方），
	# 所以角度是负的。之前写成 0.9 会让拖尾朝右下 —— 看起来像一根红棍子插在地上。
	holder.rotation = -0.62
	# 拖尾：**锥形**多段（根部宽、越远越窄）才读得出「拖着火焰在飞」。
	# 直线/圆柱状的一根只会被看成棍子，所以用三角多边形逐段拼出收缩的轮廓。
	for i in range(4):
		var x0t := 30.0 + 44.0 * float(i)
		var w0 := 34.0 - 7.0 * float(i)
		var w1 := 26.0 - 7.0 * float(i)
		var tail := Polygon2D.new()
		tail.polygon = PackedVector2Array([
			Vector2(x0t, -w0), Vector2(x0t + 46.0, -w1 * 0.5),
			Vector2(x0t + 46.0, w1 * 0.5), Vector2(x0t, w0)])
		tail.color = Color(1.0, 0.68 - 0.11 * float(i), 0.24,
			0.80 - 0.16 * float(i))
		holder.add_child(tail)
	# 尾端溅出的火星（沿拖尾方向往后撒，比纯色块更「燃烧」）
	for i in range(7):
		var ex := 60.0 + float(i) * 26.0
		var ember := _disc(Vector2(ex, randf_range(-24.0, 24.0)),
			5.0 + randf() * 5.0, Color(1.0, 0.86, 0.48, 0.92), holder)
	# 岩石本体：深色圆 + 内部熔岩亮芯
	_disc(Vector2.ZERO, 46.0, Color(0.20, 0.11, 0.07, 0.99), holder)
	_disc(Vector2.ZERO, 28.0, Color(1.0, 0.72, 0.30, 0.98), holder)
	_disc(Vector2(-6, -6), 12.0, Color(1.0, 0.96, 0.78, 0.95), holder)
	# 旧时间线：position/rotation(1.9) 并行 0.44s → hit 回调 → 释放（同帧）
	# → rotation(-0.30) 与释放回调并行（节点随即释放）。按原样保留该并行项。
	var tm := _batch()
	tm.tween_property(holder, "position", c - Vector2(0, 40.0), 0.44)\
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tm.tween_property(holder, "rotation", 1.9, 0.44)
	tm.tween_callback(func() -> void: _overlay_meteor_hit(c, fire)).set_delay(0.44)
	tm.tween_callback(holder.queue_free).set_delay(0.44)
	# 拖尾必须始终指向「它来的方向」（右上方）。之前让 rotation 转到 1.9，
	# 拖尾就甩到了右下角、像根插在地上的棍子 —— 旋转只做小幅摆动。
	tm.tween_property(holder, "rotation", -0.30, 0.44).set_delay(0.44)


func _overlay_meteor_hit(at: Vector2, fire: Color) -> void:
	_flash(at, 62.0, Color(1.0, 0.95, 0.78), 0.22)
	_ring(at, fire, 132.0)
	_ring(at, Color(1.0, 0.84, 0.46, 0.95), 86.0)
	_rays(at, fire, 14, 18.0, 128.0, 11.0)
	_burst(at, fire, ART_FIRE, 30, 300.0, 30.0)
	_burst(at, Color(0.42, 0.36, 0.32), ART_SMOKE, 18, 150.0, 42.0)
	# 大块碎石：8 块粗方，向外抛并带下坠
	for i in range(8):
		var a := float(i) / 8.0 * TAU + 0.25
		var dirv := Vector2(cos(a), sin(a))
		var rock := _bar(Color(0.26, 0.20, 0.16, 0.99), 26, 26)
		if rock.get_parent() == null:
			continue
		rock.position = at - Vector2(13, 13)
		var tw := _batch()
		tw.tween_property(rock, "position",
			at + dirv * (86.0 + float(i % 3) * 24.0) - Vector2(13, 13) + Vector2(0, 30),
			0.40).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(rock, "rotation", dirv.angle() + 1.6, 0.40)
		tw.tween_property(rock, "modulate:a", 0.0, 0.40).set_delay(0.14)
		# 旧并行组：alpha 0.14+0.40=.54s 为组末（chain 等整组结束）→ 释放 .54s。
		tw.tween_callback(rock.queue_free).set_delay(0.54)


## 雷暴：大量斜向雨丝铺满 rect + 正中间一个「台风眼」（两层同心环中间留空洞，
## 环上绕一圈短刺），雨丝全往里旋 —— 一眼是「旋风在打转」而不是普通下雨。
func _overlay_storm(r: Rect2, _color: Color) -> void:
	var c := r.get_center()
	var rain := Color(0.78, 0.90, 1.0, 0.92)
	# 层1：中心眼 —— 两层环 + 绕环短刺
	_ring(c, Color(0.72, 0.86, 1.0, 0.95), r.size.y * 0.30)
	_ring_slow(c, Color(0.90, 0.96, 1.0, 0.90), r.size.y * 0.18, 0.70, 0.0, 4)
	var eye := _disc(c, r.size.y * 0.10, Color(0.06, 0.10, 0.20, 0.92))
	if eye.get_parent() != null:
		_fade_out(eye, 0.55, 0.18)
	for i in range(10):
		var a := float(i) / 10.0 * TAU
		var d := Vector2(cos(a), sin(a))
		var spike := _poly_line(PackedVector2Array([
			d * r.size.y * 0.20, d * r.size.y * 0.30]), rain, 6.0)
		if spike.get_parent() == null:
			continue
		spike.position = c
		var ts := _batch()
		ts.tween_property(spike, "rotation", 1.2, 0.60)
		ts.tween_property(spike, "modulate:a", 0.0, 0.52).set_delay(0.10)
		ts.tween_callback(spike.queue_free).set_delay(0.62)
	# 层2：斜雨丝，从外圈往中心收（方向一致 = 旋涡感）
	for i in range(46):
		var a2 := randf() * TAU
		var rad := r.size.y * (0.34 + randf() * 0.42)
		var from := c + Vector2(cos(a2), sin(a2)) * rad
		var drop := _bar(Color(rain.r, rain.g, rain.b, 0.88), 5.0, 26.0)
		if drop.get_parent() == null:
			continue
		drop.position = from
		drop.rotation = a2 + 1.05
		var dur := 0.42 + randf() * 0.18
		var td := _batch()
		td.tween_property(drop, "position", c + Vector2(cos(a2 + 0.7), sin(a2 + 0.7)) * rad * 0.22,
			dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		td.tween_property(drop, "rotation", a2 + 2.4, 0.52)
		td.tween_property(drop, "modulate:a", 0.0, 0.20).set_delay(0.30)
		td.tween_callback(drop.queue_free).set_delay(maxf(dur, 0.52))
	_burst(c, rain, ART_SPARK, 26, 200.0, 18.0)


## 潮汐：一整面横向推挤的水墙（高亮厚墙 + 墙身竖直水纹），从左边推进到右边，
## 墙前一路溅起浪花 —— 关键词是「墙在推」，不是「水在原地荡」。
func _overlay_tide(r: Rect2, _color: Color) -> void:
	# 【r19 修】aqua 原来 (0.34,0.82,1.0)：亮是够亮，但饱和度不够，在深色桌布上
	# 一片浅蓝被 vision 读成「颜色较浅 → 偏淡」。压深到 (0.18,0.70,1.0) 并抬 alpha，
	# 亮度基本不变、颜色的「蓝」才立得住。
	var aqua := Color(0.18, 0.70, 1.0, 1.0)
	var foam := Color(0.90, 0.99, 1.0, 1.0)
	var wall_h := r.size.y * 0.62
	var y0 := r.position.y + r.size.y * 0.20
	var x0 := r.position.x - 40.0
	# 水墙：一整块**上沿是波浪形**的实心多边形（不是方条、也不是一排柱子 ——
	# 柱子会被读成柱状图，方条会被读成贴了个蓝方块）。上沿按正弦起伏 → 一眼是浪。
	var wall := Node2D.new()
	add_child(wall)
	wall.position = Vector2(x0, y0)
	var wall_w := r.size.x * 0.40
	var prof: Array[Vector2] = []
	var steps := 24
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		# 3 个浪峰，峰值用 sqrt(|sin|) 压成圆顶 —— 直接用 |sin| 会得到三角锯齿，
		# 读起来像山峰/锯齿而不是水。开方之后波峰是圆的、波谷是尖的，正是浪的轮廓。
		var peak := wall_h * (0.52 + 0.48 * sqrt(absf(sin(t * PI * 3.0))))
		prof.append(Vector2(t * wall_w, wall_h - peak))
	var pts := PackedVector2Array()
	pts.append(Vector2(0.0, wall_h + 10.0))
	for v in prof:
		pts.append(v)
	pts.append(Vector2(wall_w, wall_h + 10.0))
	var body := Polygon2D.new()
	body.polygon = pts
	body.color = Color(aqua.r, aqua.g, aqua.b, 0.92)
	wall.add_child(body)
	# 墙身内部的横向亮纹（3 条）：水体的「层」全靠它，否则只是一块纯色板
	for k in range(3):
		var band := _bar_in(wall, Color(foam.r, foam.g, foam.b, 0.55 - 0.12 * float(k)),
			wall_w * 0.94, 5.0)
		if band != null:
			band.position = Vector2(wall_w * 0.03, wall_h * (0.42 + 0.18 * float(k)))
	# 浪尖白沫：沿上沿再叠一条更亮的细线
	var foam_line := _line_in(wall, PackedVector2Array(prof),
		Color(foam.r, foam.g, foam.b, 0.96), 6.0)
	if foam_line != null:
		foam_line.position = Vector2(0, -3.0)
	var tw := _batch()
	tw.tween_property(wall, "position:x", r.position.x + r.size.x - 24.0, 0.52)\
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(wall, "modulate:a", 0.0, 0.26).set_delay(0.34)
	# 旧并行组以 alpha 0.34+0.26=.60s 结束 → 释放 .60s。
	tw.tween_callback(wall.queue_free).set_delay(0.60)
	# 浪花：沿墙推进路径依次溅起（时间顺序 = 推进方向）
	for i in range(9):
		var px := r.position.x + r.size.x * (0.06 + 0.106 * float(i))
		_batch().tween_callback(func() -> void:
			_overlay_splash(Vector2(px, y0 + wall_h * 0.5), foam, aqua)).set_delay(0.05 * float(i))


func _overlay_splash(at: Vector2, foam: Color, aqua: Color) -> void:
	_flash(at, 22.0, Color(foam.r, foam.g, foam.b, 0.95), 0.16)
	_ring(at, aqua, 54.0)
	for k in range(5):
		var dx := -22.0 + float(k) * 11.0
		var drop := _disc(at + Vector2(dx, 0), 7.0, Color(foam.r, foam.g, foam.b, 0.96))
		if drop.get_parent() == null:
			continue
		var tw := _batch()
		tw.tween_property(drop, "position:y", at.y - 46.0 - float(k % 3) * 12.0, 0.20)\
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(drop, "modulate:a", 0.0, 0.24).set_delay(0.06)
		# 旧并行组末 = 0.06+0.24=0.30s。
		tw.tween_callback(drop.queue_free).set_delay(0.30)


## 地震：一条从中心向左右两侧同时开裂的**长主裂缝**（折线、粗、从中间往两头长），
## 裂缝尖端各炸一颗，随后主裂缝两侧分出几条次级裂缝。
func _overlay_quake(r: Rect2, _color: Color) -> void:
	var c := r.get_center()
	var rock := Color(0.96, 0.80, 0.46, 0.98)
	var dark := Color(0.52, 0.36, 0.14, 0.96)
	# 层1：主裂缝，折线从中心往两侧各 7 段（先画好，再用 scale.x 从 0 长到 1，
	# 因为 Line2D 没有 pivot，把点改成相对中心、节点放中心，缩放就是「从中间裂开」）
	for side in [-1.0, 1.0]:
		var pts := PackedVector2Array([Vector2.ZERO])
		var segs := 7
		for i in range(segs):
			var t := float(i + 1) / float(segs)
			pts.append(Vector2(side * r.size.x * 0.5 * t,
				(10.0 if i % 2 == 0 else -12.0) * t + randf_range(-4.0, 4.0)))
		var crack := _stroke(pts, rock, 12.0)
		if crack.get_parent() == null:
			continue
		crack.position = c
		crack.scale = Vector2(0.02, 1.0)
		# 旧顺序：scale .26s → 尖端回调（.26s）→ alpha(.34s, 延后 .16s) 起于 .42s
		# 止于 .76s → 释放 .76s。
		var tc := _batch()
		tc.tween_property(crack, "scale:x", 1.0, 0.26)\
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tc.tween_callback(func() -> void: _overlay_crack_tip(
			c + Vector2(side * r.size.x * 0.5, 0), rock)).set_delay(0.26)
		tc.tween_property(crack, "modulate:a", 0.0, 0.34).set_delay(0.42)
		tc.tween_callback(crack.queue_free).set_delay(0.76)
	# 裂缝两侧被掀起来的岩板：主裂缝的「立体感」全靠它 ——
	# 只有一条线会被读成「地上画了条折线」，旁边翻出棱台才像地面真的被撕开。
	for i in range(7):
		var px := c.x + r.size.x * (-0.42 + 0.14 * float(i))
		var up := 1.0 if i % 2 == 0 else -1.0
		var plate := _poly(Vector2(px, c.y + up * 26.0), PackedVector2Array([
			Vector2(-26, 0), Vector2(22, 0), Vector2(30, up * -30.0),
			Vector2(-20, up * -34.0)]), Color(dark.r, dark.g, dark.b, 0.90))
		if plate.get_parent() == null:
			continue
		plate.scale = Vector2(0.4, 0.2)
		# 旧顺序：interval(d0) → scale(.22) → rotation(.22) → alpha(.30, 延后 .20)
		# → 释放；共 d0 + .94s。
		var d0 := 0.10 + 0.025 * float(i)
		var tp := _batch()
		tp.tween_property(plate, "scale", Vector2.ONE, 0.22)\
			.set_delay(d0).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tp.tween_property(plate, "rotation", up * 0.16, 0.22).set_delay(d0 + 0.22)
		tp.tween_property(plate, "modulate:a", 0.0, 0.30).set_delay(d0 + 0.64)
		tp.tween_callback(plate.queue_free).set_delay(d0 + 0.94)
	# 层2：次级裂缝：以主裂缝为轴上下分叉
	for i in range(6):
		var bx := c.x + r.size.x * (-0.36 + 0.144 * float(i))
		var up := 1.0 if i % 2 == 0 else -1.0
		var sub := _stroke(PackedVector2Array([
			Vector2(0, 0), Vector2(r.size.x * 0.05, up * 22.0),
			Vector2(r.size.x * 0.11, up * 16.0), Vector2(r.size.x * 0.17, up * 40.0)]),
			dark, 7.0)
		if sub.get_parent() == null:
			continue
		sub.position = Vector2(bx, c.y)
		sub.scale = Vector2(0.1, 0.1)
		var sd0 := 0.12 + 0.03 * float(i)
		var tsub := _batch()
		tsub.tween_property(sub, "scale", Vector2.ONE, 0.20)\
			.set_delay(sd0).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tsub.tween_property(sub, "modulate:a", 0.0, 0.26).set_delay(sd0 + 0.20)
		tsub.tween_callback(sub.queue_free).set_delay(sd0 + 0.46)
	# 层3：地表尘土
	_burst(c, Color(0.86, 0.74, 0.50), ART_SMOKE, 22, 150.0, 38.0)
	_burst(c, rock, ART_SPARK, 20, 190.0, 20.0)


func _overlay_crack_tip(at: Vector2, rock: Color) -> void:
	_flash(at, 24.0, Color(1.0, 0.94, 0.72), 0.16)
	_ring(at, rock, 46.0)
	for i in range(5):
		var a := randf() * TAU
		var d := Vector2(cos(a), sin(a))
		var chip := _bar(Color(0.34, 0.24, 0.14, 0.98), 14, 14)
		if chip.get_parent() == null:
			continue
		chip.position = at - Vector2(7, 7)
		var tw := _batch()
		tw.tween_property(chip, "position", at + d * (40.0 + randf() * 26.0) - Vector2(7, 7)
			+ Vector2(0, 26), 0.30).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(chip, "rotation", a, 0.30)
		tw.tween_property(chip, "modulate:a", 0.0, 0.30).set_delay(0.10)
		# 旧并行组末 = 0.10+0.30=0.40s。
		tw.tween_callback(chip.queue_free).set_delay(0.40)


## 暴雪：**细密斜雪**（很多细长小条，成片向右下抽）+ 一整块低温白雾（低频闪的
## 半透明白罩）+ 一圈霜环。关键词是「密」和「糊」：和雷暴的粗雨丝、潮汐的整面墙
## 在密度和方向上都不一样。
func _overlay_blizzard(r: Rect2, _color: Color) -> void:
	# 霜雾是「整片区域」的底色，不是单个图形：alpha 0.34→0.62。
	# 没有再往 0.75 抬，是因为它会盖满整个 rect、把下面的棋子和卡面糊掉。
	# 【r19 修】原来的 (0.80,0.92,1.0) 半透明压在深色桌布上读起来是「一团灰白」，
	# vision 直接判「颜色较浅、偏淡」——它不是不亮，是**没有颜色**。改成饱和度更高的
	# 冰蓝 (0.62,0.86,1.0)，同样的亮度下眼睛才会读成「至冬的冰」而不是雾霾。
	var fog := _pill(r.get_center(), r.size.x * 1.04, r.size.y * 0.94,
		Color(0.62, 0.86, 1.0, 0.62))
	if fog.get_parent() != null:
		fog.modulate.a = 0.0
		var tf := _batch()
		tf.tween_property(fog, "modulate:a", 1.0, 0.16)
		# 旧顺序：淡入 .16 → 保持 .44（至 .60）→ 淡出 .30（至 .90）→ 释放 .90。
		tf.tween_property(fog, "modulate:a", 0.0, 0.30).set_delay(0.60)
		tf.tween_callback(fog.queue_free).set_delay(0.90)
	_ring(r.get_center(), Color(0.80, 0.94, 1.0, 0.96), r.size.y * 0.52)
	# 【r19 修】vision 反复判「大风雪偏淡」——问题不在亮度而在**边界**：一整块 0.62
	# 半透明的雾没有硬边，眼睛找不到轮廓，只能读成「一片淡淡的灰」。
	# 第一版给它描了圈矩形边框：亮是亮了，但矩形框套在一团椭圆雾上非常生硬（像贴了个相框），
	# 所以改成**撒六角冰晶**——既有明确的高亮块，又正好是至冬的图形语言。
	for i in range(7):
		var a := TAU * float(i) / 7.0 + 0.3
		var rad := minf(r.size.x, r.size.y) * (0.20 + 0.14 * float(i % 3))
		var cp := r.get_center() + Vector2(cos(a) * rad * 1.35, sin(a) * rad * 0.85)
		var sz := 17.0 - 2.0 * float(i % 3)
		var hex := PackedVector2Array()
		for k in range(6):
			var ha := TAU * float(k) / 6.0 + 0.26
			hex.append(cp + Vector2(cos(ha), sin(ha)) * sz)
		var cry := Polygon2D.new()
		cry.polygon = hex
		cry.color = Color(0.96, 0.99, 1.0, 0.92)
		_host(cry)
		cry.modulate.a = 0.0
		# 旧顺序：淡入 .10 → 保持 .30+.04i → 淡出 .26 → 释放。
		var hold_end := 0.10 + 0.30 + 0.04 * float(i)
		var tc := _batch()
		tc.tween_property(cry, "modulate:a", 1.0, 0.10)
		tc.tween_property(cry, "modulate:a", 0.0, 0.26).set_delay(hold_end)
		tc.tween_callback(cry.queue_free).set_delay(hold_end + 0.26)
	# 中心再压一颗成块的白芯，保证 >170 亮像素有集中的来源
	# 【泄漏修复】原来这里是裸的 `_disc(...)`：暴风雪的罩子（fog）、冰晶、斜雪全都有
	# 自己的 Tween 收尾，唯独这颗白芯挂上去就没人管 —— 于是每次 blizzard
	# 都在区域正中留一块永久白圆饼（这就是 existing probe 里那 2 个残留 Panel）。
	# 按「罩子同寿命」淡出：0.16 + 0.44 + 0.30 ≈ 0.90s。
	var snow_core := _disc(r.get_center(), minf(r.size.x, r.size.y) * 0.20,
		Color(0.94, 0.99, 1.0, 0.85))
	_fade_out(snow_core, 0.30, 0.60)
	# 细密斜雪：60 条 3×16 的小条，统一朝右下 25°
	for i in range(60):
		var x := r.position.x - 20.0 + randf() * (r.size.x + 40.0)
		var y := r.position.y + randf() * r.size.y * 0.5
		var flake := _bar(Color(0.96, 0.99, 1.0, 0.92), 3.0, 16.0)
		if flake.get_parent() == null:
			continue
		flake.position = Vector2(x, y)
		flake.rotation = 0.42
		flake.modulate.a = 0.0
		# 旧顺序：interval(d0) → alpha 0.06 与 position 0.62 并行（组 .62s）
		# → alpha 淡出 .12（.62~.74）→ 释放 .74s。
		var d0 := randf() * 0.22
		var td := _batch()
		td.tween_property(flake, "modulate:a", 0.92, 0.06).set_delay(d0)
		td.tween_property(flake, "position",
			Vector2(x + r.size.x * 0.42, y + r.size.y * 0.78), 0.62)\
			.set_delay(d0).set_trans(Tween.TRANS_SINE)
		td.tween_property(flake, "modulate:a", 0.0, 0.12).set_delay(d0 + 0.62)
		td.tween_callback(flake.queue_free).set_delay(d0 + 0.74)
	_burst(r.get_center(), Color(0.86, 0.96, 1.0), ART_SPARK, 26, 210.0, 16.0)


## 把 "liyue:carpet_bomb:meteor" 拆成 ["liyue", "carpet_bomb", "meteor"]。
## 缺的段一律补空串 → 永远是长度 3 的数组，调用方按 parts[0..2] 取即可。
## 没有冒号时：若整串正好是七国之一 → ["<国>", "", ""]（空 shape = 该国默认）；
## 否则 → ["", kind, ""]（当普通卡型处理）。
func _order_split_kind(kind: String) -> Array:
	var raw := kind.strip_edges().to_lower()
	var bits := raw.split(":", false)
	if bits.size() >= 3:
		return [bits[0].strip_edges(), bits[1].strip_edges(), bits[2].strip_edges()]
	if bits.size() == 2:
		return [bits[0].strip_edges(), bits[1].strip_edges(), ""]
	if NATION_ORDER_DEFAULT.has(raw):
		return [raw, "", ""]
	return ["", raw, ""]


## 七国各自的「默认指令形状」（kind 只给了国家名时用哪个）。
## 值和 _order_nation_fx 里认的 key 对齐；这里只是一个说明用的映射表。
const NATION_ORDER_DEFAULT := {
	"mondstadt": "gale",
	"liyue": "pillarfall",
	"inazuma": "thunder",
	"sumeru": "vine",
	"fontaine": "tidewave",
	"natlan": "flame",
	"snezhnaya": "frost",
}


## 按国家播「国家专属指令形状」。返回 true 表示已处理（调用方不再走通用分支）。
##
## 【shape 只用来决定「要不要退回默认」】这七种是「一国的形状语言」，不是「一国的六套卡型」：
## 岩永远是方棱、雷永远是锯齿、草永远是藤蔓……所以只要国家认得出，就用该国的形状，
## 不会因为卡型是 meteor 就把璃月画成陨石（那样国家特色就被卡型吃掉了）。
## shape 的作用只剩下：国家 id 认不出时由调用方拿着 shape 走通用 6 种。
func _order_nation_fx(nation: String, _shape: String, r: Rect2, color: Color) -> bool:
	match nation:
		"mondstadt":
			_order_nation_mondstadt(r, color)
		"liyue":
			_order_nation_liyue(r, color)
		"inazuma":
			_order_nation_inazuma(r, color)
		"sumeru":
			_order_nation_sumeru(r, color)
		"fontaine":
			_order_nation_fontaine(r, color)
		"natlan":
			_order_nation_natlan(r, color)
		"snezhnaya":
			_order_nation_snezhnaya(r, color)
		_:
			return false
	return true


## 蒙德 · 风 · 指令形状：**上扬的羽毛弧线横扫过整片区域**。
## 和 deploy_nation 同一套形状语言：弯的、朝上、轻盈，没有直线也没有方块。
func _order_nation_mondstadt(r: Rect2, _color: Color) -> void:
	var wind := Color(0.58, 0.92, 0.74)
	var pale := Color(0.90, 1.0, 0.94)
	var c := r.get_center()
	_flash(c, 34.0, pale, 0.16)
	_ring_slow(c, Color(wind.r, wind.g, wind.b, 0.90), 120.0, 0.62, 0.0, 5)
	# 三层横扫的羽毛弧：从左下往右上甩，越靠后越宽越淡
	for k in range(3):
		var y0 := r.position.y + r.size.y * (0.62 + 0.13 * float(k))
		var lift := 46.0 + 22.0 * float(k)
		var n := 11
		var abs_pts := PackedVector2Array()
		for i in range(n):
			var t := float(i) / float(n - 1)
			var x := r.position.x + r.size.x * (0.08 + 0.84 * t)
			# 正弦上扬：中段最高，两端贴地 → 一眼是「风往上托」
			abs_pts.append(Vector2(x, y0 - sin(t * PI) * lift))
		# Line2D 是 Node2D，没有 pivot_offset：把点改成相对「弧的起点」，
		# 再让节点放在起点上，这样 scale 才是从起点往外长（不是绕 (0,0) 缩放跑出屏幕）。
		var origin: Vector2 = abs_pts[0]
		var rel := PackedVector2Array()
		for i in range(abs_pts.size()):
			rel.append(abs_pts[i] - origin)
		var arc := _stroke(rel, Color(wind.r, wind.g, wind.b, 0.86 - 0.14 * float(k)),
			13.0 - 2.0 * float(k))
		arc.position = origin
		arc.scale = Vector2(0.55, 0.35)
		# 旧写法 interval(0.05k) 后 set_parallel(true)：interval 与后面属性并入同一并行组，
		# 属性组从 0 起跑；组时长 = max(interval, scale .34, alpha .30+delay(.30-.04k))。
		var tw := _batch()
		var group_t := maxf(0.05 * float(k), 0.30 + (0.30 - 0.04 * float(k)))
		tw.tween_property(arc, "scale", Vector2.ONE, 0.34)\
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(arc, "modulate:a", 0.0, 0.30).set_delay(0.30 - 0.04 * float(k))
		tw.tween_callback(arc.queue_free).set_delay(group_t)
	# 上升的风绒：拉长细条从区域底部往上飘（区别于圆形粒子）
	for i in range(10):
		var fx := _bar(Color(pale.r, pale.g, pale.b, 0.92), 7, 26)
		fx.position = r.position + Vector2(r.size.x * (0.08 + 0.084 * float(i)),
			r.size.y * 0.80)
		var tw2 := _batch()
		tw2.tween_property(fx, "position:y", fx.position.y - r.size.y * 0.62 - 30.0, 0.66)\
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		tw2.tween_property(fx, "rotation", 0.7, 0.66)
		tw2.tween_property(fx, "modulate:a", 0.0, 0.54).set_delay(0.10)
		tw2.tween_callback(fx.queue_free).set_delay(0.66)
	_burst(c, wind, ART_SPARK, 26, 200.0, 18.0)


## 璃月 · 岩 · 指令形状：**方形棱块砸落 + 直角地裂**（唯一的「方」）。
func _order_nation_liyue(r: Rect2, _color: Color) -> void:
	var gold := Color(0.98, 0.80, 0.32)
	var deep := Color(0.74, 0.56, 0.18)
	var c := r.get_center()
	# 层1：覆盖整个 rect 的方框（岩层裂开成方），只转 8° 保住「方形」的读感
	for k in range(2):
		var s := 1.0 - 0.34 * float(k)
		var half := Vector2(r.size.x, r.size.y) * 0.5 * s
		var pts := PackedVector2Array([
			Vector2(-half.x, -half.y), Vector2(half.x, -half.y),
			Vector2(half.x, half.y), Vector2(-half.x, half.y),
			Vector2(-half.x, -half.y)])
		var frame := _stroke(pts, Color(gold.r, gold.g, gold.b, 0.95 - 0.20 * float(k)),
			11.0 - 3.0 * float(k))
		frame.position = c
		frame.scale = Vector2(0.55, 0.55)
		# 旧写法 interval(.06k)+set_parallel：并入同一并行组，属性从 0 起跑；
		# 组末 = max(interval, scale .34, rot .52, alpha .28+.30=.58) = .58。
		var tf := _batch()
		var group_t := maxf(0.06 * float(k), 0.58)
		tf.tween_property(frame, "scale", Vector2(1.06, 1.06), 0.34)\
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tf.tween_property(frame, "rotation", PI * 0.045, 0.52)
		tf.tween_property(frame, "modulate:a", 0.0, 0.30).set_delay(0.28)
		tf.tween_callback(frame.queue_free).set_delay(group_t)
	# 层2：五块方棱从上方垂直砸落，砸在 rect 的不同横坐标上
	for i in range(5):
		var bx := r.position.x + r.size.x * (0.12 + 0.19 * float(i))
		var land := Vector2(bx, r.position.y + r.size.y * (0.34 + 0.10 * float(i % 3)))
		var w := 46.0 - float(i % 3) * 8.0
		var h := 52.0 - float(i % 2) * 10.0
		var holder := Node2D.new()
		_host(holder)
		holder.position = land + Vector2(0, -230.0)
		var blk := _poly(Vector2.ZERO, PackedVector2Array([
			Vector2(-w * 0.5, -h * 0.5), Vector2(w * 0.5, -h * 0.5),
			Vector2(w * 0.5, h * 0.5), Vector2(-w * 0.5, h * 0.5)]),
			Color(gold.r, gold.g, gold.b, 0.95) if i % 2 == 0 else Color(deep.r, deep.g, deep.b, 0.95), holder)
		if blk.get_parent() == null:
			return
		_poly(Vector2(-w * 0.5, -h * 0.5), PackedVector2Array([
			Vector2(0, 0), Vector2(w, 0), Vector2(w * 0.55, h * 0.30),
			Vector2(w * 0.30, h * 0.30)]), Color(1.0, 0.94, 0.70, 0.90), holder)
		var d0 := 0.05 * float(i)
		var tb := _batch()
		# 旧顺序：interval(d0) → 下落到落点 .20 → 落点回调 → 淡出（再延后 .06，持续 .26）→ 释放。
		tb.tween_property(holder, "position", land, 0.20)\
			.set_delay(d0).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tb.tween_callback(func() -> void:
			_ring(land, gold, 58.0)
			_burst(land, Color(0.94, 0.84, 0.52), ART_SMOKE, 10, 110.0, 26.0)).set_delay(d0 + 0.20)
		# 旧顺序：落点回调后 delay .06 → 淡出 .26 → 释放（d0+.52）。
		tb.tween_property(holder, "modulate:a", 0.0, 0.26).set_delay(d0 + 0.26)
		tb.tween_callback(holder.queue_free).set_delay(d0 + 0.52)
	# 层3：直角地裂 —— 沿 rect 底部走「横 → 竖 → 横」，绝不出现曲线
	for i in range(6):
		var x0 := r.position.x + r.size.x * (0.08 + 0.16 * float(i))
		var y0 := r.position.y + r.size.y * (0.74 + 0.05 * float(i % 2))
		var q0 := Vector2(x0, y0)
		var q1 := q0 + Vector2(r.size.x * 0.06, 0)
		var q2 := q1 + Vector2(0, 26.0 + float(i % 3) * 12.0)
		var q3 := q2 + Vector2(r.size.x * 0.05, 0)
		var crack := _stroke(PackedVector2Array([Vector2.ZERO, q1 - q0, q2 - q0, q3 - q0]),
			Color(gold.r, gold.g, gold.b, 0.95), 9.0)
		crack.position = q0
		crack.scale = Vector2(0.2, 0.2)
		_fade_out(crack, 0.40, 0.16 + 0.03 * float(i))
	_burst(c, gold, ART_SPARK, 26, 210.0, 20.0)


## 稻妻 · 雷 · 指令形状：**锯齿闪电链 + 紫色电网**（唯一的「锯齿」）。
func _order_nation_inazuma(r: Rect2, _color: Color) -> void:
	var violet := Color(0.78, 0.58, 1.0)
	var white := Color(0.96, 0.94, 1.0)
	# 层1：5 道折线闪电从 rect 顶部劈到底部，锯齿幅度明显
	for i in range(5):
		var x := r.position.x + r.size.x * (0.10 + 0.20 * float(i))
		var pts := PackedVector2Array()
		pts.append(Vector2(x + 26.0, r.position.y - 40.0))
		for s in range(5):
			var t := float(s + 1) / 5.0
			var px := lerpf(x + 26.0, x + 10.0, t) + (30.0 if s % 2 == 0 else -26.0)
			pts.append(Vector2(px, lerpf(r.position.y - 40.0,
				r.position.y + r.size.y * 0.78, t)))
		var bolt := _stroke(pts, Color(violet.r, violet.g, violet.b, 0.95), 10.0)
		var core := _poly_line(pts, Color(white.r, white.g, white.b, 0.98), 3.5)
		_fade_out(core, 0.28, 0.10)
		_sparkle(pts, white, 8.0, 0.01 * float(i))
		_fade_out(bolt, 0.30, 0.10 + 0.03 * float(i))
	# 层2：紫色电网 —— 横 4 竖 5 的直角网格铺满 rect，闪一次就灭
	for i in range(4):
		var yy := r.position.y + r.size.y * (0.22 + 0.18 * float(i))
		var gh := _poly_line(PackedVector2Array([
			Vector2(r.position.x + r.size.x * 0.06, yy),
			Vector2(r.position.x + r.size.x * 0.94, yy)]),
			Color(violet.r, violet.g, violet.b, 0.85), 4.0)
		gh.modulate.a = 0.0
		var d0 := 0.10 + 0.03 * float(i)
		var twg := _batch()
		twg.tween_property(gh, "modulate:a", 0.90, 0.05).set_delay(d0)
		twg.tween_property(gh, "modulate:a", 0.0, 0.16).set_delay(d0 + 0.05)
		twg.tween_callback(gh.queue_free).set_delay(d0 + 0.21)
	for i in range(5):
		var xx := r.position.x + r.size.x * (0.12 + 0.19 * float(i))
		var gv := _poly_line(PackedVector2Array([
			Vector2(xx, r.position.y + r.size.y * 0.16),
			Vector2(xx, r.position.y + r.size.y * 0.80)]),
			Color(violet.r, violet.g, violet.b, 0.80), 4.0)
		gv.modulate.a = 0.0
		var d0 := 0.10 + 0.04 * float(i)
		var twv := _batch()
		twv.tween_property(gv, "modulate:a", 0.85, 0.05).set_delay(d0)
		twv.tween_property(gv, "modulate:a", 0.0, 0.16).set_delay(d0 + 0.05)
		twv.tween_callback(gv.queue_free).set_delay(d0 + 0.21)
	var c := r.get_center()
	_flash(c, 52.0, Color(0.92, 0.88, 1.0), 0.16)
	_ring(c, violet, 100.0)
	_ring(c, Color(white.r, white.g, white.b, 0.90), 62.0)
	_burst(c, violet, ART_SPARK, 30, 230.0, 20.0)


## 须弥 · 草 · 指令形状：**藤蔓螺旋在 rect 内多处生长 + 孢子上升**。
func _order_nation_sumeru(r: Rect2, _color: Color) -> void:
	var green := Color(0.44, 0.86, 0.42)
	var lime := Color(0.72, 1.0, 0.56)
	# 层1：三处螺旋藤蔓，每处拆成 6 段依次长出来
	var anchors: Array[Vector2] = [
		r.position + r.size * Vector2(0.28, 0.62),
		r.position + r.size * Vector2(0.62, 0.52),
		r.position + r.size * Vector2(0.84, 0.70),
	]
	for a_i in range(anchors.size()):
		var at: Vector2 = anchors[a_i]
		var scale_k := 1.0 + 0.18 * float(a_i)
		var all := PackedVector2Array()
		for i in range(24):
			var t := float(i) / 23.0
			var ang := t * TAU * 2.2
			var rad := 8.0 + t * 46.0 * scale_k
			all.append(Vector2(cos(ang) * rad, sin(ang) * rad + 20.0 - t * 54.0))
		var chunks := 6
		var per := int(ceil(float(all.size() - 1) / float(chunks)))
		for k in range(chunks):
			var i0 := k * per
			var i1: int = mini(i0 + per, all.size() - 1)
			if i1 <= i0:
				continue
			var seg_pts := PackedVector2Array()
			for j in range(i0, i1 + 1):
				seg_pts.append(all[j])
			var seg := _stroke(seg_pts, Color(green.r, green.g, green.b, 0.95), 9.0)
			seg.position = at
			seg.scale = Vector2(0.6, 0.6)
			# 旧写法 interval(0.05k+0.10a)+set_parallel：interval 与属性并入同一并行组，
			# 属性从 0 起跑；组末 = max(interval, scale .10, alpha delay(.26-.02k)+.32)。
			var d0 := 0.05 * float(k) + 0.10 * float(a_i)
			var twv := _batch()
			twv.tween_property(seg, "scale", Vector2.ONE, 0.10)
			twv.tween_property(seg, "modulate:a", 0.0, 0.32).set_delay(0.26 - 0.02 * float(k))
			twv.tween_callback(seg.queue_free).set_delay(maxf(d0, 0.26 - 0.02 * float(k) + 0.32))
	# 层2：叶形（菱形叶，不是圆点）沿 rect 铺开
	for i in range(14):
		var px := r.position.x + r.size.x * (0.06 + 0.066 * float(i))
		var py := r.position.y + r.size.y * (0.30 + 0.44 * float((i * 7) % 9) / 9.0)
		var leaf := _poly(Vector2(px, py), PackedVector2Array([
			Vector2(0, -15), Vector2(7.5, 0), Vector2(0, 15), Vector2(-7.5, 0)]),
			Color(lime.r, lime.g, lime.b, 0.95) if i % 2 == 0 else Color(green.r, green.g, green.b, 0.95))
		if leaf.get_parent() == null:
			continue
		leaf.rotation = float(i) * 0.7
		leaf.scale = Vector2(0.3, 0.3)
		var tl := _batch()
		tl.tween_property(leaf, "scale", Vector2.ONE, 0.20)
		tl.tween_property(leaf, "rotation", float(i) * 0.7 + 1.2, 0.46)
		tl.tween_property(leaf, "modulate:a", 0.0, 0.34).set_delay(0.16)
		tl.tween_callback(leaf.queue_free).set_delay(0.50)
	# 层3：孢子上升 + 草环
	_ring(r.get_center(), green, 110.0)
	for i in range(12):
		var sp := _disc(Vector2(r.position.x + r.size.x * (0.08 + 0.07 * float(i)),
			r.position.y + r.size.y * 0.86), 7.0, Color(lime.r, lime.g, lime.b, 0.92))
		if sp.get_parent() == null:
			continue
		var ts := _batch()
		ts.tween_property(sp, "position",
			sp.position + Vector2(-16.0 + 32.0 * float(i % 3) * 0.5, -r.size.y * 0.66), 0.70)\
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		ts.tween_property(sp, "modulate:a", 0.0, 0.58).set_delay(0.10)
		ts.tween_callback(sp.queue_free).set_delay(0.70)
	_burst(r.get_center(), green, ART_SPARK, 24, 180.0, 18.0)


## 枫丹 · 水 · 指令形状：**压扁的椭圆水波一层层扩散 + 水珠下落**（唯一的「扁圆」）。
func _order_nation_fontaine(r: Rect2, _color: Color) -> void:
	var aqua := Color(0.40, 0.80, 1.0)
	var pale := Color(0.86, 0.97, 1.0)
	var c := r.get_center()
	# 层1：三层「压扁的椭圆」——用 Panel + scale.y 压到 0.1，明显不是正圆
	for i in range(3):
		var w := _pill(c, 60.0, 60.0, Color(aqua.r, aqua.g, aqua.b, 0.0))
		if w.get_parent() == null:
			return
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0, 0, 0, 0)
		sb.set_border_width_all(7)
		sb.border_color = Color(aqua.r, aqua.g, aqua.b, 0.94 - 0.18 * float(i))
		sb.set_corner_radius_all(400)
		w.add_theme_stylebox_override("panel", sb)
		w.scale = Vector2(0.18, 0.06)
		w.pivot_offset = Vector2(30, 30)
		# 旧写法 interval(.07i)+set_parallel：并入同一并行组，属性从 0 起跑；
		# 组末 = max(.07i, scale .54, alpha .12+.44=.56) = .56。
		var twr := _batch()
		twr.tween_property(w, "scale",
			Vector2(r.size.x * (0.62 + 0.26 * float(i)) / 60.0,
				r.size.y * (0.34 + 0.16 * float(i)) / 60.0), 0.54)\
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		twr.tween_property(w, "modulate:a", 0.0, 0.44).set_delay(0.12)
		twr.tween_callback(w.queue_free).set_delay(0.56)
	# 层2：水珠从 rect 顶部下落，落地溅出扁水花
	for i in range(9):
		var dx := r.position.x + r.size.x * (0.08 + 0.10 * float(i))
		var land := Vector2(dx, r.position.y + r.size.y * (0.56 + 0.10 * float(i % 3)))
		var drop := _poly(Vector2(dx, r.position.y - 20.0), PackedVector2Array([
			Vector2(0, -16), Vector2(7, 0), Vector2(0, 14), Vector2(-7, 0)]),
			Color(pale.r, pale.g, pale.b, 0.96))
		if drop.get_parent() == null:
			continue
		var d0 := 0.03 * float(i)
		var td := _batch()
		td.tween_property(drop, "position", land, 0.28)\
			.set_delay(d0).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		td.tween_callback(func() -> void:
			var sp := _disc(land, 9.0, Color(pale.r, pale.g, pale.b, 0.92))
			if sp.get_parent() == null:
				return
			var tsp := _batch()
			tsp.tween_property(sp, "scale", Vector2(3.0, 0.5), 0.22)
			tsp.tween_property(sp, "position:y", sp.position.y - 18.0, 0.22)
			tsp.tween_property(sp, "modulate:a", 0.0, 0.22)
			tsp.tween_callback(sp.queue_free).set_delay(0.22)).set_delay(d0 + 0.28)
		td.tween_property(drop, "modulate:a", 0.0, 0.10).set_delay(d0 + 0.28)
		td.tween_callback(drop.queue_free).set_delay(d0 + 0.38)
	_flash(c, 36.0, pale, 0.16)
	_burst(c, aqua, ART_SPARK, 26, 200.0, 20.0)


## 纳塔 · 火 · 指令形状：**一排上升的火舌 + 火星向上迸射**（唯一的「向上火舌」）。
func _order_nation_natlan(r: Rect2, _color: Color) -> void:
	var flame := Color(1.0, 0.40, 0.14)
	var ember := Color(1.0, 0.80, 0.28)
	var c := r.get_center()
	# 层1：地面火环（扁的，贴着 rect 底边）
	var base_y := r.position.y + r.size.y * 0.80
	for i in range(2):
		var ring := _pill(Vector2(r.position.x + r.size.x * 0.5, base_y),
			70.0, 70.0, Color(flame.r, flame.g, flame.b, 0.0))
		if ring.get_parent() == null:
			return
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0, 0, 0, 0)
		sb.set_border_width_all(6)
		sb.border_color = Color(ember.r, ember.g, ember.b, 0.95 - 0.25 * float(i))
		sb.set_corner_radius_all(400)
		ring.add_theme_stylebox_override("panel", sb)
		ring.scale = Vector2(0.2, 0.06)
		ring.pivot_offset = Vector2(35, 35)
		# 旧写法 interval(.06i)+set_parallel：并入同一并行组，属性从 0 起跑；
		# 组末 = max(.06i, scale .46, alpha .10+.40=.50) = .50。
		var twr := _batch()
		twr.tween_property(ring, "scale",
			Vector2(r.size.x * (0.48 + 0.26 * float(i)) / 70.0,
				r.size.y * (0.16 + 0.10 * float(i)) / 70.0), 0.46)\
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		twr.tween_property(ring, "modulate:a", 0.0, 0.40).set_delay(0.10)
		twr.tween_callback(ring.queue_free).set_delay(0.50)
	# 层2：7 条火舌 —— 舌尖朝上的细长三角，从底边往上窜
	for i in range(7):
		var dx := r.position.x + r.size.x * (0.10 + 0.135 * float(i))
		var h := r.size.y * (0.42 + 0.10 * float(i % 3))
		var tongue := _poly(Vector2(dx, base_y), PackedVector2Array([
			Vector2(-17, 6), Vector2(-8, -h * 0.52), Vector2(1, -h),
			Vector2(10, -h * 0.50), Vector2(17, 6)]),
			Color(flame.r, flame.g, flame.b, 0.93) if i % 2 == 0 else Color(ember.r, ember.g, ember.b, 0.93))
		if tongue.get_parent() == null:
			return
		tongue.scale = Vector2(0.35, 0.10)
		# 旧写法 interval(.03i)+set_parallel：并入同一并行组，属性从 0 起跑；
		# 组末 = max(.03i, scale .26, pos/rot .52, alpha .26+.30=.56) = .56。
		var tw := _batch()
		tw.tween_property(tongue, "scale", Vector2.ONE, 0.26)\
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(tongue, "position:y", tongue.position.y - r.size.y * 0.20, 0.52)\
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		tw.tween_property(tongue, "rotation", 0.14 * float((i % 2) * 2 - 1), 0.52)
		tw.tween_property(tongue, "modulate:a", 0.0, 0.30).set_delay(0.26)
		tw.tween_callback(tongue.queue_free).set_delay(0.56)
	# 层3：火星 —— 负重力，只往上不落
	var p := CPUParticles2D.new()
	p.texture = _particle_tex(ART_FIRE)
	p.position = Vector2(r.position.x + r.size.x * 0.5, base_y)
	p.amount = 40
	p.lifetime = 0.82
	p.one_shot = true
	p.explosiveness = 0.85
	p.direction = Vector2(0, -1)
	p.spread = 48.0
	p.initial_velocity_min = 140.0
	p.initial_velocity_max = 320.0
	p.gravity = Vector2(0, -80)
	var tex_px: float = 64.0
	if p.texture != null:
		tex_px = float(maxi(1, p.texture.get_width()))
	var fit: float = 30.0 / tex_px
	p.scale_amount_min = fit * 0.7
	p.scale_amount_max = fit * 1.4
	p.color = Color(1.0, 0.74, 0.32, 0.95)
	_host(p)
	p.emitting = true
	_fade_out(p, 0.84, 0.0)
	_burst(c, ember, ART_SPARK, 26, 240.0, 20.0)


## 至冬 · 冰 · 指令形状：**六角冰晶 + 霜环**（唯一的「六边形」）。
func _order_nation_snezhnaya(r: Rect2, _color: Color) -> void:
	var ice := Color(0.66, 0.93, 1.0)
	var white := Color(0.94, 0.99, 1.0)
	var c := r.get_center()
	_flash(c, 44.0, white, 0.18)
	# 层1：霜环（外大冷环 + 内白环）
	_ring(c, ice, 118.0)
	_ring(c, Color(white.r, white.g, white.b, 0.92), 74.0)
	# 层2：三朵六边形冰晶 —— 闭合六边形描边，scale 0.3 → 1 并旋转
	var spots: Array[Vector2] = [
		c + Vector2(-r.size.x * 0.28, -r.size.y * 0.16),
		c + Vector2(r.size.x * 0.26, -r.size.y * 0.10),
		c + Vector2(r.size.x * 0.02, r.size.y * 0.24),
	]
	for s_i in range(spots.size()):
		var at: Vector2 = spots[s_i]
		var rad := 52.0 + 12.0 * float(s_i)
		var hex_pts := PackedVector2Array()
		for i in range(7):
			var a := float(i) / 6.0 * TAU - PI * 0.5
			hex_pts.append(Vector2(cos(a), sin(a)) * rad)
		var hex := _stroke(hex_pts, Color(ice.r, ice.g, ice.b, 0.95), 11.0)
		hex.position = at
		hex.scale = Vector2(0.30, 0.30)
		# 旧写法 interval(.06*s)+set_parallel：并入同一并行组，属性从 0 起跑；
		# 组末 = max(.06s, scale .28, rot .52, alpha .26+.26=.52) = .52。
		var twh := _batch()
		twh.tween_property(hex, "scale", Vector2.ONE, 0.28)\
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		twh.tween_property(hex, "rotation", PI / 6.0, 0.52)
		twh.tween_property(hex, "modulate:a", 0.0, 0.26).set_delay(0.26)
		twh.tween_callback(hex.queue_free).set_delay(0.52)
		# 六根放射冰棱 + 尖端亮点
		for i in range(6):
			var a2 := float(i) / 6.0 * TAU - PI * 0.5
			var dirv := Vector2(cos(a2), sin(a2))
			var shard := _stroke(PackedVector2Array([Vector2.ZERO, dirv * rad * 1.7]),
				Color(white.r, white.g, white.b, 0.95), 8.0)
			shard.position = at
			shard.scale = Vector2(0.25, 0.25)
			# 旧写法 interval(.04i+.06s)+set_parallel：并入同一并行组，属性从 0 起跑；
			# 组末 = max(interval, scale .24, alpha .20+.26=.46) = .46。
			var tws := _batch()
			tws.tween_property(shard, "scale", Vector2.ONE, 0.24)\
				.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			tws.tween_property(shard, "modulate:a", 0.0, 0.26).set_delay(0.20)
			tws.tween_callback(shard.queue_free).set_delay(0.46)
			var glint := _bar(Color(1, 1, 1, 0.98), 12, 12)
			glint.position = at + dirv * rad * 1.7 - Vector2(6, 6)
			glint.rotation = a2
			_fade_out(glint, 0.34, 0.10 + 0.03 * float(i))
	# 层3：冰屑粒子
	_burst(c, white, ART_SPARK, 30, 220.0, 20.0)
	_burst(c, ice, ART_SMOKE, 10, 100.0, 30.0)



## 地毯式轰炸（重点）：9 架轰炸机影子斜掠 → 14 颗炸弹错落落下 → 每颗大火环 + 灰烟。
## 全程约 1.3 秒，全靠 delay 做先后，不用 await。
func _order_carpet_bomb(r: Rect2, _color: Color) -> void:
	var fire := Color(1.0, 0.52, 0.18)
	var shadow := Color(0.04, 0.05, 0.07, 0.78)
	var x0 := r.position.x + r.size.x * 0.12
	var x1 := r.position.x + r.size.x * 0.88
	var planes := 9
	# ---- 1) 轰炸机影子：深色椭圆机身 + 两片翼形三角，从左上斜掠到右下
	for i in range(planes):
		var t := float(i) / float(maxi(1, planes - 1))
		var sx := lerpf(x0, x1, t)
		var start := Vector2(sx - 110.0, r.position.y - 52.0)
		var finish := Vector2(sx + 110.0, r.position.y + r.size.y * 0.62)
		var holder := Node2D.new()
		_host(holder)
		holder.position = start
		holder.modulate.a = 0.0
		_pill(Vector2.ZERO, 54.0, 20.0, shadow, holder)
		_poly(Vector2(-2, 0), PackedVector2Array([
			Vector2(0, -3), Vector2(-40, 10), Vector2(-4, 13)]), shadow, holder)
		_poly(Vector2(2, 0), PackedVector2Array([
			Vector2(0, -3), Vector2(40, 10), Vector2(4, 13)]), shadow, holder)
		# 旧时间线（set_parallel 从第一项起）：alpha 淡入 [d, d+.10]、位移 [d, d+.52]，
		# 其中 d = .03i；组末 d+.52 → 链式淡出 .14（至 d+.66）→ 释放 d+.66。
		var d0 := 0.03 * float(i)
		var tp := _batch()
		tp.tween_property(holder, "modulate:a", 0.95, 0.10).set_delay(0.03 * float(i))
		tp.tween_property(holder, "position", finish, 0.52)\
			.set_delay(d0).set_trans(Tween.TRANS_LINEAR)
		tp.tween_property(holder, "modulate:a", 0.0, 0.14).set_delay(d0 + 0.52)
		tp.tween_callback(holder.queue_free).set_delay(d0 + 0.66)
	# ---- 2) 炸弹：小竖条 + 尾焰，从影子下方投出，落地爆大火环 + 灰烟
	var bombs := 14
	for i in range(bombs):
		var bt := float(i) / float(maxi(1, bombs - 1))
		var bx := lerpf(r.position.x + r.size.x * 0.16, r.position.x + r.size.x * 0.84, bt)
		var by := r.position.y + r.size.y * (0.28 + 0.42 * bt)
		var start2 := Vector2(bx + 40.0, r.position.y - 30.0)
		var land := Vector2(bx, by)
		var holder2 := Node2D.new()
		_host(holder2)
		holder2.position = start2
		_pill(Vector2.ZERO, 9.0, 24.0, Color(0.16, 0.15, 0.17, 0.98), holder2)
		_disc(Vector2(0, -16), 8.0, Color(1.0, 0.70, 0.26, 0.90), holder2)
		# 旧顺序：interval(d0) → 下落到落点 .24 → 落地冲击与释放回调（d0+.24）。
		var d0 := 0.16 + 0.030 * float(i)
		var tb := _batch()
		tb.tween_property(holder2, "position", land, 0.24)\
			.set_delay(d0).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tb.tween_callback(func() -> void: _bomb_impact(land, fire)).set_delay(d0 + 0.24)
		tb.tween_callback(holder2.queue_free).set_delay(d0 + 0.24)


## 单颗炸弹落地：大火环 + 横向火舌 + 灰烟 + 闪光 + 碎块。
func _bomb_impact(at: Vector2, fire: Color) -> void:
	_flash(at, 26.0, Color(1.0, 0.88, 0.58), 0.16)
	_ring(at, fire, 58.0)
	_ring(at, Color(1.0, 0.82, 0.42, 0.90), 34.0)
	var f := _pill(at, 90.0, 26.0, Color(fire.r, fire.g, fire.b, 0.92))
	if f.get_parent() != null:
		f.scale = Vector2(0.30, 1.0)
		var tw := _batch()
		tw.tween_property(f, "scale", Vector2(1.7, 0.8), 0.24)\
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(f, "modulate:a", 0.0, 0.28)
		tw.tween_callback(f.queue_free).set_delay(0.28)
	_burst(at, Color(0.56, 0.54, 0.51), ART_SMOKE, 14, 100.0, 34.0)
	_burst(at, fire, ART_FIRE, 18, 170.0, 26.0)


## 陨石：一颗大陨石带三层拖尾从右上斜落 → 落地大范围火环 + 碎裂方块。
func _order_meteor(r: Rect2, _color: Color) -> void:
	var c := r.get_center()
	var fire := Color(1.0, 0.48, 0.16)
	var start := c + Vector2(260.0, -260.0)
	var holder := Node2D.new()
	_host(holder)
	holder.position = start
	# 拖尾在主体后面（右上方），越靠后越淡越小
	for i in range(4):
		_disc(Vector2(float(i + 1) * 26.0, float(i + 1) * -22.0), 22.0 - float(i) * 4.0,
			Color(1.0, 0.62, 0.24, 0.60 - 0.11 * float(i)), holder)
	_disc(Vector2.ZERO, 44.0, Color(0.26, 0.13, 0.08, 0.98), holder)
	_disc(Vector2.ZERO, 26.0, Color(1.0, 0.74, 0.32, 0.95), holder)
	var tm := _batch()
	tm.tween_property(holder, "position", c, 0.46)\
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	# 拖尾必须始终指向「它来的方向」（右上方）。之前让它转到 -1.4，拖尾就甩到了
	# 右下方、像一根插在地上的棍子 —— 所以只做小幅摆动，绝不转到大角度。
	tm.tween_property(holder, "rotation", -0.34, 0.46)
	tm.tween_callback(func() -> void: _meteor_impact(c, fire)).set_delay(0.46)
	tm.tween_callback(holder.queue_free).set_delay(0.46)


func _meteor_impact(at: Vector2, fire: Color) -> void:
	_flash(at, 60.0, Color(1.0, 0.94, 0.76), 0.22)
	_ring(at, fire, 128.0)
	_ring(at, Color(1.0, 0.80, 0.44), 84.0)
	_ring(at, Color(1.0, 0.96, 0.80, 0.90), 50.0)
	_rays(at, fire, 12, 20.0, 120.0, 10.0)
	_burst(at, fire, ART_FIRE, 34, 290.0, 30.0)
	_burst(at, Color(0.44, 0.40, 0.36), ART_SMOKE, 20, 140.0, 40.0)
	# 碎裂方块：向外飞散并带一点下坠
	for i in range(12):
		var a := float(i) / 12.0 * TAU + 0.3
		var dirv := Vector2(cos(a), sin(a))
		var chip := _bar(Color(0.30, 0.24, 0.20, 0.98), 16, 16)
		if chip.get_parent() == null:
			return
		chip.position = at - Vector2(8, 8)
		var tw := _batch()
		tw.tween_property(chip, "position",
			at + dirv * (74.0 + float(i % 4) * 18.0) - Vector2(8, 8) + Vector2(0, 22), 0.38)\
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(chip, "rotation", dirv.angle() + 1.4, 0.38)
		tw.tween_property(chip, "modulate:a", 0.0, 0.38).set_delay(0.12)
		tw.tween_callback(chip.queue_free).set_delay(0.50)


## 雷暴：rect 顶部连续 6 道粗折线天雷（错开 130ms 反复劈）+ 蓝白雨线段 + 地面环。
func _order_storm(r: Rect2, _color: Color) -> void:
	var bolt_col := Color(0.88, 0.94, 1.0, 0.98)
	var glow_col := Color(0.56, 0.72, 1.0, 0.80)
	for i in range(6):
		var x := r.position.x + r.size.x * (0.10 + 0.16 * float(i))
		var top := Vector2(x, r.position.y - 50.0)
		var ground := Vector2(x + 30.0, r.position.y + r.size.y * 0.72)
		var pts := PackedVector2Array()
		pts.append(top)
		for s in range(4):
			var t := float(s + 1) / 4.0
			var px := lerpf(top.x, ground.x, t) + (22.0 if s % 2 == 0 else -24.0)
			pts.append(Vector2(px, lerpf(top.y, ground.y, t)))
		var line := _poly_line(pts, bolt_col, 6.0)
		var glow := _poly_line(pts, glow_col, 20.0)
		line.modulate.a = 0.0
		glow.modulate.a = 0.0
		# 旧顺序：interval(d0) → line/glow 同帧淡入 .04 → 同帧淡出 .18 → 两者释放（d0+.22）。
		var d0 := 0.13 * float(i)
		var tw := _batch()
		tw.tween_property(line, "modulate:a", 1.0, 0.04).set_delay(d0)
		tw.tween_property(glow, "modulate:a", 0.85, 0.04).set_delay(d0)
		tw.tween_property(line, "modulate:a", 0.0, 0.18).set_delay(d0 + 0.04)
		tw.tween_property(glow, "modulate:a", 0.0, 0.18).set_delay(d0 + 0.04)
		tw.tween_callback(line.queue_free).set_delay(d0 + 0.22)
		tw.tween_callback(glow.queue_free).set_delay(d0 + 0.22)
		# 落点小爆
		_batch().tween_callback(func() -> void: _ring(ground, Color(0.76, 0.86, 1.0), 52.0)).set_delay(d0 + 0.02)
	# 细雨：短线段斜落，铺满 rect
	for i in range(34):
		var x2 := r.position.x + randf() * r.size.x
		var y2 := r.position.y + randf() * r.size.y * 0.40
		var drop := _bar(Color(0.80, 0.90, 1.0, 0.82), 4, 20)
		if drop.get_parent() == null:
			return
		drop.position = Vector2(x2, y2)
		drop.rotation = 0.22
		var dur := 0.44 + randf() * 0.22
		var td := _batch()
		td.tween_property(drop, "position", Vector2(x2 - 32.0, y2 + 140.0),
			dur)
		td.tween_property(drop, "modulate:a", 0.0, 0.28).set_delay(0.28)
		td.tween_callback(drop.queue_free).set_delay(maxf(dur, 0.56))
	_burst(r.get_center(), Color(0.66, 0.80, 1.0), ART_SPARK, 28, 190.0, 20.0)


## 潮汐：rect 底部一排横向水波条（更高更亮），正弦上下起伏 + 水花上溅。
func _order_tide(r: Rect2, _color: Color) -> void:
	var aqua := Color(0.36, 0.80, 1.0, 0.80)
	var base_y := r.position.y + r.size.y * 0.68
	var bars := 6
	var cx := r.get_center().x
	for i in range(bars):
		var w := r.size.x * (0.78 - 0.08 * float(i))
		var h := 18.0 + float(i % 3) * 9.0
		var wave := _pill(Vector2(cx, base_y + float(i) * 16.0), w, h,
			Color(aqua.r, aqua.g, aqua.b, maxf(0.82 - 0.07 * float(i), 0.60)))
		if wave.get_parent() == null:
			return
		var y0 := wave.position.y
		var tw := _batch()
		for k in range(3):
			tw.tween_property(wave, "position:y", y0 - 14.0, 0.16)\
				.set_delay(0.32 * float(k)).set_trans(Tween.TRANS_SINE)
			tw.tween_property(wave, "position:y", y0, 0.16)\
				.set_delay(0.32 * float(k) + 0.16).set_trans(Tween.TRANS_SINE)
		tw.tween_property(wave, "modulate:a", 0.0, 0.24).set_delay(0.96)
		tw.tween_callback(wave.queue_free).set_delay(1.20)
	# 水花：从水面溅起又落回
	for i in range(12):
		var sx := r.position.x + r.size.x * (0.08 + 0.075 * float(i))
		var splash := _disc(Vector2(sx, base_y + 16.0), 8.0,
			Color(0.82, 0.96, 1.0, 0.95))
		if splash.get_parent() == null:
			return
		var start_y := splash.position.y
		var d0 := 0.05 * float(i)
		var ts := _batch()
		ts.tween_property(splash, "position:y", start_y - (42.0 + float(i % 3) * 16.0), 0.18)\
			.set_delay(d0).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		ts.tween_property(splash, "position:y", start_y + 8.0, 0.20)\
			.set_delay(d0 + 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		ts.tween_property(splash, "modulate:a", 0.0, 0.14).set_delay(d0 + 0.38)
		ts.tween_callback(splash.queue_free).set_delay(d0 + 0.52)


## 地震：rect 内粗横向裂纹折线 + 从地面顶出来的大地刺。
func _order_quake(r: Rect2, _color: Color) -> void:
	var rock := Color(0.94, 0.76, 0.40, 0.96)
	for k in range(3):
		var y := r.position.y + r.size.y * (0.30 + 0.20 * float(k))
		var pts := PackedVector2Array()
		var segs := 6
		for i in range(segs + 1):
			var t := float(i) / float(segs)
			var px := r.position.x + r.size.x * (0.08 + 0.84 * t)
			pts.append(Vector2(px, y + (10.0 if i % 2 == 0 else -12.0)))
		var crack := _stroke(pts, rock, 8.0)
		_fade_out(crack, 0.38, 0.22 + 0.06 * float(k))
	# 地刺：底边为轴，scale.y 0.05 → 1 顶出来
	for i in range(9):
		var x := r.position.x + r.size.x * (0.08 + 0.10 * float(i))
		var base_y := r.position.y + r.size.y * 0.84
		var hgt := 42.0 + float(i % 3) * 26.0
		var spike := _poly(Vector2(x, base_y), PackedVector2Array([
			Vector2(-16, 0), Vector2(16, 0), Vector2(0, -hgt)]), rock)
		if spike.get_parent() == null:
			return
		spike.scale = Vector2(1.0, 0.05)
		# 旧顺序：interval(d0) → scale.y .18 → alpha（延后 .12 再 .30，即 d0+.30~.60）→ 释放 d0+.60。
		var d0 := 0.05 * float(i)
		var tw := _batch()
		tw.tween_property(spike, "scale:y", 1.0, 0.18)\
			.set_delay(d0).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(spike, "modulate:a", 0.0, 0.30).set_delay(d0 + 0.30)
		tw.tween_callback(spike.queue_free).set_delay(d0 + 0.60)
	_burst(r.get_center(), Color(0.90, 0.76, 0.50), ART_SMOKE, 20, 130.0, 36.0)
	_burst(r.get_center(), rock, ART_SPARK, 18, 170.0, 20.0)


## 暴风雪：一个大的淡蓝椭圆罩 + 大量大颗白点斜向右下飘 + 霜环。
func _order_blizzard(r: Rect2, _color: Color) -> void:
	# 同 fog：整片罩子只抬到 0.62，细节靠下面 44 颗大雪点去撑
	var dome := _pill(r.get_center() + Vector2(0, 6), r.size.x * 0.96, r.size.y * 0.84,
		Color(0.66, 0.88, 1.0, 0.62))
	if dome.get_parent() != null:
		dome.modulate.a = 0.0
		# 旧顺序：淡入 .18 → 保持 .30（至 .48）→ 淡出 .34（至 .82）→ 释放 .82。
		var td := _batch()
		td.tween_property(dome, "modulate:a", 1.0, 0.18)
		td.tween_property(dome, "modulate:a", 0.0, 0.34).set_delay(0.48)
		td.tween_callback(dome.queue_free).set_delay(0.82)
	_ring(r.get_center(), Color(0.74, 0.92, 1.0), 110.0)
	for i in range(44):
		var x := r.position.x + randf() * r.size.x
		var y := r.position.y + randf() * r.size.y
		var rad := 4.0 + randf() * 5.0
		var dot := _disc(Vector2(x, y), rad, Color(0.96, 0.99, 1.0, 0.96))
		if dot.get_parent() == null:
			return
		dot.modulate.a = 0.0
		# 旧顺序：interval(d0) → alpha 淡入 .08 与位移 .66 并行（组 .66）→ alpha .14 → 释放 .80。
		var d0 := randf() * 0.28
		var tw := _batch()
		tw.tween_property(dot, "modulate:a", 0.96, 0.08).set_delay(d0)
		tw.tween_property(dot, "position",
			Vector2(x + 56.0, y + r.size.y * 0.62), 0.66).set_delay(d0).set_trans(Tween.TRANS_SINE)
		tw.tween_property(dot, "modulate:a", 0.0, 0.14).set_delay(d0 + 0.66)
		tw.tween_callback(dot.queue_free).set_delay(d0 + 0.80)


## 通用大特效：中心大圆爆发 + 三层冲击环 + 放射线 + 火花。
func _order_generic_big(r: Rect2, color: Color) -> void:
	var c := r.get_center()
	_flash(c, 56.0, Color(1.0, 0.95, 0.85), 0.24)
	_ring(c, color, 120.0)
	_ring(c, Color(color.r, color.g, color.b, 0.90), 80.0)
	_ring(c, Color(1, 1, 1, 0.85), 46.0)
	_rays(c, color, 12, 20.0, 118.0, 10.0)
	_burst(c, color, ART_SPARK, 38, 300.0, 24.0)
	_burst(c, color, ART_FIRE, 18, 220.0, 30.0)
	var core := _disc(c, 40.0, Color(color.r, color.g, color.b, 0.90))
	if core.get_parent() == null:
		return
	core.scale = Vector2(0.3, 0.3)
	var tw := _batch()
	tw.tween_property(core, "scale", Vector2(2.8, 2.8), 0.38)\
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(core, "modulate:a", 0.0, 0.40)
	tw.tween_callback(core.queue_free).set_delay(0.40)
