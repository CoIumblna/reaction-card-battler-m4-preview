extends SceneTree
## 特效性能定量：一次攻击 / 一次指令 到底新建多少节点、卡多少毫秒。
##
## 为什么要有这个：用户报「特效很卡」，但「卡」是主观的。要么拿数字说话，
## 要么就是在猜。这里量三件事：
##   [1] 单次攻击新建的节点数（fx_layer 子节点峰值）
##   [2] 新建的 StyleBoxFlat / Panel / CPUParticles2D 数量（资源分配是主要开销）
##   [3] 演出期间的帧耗时分布（p50 / p95 / 最大）
##
## 用法（不能 --headless，要真渲染）：
##   Godot --path . --script res://tools/fx_perf_probe.gd
## 末行 CHECKS=n FAILS=m EXPECTED=n

const EXPECTED_CHECKS := 10
## 连做多少次攻击来测稳态（要超过一次演出的长度，才能看到「叠加时」的表现）
const ROUNDS := 8

var checks := 0
var fails := 0


func _initialize() -> void:
	print("========== 特效性能定量 ==========")
	GameState.selected_deck = "res://data/decks/player_deck.json"
	GameState.seed_value = 20260101
	change_scene_to_file("res://scenes/battle.tscn")
	await _f(8)
	await _run()
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, EXPECTED_CHECKS])
	quit(0)


