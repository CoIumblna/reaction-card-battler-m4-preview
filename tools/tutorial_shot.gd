extends SceneTree
## G10 新手引导截图：窗口版跑一次，3 步各截一张，并验证「点完之后不再弹」。
## 用法（必须非 headless，否则遮罩被跳过）：
##   godot --path . --resolution 1280x800 --script res://tools/tutorial_shot.gd

var _scene: Node = null
var _fails := 0


func _initialize() -> void:
	_scene = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_scene)
	for i in range(40):
		await process_frame
	var layer = _scene.get("_tutorial_layer")
	_ok(layer != null and is_instance_valid(layer), "[1] tutorial layer 出现")
	_snap("res://logs/tutorial_step1.png")

	_scene.call("_tutorial_next")
	for i in range(6):
		await process_frame
	_snap("res://logs/tutorial_step2.png")

	_scene.call("_tutorial_next")
	for i in range(6):
		await process_frame
	_snap("res://logs/tutorial_step3.png")

	_scene.call("_tutorial_next")
	for i in range(6):
		await process_frame
	_ok(_scene.get("_tutorial_layer") == null, "[2] 走完后遮罩已释放")

	# 再 new 一个会话：tutorial_done 应为 true，不再弹
	var third = load("res://scenes/battle.tscn").instantiate()
	root.add_child(third)
	for i in range(20):
		await process_frame
	_ok(third.get("_tutorial_layer") == null, "[3] 第二次开局不再弹引导")
	print("CHECKS=3 FAILS=%d EXPECTED=3" % _fails)
	print("PASS" if _fails == 0 else "FAIL")
	quit(0)


func _snap(path: String) -> void:
	var img := root.get_texture().get_image()
	img.save_png(path)
	print("saved ", path)


func _ok(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		print("  FAIL  ", msg)
	else:
		print("  PASS  ", msg)
