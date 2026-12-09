extends SceneTree
## 特效风格对照截图：把 attack_style 七种 / order_fx 六种 / 角色彩蛋七种 / 表现力特效若干
## 分别播在「同一个屏幕位置」，各截一张同一区域，拼成对照图。
##
## 用法：
##   godot --path . --script res://tools/fx_style_shot.gd -- --out logs/fx_style_sheet.png --group styles
##   --group 可选：styles / orders / sigs / misc
##
## 【为什么不能在 --headless 下跑】取像素要走 Viewport 纹理，headless 没有渲染设备。
## 【为什么固定位置 + 每条换一个演出层】
##   1) 屏幕只有 1280×800，排成网格必然超出视口 → 统一在屏幕中心播，裁同一块区域再拼网格，
##      对照的是「形状」而不是布局；
##   2) 很多特效是 Tween 的 interval 回调里「延迟生成」的（陨石落地、炸弹落地、地刺……）。
##      如果复用同一个演出层，上一条的落地回调会在下一格里炸开，截图就串味了。
##      所以每条都用全新的 fx_layer，截完连层一起丢掉，挂在上面的 Tween 一并失效。

const CELL_W := 420
const CELL_H := 380
const COLS := 3

var _out: String = "logs/fx_style_sheet.png"
var _group: String = "styles"
var _shot_delay: int = 12
var _lay: Control = null
var _grid: Image = null
var _items: Array = []
var _scripts: Array = []
var _idx: int = 0
var _stage: int = 0
var _wait: int = 0
var _center: Vector2 = Vector2(640, 420)


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for i in range(args.size()):
		match str(args[i]):
			"--out":
				if i + 1 < args.size():
					_out = str(args[i + 1])
			"--group":
				if i + 1 < args.size():
					_group = str(args[i + 1])
			"--delay":
				if i + 1 < args.size():
					_shot_delay = int(args[i + 1])
	_items = _build_items(_group)
	var rows: int = int(ceil(float(_items.size()) / float(COLS)))
	_grid = Image.create(CELL_W * COLS, CELL_H * rows, false, Image.FORMAT_RGBA8)
	_grid.fill(Color(0.09, 0.09, 0.11, 1.0))
	print("[STYLE] group=%s out=%s items=%d" % [_group, _out, _items.size()])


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
		if _idx >= _items.size():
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


func _build_items(group: String) -> Array:
	var out: Array = []
	match group:
		"styles":
			for s in ["slash", "thrust", "blunt", "arrow", "magic", "claw", "fist"]:
				out.append({"kind": "style", "id": s})
		"orders":
			for k in ["carpet_bomb", "meteor", "storm", "tide", "quake", "blizzard"]:
				out.append({"kind": "order", "id": k})
		"sigs":
			for cid in ["g027", "g039", "a051", "a011", "g026", "g005", "g024"]:
				out.append({"kind": "sig", "id": cid})
		_:
			for n in ["damage", "heal", "shield", "shield_break", "death", "attach",
					"skill", "combo", "hq_hit", "special_damage", "stat_change", "card_draw"]:
				out.append({"kind": "misc", "id": n})
	return out


func _fire(i: int) -> void:
	if _lay == null:
		return
	var item: Dictionary = _items[i]
	var c := _center
	var kind := str(item["kind"])
	var id := str(item["id"])
	var col := Color(0.86, 0.62, 0.34)
	match kind:
		"style":
			_lay.call("attack_style", c + Vector2(-190, 110), c, id, col)
		"order":
			_lay.call("order_fx", Rect2(c - Vector2(200, 120), Vector2(400, 240)), id, col)
		"sig":
			_lay.call("attack_style", c + Vector2(-170, 90), c, "slash", col)
			_lay.call("attack_signature", c, Vector2(1, 0), id, col)
		_:
			match id:
				"damage":
					_lay.call("damage", c, 7, col)
				"heal":
					_lay.call("heal", c, 6)
				"shield":
					_lay.call("shield", c, 5)
				"shield_break":
					_lay.call("shield_break", c, 4)
				"death":
					_lay.call("death", c)
				"attach":
					_lay.call("attach", c, Color(0.75, 0.55, 1.0))
				"skill":
					_lay.call("skill", c, col)
				"combo":
					_lay.call("combo", c, 4)
				"hq_hit":
					_lay.call("hq_hit", c)
				"special_damage":
					_lay.call("special_damage", c, 9, col)
				"stat_change":
					_lay.call("stat_change", c, 3)
				"card_draw":
					_lay.call("card_draw", c + Vector2(-210, -120), c, col)
	print("[STYLE] fire %s/%s" % [kind, id])


func _capture(i: int) -> void:
	var img := root.get_texture().get_image()
	if img == null:
		print("[STYLE] WARN 取不到视口图像")
		return
	img.convert(Image.FORMAT_RGBA8)
	var col: int = i % COLS
	var row: int = i / COLS
	# 以屏幕中心为基准裁一块 CELL_W × CELL_H（越界时夹回视口内）
	var x: int = int(_center.x) - CELL_W / 2
	var y: int = int(_center.y) - CELL_H / 2
	x = clampi(x, 0, maxi(0, img.get_width() - CELL_W))
	y = clampi(y, 0, maxi(0, img.get_height() - CELL_H))
	var cell := img.get_region(Rect2i(x, y, CELL_W, CELL_H))
	_grid.blit_rect(cell, Rect2i(0, 0, CELL_W, CELL_H), Vector2i(col * CELL_W, row * CELL_H))


func _save() -> void:
	var err := _grid.save_png(_out)
	print("[STYLE] 已保存 %s（错误码 %d，%dx%d）" % [
		_out, err, _grid.get_width(), _grid.get_height()])
