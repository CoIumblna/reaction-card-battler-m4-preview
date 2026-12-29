extends Control
## 棋盘的显示与点击派发 —— KARDS 式「居中排布」版本。
##
## 与上一版的根本区别：
##   · 上一版把单位画在「座位格」里（3 线 × 5 格），一眼就能看出空位；
##   · 这一版**不显示格子**，单位在线上紧凑摆成一排并整体居中，
##     1 个就正中，3 个就「中 + 左右」，与座位下标无关。
##
## 座位仍然存在于 core（Board.slots），只是**渲染不再暴露它**。
## 拖拽落点也只按「哪条线」判定（部署 → 我方支援线；移动 → 前线），
## 因为 KARDS 里玩家从来不需要指定「第几个格子」。
##
## 【为什么命中判定自己做】
## 单位是绝对定位的控件，父层是整条线的大 Control；
## 如果给每个 tile 单独连 gui_input，拖拽（按下后移出控件）会被控件边界切断。
## 所以统一在 lane 上按下/抬起，再用矩形反查点到了谁。

signal unit_clicked(unit: Unit)
signal unit_right_clicked(unit: Unit)
signal unit_hovered(unit: Unit)
signal unit_unhovered()
signal lane_clicked(line: String)
signal blank_clicked()
## 【拖拽只有一套机制】
## 左键拖 = 移动 / 攻击；右键拖 = 释放该单位的主动技能。
## 两者共用同一个状态机与同一组信号，只是 button 不同 ——
## 分开写两份会导致「拖到一半按钮判错」这类只在真机上出现的 bug。
##
## 拖拽开始（按下并移动超过阈值），button 是 MOUSE_BUTTON_LEFT / RIGHT
signal drag_started(unit: Unit, global_pos: Vector2, button: int)
## 拖拽过程中（跟着鼠标更新箭头终点）
signal drag_moved(global_pos: Vector2, button: int)
## 拖拽松手（此时才算一次操作的落点）
signal drag_released(global_pos: Vector2, button: int)

const LANE_LABEL_W := 62.0
const BattleViewScript := preload("res://src/core/battle_view.gd")
## 命中区在可见底带之外，上下各多出的像素。
## 必须 <= GAP/2（=6），否则相邻两条线会重叠：
## pick_at 按线序命中，重叠部分会被上面那条线吃掉，
## 于是「拖到前线上沿 18px」被判成敌方支援线。
## 阵线内边距（只用于视觉缝隙计算，**不再扩大命中区**）。
## 2026-12-13 起 lane 与底带严格同宽同高，见 _build() 里的说明。
const LANE_PAD := 6.0
## tile 在 lane 内的纵向起点。lane 与底带重合 → 0 就是底带上沿。
const TILE_Y := 0.0
## 拖拽判定阈值：小于这个距离算「点」，大于算「拖」。
const DRAG_THRESHOLD := 8.0
## 阵线底带贴图：直接用 KARDS 的桌布木纹（tools/gen_card_art.py 的同源素材裁出来的）。
## 前线用提亮版（KARDS 的前线是被照亮的一条），其它线用压暗版。
const BAND_TEX := {
	"front": "res://assets/ui/lane_front.png",
	"line": "res://assets/ui/lane_line.png",
}

var _layout = null
var _lanes: Dictionary = {}       # line -> Control（整条线的命中区）
var _bands: Dictionary = {}       # line -> PanelContainer（底带，随线宽变化）
var _tiles: Dictionary = {}       # line -> Array[Control]（复用池）
var _order: Dictionary = {}       # line -> Array[Unit]（当前渲染顺序）
var _sel: Unit = null
var _skill_ready: Array = []
var _move_lanes: Dictionary = {}  # line -> true（可移动落点）
var _attack_set: Array = []       # 可攻击的目标
var _hover: Unit = null
## 按下中（还没判定是点还是拖）：一个状态机同时服务左右键
var _press_unit: Unit = null
## 注入「实际攻击力查询」（Callable，签名 (Unit) -> int）。
## board_view 不认识 Battle，由 battle_screen 在构建时注入 battle.stat_of 的包装。
var _atk_of: Callable = Callable()
## 桌面底带向左右「出血」的像素数（battle_screen 注入 BOARD_X）。
## KARDS 的阵线是**横贯整张桌子**的一条木纹带，不是中间一小截。
## 之前底带宽度 = grid 宽（608），两边留着大片空桌面，看着就像「条带浮在桌布上」。
var _band_bleed: float = 0.0
## 底带总宽（= 出血 + 棋盘 + 出血）。用视口宽算，窗口变了也贴边。
func _band_width() -> float:
	var vw: float = 1280.0
	if is_inside_tree():
		var vp := get_viewport()
		if vp != null:
			vw = vp.get_visible_rect().size.x
	return maxf(vw, grid_w())

func grid_w() -> float:
	return (_layout.grid_rect() as Rect2).size.x

var _press_pos: Vector2 = Vector2.ZERO
var _press_line: String = ""
var _press_button: int = 0
var _dragging: bool = false


func _ready() -> void:
	theme = UiTheme.make_theme()
	mouse_filter = Control.MOUSE_FILTER_STOP
	_layout = load("res://src/ui/board_layout.gd").new()
	_build()


