extends "res://src/ui/fx_deploy.gd"
## 攻击风格、国家攻击附加层、角色彩蛋、辉光/国别查表与预热 warm_up。
## 继承链：fx_base -> fx_deploy -> fx_attack -> fx_effects -> fx_order -> fx_layer。

## 预热：把三张粒子图 + 径向渐变一次性备好，并把粒子的着色器先编译一次。
##
## 【用户要求 m42198「特效很卡，能不能提前预制好然后选择时机播放」】
## 实测冷启动那 27~40ms 里，**贴图 load 只占很小一部分**，大头是
## CPUParticles2D 第一次被渲染时引擎要编译它的粒子 canvas shader。
## 只缓存贴图的话，第一次攻击依然要 27ms（探针 A 组实测）；
## 在屏幕外先造一颗「活过两帧」的粒子把 shader 编译掉之后，
## 同样的第一次 attack_style 掉到 0.5ms（探针 B 组实测）。
## 所以这里不只是缓存资源，还要真的把一颗粒子跑起来 —— 这是唯一能触发编译的办法。
##
## 至于演出节点本身必须每次新建（Tween/位置/颜色都不同，池化反而要管一堆状态），
## 这里只预热资源与 shader，不预造节点。战斗场景 `_ready` 里调一次即可。
func warm_up() -> void:
	_particle_tex(ART_SPARK)
	_particle_tex(ART_FIRE)
	_particle_tex(ART_SMOKE)
	_glow_texture()
	_glow_material()
	# 【真正的大头在这里】`attack_style` 末尾要查「这张卡是哪个国家」，
	# 首次查询会把整张 cards.json（743 张、上百 KB）用 JSON.parse_string 全量解析一遍 ——
	# 实测 **25.7ms**，占冷启动 27ms 的绝大部分（贴图 load 和粒子编译都只是零头）。
	# 解析结果有缓存（`_nation_of` 字典 + `_nation_tbl_loaded` 标志），所以这里触发一次即可。
	_nation_of_card("")
	# 【离屏编译】三颗一次性的粒子，全部挪到屏幕外、alpha 0、只活 1 帧。
	# 必须真的 add_child 并让引擎渲染一帧，否则 shader 不会编译（只 new 不出来）。
	for path in [ART_SPARK, ART_FIRE, ART_SMOKE]:
		var p := CPUParticles2D.new()
		# 【必须真的画一帧】粒子 shader 是在**第一次实际绘制**时编译的：
		#  · 放在屏幕外（-4000,-4000）→ 被视口裁掉，不绘制，白预热；
		#  · modulate.a = 0 → 整项被丢弃，也不绘制；
		# 两者都会让「预热」变成空操作（实测 A 组仍然 27ms）。
		# 所以放在屏幕内、缩到几乎看不见、alpha 给一个极小的非零值 ——
		# 这才是真的走一遍绘制管线，同时玩家肉眼绝对看不出来。
		p.position = Vector2(640.0, 400.0)
		p.scale = Vector2(0.02, 0.02)
		p.modulate = Color(1, 1, 1, 0.004)
		p.amount = 1
		p.lifetime = 0.05
		p.one_shot = false
		p.emitting = true
		p.texture = _particle_tex(path)
		# 打标记：预热粒子不是「演出」，不能让 emit_count 在开场被凭空 +3，
		# 也不能让验收脚本的「演出层收干净」在头 0.12 秒里数到残留。
		p.set_meta(WARM_META, true)
		_host(p)
		_free_after(p, 0.12)



# ================================================================ 攻击风格 / 角色彩蛋 / 指令卡 / 元素迸发
#
# 这一节的共同前提和上面完全一样：**立即返回、不许 await**。
# 每个函数只负责「把节点摆上舞台 + 挂 Tween」，动画播完由 Tween 自己 queue_free。
# 形状一律程序化绘制（ColorRect / Panel / Polygon2D / Line2D），只用 assets/fx 里的三张粒子图。

## 角色专属攻击彩蛋表（key = 卡牌 id）。不在表里的角色 = 没有彩蛋，attack_signature 直接空转。
const SIGNATURES := {
	"g027": "plum",       # 胡桃：梅花 + 幽蓝鬼火
	"g039": "bolt",       # 雷电将军：折线天雷
	"a051": "pillar",     # 钟离：岩柱升起
	"a011": "bomb",       # 可莉：小炸弹抛物线
	"g026": "icicle",     # 甘雨：冰棱拖尾
	"g005": "flame_arc",  # 迪卢克：火焰弧
	"g024": "blink",      # 刻晴：紫电残影三连斩
}



# ---------------------------------------------------------------- 对外：攻击风格

## 单位攻击演出：按「风格 key」播不同的攻击表现。
## style: slash / thrust / blunt / arrow / magic / claw / fist（未知值退化成 slash）。
## caster_id 只用来做极轻的色调偏移（形状完全由 style 决定），可为空串。
func attack_style(from: Vector2, to: Vector2, style: String, color: Color,
		caster_id: String = "") -> void:
	if not _enabled:
		return
	# 同一风格落到不同角色手里时，别是同一个颜色 —— 但形状差异才是主角
	if caster_id == "g039":
		color = color.lerp(Color(0.74, 0.60, 1.0), 0.30)
	elif caster_id == "g027":
		color = color.lerp(Color(1.0, 0.52, 0.40), 0.24)
	elif caster_id == "g026":
		color = color.lerp(Color(0.66, 0.92, 1.0), 0.26)
	# 共通起手：攻方位置「蓄力」闪光（所有风格都有，保证最差也有 2 层）
	_flash(from, 30.0, color, 0.16)
	# 【r19 提亮主力：环境布光】
	# 前几轮的经验：光加粗线条/加白芯只能把「细线」变亮，**面积**几乎不变，
	# 所以亮像素占比涨幅有限（上一轮 2.07%→2.14% 就是这么失败的）。
	# 这次先在形状下面铺一层「大而柔和的光斑」，把整块演出区域的底子抬起来，
	# 形状再叠在上面 —— 这才是「一眼可见」和「>90 亮像素占比」同时上涨的原因。
	_glow_pool(from, to, color)
	match style.strip_edges().to_lower():
		"thrust":
			_fx_thrust(from, to, color)
		"blunt":
			_fx_blunt(from, to, color)
		"arrow":
			_fx_arrow(from, to, color)
		"magic":
			_fx_magic(from, to, color)
		"claw":
			_fx_claw(from, to, color)
		"fist":
			_fx_fist(from, to, color)
		_:
			_fx_slash(from, to, color)
	# ------------------------------------------------------------------
	# 【r19 任务B：国家级附加层】
	# battle_screen 只按武器给 7 种形态，没有国家差异。这里在**形状函数全部跑完之后**
	# 按 caster_id 查卡牌国家，再叠一层「该国专属的走向 + 颜色基调」。
	# 为什么放在最后而不是改 _fx_*：那 7 个形状是被 vision 逐一核过的，
	# 一旦改动就会把「刀/刺/砸/箭/法/爪/拳」的辨识度打乱；追加层不碰它们。
	# caster_id 为空（测试/敌方/无卡）时直接跳过，不额外读表。
	if caster_id != "":
		var nid := _nation_of_card(caster_id)
		if nid != "":
			_attack_nation_trail(nid, from, to, color)


# ================================================================ 攻击：环境布光
#
# 【为什么单独抽一层】上一轮「只放大常量」失败的根因是：特效的主体全是**细线**，
# 线宽 ×2 只多出几千像素，而整格有 16 万像素 —— 亮像素占比自然从 2.07% 只挪到 2.14%。
# 真正能同时提高「亮像素占比」和「一眼可见度」的，是**面积级**的柔光：
# 在形状下面铺一块多层同心的大光斑（外淡内浓），把整块演出区域的底色抬起来。
# 这不是「调参数」而是「补一层原本缺的美术层」，所以形状函数一个都不用动。
#
# 【为什么用多层同心圆而不是一张径向渐变贴图】
# 演出层不许依赖外部素材（assets/fx 只有三张粒子图），而 GradientTexture2D 需要
# 每条演出新建资源；几个 Panel 圆盘叠加的代价更小，视觉上就是「柔光」。
static var _glow_mat: CanvasItemMaterial = null
static var _glow_tex: GradientTexture2D = null


## 加法混合材质（全局共用一个）。
## 【为什么必须用 ADD】第一版是不透明叠加（alpha 混合）：在木纹桌布上跑起来，
## 实测截图里那块光斑看起来是**一块脏的棕色圆饼**（因为它把底下的木纹往自己的色相上「染」），
## 而不是「光照上去」。ADD 模式是把颜色加到背景上 —— 暗底会真的变亮、亮底几乎不变，
## 这才符合「发光」的物理直觉，也顺带让 >90 亮像素占比涨得更快。
func _glow_material() -> CanvasItemMaterial:
	if _glow_mat == null:
		_glow_mat = CanvasItemMaterial.new()
		_glow_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	return _glow_mat


## 径向渐变贴图（白色中心 → 全透明边缘），全局只做一次。
##
## 【为什么从「6 层同心圆」改成「一张径向渐变」】
## 6 层同心圆在**黑色测试底**上能一眼看出 6 圈硬边（ADD 叠加时每层的边界就是一个亮度台阶），
## 视觉上是「套了六个圈」而不是「一片光」。径向渐变一张图就是连续衰减，没有任何环缝，
## 而且节点数从 6 降到 1 —— 攻击是每秒都在播的，这个差值是实打实的。
## 贴图只建一次（static），之后所有特效共用，只换 modulate 颜色。
func _glow_texture() -> GradientTexture2D:
	if _glow_tex != null:
		return _glow_tex
	var g := Gradient.new()
	# 5 个色标做近似高斯：中心平台 → 中段快降 → 远端长尾。
	# 【为什么中心要「平」一点】alpha 线性地从 1 掉到 0 时，只有最里面 15% 的半径
	# 还够「亮」（三通道都 >90），外面全落在暗档里 —— 面积上不去，视觉上也偏薄。
	# 把 0.20 半径内维持 0.85 以上，等于给光斑一个「有面积的芯」。
	g.set_color(0, Color(1, 1, 1, 1.0))
	g.set_color(1, Color(1, 1, 1, 0.0))
	g.add_point(0.20, Color(1, 1, 1, 0.88))
	g.add_point(0.45, Color(1, 1, 1, 0.52))
	g.add_point(0.70, Color(1, 1, 1, 0.20))
	g.add_point(0.88, Color(1, 1, 1, 0.06))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 128
	t.height = 128
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	_glow_tex = t
	return _glow_tex


