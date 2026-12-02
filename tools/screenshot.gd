extends SceneTree
## 截图工具：把某个场景跑几帧后存成 PNG。
##
## 用法（必须**非** headless，否则渲染器不产出像素）：
##   $g --path . --resolution 1280x800 --script res://tools/screenshot.gd -- \
##        --scene res://scenes/battle.tscn --out logs/shot_battle.png --frames 90
##
## 为什么用 SceneTree 脚本而不是编辑器截图：
##   界面结构每次改都要重新看一遍，能一条命令出图才谈得上「改一版看一眼」。

var _scene_path := "res://scenes/battle.tscn"
var _out := "user://shot.png"
var _frames := 60
var _elapsed := 0
var _instance: Node = null


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		match args[i]:
			"--scene":
				i += 1
				if i < args.size():
					_scene_path = args[i]
			"--out":
				i += 1
				if i < args.size():
					_out = args[i]
			"--frames":
				i += 1
				if i < args.size():
					_frames = int(args[i])
		i += 1

	if not ResourceLoader.exists(_scene_path):
		printerr("[SHOT] 找不到场景 %s" % _scene_path)
		quit(1)
		return

	var ps := load(_scene_path)
	if ps == null:
		printerr("[SHOT] 场景加载失败 %s" % _scene_path)
		quit(1)
		return

	_instance = ps.instantiate()
	root.add_child(_instance)
	print("[SHOT] 已加载 %s，等待 %d 帧" % [_scene_path, _frames])


func _process(_delta: float) -> bool:
	_elapsed += 1
	if _elapsed < _frames:
		return false
	var img := root.get_texture().get_image()
	if img == null:
		printerr("[SHOT] 取不到画面（是不是加了 --headless？）")
		quit(1)
		return true
	var err := img.save_png(_out)
	if err != OK:
		printerr("[SHOT] 写文件失败 %s（error %d）" % [_out, err])
		quit(1)
		return true
	print("[SHOT] 已保存 %s（%dx%d）" % [_out, img.get_width(), img.get_height()])
	quit(0)
	return true