func _build() -> void:
	for line in _layout.line_order():
		var line_s := str(line)
		var grid: Rect2 = _layout.grid_rect()
		var row: int = _layout.line_order().find(line)
		var y: float = float(row) * (_layout.SLOT_H + _layout.GAP)

		# ---- 底带：前线最亮（KARDS 的前线是最显眼的一条）
		var band := PanelContainer.new()
		# 底带横贯整张桌子：左边界从 0 再往左出血，右边界贴到视口右沿。
		band.position = Vector2(-_band_bleed, y)
		band.size = Vector2(_band_width(), _layout.SLOT_H)
		band.custom_minimum_size = band.size
		band.mouse_filter = Control.MOUSE_FILTER_IGNORE
		band.add_theme_stylebox_override("panel", _band_style(line_s))
		add_child(band)
		_bands[line_s] = band

		# ---- 线名（在左边的窄条里，垂直居中）
		var nm := UiTheme.label(UiText.t("lane_" + line_s), UiTheme.FONT_SM, UiTheme.TEXT_DIM)
		nm.position = Vector2(2.0, y)
		nm.size = Vector2(LANE_LABEL_W - 6.0, _layout.SLOT_H)
		nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		nm.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		nm.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
		nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(nm)

		# ---- 命中区：整条线一块，单位是它的子节点
		var lane := Control.new()
		# 【命中区必须与底带同宽同高】用户 2026-12-13 明确要求：
		# 「检查一下你的各种指向卡牌的操作的判定区是否和实际贴图一样大」。
		#
		# 历史：这里的 LANE_PAD 曾把命中区上下各放大 30px，本意是让「两条带子之间的
		# 空隙」也能落牌（用户早期抱怨「部署判定区很令人费解，大小比较小」）。
		# 但那样做的代价是判定区**比看到的贴图大一圈** —— 鼠标明明在桌布空白处、
		# 看着不像能放牌，松手却真的放下去了；反过来也让人以为「带子外面也算」。
		# 现在改成严格等大，空隙留给 `_drag_valid` 里那段「line == "" 且 y 在半场」
		# 的兜底分支处理（同一份逻辑，但不靠扩大命中矩形来实现）。
		#
		# LANE_PAD 仍是 6（= 底带与相邻底带的视觉缝隙），但只用于**纵向定位**
		# 的补偿计算（见 _tile_y / unit_center），不再扩大 lane 的 size。
		lane.position = Vector2(-_band_bleed, y)
		lane.size = Vector2(_band_width(), _layout.SLOT_H)
		lane.custom_minimum_size = lane.size
		lane.mouse_filter = Control.MOUSE_FILTER_STOP
		lane.gui_input.connect(_on_lane_input.bind(line_s))
		lane.mouse_entered.connect(_on_lane_enter.bind(line_s))
		lane.mouse_exited.connect(_on_lane_exit)
		add_child(lane)
		_lanes[line_s] = lane
		_tiles[line_s] = []
		_order[line_s] = []

	custom_minimum_size = _layout.grid_rect().size + Vector2(LANE_LABEL_W, 0.0)
	size = custom_minimum_size


## 单位牌在 lane 里的 x 偏移。
## lane 现在从 -_band_bleed 起，而 board_layout 的矩形是从 0 起的「棋盘坐标系」，
## 所以要把棋盘整体居中到 lane 里：offset = (lane宽 - 棋盘宽)/2。
func _tile_x_off() -> float:
	return maxf(0.0, (_band_width() - (_layout.grid_rect() as Rect2).size.x) * 0.5)


func _band_style(line: String, hot: bool = false) -> StyleBox:
	# KARDS 的桌面就是一块木纹桌布，阵线不是「画出来的框」，
	# 而是桌面本身被一块更亮的布压住。所以这里直接用桌布贴图当底，
	# 前线用提亮版、其它线用压暗版，靠 modulate 拉开层次，不再描边。
	var key := "front" if line == "front" else "line"
	var path := str(BAND_TEX.get(key, ""))
	if ResourceLoader.exists(path):
		var res := load(path)
		if res is Texture2D:
			var sb := StyleBoxTexture.new()
			sb.texture = res
			# 木纹本身很花，压一层同色 modulate 让它退到背景里
			if line == "front":
				sb.modulate_color = Color(1.30, 1.16, 0.86, 0.30 if not hot else 0.72)
			else:
				sb.modulate_color = Color(0.72, 0.70, 0.66, 0.26 if not hot else 0.50)
			# 横向 TILE（木纹纹理可以无缝平铺），纵向必须 STRETCH ——
			# 贴图只有 110px 高，而底带高 144px，纵向 TILE 会在 y=110 处
			# 硬接一条重复边，视觉上就是「木纹条带中间有一道假分界线」。
			sb.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
			sb.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
			return sb

	# 没有贴图时的兜底：原来的纯色半透明带
	var fb := StyleBoxFlat.new()
	if line == "front":
		fb.bg_color = Color(1.0, 0.78, 0.30, 0.065 if not hot else 0.16)
	else:
		fb.bg_color = Color(UiTheme.PANEL.r, UiTheme.PANEL.g, UiTheme.PANEL.b, 0.42 if not hot else 0.60)
	fb.set_corner_radius_all(5)
	fb.set_border_width_all(1 if not hot else 2)
	fb.border_color = Color(1.0, 0.78, 0.30, 0.16) if line == "front" else UiTheme.LINE * Color(1, 1, 1, 0.7)
	if hot:
		fb.border_color = Color(0.96, 0.30, 0.24, 0.95)
	return fb


