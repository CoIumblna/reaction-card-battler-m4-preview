extends SceneTree
## 七国部署特效对照截图：把七国 deploy_nation 各截一张，拼成 4×2 的对照图。
##
## 用法：
##   godot --path . --script res://tools/fx_nation_shot.gd -- --out logs/fx_nation_sheet.png
##
## 【为什么不能在 --headless 下跑】取像素要走 Viewport 纹理，headless 没有渲染设备。
## 【为什么每国换一个全新演出层】每个特效内部都有 Tween 的 interval 回调会「延迟生成」
## 节点（落地环、粒子、裂纹……）。复用同一个层时，上一国的落地回调会在下一国那一格里
## 炸开，对照图就会串味。每条截完连层丢掉，挂在上面的 Tween 一并失效。

const NATIONS: Array[String] = [
	"mondstadt", "liyue", "inazuma", "sumeru", "fontaine", "natlan", "snezhnaya"]

const CELL_W := 420
const CELL_H := 380
const COLS := 4

var _out: String = "logs/fx_nation_sheet.png"
var _shot_delay: int = 12
var _lay: Control = null
var _grid: Image = null
var _idx: int = 0
var _stage: int = 0
var _wait: int = 0
var _center: Vector2 = Vector2(640, 430)


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for i in range(args.size()):
		match str(args[i]):
			"--out":
				if i + 1 < args.size():
					_out = str(args[i + 1])
			"--delay":
				if i + 1 < args.size():
					_shot_delay = int(args[i + 1])
	_grid = Image.create(CELL_W * COLS, CELL_H * 2, false, Image.FORMAT_RGBA8)
	_grid.fill(Color(0.09, 0.09, 0.11, 1.0))
	print("[NATION] out=%s delay=%d" % [_out, _shot_delay])


func _process(_delta: float) -> bool:
	_wait += 1
	if _stage == 0:
		if _wait < 3:
			return false
		_new_layer()
		_fire(_idx)
		_stage = 1
		_wait = 0
		return false
	if _stage == 1:
		if _wait < _shot_delay:
			return false
		_capture(_idx)
		_drop_layer()
		_idx += 1
		if _idx >= NATIONS.size():
			_save()
			_stage = 2
			_wait = 0
			return false
		_stage = 0
		_wait = 0
		return false
	if _stage == 2:
		if _wait > 8:
			quit(0)
	return false


func _new_layer() -> void:
	var scr = load("res://src/ui/fx_layer.gd")
	if scr == null:
		return
	_lay = scr.new()
	root.add_child(_lay)


func _drop_layer() -> void:
	if _lay != null and is_instance_valid(_lay):
		root.remove_child(_lay)
		_lay.queue_free()
	_lay = null


func _fire(i: int) -> void:
	if _lay == null:
		return
	# from 放在屏幕左下方（模拟手牌区），to 是屏幕中心偏上：指令射线 + 落点特效都在画面内
	var to := _center - Vector2(0, 30)
	var from := Vector2(_center.x - 380.0, _center.y + 250.0)
	_lay.call("deploy_nation", from, to, NATIONS[i], Color(0.8, 0.7, 0.4))
	print("[NATION] fire %s" % NATIONS[i])


func _capture(i: int) -> void:
	var img := root.get_texture().get_image()
	if img == null:
		print("[NATION] WARN 取不到视口图像 %s" % NATIONS[i])
		return
	img.convert(Image.FORMAT_RGBA8)
	var x: int = int(_center.x) - CELL_W / 2
	var y: int = int(_center.y) - CELL_H / 2
	x = clampi(x, 0, maxi(0, img.get_width() - CELL_W))
	y = clampi(y, 0, maxi(0, img.get_height() - CELL_H))
	var cell := img.get_region(Rect2i(x, y, CELL_W, CELL_H))
	_grid.blit_rect(cell, Rect2i(0, 0, CELL_W, CELL_H),
		Vector2i((i % COLS) * CELL_W, (i / COLS) * CELL_H))


func _save() -> void:
	var err := _grid.save_png(_out)
	print("[NATION] 已保存 %s（错误码 %d，%dx%d）" % [
		_out, err, _grid.get_width(), _grid.get_height()])
