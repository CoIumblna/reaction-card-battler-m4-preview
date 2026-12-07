extends SceneTree
## 视觉验收截图：把战场摆成「能看清攻/血显示、贴膜浮窗」的状态，并直接存图。
## 不能带 --headless（取不到像素）。

var _scene: Control = null
var _frames := 0
var _shots: Array = []


func _initialize() -> void:
	_scene = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_scene)
	_frames = 0


func _process(_d: float) -> bool:
	_frames += 1
	if _frames == 3:
		var bt = _scene.get("battle")
		if bool(bt.call("is_opening")):
			bt.call("begin_first_turn")
		bt.set("energy", 40)
		bt.set("max_energy", 40)
		# 造一个带 buff 的靶子，验证攻/血显示是「实际值」
		var foe := Unit.from_dict({"id": "pf", "name": "靶", "hp": 12, "attack": 4,
			"owner": "enemy", "unit_class": "infantry", "element": "fire"})
		bt.get("board").call("place", foe, "front", 1)
		# 贴一个攻击力 buff（走真实 Buff，不造假数据）
		foe.add_buff(Buff.make("burn", 2, 1))
		_scene.call("_refresh")
	if _frames == 6:
		_save("logs/fix_verify_board.png")
	if _frames == 8:
		# 把鼠标移动到靶子上，触发贴膜浮窗
		var bt = _scene.get("battle")
		var foe: Unit = null
		for u in bt.call("units_on_board", "enemy"):
			if u != null and not u.is_hq:
				foe = u
		if foe != null:
			var bv = _scene.get("_board_view")
			var p: Vector2 = bv.call("unit_center", foe,
				bt.call("snapshot").get("lines", {}))
			Input.warp_mouse(p)
			var m := InputEventMouseMotion.new()
			m.position = p
			m.global_position = p
			Input.parse_input_event(m)
	if _frames == 12:
		_save("logs/fix_verify_hover.png")
		print("SHOTS DONE")
		quit(0)
	return false


func _save(path: String) -> void:
	var img := root.get_texture().get_image()
	img.save_png(path)
	print("saved ", path)