## 哪些单位的主动技能这回合还能放。battle_screen 每帧算好灌进来，
## 因为这需要全局能量 + 本回合已用记录，单位自己不知道。
## 每个 tile 上一次显示的是哪个单位 —— 用来区分「新上场的牌」和「本来就在的牌」。
## 新牌直接落到目标位（下落动画由 fx_layer.card_drop 负责），老牌则缓动滑过去。
var _tile_unit: Dictionary = {}
## 正在被 Tween 移动的 tile 及其目标 x（避免每帧重启 Tween 导致抖动）。
var _slide_target: Dictionary = {}
## tile -> 正在跑的那条补位 Tween。
## 【为什么必须是显式引用而不是每帧去 get_processed_tweens() 里筛】
## 旧代码用 `_slide_target[t]` 当作「它已经/正在去那儿」的唯一凭据，
## 于是任何**绕过 _slide_to 直接写 position** 的分支（HQ 分支、让位提示分支）
## 都会让这两份账目永久错开：真实位置被改了，意图没改；下一帧 _slide_to
## 看到「意图 == 目标」立刻 return，牌就被钉在旧位置再也回不来 ——
## 这就是用户报的「单位多了就叠在一起」的真正成因。
## 现在改成：先比**真实位置**，意图只用来判断「是否已有一条朝同一目标跑的 Tween」。
var _slide_tween: Dictionary = {}
## 支援线总部的 tile。**单独一个池子**，绝不和单位池共用下标。
## 【为什么】HQ 以前是 `pool[count]` —— 单位数一变，同一个节点的身份就在
## 「第 i 个单位」和「总部」之间来回翻转；HQ 分支直接写 position 又不更新
## _slide_target，等它下次变回单位时意图里还留着老值，牌就永远卡在 HQ 的位置上。
var _hq_tiles: Dictionary = {}    # line -> Control（没有总部时值为 null）

var _deploy_hint: Dictionary = {}   # {"line": String, "index": int, "shifts": {unit: dx}}
const HINT_SHIFT := 10.0            # 邻位让位的水平偏移量

## 【阵线容量】line -> 已占格数 / line -> 容量。
## 由 refresh() 从 sheet 的 line_used / line_capacity 灌进来。
## 【为什么 UI 要知道容量】core 满员时会直接拒绝部署（board.first_empty_unit_slot
## 返回 -1），而界面照样高亮落点、照样让位提示、松手后静默失败 —— 玩家只看到
## 「拖上去没反应」。把容量发到 UI 后：满员线的落点显示为**灰色**（和不合法目标
## 同一语义），松手直接判非法，且提示行明说「这条线满了」。
var _line_used: Dictionary = {}
var _line_cap: Dictionary = {}


## 这条线还能不能再放单位（容量未知时一律当作能放，别误伤）。
func line_is_full(line: String) -> bool:
	if not _line_cap.has(line):
		return false
	return int(_line_used.get(line, 0)) >= int(_line_cap.get(line, 0))


## 拖部署卡时更新让位提示（null = 清除）。UI 在 drag moved 里调。
func set_deploy_hint(hint: Dictionary) -> void:
	_deploy_hint = hint
	queue_redraw()


func set_skill_ready(units: Array) -> void:
	_skill_ready = units


## 【A4 缓动补位】把一个已有的单位牌滑到新位置，而不是瞬移。
##
## 用户原话：「单位死亡、移动、部署时，应该有一个缓慢的过渡，把空位补齐并居中」。
## 之前 _render_line 每帧直接写 t.position，前排队友一死，后面的牌会「啪」地
## 跳到新位置 —— 看起来像棋盘在闪。
##
## 三种情况：
##   · was_known == false  → 新上场的牌，直接落位（下落动画在 fx_layer 播，不在这里抢）
##   · 真实位置已在目标 0.5px 内 → 不动（避免每帧重启 Tween 造成微抖）
##   · 已有一条朝同一目标的 Tween 在跑 → 不动（否则每帧 kill+重建 = 永远走不到头）
##   · 其余 → Tween 0.18s 滑到目标（TRANS_CUBIC / EASE_OUT，收尾不弹）
func _slide_to(t: Control, target: Vector2, was_known: bool) -> void:
	# 【第三十六轮·动画补齐】这张牌正在做「冲前 / 受击抖动」的小位移动画时，
	# 补位逻辑先让路一条 —— 否则两边各开一条 Tween 抢同一个 position 属性，牌会抖。
	# 【第三十七轮·tile 复用防护】「正在做动作」的账是按 tile 节点记的，而 tile 来自按线复用的池
	# （_render_line 按显示下标取 pool[i]）。动作还没播完，池位就可能已经换人（was_known == false：
	# 旧单位阵亡/移走，新单位顶进同一个下标）。这时旧动作必须当场作废并归位，再照「新牌直接落位」
	# 把新单位摆到目标格 —— 不能 return 让补位让路，否则新单位会停在旧单位的冲前/抖动位置上。
	if bool(_motion.get(t, false)):
		if was_known:
			return
		_clear_motion(t)
	var at_target: bool = absf(t.position.x - target.x) < 0.5 \
		and absf(t.position.y - target.y) < 0.5
	if not was_known:
		_stop_slide(t)
		t.position = target
		return
	if at_target:
		# 已经到位：顺手停掉朝别处跑的 Tween（目标回退了，别再往旧方向滑），
		# 并把坐标**精确**写正 —— 容差内的残差留着会被下一帧的幂等比较判成「没到位」。
		_stop_slide(t)
		t.position = target
		return
	# 已经有一条 Tween 正在朝**同一个**目标跑：让它跑完，别重启。
	if absf(float(_slide_target.get(t, -99999.0)) - target.x) < 0.5:
		var running = _slide_tween.get(t, null)
		if running != null and (running as Tween).is_valid() and (running as Tween).is_running():
			return
	_stop_slide(t)
	_slide_target[t] = target.x
	var tw := create_tween()
	tw.set_meta("bv_slide", true)
	tw.set_parallel(true)
	tw.tween_property(t, "position:x", target.x, 0.18).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(t, "position:y", target.y, 0.14)
	_slide_tween[t] = tw


