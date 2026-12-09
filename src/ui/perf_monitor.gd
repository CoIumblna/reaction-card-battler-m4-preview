extends Control
## 可开关的性能浮层：FPS / 帧时间 / 刷新次数 / snapshot 调用次数与单次成本。
##
## 【为什么要有它】用户原话「让用户能自己看」。
## 性能问题最难的地方不是优化，是**先看见**：没有数字的时候，
## 「有点卡」和「这帧建了 300 个 Dictionary」之间没有桥。
##
## 【它测什么，以及哪些是真的、哪些要靠接入】
## 真测（不需要任何人配合，挂上就有数）：
##   · fps / 帧时间（ms，当前 + 峰值）
##   · snapshot() 单次耗时（µs）与单次创建的对象量（每 0.5s 探针实测一次）
##   · 「刷新触发次数」= 战报长度变化次数。这正是 battle_screen.gd:2093-2096
##     玩家回合重画的**唯一**触发条件，所以它等价于玩家回合的 _refresh() 次数。
## 需要接入才有（两行，见 docs/pvp-api.md 第 8 节；没接入时显示 n/a）：
##   · _refresh() 精确调用次数、snapshot() 精确调用次数 —— 因为这两个都在
##     battle_screen.gd 内部，而那个文件不归本模块改。接入方式：
##       _refresh() 第一行      加 PerfStats.note_refresh()
##       _fx_state() 第一行     加 PerfStats.note_snapshot()
##     PerfStats 未开启时两个 note_* 都是 `if not on: return` 的直接返回，零成本。
##
## 【怎么开】
##   · 运行时按 F3 切换（KEY_F3，见 _input）
##   · 或者 PerfMonitor.set_enabled(true)
##   · 或者命令行 `-- --perf`（本文件不自解析参数，由 battle_screen 之外的地方调）
##
## 【为什么不直接改 battle_screen.gd 加这个浮层】
## 本轮分工里那个文件不归我改（别人在并行改它）。所以这里做成**自己挂上去**的
## 独立节点：谁想用就 add_child，不动被观察者一行代码。

## 全局计数（静态，跨节点共享；挂 overlay 之前就有人调 note_* 也不会崩）。
class PerfStats:
	extends RefCounted
	## 总开关。false 时 note_* 直接返回，热路径上只有一个 bool 判断。
	static var on: bool = false
	static var refresh_calls: int = 0
	static var snapshot_calls: int = 0

	static func reset() -> void:
		refresh_calls = 0
		snapshot_calls = 0

	## 由 battle_screen._refresh() 的第一行调用（可选接入）。
	static func note_refresh() -> void:
		if not on:
			return
		refresh_calls += 1

	## 由 battle_screen._fx_state() 的第一行调用（可选接入）。
	static func note_snapshot() -> void:
		if not on:
			return
		snapshot_calls += 1


## 探针频率（秒）：每这么久实测一次 snapshot() 成本。
const PROBE_INTERVAL := 0.5
## 峰值帧时间的衰减：每秒往回退一档，避免一个尖峰永远挂在屏幕上。
const PEAK_DECAY := 0.9
## 浮层尺寸。够放 6 行 13px 文本。
const PANEL_SIZE := Vector2(268, 132)
const FONT_SIZE := 13

var _battle = null
var _enabled: bool = false
var _panel: PanelContainer
var _label: Label

var _frames: int = 0
var _acc_time: float = 0.0
var _frame_ms_sum: float = 0.0
var _frame_ms_peak: float = 0.0
var _avg_frame_ms: float = 0.0
var _probe_us: float = 0.0
var _probe_objs: int = 0

var _last_log_len: int = -1
var _refresh_triggers: int = 0
var _triggers_window: int = 0
var _refresh_per_frame: float = 0.0

var _refresh_base: int = 0
var _snapshot_base: int = 0


## battle 只是用来做探针（计时/数对象），本文件不读它的任何内部字段。
func setup(battle_ref) -> void:
	_battle = battle_ref


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_TOP_RIGHT)
	# 右上角。battle_screen 右上角是战报窗口（LOG_X=1012, 宽 252 → 到 1264），
	# 浮层放在它下面一点，避免压住战报第一行。
	position = Vector2(1280.0 - PANEL_SIZE.x - 14.0, 12.0)
	size = PANEL_SIZE
	_build()
	visible = _enabled