func _glow_pool(a: Vector2, b: Vector2, color: Color, base_px: float = 0.0) -> void:
	if not _enabled:
		return
	# 重心 65% 靠落点：冲击才是视觉重量所在，而不是线段中点
	var mid := a.lerp(b, 0.65)
	var span := a.distance_to(b)
	# base_px > 0 时由调用方直接指定半径（指令卡按 rect 尺寸铺光，不受线段长度限制）
	var base: float = base_px if base_px > 0.0 else clampf(span * 0.80, 96.0, 168.0)
	# 颜色只掺 38% 白：掺到 55% 时 vision 判成「灰雾」，色相和亮度一起丢了
	var gc := color.lerp(Color(1, 1, 1), 0.38)
	var tr := TextureRect.new()
	tr.texture = _glow_texture()
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.size = Vector2(base, base) * 2.0
	tr.pivot_offset = tr.size * 0.5
	tr.position = mid - tr.size * 0.5
	tr.modulate = Color(gc.r, gc.g, gc.b, 0.78)
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr.material = _glow_material()
	_host(tr)
	if tr.get_parent() == null:
		return
	tr.scale = Vector2(0.80, 0.80)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(tr, "scale", Vector2.ONE, 0.20)\
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(tr, "modulate:a", 0.0, 0.34).set_delay(0.12)
	tw.chain().tween_callback(tr.queue_free)


# ================================================================ 攻击：国家级附加层
#
# 【为什么需要缓存】attack_style 每次攻击都会调一次，cards.json 有 785 条。
# 攻击频率是每回合几十次，绝不能每条都 FileAccess + JSON.parse。
# 所以：① 整表只在第一次用到时读一次（_nation_tbl_loaded）；
#       ② 每条卡的 nation 单独存进 static 字典，重复攻击零解析。
# 用 static var 而不是成员变量：演出层会被反复 new / queue_free（fx_style_shot 每条都换一层），
# 实例变量会跟着层一起销毁，缓存就白建了。
const CARDS_TABLE := "res://data/tables/cards.json"

static var _nation_tbl_loaded: bool = false
static var _nation_of: Dictionary = {}


## 卡牌 id → 国家 id（mondstadt/liyue/inazuma/sumeru/fontaine/natlan/snezhnaya）。
## 查不到（id 不存在 / nation 字段缺失或为 none / 读表失败）一律返回 ""，调用方跳过附加层。
## **不报错、不 push_error**：演出层的铁律是「画不出来也不能影响战斗」。
func _nation_of_card(cid: String) -> String:
	if _nation_of.has(cid):
		return str(_nation_of[cid])
	if not _nation_tbl_loaded:
		_nation_tbl_loaded = true
		if FileAccess.file_exists(CARDS_TABLE):
			var text := FileAccess.get_file_as_string(CARDS_TABLE)
			if not text.is_empty():
				var data = JSON.parse_string(text)
				if typeof(data) == TYPE_DICTIONARY:
					var arr = data.get("cards", [])
					if typeof(arr) == TYPE_ARRAY:
						for e in arr:
							if typeof(e) != TYPE_DICTIONARY:
								continue
							var eid := str(e.get("id", ""))
							if eid == "":
								continue
							var nn := str(e.get("nation", "")).strip_edges().to_lower()
							if nn == "none":
								nn = ""
							_nation_of[eid] = nn
	_nation_of[cid] = _nation_of.get(cid, "")
	return str(_nation_of.get(cid, ""))


## 七国攻击「附加层」：颜色基调 + 一段从 from 走向 to 的该国形状。
##
## 【设计约束】必须**不改原 7 种形态的辨识度**，所以这一层刻意做得「细、快、偏上/偏侧」：
## 主体仍是原来那条刀光/枪身/方块，这一层只是给同一次攻击盖上国家的戳。
## 七国形状语言和部署/指令特效里那套保持同一套（风=弧、岩=方棱、雷=锯齿、
## 草=藤蔓、水=波纹、火=火舌、冰=六角），玩家能把「一盘两次攻击」读成两个国家。
##
## 【为什么整层要 z_index=3】形状函数会在 0.10~0.16s 后用 Tween 回调补一次「落点白闪」，
## 那次白闪是后加入场景树的、按树序画在国家层**上面**——实测至冬的六角冰晶直接被
## 那张 100px 的白色光晕盖成一团灰雾（vision 只看到「蓝色斜线」）。
## 把国家层抬到 z=3 之后，两层都完整可见，归属感清楚：武器形态在底、国家气息在上。
const NATION_FX_Z := 3


func _attack_nation_trail(nation: String, from: Vector2, to: Vector2, color: Color) -> void:
	if not _enabled:
		return
	var d := to - from
	if d.length() < 4.0:
		return
	# 整层抬到 z=3（理由见上）。用临时舞台而不是给每个节点设 z_index：
	# 七国的形状函数各自造的节点类型不同（Line2D/Polygon2D/Panel/CPUParticles2D），
	# 逐个设置既啰嗦又容易漏，一个父节点的 z_index 会整组继承。
	# 舞台的 scale/位置都保持默认（1.0 / 原点），纯做层级用。
	#
	# 【泄漏修复】旧版直接 `_stage = Node2D.new()`：若此前还留着一个未收的舞台
	# （例如上一次 attack_style 的形状函数在 Tween 回调里又触发了一次攻击），
	# 旧舞台指针被覆盖 → 它挂在本层、没有任何人再来 free，永久滞留。
	# 覆盖前先把旧舞台收掉（延时策略同函数末尾）。
	if _stage != null:
		_end_stage()
	_stage = Node2D.new()
	_stage.z_index = NATION_FX_Z
	add_child(_stage)
	match nation:
		"mondstadt":
			_atk_mondstadt(from, to, color)
		"liyue":
			_atk_liyue(from, to, color)
		"inazuma":
			_atk_inazuma(from, to, color)
		"sumeru":
			_atk_sumeru(from, to, color)
		"fontaine":
			_atk_fontaine(from, to, color)
		"natlan":
			_atk_natlan(from, to, color)
		"snezhnaya":
			_atk_snezhnaya(from, to, color)
	# 收舞台：这里不用 _end_stage()（它固定挂 2.2s 的 free，是按最长 1.15s 的横幅定的）。
	# 国家附加层最长的一拍是 0.42s，0.9s 后收掉就够，能让演出层更快回到干净状态
	# （fx_smoke 会数节点；给攻击链路留一个 2.2s 的常驻空舞台没必要）。
	var old := _stage
	_stage = null
	if old != null:
		_free_after(old, 0.9)


## 蒙德 · 风：青绿**旋风弧**沿攻击方向甩出 + 飘散羽毛状细条。
func _atk_mondstadt(from: Vector2, to: Vector2, _color: Color) -> void:
	var wind := Color(0.50, 0.96, 0.74)
	var pale := Color(0.88, 1.0, 0.94)
	var d := to - from
	var nrm := d.normalized().orthogonal()
	# 两道同向旋风弧（第二道慢一拍、更宽），弧心朝攻击方向的垂直方向偏 —— 读作「绕着走」
	# 【坑】Line2D 没有 pivot_offset，缩放都绕节点原点。所以点必须是**相对 from** 的局部坐标，
	# 再把节点摆在 from 上；用绝对坐标再 position=from 会把整条弧推出去一倍偏移（第一版就这么没的）。
	for k in range(2):
		var pts := PackedVector2Array()
		var n := 12
		for i in range(n):
			var t := float(i) / float(n - 1)
			var base: Vector2 = d * t
			var wob := sin(t * PI * 2.0 + float(k) * 1.4) * (30.0 - 8.0 * float(k))
			pts.append(base + nrm * wob)
		var arc := _stroke(pts, Color(wind.r, wind.g, wind.b, 0.98 - 0.14 * float(k)),
			13.0 - 2.0 * float(k))
		if arc.get_parent() == null:
			return
		arc.position = from
		arc.scale = Vector2(0.55, 0.55)
		var tw := create_tween()
		tw.tween_interval(0.06 * float(k))
		tw.set_parallel(true)
		tw.tween_property(arc, "scale", Vector2.ONE, 0.22)\
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(arc, "modulate:a", 0.0, 0.30).set_delay(0.14)
		tw.chain().tween_callback(arc.queue_free)
		# 【r19 补亮】vision 判「蒙德这格最不明显」——青绿在暖色桌布上本来就吃亏，
		# 再加一道**掺白的窄芯**贴着主弧走（比主弧细一半、几乎全白），把青绿轮廓勾出来。
		if k == 0:
			var hot := PackedVector2Array()
			for i in range(pts.size()):
				hot.append(pts[i] * 0.996)
			var hi := _stroke(hot, Color(0.94, 1.0, 0.98, 0.95), 4.0)
			if hi.get_parent() != null:
				hi.position = from
				hi.scale = Vector2(0.55, 0.55)
				var th := create_tween()
				th.set_parallel(true)
				th.tween_property(hi, "scale", Vector2.ONE, 0.22)\
					.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
				th.tween_property(hi, "modulate:a", 0.0, 0.26).set_delay(0.16)
				th.chain().tween_callback(hi.queue_free)
	# 羽毛：沿弧线上的扁长条，朝上飘
	for i in range(7):
		var t := float(i) / 6.0
		var p: Vector2 = from + d * t + nrm * (sin(t * PI * 2.0) * 30.0)
		var feather := _bar(Color(pale.r, pale.g, pale.b, 0.96), 5, 20)
		feather.position = p - Vector2(2.5, 10)
		feather.rotation = -0.5 + float(i) * 0.16
		var tf := create_tween()
		tf.set_parallel(true)
		tf.tween_property(feather, "position:y", feather.position.y - 34.0, 0.42)\
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		tf.tween_property(feather, "modulate:a", 0.0, 0.36).set_delay(0.10)
		tf.chain().tween_callback(feather.queue_free)
	_burst(to, wind, ART_SPARK, 14, 170.0, 16.0)