## 停掉某张牌正在跑的补位 Tween（没有就什么也不做）。
func _stop_slide(t: Control) -> void:
	var tw = _slide_tween.get(t, null)
	if tw != null and (tw as Tween).is_valid() and (tw as Tween).is_running():
		(tw as Tween).kill()
	_slide_tween.erase(t)
	_slide_target.erase(t)


# ================================================================ 单位牌本体的动作（第三十六轮·动画补齐）
#
# 以前攻击/受击时动的只有刀光、弹道和数字，**单位牌自己纹丝不动** ——
# 谁在打、谁挨了打，只能从飘字读。这里给 tile 加两段小位移：
#   · lunge()     攻击者朝目标方向冲一下再弹回（「冲上去砍」）
#   · hit_shake() 受击者左右抖两下（「被打到」）
# 期间把 tile 记进 _motion，_slide_to 对它让路，避免补位 Tween 把正在冲的牌拉回去。
#
# 【第三十七轮·tile 复用稳健性】tile 是单位池里按下标复用的节点，只记一个 _motion[t] 不够：
#   · _motion_tw[t]   这条动作补间本身。收尾回调必须核对「我还是当前那条」才清账 ——
#                     否则同一张牌上的旧补间（还没被 kill 干净/回调排队）会把新动作的 _motion 提前抹掉；
#   · _motion_base[t] 本次动作的起点（= 这张牌动手前所在的格位）。同一张牌重入新动作、tile 被换给
#                     另一个单位、tile 被隐藏回收时，统一走 _clear_motion()：杀旧补间 → 清三本账 →
#                     归位到起点。既不拿「半路上的偏移位置」当新起点（偏移会越叠越远），
#                     也不把旧单位的位置带给新单位。
var _motion: Dictionary = {}
## tile -> 正在跑的动作 Tween（lunge / hit_shake）
var _motion_tw: Dictionary = {}
## tile -> 本次动作的起点（结束后必须回到这里；换人时绝不能带给新单位）
var _motion_base: Dictionary = {}

func _tile_of(u: Unit) -> Control:
	if u == null:
		return null
	for line in _tiles.keys():
		for t in (_tiles[line] as Array):
			if _tile_unit.get(t) == u:
				return t
	return null


## 收掉某张 tile 上的「动作中」账目：杀补间 → 清三本账 → 把牌放回动作起点。
## 只有挂着动作的 tile 才需要调（没记账时调用也安全：什么都不会发生）。
func _clear_motion(t: Control, restore: bool = true) -> void:
	if t == null:
		return
	var tw = _motion_tw.get(t, null)
	if tw != null and (tw as Tween).is_valid() and (tw as Tween).is_running():
		(tw as Tween).kill()
	_motion_tw.erase(t)
	_motion.erase(t)
	if restore and _motion_base.has(t) and is_instance_valid(t):
		t.position = _motion_base[t]
	_motion_base.erase(t)


## 开始一段新的「单位牌本体」动作：先收掉同一张 tile 上没跑完的旧动作（归位，避免偏移叠加），
## 停掉补位补间，记下本次起点并登记新补间。返回这条补间，调用方只往里追加动作段。
func _begin_motion(t: Control) -> Tween:
	_clear_motion(t)
	_stop_slide(t)
	_motion[t] = true
	_motion_base[t] = t.position
	var tw := create_tween()
	_motion_tw[t] = tw
	return tw


## 动作补间收尾：只有「我还是这张 tile 当前的动作补间」才清账。
## 被 _clear_motion() kill 的旧补间不该再来收尾；即便回调已排队，也不能误清新动作的账。
func _end_motion(t: Control, tw: Tween) -> void:
	if not is_instance_valid(t):
		return
	if _motion_tw.get(t, null) != tw:
		return
	_motion_tw.erase(t)
	_motion_base.erase(t)
	_motion.erase(t)


## 攻击者朝目标方向冲前再归位。
func lunge(u: Unit, delta: Vector2, seconds: float = 0.24) -> void:
	if u == null or delta.length() < 0.5:
		return
	var t: Control = _tile_of(u)
	if t == null:
		return
	var tw := _begin_motion(t)
	var base: Vector2 = _motion_base.get(t, t.position)
	tw.tween_property(t, "position", base + delta, seconds * 0.42) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(t, "position", base, seconds * 0.58) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(func() -> void: _end_motion(t, tw))

## 受击者左右抖两下（幅度逐次衰减）。
func hit_shake(u: Unit, strength: float = 9.0, seconds: float = 0.2) -> void:
	if u == null or u.is_hq:
		return
	var t: Control = _tile_of(u)
	if t == null:
		return
	var tw := _begin_motion(t)
	var base: Vector2 = _motion_base.get(t, t.position)
	tw.tween_property(t, "position", base + Vector2(strength, -2.0), seconds * 0.25)
	tw.tween_property(t, "position", base + Vector2(-strength * 0.6, 0.0), seconds * 0.25)
	tw.tween_property(t, "position", base + Vector2(strength * 0.28, 0.0), seconds * 0.2)
	tw.tween_property(t, "position", base, seconds * 0.3)
	tw.tween_callback(func() -> void: _end_motion(t, tw))


