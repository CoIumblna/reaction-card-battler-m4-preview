extends "res://tests/lib/test_base.gd"
## 【第三十七轮】性能浮层接线测试（perf_monitor.gd 写好了、文档 §10.10 写了「三行接入」，但一直没挂进战斗界面）。
##
## 本轮接上：battle_screen._ready() 末挂 PerfMonitor 节点；_new_battle() 末尾重新 setup(battle)；
## _refresh() / _fx_state() 第一行各调一次 PerfStats.note_refresh() / note_snapshot()。
##
## 运行：godot --headless --path . --script res://tests/perf_wire_test.gd

const EXPECTED_CHECKS := 18
const PM := preload("res://src/ui/perf_monitor.gd")

var _screen: Control = null
var _battle = null
var _pm = null


func _initialize() -> void:
	# ---------- 静态：接线在源码里 ----------
	var src := FileAccess.get_file_as_string("res://src/ui/battle_screen.gd")
	_check(src.contains("const PerfMonitorScript := preload(\"res://src/ui/perf_monitor.gd\")"),
		"[1] battle_screen preload 了 perf_monitor.gd")
	_check(src.contains("PerfMonitorScript.PerfStats.note_refresh()"),
		"[2] _refresh() 接了 PerfStats.note_refresh()")
	_check(src.contains("PerfMonitorScript.PerfStats.note_snapshot()"),
		"[3] _fx_state() 接了 PerfStats.note_snapshot()")
	_check(src.contains("_perf_mon = PerfMonitorScript.new()") and src.contains("add_child(_perf_mon)"),
		"[4] _ready() 把浮层节点挂上树")
	_check(src.contains("_perf_mon.call(\"setup\", battle)"),
		"[5] 换局时把浮层的被观测对象指向新 Battle")

	# ---------- 真场景 ----------
	GameState.story_chapter = ""
	GameState.tutorial_deck = ""
	GameState.selected_deck = "res://data/decks/deck_01.json"
	GameState.selected_level = 0
	GameState.seed_value = 20261229
	GameState.seed_locked = true
	GameState.deck_locked = true
	var err: int = int(change_scene_to_file("res://scenes/battle.tscn"))
	_check(err == OK, "[6] change_scene_to_file(battle.tscn)（%d）" % err)
	await process_frame
	await process_frame
	await process_frame
	_screen = current_scene
	_check(_screen != null, "[7] current_scene 就绪")
	if _screen == null:
		_finish()
		return
	_battle = _screen.get("battle")
	_pm = _screen.get("_perf_mon")
	_check(_battle != null, "[8] battle 就绪")
	_check(_pm != null and _pm is Control and _pm.get_parent() == _screen,
		"[9] PerfMonitor 节点已在 BattleScreen 下")
	if _pm == null:
		_finish()
		return
	_check(_pm.get("_battle") == _battle, "[10] 浮层被观测对象 = 当前 battle")
	_check(not bool(_pm.call("is_enabled")) and not _pm.visible,
		"[11] 初始是关的（F3 才切出来），不挡画面")
	_check(not bool(PM.PerfStats.on), "[12] 初始 PerfStats.on = false（零成本）")

	# 开：set_enabled(true) → on=true；计数口开始记
	_pm.call("set_enabled", true)
	_check(bool(PM.PerfStats.on) and _pm.visible, "[13] 打开后 PerfStats.on=true 且浮层可见")
	var r0: int = int(PM.PerfStats.refresh_calls)
	_screen.call("_refresh")
	_check(int(PM.PerfStats.refresh_calls) == r0 + 1,
		"[14] 一次 _refresh() → refresh_calls +1（%d → %d）" % [r0, int(PM.PerfStats.refresh_calls)])
	var s0: int = int(PM.PerfStats.snapshot_calls)
	_screen.call("_fx_state")
	_check(int(PM.PerfStats.snapshot_calls) == s0 + 1,
		"[15] 一次 _fx_state() → snapshot_calls +1（%d → %d）" % [s0, int(PM.PerfStats.snapshot_calls)])

	# 关：on=false 之后计数口直接 return（不再累加）
	_pm.call("set_enabled", false)
	var r1: int = int(PM.PerfStats.refresh_calls)
	var s1: int = int(PM.PerfStats.snapshot_calls)
	_screen.call("_refresh")
	_screen.call("_fx_state")
	_check(int(PM.PerfStats.refresh_calls) == r1 and int(PM.PerfStats.snapshot_calls) == s1,
		"[16] 关掉后 note_* 直接返回（计数不变）")

	# F3 切换（_input 的 KEY_F3 分支）
	var ev := InputEventKey.new()
	ev.keycode = KEY_F3
	ev.pressed = true
	_pm.call("_input", ev)
	_check(bool(_pm.call("is_enabled")), "[17] F3（InputEventKey）把浮层打开")

	# 换局（_new_battle）后浮层的被观测对象要跟着换成新 battle
	_screen.call("_new_battle", 424242)
	await process_frame
	_battle = _screen.get("battle")
	_check(_pm.get("_battle") == _battle and _battle != null,
		"[18] _new_battle 之后浮层指向新的 battle（不是旧对象）")

	_finish()