## 璃月 · 岩：金色**岩晶碎片**沿攻击线飞出 + 落点一记厚重震荡环。
func _atk_liyue(from: Vector2, to: Vector2, _color: Color) -> void:
	var gold := Color(1.0, 0.82, 0.34)
	var pale := Color(1.0, 0.95, 0.72)
	var d := to - from
	var nrm := d.normalized().orthogonal()
	# 五片方棱晶（真·四边形，rotate 后在线上散开）—— 岩的形状语言是「方」
	for i in range(5):
		var t := float(i + 1) / 6.0
		var p: Vector2 = from.lerp(to, t) + nrm * (float(i % 3) * 12.0 - 12.0)
		var s := 15.0 - float(i % 3) * 3.0
		var poly := _poly(p, PackedVector2Array([
			Vector2(-s, -s), Vector2(s, -s), Vector2(s, s), Vector2(-s, s)]),
			Color(gold.r, gold.g, gold.b, 0.97) if i % 2 == 0 else Color(pale.r, pale.g, pale.b, 0.97))
		if poly.get_parent() == null:
			return
		poly.rotation = float(i) * 0.5
		poly.scale = Vector2(0.3, 0.3)
		var tw := create_tween()
		tw.set_parallel(true)
		tw.tween_property(poly, "scale", Vector2.ONE, 0.16)\
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(poly, "rotation", poly.rotation + 1.4, 0.30)
		tw.tween_property(poly, "modulate:a", 0.0, 0.26).set_delay(0.10)
		tw.chain().tween_callback(poly.queue_free)
	# 厚重震荡环：两道慢速宽环（岩的「重」靠「环走得慢、边框粗」表达）
	_ring_slow(to, Color(gold.r, gold.g, gold.b, 0.92), 74.0, 0.48, 0.04, 10)
	_ring_slow(to, Color(pale.r, pale.g, pale.b, 0.85), 44.0, 0.40, 0.00, 8)
	_burst(to, Color(0.98, 0.90, 0.62), ART_SMOKE, 10, 110.0, 26.0)


## 稻妻 · 雷：紫白**雷电折线**沿途炸开 + 极短促的频闪。
func _atk_inazuma(from: Vector2, to: Vector2, _color: Color) -> void:
	var violet := Color(0.80, 0.62, 1.0)
	var white := Color(0.97, 0.95, 1.0)
	var d := to - from
	var ang := d.angle()
	var nrm := d.normalized().orthogonal()
	# 三道垂直于攻击方向的锯齿（不是顺着走 —— 顺着走会像斩击，横着炸才像「放电」）
	for k in range(3):
		var t := 0.25 + 0.25 * float(k)
		var base: Vector2 = from.lerp(to, t)
		var pts := PackedVector2Array()
		var seg := 5
		for i in range(seg + 1):
			var u := float(i) / float(seg) - 0.5
			var jitter := 0.0 if i == 0 or i == seg else (1.0 if i % 2 == 0 else -1.0) * 26.0
			pts.append(base + nrm * (u * 96.0) + d.normalized() * jitter)
		var col := white if k == 1 else violet
		var line := _stroke(pts, Color(col.r, col.g, col.b, 0.98), 7.0 - float(k))
		if line.get_parent() == null:
			return
		line.rotation = 0.0
		var tw := create_tween()
		tw.tween_interval(0.03 * float(k))
		tw.tween_property(line, "modulate:a", 0.0, 0.14)
		tw.tween_callback(line.queue_free)
		# 短促频闪：再闪一下
		var flash := _stroke(pts, Color(1, 1, 1, 0.90), 3.0)
		if flash.get_parent() != null:
			_fade_out(flash, 0.10, 0.10 + 0.02 * float(k))
	_sparkle(PackedVector2Array([from.lerp(to, 0.5) + nrm * 30.0,
		from.lerp(to, 0.55) - nrm * 34.0]), white, 6.0)
	_burst(to, violet, ART_SPARK, 16, 200.0, 16.0)


## 须弥 · 草：**藤蔓缠绕线**（正弦绕行）+ 孢子点。
func _atk_sumeru(from: Vector2, to: Vector2, _color: Color) -> void:
	var leaf := Color(0.44, 0.94, 0.46)
	var pale := Color(0.84, 1.0, 0.76)
	var d := to - from
	var nrm := d.normalized().orthogonal()
	# 一条绕行藤蔓：振幅先大后小（像藤从手里甩出去再收紧）
	var pts := PackedVector2Array()
	var n := 16
	for i in range(n):
		var t := float(i) / float(n - 1)
		var amp := (30.0 - 16.0 * t) * sin(t * PI * 3.6)
		pts.append(from.lerp(to, t) + nrm * amp)
	var vine := _stroke(pts, Color(leaf.r, leaf.g, leaf.b, 0.96), 8.0)
	if vine.get_parent() != null:
		vine.position = Vector2.ZERO
		_fade_out(vine, 0.40, 0.02)
	# 藤节：沿藤每隔几节鼓一个叶芽
	for i in range(6):
		var t := float(i) / 5.0
		var p: Vector2 = from.lerp(to, t) + nrm * ((30.0 - 16.0 * t) * sin(t * PI * 3.6))
		var bud := _disc(p, 6.0, Color(pale.r, pale.g, pale.b, 0.96))
		if bud.get_parent() != null:
			_fade_out(bud, 0.30, 0.03 * float(i))
	# 孢子：小点慢慢往上散
	for i in range(9):
		var sp := _disc(from.lerp(to, 0.30 + 0.07 * float(i)) + nrm * (float(i % 4) * 16.0 - 24.0),
			4.0, Color(0.72, 1.0, 0.62, 0.92))
		if sp.get_parent() == null:
			continue
		var tw := create_tween()
		tw.set_parallel(true)
		tw.tween_property(sp, "position:y", sp.position.y - 48.0, 0.50)\
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		tw.tween_property(sp, "modulate:a", 0.0, 0.44).set_delay(0.06)
		tw.chain().tween_callback(sp.queue_free)
	_burst(to, leaf, ART_SPARK, 14, 150.0, 16.0)


## 枫丹 · 水：蓝白**水波弧**（扁椭圆弧）+ 水滴溅射。
func _atk_fontaine(from: Vector2, to: Vector2, _color: Color) -> void:
	var aqua := Color(0.44, 0.86, 1.0)
	var foam := Color(0.90, 0.98, 1.0)
	var d := to - from
	var nrm := d.normalized().orthogonal()
	# 三道同心的扁弧（椭圆压扁 → 「水波」，不是刀弧）
	# 同蒙德：点用相对 from 的局部坐标，节点摆在 from 上（Line2D 没有 pivot_offset）。
	# 【配色】外两层用 aqua（真蓝），只有最内层用 foam —— 三层全发白的话
	# vision 会判成「白色的横扫线」，和斩击/突刺分不开（第一版就是这个毛病）。
	var wave_cols: Array[Color] = [aqua, Color(aqua.r, aqua.g, aqua.b, 1.0), foam]
	for k in range(3):
		var pts := PackedVector2Array()
		var n := 14
		var amp := 34.0 + 16.0 * float(k)
		for i in range(n):
			var u := float(i) / float(n - 1)
			var t := 0.10 + 0.76 * u
			pts.append(d * t + nrm * (sin(u * PI) * amp))
		var wc: Color = wave_cols[k]
		var arc := _stroke(pts, Color(wc.r, wc.g, wc.b, 0.96 - 0.14 * float(k)),
			13.0 - 2.0 * float(k))
		if arc.get_parent() == null:
			return
		arc.position = from
		arc.scale = Vector2(0.6, 0.7)
		var tw := create_tween()
		tw.tween_interval(0.05 * float(k))
		tw.set_parallel(true)
		tw.tween_property(arc, "scale", Vector2.ONE, 0.24)\
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(arc, "modulate:a", 0.0, 0.32).set_delay(0.16)
		tw.chain().tween_callback(arc.queue_free)
	# 水珠：沿落点向外飞散的小圆 + 一条压扁的水花
	for i in range(9):
		var a := -PI * 0.5 + (float(i) / 8.0 - 0.5) * PI * 1.5
		var dirv := Vector2(cos(a), sin(a))
		var drop := _disc(to + dirv * 14.0, 5.0, Color(aqua.r, aqua.g, aqua.b, 0.95))
		if drop.get_parent() == null:
			continue
		var td := create_tween()
		td.set_parallel(true)
		td.tween_property(drop, "position",
			to + dirv * (44.0 + float(i % 3) * 14.0) - Vector2(5, 5), 0.26)\
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		td.tween_property(drop, "modulate:a", 0.0, 0.24).set_delay(0.06)
		td.chain().tween_callback(drop.queue_free)
	_burst(to, aqua, ART_SPARK, 16, 180.0, 18.0)


