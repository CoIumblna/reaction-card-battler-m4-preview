extends SceneTree
## 截图小工具：打开战斗场景 → 右键第一张手牌 → 出「卡牌详情」浮层 → 存 png。
##
## 为什么不并进 tools/screenshot.gd：截图器要保持「只加载场景、不模拟输入」的简单语义，
## 这个要真调界面私有方法（跟 play_smoke 一个路子），单独一个文件更好维护。
##
## 用法：godot --path . --script res://tools/ui_detail_shot.gd -- --out logs/x.png --frames 20
##
## 【注意】SceneTree 的 _process 里不能 await（await 之后这个函数的余下部分
## 不会再被调用），所以这里用「状态 + 计数」推进，不用 async。

var _out := "logs/ui_detail.png"
var _frames := 20
var _waited := 0
var _scene: Node = null
var _state := 0     # 0=等待场景稳定 1=已打开详情 2=已截图


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for i in range(args.size()):
		if args[i] == "--out" and i + 1 < args.size():
			_out = args[i + 1]
		elif args[i] == "--frames" and i + 1 < args.size():
			_frames = int(args[i + 1])
	var packed := load("res://scenes/battle.tscn")
	if packed == null:
		print("[DETAIL] 载入场景失败")
		quit(1)
		return
	_scene = packed.instantiate()
	root.add_child(_scene)
	print("[DETAIL] 场景已挂载，等待 %d 帧后打开详情" % _frames)


func _process(_delta: float) -> bool:
	_waited += 1
	if _state == 0 and _waited >= _frames:
		var b = _scene.get("battle")
		var hand: Array = []
		if b != null:
			hand = b.hand
		if hand.is_empty():
			print("[DETAIL] 手牌为空，无法打开详情")
			quit(1)
			return true
		_scene.call("_on_card_right_clicked", 0)
		print("[DETAIL] 已打开第一张手牌的详情：%s" % str((hand[0] as Card).id))
		_state = 1
		return false
	if _state == 1 and _waited >= _frames + 8:
		var img := root.get_texture().get_image()
		var err := img.save_png(_out)
		print("[DETAIL] 已保存 %s（错误码 %d）" % [_out, err])
		_state = 2
		quit(0)
		return true
	return false
