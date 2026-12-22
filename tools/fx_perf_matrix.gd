extends SceneTree
## fx 层逐特效定量探针（headless + --fixed-fps 60，帧数/时长可复现）。
##
## 量什么：每个对外演出单独放在一个全新 fx_layer 上播一次，记录
##   - sync_ms    ：调用本身同步耗时（节点创建 + Tween 创建）
##   - nodes      ：演出期间同时存活的节点总数（fx_layer 子孙节点峰值）
##   - children   ：fx_layer 直接子节点峰值
##   - tweens     ：演出期间在 SceneTree 里出现过的不同 Tween 实例总数（不是峰值，是累计创建数）
##   - tw_peak    ：同时存活的 Tween 峰值
##   - frames     ：从调用到完全收干净（节点=0 且没有残留 Tween）用了多少帧（60fps 下一帧=16.7ms）
##   - frame_ms   ：演出期间每帧 wall time（扣掉空场基线），均值 / p95 / 最大
##   - work_ms    ：演出期间比空场多花的总 CPU 时间（= 每帧超基线之和）
##   - emit       ：emit_count 增量（演出发射的节点数，含子节点）
## 以及不随特效变化的结构事实：脚本里有没有 _process / _draw / queue_redraw。
##
## 用法：
##   Godot --headless --path . --fixed-fps 60 --script res://tools/fx_perf_matrix.gd [-- --only damage,heal]
## 输出每个用例一行 `FXPERF ...`，末行 `FXCUM ...` 汇总。
## 注意：本工具是纯只读测量，不改 fx 行为。

const LAYER_PATH := "res://src/ui/fx_layer.gd"
const C := Vector2(640, 400)
const R := Rect2(Vector2(500, 320), Vector2(240, 172))
const GOLD := Color(0.85, 0.78, 0.42)
const MAX_FRAMES := 360

var _only: PackedStringArray = PackedStringArray()


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		if str(args[i]) == "--only" and i + 1 < args.size():
			for s in str(args[i + 1]).split(",", false):
				_only.append(s)
			i += 2
		else:
			i += 1
	await process_frame
	await process_frame
	print("FXMATRIX begin fixed_fps=%d physics=%d" % [Engine.physics_ticks_per_second, Engine.max_fps])
	await _run()
	quit(0)


func _cases() -> Array:
	var cases: Array = [
		["damage", [C, 3, Color(1.0, 0.42, 0.34)]],
		["heal", [C, 4]],
		["shield", [C, 5]],
		["shield_break", [C, 5]],
		["attack", [C, C + Vector2(200, 0), Color(0.9, 0.5, 0.3)]],
		["attack_signature", [C, Vector2(1, 0), "g039", Color(0.9, 0.5, 0.3)]],
		["element_burst", [C, "fire", 10]],
		["deploy_nation", [C, C + Vector2(160, 0), "liyue", GOLD]],
		["death", [C]],
		["combo", [C, 5]],
		["hq_hit", [C]],
		["card_draw", [C, C + Vector2(0, 120), GOLD]],
		["card_fly", [C, C + Vector2(120, 0), GOLD]],
		["card_drop", [C, GOLD]],
		["move_trail", [C, C + Vector2(160, 0)]],
		["reaction", [C, "BURN", Color(1.0, 0.6, 0.2)]],
		["attach", [C, Color(0.6, 0.9, 1.0)]],
		["skill", [C, Color(0.6, 0.9, 1.0)]],
		["special_damage", [C, 9, Color(1.0, 0.28, 0.20)]],
		["stat_change", [C, 2]],
		["banner", ["TURN", GOLD]],
	]
	for st in ["slash", "thrust", "blunt", "arrow", "magic", "claw", "fist"]:
		cases.append(["attack_style/" + st,
			[C, C + Vector2(200, 0), st, Color(0.9, 0.5, 0.3), ""]])
	# 国家附层（带 caster_id 才会走 _nation_of_card + _attack_nation_trail）
	for cid in ["g027", "g039", "g026", "g005", "a051", "g024"]:
		cases.append(["attack_style_sig/" + cid,
			[C, C + Vector2(200, 0), "slash", Color(0.9, 0.5, 0.3), cid]])
	for cid in ["g027", "g039", "a051", "a011"]:
		cases.append(["attack_signature/" + cid,
			[C, Vector2(1, 0), cid, Color(0.9, 0.5, 0.3)]])
	for nid in ["mondstadt", "liyue", "inazuma", "sumeru", "fontaine", "natlan", "snezhnaya"]:
		cases.append(["deploy_nation/" + nid, [C, C + Vector2(160, 0), nid, GOLD]])
	for el in ["fire", "ice", "lightning", "water", "wind", "geo", "dendro"]:
		cases.append(["element_burst/" + el, [C, el, 10]])
	for kd in ["carpet_bomb", "meteor", "storm", "tide", "quake", "blizzard", "unknown_kind"]:
		cases.append(["order_fx/" + kd, [R, kd, GOLD]])
	for nid in ["liyue", "snezhnaya"]:
		for kd in ["carpet_bomb", "blizzard"]:
			cases.append(["order_fx/" + nid + ":" + kd, [R, nid + ":" + kd, GOLD]])
	cases.append(["damage_preview", [C, 3, false, false]])
	cases.append(["banner_long", ["TURN", GOLD]])
	return cases


