extends "res://src/ui/fx_base.gd"
## 国家特色部署特效（从 fx_layer.gd 拆出）：deploy_nation + 七国 _deploy_*。
## 只依赖 fx_base.gd 的共享状态与绘制工具；挂节点仍走 self 上的 _host / _with_stage。

# ================================================================ 国家特色部署特效
#
# 【七国形状语言】—— 必须肉眼可区分，不是同一条线换颜色：
#   mondstadt 风：向上扬起的羽毛弧线（弯的、朝上、旋转的风涡）
#   liyue     岩：方形棱块垂直砸落（方的、重的、笔直的地裂）
#   inazuma   雷：折线闪电链 + 紫色电网（锯齿、直角拐折、频闪）
#   sumeru    草：藤蔓螺旋生长 + 孢子（螺旋曲线、缓慢、绿色）
#   fontaine  水：压扁的椭圆水波纹一层层扩散 + 水珠下落（扁圆、水平）
#   natlan    火：上升的火舌（舌状三角、向上窜）+ 火星
#   snezhnaya 冰：六角冰晶 + 霜环（六边形、放射棱、冷白）

## 带国家特色的部署演出：一条「指向性指令」从 from 射向 to，落点按七国各有一套视觉。
## 效果完全由玩家指定的 from/to 决定 —— 与随机数无关；颜色可用 nation 色兜底。
## 所有节点 Tween 自驱、播完 queue_free；_enabled=false 时什么也不做。
## land_delay > 0 时先等落地动画（card_drop 约 0.28s）走完再放国家特效：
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
	# ---- 共通层：一条从手牌区指向落点的「指令射线」（主光 + 外发光）+ 目标锁定环
	var dir := to - from
	var len := dir.length()
	if len > 1.0:
		var guide := _stroke(PackedVector2Array([from, to]), Color(color.r, color.g, color.b, 0.85), 6.0)
		_fade_out(guide, 0.34, 0.06)
		var n := int(clampf(len / 26.0, 5.0, 16.0))
		for i in range(n):
			var t := float(i + 1) / float(n + 1)
			var d := _bar(Color(color.r, color.g, color.b, 0.95), 8, 8)
			d.position = from.lerp(to, t) - Vector2(4, 4)
			_fade_out(d, 0.32, 0.26 * t)
	# 目标点起手闪光（所有国家共用，让落点先「亮」起来）
	_flash(to, 40.0, Color(1, 1, 1), 0.16)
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
			_ring(to, color, 70.0)
			_burst(to, color, ART_SPARK, 20, 180.0, 18.0)


