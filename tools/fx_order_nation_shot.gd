extends SceneTree
## 七国「国家专属指令形状」对照截图。
## 同一张指令卡（同一 rect、同一 base color），只把 kind 前缀换成七国之一，
## 各截一张同一区域，拼成 4×2 对照图 —— 用来肉眼/vision 判断「形状语言是否真的不同」。
##
## 用法：
##   godot --path . --script res://tools/fx_order_nation_shot.gd -- --out logs/fx_order_nation_sheet.png
##   godot --path . --script res://tools/fx_order_nation_shot.gd -- --shape meteor --out logs/x.png
##
## 【为什么用 "<国>:<shape>"】order_fx 的 kind 由 battle_screen 侧拼成「国家前缀:卡型」，
## 这里刻意带上同一个 shape（默认 carpet_bomb），确保差异完全来自国家、而不是卡型。
## 【为什么不能在 --headless 下跑】取像素要走 Viewport 纹理，headless 没有渲染设备。
## 【为什么每国换一个全新演出层】很多形状是 Tween 的 interval 回调里「延迟生成」的
## （落地棱块、地裂、藤蔓节、霜环……）。复用同一层时，上一国的延迟回调会在下一格炸开。
## 每条截完连层一起丢掉，挂在上面的 Tween 一并失效。

const NATIONS: Array[String] = [
	"mondstadt", "liyue", "inazuma", "sumeru", "fontaine", "natlan", "snezhnaya"]

const CELL_W := 420
const CELL_H := 380
const COLS := 4

var _out: String = "logs/fx_order_nation_sheet.png"
var _shape: String = "carpet_bomb"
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
			"--shape":
				if i + 1 < args.size():
					_shape = str(args[i + 1])
			"--delay":
				if i + 1 < args.size():
					_shot_delay = int(args[i + 1])
	_grid = Image.create(CELL_W * COLS, CELL_H * 2, false, Image.FORMAT_RGBA8)
	_grid.fill(Color(0.09, 0.09, 0.11, 1.0))
	print("[ORDERNATION] out=%s shape=%s delay=%d" % [_out, _shape, _shot_delay])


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
		if _idx < NATIONS.size():
			print("[ORDERNATION] shot %s" % NATIONS[_idx])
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
	# 指令卡统一占据屏幕中心偏上的一块矩形；base color 统一，避免「看起来不同只是因为换了色」
	var rect := Rect2(_center - Vector2(150, 96), Vector2(300, 192))
	var kind: String = "%s:%s" % [NATIONS[i], _shape]
	_lay.call("order_fx", rect, kind, Color(0.82, 0.74, 0.46))
	print("[ORDERNATION] fire kind=%s" % kind)


func _capture(i: int) -> void:
	var img := root.get_texture().get_image()
	if img == null:
		print("[ORDERNATION] WARN 取不到视口图像 %s" % NATIONS[i])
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
	print("[ORDERNATION] 已保存 %s（错误码 %d，%dx%d）" % [
		_out, err, _grid.get_width(), _grid.get_height()])