## battle_screen 每次刷新调。签名与上一版一致，内部按「居中」重排。
func refresh(sheet: Dictionary, moves: Dictionary, attacks: Dictionary, selected: Unit) -> void:
	var v := BattleViewScript.of(sheet)
	var lines: Dictionary = v.lines()
	_line_used = v.line_used()
	_line_cap = v.line_capacity()
	_sel = selected
	_move_lanes.clear()
	_attack_set.clear()

	if selected != null:
		var mv: Array = moves.get(selected, [])
		for m in mv:
			if typeof(m) == TYPE_ARRAY and m.size() == 2:
				_move_lanes[str(m[0])] = true
		var at: Array = attacks.get(selected, [])
		for t in at:
			if t is Unit:
				_attack_set.append(t)

	for line in _layout.line_order():
		_render_line(str(line), lines, sheet)

	if _hover != null and not _unit_on_board(_hover):
		_hover = null
		unit_unhovered.emit()


func _unit_on_board(u: Unit) -> bool:
	for line in _order.keys():
		if (_order[line] as Array).has(u):
			return true
	return false


## 渲染一条线：把该线上的单位（不含 HQ）紧凑居中摆开，HQ 钉在最左。
func _render_line(line: String, sheet_lines: Dictionary, sheet: Dictionary = {}) -> void:
	var units: Array = _layout.order_of(sheet, line) if not sheet.is_empty() else _layout.ordered_units(sheet_lines, line)
	_order[line] = units
	var pool: Array = _tiles[line]
	var lane: Control = _lanes[line]

	var count := units.size()
	# 支援线是「HQ + 单位」整排居中，所以单位从第 1 张开始；前线只有单位。
	var rects: Array = _layout.row_rects(line, count)
	var off: int = 1 if _layout.is_support(line) else 0
	# 单位牌按需扩容（一条线最多扩容到该线容量）
	while pool.size() < count:
		pool.append(_make_tile(lane))

	# 座位序（下标）只用于在同一条线上稳定排序，不用于定位
	for i in range(pool.size()):
		var t: Control = pool[i]
		if i >= count:
			t.visible = false
			# 【第三十七轮】这条线变短 / tile 被回收：旧单位没播完的冲前/抖动在这里一并收掉并归位，
			# 别让隐藏的 tile 挂着动作补间，之后复用给新单位时带出偏移。
			if bool(_motion.get(t, false)) or _motion_tw.has(t):
				_clear_motion(t)
			continue
		var u: Unit = units[i]
		var ri: int = i + off
		var r: Rect2 = rects[ri] if ri < rects.size() else Rect2()
		t.visible = true
		# 只取 x：lane 自己已经摆在那条线的 y 上了，rect.y 里的行偏移不能再加一次，
		# 否则第 3 条线（我方支援）的单位会被推到棋盘下沿之外、被手牌盖住 = 「放上场看不见」。
		# 【2026-12-13】lane 现在与底带严格重合（不再向上多伸），
		# 子节点的局部 y 直接用 0 就贴在底带上沿 —— 以前要补 LANE_PAD 是因为
		# lane 上移过。这里保留 0 而不是删掉 y 分量，是为了让「对齐基准」
		# 只有一处（TILE_Y），以后调阵线内边距只改这一个常量。
		# （用户报的「卡牌单位整体偏上、和桌布背景没对齐」就是这个）。
		# 先判断「这张 tile 上一次是不是同一个单位」，再滑位 ——
		# 新上场的牌不该缓动（它是从手牌飞过来的，缓动会看起来像从隔壁挪过来）。
		var was_known: bool = _tile_unit.get(t) == u
		_tile_unit[t] = u
		_slide_to(t, Vector2(r.position.x + _tile_x_off(), TILE_Y), was_known)
		t.size = r.size
		t.custom_minimum_size = r.size
		var marks: Array = _layout.action_marks(u)
		var dim: bool = u.owner == "enemy" and not _can_act(u)
		t.call("set_unit", u, marks, dim, _skill_ready.has(u))
		# 实际攻击力（含全部加成）由 battle 算，UI 只负责显示 ——
		# 不在这里调 stat_of，是为了守住分层：board_view 不认识 Battle，
		# board_view 的 _atk_of 由 battle_screen 注入。
		if _atk_of.is_valid():
			t.set("display_attack", int(_atk_of.call(u)))
		# 部署让位提示：当前拖拽命中的插入位置两侧单位向两侧让开一点
		if not _deploy_hint.is_empty() and str(_deploy_hint.get("line", "")) == line:
			var shifts: Dictionary = _deploy_hint.get("shifts", {})
			var dx: float = float(shifts.get(u, 0.0))
			# 让位提示是「每帧跟着鼠标变」的实时偏移，必须压过补位缓动：
			# 否则正在滑动的牌会被 Tween 拉回去，出现「牌在抖」。
			# 注意 kill 之后必须把 Tween 账目一起清掉，否则 _slide_to 会以为
			# 「还有一条朝旧目标跑的补位动画」，之后再也不肯重新起滑 —— 那正是
			# 「松手后牌停在让位位置上不回去」的成因。
			_stop_slide(t)
			# 【用户报的「几个单位叠在一起」就是这个】
			# 旧写法 `t.position.x + dx` 是在**当前像素位置**上累加：
			# 拖拽期间每次 _refresh（鼠标每移一像素就刷一次）都再加一次 dx，
			# 单位被一路往右推、最后互相压住，松手后也不会自己回来。
			# 必须从**目标格位**重算（r.position.x + 居中偏移 + dx），
			# 这样重复调用是幂等的，鼠标停下就不再漂移。
			t.position = Vector2(r.position.x + _tile_x_off() + dx, TILE_Y)
		t.set("selected", u == _sel)
		if _attack_set.has(u):
			t.set("danger", true)
		else:
			t.set("danger", false)

	# HQ：单独钉在支援线最左
	# 【为什么 HQ 必须独占一个 tile，不能借用 pool[count]】
	# 旧写法让 HQ 占用「单位池的第 count 号节点」。单位数每变一次，同一个节点的
	# 身份就在「第 i 个单位」和「总部」之间翻转一次：
	#   · 它当 HQ 时，HQ 分支直接写 position，不经过 _slide_to；
	#   · 它再当回单位时，_slide_target 里还留着上一次单位身份的旧 x，
	#     于是 _slide_to 认为「已经在去那儿的路上」直接 return，牌永久停在原处。
	# 实测帧 777→790：`pool[1]` 先以 HQ 身份被摆在 x=516，随后变回单位 a011，
	# 目标 x 已是 720，但 tween 数为 0、位置一直停在 516 —— 压住左边的 a039 44px。
	var hq := _hq_of_line(sheet_lines, line)
	var ht: Control = _hq_tiles.get(line, null)
	if hq == null:
		# 这条线没有总部（前线永远没有）：把上一次残留的 HQ 牌收起来。
		if ht != null and is_instance_valid(ht):
			ht.visible = false
	else:
		if ht == null or not is_instance_valid(ht):
			ht = _make_tile(lane)
			_hq_tiles[line] = ht
		var hr: Rect2 = _layout.hq_rect(line, count)
		ht.visible = true
		ht.position = Vector2(hr.position.x + _tile_x_off(), TILE_Y)
		ht.size = hr.size
		ht.custom_minimum_size = hr.size
		ht.call("set_unit", hq, [], false)
		if _atk_of.is_valid():
			ht.set("display_attack", int(_atk_of.call(hq)))
		ht.set("selected", false)
		ht.set("danger", _attack_set.has(hq))