## 蒙德·风：向上扬起的羽毛弧线 —— 四片「羽毛」从落点向上向外扫开，边转边升。
## 形状语言：**弯的弧、朝上、轻盈**（没有直线、没有方块）。
func _deploy_mondstadt(at: Vector2, color: Color) -> void:
	var wind := Color(0.58, 0.92, 0.74)
	var pale := Color(0.90, 1.0, 0.94)
	# 层1：风眼 + 上扬风环（双层圆环，明确的「起风」）
	_flash(at + Vector2(0, -6), 26.0, pale, 0.14)
	_ring(at, wind, 64.0)
	_ring_slow(at, Color(wind.r, wind.g, wind.b, 0.85), 92.0, 0.72, 0.08, 4)
	# 层2：四片羽毛 —— 每片是一根「上窄下宽、向右上弯」的弧，带旋转与上升
	for i in range(4):
		var side := -1.0 if i % 2 == 0 else 1.0
		var base_a := -PI * 0.5 + side * (0.36 + 0.22 * float(i / 2))
		var pts := PackedVector2Array()
		var n := 9
		for k in range(n):
			var t := float(k) / float(n - 1)
			# 越往上越往两侧甩（羽毛的尖端外翻），并整体向右上倾斜
			var ang := base_a + side * (0.55 * t * t)
			var r := 14.0 + 96.0 * t
			pts.append(Vector2(cos(ang) * r * 0.92 + 26.0 * t * side, sin(ang) * r))
		var feather := _stroke(pts, Color(wind.r, wind.g, wind.b, 0.92), 11.0)
		feather.position = at + Vector2(0, 16.0)
		feather.scale = Vector2(0.32, 0.32)
		var tw := create_tween()
		tw.set_parallel(true)
		tw.tween_property(feather, "scale", Vector2(1.0, 1.0), 0.46)\
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(feather, "rotation", side * 0.30, 0.52)\
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		tw.tween_property(feather, "position:y", at.y - 26.0 + 16.0, 0.52)\
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		tw.tween_property(feather, "modulate:a", 0.0, 0.28).set_delay(0.26)
		tw.chain().tween_callback(feather.queue_free)
		# 羽毛尖的亮点，指向「往哪儿飘」
		var tip: Vector2 = at + pts[pts.size() - 1] + Vector2(0, 16.0)
		var spark := _bar(Color(1.0, 1.0, 1.0, 0.95), 10, 10)
		spark.position = tip - Vector2(5, 5)
		_fade_out(spark, 0.34, 0.10 + 0.04 * float(i))
	# 层3：上升的风绒（拉长的细条往上飘，明显区别于圆形粒子）
	for i in range(9):
		var fx := _bar(Color(pale.r, pale.g, pale.b, 0.90), 6, 22)
		fx.position = at + Vector2(float(i % 5) * 26.0 - 52.0, 30.0 + float(i % 3) * 8.0)
		var tw2 := create_tween()
		tw2.set_parallel(true)
		tw2.tween_property(fx, "position:y", fx.position.y - 110.0 - float(i % 4) * 16.0, 0.66)\
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		tw2.tween_property(fx, "rotation", 0.6, 0.66)
		tw2.tween_property(fx, "modulate:a", 0.0, 0.56).set_delay(0.10)
		tw2.chain().tween_callback(fx.queue_free)
	_burst(at, wind, ART_SPARK, 26, 200.0, 18.0)