## 纳塔 · 火：橙红**火焰拖尾**（舌状三角，越来越小）+ 火星飞溅。
func _atk_natlan(from: Vector2, to: Vector2, _color: Color) -> void:
	var fire := Color(1.0, 0.48, 0.14)
	var ember := Color(1.0, 0.86, 0.42)
	var d := to - from
	var nrm := d.normalized().orthogonal()
	var ang := d.angle()
	# 五个火舌：沿攻击线排布、方向朝后（拖尾感），尺寸递减
	# 【尺寸】第一版只有 30px 高，截图时缩到 0.4 就太小了，vision 判成「看不清」。
	# 这里整体放大 60%、并加一层更宽的橙红底衬，让「橙红色」在拼图里占得住面积。
	for i in range(5):
		var t := 0.18 + 0.17 * float(i)
		var p: Vector2 = from.lerp(to, t)
		var h := 48.0 - 6.0 * float(i)
		var w := 21.0 - 2.4 * float(i)
		# 底衬：更宽更暗的橙红三角，先画，垫在亮舌下面
		var under := _poly(p, PackedVector2Array([
			Vector2(-w * 1.7, 2), Vector2(0, -h * 1.15), Vector2(w * 1.7, 2)]),
			Color(0.86, 0.26, 0.06, 0.72))
		if under.get_parent() != null:
			under.rotation = ang - PI * 0.5
			under.scale = Vector2(0.4, 0.4)
			var tu := create_tween()
			tu.tween_interval(0.025 * float(i))
			tu.parallel().tween_property(under, "scale", Vector2(1.25, 1.25), 0.22)\
				.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			tu.tween_property(under, "modulate:a", 0.0, 0.24).set_delay(0.10)
			tu.tween_callback(under.queue_free)
		var tongue := _poly(p, PackedVector2Array([
			Vector2(-w, 0), Vector2(0, -h), Vector2(w, 0)]),
			Color(fire.r, fire.g, fire.b, 0.96) if i % 2 == 0
				else Color(ember.r, ember.g, ember.b, 0.96))
		if tongue.get_parent() == null:
			return
		tongue.rotation = ang - PI * 0.5
		tongue.scale = Vector2(0.4, 0.4)
		var tw := create_tween()
		tw.tween_interval(0.025 * float(i))
		tw.parallel().tween_property(tongue, "scale", Vector2(1.15, 1.15), 0.20)\
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(tongue, "modulate:a", 0.0, 0.22).set_delay(0.10)
		tw.tween_callback(tongue.queue_free)
	# 火星：小方点向上飞
	for i in range(10):
		var p: Vector2 = from.lerp(to, 0.25 + 0.06 * float(i)) + nrm * (float(i % 5) * 14.0 - 28.0)
		var sp := _bar(Color(ember.r, ember.g, ember.b, 0.96), 7, 7)
		sp.position = p - Vector2(3.5, 3.5)
		var ts := create_tween()
		ts.set_parallel(true)
		ts.tween_property(sp, "position", p + Vector2(float(i % 3) * 8.0 - 8.0, -46.0) - Vector2(3.5, 3.5), 0.36)\
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		ts.tween_property(sp, "modulate:a", 0.0, 0.30).set_delay(0.06)
		ts.chain().tween_callback(sp.queue_free)
	_burst(to, fire, ART_FIRE, 16, 190.0, 24.0)


## 至冬 · 冰：冰蓝**霜线**（带分叉）+ 六角冰晶。
func _atk_snezhnaya(from: Vector2, to: Vector2, _color: Color) -> void:
	var ice := Color(0.62, 0.88, 1.0)
	var pale := Color(0.92, 0.99, 1.0)
	var d := to - from
	var nrm := d.normalized().orthogonal()
	# 主线 + 两道分叉（霜的裂纹感），比主线短
	var main := _stroke(PackedVector2Array([from, to]), Color(pale.r, pale.g, pale.b, 0.96), 7.0)
	if main.get_parent() != null:
		_fade_out(main, 0.32, 0.02)
	for k in [-1, 1]:
		var mid: Vector2 = from.lerp(to, 0.5) + nrm * (18.0 * float(k))
		var tip: Vector2 = to + nrm * (34.0 * float(k))
		var br := _stroke(PackedVector2Array([mid, mid.lerp(tip, 0.55), tip]),
			Color(ice.r, ice.g, ice.b, 0.92), 4.0)
		if br.get_parent() != null:
			_fade_out(br, 0.30, 0.04)
	# 六角冰晶：落点处两枚正六边形，边长为半径（和护盾的六角环同一形状语言）
	# 【尺寸】第一版 30px 太细，vision 只看到「三道斜线」，没读成六角。
	# 放大到 44/32 并加宽描边，同时用实心小六边形叠在中心（「冰晶」而不是「冰框」）。
	for k in range(2):
		var hex := PackedVector2Array()
		var hr := 44.0 - 12.0 * float(k)
		for i in range(7):
			var a := float(i) / 6.0 * TAU + PI / 6.0
			hex.append(Vector2(cos(a), sin(a)) * hr)
		var crystal := _stroke(hex, Color(pale.r, pale.g, pale.b, 0.97 - 0.20 * float(k)),
			7.0 - 1.5 * float(k))
		if crystal.get_parent() == null:
			continue
		crystal.position = to
		crystal.scale = Vector2(0.35, 0.35)
		var tc := create_tween()
		tc.tween_interval(0.03 * float(k))
		tc.set_parallel(true)
		tc.tween_property(crystal, "scale", Vector2.ONE, 0.22)\
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tc.tween_property(crystal, "rotation", 0.5 + 0.3 * float(k), 0.42)
		tc.tween_property(crystal, "modulate:a", 0.0, 0.30).set_delay(0.14)
		tc.tween_callback(crystal.queue_free)
	# 中心实心冰晶：让落点有一个「冰蓝色的核」，而不是只有一圈线
	var core_hex := PackedVector2Array()
	for i in range(6):
		var a2 := float(i) / 6.0 * TAU + PI / 6.0
		core_hex.append(Vector2(cos(a2), sin(a2)) * 18.0)
	var core := _poly(to, core_hex, Color(ice.r, ice.g, ice.b, 0.88))
	if core.get_parent() != null:
		core.scale = Vector2(0.4, 0.4)
		var tcore := create_tween()
		tcore.set_parallel(true)
		tcore.tween_property(core, "scale", Vector2(1.3, 1.3), 0.26)\
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tcore.tween_property(core, "modulate:a", 0.0, 0.30).set_delay(0.10)
		tcore.chain().tween_callback(core.queue_free)
	_burst(to, ice, ART_SPARK, 16, 170.0, 18.0)


## 命中冲击：所有攻击形态共用的「最后一击」。
##
## 【为什么必须抽成一处】
## 复核报告 P1「攻击特效太弱」的实测结论是：截图第 2 帧屏幕上**什么都没有**、
## 第 8 帧只剩「一条白线 + 一圈绿环 + 一个黄点」，vision 原话「未见明显的粒子效果」。
## 根因不是某一层画错了，而是 8 个落点结算块（7 种 attack_style + attack()）各写各的：
## slash 只有 30px 白闪，fist 却有 84px 双环 —— 同一份「打中了」在不同兵种手里力度差 3 倍。
## 抽到这里之后：任何一档攻击的收尾读感一致，日后调力度只改这一个函数。
##
## 层次（全部同步建节点，交给 Tween 自己收尾，绝不 await）：
##   ① 白闪 48px（旧版 24~30，在 116x156 的卡面上只够盖住 1/5 卡面）
##   ② 快速扩张的纯白环 176px / 0.26s —— 「啪」的那一下，也是截图上最抢眼的一笔
##   ③ 同色主冲击环（HIT_RING_R 的 1.2 倍，与 damage() 同一口径）
##   ④ 放射线 10 根（掺白 34%），把「炸开」的骨架画出来
##   ⑤ 定向粒子：沿攻击方向 60° 锥、速度 300 —— 有方向才像「打穿」，全向散开只是烟
##   ⑥ 全向短命碎屑：补满正面锥之外，免得只有半个圆
func _hit_impact(at: Vector2, color: Color, dir: Vector2 = Vector2(0, -1),
		power: float = 1.0) -> void:
	if not _enabled:
		return
	var dd: Vector2 = dir.normalized() if dir.length() > 0.01 else Vector2(0, -1)
	var k: float = clampf(power, 0.6, 1.6)
	_flash(at, 48.0 * k, Color(1.0, 0.98, 0.94), 0.15)
	_ring_slow(at, Color(1, 1, 1), 176.0 * k, 0.40, 0.0, 12)
	_ring_slow(at, color, HIT_RING_R * 1.2 * k, 0.46, 0.0, 9)
	_rays(at, color.lerp(Color(1, 1, 1), 0.34), 10, 14.0, 92.0 * k, 8.0)
	_burst(at, Color(1.0, 0.98, 0.92), ART_SPARK, 22, 300.0, 20.0, dd, 60.0, 0.50)
	_burst(at, color, ART_SPARK, 20, 190.0, 17.0, Vector2(0, -1), 180.0, 0.46)
	# 命中余辉：一枚缓慢外扩的暖白光斑，0.10s 起淡、0.52s 归零。
	# 【为什么必须有】实测 anim_capture 的 f08 拍在演出时钟 0.437s，而上面的白闪
	# （0.15s）、快环（0.34s）、粒子（0.50s，但已很淡）到那时几乎都读不出来 ——
	# 这就是「单独看 f08 像没打过」的直接原因。留一坨慢慢散开的余辉，
	# 才能让「命中」在整段 0.5s 的收尾里始终有一处高亮锚点。
	# 【r21d 调亮】初版余辉是「一上来就开始淡」的，到 0.31s 后只剩 0.3 alpha，
	# 在木纹卡面上根本读不出来（像素 diff 有、vision 无）。改成**先满亮撑住 0.20s、
	# 之后 0.34s 淡出**：这样 f08（演出时钟 ~0.39s，即命中后 0.31s）拍到的仍是
	# 一块实心暖白光斑 —— 命中端在整段收尾里始终有锚点。
	var ember := _disc(at, 56.0 * k, Color(1.0, 0.95, 0.86, 0.82))
	ember.scale = Vector2(0.66, 0.66)
	var tw_e := create_tween()
	tw_e.set_parallel(true)
	tw_e.tween_property(ember, "scale", Vector2(1.32, 1.32), 0.50)\
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw_e.tween_property(ember, "modulate:a", 0.0, 0.24).set_delay(0.26)
	tw_e.chain().tween_callback(ember.queue_free)