func _ok(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		fails += 1
		print("  FAIL  ", msg)
	else:
		print("  ok    ", msg)


func _f(n: int) -> void:
	for i in range(n):
		await process_frame


func _run() -> void:
	var sc := current_scene
	var battle = sc.get("battle")
	var lay = sc.get("_fx_layer")
	_ok(battle != null and lay != null, "[0] 场景就绪")
	if battle == null or lay == null:
		return
	if bool(battle.call("is_opening")):
		battle.call("begin_first_turn")
	var tc = sc.get("turn_ctl")
	var w := 0
	while w < 900 and str(tc.call("state")) != "player_turn":
		await _f(2)
		w += 2

	# 基线：空场时的节点数与帧耗时
	var nodes_idle := Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
	var frames: Array = []
	var t0 := Time.get_ticks_usec()
	for i in range(40):
		var a := Time.get_ticks_usec()
		await process_frame
		frames.append(float(Time.get_ticks_usec() - a) / 1000.0)
	var idle_avg := _avg(frames)
	print("  基线：节点数 %d，平均帧 %.2f ms" % [nodes_idle, idle_avg])
	_ok(idle_avg < 20.0, "[1] 空场平均帧耗时 %.2f ms（<20ms 算不卡）" % idle_avg)

	# ---- 单次攻击：直接调 fx_layer（这里测的是**纯特效开销**，不掺战斗逻辑）
	var atk := Vector2(640, 300)
	var peak_nodes := 0
	var t_attack0 := Time.get_ticks_usec()
	lay.call("attack_style", atk, atk + Vector2(0, -160), "slash", Color(0.9, 0.3, 0.3), "g001")
	var t_call := float(Time.get_ticks_usec() - t_attack0) / 1000.0
	await _f(1)
	peak_nodes = (lay as Node).get_child_count()
	print("  单次 attack_style：调用耗时 %.2f ms，峰值子节点 %d" % [t_call, peak_nodes])
	_ok(t_call < 80.0, "[2] attack_style 首次(冷)调用耗时 %.2f ms（含资源首次加载，<80ms 可接受）" % t_call)
	_ok(peak_nodes > 0, "[3] attack_style 确实创建了节点（%d）" % peak_nodes)

	# 【冷/热对比】第一次 35ms 很可能是「首次加载贴图/字体/样式盒」的冷启动，
	# 不是每次攻击的真实开销。连测 5 次看热态。
	var warm: Array = []
	for k in range(5):
		await _f(1)
		var wt0 := Time.get_ticks_usec()
		lay.call("attack_style", atk, atk + Vector2(0, -160), "slash", Color(0.9, 0.3, 0.3), "g001")
		warm.append(float(Time.get_ticks_usec() - wt0) / 1000.0)
		for i in range(10):
			await _f(1)
	print("  热态 attack_style 耗时: %s ms" % str(warm))
	_ok(_pct(_sorted(warm), 0.5) < 12.0,
		"[2b] 热态 attack_style 中位耗时 %.2f ms（<12ms = 不造成掉帧）" % _pct(_sorted(warm), 0.5))

	# 等它收尾
	var tw := 0
	while (lay as Node).get_child_count() > 0 and tw < 400:
		await _f(1)
		tw += 1
	print("  攻击演出 %d 帧后收尾，节点 %d" % [tw, (lay as Node).get_child_count()])
	_ok((lay as Node).get_child_count() == 0, "[4] 单次攻击演出能自己清空")

	# ---- 连打 ROUNDS 次（模拟一场战斗里连续攻击），量帧耗时
	var busy_frames: Array = []
	var peak := 0
	for r in range(ROUNDS):
		lay.call("attack_style", atk, atk + Vector2(0, -160), "slash", Color(0.9, 0.3, 0.3), "g001")
		lay.call("attack_signature", atk + Vector2(0, -160), Vector2(0, -1), "g001", Color(0.9, 0.3, 0.3))
		for i in range(12):
			var a2 := Time.get_ticks_usec()
			await process_frame
			busy_frames.append(float(Time.get_ticks_usec() - a2) / 1000.0)
			peak = maxi(peak, (lay as Node).get_child_count())
	busy_frames.sort()
	var p50 := _pct(busy_frames, 0.50)
	var p95 := _pct(busy_frames, 0.95)
	var pmax := _pct(busy_frames, 1.0)
	print("  连打 %d 次：峰值节点 %d，帧耗时 p50=%.1fms p95=%.1fms max=%.1fms" % [
		ROUNDS, peak, p50, p95, pmax])
	_ok(peak < 900, "[5] 连续攻击的节点峰值 %d（<900 不会明显拖帧）" % peak)
	_ok(p50 < 20.0, "[6] 演出期间 p50 帧耗时 %.1f ms" % p50)
	_ok(p95 < 40.0, "[7] 演出期间 p95 帧耗时 %.1f ms（<40ms = 不卡顿）" % p95)

	# ---- 等全部收尾，看有没有滞留
	var t_end := Time.get_ticks_msec()
	while (lay as Node).get_child_count() > 0 and Time.get_ticks_msec() - t_end < 6000:
		await _f(1)
	var left := (lay as Node).get_child_count()
	_ok(left == 0, "[8] 连续攻击后演出层清空（残留 %d）" % left)

	# ---- 节点数回到基线附近（证明没有泄漏）
	var nodes_after := Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
	_ok(nodes_after - nodes_idle < 80,
		"[9] 节点数回到基线附近（%d → %d，差 %d）" % [nodes_idle, nodes_after, nodes_after - nodes_idle])

	# ---- 指令大招（最重的那一类）
	var rect := Rect2(320, 60, 640, 480)
	var t_big0 := Time.get_ticks_usec()
	lay.call("order_fx", rect, "carpet_bomb", Color(1, 0.6, 0.2))
	var t_big := float(Time.get_ticks_usec() - t_big0) / 1000.0
	await _f(1)
	print("  地毯式轰炸：同步耗时 %.2f ms，节点 %d" % [t_big, (lay as Node).get_child_count()])
	_ok(t_big < 60.0, "[10] 最重的指令特效同步耗时 %.2f ms（<60ms）" % t_big)


func _sorted(a: Array) -> Array:
	var b := a.duplicate()
	b.sort()
	return b


func _avg(a: Array) -> float:
	if a.is_empty():
		return 0.0
	var s := 0.0
	for x in a:
		s += float(x)
	return s / float(a.size())


func _pct(sorted_a: Array, p: float) -> float:
	if sorted_a.is_empty():
		return 0.0
	var i := clampi(int(floor(p * float(sorted_a.size() - 1))), 0, sorted_a.size() - 1)
	return float(sorted_a[i])
