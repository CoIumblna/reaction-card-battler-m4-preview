extends SceneTree
## 截图：点一张手牌 → 右侧钉住放大卡（牌效摊开）。
## 用法：godot --path . --script res://tools/pin_shot.gd -- --out C:/tmp/x.png --frames 40

var _out := "user://pin.png"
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
	_scene = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_scene)


func _process(_delta: float) -> bool:
	_waited += 1
	if _state == 0 and _waited >= _frames:
		var b = _scene.get("battle")
		if b != null and b.is_opening():
			_scene.call("_confirm_mulligan")
		for i in range(4):
			_scene.call("_on_card_clicked", i)
			var pinned = _scene.get("_pinned_card")
			if pinned != null:
				print("[PIN] 第 %d 张钉住：%s" % [i, str(pinned.display_name)])
				break
		_state = 1
		return false
	if _state == 1 and _waited >= _frames + 12:
		var img: Image = root.get_texture().get_image()
		if img != null:
			img.save_png(_out)
			print("[PIN] 已保存 %s" % _out)
		quit(0)
		return true
	return false