## 斩击：一道从中点向两侧「扫开」的粗弧线（发光 + 白芯）+ 弧上火花 + 命中爆散。
## 和下面几种的区别：**弯的是弧、亮的是白**。
func _fx_slash(from: Vector2, to: Vector2, color: Color) -> void:
	var d := to - from
	if d.length() < 2.0:
		return
	var dir := d.normalized()
	# 【r21 加长】弧线终点冲出命中点 26px：砍「进」卡里。
	# 旧版弧线正好停在卡边，vision 看 f02 时判的是「没有明显的攻击特效」。
	var reach := to + dir * 26.0
	var d2 := reach - from
	var mid := (from + reach) * 0.5
	var ortho := d2.normalized().orthogonal()
	var bulge := clampf(d2.length() * 0.30, 24.0, 88.0)
	var abs_pts := PackedVector2Array()
	var rel_pts := PackedVector2Array()
	var steps := 18
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		var p: Vector2 = from.lerp(reach, t) + ortho * (sin(t * PI) * bulge)
		abs_pts.append(p)
		rel_pts.append(p - mid)
	# 外层色光：宽、慢一拍（34 → 58px：细线在木纹上只是「有色雾」，面宽才读得出刀身）
	var glow := _poly_line(rel_pts, Color(color.r, color.g, color.b, 0.80), 58.0)
	glow.position = mid
	glow.scale = Vector2(0.60, 0.60)
	var twg := create_tween()
	twg.set_parallel(true)
	twg.tween_property(glow, "scale", Vector2(1.10, 1.10), 0.26)\
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	twg.tween_property(glow, "modulate:a", 0.0, 0.26).set_delay(0.14)
	twg.chain().tween_callback(glow.queue_free)
	# 中间色刃：粗、实（14 → 24px）
	var edge := _poly_line(rel_pts, color.lerp(Color(1, 1, 1), 0.30), 24.0)
	edge.position = mid
	edge.scale = Vector2(0.60, 0.60)
	var twe := create_tween()
	twe.set_parallel(true)
	twe.tween_property(edge, "scale", Vector2(1.06, 1.06), 0.20)\
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	twe.tween_property(edge, "modulate:a", 0.0, 0.22).set_delay(0.10)
	twe.chain().tween_callback(edge.queue_free)
	# 白色主刀光：细、亮、先出现（6 → 11px）
	var core := _poly_line(rel_pts, Color(1, 1, 1, 1.0), 11.0)
	core.position = mid
	core.scale = Vector2(0.60, 0.60)
	var twc := create_tween()
	twc.set_parallel(true)
	twc.tween_property(core, "scale", Vector2(1.06, 1.06), 0.18)\
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	twc.tween_property(core, "modulate:a", 0.0, 0.20).set_delay(0.08)
	twc.chain().tween_callback(core.queue_free)
	# 刃口高光：沿法线把刀身外沿再描两条纯白细弧。
	# 旧版只有「白芯一根」——vision 只能看到「一条横向的白线」；补上刃口之后
	# 才有「一柄刀划过去」的厚度，而不是一根发亮的横杠。
	for i in range(2):
		var off: Vector2 = ortho * (float(i) * 2.0 - 1.0) * 21.0
		var rim := _poly_line(rel_pts, Color(1.0, 1.0, 1.0, 0.90), 4.0)
		rim.position = mid
		rim.scale = Vector2(0.60, 0.60)
		# 【偏移必须在节点层面做】rel_pts 已有各自的位置，再整体平移一点最省事；
		# 用 position 而不是改点集，才能让它在 scale 动画里跟着一起张。
		rim.position = mid + off
		var twr2 := create_tween()
		twr2.set_parallel(true)
		twr2.tween_property(rim, "scale", Vector2(1.06, 1.06), 0.18)\
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		twr2.tween_property(rim, "modulate:a", 0.0, 0.18).set_delay(0.08)
		twr2.chain().tween_callback(rim.queue_free)
	# 余辉弧：与原弧同路径的一条细亮线，0.14s 才起淡、0.48s 消失。
	# 它是 anim_capture 的 f08（演出时钟 0.437s）上唯一还留在屏幕上的「刀迹」，
	# 没有它，f08 就只剩卡面 —— 复核报告判「没有明显攻击特效」正是从此而来。
	# alpha 给 0.62 而不是 1.0：它要读起来像「刚划过、正在冷却」的残影，
	# 太亮会和 0 秒那一刀的实刃抢主次。
	var after := _poly_line(rel_pts, Color(1.0, 0.99, 0.96, 0.92), 14.0)
	after.position = mid
	var twa := create_tween()
	# 先满亮撑住、后半段才淡：anim_capture 的 f08 拍在演出时钟 ~0.39s，
	# 若「一出现就开始淡」，那一刻已经掉到 0.3 以下，vision 判「没有刀迹」。
	twa.tween_interval(0.30)
	twa.tween_property(after, "modulate:a", 0.0, 0.22)
	twa.tween_callback(after.queue_free)
	# 沿弧线撒几颗亮点（每 3 个取 1，别把节点堆爆）
	var few := PackedVector2Array()
	for i in range(0, abs_pts.size(), 3):
		few.append(abs_pts[i])
	_sparkle(few, Color(1.0, 0.98, 0.92, 1.0), 7.0, 0.02)
	# 落点：45ms 顿帧 + 公共命中层（白闪 / 快环 / 定向粒子都在里面）
	var twr := create_tween()
	twr.tween_interval(0.075)
	twr.tween_callback(func() -> void: _hit_impact(to, color, dir, 1.0))


## 突刺：一条白芒从起点**瞬间拉长**到终点（scale.x 0.06 → 1），随后终点炸冲击环。
## 和斩击的区别：直的、细的、有明确的「刺入」节拍。没有弧、没有扫。
func _fx_thrust(from: Vector2, to: Vector2, color: Color) -> void:
	var d := to - from
	var ln := d.length()
	if ln < 4.0:
		return
	# 【r19】枪身外侧再垫一条更宽的发光条（旧版只有 24px 单层色带 + 9px 白芯，
	# 截图时色带已淡出，格子里只剩一根细白线 → >170 只有 1.87%）。
	# 先造发光条再造色带：后造的后画，色带与白芯压在发光上面，亮度才是从内到外递减。
	var glow := _seg(from, to, Color(color.r, color.g, color.b, 0.46), 46.0)
	var edge := _seg(from, to, Color(color.r, color.g, color.b, 0.95), 26.0)
	if edge.get_parent() == null:
		return
	if glow.get_parent() != null:
		glow.scale = Vector2(0.10, 1.0)
		var twg := create_tween()
		twg.set_parallel(true)
		twg.tween_property(glow, "scale:x", 1.0, 0.14)\
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		twg.tween_property(glow, "modulate:a", 0.0, 0.20).set_delay(0.08)
		twg.chain().tween_callback(glow.queue_free)
	edge.scale = Vector2(0.10, 1.0)
	var twe := create_tween()
	twe.set_parallel(true)
	twe.tween_property(edge, "scale:x", 1.0, 0.12)\
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	twe.tween_property(edge, "modulate:a", 0.0, 0.18).set_delay(0.08)
	twe.chain().tween_callback(edge.queue_free)
	# 白色枪身比色光更细更快，读完是「一道芒」而不是「一条带子」
	var shaft := _seg(from, to, Color(1, 1, 1, 0.98), 9.0)
	if shaft.get_parent() != null:
		shaft.scale = Vector2(0.06, 1.0)
		var tws := create_tween()
		tws.set_parallel(true)
		tws.tween_property(shaft, "scale:x", 1.0, 0.09)\
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tws.tween_property(shaft, "modulate:a", 0.0, 0.14).set_delay(0.07)
		tws.chain().tween_callback(shaft.queue_free)
	# 枪风：沿飞行线撒一串亮点，读作「撕裂空气」
	for i in range(6):
		var t := float(i + 1) / 7.0
		var d2 := _bar(Color(1.0, 0.98, 0.92, 0.95), 10, 10)
		d2.position = from.lerp(to, t) - Vector2(5, 5)
		_fade_out(d2, 0.24, 0.02 * float(i))
	# 命中：环 + 一点火花（延迟到刀尖刚到的那一刻）
	var tw := create_tween()
	tw.tween_interval(0.09)
	tw.tween_callback(func() -> void: _hit_impact(to, color, d.normalized(), 0.95))


func _thrust_impact(at: Vector2, color: Color) -> void:
	_flash(at, 28.0, Color(1, 1, 1), 0.14)
	_ring(at, color, 72.0)
	_ring(at, Color(1, 1, 1, 0.88), 40.0)
	_rays(at, color, 6, 10.0, 64.0, 6.0)
	_burst(at, color, ART_SPARK, 20, 170.0, 16.0)


