extends SceneTree
## 截图探针：拖动中的手牌 + 指令触发展示窗（人眼验收用，不进 preflight）。
##
## 【为什么需要】"拖动时卡牌完整离开原位、跟随鼠标" 和 "指令触发在侧面展示卡牌"
## 这两件事只有真实渲染出来才看得出对不对，测试断言只能验数值。
##
## 用法（不能 headless）：
##   godot --path . --script res://tools/ui_drag_shot.gd

var _scene: Node = null
var _frames: int = 0
var _stage: int = 0


func _initialize() -> void:
	_scene = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_scene)
	print("[DRAGSHOT] 场景已挂载")


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 3:
		# 进正式回合，手牌够多才看得出扇形与拖拽
		var b = _scene.get("battle")
		if bool(b.call("is_opening")):
			b.call("begin_first_turn")
		b.set("energy", 10)
		b.set("max_energy", 10)
		_scene.call("_refresh")
		return false
	if _frames == 8:
		var hv = _scene.get("_hand_view")
		if hv == null:
			printerr("[DRAGSHOT] 没拿到 _hand_view")
			quit(1)
			return true
		# 拎起第 2 张（下标 1）并拖到棋盘中央偏上
		hv.set("_drag_index", 1)
		hv.call("_lift_for_drag", 1)
		# 起点取手牌那张卡的屏幕位置（箭头从卡出发），终点在棋盘上
		var from := Vector2(560, 690)
		hv.call("_follow_mouse", 1, Vector2(760, 480))
		_scene.call("_on_card_drag_started", 1, from, MOUSE_BUTTON_LEFT)
		_scene.call("_on_drag_moved", Vector2(760, 480), MOUSE_BUTTON_LEFT)
		_stage = 1
		return false
	if _frames == 12:
		_save("logs/drag_mid.png")
		# 收起拖拽，改测指令触发展示窗
		var hv2 = _scene.get("_hand_view")
		hv2.call("_release_from_drag", 1)
		_scene.call("_on_card_drag_released", 1, Vector2(760, 480), MOUSE_BUTTON_LEFT)
		var b2 = _scene.get("battle")
		var cards: Array = DataLoader.load_cards()
		var pick: Card = null
		for c in cards:
			if str(c.type) == "order":
				pick = c
				break
		if pick != null:
			_scene.call("_show_cast", pick)
		return false
	if _frames == 16:
		_save("logs/cast_panel.png")
		quit(0)
		return true
	return false


func _save(path: String) -> void:
	var img := root.get_texture().get_image()
	if img == null:
		printerr("[DRAGSHOT] 取不到画面")
		return
	img.save_png(path)
	print("[DRAGSHOT] -> %s" % path)
