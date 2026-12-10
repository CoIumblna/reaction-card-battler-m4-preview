extends SceneTree
## 七国「攻击附加层」对照截图（r19 任务 B 的验收工具）。
##
## 用法：
##   godot --path . --script res://tools/fx_style_shot2.gd -- --out logs/r19_atk_nation.png
##   godot --path . --script res://tools/fx_style_shot2.gd -- --style magic --delay 8 --out logs/x.png
##
## 【为什么单开一个工具】tools/fx_style_shot.gd 的 "styles" 组固定用空 caster_id，
## 考的是「7 种武器形态」；本工具固定同一个 style（默认 slash）+ 七个真实卡牌 id，
## 考的是「同一个形态，换国家之后能不能一眼区分」—— 两个变量必须分离才能判读。
##
## 【为什么每条换一个全新演出层】同 fx_style_shot：延迟回调（折线/冰晶/火舌）会在
## 下一格炸开，复用一层就串味。
## 【为什么不能在 --headless 下跑】取像素要走 Viewport 纹理。

const NATIONS: Array[String] = [
	"mondstadt", "liyue", "inazuma", "sumeru", "fontaine", "natlan", "snezhnaya"]

## 每国取一张真实单位卡（data/tables/cards.json 里的 id）：
## 蒙德 g001 安柏 / 璃月 g019 凝光 / 稻妻 g037 神里绫华 / 须弥 g051 提纳里 /
## 枫丹 g063 林尼 / 纳塔 g076 玛拉妮 / 至冬 g083 菲米尼
const CARD_IDS: Array[String] = [
	"g001", "g019", "g037", "g051", "g063", "g076", "g083"]

const CELL_W := 420
const CELL_H := 380
const COLS := 4

var _out: String = "logs/r19_atk_nation.png"
var _style: String = "slash"
var _shot_delay: int = 8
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
			"--style":
				if i + 1 < args.size():
					_style = str(args[i + 1])
			"--delay":
				if i + 1 < args.size():
					_shot_delay = int(args[i + 1])
	_grid = Image.create(CELL_W * COLS, CELL_H * 2, false, Image.FORMAT_RGBA8)
	_grid.fill(Color(0.09, 0.09, 0.11, 1.0))
	print("[ATKNATION] out=%s style=%s delay=%d" % [_out, _style, _shot_delay])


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
	var c := _center
	# base color 一律用同一个中性金：差异只能来自「国家附加层」，不能是换色换出来的
	_lay.call("attack_style", c + Vector2(-190, 110), c, _style,
		Color(0.86, 0.62, 0.34), CARD_IDS[i])
	print("[ATKNATION] fire %s card=%s" % [NATIONS[i], CARD_IDS[i]])


func _capture(i: int) -> void:
	var img := root.get_texture().get_image()
	if img == null:
		print("[ATKNATION] WARN 取不到视口图像 %s" % NATIONS[i])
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
	print("[ATKNATION] 已保存 %s（错误码 %d，%dx%d）" % [
		_out, err, _grid.get_width(), _grid.get_height()])