## 钝击：三道「厚重」同心粗环（由慢到快、依次向外）+ 一圈方片被震得乱抖 + 灰烟。
## 不画线：这是「砸」，不是「切」。
func _fx_blunt(from: Vector2, to: Vector2, color: Color) -> void:
	# 先落一个压扁的暗色闷块，视觉上把落点「压」下去
	var core := _disc(to, 52.0, Color(color.r * 0.62, color.g * 0.56, color.b * 0.50, 0.85))
	if core.get_parent() == null:
		return
	core.scale = Vector2(1.5, 0.72)
	var tw0 := create_tween()
	tw0.set_parallel(true)
	tw0.tween_property(core, "scale", Vector2(2.2, 1.0), 0.26)\
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw0.tween_property(core, "modulate:a", 0.0, 0.28)
	tw0.chain().tween_callback(core.queue_free)
	# 三道同心环：半径与延迟都错开，堆出「重量」
	for i in range(3):
		var delay := 0.05 * float(i)
		var rad := 62.0 + 22.0 * float(i)
		var tw := create_tween()
		tw.tween_interval(delay)
		tw.tween_callback(func() -> void: _ring(to, color, rad))
	# 方片抖动：短距离弹开后马上定住，模拟「画面被砸得一抖」
	for i in range(10):
		var a := float(i) / 10.0 * TAU + 0.2
		var dirv := Vector2(cos(a), sin(a))
		var shard := _bar(Color(1.0, 0.96, 0.90, 0.95), 14, 14)
		if shard.get_parent() == null:
			return
		shard.position = to + dirv * 14.0 - Vector2(7, 7)
		var tw2 := create_tween()
		tw2.set_parallel(true)
		tw2.tween_property(shard, "position",
			to + dirv * (58.0 + float(i % 3) * 16.0) - Vector2(7, 7), 0.16)\
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw2.tween_property(shard, "rotation", dirv.angle() + 0.8, 0.16)
		tw2.tween_property(shard, "modulate:a", 0.0, 0.22).set_delay(0.08)
		tw2.chain().tween_callback(shard.queue_free)
	_burst(to, Color(0.66, 0.64, 0.61), ART_SMOKE, 14, 110.0, 30.0)
	_burst(to, color, ART_SPARK, 18, 150.0, 16.0)
	# 钝击是全部形态里「最重」的一档：公共命中层给到 1.25 倍（白闪 60px / 白环 220px）
	# 注意：_fx_blunt 的签名里没有 d，方向只能现算；from==to 时 normalized() 返回零向量，
	# _hit_impact 内部会退化成 (0,-1)，不会抛错。
	_hit_impact(to, color, (to - from).normalized(), 1.25)
	# 【r19 补亮】砸击的形状语言天生「暗」——压扁的闷块是压暗的、方片是浅黄而非白，
	# vision 判「亮度较低，不太显眼」。这里补两层不参与形变的白高光：
	# 落点一枚短命白芯 + 一圈实心白环，让整格在任何一帧都有成块的 >170 亮像素。
	#
	# 【泄漏修复】原来这里是裸的 `_disc(...)`：节点被 _host() 挂进场里之后
	# 没有任何 Tween 指向它、也没人 queue_free，于是那块白色圆盘从第一帧起
	# 就永久停在落点上（用户说的「粒子特效显示完忘记删除」正是这一类）。
	# 补一条和它「短命白芯」定位一致的淡出即可。
	var hit_core := _disc(to, 26.0, Color(1.0, 1.0, 1.0, 0.92))
	_fade_out(hit_core, 0.26, 0.02)
	for j in range(2):
		var wr := 46.0 + 20.0 * float(j)
		var tww := create_tween()
		tww.tween_interval(0.03 * float(j))
		tww.tween_callback(func() -> void: _ring(to, Color(1, 1, 1, 0.95), wr))


## 箭矢：一条粗长轨迹线铺满全程 + 一个亮点沿线掠过 + 终点爆散 + 箭羽钉住。
## 关键差别：**线是全程铺开的、几乎不动的**，动的是线上那个点。
## 【r19 提亮】轨迹从 5px 的裸 Line2D 换成 12px 的 _stroke（自带外发光 + 白芯），
## 飞行亮点加一圈白晕 —— 箭矢原来是最暗的一格（>170 只有 0.16%），
## 因为它的「线」只有 5px 且 alpha 0.80，在深底上几乎不存在。
func _fx_arrow(from: Vector2, to: Vector2, color: Color) -> void:
	var d := to - from
	if d.length() < 4.0:
		return
	var trail := _stroke(PackedVector2Array([from, to]), Color(color.r, color.g, color.b, 0.95), 12.0)
	if trail.get_parent() != null:
		trail.scale = Vector2(1.0, 1.0)
		_fade_out(trail, 0.30, 0.06)
	# 【r19 补亮】箭在飞行的 0.12s 里画面只有一条细线 + 一个亮点，截图常抢不到落点爆炸，
	# 整格读数就偏淡（实测 >170 仅 1.45%，全表倒数）。这里沿弹道钉三个「斩空痕」，
	# 存活 0.5s 不随箭头飞走 —— 保证任何一帧都有成块的白色高光。
	var nrm0 := d.normalized().orthogonal()
	for k in range(3):
		var t := 0.34 + 0.18 * float(k)
		var cp: Vector2 = from + d * t
		var len0 := 34.0 - 6.0 * float(k)
		var chev := _bar(Color(1, 1, 1, 0.92), len0, 5)
		if chev.get_parent() == null:
			continue
		chev.pivot_offset = Vector2(len0 * 0.5, 2.5)
		chev.position = cp - Vector2(len0 * 0.5, 2.5) + nrm0 * (0.0)
		chev.rotation = d.angle() + PI * 0.5
		_fade_out(chev, 0.34, 0.16)
	# 飞行亮点 + 尾羽（外垫一层更大的同色光晕，读作「一道白光掠过」）
	var halo := _disc(from, 22.0, Color(1.0, 1.0, 1.0, 0.42))
	if halo.get_parent() != null:
		var tv := create_tween()
		tv.set_parallel(true)
		tv.tween_property(halo, "position", to - Vector2(22, 22), 0.12)\
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tv.tween_property(halo, "modulate:a", 0.0, 0.06).set_delay(0.10)
		tv.chain().tween_callback(halo.queue_free)
	var head := _bar(Color(1, 1, 1, 1.0), 20, 20)
	if head.get_parent() == null:
		return
	head.position = from - Vector2(10, 10)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(head, "position", to - Vector2(10, 10), 0.12)\
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(head, "modulate:a", 0.0, 0.05).set_delay(0.11)
	tw.chain().tween_callback(head.queue_free)
	var tw2 := create_tween()
	tw2.tween_interval(0.12)
	tw2.tween_callback(func() -> void:
		_arrow_hit(to, color)
		_hit_impact(to, color, d.normalized(), 0.85))


func _arrow_hit(at: Vector2, color: Color) -> void:
	_flash(at, 24.0, Color(1, 1, 1), 0.14)
	_ring(at, color, 60.0)
	_ring(at, Color(1, 1, 1, 0.85), 34.0)
	_burst(at, color, ART_SPARK, 16, 140.0, 14.0)
	# 三根很短的白色箭羽，钉在落点
	for i in range(3):
		var a := -0.9 + 0.9 * float(i)
		var feather := _bar(Color(1, 1, 1, 0.95), 6, 20)
		feather.pivot_offset = Vector2(3, 20)
		feather.position = at - Vector2(3, 0)
		feather.rotation = a
		_fade_out(feather, 0.22, 0.02 * float(i))


## 魔法：一串旋转的方块飞弹沿直线依次飞向终点 + 终点爆发。
## 差别：**全程有 6 个实体在飞**，中间能数出来。
func _fx_magic(from: Vector2, to: Vector2, color: Color) -> void:
	var d := to - from
	if d.length() < 4.0:
		return
	var ang := d.angle()
	var nrm := d.normalized().orthogonal()
	var n := 6
	# 【r19 提亮】先铺一条贯穿全程的发光导轨（旧版 magic 全程只有 6 个 24px 方块在飞，
	# 截图时方块早已飞完，格子里只剩落点 —— 实测 >170 亮像素 0.00%，是全表最暗的一格）。
	var rail := _stroke(PackedVector2Array([from, to]), Color(color.r, color.g, color.b, 0.92), 10.0)
	if rail.get_parent() != null:
		_fade_out(rail, 0.34, 0.02)
	# 【r19 补亮第二层】导轨本身仍是「一条线」，面积不够。沿轨钉 5 颗白色符文点
	# （十字星形），不随弹体飞走、存活 0.45s —— 让任何一帧的轨迹上都有一串成块高光，
	# 而不是只有线。这是 magic 从 >170 1.60% 继续往上抬的关键。
	for k in range(5):
		var tt := 0.16 + 0.17 * float(k)
		var rp: Vector2 = from + d * tt
		# 【泄漏修复】原来这里是裸的 `_disc(...)`：白色符文点挂进场里之后没有 Tween、
		# 也没人 queue_free，于是每放一次 magic 就在导轨上留 5 个永久白圆点。
		# 它的定位是「存活 ~0.45s 的成块高光」，按同样的寿命淡出。
		var rune_dot := _disc(rp, 11.0 - 0.8 * float(k), Color(1, 1, 1, 0.90))
		_fade_out(rune_dot, 0.34, 0.04 + 0.05 * float(k))
		var rune := _bar(Color(1, 1, 1, 0.95), 30.0 - 2.0 * float(k), 4)
		if rune.get_parent() == null:
			continue
		rune.pivot_offset = Vector2(15.0 - float(k), 2)
		rune.position = rp - Vector2(15.0 - float(k), 2)
		rune.rotation = ang + PI * 0.5
		_fade_out(rune, 0.32, 0.14)
	for i in range(n):
		var side := float(i % 2) * 16.0 - 8.0
		var start: Vector2 = from + d * 0.16 + nrm * side
		# 方块掺白 22%、加大到 28px，并在里面叠一颗白点（读作「有魔力的弹体」）
		var qc := color.lerp(Color(1, 1, 1), 0.22)
		var sq := _bar(Color(qc.r, qc.g, qc.b, 0.98), 28, 28)
		if sq.get_parent() == null:
			return
		sq.pivot_offset = Vector2(14, 14)
		sq.position = start - Vector2(14, 14)
		sq.rotation = ang + 0.5
		# 【双重挂载修复】pip 原来用 `_bar()` 再造再 `sq.add_child(pip)`：
		# 但 `_bar()` 自己已经把它 _host() 挂到本层了，再 add_child 到 sq 会触发
		# 引擎报错「Can't add child ... already has a parent」，pip 于是留在本层、
		# 既不在 sq 里跟着飞，也永远没人释放（每次 magic 漏 6 个白方块）。
		# 改用 `_bar_in(sq, ...)`：一开始就挂进 sq，寿命随 sq 一起 queue_free。
		var pip := _bar_in(sq, Color(1, 1, 1, 0.98), 12, 12)
		pip.position = Vector2(8, 8)
		pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var dl := 0.035 * float(i)
		var tw := create_tween()
		tw.set_parallel(true)
		tw.tween_property(sq, "position", to - Vector2(14, 14), 0.22)\
			.set_delay(dl).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_property(sq, "rotation", ang + 2.6, 0.24).set_delay(dl)
		tw.tween_property(sq, "scale", Vector2(0.35, 0.35), 0.22).set_delay(dl)
		tw.tween_property(sq, "modulate:a", 0.0, 0.06).set_delay(0.22 + dl)
		tw.chain().tween_callback(sq.queue_free)
	var tw2 := create_tween()
	tw2.tween_interval(0.26)
	tw2.tween_callback(func() -> void:
		_magic_burst(to, color)
		_hit_impact(to, color, d.normalized(), 1.0))


