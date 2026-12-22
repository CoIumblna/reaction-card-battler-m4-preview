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
## 【2026-12 演出强度提升】
## 之前每个特效只有「一条线 / 一个点」，在 1280×800 上只有几个像素，玩家看不见。
## 现在统一约定：
##   · 每个对外函数 = 至少三层（起手闪光 → 主体形状 → 命中爆散 + 冲击环 + 飘字）；
##   · 主体描边 12~26px、冲击环半径 60~90px、粒子 16~26px、飘字 28~34 号 + 8px 描边；
##   · 主色 alpha 一律 ≥ 0.75（旧版 0.45~0.55 的线在卡图上几乎透明）；
##   · 七国部署各有独立的「形状语言」（弧 / 方棱 / 折线 / 藤蔓 / 波纹 / 火舌 / 六角冰晶），
##     不是同一条线换颜色。
##
## 【素材】
## assets/fx/ 下的三张粒子贴图取自 Godot 官方 demo 仓库
## （godotengine/godot-demo-projects，2d/particles，MIT 许可）。
## 其余光效（冲击环、斩击线、飘字、横幅、国家部署特效）都是程序化画的，不依赖任何外部图。

const NUM_LIFE := 0.98          # 飘字存活秒数
const NUM_RISE := 64.0          # 飘字上浮像素
const RING_LIFE := 0.60         # 冲击环扩散秒数
const SLASH_LIFE := 0.34        # 斩击线存活秒数
const BANNER_LIFE := 1.15       # 回合横幅停留秒数
const PARTICLE_LIFE := 0.62     # 粒子存活秒数

## 主体尺寸：1280×800 上一眼可见的基准值
##
## 【2026-12-10 视觉强度提升（第十八轮）】
## 用户口径「特效整体偏小偏淡」。原来的值是在 1280×800 上「看得见但缩在一角」的量级：
## 斩击主体 12px、粒子 18px、冲击环半径 74px、飘字 28px。
## 卡牌本身是 112×152，命中环 74 只比卡宽略大，视觉上撑不住一次攻击的分量。
## 统一放大到「卡面尺寸的 1.2~1.5 倍」：斩击 16px / 粒子 24px / 环 92px / 飘字 32px。
## 只调这一组常量，不动任何形状函数 —— 形状是被 vision 逐一核过的，改常量不会破坏差异。
const SHAFT_W := 16.0           # 斩击主体宽
const SHAFT_GLOW_W := 34.0      # 斩击外发光宽
const PARTICLE_PX := 24.0       # 粒子在屏幕上的目标直径
const HIT_RING_R := 92.0        # 命中主冲击环半径
const NUM_FONT := 32            # 飘字字号
const NUM_FONT_BIG := 40        # 大伤害飘字字号

# 【r20 换贴图】原来用 Godot demo 的 spark_particle2.png —— 它是 16x16 的**十字形**，
# 放大到屏幕上就是一个白方块。vision 复核原话：「更像是一个方形的白块，而不是圆形的光点」。
# 现在用自己生成的 64x64 径向柔光（白色，靠 _burst 的 color 染色）。
## 预热粒子的标记（warm_up 造的那三颗）。
const WARM_META := "fx_warm"
const ART_SPARK := "res://assets/fx/spark_soft.png"
const ART_FIRE := "res://assets/fx/fire_particle.png"
const ART_SMOKE := "res://assets/fx/smoke_particle.png"
# 伤害预览徽标的 meta 标记（_host 的发射计数要排除预览；实现见 fx_effects.gd）。
const PREVIEW_META := "fxdmg_preview"


var _enabled: bool = true


func _ready() -> void:
	# 整层不吃鼠标：它盖在棋盘上，绝不能挡住点击
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 65
	# 【锚点故意四边全 0（相等），尺寸由 _fit_size() 显式给】
	# 曾经用 set_anchors_preset(PRESET_FULL_RECT) 让引擎自己铺满，但 _ready 时父节点还没定尺寸，
	# size 停在 (0,0) 之后不会自己回来 —— 后果是所有演出照常 add_child、Tween 也照跑，
	# 但整层画布 0×0，屏幕上几乎什么都看不见。
	# （2026-12 实测：fx.size=(0,0)，frame3 明明有 23 个子节点，玩家端只能看到 1% 的小光点。）
	# 也不能四边不等再写 size：那样每帧都会刷引擎警告
	# 「Nodes with non-equal opposite anchors will have their size overridden after _ready()」。
	# 所以这里锚点全 0、尺寸显式给，靠 viewport.size_changed 跟随改分辨率。
	anchor_left = 0.0
	anchor_top = 0.0
	anchor_right = 0.0
	anchor_bottom = 0.0
	offset_left = 0.0
	offset_top = 0.0
	offset_right = 0.0
	offset_bottom = 0.0
	# 推迟到 idle：_ready 里父节点可能还没布局完，get_parent_area_size() 会拿到 0。
	set_deferred("size", _target_size())
	if not get_viewport().size_changed.is_connected(_fit_size):
		get_viewport().size_changed.connect(_fit_size)


