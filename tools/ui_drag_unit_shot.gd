extends SceneTree
## 截图探针：场上单位拖到前线时的红色箭头（人眼验收）。
## 用法（不能 headless）：godot --path . --script res://tools/ui_drag_unit_shot.gd

var _scene: Node = null
var _f: int = 0
var _from := Vector2.ZERO
var _to := Vector2.ZERO


func _initialize() -> void:
	_scene = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_scene)


func _btn(pos: Vector2, pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = pressed
	e.position = pos
	e.global_position = pos
	Input.parse_input_event(e)


func _mv(pos: Vector2) -> void:
	Input.warp_mouse(pos)
	var e := InputEventMouseMotion.new()
	e.position = pos
	e.global_position = pos
	Input.parse_input_event(e)


func _process(_d: float) -> bool:
	_f += 1
	if _f == 3:
		var b = _scene.get("battle")
		if bool(b.call("is_opening")):
			b.call("begin_first_turn")
		b.set("energy", 20)
		b.set("max_energy", 20)
		var pick = null
		for c in (b.get("hand") as Array):
			if str(c.type) == "unit" and int(c.cost) <= 6:
				pick = c
				break
		if pick != null:
			b.call("play_card", pick, b.get("player"))
		b.set("energy", 20)
		for u in b.call("units_on_board", "player"):
			if u != null and not bool(u.is_hq):
				u.call("reset_actions")
		_scene.call("_refresh")
		return false
	if _f == 6:
		var b = _scene.get("battle")
		var u: Unit = null
		for x in b.call("units_on_board", "player"):
			if x != null and not bool(x.is_hq):
				u = x
				break
		if u == null:
			printerr("[USHOOT] 没有单位")
			quit(1)
			return true
		_from = _scene.get("_board_view").call("unit_center", u,
			(b.call("snapshot").get("lines", {}) as Dictionary))
		var lanes: Dictionary = _scene.get("_board_view").get("_lanes")
		var fl: Control = lanes.get("front")
		_to = Vector2(_from.x - 120.0, fl.global_position.y + fl.size.y * 0.5)
		Input.warp_mouse(_from)
		_btn(_from, true)
		_mv(_from + Vector2(5.0, -6.0))
		return false
	if _f == 10:
		_mv(_from + Vector2(-60.0, -100.0))
		return false
	if _f == 14:
		_mv(_to)
		return false
	if _f == 20:
		var img := root.get_texture().get_image()
		img.save_png("logs/drag_unit.png")
		print("[USHOOT] -> logs/drag_unit.png")
		_btn(_to, false)
		return false
	if _f == 26:
		quit(0)
		return true
	return false
