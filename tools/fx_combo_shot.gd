extends SceneTree
## 「国家 × 卡型」组合指令特效对照截图。
## 目的：验证 order_fx 的两层画法 —— 底形（国家形状语言，缩 0.8 / 压 0.55）
## 上面叠一层卡型符号（1.0 不透明度）—— 两者是不是能同时读出来。
##
## 用法：
##   godot --path . --script res://tools/fx_combo_shot.gd -- \
##       --cells "liyue:carpet_bomb,liyue:meteor,liyue:storm" --cols 3 --out logs/x.png
##   godot --path . --script res://tools/fx_combo_shot.gd -- \
##       --cells "liyue:carpet_bomb:meteor" ...   # 三段式也支持
##
## 每格独立：新建一个 fx_layer、放一次、截一张、整层丢掉。
## 原因同 fx_order_nation_shot.gd：很多形状是在 Tween 的 interval 回调里延迟生成的，
## 复用同一层会让上一格的延迟回调在下一格里炸开。

const CELL_W := 420
const CELL_H := 380

var _out: String = "logs/fx_combo_sheet.png"
var _cells: Array[String] = []
var _cols: int = 3
var _shot_delay: int = 12
var _lay: Control = null
var _grid: Image = null
var _idx: int = 0
var _stage: int = 0
var _wait: int = 0
var _center: Vector2 = Vector2(640, 430)
var _full: bool = false


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var raw := "liyue:carpet_bomb,liyue:meteor,liyue:storm"
	for i in range(args.size()):
		match str(args[i]):
			"--out":
				if i + 1 < args.size():
					_out = str(args[i + 1])
			"--cells":
				if i + 1 < args.size():
					raw = str(args[i + 1])
			"--cols":
				if i + 1 < args.size():
					_cols = maxi(1, int(args[i + 1]))
			"--delay":
				if i + 1 < args.size():
					_shot_delay = int(args[i + 1])
	for part in raw.split(",", false):
		var s := part.strip_edges()
		if s != "":
			_cells.append(s)
	if _cells.is_empty():
		_cells.append("liyue:carpet_bomb")
	var rows: int = int(ceil(float(_cells.size()) / float(_cols)))
	_grid = Image.create(CELL_W * _cols, CELL_H * rows, false, Image.FORMAT_RGBA8)
	_grid.fill(Color(0.09, 0.09, 0.11, 1.0))
	print("[COMBO] out=%s cols=%d cells=%d delay=%d" % [
		_out, _cols, _cells.size(), _shot_delay])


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
		print("[COMBO] shot %s" % _cells[_idx])
		_idx += 1
		if _idx >= _cells.size():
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
	# 每格同 rect、同 base color：差异只能来自「国家形状」和「卡型符号」本身
	var rect := Rect2(_center - Vector2(150, 96), Vector2(300, 192))
	_lay.call("order_fx", rect, _cells[i], Color(0.82, 0.74, 0.46))
	print("[COMBO] fire kind=%s" % _cells[i])


func _capture(i: int) -> void:
	var img := root.get_texture().get_image()
	if img == null:
		print("[COMBO] WARN 取不到视口图像 %s" % _cells[i])
		return
	img.convert(Image.FORMAT_RGBA8)
	var x: int = int(_center.x) - CELL_W / 2
	var y: int = int(_center.y) - CELL_H / 2
	x = clampi(x, 0, maxi(0, img.get_width() - CELL_W))
	y = clampi(y, 0, maxi(0, img.get_height() - CELL_H))
	var cell := img.get_region(Rect2i(x, y, CELL_W, CELL_H))
	_grid.blit_rect(cell, Rect2i(0, 0, CELL_W, CELL_H),
		Vector2i((i % _cols) * CELL_W, (i / _cols) * CELL_H))


func _save() -> void:
	var err := _grid.save_png(_out)
	print("[COMBO] 已保存 %s（错误码 %d，%dx%d）" % [
		_out, err, _grid.get_width(), _grid.get_height()])