## 演出层该多大：优先父区域，拿不到（父节点还没布局 / 本身 0×0）再退回视口矩形。
func _target_size() -> Vector2:
	var want := get_parent_area_size()
	if want.x <= 1.0 or want.y <= 1.0:
		want = get_viewport_rect().size
	return want


## 铺满父区域。锚点全 0，所以这里直接给 offset 就等于给尺寸；
## 同时写一版 size，保证 headless/无父布局时调用完立刻就是目标尺寸（测试会读 size）。
func _fit_size() -> void:
	var want := _target_size()
	offset_left = 0.0
	offset_top = 0.0
	offset_right = want.x
	offset_bottom = want.y
	size = want


## 粒子贴图缓存：路径 → Texture2D。**只有 3 张图，全局只该 load 一次**。
##
## 【为什么必须缓存】第一次播攻击特效时 `load(ART_FIRE)` 会真读盘 + 导入，
## 实测冷启动那一下 `attack_style` 要 31~35ms（用户体感就是「开打瞬间卡一下」），
## 而热态中位数只有 2.1ms。三张图都是常量路径、永不改变，缓存后冷启动成本一次性摊掉。
static var _particle_tex_cache: Dictionary = {}


## 取粒子贴图（带缓存）。路径不存在 / 类型不对 → 返回 null，调用方自己退回纯色方块。
func _particle_tex(path: String) -> Texture2D:
	if _particle_tex_cache.has(path):
		var hit = _particle_tex_cache[path]
		return hit if hit is Texture2D else null
	if not ResourceLoader.exists(path):
		_particle_tex_cache[path] = null
		return null
	var res := load(path)
	if res is Texture2D:
		_particle_tex_cache[path] = res
		return res
	_particle_tex_cache[path] = null
	return null


func set_enabled(on: bool) -> void:
	_enabled = on
	if not on:
		# 立刻移除而不是 queue_free：关掉开关的当帧就该干净，
		# 否则「关动画」这个动作本身还会在屏幕上闪一帧残留（测试也会数到）。
		clear_all_fx()


## 强制清场：把这层里所有演出节点立刻摘掉并释放，同时作废临时舞台引用。
##
## 【为什么需要它】演出节点平时靠各自的 Tween 收尾 queue_free，正常路径是干净的；
## 但下面这些时机没有任何 Tween 还会来收尾：
##   · 切场景 / 重开对局：层被 remove 之前还在飞的节点要立刻走；
##   · 演出被外部打断（例如取消拖拽、暂停、结算面板弹出）；
##   · 测试与截图工具需要在同一帧回到「干净基线」。
## 这是**兜底**，不是替代品 —— 每个节点仍然必须有自己的释放路径（见各函数注释）。
func clear_all_fx() -> void:
	# 先作废舞台指针：否则下一帧 _host() 会把新节点挂到一个刚被 free 的 Node2D 上，
	# 引擎直接报 "previously freed instance"（而演出层是每场战斗都 new 一次的对象，
	# 这种悬挂引用比漏一个节点更难查）。
	_stage = null
	for c in get_children():
		if is_instance_valid(c):
			remove_child(c)
			c.queue_free()


func is_enabled() -> bool:
	return _enabled


# ================================================================ 通用小工具

## 演出节点该挂到哪：平时挂在本层；画「国家底形」时临时挂进一个舞台节点，
## 这样整块底形能被统一缩放+压暗，而不用给七国形状函数挨个加缩放/透明度参数
## （order_fx / _order_nation_* 的签名一个都不能动）。
var _stage: Node2D = null

## 累计发射过的演出节点数（只增不减）。给测试/取证用：
## 「这个动作到底播了演出没有」唯一可靠的判据，见 _host() 的说明。
var emit_count: int = 0

