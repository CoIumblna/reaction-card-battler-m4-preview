extends SceneTree
## 截图探针：拖动中的手牌 + 指令触发展示窗（人眼验收用，不进 preflight）。
##
## 【为什么用真实鼠标事件】"拖动时卡牌完整离开原位、跟随鼠标" 这件事
## 只有真的按下-移动才测得出来。之前这版直接 set("_drag_index") 再手动调
## _follow_mouse()，等于绕过事件链自己摆位置 —— 真机上的「卡闪烁/没跟手」
## 它一个都发现不了（那个 bug 就是重排循环把拖拽卡也一起重排了）。
##
## 用法（不能 headless）：
##   godot --path . --script res://tools/ui_drag_shot.gd

const HOLD_X := 60.0
const HOLD_Y := 690.0

var _scene: Node = null
var _frames: int = 0
var _from := Vector2.ZERO
var _mid := Vector2.ZERO


func _initialize() -> void:
	_scene = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_scene)
	print("[DRAGSHOT] 场景已挂载")


func _btn(pos: Vector2, pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = pressed
	e.position = pos
	e.global_position = pos
	Input.parse_input_event(e)


## 【必须 warp_mouse】hand_view 的拖动跟随读的是 get_global_mouse_position()，
## 那是**真实系统光标**，不是合成事件里的 position。只发事件不动光标，
## 卡会一直停在下发点（探针看起来像"没跟手"，其实是探针没动光标）。
func _mv(pos: Vector2) -> void:
	Input.warp_mouse(pos)
	var e := InputEventMouseMotion.new()
	e.position = pos
	e.global_position = pos
	Input.parse_input_event(e)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 3:
		var b = _scene.get("battle")
		if bool(b.call("is_opening")):
			b.call("begin_first_turn")
		b.set("energy", 10)
		b.set("max_energy", 10)
		_scene.call("_refresh")
		return false
	if _frames == 6:
		var hv = _scene.get("_hand_view")
		if hv == null:
			printerr("[DRAGSHOT] 没拿到 _hand_view")
			quit(1)
			return true
		var cs: Array = hv.get("_cards")
		if cs.is_empty():
			printerr("[DRAGSHOT] 手牌是空的")
			quit(1)
			return true
		var v = cs[1]
		_from = v.global_position + Vector2(56.0, 120.0)
		_mid = _from + Vector2(300.0, -190.0)
		Input.warp_mouse(_from)
		_btn(_from, true)
		_mv(_from + Vector2(6.0, 6.0))
		return false
	if _frames == 9:
		_mv(_from + Vector2(90.0, -70.0))
		return false
	if _frames == 12:
		_mv(_mid)
		return false
	if _frames == 18:
		_save("logs/drag_mid.png")
		_btn(_mid, false)
		return false
	if _frames == 22:
		# 收起拖拽，改测指令触发展示窗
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
	if _frames == 30:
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
