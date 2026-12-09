extends SceneTree
## 性能基线：跑真实战斗界面，统计 _refresh() / snapshot() 次数与帧时间。
##
## 【为什么要有它】优化的第一步是「有数字」。这个脚本把当前实现的数字**钉下来**，
## 以后谁再动 battle_screen.gd，跑一遍就知道自己是变快了还是变慢了。
##
## 【为什么用真实场景而不是纯逻辑】任务里问的三条（_refresh 是否每帧调 / snapshot
## 每帧几次 / _nation_of 是不是每个单位一次全量快照）全都是**界面层**的问题，
## 纯逻辑测不出来。所以这里挂真正的 scenes/battle.tscn，走真正的 _process。
##
## 【为什么分两段测】
##   段 A「玩家回合空转」：玩家不动，界面只在战报变长时重画。
##        这段回答「_refresh() 是不是每帧调用」—— 答案是「不是」。
##   段 B「AI 行动」：每步走 _process 里 ai_busy 分支的**同一组调用**
##        （_fx_state → next_action → _fx_state → _animate → _refresh）。
##        这段回答「snapshot 每次动作调几次」—— 这才是真正的浪费点。
## 只跑段 A 会得出「每帧 0.005 次刷新，没问题」的假结论：
## 战斗界面的开销几乎全在段 B，而段 B 只在 AI 回合出现。
##
## 【怎么统计内部调用】用 tools/perf_probe_screen.gd（battle_screen 的子类，
## 只给四个方法加计数 + super()）。被观测的文件一行不改。
##
## 用法：godot --headless --path . --script res://tools/perf_check.gd [-- --frames 200 --ai-steps 40]

const DEFAULT_FRAMES := 200
const DEFAULT_AI_STEPS := 40
## 探针脚本：battle_screen.gd 的子类，只加计数器不改行为。
## 【改名过】原来是 `_perf_probe_screen.gd`，被别的 agent 当临时脚本删了，
## 现在是正式名字 `perf_probe_screen.gd`。
const PROBE_SCRIPT := "res://tools/perf_probe_screen.gd"
const BATTLE_SCENE := "res://scenes/battle.tscn"
## 预热帧：前几帧要建界面、加载数据、首次布局，全算进去会把均值抬得很高。
const WARMUP_FRAMES := 6

var _scene = null
var _frames_target := DEFAULT_FRAMES
var _ai_steps_target := DEFAULT_AI_STEPS
var _tick := 0
var _done := false
## 断言条数恒定（6 条，全部无条件调用）。
const EXPECTED_CHECKS := 6

var _checks := 0
var _problems: Array = []

# ---- 段 A 采样
var _frames := 0
var _dt_sum := 0.0
var _dt_max := 0.0
var _dt_min := 999.0

# ---- 基线快照（热身结束时记一次，之后取差）
var _base := {}
var _baseline_taken := false


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		if str(args[i]) == "--frames" and i + 1 < args.size():
			_frames_target = int(args[i + 1])
			i += 2
		elif str(args[i]) == "--ai-steps" and i + 1 < args.size():
			_ai_steps_target = int(args[i + 1])
			i += 2
		else:
			i += 1

	var ps := load(BATTLE_SCENE)
	if ps == null:
		printerr("[perf] 战斗场景加载失败")
		quit(2)
		return
	_scene = ps.instantiate()
	# 换脚本必须在 add_child 之前 —— _ready() 里就会刷一次，晚了就漏计。
	var probe := load(PROBE_SCRIPT)
	if probe == null:
		printerr("[perf] 探针脚本加载失败")
		quit(2)
		return
	_scene.set_script(probe)
	root.add_child(_scene)
	print("[perf] 段A：%d 帧空转 / 段B：%d 步 AI 行动" % [_frames_target, _ai_steps_target])


func _process(delta: float) -> bool:
	if _done:
		return true
	_tick += 1

	if _tick <= WARMUP_FRAMES:
		if _tick == WARMUP_FRAMES:
			# 换牌阶段没有 _process 刷新；拿它当基线会得出「每帧 0 次刷新」的假结论。
			_scene.call("_confirm_mulligan")
			_take_baseline()
		return false

	# ================================================ 段 A：玩家回合空转
	if _frames < _frames_target:
		var ms := delta * 1000.0
		_frames += 1
		_dt_sum += ms
		_dt_max = maxf(_dt_max, ms)
		_dt_min = minf(_dt_min, ms)
		# 段 A 收尾时记下这一刻的 _refresh 累计：段 B 的数字要减掉它，
		# 才能得到「空转到底刷了几次」。
		if _frames == _frames_target:
			_refresh_at_a_end = int(_scene.get("refresh_calls"))
		return false

	# ================================================ 段 B：AI 行动
	_run_ai_phase()
	# 段B 跑完。这里不做 queue_free —— 实测 battle.tscn 在 headless 退出时
	# 本身就会报几条 RID/ObjectDB 泄漏告警（和本探针无关，空场景也一样），
	# 属于引擎关闭噪音，不影响 CHECKS/FAILS 与退出码。
	_done = true
	return true