## 【第二十七轮性能：每帧共享的并行时间线】
## 原来每个节点 / 每条线条 / 每个飘字都各自 create_tween()：一次流星叠加特效能同时挂 100+ 个
## Tween 对象，SceneTree 每帧要逐个推进它们；但同一帧发起的演出，起点时间其实完全一样。
## 这里把「同一帧内、起点为 0、纯并行」的补间挂到同一条 Tween 上（每个补间仍保留自己的
## duration / delay / trans / ease，时间线与原来逐项一致），只是不再为它们各建一个 Tween 对象。
## 注意：只有「本帧创建且尚未被推进过（elapsed == 0）」的共享 Tween 才可复用；
## 若是在 Tween 回调里才发起的下一拍，会拿到一条全新的 Tween —— 起始帧与旧实现完全一样。
var _batch_tw: Tween = null
var _batch_frame: int = -1


func _batch() -> Tween:
	var fr := Engine.get_process_frames()
	if _batch_tw == null or _batch_frame != fr or not _batch_tw.is_valid() \
			or _batch_tw.get_total_elapsed_time() > 0.0:
		_batch_tw = create_tween()
		_batch_tw.set_parallel(true)
		_batch_frame = fr
	return _batch_tw


## 把演出节点挂到「当前舞台」。所有造节点的工具函数都走这里，
## 于是 _stage 一设，整组形状就整体缩放、整体压暗（靠舞台的 scale/modulate 继承，
## 子节点自己的 alpha 不用动，也就不会和各家形状里已有的透明度打架）。
func _host(node: Node) -> void:
	# 【唯一的发射计数点】演出测试不能靠 get_child_count() 判断「有没有播动画」：
	# 这一层常驻着伤害预览池（4 色块 + 数字 + 4 多边形 + 粒子 ≈ 10 个节点），
	# 基线恒 >0，而短特效（<0.2s）可能在两次采样之间就收完了 → 一律漏判。
	# 数「真正挂上去的演出节点」才是可靠口径；预览徽标不算演出，排除掉。
	if not node.has_meta(PREVIEW_META) and not node.has_meta(WARM_META):
		emit_count += 1
	# 舞台有可能已经先被释放（clear_all_fx / 场景切换），而 _stage 还留着旧指针。
	# 往已释放的节点上 add_child 会抛 "previously freed instance"，
	# 所以挂之前先验一次；失效就退回本层，宁可少一层缩放也不能整条演出炸掉。
	if _stage != null and is_instance_valid(_stage):
		_stage.add_child(node)
	else:
		_stage = null
		add_child(node)


## 开一个临时舞台：整组形状缩到 k 倍、平均不透明度乘到 a，且**绕 center 缩放**
## （舞台位置按 center*(1-k) 偏移；不偏移的话会绕屏幕左上角 (0,0) 缩到角落去）。
func _with_stage(center: Vector2, k: float, a: float) -> void:
	# 【泄漏修复】旧版直接 `_stage = Node2D.new()`：如果这时候 _stage 还非空
	# （例如某个形状函数在 Tween 回调里又触发了一次带国家的 order_fx），
	# 旧舞台的指针就被覆盖掉 —— 它挂在本层、再没人能 free，永久占着。
	# 这里先把旧舞台按同样的延时策略收掉，保证「指针被覆盖」不再等于「节点被漏掉」。
	if _stage != null:
		_end_stage()
	_stage = Node2D.new()
	_stage.scale = Vector2(k, k)
	_stage.position = center * (1.0 - k)
	_stage.modulate = Color(1.0, 1.0, 1.0, a)
	add_child(_stage)


## 延迟释放一个节点（用 Tween 当计时器，不用 await —— 见文件头的铁律）。
##
## 【为什么要包一层】延迟释放的节点有可能在计时器到期前就被别的路径先释放掉
## （最典型的是 clear_all_fx()：它会把层里所有节点立刻摘掉）。
## 那时候裸写 `tw.tween_callback(node.queue_free)` 打到的是已释放对象，
## 引擎会报 "previously freed instance"。
##
## 【为什么存 instance_id 而不是存节点本身】Godot 的 Lambda 按对象捕获时，
## 被捕获的 Node 一旦先被释放，回调触发时会直接刷
## `Lambda capture at index 0 was freed. Passed "null" instead.`
## —— 这本身就是一条引擎错误日志。改成捕获 int 再查活，回调全程不碰对象引用。
func _free_after(node: Node, delay: float) -> void:
	if node == null:
		return
	var oid := node.get_instance_id()
	_batch().tween_callback(func() -> void:
		if not is_instance_id_valid(oid):
			return
		var n := instance_from_id(oid) as Node
		if n != null:
			n.queue_free()).set_delay(delay)