func _want(name: String) -> bool:
	if _only.is_empty():
		return true
	for p in _only:
		if name.begins_with(p):
			return true
	return false


func _run() -> void:
	# 静态结构事实
	var static_facts := {}
	for f in ["fx_base.gd", "fx_deploy.gd", "fx_attack.gd", "fx_effects.gd", "fx_order.gd", "fx_layer.gd"]:
		var src := FileAccess.get_file_as_string("res://src/ui/" + f)
		static_facts[f] = {
			"process": src.find("func _process") >= 0 or src.find("func _physics_process") >= 0,
			"draw": src.find("func _draw") >= 0,
			"queue_redraw": src.find("queue_redraw") >= 0,
			"create_tween": src.count("create_tween("),
			"StyleBoxFlat": src.count("StyleBoxFlat.new("),
		}
	print("FXSTATIC ", JSON.stringify(static_facts))

	var all: Array = []
	var total_sync := 0.0
	var total_work := 0.0
	var total_nodes := 0
	var total_tweens := 0
	for case in _cases():
		var cname: String = str(case[0])
		if not _want(cname):
			continue
		var row := await _run_case(cname, case[1])
		all.append(row)
		if total_nodes == 0:
			pass
		total_sync += float(row["sync_ms"])
		total_work += float(row["work_ms"])
		total_nodes += int(row["emit"])
		total_tweens += int(row["tweens"])
	print("FXCUM cases=%d sync_ms=%.3f work_ms=%.3f emit_total=%d tweens_total=%d" % [
		all.size(), total_sync, total_work, total_nodes, total_tweens])