## 璃月·岩：方形棱块垂直砸落 + 笔直地裂 —— 全是直角与方，没有一条曲线。
func _deploy_liyue(at: Vector2, color: Color) -> void:
	var gold := Color(0.98, 0.80, 0.32)
	var deep := Color(0.72, 0.54, 0.18)
	# 层1：正方形冲击框 —— 四条边拼一个闭合方框，向外撑开。
	# 岩是方的：这里刻意不用圆环（七国里只有璃月的「环」是方的）。
	var sq := 58.0
	var frame_pts := PackedVector2Array([
		Vector2(-sq * 0.5, -sq * 0.5), Vector2(sq * 0.5, -sq * 0.5),
		Vector2(sq * 0.5, sq * 0.5), Vector2(-sq * 0.5, sq * 0.5),
		Vector2(-sq * 0.5, -sq * 0.5)])
	var frame := _stroke(frame_pts, Color(gold.r, gold.g, gold.b, 0.95), 8.0)
	frame.position = at
	frame.scale = Vector2(0.55, 0.55)
	var twf := create_tween()
	twf.set_parallel(true)
	twf.tween_property(frame, "scale", Vector2(1.75, 1.75), 0.36)\
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	# 只转一点点：转 45° 会变成菱形轮廓，就不是「方形岩层」了
	twf.tween_property(frame, "rotation", PI * 0.08, 0.52)\
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	twf.tween_property(frame, "modulate:a", 0.0, 0.30).set_delay(0.24)
	twf.chain().tween_callback(frame.queue_free)
	# 第二层方框：比第一层小 0.6 倍、慢 80ms，让「方块」有厚度
	var frame2_pts := PackedVector2Array()
	for k in range(5):
		frame2_pts.append(frame_pts[k] * 0.6)
	var frame2 := _stroke(frame2_pts, Color(1.0, 0.94, 0.66, 0.90), 6.0)
	frame2.position = at
	frame2.scale = Vector2(0.5, 0.5)
	var twf2 := create_tween()
	twf2.tween_interval(0.08)
	twf2.set_parallel(true)
	twf2.tween_property(frame2, "scale", Vector2(1.9, 1.9), 0.34)\
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	twf2.tween_property(frame2, "modulate:a", 0.0, 0.28).set_delay(0.18)
	twf2.chain().tween_callback(frame2.queue_free)
	# 层2：三块方棱从上方砸落（方、重、落地即停），落地各起一小圈环与尘土
	for i in range(3):
		var w := 46.0 - float(i) * 10.0
		var h := 52.0 - float(i) * 8.0
		var land := at + Vector2(float(i - 1) * 42.0, -6.0)
		var holder := Node2D.new()
		_host(holder)
		holder.position = land + Vector2(0, -220.0)
		var block := _poly(Vector2.ZERO, PackedVector2Array([
			Vector2(-w * 0.5, -h * 0.5), Vector2(w * 0.5, -h * 0.5),
			Vector2(w * 0.5, h * 0.5), Vector2(-w * 0.5, h * 0.5)]),
			Color(gold.r, gold.g, gold.b, 0.95) if i == 1 else Color(deep.r, deep.g, deep.b, 0.95), holder)
		if block.get_parent() == null:
			return
		# 顶部高光小方：让方块有「岩块」的体积感（挂在 holder 上，跟着一起落、一起删）
		_poly(Vector2(-w * 0.5, -h * 0.5), PackedVector2Array([
			Vector2(0, 0), Vector2(w, 0), Vector2(w * 0.55, h * 0.30), Vector2(w * 0.30, h * 0.30)]),
			Color(1.0, 0.94, 0.70, 0.90), holder)
		var tb := create_tween()
		tb.tween_interval(0.05 * float(i))
		tb.tween_property(holder, "position", land, 0.20)\
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tb.tween_callback(func() -> void:
			_ring(land, gold, 58.0)
			_burst(land, Color(0.94, 0.84, 0.52), ART_SMOKE, 10, 110.0, 26.0))
		tb.tween_property(holder, "modulate:a", 0.0, 0.26).set_delay(0.06)
		tb.tween_callback(holder.queue_free)
	# 层3：地裂 —— 只走直角折线（先横再竖再横），一眼是「岩层断开」
	for i in range(4):
		var a := float(i) / 4.0 * TAU + 0.4
		var dirv := Vector2(cos(a), sin(a))
		var step := dirv * 34.0
		var q0 := step * 0.25
		var q1 := q0 + Vector2(step.x, 0)
		var q2 := q1 + Vector2(0, step.y)
		var crack := _stroke(PackedVector2Array([q0, q1, q2]), Color(gold.r, gold.g, gold.b, 0.95), 8.0)
		crack.position = at
		crack.scale = Vector2(0.2, 0.2)
		var tw3 := create_tween()
		tw3.set_parallel(true)
		tw3.tween_property(crack, "scale", Vector2(1.25, 1.25), 0.30)\
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw3.tween_property(crack, "modulate:a", 0.0, 0.34).set_delay(0.10)
		tw3.chain().tween_callback(crack.queue_free)
	_burst(at, gold, ART_SPARK, 26, 210.0, 20.0)


