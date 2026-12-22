extends SceneTree
## fx 层视觉等价性逐帧轨迹对比工具（headless + --fixed-fps 60）。
##
## 目的：优化 Tween 合并后，证明每个特效「每一帧每个节点的每个可见属性」与优化前一致。
## 做法：每个用例前固定随机种子 → 新建 fx_layer → 调一次演出 → 之后每一帧把所有子孙节点的
## 关键视觉属性序列化并取 SHA-256 → 写入 JSON。改前存 before.json，改后存 after.json，
## 再用 tools/fx_trace_diff.py 对比（或直接比文件）。
##
## 用法：
##   Godot --headless --path . --fixed-fps 60 --script res://tools/fx_trace_check.gd -- --out=docs/_fxperf_trace_before.json
## 只用来验证「视觉/时长/节点树」没变，不是性能探针。

const LAYER_PATH := "res://src/ui/fx_layer.gd"
const C := Vector2(640, 400)
const R := Rect2(Vector2(500, 320), Vector2(240, 172))
const GOLD := Color(0.85, 0.78, 0.42)
const SEED := 20260101

var _out_path := "res://docs/_fxperf_trace.json"
var _only: PackedStringArray = PackedStringArray()
var _detail := false


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for i in range(args.size()):
		var a := str(args[i])
		if a.begins_with("--out="):
			_out_path = a.substr(6)
		elif a.begins_with("--only="):
			_only = a.substr(7).split(",", false)
		elif a == "--detail":
			_detail = true
	await process_frame
	await process_frame
	var result := {}
	for case in _cases():
		var cname: String = str(case[0])
		if not _only.is_empty():
			var hit := false
			for p in _only:
				if cname.begins_with(p):
					hit = true
			if not hit:
				continue
		var method: String = cname.get_slice("/", 0)
		if method == "attack_style_sig":
			method = "attack_style"
		elif method == "banner_long":
			method = "banner"
		var row := await _trace_case(method, case[1])
		var hashes: Array = row["hashes"]
		var all_zero := ""
		for h in hashes:
			all_zero += str(h)
		result[cname] = {
			"frames": int(row["frames"]),
			"final_nodes": int(row["final_nodes"]),
			"emit": int(row["emit"]),
			"first_frame_hash": str(hashes[0]) if hashes.size() > 0 else "",
			"all_hash": all_zero.sha256_text(),
			"frame_hashes": hashes,
		}
		if _detail:
			result[cname]["snapshots"] = row["snapshots"]
		print("FXTRACE case=%s frames=%d final_nodes=%d emit=%d hash=%s" % [
			cname, int(row["frames"]), int(row["final_nodes"]), int(row["emit"]), str(result[cname]["all_hash"]).substr(0, 12)])
	var f := FileAccess.open(_out_path, FileAccess.WRITE)
	if f == null:
		printerr("cannot write ", _out_path)
	else:
		f.store_string(JSON.stringify(result))
		f.close()
		print("FXTRACE wrote ", _out_path)
	quit(0)