func _run_case(cname: String, args: Array) -> Dictionary:
	var lay = load(LAYER_PATH).new()
	root.add_child(lay)
	await process_frame
	lay.call("warm_up")
	# 让预热粒子（0.12s）与它们的 Tween 收完
	for _i in range(30):
		await process_frame
	var base_tweens := _tween_ids()
	# 空场基线（20 帧每帧 wall time）
	var idle_frames: Array = []
	for _i in range(20):
		var a := Time.get_ticks_usec()
		await process_frame
		idle_frames.append(float(Time.get_ticks_usec() - a) / 1000.0)
	var idle_ms := _median(idle_frames)
	var base_nodes := _count_nodes(lay)
	var base_emit := int(lay.get("emit_count"))

	var method := cname.get_slice("/", 0)
	if method == "attack_style_sig":
		method = "attack_style"
	elif method == "banner_long":
		method = "banner"
	var t0 := Time.get_ticks_usec()
	lay.callv(method, args)
	var sync_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	var first_children := int((lay as Node).get_child_count())
	var first_nodes := _count_nodes(lay)
	var first_tw := _tween_ids()
	for id in first_tw:
		pass
	var seen_tweens := {}
	for id in first_tw:
		seen_tweens[id] = true
	var peak_nodes := first_nodes
	var peak_children := first_children
	var peak_tw := maxi(0, first_tw.size() - base_tweens.size())
	var frames := 0
	var frame_ms: Array = []
	var zero_streak := 0
	var active_frames := 0
	while frames < MAX_FRAMES:
		var a := Time.get_ticks_usec()
		await process_frame
		var dt := float(Time.get_ticks_usec() - a) / 1000.0
		frames += 1
		var cur_ids := _tween_ids()
		for id in cur_ids:
			seen_tweens[id] = true
		var extra_ids := 0
		for id in cur_ids:
			if not base_tweens.has(id):
				extra_ids += 1
		var cur_nodes := _count_nodes(lay)
		peak_nodes = maxi(peak_nodes, cur_nodes)
		peak_children = maxi(peak_children, int((lay as Node).get_child_count()))
		peak_tw = maxi(peak_tw, extra_ids)
		if cur_nodes > base_nodes or extra_ids > 0:
			active_frames += 1
			frame_ms.append(maxf(0.0, dt - idle_ms))
		if cur_nodes <= base_nodes and extra_ids == 0:
			zero_streak += 1
			if zero_streak >= 6 and frames >= 10:
				break
		else:
			zero_streak = 0
	frame_ms.sort()
	var sum_ms := 0.0
	var max_ms := 0.0
	for x in frame_ms:
		sum_ms += float(x)
		max_ms = maxf(max_ms, float(x))
	var mean_ms := sum_ms / float(maxi(1, frame_ms.size()))
	var p95_ms := _pct(frame_ms, 0.95)
	var emit := int(lay.get("emit_count")) - base_emit
	# 不同 Tween 实例数只数非基线的
	var seen_extra := 0
	for id in seen_tweens:
		if not base_tweens.has(id):
			seen_extra += 1
	var row := {
		"case": cname,
		"sync_ms": sync_ms,
		"emit": emit,
		"nodes_peak": peak_nodes,
		"children_peak": peak_children,
		"tweens": seen_extra,
		"tween_peak": peak_tw,
		"frames": frames,
		"active_frames": frame_ms.size(),
		"frame_mean_ms": mean_ms,
		"frame_p95_ms": p95_ms,
		"frame_max_ms": max_ms,
		"work_ms": sum_ms,
	}
	print("FXPERF case=%s sync_ms=%.3f emit=%d nodes=%d children=%d tweens=%d tw_peak=%d frames=%d frame_mean_ms=%.4f frame_p95_ms=%.4f frame_max_ms=%.4f work_ms=%.3f" % [
		cname, sync_ms, emit, peak_nodes, peak_children, seen_extra, peak_tw, frames,
		mean_ms, p95_ms, max_ms, sum_ms])
	if method == "damage_preview":
		lay.call("clear_damage_previews")
		await process_frame
	root.remove_child(lay)
	lay.queue_free()
	await process_frame
	await process_frame
	return row


func _tween_ids() -> Dictionary:
	var out := {}
	for tw in get_processed_tweens():
		if tw != null and tw.is_valid():
			out[tw.get_instance_id()] = true
	return out


func _count_nodes(n: Node) -> int:
	var c := 0
	for ch in n.get_children():
		c += 1 + _count_nodes(ch)
	return c


func _median(a: Array) -> float:
	if a.is_empty():
		return 0.0
	var b := a.duplicate()
	b.sort()
	return float(b[b.size() / 2])


func _pct(sorted_a: Array, p: float) -> float:
	if sorted_a.is_empty():
		return 0.0
	var i := clampi(int(floor(p * float(sorted_a.size() - 1))), 0, sorted_a.size() - 1)
	return float(sorted_a[i])