## 收掉临时舞台。**不能立刻 free**：舞台里的子节点还在跑 Tween，立刻 free 会把动画一起砍掉。
## 所以只是把「当前舞台」的指针清空（后续新节点回到本层），
## 再挂一个 2.2s 后的延时 free —— 那时最长的动画（1.15s 横幅级）也早结束了，
## 既不打断演出，也不会让舞台节点永久堆在本层里（fx_smoke 会数节点泄漏）。
func _end_stage() -> void:
	var old := _stage
	_stage = null
	if old == null:
		return
	_free_after(old, 2.2)


## 一个纯色小方块（用来拼斩击线、冲击环、血条动画等）。
func _bar(color: Color, w: float, h: float) -> ColorRect:
	var r := ColorRect.new()
	if not _enabled:
		# 关掉动画时给个游离节点：调用方照样能安全地设置属性，但它不在树上、也永远看不到
		return r
	r.color = color
	r.size = Vector2(w, h)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_host(r)
	return r


## 折线，但显式挂到指定父节点下（理由同 _bar_in）。
func _line_in(parent: Node, points: PackedVector2Array, color: Color,
		width: float) -> Line2D:
	var line := Line2D.new()
	line.width = width
	line.default_color = color
	line.antialiased = true
	line.points = points
	if parent == null:
		_host(line)
	else:
		parent.add_child(line)
	return line


## 和 _bar 一样，但显式挂到指定父节点下（拼「整组一起动」的形状时用）。
## 用 _bar() 是不行的：它一律挂到 _host()，脱离了父组的坐标系，
## 于是「整面水墙往前推」会变成「一堆小方块全堆在屏幕左上角」。
func _bar_in(parent: Node, color: Color, w: float, h: float) -> ColorRect:
	var r := ColorRect.new()
	if not _enabled:
		return r
	r.color = color
	r.size = Vector2(w, h)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if parent == null:
		_host(r)
	else:
		parent.add_child(r)
	return r


## 把一条要淡出的节点挂到 Tween 上，播完自己删掉。
func _fade_out(node: CanvasItem, life: float, delay: float = 0.0) -> void:
	if not is_instance_valid(node):
		return
	if node.get_parent() == null:
		return   # 已经不在树上了（关动画时被摘掉），不用再挂 Tween
	var tw := _batch()
	tw.tween_property(node, "modulate:a", 0.0, life).set_delay(delay)
	tw.tween_callback(node.queue_free).set_delay(delay + life)


## 带描边的大号飘字（伤害红 / 治疗绿 / 护盾蓝 / 反应金）。
func _float_text(pos: Vector2, text: String, color: Color, big: bool = false) -> void:
	if not _enabled:
		return
	var size_px: int = NUM_FONT_BIG if big else NUM_FONT
	var l := UiTheme.label(text, size_px, color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.size = Vector2(240, 52)
	l.pivot_offset = Vector2(120, 26)
	l.position = pos - Vector2(120, 30)
	# 8px 黑描边：卡面图案再花，数字也读得清
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.96))
	l.add_theme_constant_override("outline_size", 8)
	_host(l)

	var tw := _batch()
	# 弹一下出场（比旧版直接淡入更像「打出来的数字」）
	l.scale = Vector2(0.55, 0.55)
	tw.tween_property(l, "scale", Vector2.ONE, 0.16)\
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "position:y", l.position.y - NUM_RISE, NUM_LIFE)\
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "modulate:a", 0.0, NUM_LIFE * 0.5).set_delay(NUM_LIFE * 0.5)
	tw.tween_callback(l.queue_free).set_delay(NUM_LIFE)


