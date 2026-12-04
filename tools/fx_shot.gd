extends SceneTree
## 演出层截图工具：触发一个动作，在动画播到一半时截一张图。
##
## 用法：
##   godot --path . --script res://tools/fx_shot.gd -- --out logs/fx_x.png --action attack
##   --action 可选：attack / play / move / banner / reaction
##
## 【为什么不能在 --headless 下跑】
## 取像素要走 Viewport 纹理，headless 没有渲染设备，get_image() 是空的。

var _out: String = "logs/fx_shot.png"
var _action: String = "attack"
var _frames: int = 1
var _shot_frames: int = 4          # 动作后等几帧再截（动画中段）
var _scene: Node = null
var _stage: int = 0
var _wait: int = 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for i in range(args.size()):
		match str(args[i]):
			"--out":
				if i + 1 < args.size():
					_out = str(args[i + 1])
			"--action":
				if i + 1 < args.size():
					_action = str(args[i + 1])
			"--frames":
				if i + 1 < args.size():
					_frames = int(args[i + 1])
	var ps: PackedScene = load("res://scenes/battle.tscn")
	_scene = ps.instantiate()
	root.add_child(_scene)
	print("[FX] action=%s out=%s" % [_action, _out])


func _process(_delta: float) -> bool:
	_wait += 1
	# 等场景建完、开局动画结束
	if _stage == 0:
		if _wait < 30:
			return false
		_warmup()
		_stage = 1
		_wait = 0
		_fire()
		return false
	# 动作触发后等几帧（动画中段）再截
	if _stage == 1:
		if _wait < _shot_frames:
			return false
		var lay: Control = _scene.get("_fx_layer")
		if lay != null:
			print("[FX] layer children=%d visible=%s size=%s" % [
				lay.get_child_count(), str(lay.visible), str(lay.size)])
		var img := root.get_texture().get_image()
		var err := img.save_png(_out)
		print("[FX] 已保存 %s（错误码 %d，1280x%d）" % [_out, err, img.get_height()])
		_stage = 2
		_wait = 0
		return false
	if _stage == 2:
		if _wait > 10:
			quit(0)
	return false


## 开局棋盘是空的（换牌阶段），先让双方 AI 走几步把单位铺上去，
## 否则「攻击」动画没有起止点可定位。
func _warmup() -> void:
	var bt = _scene.get("battle")
	if bt == null:
		return
	bt.set("ai_sides", {"player": true, "enemy": true})
	bt.call("begin_first_turn")
	for i in range(120):
		if not bool(bt.call("ai_step")):
			break
		if _has_units():
			# 多走几步，让场面有点内容
			if i % 3 == 0:
				break
	_scene.call("_refresh")


func _has_units() -> bool:
	var bt = _scene.get("battle")
	if bt == null:
		return false
	var sheet: Dictionary = bt.call("snapshot")
	var lines: Dictionary = sheet.get("lines", {})
	for line in lines.keys():
		for u in (lines[line] as Array):
			if u != null and not u.is_hq:
				return true
	return false


func _fire() -> void:
	if _action == "banner":
		_scene.get("_fx_layer").call("banner", "你的回合", Color(0.494, 0.671, 0.361))
		return
	if _action == "reaction":
		var bv4 = _scene.get("_board_view")
		var lay4: Control = _scene.get("_fx_layer")
		if bv4 == null or lay4 == null:
			return
		_scene.get("_fx_layer").call("reaction",
			bv4.call("cell_center", "front", 2) - lay4.global_position, "超载",
			Color(1.0, 0.80, 0.36))
		return
	# 其余三种走真实战斗路径：找一个能动的单位
	if _action == "attack":
		var pair := _fixed_pair()
		if pair.size() == 2:
			var from: Vector2 = pair[0]
			var to: Vector2 = pair[1]
			_scene.get("_fx_layer").call("attack", from, to, Color(0.85, 0.55, 0.30))
			_scene.get("_fx_layer").call("damage", to, 4)
		return
	if _action == "move":
		var bv2 = _scene.get("_board_view")
		var lay2: Control = _scene.get("_fx_layer")
		if bv2 == null or lay2 == null:
			return
		_scene.get("_fx_layer").call("move_trail",
			bv2.call("cell_center", "player_support", 1) - lay2.global_position,
			bv2.call("cell_center", "front", 1) - lay2.global_position)
		return
	if _action == "play":
		var bv3 = _scene.get("_board_view")
		var lay3: Control = _scene.get("_fx_layer")
		if bv3 == null or lay3 == null:
			return
		_scene.get("_fx_layer").call("card_fly", Vector2(640, 700),
			bv3.call("cell_center", "player_support", 2) - lay3.global_position,
			Color(0.85, 0.55, 0.30))
		return


## 固定的两点：我方支援线 1 号格 → 敌方支援线 2 号格（跨过前线，最能看清划线）。
func _fixed_pair() -> Array:
	var bv = _scene.get("_board_view")
	var lay: Control = _scene.get("_fx_layer")
	if bv == null or lay == null:
		return []
	var a: Vector2 = bv.call("cell_center", "player_support", 1) - lay.global_position
	var b: Vector2 = bv.call("cell_center", "enemy_support", 2) - lay.global_position
	return [a, b]


## 找一对棋盘上可以互相攻击的坐标（给按钮演出定位用）。
func _find_attack() -> Array:
	var bt = _scene.get("battle")
	if bt == null:
		return []
	var sheet: Dictionary = bt.call("snapshot")
	var lines: Dictionary = sheet.get("lines", {})
	var enemy := Vector2.ZERO
	var player := Vector2.ZERO
	for line in lines.keys():
		var arr: Array = lines[line]
		for i in range(arr.size()):
			var u = arr[i]
			if u == null or u.is_hq:
				continue
			var bv = _scene.get("_board_view")
			if bv == null:
				return []
			var c: Vector2 = bv.call("cell_center", str(line), i)
			if str(u.owner) == "enemy" and enemy == Vector2.ZERO:
				enemy = c
			elif str(u.owner) == "player" and player == Vector2.ZERO:
				player = c
	if enemy == Vector2.ZERO or player == Vector2.ZERO:
		return []
	var lay: Control = _scene.get("_fx_layer")
	var a: Vector2 = player - lay.global_position
	var b: Vector2 = enemy - lay.global_position
	return [a, b]
