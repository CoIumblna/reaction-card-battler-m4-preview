extends SceneTree
## 出图：验证「元素附着图标」在场上卡面**下方居中**显示，且是原神官方图标。
##
## 跑法（不要 --headless，否则渲染器不产出像素）：
##   $g --path . --resolution 1600x900 --script res://tools/shot_elem_auras.gd
##
## 构造：给 7 个单位各挂一种元素附着，摆到玩家前线，截全屏 + 裁一张单位特写。
## 这样能一次看到「火水雷冰风岩草」七种图标在真实卡面上的大小/位置/辨识度。

var _sc: Node = null
var _n := 0
var _tiles: Array = []

const ELEMS := ["fire", "water", "lightning", "ice", "wind", "geo", "dendro"]


func _initialize() -> void:
	var ps: PackedScene = load("res://scenes/battle.tscn")
	_sc = ps.instantiate()
	root.add_child(_sc)


func _process(_d: float) -> bool:
	_n += 1
	if _n == 20:
		_setup()
	elif _n == 45:
		_capture()
		return true
	return false


func _setup() -> void:
	var bt = _sc.get("battle")
	bt.opening_phase = false
	bt.call("begin_first_turn")
	bt.energy = 20
	bt.max_energy = 20
	var b = bt.get("board")

	# 双方玩家各摆一排，玩家前线放 7 个（一行 7 槽）
	var lines: Array = ["player_support", "player_front"]
	var made := 0
	for i in range(ELEMS.size()):
		var line: String = lines[i % 2]
		var slot: int = b.call("first_empty_unit_slot", line)
		if slot < 0:
			continue
		var u: Unit = Unit.from_dict({
			"id": "u_elem_%s" % ELEMS[i],
			"name": ELEMS[i].to_upper(),
			"hp": 8, "attack": 2,
			"owner": "player",
			"unit_class": "infantry",
			"element": ELEMS[i],
		})
		u.add_or_refresh_aura(ELEMS[i], 1.0, 2)
		b.call("place", u, line, slot)
		made += 1
	print("[SHOT] 摆了 %d 个单位" % made)

	_sc.call("_refresh")

	# 收集 unit_tile 方便裁特写
	await process_frame
	await process_frame
	_collect_tiles(_sc)


func _collect_tiles(node: Node) -> void:
	for c in node.get_children():
		if c.get_script() != null and str(c.get_script().resource_path).ends_with("unit_tile.gd"):
			_tiles.append(c)
		_collect_tiles(c)


func _capture() -> void:
	var img := root.get_texture().get_image()
	img.save_png("res://logs/shot_elem_auras_full.png")
	print("[SHOT] res://logs/shot_elem_auras_full.png %dx%d" % [img.get_width(), img.get_height()])

	# 全部 tile 打印 global rect，并裁一条横排特写
	for i in range(_tiles.size()):
		var t: Control = _tiles[i]
		var row = t.get("_aura_row")
		var rpos := Vector2.ZERO
		var rsz := Vector2.ZERO
		var rvis := false
		if row != null:
			rpos = row.position
			rsz = row.size
			rvis = row.visible
		print("[TILE] %d pos=%s size=%s unit=%s aura_pos=%s aura_sz=%s vis=%s expected_y=%.1f"
			% [i, str(t.get_global_rect().position), str(t.size),
			   "-" if t.get("unit") == null else str(t.get("unit").display_name),
			   str(rpos), str(rsz), str(rvis),
			   208.0 / 304.0 * t.size.y - 18.0 - 3.0])
		if row != null and row.get_child_count() > 0:
			var c: Control = row.get_child(0)
			print("        child rect=%s vis_tree=%s modulate=%s tex=%s"
				% [str(c.get_global_rect()), str(c.is_visible_in_tree()),
				   str(c.modulate), str(c.get("texture"))])
			print("        parent_tile_global=%s clip=%s row_global=%s"
				% [str(t.get_global_rect()), str(t.clip_contents), str(row.get_global_rect())])

	# 用「实际渲染矩形」裁图：视口尺寸和截图尺寸可能不等比（窗口被钳宽），
	# 所以必须按 viewport_size -> image_size 的比例换算，不能直接拿 global 坐标去 crop。
	var vp: Vector2 = Vector2(root.get_visible_rect().size)
	var sc: Vector2 = Vector2(float(img.get_width()) / vp.x,
		float(img.get_height()) / vp.y)
	print("[SHOT] viewport=%s image=%dx%d scale=%s"
		% [str(vp), img.get_width(), img.get_height(), str(sc)])
	var crops: Array = []
	for t in _tiles:
		var row = t.get("_aura_row")
		if row == null or not row.visible or row.get_child_count() == 0:
			continue
		# 裁「卡图下沿 + 附着图标」这一条，带上下文才看得出贴在卡面下方
		var gr: Rect2 = row.get_global_rect()
		var tr: Rect2 = t.get_global_rect()
		var r := Rect2i(
			int(tr.position.x * sc.x), int((gr.position.y - 26.0) * sc.y),
			int(tr.size.x * sc.x), int((tr.size.y - (gr.position.y - tr.position.y) + 26.0) * sc.y))
		crops.append({"name": str(t.get("unit").display_name), "r": r})
	if crops.is_empty():
		print("[SHOT] no aura rows to crop")
	else:
		var out := Image.create(crops.size() * 400, 380, false, Image.FORMAT_RGBA8)
		out.fill(Color(0.102, 0.110, 0.129, 1.0))
		for i in range(crops.size()):
			var cr: Rect2i = crops[i]["r"]
			cr = cr.intersection(Rect2i(0, 0, img.get_width(), img.get_height()))
			if cr.size.x <= 0 or cr.size.y <= 0:
				continue
			var sub := img.get_region(cr).duplicate()
			sub.convert(Image.FORMAT_RGBA8)
			sub.resize(sub.get_width() * 3, sub.get_height() * 3, Image.INTERPOLATE_LANCZOS)
			out.blit_rect(sub,
				Rect2i(0, 0, mini(sub.get_width(), 390), mini(sub.get_height(), 370)),
				Vector2i(i * 400 + 5, 5))
			print("[SHOT] aura crop %s -> %s" % [crops[i]["name"], str(cr)])
		out.save_png("res://logs/shot_elem_aura_zoom.png")
		print("[SHOT] res://logs/shot_elem_aura_zoom.png")

	if _tiles.size() > 0:
		var xs: Array = []
		var ys: Array = []
		for t in _tiles:
			var r: Rect2 = t.get_global_rect()
			xs.append(r.position.x)
			xs.append(r.position.x + r.size.x)
			ys.append(r.position.y)
			ys.append(r.position.y + r.size.y)
		var x0: int = maxi(0, int(xs.min()) - 8)
		var y0: int = maxi(0, int(ys.min()) - 8)
		var x1: int = mini(img.get_width(), int(xs.max()) + 8)
		var y1: int = mini(img.get_height(), int(ys.max()) + 8)
		var sub := img.get_region(Rect2i(x0, y0, x1 - x0, y1 - y0))
		sub.save_png("res://logs/shot_elem_auras_tiles.png")
		print("[SHOT] 全部单位 %dx%d -> res://logs/shot_elem_auras_tiles.png"
			% [sub.get_width(), sub.get_height()])
	quit(0)