func _hq_of_line(sheet_lines: Dictionary, line: String) -> Unit:
	if line != "player_support" and line != "enemy_support":
		return null
	var arr = sheet_lines.get(line, [])
	if typeof(arr) != TYPE_ARRAY or arr.is_empty():
		return null
	var u = arr[0]
	if u is Unit and u.is_hq:
		return u
	return null


func _make_tile(parent: Control) -> Control:
	var t: Control = load("res://src/ui/unit_tile.gd").new()
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(t)
	return t


## 单位「还能不能做任意行动」——KARDS 的黄/灰就是这一条。
func _can_act(u: Unit) -> bool:
	if u == null or u.is_hq:
		return false
	return u.can_move() or u.can_attack()


# ================================================================ 命中与输入

## 某个**全局**坐标落在哪条线 / 哪个单位上（拖拽落点判定用）。
func pick_at(global_pos: Vector2) -> Dictionary:
	for line in _layout.line_order():
		var lane: Control = _lanes[str(line)]
		var local: Vector2 = global_pos - lane.global_position
		if local.x < 0.0 or local.y < 0.0 or local.x > lane.size.x or local.y > lane.size.y:
			continue
		var pool: Array = _tiles[str(line)]
		for i in range(pool.size()):
			var t: Control = pool[i]
			if not t.visible:
				continue
			if Rect2(t.position, t.size).has_point(local):
				return {"line": str(line), "unit": t.get("unit")}
		# 总部已从单位池里拆出来（见 _render_line 的 HQ 分支），这里要单独再查一次，
		# 否则总部那张牌会变成「看得见但点不到」。
		var ht = _hq_tiles.get(str(line), null)
		if ht != null and is_instance_valid(ht) and (ht as Control).visible:
			if Rect2((ht as Control).position, (ht as Control).size).has_point(local):
				return {"line": str(line), "unit": (ht as Control).get("unit")}
		return {"line": str(line), "unit": null}
	return {"line": "", "unit": null}


## 全局坐标落在该线第几个「显示位置」（0 = 最左）。
## 依据中心点比较：新卡会插到第一个中心点在自己右边的单位之前。
## 用 row_rects（HQ + 单位整排居中）的真实矩形，所以和场上看到的顺序完全一致。
func drop_index(global_pos: Vector2, line: String) -> int:
	if not _lanes.has(line):
		return -1
	var lane: Control = _lanes[line]
	var local: Vector2 = global_pos - lane.global_position
	var units: Array = []
	for u in _ordered_tiles(line):
		if u is Unit and not u.is_hq:
			units.append(u)
	var rects: Array = _layout.centered_rects(line, units.size())
	var support: bool = _layout.is_support(line)
	for i in range(units.size()):
		var r: Rect2 = rects[i]
		var center_x: float = r.position.x + r.size.x * 0.5
		if local.x < center_x:
			return i
	return units.size()