func _cases() -> Array:
	return [
		["damage", [C, 3, Color(1.0, 0.42, 0.34)]],
		["heal", [C, 4]],
		["shield", [C, 5]],
		["shield_break", [C, 5]],
		["attack", [C, C + Vector2(200, 0), Color(0.9, 0.5, 0.3)]],
		["attack_signature/g039", [C, Vector2(1, 0), "g039", Color(0.9, 0.5, 0.3)]],
		["element_burst", [C, "fire", 10]],
		["deploy_nation/liyue", [C, C + Vector2(160, 0), "liyue", GOLD]],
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
		["attack_style/slash", [C, C + Vector2(200, 0), "slash", Color(0.9, 0.5, 0.3), ""]],
		["attack_style/thrust", [C, C + Vector2(200, 0), "thrust", Color(0.9, 0.5, 0.3), ""]],
		["attack_style/blunt", [C, C + Vector2(200, 0), "blunt", Color(0.9, 0.5, 0.3), ""]],
		["attack_style/arrow", [C, C + Vector2(200, 0), "arrow", Color(0.9, 0.5, 0.3), ""]],
		["attack_style/magic", [C, C + Vector2(200, 0), "magic", Color(0.9, 0.5, 0.3), ""]],
		["attack_style/claw", [C, C + Vector2(200, 0), "claw", Color(0.9, 0.5, 0.3), ""]],
		["attack_style/fist", [C, C + Vector2(200, 0), "fist", Color(0.9, 0.5, 0.3), ""]],
		["attack_style_sig/g027", [C, C + Vector2(200, 0), "slash", Color(0.9, 0.5, 0.3), "g027"]],
		["attack_style_sig/g039", [C, C + Vector2(200, 0), "slash", Color(0.9, 0.5, 0.3), "g039"]],
		["attack_signature/g027", [C, Vector2(1, 0), "g027", Color(0.9, 0.5, 0.3)]],
		["attack_signature/a051", [C, Vector2(1, 0), "a051", Color(0.9, 0.5, 0.3)]],
		["attack_signature/a011", [C, Vector2(1, 0), "a011", Color(0.9, 0.5, 0.3)]],
		["deploy_nation/mondstadt", [C, C + Vector2(160, 0), "mondstadt", GOLD]],
		["deploy_nation/inazuma", [C, C + Vector2(160, 0), "inazuma", GOLD]],
		["deploy_nation/sumeru", [C, C + Vector2(160, 0), "sumeru", GOLD]],
		["deploy_nation/fontaine", [C, C + Vector2(160, 0), "fontaine", GOLD]],
		["deploy_nation/natlan", [C, C + Vector2(160, 0), "natlan", GOLD]],
		["deploy_nation/snezhnaya", [C, C + Vector2(160, 0), "snezhnaya", GOLD]],
		["element_burst/ice", [C, "ice", 10]],
		["element_burst/lightning", [C, "lightning", 10]],
		["element_burst/water", [C, "water", 10]],
		["element_burst/wind", [C, "wind", 10]],
		["element_burst/geo", [C, "geo", 10]],
		["element_burst/dendro", [C, "dendro", 10]],
		["order_fx/carpet_bomb", [R, "carpet_bomb", GOLD]],
		["order_fx/meteor", [R, "meteor", GOLD]],
		["order_fx/storm", [R, "storm", GOLD]],
		["order_fx/tide", [R, "tide", GOLD]],
		["order_fx/quake", [R, "quake", GOLD]],
		["order_fx/blizzard", [R, "blizzard", GOLD]],
		["order_fx/unknown_kind", [R, "unknown_kind", GOLD]],
		["order_fx/liyue:carpet_bomb", [R, "liyue:carpet_bomb", GOLD]],
		["order_fx/snezhnaya:carpet_bomb", [R, "snezhnaya:carpet_bomb", GOLD]],
		["order_fx/liyue:blizzard", [R, "liyue:blizzard", GOLD]],
		["order_fx/snezhnaya:blizzard", [R, "snezhnaya:blizzard", GOLD]],
	]


func _trace_case(method: String, args: Array) -> Dictionary:
	var lay = load(LAYER_PATH).new()
	root.add_child(lay)
	await process_frame
	lay.call("warm_up")
	for _i in range(30):
		await process_frame
	seed(SEED)
	var base_emit := int(lay.get("emit_count"))
	lay.callv(method, args)
	var hashes: Array = []
	var snapshots: Array = []
	var frames := 0
	var zero_streak := 0
	while frames < 240:
		# 先采样第 0 帧（调用后、首帧推进前）的状态，再推进一帧后采样 —— 覆盖所有中间态。
		var snap_a := _snapshot(lay, frames)
		hashes.append(snap_a.sha256_text())
		if _detail:
			snapshots.append(snap_a)
		await process_frame
		frames += 1
		var snap_b := _snapshot(lay, frames)
		hashes.append(snap_b.sha256_text())
		if _detail:
			snapshots.append(snap_b)
		if _count_nodes(lay) == 0:
			zero_streak += 1
			if zero_streak >= 8 and frames >= 10:
				break
		else:
			zero_streak = 0
	return {
		"hashes": hashes,
		"frames": frames,
		"final_nodes": _count_nodes(lay),
		"emit": int(lay.get("emit_count")) - base_emit,
		"snapshots": snapshots,
	}


func _snapshot(lay: Node, frame: int) -> String:
	var parts := PackedStringArray()
	parts.append("f%d" % frame)
	_collect(lay, parts)
	return "\n".join(parts)


func _r(v: float) -> String:
	return "%.4f" % v


func _rc(c: Color) -> String:
	return "%.4f,%.4f,%.4f,%.4f" % [c.r, c.g, c.b, c.a]