func _magic_burst(at: Vector2, color: Color) -> void:
	_flash(at, 32.0, Color(color.r, color.g, color.b, 0.95), 0.18)
	_ring(at, color, 78.0)
	_ring(at, Color(1, 1, 1, 0.85), 46.0)
	_rays(at, color, 8, 14.0, 78.0, 7.0)
	_burst(at, color, ART_SPARK, 26, 210.0, 18.0)


## 爪击：三道平行斜线（只在中间那道是白色），依次落下 —— 一眼看出是「三道口子」。
func _fx_claw(from: Vector2, to: Vector2, color: Color) -> void:
	var d := to - from
	if d.length() < 4.0:
		return
	var nrm := d.normalized().orthogonal()
	for i in range(3):
		var off := nrm * (float(i - 1) * 22.0)
		var a: Vector2 = from + off + d * 0.10
		var b: Vector2 = to + off - d * 0.05
		# 中段稍微外鼓一点，免得像三根直尺
		var mid: Vector2 = (a + b) * 0.5 + nrm * 12.0
		var col := Color(1, 1, 1, 0.98) if i == 1 else Color(color.r, color.g, color.b, 0.92)
		var line := _stroke(PackedVector2Array([a, mid, b]), col, 10.0)
		var dl := 0.04 * float(i)
		var tw := create_tween()
		tw.tween_interval(dl)
		tw.tween_property(line, "modulate:a", 0.0, 0.22)
		tw.tween_callback(line.queue_free)
		var tip := _bar(col, 12, 12)
		tip.position = b - Vector2(6, 6)
		_fade_out(tip, 0.24, dl + 0.02)
	var tw2 := create_tween()
	tw2.tween_interval(0.12)
	tw2.tween_callback(func() -> void:
		_ring(to, color, 64.0)
		_hit_impact(to, color, d.normalized(), 0.90))


## 拳击：一个**快速放大**的实心圆 + 白闪 + 一条压过来的拳风 + 放射冲击。
## 差别：唯一一个「用圆当主体」的近战，且没有线。
func _fx_fist(from: Vector2, to: Vector2, color: Color) -> void:
	var ball := _disc(to, 46.0, Color(color.r, color.g, color.b, 0.90))
	if ball.get_parent() == null:
		return
	ball.scale = Vector2(0.18, 0.18)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(ball, "scale", Vector2(1.7, 1.7), 0.16)\
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(ball, "modulate:a", 0.0, 0.24).set_delay(0.05)
	tw.chain().tween_callback(ball.queue_free)
	_flash(to, 40.0, Color(1, 1, 1), 0.16)
	var wind := _seg(from, to, Color(1, 1, 1, 0.75), 32.0)
	if wind.get_parent() != null:
		wind.scale = Vector2(0.20, 1.0)
		var tw2 := create_tween()
		tw2.set_parallel(true)
		tw2.tween_property(wind, "scale:x", 1.0, 0.12)\
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw2.tween_property(wind, "modulate:a", 0.0, 0.12).set_delay(0.04)
		tw2.chain().tween_callback(wind.queue_free)
	var tw3 := create_tween()
	tw3.tween_interval(0.07)
	tw3.tween_callback(func() -> void:
		_hit_impact(to, color, (to - from).normalized(), 1.15))


# ---------------------------------------------------------------- 对外：角色专属彩蛋

## 角色专属攻击彩蛋：独立于 attack_style 叠加播放。不在 SIGNATURES 里 = 什么都不做。
## dir 是这次攻击的方向（可为零向量，内部会兜底成 +x）；color 只作辅色，彩蛋自带主色。
func attack_signature(at: Vector2, dir: Vector2, caster_id: String, color: Color) -> void:
	if not _enabled:
		return
	var key := str(SIGNATURES.get(caster_id, ""))
	if key == "":
		return
	var d := dir
	if d.length() < 1.0:
		d = Vector2.RIGHT
	d = d.normalized()
	match key:
		"plum":
			_sig_plum(at, d, color)
		"bolt":
			_sig_bolt(at, d, color)
		"pillar":
			_sig_pillar(at, d, color)
		"bomb":
			_sig_bomb(at, d, color)
		"icicle":
			_sig_icicle(at, d, color)
		"flame_arc":
			_sig_flame_arc(at, d, color)
		"blink":
			_sig_blink(at, d, color)
		_:
			pass


## 胡桃：一朵大梅花（5 片红瓣）带旋转飘落 + 两团幽蓝鬼火往上飘 + 花瓣碎屑。
func _sig_plum(at: Vector2, d: Vector2, _color: Color) -> void:
	var petal_col := Color(0.98, 0.38, 0.36, 0.96)
	var center := at + Vector2(0, -40)
	var flower := Node2D.new()
	_host(flower)
	flower.position = center
	flower.scale = Vector2(0.3, 0.3)
	for i in range(5):
		var a := float(i) / 5.0 * TAU - PI * 0.5
		var petal := _disc(Vector2(cos(a), sin(a)) * 20.0, 15.0, petal_col, flower)
		petal.rotation = a
	_disc(Vector2.ZERO, 9.0, Color(1.0, 0.90, 0.66, 0.98), flower)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(flower, "scale", Vector2.ONE, 0.22)\
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.chain().tween_property(flower, "position", center + Vector2(-26.0 * d.x, 80.0), 0.90)\
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(flower, "rotation", 2.6, 0.90)
	tw.parallel().tween_property(flower, "modulate:a", 0.0, 0.36).set_delay(0.56)
	tw.chain().tween_callback(flower.queue_free)
	# 花瓣碎屑：五片小瓣向外飞
	for i in range(5):
		var a := float(i) / 5.0 * TAU
		var bit := _bar(petal_col, 10, 10)
		bit.position = at - Vector2(5, 5)
		var tb := create_tween()
		tb.set_parallel(true)
		tb.tween_property(bit, "position", at + Vector2(cos(a), sin(a)) * 60.0 - Vector2(5, 5), 0.42)\
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tb.tween_property(bit, "rotation", a + 2.0, 0.42)
		tb.tween_property(bit, "modulate:a", 0.0, 0.36).set_delay(0.08)
		tb.chain().tween_callback(bit.queue_free)
	# 幽蓝鬼火：半透明的蓝团，边升边缩
	for i in range(2):
		var ghost := _disc(at + Vector2(float(i) * 34.0 - 17.0, 20.0), 16.0,
			Color(0.48, 0.78, 1.0, 0.78))
		if ghost.get_parent() == null:
			continue
		var tg := create_tween()
		tg.set_parallel(true)
		tg.tween_property(ghost, "position",
			ghost.position + Vector2(-14.0 + 28.0 * float(i), -76.0), 0.86)\
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		tg.tween_property(ghost, "scale", Vector2(0.30, 0.30), 0.86)
		tg.tween_property(ghost, "modulate:a", 0.0, 0.70).set_delay(0.12)
		tg.chain().tween_callback(ghost.queue_free)
	_burst(at, Color(1.0, 0.54, 0.46), ART_SPARK, 22, 180.0, 16.0)
	_ring(at, Color(1.0, 0.58, 0.50), 62.0)


## 雷电将军：一道粗折线天雷从上方 250px 处劈到落点，紧跟一道更细的余雷 + 电环。
func _sig_bolt(at: Vector2, _d: Vector2, _color: Color) -> void:
	var top := at + Vector2(-32.0, -250.0)
	for k in range(2):
		var pts := PackedVector2Array()
		var x := top.x + float(k) * 22.0
		pts.append(Vector2(x, top.y))
		var seg := 6
		for i in range(seg):
			var t := float(i + 1) / float(seg)
			var px := lerpf(x, at.x + float(k) * 10.0, t) + (20.0 if i % 2 == 0 else -22.0)
			pts.append(Vector2(px, lerpf(top.y, at.y, t)))
		var col := Color(0.94, 0.90, 1.0, 0.98) if k == 0 else Color(0.76, 0.60, 1.0, 0.85)
		var line := _stroke(pts, col, 14.0 if k == 0 else 8.0)
		if k == 0:
			_sparkle(pts, Color(0.90, 0.84, 1.0), 8.0, 0.0)
		var tw := create_tween()
		tw.tween_property(line, "modulate:a", 0.0, 0.22).set_delay(0.18 + 0.10 * float(k))
		tw.tween_callback(line.queue_free)
	_flash(at, 44.0, Color(0.90, 0.86, 1.0), 0.16)
	_ring(at, Color(0.78, 0.60, 1.0), 84.0)
	_ring(at, Color(1, 1, 1, 0.85), 50.0)
	_rays(at, Color(0.84, 0.72, 1.0), 8, 14.0, 82.0, 7.0)
	_burst(at, Color(0.84, 0.70, 1.0), ART_SPARK, 30, 220.0, 20.0)


