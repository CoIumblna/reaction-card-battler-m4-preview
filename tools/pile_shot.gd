extends SceneTree
## 截图：打开「牌库」查看器，验证三种卡片显示态确实不同。
## 用法：godot --path . --script res://tools/pile_shot.gd -- --out logs/x.png --frames 40

var _out := "logs/shot_pile.png"
var _frames := 40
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
	print("[PILE] 场景已挂载")


func _process(_delta: float) -> bool:
	_waited += 1
	if _state == 0 and _waited >= _frames:
		var b = _scene.get("battle")
		if b != null and b.is_opening():
			_scene.call("_confirm_mulligan")
		_scene.call("_on_deck_pressed")
		print("[PILE] 已打开牌库查看器")
		_state = 1
		return false
	if _state == 1 and _waited >= _frames + 20:
		var img: Image = root.get_texture().get_image()
		if img != null:
			img.save_png(_out)
			print("[PILE] 已保存 %s（%dx%d）" % [_out, img.get_width(), img.get_height()])
		else:
			print("[PILE] 取不到画面")
		_state = 2
		quit(0)
		return true
	return false