## 冲击环：从一个小圆快速放大并淡出（命中/部署通用）。默认半径即「最终半径」。
func _ring(pos: Vector2, color: Color, radius: float = HIT_RING_R) -> void:
	if not _enabled:
		return
	var p := Panel.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size = Vector2(10, 10)
	p.pivot_offset = Vector2(5, 5)
	p.position = pos - Vector2(5, 5)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(color.r, color.g, color.b, 0.0)
	# 描边加粗到 9px、alpha 抬到 ≥0.95：细环在木纹深底上只剩一圈「雾」，
	# 加粗的实边才是「一眼看见挨了一下」的那一笔。
	sb.set_border_width_all(9)
	# 环色向白靠 32%：纯色环在深底上只是「有色雾」，掺白之后才发亮。
	var rc := color.lerp(Color(1, 1, 1), 0.32)
	sb.border_color = Color(rc.r, rc.g, rc.b, maxf(color.a, 0.95))
	# 圆角给一个远大于尺寸的值 → 被钳成半宽/半高 → 正圆（冲击环要是圆的，方框像 UI 框）
	sb.set_corner_radius_all(360)
	p.add_theme_stylebox_override("panel", sb)
	_host(p)

	var grown := Vector2(radius, radius) * 2.0
	var tw := _batch()
	tw.tween_property(p, "size", grown, RING_LIFE).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(p, "position", pos - grown * 0.5, RING_LIFE)\
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(p, "modulate:a", 0.0, RING_LIFE * 0.9).set_delay(RING_LIFE * 0.1)
	tw.tween_callback(p.queue_free).set_delay(RING_LIFE)


## 冲击环（可控时长版）：_ring_panel 的形态，但由调用方决定淡出与时长。
func _ring_slow(pos: Vector2, color: Color, radius: float, life: float, delay: float = 0.0,
		width: int = 5) -> Panel:
	if not _enabled:
		var dummy := Panel.new()
		return dummy
	var p := Panel.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size = Vector2(10, 10)
	p.pivot_offset = Vector2(5, 5)
	p.position = pos - Vector2(5, 5)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(color.r, color.g, color.b, 0.0)
	sb.set_border_width_all(maxi(width, 6))
	# 与 _ring 同一口径：掺白 32% 才够亮（深色底上纯色描边只是「有色雾」）
	var rc := color.lerp(Color(1, 1, 1), 0.32)
	sb.border_color = Color(rc.r, rc.g, rc.b, maxf(color.a, 0.92))
	sb.set_corner_radius_all(360)
	p.add_theme_stylebox_override("panel", sb)
	_host(p)
	var grown := Vector2(radius, radius) * 2.0
	var tw := _batch()
	# 【保持旧时间线】旧实现是 `tween_interval(delay)` 之后才 `set_parallel(true)`：
	# Godot 会把随后追加的补间并入上一步的并行组，于是 delay 与属性补间重叠、不推迟起播
	# （全库调用点 life 都大于 delay）。这里原样保留这个既有行为，不给环额外加延迟。
	tw.tween_property(p, "size", grown, life).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(p, "position", pos - grown * 0.5, life)\
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(p, "modulate:a", 0.0, life * 0.85).set_delay(life * 0.15)
	tw.tween_callback(p.queue_free).set_delay(maxf(life, delay))
	return p


## 粒子爆开（元素反应 / 阵亡 / 命中）。用 CPUParticles2D，兼容 gl_compatibility。
## size_px 是「粒子在屏幕上的目标直径」，内部按贴图宽度折算，贴图大小不影响观感。
## dir / spread 控制飞散方向（默认 (0,-1) / 180° = 全向，与旧版完全一致），
## life 是本次粒子存活秒数（默认 PARTICLE_LIFE）—— 攻击要给「定向锥 + 短寿命」就得能传。
func _burst(pos: Vector2, color: Color, tex_path: String, count: int = 28,
		speed: float = 210.0, size_px: float = PARTICLE_PX,
		dir: Vector2 = Vector2(0, -1), spread: float = 180.0,
		life: float = PARTICLE_LIFE) -> void:
	if not _enabled:
		return
	var p := CPUParticles2D.new()
	p.texture = _particle_tex(tex_path)
	if p.texture == null:
		# 没素材时退回一个纯色小方块，效果差一点但不会崩
		var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
		img.fill(color)
		p.texture = ImageTexture.create_from_image(img)
	p.position = pos
	# 【r19 提亮】粒子数 ×1.6、目标直径 ×1.15：上一轮只放大了常量，
	# 实测亮像素占比几乎不动 —— 因为「面积小」不是靠几颗大粒子补的，
	# 而是靠「同面积的粒子更密、更不透明」。这里同时加密 + 抬 alpha。
	p.amount = clampi(int(float(count) * 1.6), 1, 96)
	p.lifetime = life
	p.one_shot = true
	p.explosiveness = 0.92
	# 【r21 定向】dir/spread 默认值就等于旧行为（向上 180°），只有新调用会传窄锥，
	# 所以全库 50 多处老调用一个字都不用改。
	p.direction = dir
	p.spread = spread
	p.initial_velocity_min = speed * 0.40
	p.initial_velocity_max = speed
	p.gravity = Vector2(0, 210)
	p.damping_min = 20.0
	p.damping_max = 60.0
	var tex_px: float = 16.0
	if p.texture != null:
		tex_px = float(maxi(1, p.texture.get_width()))
	var fit: float = size_px * 1.15 / tex_px
	p.scale_amount_min = fit * 0.70
	p.scale_amount_max = fit * 1.30
	# 颜色只掺 18% 白、alpha 抬到 ≥0.95：既保住「哪个元素」的色相，又不再被木纹吃掉
	var pc := color.lerp(Color(1, 1, 1), 0.18)
	p.color = Color(pc.r, pc.g, pc.b, maxf(color.a, 0.95))
	p.modulate = Color(1, 1, 1, 1)
	_host(p)
	p.emitting = true
	_fade_out(p, life, 0.0)