func _rv(v: Vector2) -> String:
	return "%.4f,%.4f" % [v.x, v.y]


func _collect(n: Node, parts: PackedStringArray) -> void:
	for ch in n.get_children():
		if ch.is_queued_for_deletion():
			parts.append("Q:" + ch.get_class())
			continue
		var s := ch.get_class()
		if ch is CanvasItem:
			s += "|mod=" + _rc((ch as CanvasItem).modulate)
			s += "|vis=" + str((ch as CanvasItem).visible)
			s += "|z=" + str((ch as CanvasItem).z_index)
		if ch is Node2D:
			var n2 := ch as Node2D
			s += "|pos=" + _rv(n2.position) + "|rot=" + _r(n2.rotation) + "|scale=" + _rv(n2.scale)
		if ch is Control:
			var c := ch as Control
			s += "|cpos=" + _rv(c.position) + "|size=" + _rv(c.size)
			s += "|pivot=" + _rv(c.pivot_offset) + "|cscale=" + _rv(c.scale)
			s += "|crot=" + _r(c.rotation) + "|cmod=" + _rc(c.modulate)
			s += "|mf=" + str(c.mouse_filter)
		if ch is ColorRect:
			s += "|color=" + _rc((ch as ColorRect).color)
		if ch is Panel:
			var sb = (ch as Panel).get_theme_stylebox("panel")
			if sb is StyleBoxFlat:
				var f := sb as StyleBoxFlat
				s += "|sb=" + _rc(f.bg_color) + "|bc=" + _rc(f.border_color)
				s += "|bw=" + str(f.border_width_left) + "," + str(f.border_width_top) + "," + str(f.border_width_right) + "," + str(f.border_width_bottom)
				s += "|cr=" + str(f.corner_radius_top_left) + "," + str(f.corner_radius_top_right) + "," + str(f.corner_radius_bottom_right) + "," + str(f.corner_radius_bottom_left)
			elif sb != null:
				s += "|sbclass=" + sb.get_class()
		if ch is Line2D:
			var ln := ch as Line2D
			s += "|lw=" + _r(ln.width) + "|lc=" + _rc(ln.default_color) + "|la=" + str(ln.antialiased)
			s += "|lpts="
			for p in ln.points:
				s += _rv(p) + ";"
		if ch is Polygon2D:
			var pg := ch as Polygon2D
			s += "|pc=" + _rc(pg.color) + "|ppts="
			for p in pg.polygon:
				s += _rv(p) + ";"
		if ch is Label:
			var lb := ch as Label
			s += "|txt=" + lb.text + "|fs=" + str(lb.get_theme_font_size("font_size"))
			s += "|fc=" + _rc(lb.get_theme_color("font_color"))
			s += "|oc=" + _rc(lb.get_theme_color("font_outline_color")) + "|os=" + str(lb.get_theme_constant("outline_size"))
			s += "|ha=" + str(lb.horizontal_alignment) + "|va=" + str(lb.vertical_alignment)
		if ch is TextureRect:
			var tr := ch as TextureRect
			s += "|tex=" + (str(tr.texture.resource_path) if tr.texture != null else "null")
			s += "|em=" + str(tr.expand_mode) + "|sm=" + str(tr.stretch_mode)
		if ch is CPUParticles2D:
			var cp := ch as CPUParticles2D
			s += "|amt=" + str(cp.amount) + "|life=" + _r(cp.lifetime) + "|one=" + str(cp.one_shot)
			s += "|ex=" + _r(cp.explosiveness) + "|dir=" + _rv(cp.direction) + "|spread=" + _r(cp.spread)
			s += "|vmin=" + _r(cp.initial_velocity_min) + "|vmax=" + _r(cp.initial_velocity_max)
			s += "|grav=" + _rv(cp.gravity) + "|dm=" + _r(cp.damping_min) + "," + _r(cp.damping_max)
			s += "|smin=" + _r(cp.scale_amount_min) + "|smax=" + _r(cp.scale_amount_max)
			s += "|col=" + _rc(cp.color) + "|emit=" + str(cp.emitting)
			s += "|tex=" + (str(cp.texture.resource_path) if cp.texture != null else "null")
		parts.append(s)
		_collect(ch, parts)


func _count_nodes(n: Node) -> int:
	var c := 0
	for ch in n.get_children():
		c += 1 + _count_nodes(ch)
	return c