## 稻妻·雷：折线闪电链（粗发光 + 白芯）+ 短暂紫色电网 —— 全是锯齿与直角，无曲线。
func _deploy_inazuma(at: Vector2, color: Color) -> void:
	var violet := Color(0.78, 0.58, 1.0)
	var white := Color(0.96, 0.94, 1.0)
	# 层1：三道折线闪电从不同高度劈到落点（锯齿越大越像雷）
	var strike_top := at.y - 210.0
	for i in range(3):
		var x := at.x + float(i - 1) * 30.0
		var pts := PackedVector2Array()
		pts.append(Vector2(x + 34.0, strike_top - at.y))
		var seg := 6
		for s in range(seg):
			var t := float(s + 1) / float(seg)
			var px := lerpf(x + 34.0, at.x, t) + (26.0 if s % 2 == 0 else -22.0) - at.x
			pts.append(Vector2(px, lerpf(strike_top, at.y, t) - at.y))
		var bolt := _stroke(pts, Color(violet.r, violet.g, violet.b, 0.95), 9.0 if i == 1 else 6.0)
		bolt.position = at
		if i == 1:
			# 白芯另一条更细的线，压在紫色主体上
			var core := _poly_line(pts, Color(white.r, white.g, white.b, 0.98), 3.0)
			core.position = at
			_fade_out(core, 0.30, 0.10)
		# 碎光：坐标是相对 at 的
		_sparkle(pts, white, 8.0, 0.01 * float(i), at)
		_fade_out(bolt, 0.30, 0.12 + 0.04 * float(i))
	# 层2：紫色电网 —— 横 3 竖 3 的直角网格，闪一次就消失
	for i in range(3):
		var yy := -26.0 - float(i) * 34.0
		var gh := _poly_line(PackedVector2Array([Vector2(-82.0, yy), Vector2(82.0, yy)]),
			Color(violet.r, violet.g, violet.b, 0.85), 4.0)
		gh.position = at
		gh.modulate.a = 0.0
		var twg := create_tween()
		twg.tween_interval(0.10 + 0.03 * float(i))
		twg.tween_property(gh, "modulate:a", 0.9, 0.05)
		twg.tween_property(gh, "modulate:a", 0.0, 0.16)
		twg.tween_callback(gh.queue_free)
	for i in range(3):
		var xx := float(i - 1) * 46.0
		var gv := _poly_line(PackedVector2Array([Vector2(xx, -100.0), Vector2(xx, 16.0)]),
			Color(violet.r, violet.g, violet.b, 0.80), 4.0)
		gv.position = at
		gv.modulate.a = 0.0
		var twv := create_tween()
		twv.tween_interval(0.10 + 0.04 * float(i))
		twv.tween_property(gv, "modulate:a", 0.85, 0.05)
		twv.tween_property(gv, "modulate:a", 0.0, 0.16)
		twv.tween_callback(gv.queue_free)
	# 层3：落点频闪（两次亮暗交替）+ 紫环 + 粒子
	# 注意：用圆形闪光，不要用大方块 —— 方块在截图上看起来像一个灰色 UI 遮罩。
	_flash(at, 58.0, Color(0.92, 0.88, 1.0), 0.14)
	var tf := create_tween()
	tf.tween_interval(0.10)
	tf.tween_callback(func() -> void: _flash(at, 40.0, Color(1, 1, 1), 0.12))
	_ring(at, violet, 76.0)
	_ring(at, Color(white.r, white.g, white.b, 0.90), 44.0)
	_burst(at, violet, ART_SPARK, 28, 230.0, 20.0)