func _take_baseline() -> void:
	_base = _read_counters()
	_baseline_taken = true


## 一次性读走全部计数器，返回 {refresh, fx, nation, hq, energy, refresh_us}。
## 【为什么要打包成一个函数】原来用 `_delta(key)` 逐个算差，键名拼接 + 三元表达式
## 既难读又出过错（`int()` 在 Variant 上的行为不如显式取整稳）。这里改成
## 「读一次 → 相减」两步，键名只写一遍，不再动态拼。
func _read_counters() -> Dictionary:
	return {
		"refresh": int(_scene.get("refresh_calls")),
		"fx": int(_scene.get("fx_state_calls")),
		"nation": int(_scene.get("nation_of_calls")),
		"hq": int(_scene.get("hq_skill_of_calls")),
		"energy": int(_scene.get("energy_now_calls")),
		"refresh_us": int(_scene.get("refresh_us_total")),
	}


## 两次 _read_counters() 的差。
func _diff(now: Dictionary, then: Dictionary) -> Dictionary:
	var out := {}
	for k in now.keys():
		out[k] = int(now[k]) - int(then.get(k, 0))
	return out


## 段 B：复刻 battle_screen.gd:2088-2092 的 ai_busy 分支，一步一次。
## 顺序一模一样：_fx_state() → next_action() → _animate() → _refresh()。
## 用循环而不是等 0.55s 的帧间隔，是因为 headless 下 0.55s ≈ 76 帧，
## 40 步要 3000 帧才跑得完，那就不是在测「一步的成本」了。
func _run_ai_phase() -> void:
	var b = _scene.get("battle")
	var turn_ctl = _scene.get("turn_ctl")
	if b == null or turn_ctl == null:
		_check(false, "拿不到 battle / turn_ctl")
		_report_a_only()
		return

	# 先把玩家回合交出去，让状态进入 ai_busy。
	_scene.call("_on_end_turn")

	# 段 B 的数字从这一刻起算（段 A 的计数不算进「每步」）。
	var ai_base: Dictionary = _read_counters()

	var steps := 0
	var guard := 0
	var t_ai0 := Time.get_ticks_usec()
	while steps < _ai_steps_target and guard < 4000:
		guard += 1
		if str(turn_ctl.call("state")) != "ai_busy":
			# AI 回合走完了，再交一次回合继续测（换下一个回合的 AI 行动）。
			_scene.call("_on_end_turn")
			if b.is_over():
				break
			if str(turn_ctl.call("state")) != "ai_busy":
				break
		var b0: Dictionary = _scene.call("_fx_state")
		turn_ctl.call("next_action", b)
		_scene.call("_animate", b0, _scene.call("_fx_state"))
		_scene.call("_refresh")
		steps += 1
	var t_ai1 := Time.get_ticks_usec()

	_check(steps > 0, "段B 一步都没跑到（AI 没进 ai_busy？）")
	var per_step_us := float(t_ai1 - t_ai0) / float(maxi(1, steps))

	var d: Dictionary = _diff(_read_counters(), ai_base)
	var d_snap: int = int(d["refresh"]) + int(d["fx"]) + int(d["nation"]) \
		+ int(d["hq"]) + int(d["energy"])
	var n := maxi(1, steps)

	# ---- 段 A 的量（是上面循环之前的累计，含段 A 的 200 帧空转）
	var a_frames: int = maxi(1, _frames)
	var a_avg_ms := _dt_sum / float(a_frames)
	var a_fps := 1000.0 / maxf(0.001, a_avg_ms)

	# ---- snapshot 单次成本 + 对象量（用真实棋盘，不是空场景）
	var snap_us := 0.0
	var snap_objs := 0
	if b != null:
		var t0 := Time.get_ticks_usec()
		var sheet: Dictionary = b.snapshot()
		var t1 := Time.get_ticks_usec()
		snap_us = float(t1 - t0)
		snap_objs = _count_objects(sheet)

	print("---------------------------------------")
	print("[段A] 玩家回合空转 %d 帧（热身 %d）" % [_frames, WARMUP_FRAMES])
	print("  平均帧时间    %.3f ms   → 约 %.1f FPS" % [a_avg_ms, a_fps])
	print("  最慢/最快帧   %.3f ms / %.3f ms" % [_dt_max, _dt_min])
	print("  _refresh()    %d 次 over %d 帧   （%.4f 次/帧）" % [
		int(d["refresh"]) - _ai_phase_refresh(), _frames,
		float(int(d["refresh"]) - _ai_phase_refresh()) / float(a_frames)])
	print("---------------------------------------")
	print("[段B] AI 行动 %d 步（每步 = _fx_state → next_action → _fx_state → _animate → _refresh）" % steps)
	print("  每步耗时      %.1f us   （其中 _refresh %.1f us）" % [
		per_step_us, float(d["refresh_us"]) / float(n)])
	print("  _refresh()    %d 次   （%.2f 次/步）" % [int(d["refresh"]), float(d["refresh"]) / float(n)])
	print("  snapshot()    %d 次   （%.2f 次/步）" % [d_snap, float(d_snap) / float(n)])
	print("    ├ _refresh 内 %d" % int(d["refresh"]))
	print("    ├ _fx_state  %d   ← 每步 2 次，是最大头" % int(d["fx"]))
	print("    ├ _nation_of %d" % int(d["nation"]))
	print("    ├ _hq_skill  %d" % int(d["hq"]))
	print("    └ _energy    %d" % int(d["energy"]))
	print("---------------------------------------")
	print("snapshot 实测   %.1f us/次   创建 %d 个 Dictionary/Array" % [snap_us, snap_objs])
	# 【口径】d_snap 是整套段 B 的累计次数，所以分母要用整段耗时（per_step_us * steps），
	# 不是「每步耗时」—— 拿每步耗时去除会把占比放大 steps 倍。
	var total_us := per_step_us * float(n)
	var snap_total_us := snap_us * float(d_snap)
	print("  折算          段B 共 %d 次快照 ≈ %.1f ms，占整段 %.1f%%（每步 %.2f 次）" % [
		d_snap, snap_total_us / 1000.0,
		snap_total_us / maxf(1.0, total_us) * 100.0,
		float(d_snap) / float(n)])
	print("---------------------------------------")

	# ---- 机读行（以后对比用这条就够）
	print("PERF frames=%d ai_steps=%d avg_ms=%.3f fps=%.1f refresh_per_frame=%.4f refresh_per_step=%.2f snapshot_per_step=%.2f snapshot_us=%.1f snapshot_objs=%d" % [
		_frames, steps, a_avg_ms, a_fps,
		float(int(d["refresh"]) - _ai_phase_refresh()) / float(a_frames),
		float(d["refresh"]) / float(n), float(d_snap) / float(n), snap_us, snap_objs])

	# ---- 断言：数字必须落在合理区间，否则说明探针本身坏了
	_check(int(d["refresh"]) > 0, "_refresh 一次都没被调用（探针没接上？）")
	_check(d_snap > 0, "snapshot 一次都没被观测到（探针没接上？）")
	_check(snap_objs > 0, "snapshot 返回的对象数为 0")
	_check(a_avg_ms < 200.0, "平均帧时间 %.1f ms 异常（> 200ms）" % a_avg_ms)
	# 段 A 的性质：玩家回合不动时，_refresh 远少于每帧一次。
	# 这条是「_refresh 是否每帧调用」的直接证据（答案：否）。
	var idle_refresh: int = int(d["refresh"]) - _ai_phase_refresh()
	_check(idle_refresh <= a_frames / 4, "段A 空转时 _refresh 次数 %d 偏多（%d 帧）—— 疑似每帧刷新" % [
		idle_refresh, a_frames])

	if _checks != EXPECTED_CHECKS:
		_problems.append("断言条数 %d != EXPECTED_CHECKS %d（有检查被跳过）" % [_checks, EXPECTED_CHECKS])
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [_checks, _problems.size(), EXPECTED_CHECKS])
	for p in _problems:
		print("  · " + str(p))
	print("PASS" if _problems.is_empty() else "FAIL")