## 程序化绘制的一条折线（雷光 / 冰棱 / 风刃都用它拼）。
## 返回 Line2D，调用方可再决定怎么动画；不依赖任何外部素材。
func _poly_line(points: PackedVector2Array, color: Color, width: float = 3.0) -> Line2D:
	var line := Line2D.new()
	line.width = width
	line.default_color = color
	line.antialiased = true
	line.points = points
	# Line2D 继承 Node2D，没有 mouse_filter 属性；Node2D 本身也不会吃鼠标事件。
	_host(line)
	return line


## 「发光描边 + 亮芯」双层折线：先加一层更宽的半透明同色描边，再叠主体。
## 返回亮芯那条，调用方只对亮芯做位移 / 缩放 / 淡出。
##
## 【发光层为什么挂成亮芯的子节点】
## 之前 glow 是独立兄弟节点：调用方一旦给亮芯设 position/scale（大多数形状都设），
## 亮芯跟着动、glow 留在 (0,0)，屏幕上就会多出一条挂在左上角的乱线。
## 挂成子节点后：亮芯一动 glow 一起动；亮芯 modulate.a 淡出时 glow 作为子节点跟着一起淡，
## 所以这里**不能**给 glow 单独挂 Tween（亮芯被 queue_free 时子节点一起销毁）。
func _stroke(points: PackedVector2Array, color: Color, width: float = SHAFT_W) -> Line2D:
	if not _enabled:
		return Line2D.new()
	# 亮芯：alpha 强制 ≥0.98（旧版 max(color.a, 0.95) 遇到半透明主色仍然是半透明）
	var core := _poly_line(points, Color(color.r, color.g, color.b, maxf(color.a, 0.98)), width)
	if core.get_parent() == null:
		return core
	# 外发光：加宽到 3.1 倍、提亮到 0.62（旧版 2.2 倍 / 0.75 在木纹深底上几乎融进背景）
	var glow := Line2D.new()
	glow.width = width * 3.1
	glow.default_color = Color(color.r, color.g, color.b, 0.62)
	glow.antialiased = true
	glow.points = points
	glow.position = Vector2.ZERO
	# add_child 到 core 之前 core 已在树上；Line2D 是 Node2D，不会吃鼠标事件
	core.add_child(glow)
	# 白色高光核心（本轮提亮的主力）：沿亮芯再叠一条 0.36 倍宽的白线。
	# 细线面积小，但它是整条刀光里唯一接近纯白的像素 —— vision 判「够不够亮」主要看这一层。
	var hot := Line2D.new()
	hot.width = maxf(width * 0.36, 2.0)
	hot.default_color = Color(
		minf(color.r * 0.32 + 0.68, 1.0),
		minf(color.g * 0.32 + 0.68, 1.0),
		minf(color.b * 0.32 + 0.68, 1.0), 0.98)
	hot.antialiased = true
	hot.points = points
	hot.position = Vector2.ZERO
	core.add_child(hot)
	return core


