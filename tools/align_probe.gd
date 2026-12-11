extends SceneTree
## 牌桌对齐探针：把「阵线底带」与「单位卡真实绘制矩形」都打印出来，
## 再输出一张**叠了标尺线**的诊断图（红线=底带上下沿，青线=卡面上下沿），
## 交 vision 判读「卡是否居中落在底带里」。
##
## 为什么不能只靠坐标算式：卡是按 scale 缩着画的，`position/size` 不等于可见矩形，
## 必须用 `get_global_transform()` 的 scale 换算；而且底带与卡面分属不同父节点，
## 只有 global 坐标能比。
##
## 用法（不能 headless，要写图）：
##   Godot --path . --script res://tools/align_probe.gd

var _scene: Node = null
var _t: int = 0


func _initialize() -> void:
	_scene = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_scene)


func _process(_d: float) -> bool:
	_t += 1
	if _t == 3:
		var bt = _scene.get("battle")
		if bool(bt.call("is_opening")):
			bt.call("begin_first_turn")
		bt.set("energy", 50)
		bt.set("max_energy", 50)
		var b = bt.get("board")
		_mk(b, "u1", "敌上", "enemy", "enemy_support", 2)
		_mk(b, "u2", "敌前", "enemy", "front", 2)
		_mk(b, "u3", "我前", "player", "front", 3)
		_mk(b, "u4", "我下", "player", "player_support", 3)
		_scene.call("_refresh")
	if _t == 8:
		var bv = _scene.get("_board_view")
		var bands: Dictionary = bv.get("_bands")
		var tiles: Dictionary = bv.get("_tiles")
		print("==== 底带 vs 单位卡（global 坐标）====")
		for line in ["enemy_support", "front", "player_support"]:
			var band: Control = bands[line]
			var br := Rect2(band.global_position, band.size)
			print("底带 %-14s y=%.0f..%.0f  h=%.0f" % [line, br.position.y,
				br.position.y + br.size.y, br.size.y])
			var list: Array = tiles.get(line, [])
			for tile in list:
				if tile == null or not is_instance_valid(tile):
					continue
				var ctl := tile as Control
				if not ctl.visible:
					continue
				var sc := ctl.get_global_transform().get_scale()
				var tr := Rect2(ctl.global_position, ctl.size * sc)
				# 卡面在 tile 内还有内边距，这里给出 tile 的矩形（等于卡面外框）
				print("  卡 %-14s y=%.0f..%.0f  h=%.0f  (带内偏移 top=%.1f bottom=%.1f)"
					% [str(ctl.name), tr.position.y, tr.position.y + tr.size.y,
						tr.size.y, tr.position.y - br.position.y,
						(br.position.y + br.size.y) - (tr.position.y + tr.size.y)])
		# 画诊断图
		var img: Image = root.get_texture().get_image()
		_draw_lines(img, bands, tiles)
		img.save_png("logs/align_probe.png")
		print("saved logs/align_probe.png")
		quit(0)
	return false


func _mk(b, id: String, nm: String, owner: String, line: String, idx: int) -> void:
	var u := Unit.from_dict({"id": id, "name": nm, "hp": 10, "attack": 3,
		"owner": owner, "unit_class": "infantry", "element": "fire"})
	b.call("place", u, line, idx)


## 红 = 底带上下沿；青 = 卡面上下沿。
func _draw_lines(img: Image, bands: Dictionary, tiles: Dictionary) -> void:
	for line in ["enemy_support", "front", "player_support"]:
		var band: Control = bands[line]
		var br := Rect2(band.global_position, band.size)
		_h(img, int(br.position.y), Color(1, 0, 0))
		_h(img, int(br.position.y + br.size.y), Color(1, 0, 0))
		for tile in tiles.get(line, []):
			if tile == null or not is_instance_valid(tile):
				continue
			var ctl := tile as Control
			if not ctl.visible:
				continue
			var sc := ctl.get_global_transform().get_scale()
			var tr := Rect2(ctl.global_position, ctl.size * sc)
			_h(img, int(tr.position.y), Color(0, 1, 1))
			_h(img, int(tr.position.y + tr.size.y), Color(0, 1, 1))


func _h(img: Image, y: int, c: Color) -> void:
	if y < 0 or y >= img.get_height():
		return
	for x in range(img.get_width()):
		img.set_pixel(x, y, c)