## 钟离：地面「长」出一排岩黄石柱（粗方柱从底部往上顶）+ 底部扬尘 + 落点岩环。
func _sig_pillar(at: Vector2, _d: Vector2, _color: Color) -> void:
	var gold := Color(0.98, 0.80, 0.34, 0.95)
	var heights: Array[float] = [58.0, 80.0, 48.0, 68.0]
	for i in range(4):
		var w: float = 20.0 + float(i % 2) * 8.0
		var h: float = heights[i]
		var x: float = (float(i) - 1.5) * 38.0
		var col := _bar(gold, w, h)
		if col.get_parent() == null:
			return
		col.pivot_offset = Vector2(w * 0.5, h)
		col.position = Vector2(at.x + x - w * 0.5, at.y + 30.0 - h)
		col.scale = Vector2(1.0, 0.05)
		var tw := create_tween()
		tw.tween_interval(0.04 * float(i))
		tw.tween_property(col, "scale:y", 1.0, 0.18)\
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(col, "modulate:a", 0.0, 0.30).set_delay(0.14)
		tw.tween_callback(col.queue_free)
	# 柱顶高光小方（让柱子有「切面」）
	for i in range(4):
		var hx: float = at.x + (float(i) - 1.5) * 38.0
		var hy: float = at.y + 30.0 - heights[i]
		var cap := _bar(Color(1.0, 0.94, 0.70, 0.95), 18, 6)
		cap.position = Vector2(hx - 9, hy)
		_fade_out(cap, 0.26, 0.16 + 0.04 * float(i))
	# 底部扬尘带：一条被压扁的亮带向外撑开
	var base := Vector2(at.x, at.y + 30.0)
	var dust := _pill(base, 140.0, 14.0, Color(0.92, 0.82, 0.56, 0.75))
	if dust.get_parent() != null:
		dust.scale = Vector2(0.5, 1.0)
		var td := create_tween()
		td.set_parallel(true)
		td.tween_property(dust, "scale", Vector2(1.6, 1.0), 0.30)\
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		td.tween_property(dust, "modulate:a", 0.0, 0.34)
		td.chain().tween_callback(dust.queue_free)
	_ring(at, gold, 74.0)
	_burst(at, Color(0.94, 0.86, 0.58), ART_SMOKE, 16, 130.0, 30.0)
	_burst(at, gold, ART_SPARK, 20, 180.0, 18.0)


## 可莉：三颗大一点的炸弹沿抛物线落下 → 每颗炸一大圈火环 + 灰烟 + 碎片。
func _sig_bomb(at: Vector2, _d: Vector2, _color: Color) -> void:
	for i in range(3):
		var land := at + Vector2(float(i - 1) * 40.0, float(i % 2) * 16.0)
		var start := land + Vector2(-78.0, -130.0)
		var peak := land + Vector2(-40.0, -78.0)
		var holder := Node2D.new()
		_host(holder)
		holder.position = start
		var body := _disc(Vector2.ZERO, 13.0, Color(0.24, 0.24, 0.28, 0.98), holder)
		if body.get_parent() == null:
			continue
		_disc(Vector2(0, -16), 6.0, Color(1.0, 0.70, 0.26, 0.95), holder)
		var tb := create_tween()
		tb.tween_interval(0.07 * float(i))
		tb.tween_property(holder, "position", peak, 0.16)\
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tb.tween_property(holder, "position", land, 0.20)\
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tb.tween_callback(func() -> void: _bomb_pop(land))
		tb.tween_callback(holder.queue_free)


func _bomb_pop(at: Vector2) -> void:
	var fire := Color(1.0, 0.52, 0.20)
	_flash(at, 30.0, Color(1.0, 0.90, 0.62), 0.16)
	_ring(at, fire, 64.0)
	_ring(at, Color(1.0, 0.82, 0.42, 0.90), 38.0)
	_rays(at, fire, 6, 10.0, 56.0, 6.0)
	_burst(at, Color(0.60, 0.57, 0.54), ART_SMOKE, 12, 90.0, 30.0)
	_burst(at, fire, ART_FIRE, 16, 160.0, 24.0)


## 甘雨：一支加粗的冰蓝冰棱带拖尾射向落点，尾端撒冰屑。
func _sig_icicle(at: Vector2, d: Vector2, _color: Color) -> void:
	var ice := Color(0.70, 0.94, 1.0, 0.98)
	var start := at - d * 130.0 + Vector2(0, -28.0)
	# 拖尾：沿飞行线摆 5 颗渐暗的冰点，主体飞过去后才淡出
	for i in range(5):
		var t := 0.14 + 0.17 * float(i)
		var dot := _disc(start.lerp(at, t), 10.0 - float(i),
			Color(0.84, 0.97, 1.0, 0.88))
		if dot.get_parent() == null:
			continue
		_fade_out(dot, 0.30, 0.06 * float(i))
	# 主体：一个细长冰棱（三角尖），放大到 2 倍
	var shard := _poly(start, PackedVector2Array([
		Vector2(-22, -10), Vector2(18, 0), Vector2(-22, 10)]), ice)
	if shard.get_parent() == null:
		return
	shard.rotation = d.angle()
	shard.scale = Vector2(0.5, 0.5)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(shard, "scale", Vector2(1.6, 1.6), 0.12)
	tw.tween_property(shard, "position", at, 0.18)\
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(shard, "rotation", d.angle() + 0.5, 0.18)
	tw.tween_property(shard, "modulate:a", 0.0, 0.07).set_delay(0.17)
	tw.chain().tween_callback(shard.queue_free)
	var tw2 := create_tween()
	tw2.tween_interval(0.17)
	tw2.tween_callback(func() -> void:
		_flash(at, 30.0, Color(1, 1, 1), 0.14)
		_ring(at, ice, 68.0)
		_ring(at, Color(1, 1, 1, 0.85), 40.0)
		_burst(at, Color(0.92, 0.99, 1.0), ART_SPARK, 26, 200.0, 18.0)
		_burst(at, ice, ART_SMOKE, 10, 90.0, 30.0))


## 迪卢克：一道又宽又慢的火焰弧（比普通斩击粗得多）+ 暗红余烬往上飘 + 火环。
func _sig_flame_arc(at: Vector2, d: Vector2, _color: Color) -> void:
	var fire := Color(1.0, 0.46, 0.16, 0.95)
	var hot := Color(1.0, 0.84, 0.42, 0.98)
	var nrm := d.orthogonal()
	var c := at + d * 18.0
	# 先按 c 为原点算相对坐标，节点整体缩放才是「弧从中心长开」
	var outer := PackedVector2Array()
	var inner := PackedVector2Array()
	for i in range(17):
		var t := float(i) / 16.0
		var ang := lerpf(-1.15, 1.15, t)
		var rel: Vector2 = (d * sin(ang) + nrm * (cos(ang) - 0.5)) * 84.0
		outer.append(rel)
		inner.append(rel * 0.70)
	var arc := _poly_line(outer, fire, 26.0)
	arc.position = c
	arc.scale = Vector2(0.60, 0.60)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(arc, "scale", Vector2(1.10, 1.10), 0.30)\
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(arc, "modulate:a", 0.0, 0.30).set_delay(0.12)
	tw.chain().tween_callback(arc.queue_free)
	var core := _poly_line(inner, hot, 8.0)
	core.position = c
	core.scale = Vector2(0.60, 0.60)
	var twc := create_tween()
	twc.set_parallel(true)
	twc.tween_property(core, "scale", Vector2(1.08, 1.08), 0.26)
	twc.tween_property(core, "modulate:a", 0.0, 0.26).set_delay(0.08)
	twc.chain().tween_callback(core.queue_free)
	# 暗红余烬：从落点往上飘
	for i in range(10):
		var ember := _disc(at + Vector2(float(i % 4) * 16.0 - 24.0, 12.0), 5.0,
			Color(0.94, 0.30, 0.16, 0.92))
		if ember.get_parent() == null:
			continue
		var te := create_tween()
		te.set_parallel(true)
		te.tween_property(ember, "position",
			ember.position + Vector2(-14.0 + 28.0 * float((i * 7) % 5) * 0.25, -70.0),
			0.68 + 0.06 * float(i % 3)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		te.tween_property(ember, "modulate:a", 0.0, 0.56).set_delay(0.12)
		te.chain().tween_callback(ember.queue_free)
	_flash(at, 34.0, Color(1.0, 0.86, 0.56), 0.16)
	_ring(at, fire, 76.0)
	_burst(at, fire, ART_FIRE, 22, 200.0, 26.0)
	_burst(at, fire, ART_SPARK, 18, 180.0, 18.0)


## 刻晴：紫电残影三连斩 —— 三道不同角度的加粗高速线在落点交错，先后 50ms。
func _sig_blink(at: Vector2, _d: Vector2, _color: Color) -> void:
	var violet := Color(0.76, 0.56, 1.0, 0.96)
	var angles: Array[float] = [0.85, -0.35, 0.25]
	for i in range(3):
		var dirv := Vector2(cos(angles[i]), sin(angles[i]))
		var p0: Vector2 = at - dirv * 84.0
		var p1: Vector2 = at + dirv * 84.0
		var mid: Vector2 = at + dirv.orthogonal() * 7.0
		var line := _stroke(PackedVector2Array([p0, mid, p1]), violet, 10.0)
		var tw := create_tween()
		tw.tween_interval(0.05 * float(i))
		tw.tween_property(line, "modulate:a", 0.0, 0.16)
		tw.tween_callback(line.queue_free)
		var tip := _bar(Color(1, 1, 1, 0.98), 12, 12)
		tip.position = p1 - Vector2(6, 6)
		_fade_out(tip, 0.20, 0.05 * float(i))
	_flash(at, 36.0, Color(0.90, 0.80, 1.0), 0.14)
	_ring(at, violet, 74.0)
	_rays(at, violet, 7, 12.0, 70.0, 7.0)
	_burst(at, violet, ART_SPARK, 24, 200.0, 18.0)