## 须弥·草：藤蔓螺旋生长（分段依次长出）+ 绿色孢子 —— 螺旋曲线、缓慢、向上爬。
func _deploy_sumeru(at: Vector2, color: Color) -> void:
	var green := Color(0.44, 0.86, 0.42)
	var lime := Color(0.72, 1.0, 0.56)
	# 层1：藤蔓 —— 26 个点的螺旋，拆成 8 段依次链式出现（读起来像「长出来」）
	var all: PackedVector2Array = PackedVector2Array()
	for i in range(26):
		var t := float(i) / 25.0
		var a := t * TAU * 2.4
		var r := 8.0 + t * 52.0
		all.append(Vector2(cos(a) * r, sin(a) * r + 26.0 - t * 62.0))
	var chunks := 8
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
		var twv := create_tween()
		twv.tween_interval(0.055 * float(k))
		twv.set_parallel(true)
		twv.tween_property(seg, "scale", Vector2.ONE, 0.10)
		twv.tween_property(seg, "modulate:a", 0.0, 0.34).set_delay(0.30 - 0.03 * float(k))
		twv.chain().tween_callback(seg.queue_free)
	# 层2：叶片 —— 沿螺旋撒一圈扁长的叶形（不是圆点），向外舒展
	for i in range(12):
		var a := float(i) / 12.0 * TAU
		var leaf := _poly(at + Vector2(cos(a), sin(a)) * 20.0, PackedVector2Array([
			Vector2(0, -14), Vector2(7, 0), Vector2(0, 14), Vector2(-7, 0)]),
			Color(lime.r, lime.g, lime.b, 0.95) if i % 2 == 0 else Color(green.r, green.g, green.b, 0.95))
		if leaf.get_parent() == null:
			continue
		leaf.rotation = a + PI * 0.5
		leaf.scale = Vector2(0.3, 0.3)
		var tl := create_tween()
		tl.set_parallel(true)
		tl.tween_property(leaf, "position", at + Vector2(cos(a), sin(a)) * 76.0, 0.46)\
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tl.tween_property(leaf, "scale", Vector2.ONE, 0.18)
		tl.tween_property(leaf, "rotation", a + PI * 0.5 + 0.9, 0.46)
		tl.tween_property(leaf, "modulate:a", 0.0, 0.36).set_delay(0.14)
		tl.chain().tween_callback(leaf.queue_free)
	# 层3：孢子 —— 上升的绿色小圆点 + 草环 + 粒子
	_ring(at, green, 68.0)
	for i in range(10):
		var sp := _disc(at + Vector2(float(i % 5) * 24.0 - 48.0, 20.0), 6.0,
			Color(lime.r, lime.g, lime.b, 0.90))
		if sp.get_parent() == null:
			continue
		var ts := create_tween()
		ts.set_parallel(true)
		ts.tween_property(sp, "position",
			sp.position + Vector2(-16.0 + 32.0 * float(i % 3) * 0.5, -96.0 - float(i % 4) * 14.0), 0.72)\
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		ts.tween_property(sp, "modulate:a", 0.0, 0.60).set_delay(0.10)
		ts.chain().tween_callback(sp.queue_free)
	_burst(at, green, ART_SPARK, 24, 180.0, 18.0)