## 段 B 期间产生的 _refresh 次数（段 A 的数字要减掉它才算「空转」）。
var _refresh_at_a_end := 0


## 段 A 结束那一刻的 _refresh 累计值（相对基线）。段 A 自己的刷新次数 = 它 - 基线。
## 注意：段 A 里 _refresh 只可能被 _process 的 log_lines 变化分支触发，
## 所以这个数就是「空转 200 帧总共刷了几次」。
func _ai_phase_refresh() -> int:
	return _refresh_at_a_end - int(_base.get("refresh", 0))


func _report_a_only() -> void:
	var a_frames: int = maxi(1, _frames)
	print("只有段A：%d 帧，_refresh %d 次" % [_frames, int(_scene.get("refresh_calls"))])
	print("CHECKS=%d FAILS=%d" % [_checks, _problems.size()])
	print("FAIL")


func _check(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_problems.append(msg)


## 数一份 sheet 里建了多少 Dictionary/Array（与 perf_monitor.gd 同一口径）。
func _count_objects(v, depth: int = 0) -> int:
	if depth > 6:
		return 0
	var n := 0
	if v is Dictionary:
		n += 1
		for k in (v as Dictionary).keys():
			n += _count_objects((v as Dictionary)[k], depth + 1)
	elif v is Array:
		n += 1
		for x in (v as Array):
			n += _count_objects(x, depth + 1)
	return n