## 部署预览：全局坐标在 line 上对应「插入位置 i」与让位矩形表。
## 返回 {"index": int, "rects": [Rect2...]}（rects 与当前线内单位一一对应，
## 部署后第 i 张会右移 —— UI 用它画「让位」提示）。非支援线返回空字典。
func drop_preview(global_pos: Vector2, line: String) -> Dictionary:
	if not _lanes.has(line):
		return {}
	# 满员线不给让位预览：让位动画会诱导玩家以为「这儿能塞进去」，
	# 而 core 其实会拒。直接空字典 = 不画任何位移，与「非法落点」一致。
	if line_is_full(line):
		return {}
	var units: Array = []
	for u in _ordered_tiles(line):
		if u is Unit and not u.is_hq:
			units.append(u)
	var idx: int = drop_index(global_pos, line)
	if idx < 0:
		idx = units.size()
	# 部署后每个单位的最终位置：前 idx 个不动，第 idx 个起的右移一格。
	var rects: Array = _layout.centered_rects(line, units.size() + 1)
	var out: Array = []
	for i in range(units.size()):
		out.append({"unit": units[i], "rect": rects[i if i < idx else i + 1]})
	return {"index": idx, "rects": out}


func _ordered_tiles(line: String) -> Array:
	var arr: Array = []
	for u in _tiles.get(line, []):
		if u is Control and u.visible and u.get("unit") is Unit:
			arr.append(u.get("unit"))
	return arr


## 唯一一条输入路径：左右键共用。区别只有「松手时派发给哪个语义」。
func _on_lane_input(event: InputEvent, line: String) -> void:
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _press_unit != null:
			if not _dragging and (mm.global_position - _press_pos).length() > DRAG_THRESHOLD:
				_dragging = true
				drag_started.emit(_press_unit, mm.global_position, _press_button)
			if _dragging:
				drag_moved.emit(mm.global_position, _press_button)
			return
		# 没按下时只做悬停探测（悬停不再弹介绍，仅用于清浮层）
		var hit := pick_at(mm.global_position)
		var hu = hit.get("unit")
		if hu is Unit and hu != _hover:
			_hover = hu
			unit_hovered.emit(hu)
		elif not (hu is Unit) and _hover != null:
			_hover = null
			unit_unhovered.emit()
		return

	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if mb.button_index != MOUSE_BUTTON_LEFT and mb.button_index != MOUSE_BUTTON_RIGHT:
		return
	var hit := _pick_local(line, mb.position)

	if mb.pressed:
		# 按下只记录，不立刻派发 —— 拖不起来就是因为按下即触发。
		_press_pos = mb.global_position
		_dragging = false
		_press_unit = hit if hit is Unit else null
		_press_line = line
		_press_button = mb.button_index
		accept_event()
		return

	# 抬起：_process 的轮询可能已经处理过（拖到线外松手），避免重复派发
	if _press_unit == null and _press_button != mb.button_index:
		accept_event()
		return
	var was_drag := _dragging
	var pu := _press_unit
	var pl := _press_line
	var btn := _press_button
	var gp := mb.global_position
	_press_unit = null
	_press_line = ""
	_press_button = 0
	_dragging = false

	if was_drag:
		drag_released.emit(gp, btn)
		accept_event()
		return
	# 没拖动 = 点击：左键选中/落点，右键看详情
	if btn == MOUSE_BUTTON_RIGHT:
		if pu != null:
			unit_right_clicked.emit(pu)
	else:
		if pu != null:
			unit_clicked.emit(pu)
		else:
			lane_clicked.emit(pl)
	accept_event()


## 在指定线内用局部坐标反查单位。
func _pick_local(line: String, local: Vector2) -> Unit:
	var pool: Array = _tiles.get(line, [])
	for i in range(pool.size()):
		var t: Control = pool[i]
		if not t.visible:
			continue
		if Rect2(t.position, t.size).has_point(local):
			var u = t.get("unit")
			return u if u is Unit else null
	# 【总部必须单独查一次】HQ 已经从单位池里拆出来了（_hq_tiles 独立持有），
	# 只查 _tiles 的话，鼠标**按下**在总部上永远命中不到 ——
	# pick_at() 早就补了这一段（所以拖拽/落点能认总部），但按下的命中判定漏了，
	# 结果就是：右键点总部放招牌技能完全没反应（用户报的「有些角色技能不能释放」），
	# 左键点总部也选不中、看不到总部详情。
	var ht = _hq_tiles.get(line, null)
	if ht != null and is_instance_valid(ht) and (ht as Control).visible:
		if Rect2((ht as Control).position, (ht as Control).size).has_point(local):
			var hu = (ht as Control).get("unit")
			return hu if hu is Unit else null
	return null


func _on_lane_enter(_line: String) -> void:
	pass


func _on_lane_exit() -> void:
	if _hover != null:
		_hover = null
		unit_unhovered.emit()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			blank_clicked.emit()


## 松手可能发生在整条线之外（拖到敌方线上、拖到窗口外、拖出窗口），
## Control 的 gui_input 收不到那种抬起事件，所以这里按按钮状态轮询兜底。
func _process(_delta: float) -> void:
	if _press_unit == null:
		return
	if Input.is_mouse_button_pressed(_press_button):
		return
	var gp := get_global_mouse_position() if is_inside_tree() else _press_pos
	var was_drag := _dragging
	var pu := _press_unit
	var pl := _press_line
	var btn := _press_button
	_press_unit = null
	_press_line = ""
	_press_button = 0
	_dragging = false
	if was_drag:
		drag_released.emit(gp, btn)
	elif btn == MOUSE_BUTTON_RIGHT:
		if pu != null:
			unit_right_clicked.emit(pu)
	else:
		if pu != null:
			unit_clicked.emit(pu)
		else:
			lane_clicked.emit(pl)


## 当前正在拖的单位（没有就是 null）。
func dragging_unit() -> Unit:
	return _press_unit if _dragging else null


## 当前按下的是哪条线（落点提示用）。
func pressed_line() -> String:
	return _press_line


func is_dragging() -> bool:
	return _dragging