## 在一条折线上撒几个小亮点（雷闪的碎光、冰晶的寒星）。尺寸放大到 7px。
## origin 非零时，points 被当作相对 origin 的局部坐标（闪电链是相对落点算的）。
func _sparkle(points: PackedVector2Array, color: Color, radius: float = 7.0,
		delay: float = 0.0, origin: Vector2 = Vector2.ZERO) -> void:
	# 【r19】亮点太小就只是「一粒灰」：半径放大 15%，并强制不透明。
	for i in range(points.size()):
		var rr: float = radius * 1.15
		var d := _bar(Color(color.r, color.g, color.b, maxf(color.a, 0.96)), rr * 2.0, rr * 2.0)
		d.position = origin + points[i] - Vector2(rr, rr)
		_fade_out(d, 0.30, delay + 0.03 * float(i))


## 放射状短线（命中「炸开」的骨感）：从 at 向外 n 根短粗线，快速撑开再淡出。
func _rays(at: Vector2, color: Color, n: int = 8, inner: float = 12.0,
		outer: float = 74.0, width: float = 7.0) -> void:
	if not _enabled:
		return
	for i in range(n):
		var a := float(i) / float(maxi(1, n)) * TAU + 0.18
		var d := Vector2(cos(a), sin(a))
		# 【r19】放射线掺白 28% + 加宽 35%，并在里面再叠一根白芯 —— 只有「全是彩色」的
		# 射线在深底上亮度很低；白芯是让它进入 >170 亮像素档的关键。
		var rc := color.lerp(Color(1, 1, 1), 0.28)
		var line := _poly_line(PackedVector2Array([d * inner, d * outer]),
			Color(rc.r, rc.g, rc.b, maxf(color.a, 0.95)), width * 1.35)
		var hot := Line2D.new()
		hot.width = maxf(width * 0.45, 2.0)
		hot.default_color = Color(1, 1, 1, 0.92)
		hot.antialiased = true
		hot.points = PackedVector2Array([d * inner, d * outer])
		line.add_child(hot)
		line.position = at
		line.scale = Vector2(0.35, 0.35)
		var tw := _batch()
		tw.tween_property(line, "scale", Vector2(1.15, 1.15), 0.26)\
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(line, "modulate:a", 0.0, 0.24).set_delay(0.04)
		tw.tween_callback(line.queue_free).set_delay(0.28)


## 内部：返回一个「正在扩大的圆」节点（_ring 的形态），让调用方能自定义淡出时长。
func _ring_panel(pos: Vector2, color: Color, radius: float) -> Panel:
	var p := Panel.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size = Vector2(10, 10)
	p.pivot_offset = Vector2(5, 5)
	p.position = pos - Vector2(5, 5)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(color.r, color.g, color.b, 0.0)
	sb.set_border_width_all(4)
	sb.border_color = Color(color.r, color.g, color.b, maxf(color.a, 0.85))
	sb.set_corner_radius_all(360)
	p.add_theme_stylebox_override("panel", sb)
	_host(p)
	var grown := Vector2(radius, radius) * 2.0
	var tw := _batch()
	tw.tween_property(p, "size", grown, 0.60).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(p, "position", pos - grown * 0.5, 0.60).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	# 【泄漏修复】旧版到这里就 return 了：它既没有淡出也没有 queue_free，
	# 节点一挂上就永久留在本层（和 _ring / _ring_slow 的收尾完全不一致）。
	# 目前没有调用方，属于「随时会踩到的地雷」—— 补上和 _ring 相同的淡出 + 释放。
	tw.tween_property(p, "modulate:a", 0.0, 0.60 * 0.85).set_delay(0.60 * 0.15)
	tw.tween_callback(p.queue_free).set_delay(0.60)
	return p
# ---------------------------------------------------------------- 新形状小工具

## 正圆。parent 为 null 时挂到演出层（坐标就是层内全局坐标）；
## 给了 parent 就挂进那个容器，此时 pos 是相对容器的坐标（轰炸机影子要用）。
func _disc(pos: Vector2, radius: float, color: Color, parent: Node = null) -> Panel:
	var p := Panel.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not _enabled:
		return p
	p.size = Vector2(radius, radius) * 2.0
	p.pivot_offset = Vector2(radius, radius)
	p.position = pos - Vector2(radius, radius)
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	# 圆角给一个 ≥ 半宽的值 → 被钳成半宽 → 正圆
	sb.set_corner_radius_all(int(maxf(radius, 1.0)) + 3)
	p.add_theme_stylebox_override("panel", sb)
	if parent == null:
		_host(p)
	else:
		parent.add_child(p)
	return p


