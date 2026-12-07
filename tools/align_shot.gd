extends SceneTree
## 对齐诊断图：在三条阵线各放一个单位（有名字便于识别），再截图。
## 用途 = 让 vision 判断「单位是否与背景桌布的阵线条对齐」。
## 不能带 --headless。

var _scene: Control = null
var _t := 0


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
		var mk := func(id: String, nm: String, el: String) -> Unit:
			return Unit.from_dict({"id": id, "name": nm, "hp": 10, "attack": 3,
				"owner": "enemy", "unit_class": "infantry", "element": el})
		var m2 := func(id: String, nm: String, el: String) -> Unit:
			return Unit.from_dict({"id": id, "name": nm, "hp": 10, "attack": 3,
				"owner": "player", "unit_class": "infantry", "element": el})
		b.call("place", mk.call("u1", "敌上", "fire"), "enemy_support", 2)
		b.call("place", mk.call("u2", "敌前", "water"), "front", 2)
		b.call("place", m2.call("u3", "我前", "ice"), "front", 3)
		b.call("place", m2.call("u4", "我下", "wind"), "player_support", 3)
		_scene.call("_refresh")
	if _t == 8:
		var bv = _scene.get("_board_view")
		print("board_view pos=", bv.global_position, " size=", bv.size)
		print("lane rects:", bv.get("_lanes"))
		var lanes: Dictionary = bv.get("_lanes")
		for k in lanes.keys():
			var l: Control = lanes[k]
			print("  lane ", k, " global=", l.global_position, " size=", l.size)
		root.get_texture().get_image().save_png("logs/align_check.png")
		print("saved logs/align_check.png")
		quit(0)
	return false
