extends SceneTree
## 截图：悬停手牌 → 右侧放大卡。
## 用法：godot --path . --script res://tools/hover_shot.gd -- --out logs/x.png --frames 60

var _out := "logs/shot_hover.png"
var _frames := 60
var _waited := 0
var _scene: Node = null
var _state := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for i in range(args.size()):
		if args[i] == "--out" and i + 1 < args.size():
			_out = args[i + 1]
		elif args[i] == "--frames" and i + 1 < args.size():
			_frames = int(args[i + 1])
	var packed := load("res://scenes/battle.tscn")
	_scene = packed.instantiate()
	root.add_child(_scene)


func _process(_delta: float) -> bool:
	_waited += 1
	if _state == 0 and _waited >= _frames:
		var b = _scene.get("battle")
		if b != null and b.is_opening():
			_scene.call("_confirm_mulligan")
		_scene.call("_on_card_hovered", 0)
		print("[HOVER] 已触发手牌悬停")
		_state = 1
		return false
	if _state == 1 and _waited >= _frames + 15:
		var img: Image = root.get_texture().get_image()
		if img != null:
			img.save_png(_out)
			print("[HOVER] 已保存 %s" % _out)
		_state = 2
		quit(0)
		return true
	return false