## 拖拽结束（由 battle_screen 调，清掉内部拖拽态）。
func end_drag() -> void:
	_press_unit = null
	_dragging = false


# ================================================================ 坐标（演出层用）

## 某格中心的**全局**坐标。格子不再显示，但演出层仍需要一个稳定的锚点，
## 所以这里返回「居中排布后该座位序号上的位置」，找不到就用逻辑格中心。
func cell_center(line: String, index: int) -> Vector2:
	var lane: Control = _lanes.get(line, null)
	# 注意：cell_rect 返回的是「棋盘坐标系」（y 已经含线序偏移），
	# 而每条 lane 自己就已经摆在了那一行的 y 上。所以这里只用 x，y 用 0，
	# 否则线序偏移会被加两次（第 3 条线直接跑到棋盘外面）。
	var r: Rect2 = _layout.cell_rect(line, index)
	var local := Vector2(r.position.x, 0.0) + r.size * 0.5
	if lane == null:
		return global_position + Vector2(LANE_LABEL_W, 0.0) + local
	return lane.global_position + local


## 某个单位在棋盘上的全局中心（按当前居中位置算）；找不到返回 Vector2.ZERO。
func unit_center(unit: Unit, lines: Dictionary) -> Vector2:
	if unit == null:
		return Vector2.ZERO
	for line in _layout.line_order():
		var arr: Array = _order.get(str(line), [])
		var i := arr.find(unit)
		if i == -1:
			continue
		var pool: Array = _tiles[str(line)]
		if i < pool.size():
			var t: Control = pool[i]
			if t.visible:
				return t.global_position + t.size * 0.5
		# 兜底分支也要和 _render_line 用同一套换算：row_rects 的 x 要补 _tile_x_off()，
		# y 只用 TILE_Y（行偏移已经在 lane 的位置里）。支援线 HQ 占第 0 位，要 +1。
		var lane: Control = _lanes.get(str(line), null)
		if lane == null:
			return Vector2.ZERO
		var off: int = 1 if _layout.is_support(str(line)) else 0
		var rects: Array = _layout.row_rects(str(line), arr.size())
		var ri: int = i + off
		if ri < rects.size():
			var rr: Rect2 = rects[ri]
			return lane.global_position + Vector2(rr.position.x + _tile_x_off(), TILE_Y) + rr.size * 0.5
	return Vector2.ZERO


## 【按快照算】某个单位将会出现的全局中心，**不依赖 _order 是否已刷新**。
##
## 为什么必须有这个：battle_screen 的顺序是「拍 before → core 改数据 → 拍 after →
## 播动画 → 最后才 _refresh()」。播动画那一刻 board_view 还没渲染过新单位，
## `_order` 里没有它，`unit_center()` 只能返回 ZERO —— 调用方兜底成 (640,400)，
## 那个点正好落在**我方支援线（总部那一行）**上，于是「部署特效全在我方总部上炸」。
## 这里改用 after 快照的 `order` 表 + 纯布局公式算坐标，与渲染无关。
##
## 支援线第 0 张恒为 HQ（与 _render_line 的 off 口径一致），所以要 +1 跳过它。
func unit_center_sheet(sheet: Dictionary, unit: Unit) -> Vector2:
	if unit == null:
		return Vector2.ZERO
	for line in _layout.line_order():
		var line_s := str(line)
		var arr: Array = _layout.order_of(sheet, line_s)
		var i := arr.find(unit)
		if i == -1:
			continue
		var lane: Control = _lanes.get(line_s, null)
		if lane == null:
			return Vector2.ZERO
		# 支援线：HQ 占第 0 位，单位从第 1 位开始（与 _render_line 一致）
		var off: int = 1 if _layout.is_support(line_s) else 0
		var rects: Array = _layout.row_rects(line_s, arr.size())
		var ri: int = i + off
		if ri >= rects.size():
			return Vector2.ZERO
		var r: Rect2 = rects[ri]
		return lane.global_position + Vector2(r.position.x + _tile_x_off(), TILE_Y) + r.size * 0.5
	return Vector2.ZERO


## HQ 的全局中心。
## 【必须和 _render_line 的 HQ 分支用同一套换算】
## hq_rect() 返回的是**棋盘坐标系**：x 从 0 起（没含居中偏移 _tile_x_off()），
## y 里已经含了「线序 × 行高」的行偏移（2 号线的 y 就是 336）。
## 而 lane 自己已经摆在那一行的 y 上了（与底带严格重合）。
## 所以这里：x 要补 _tile_x_off()，y 只能用 TILE_Y —— 否则
##   · x 少 312px → 总部技能特效落在整排左边一截（看起来「打到桌面空白处」）；
##   · y 再加一次 336 → 落到 y≈724，直接飞出牌桌下沿。
## 用户报的「你的攻击特效……」里，总部技能这一路就是这个原因。
func hq_center(line: String) -> Vector2:
	var lane: Control = _lanes.get(line, null)
	if lane == null:
		return Vector2.ZERO
	var arr: Array = _order.get(line, [])
	var r: Rect2 = _layout.hq_rect(line, arr.size())
	return lane.global_position + Vector2(r.position.x + _tile_x_off(), TILE_Y) + r.size * 0.5


## 落点反馈：拖拽时把可落的那条线高亮起来。
func set_drop_hint(line: String) -> void:
	for l in _bands.keys():
		var b: PanelContainer = _bands[l]
		b.add_theme_stylebox_override("panel", _band_style(str(l), str(l) == line))


func flash_cell(line: String, index: int, seconds: float = 0.25) -> void:
	pass