## 枫丹·水：压扁的椭圆水波纹一层层水平扩散 + 水珠下落 —— 扁圆、水平、清澈。
func _deploy_fontaine(at: Vector2, color: Color) -> void:
	var aqua := Color(0.40, 0.80, 1.0)
	var pale := Color(0.86, 0.97, 1.0)
	# 层1：三层「压扁的椭圆」水波（用 _pill + scale.y 压扁 → 明显不是正圆）
	for i in range(3):
		var ring := _pill(at, 60.0, 60.0, Color(aqua.r, aqua.g, aqua.b, 0.0))
		if ring.get_parent() == null:
			return
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0, 0, 0, 0)
		sb.set_border_width_all(6)
		sb.border_color = Color(aqua.r, aqua.g, aqua.b, 0.92 - 0.16 * float(i))
		sb.set_corner_radius_all(400)
		ring.add_theme_stylebox_override("panel", sb)
		ring.scale = Vector2(0.20, 0.07)
		ring.pivot_offset = Vector2(30, 30)
		var twr := create_tween()
		twr.tween_interval(0.06 * float(i))
		twr.set_parallel(true)
		twr.tween_property(ring, "scale", Vector2(2.5 + 1.3 * float(i), 0.62 + 0.30 * float(i)), 0.52)\
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		twr.tween_property(ring, "modulate:a", 0.0, 0.46).set_delay(0.10)
		twr.chain().tween_callback(ring.queue_free)
	# 层2：水珠下落 —— 从上方滴到落点，落地各溅一小圈扁环
	for i in range(7):
		var dx := float(i % 4) * 32.0 - 48.0
		var drop := _poly(at + Vector2(dx, -170.0), PackedVector2Array([
			Vector2(0, -14), Vector2(6, 0), Vector2(0, 12), Vector2(-6, 0)]),
			Color(pale.r, pale.g, pale.b, 0.95))
		if drop.get_parent() == null:
			continue
		var land := at + Vector2(dx, 0)
		var td := create_tween()
		td.tween_interval(0.03 * float(i))
		td.tween_property(drop, "position", land, 0.26)\
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		td.tween_callback(func() -> void:
			var sp := _disc(land, 7.0, Color(pale.r, pale.g, pale.b, 0.9))
			if sp.get_parent() != null:
				var tsp := create_tween()
				tsp.set_parallel(true)
				tsp.tween_property(sp, "scale", Vector2(2.4, 0.7), 0.20)
				tsp.tween_property(sp, "position:y", sp.position.y - 16.0, 0.20)
				tsp.tween_property(sp, "modulate:a", 0.0, 0.20)
				tsp.chain().tween_callback(sp.queue_free))
		td.tween_property(drop, "modulate:a", 0.0, 0.10)
		td.tween_callback(drop.queue_free)
	# 层3：中心水团 + 水花粒子
	_flash(at, 34.0, pale, 0.16)
	_burst(at, aqua, ART_SPARK, 26, 200.0, 20.0)
	_ring(at, aqua, 78.0)


## 纳塔·火：上升的火舌（舌状三角往上窜）+ 火星迸射 —— 向上、跳跃、橙红。
func _deploy_natlan(at: Vector2, color: Color) -> void:
	var flame := Color(1.0, 0.40, 0.14)
	var ember := Color(1.0, 0.80, 0.28)
	# 层1：地面火环（双层，暖色）
	_ring(at, flame, 76.0)
	_ring(at, Color(ember.r, ember.g, ember.b, 0.90), 50.0)
	# 层2：五条火舌 —— 舌尖朝上的细长三角，各自向上窜并左右摆
	for i in range(5):
		var dx := float(i - 2) * 26.0
		var h := 92.0 - absf(float(i - 2)) * 14.0
		var tongue := _poly(at + Vector2(dx, 12.0), PackedVector2Array([
			Vector2(-15, 8), Vector2(-7, -h * 0.55), Vector2(1, -h),
			Vector2(9, -h * 0.52), Vector2(15, 8)]),
			Color(flame.r, flame.g, flame.b, 0.92) if i % 2 == 0 else Color(ember.r, ember.g, ember.b, 0.92))
		if tongue.get_parent() == null:
			return
		tongue.scale = Vector2(0.35, 0.10)
		var tw := create_tween()
		tw.tween_interval(0.03 * float(i))
		tw.set_parallel(true)
		tw.tween_property(tongue, "scale", Vector2(1.0, 1.0), 0.26)\
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(tongue, "position:y", tongue.position.y - 54.0, 0.52)\
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		tw.tween_property(tongue, "rotation", 0.16 * float(i % 2 * 2 - 1), 0.52)
		tw.tween_property(tongue, "modulate:a", 0.0, 0.30).set_delay(0.26)
		tw.chain().tween_callback(tongue.queue_free)
	# 层3：火星 — 明确「向上」的速度场（重力为负，不往下掉）
	var p := CPUParticles2D.new()
	p.texture = _particle_tex(ART_FIRE)
	p.position = at
	p.amount = 34
	p.lifetime = 0.80
	p.one_shot = true
	p.explosiveness = 0.85
	p.direction = Vector2(0, -1)
	p.spread = 42.0
	p.initial_velocity_min = 130.0
	p.initial_velocity_max = 300.0
	p.gravity = Vector2(0, -90)
	var tex_px: float = 64.0
	if p.texture != null:
		tex_px = float(maxi(1, p.texture.get_width()))
	var fit: float = 30.0 / tex_px
	p.scale_amount_min = fit * 0.7
	p.scale_amount_max = fit * 1.4
	p.color = Color(1.0, 0.72, 0.30, 0.95)
	_host(p)
	p.emitting = true
	_fade_out(p, 0.82, 0.0)
	_burst(at, ember, ART_SPARK, 26, 250.0, 20.0)