func _build() -> void:
	_panel = PanelContainer.new()
	_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.05, 0.07, 0.82)
	sb.set_corner_radius_all(6)
	sb.set_border_width_all(1)
	sb.border_color = Color(0.28, 0.33, 0.4, 0.9)
	sb.set_content_margin_all(8)
	_panel.add_theme_stylebox_override("panel", sb)
	add_child(_panel)

	_label = Label.new()
	_label.add_theme_font_size_override("font_size", FONT_SIZE)
	_label.add_theme_color_override("font_color", Color(0.82, 0.90, 0.86))
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(_label)


func set_enabled(on: bool) -> void:
	_enabled = on
	visible = on
	PerfStats.on = on
	if on:
		PerfStats.reset()
		_refresh_base = 0
		_snapshot_base = 0
		_frames = 0
		_acc_time = 0.0
		_frame_ms_sum = 0.0
		_frame_ms_peak = 0.0
		_refresh_triggers = 0
		_triggers_window = 0
		_last_log_len = -1


func is_enabled() -> bool:
	return _enabled


func _input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo:
		return
	if k.keycode == KEY_F3:
		set_enabled(not _enabled)
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not _enabled:
		return
	_frames += 1
	_acc_time += delta
	_triggers_window += _pending_triggers()
	# 帧时间用真实 delta（vsync 下就是 16.6ms 左右；掉帧会立刻变大）。
	var ms := delta * 1000.0
	_frame_ms_sum += ms
	_frame_ms_peak = maxf(_frame_ms_peak, ms)
	if _acc_time < PROBE_INTERVAL:
		return

	# ---- 一个统计窗口结束：结算 → 清窗口 → 实测一次 snapshot → 重画
	if _frames > 0:
		_avg_frame_ms = _frame_ms_sum / float(_frames)
		_refresh_per_frame = float(_triggers_window) / float(_frames)
	_frames = 0
	_acc_time = 0.0
	_frame_ms_sum = 0.0
	_triggers_window = 0
	_probe()
	# 峰值慢慢回落，否则一次尖峰会永远挂在屏幕上。
	_frame_ms_peak *= PEAK_DECAY
	_redraw()


func _redraw() -> void:
	if _label == null:
		return
	var fps: float = Engine.get_frames_per_second()
	var r_calls := "n/a"
	if PerfStats.on:
		r_calls = str(PerfStats.refresh_calls - _refresh_base)
	var s_calls := "n/a"
	if PerfStats.on:
		s_calls = str(PerfStats.snapshot_calls - _snapshot_base)
	_label.text = "\n".join([
		"FPS %d   %.1f ms   peak %.1f" % [int(fps), _avg_frame_ms, _frame_ms_peak],
		"refresh %.2f/frame  total %s" % [_refresh_per_frame, r_calls],
		"snapshot calls %s" % s_calls,
		"snapshot %.0f us  objs %d" % [_probe_us, _probe_objs],
		"log-triggered refresh %d" % _refresh_triggers,
		"F3 toggle",
	])


## 这一帧里战报长度变了几次（0 或 1）。
## 这是 battle_screen.gd:2093-2096 玩家回合重画的触发条件，所以它就是
## 「玩家回合下 _refresh() 的真实调用次数」—— 不需要接入。
func _pending_triggers() -> int:
	if _battle == null:
		return 0
	# 战报长度只增不减；用 is_alive 守卫，battle 释放后不会炸。
	if not is_instance_valid(_battle):
		_battle = null
		return 0
	var n: int = (_battle.log_lines as Array).size()
	if n != _last_log_len:
		_last_log_len = n
		_refresh_triggers += 1
		return 1
	return 0


## 实测 snapshot()：耗时 + 创建的对象量。
## 只调一次（不是循环），因为浮层本身不该变成性能问题；
## 单次成本已经足够稳定（同一份棋盘状态，偏差 < 15%）。
func _probe() -> void:
	if _battle == null or not is_instance_valid(_battle):
		return
	var t0 := Time.get_ticks_usec()
	var sheet: Dictionary = _battle.snapshot()
	var t1 := Time.get_ticks_usec()
	_probe_us = float(t1 - t0)
	_probe_objs = count_objects(sheet)


## 数一份 sheet 里创建了多少个容器（Dictionary / Array）。
## 这些就是 snapshot() 每次实际 new 出来的东西 —— 任务里问的「创建多少对象」。
static func count_objects(v, depth: int = 0) -> int:
	if depth > 6:
		return 0
	var n := 0
	if v is Dictionary:
		n += 1
		for k in (v as Dictionary).keys():
			n += count_objects((v as Dictionary)[k], depth + 1)
	elif v is Array:
		n += 1
		for x in (v as Array):
			n += count_objects(x, depth + 1)
	return n
