extends SceneTree
## 出图：挂战斗场景，开 demo（两侧 AI 自动打），跑到指定帧后存图。
## 用法：$g --path . --resolution 1280x800 --script res://tools/shot_demo_field.gd -- --out logs/x.png --frames 1500
var _sc: Node = null
var _n := 0
var _frames := 1500
var _out := "logs/shot_demo_field.png"

func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	for i in range(a.size()):
		if a[i] == "--out" and i + 1 < a.size():
			_out = a[i + 1]
		elif a[i] == "--frames" and i + 1 < a.size():
			_frames = int(a[i + 1])
	var ps := load("res://scenes/battle.tscn")
	_sc = ps.instantiate()
	root.add_child(_sc)
	# _ready() 里会按 cmdline 的 --demo 覆盖，所以调用时必须传 --demo

func _process(_d: float) -> bool:
	_n += 1
	if _n < _frames:
		return false
	var img := root.get_texture().get_image()
	img.save_png(_out)
	print("[SHOT] %s %dx%d" % [_out, img.get_width(), img.get_height()])
	quit(0)
	return true