## 至冬·冰：六角冰晶凝结（六边形棱框 + 六根放射冰棱）+ 霜环 —— 六边形、放射、冷白。
func _deploy_snezhnaya(at: Vector2, color: Color) -> void:
	var ice := Color(0.66, 0.93, 1.0)
	var white := Color(0.94, 0.99, 1.0)
	# 层1：霜环（外圈大冷环 + 内圈白环）
	_ring(at, ice, 90.0)
	_ring(at, Color(white.r, white.g, white.b, 0.92), 58.0)
	# 层2：六边形冰晶框 —— 六个顶点连线，从 0.3 倍长到 1 倍并旋转 30°
	var hexv: PackedVector2Array = PackedVector2Array()
	var hex_pts: PackedVector2Array = PackedVector2Array()
	for i in range(7):
		var a := float(i) / 6.0 * TAU - PI * 0.5
		hex_pts.append(Vector2(cos(a), sin(a)) * 62.0)
	hexv = hex_pts
	var hex := _stroke(hexv, Color(ice.r, ice.g, ice.b, 0.95), 10.0)
	hex.position = at
	hex.scale = Vector2(0.30, 0.30)
	var twh := create_tween()
	twh.set_parallel(true)
	twh.tween_property(hex, "scale", Vector2.ONE, 0.28)\
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	twh.tween_property(hex, "rotation", PI / 6.0, 0.52)
	twh.tween_property(hex, "modulate:a", 0.0, 0.26).set_delay(0.26)
	twh.chain().tween_callback(hex.queue_free)
	# 六根冰棱（放射直线 + 尖端亮点）：明确「晶体长出来」
	for i in range(6):
		var a := float(i) / 6.0 * TAU - PI * 0.5
		var dirv := Vector2(cos(a), sin(a))
		var p0: Vector2 = at + dirv * 14.0
		var p1: Vector2 = at + dirv * 96.0
		# 直接以「相对 at 的坐标」建线、节点摆在 at：核心和它的发光子节点天然一致，
		# 且 scale 是从 at 往外长（不是绕 (0,0) 缩放飞出屏幕）。
		var shard := _stroke(PackedVector2Array([p0 - at, p1 - at]),
			Color(white.r, white.g, white.b, 0.95) if i % 2 == 0 else Color(ice.r, ice.g, ice.b, 0.95), 8.0)
		if i % 2 == 0:
			shard.scale = Vector2(0.25, 0.25)
			shard.position = at
			var tws := create_tween()
			tws.tween_interval(0.04 * float(i))
			tws.set_parallel(true)
			tws.tween_property(shard, "scale", Vector2.ONE, 0.24)\
				.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			tws.tween_property(shard, "modulate:a", 0.0, 0.26).set_delay(0.20)
			tws.chain().tween_callback(shard.queue_free)
		else:
			_fade_out(shard, 0.30, 0.10)
		var glint := _bar(Color(1, 1, 1, 0.98), 12, 12)
		glint.position = p1 - Vector2(6, 6)
		glint.rotation = a
		_fade_out(glint, 0.34, 0.06 + 0.03 * float(i))
	# 层3：冰屑粒子（冷白大颗粒）
	_burst(at, white, ART_SPARK, 30, 220.0, 20.0)
	_burst(at, ice, ART_SMOKE, 10, 100.0, 30.0)