## 胶囊 / 椭圆（轰炸机机身、水波条、陨石拖尾都是它）。
func _pill(pos: Vector2, w: float, h: float, color: Color, parent: Node = null) -> Panel:
	var p := Panel.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not _enabled:
		return p
	p.size = Vector2(w, h)
	p.pivot_offset = Vector2(w, h) * 0.5
	p.position = pos - Vector2(w, h) * 0.5
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(int(maxf(minf(w, h) * 0.5, 1.0)))
	p.add_theme_stylebox_override("panel", sb)
	if parent == null:
		_host(p)
	else:
		parent.add_child(p)
	return p


## 任意多边形（地刺、翼面、碎块、火苗）。pts 以 pos 为原点，方便整体缩放/旋转。
func _poly(pos: Vector2, pts: PackedVector2Array, color: Color, parent: Node = null) -> Polygon2D:
	var poly := Polygon2D.new()
	if not _enabled:
		# 关动画时给个游离节点（和 _bar 同一个约定）：调用方能用，但永远看不到
		return poly
	poly.polygon = pts
	poly.color = color
	poly.position = pos
	if parent == null:
		_host(poly)
	else:
		parent.add_child(poly)
	return poly


## 相对坐标的折线：节点整体可以平移/旋转，元素迸发的小闪电用它撒十几条也不打架。
func _line_rel(origin: Vector2, pts: PackedVector2Array, color: Color, width: float = 5.0) -> Line2D:
	var line := Line2D.new()
	if not _enabled:
		return line
	line.width = width
	line.default_color = color
	line.antialiased = true
	line.points = pts
	line.position = origin
	_host(line)
	return line


## 有宽度的直线段（Control 版）：左端为旋转支点，可以直接拉 scale.x 演「猛刺出去」。
func _seg(a: Vector2, b: Vector2, color: Color, thickness: float) -> ColorRect:
	var d := b - a
	var r := _bar(color, maxf(d.length(), 1.0), thickness)
	if r.get_parent() == null:
		return r
	r.pivot_offset = Vector2(0, thickness * 0.5)
	r.position = a - Vector2(0, thickness * 0.5)
	r.rotation = d.angle()
	return r


## 白闪：中心一个「啪」一下放大又消失的亮圆（外圈再垫一层同色光晕）。
## 【r19 提亮】三处改动，都是「同样的像素更亮」而不是「更大的面积」：
##   1) 光晕半径 1.7→2.0、alpha 0.55→0.62；
##   2) 实心亮圆半径 ×1.25、alpha 锁 1.0；
##   3) 再叠一颗半径 55% 的纯白圆芯（深底上真正进 >170 亮像素档的就是这一层）。
func _flash(pos: Vector2, radius: float, color: Color, life: float = 0.20) -> void:
	var r_in: float = radius * 1.25
	var tw: Tween = null
	var halo := _disc(pos, r_in * 2.0, Color(color.r, color.g, color.b, 0.62))
	if halo.get_parent() != null:
		halo.scale = Vector2(0.5, 0.5)
		tw = _batch()
		tw.tween_property(halo, "scale", Vector2(1.5, 1.5), life)
		tw.tween_property(halo, "modulate:a", 0.0, life)
		tw.tween_callback(halo.queue_free).set_delay(life)
	var f := _disc(pos, r_in, Color(color.r, color.g, color.b, 1.0))
	if f.get_parent() == null:
		return
	f.scale = Vector2(0.4, 0.4)
	if tw == null:
		tw = _batch()
	tw.tween_property(f, "scale", Vector2(1.5, 1.5), life)\
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(f, "modulate:a", 0.0, life)
	tw.tween_callback(f.queue_free).set_delay(life)
	# 纯白芯：不打 Tween 的 delay，和实心圆同一拍放大，但先灭半拍 —— 读起来是「闪一下」
	var hot := _disc(pos, r_in * 0.55, Color(1, 1, 1, 1.0))
	if hot.get_parent() == null:
		return
	hot.scale = Vector2(0.4, 0.4)
	tw.tween_property(hot, "scale", Vector2(1.35, 1.35), life * 0.85)\
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(hot, "modulate:a", 0.0, life * 0.75)
	tw.tween_callback(hot.queue_free).set_delay(life * 0.85)
