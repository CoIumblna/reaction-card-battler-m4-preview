extends SceneTree
## 临时摆场脚本：三条阵线全部摆满，用于截图给 vision 复核
## 「单位一多会不会叠在一起 / 卡面有没有和底带对齐」。
##
## 用法（必须非 headless）：
##   godot --path . --script res://tools/overlap_shot.gd -- --out logs/ovl_many.png
##   （加 --hint 会额外挂上「拖拽让位提示」，用来复现拖部署时的画面）

var _scene: Node = null
var _out := "logs/ovl_many.png"
var _with_hint := false
var _t := 0
var _frames_after := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		match args[i]:
			"--out":
				i += 1
				if i < args.size():
					_out = args[i]
			"--hint":
				_with_hint = true
		i += 1
	_scene = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_scene)


func _process(_d: float) -> bool:
	_t += 1
	if _t == 3:
		var bt = _scene.get("battle")
		if bool(bt.call("is_opening")):
			bt.call("begin_first_turn")
		bt.set("energy", 50)
		bt.set("max_energy", 50)
		var b = bt.get("board")
		# 前线是双方**共用**的一条（core: LINES 只有 3 条），容量 5。
		# 5 张里混放敌我，一眼能看出「多到这里就开始挤」。
		for i in range(5):
			var owner := "enemy" if i % 2 == 0 else "player"
			b.call("place", _mk("f%d" % i, "%s前线%d" % ["敌" if owner == "enemy" else "我", i],
				owner, _el(i)), "front", i)
		# 两条支援线各 4 个单位（0 号格被 HQ 占着）
		for i in range(4):
			b.call("place", _mk("ps%d" % i, "我后%d" % i, "player", _el(i)),
				"player_support", i + 1)
			b.call("place", _mk("es%d" % i, "敌后%d" % i, "enemy", _el(i)),
				"enemy_support", i + 1)
		_scene.call("_refresh")
		return false

	if _t == 24:
		if _with_hint:
			var bv = _scene.get("_board_view")
			bv.call("set_deploy_hint", _hint(bv))
			_scene.call("_refresh")
		return false

	if _t >= 40:
		var img := root.get_texture().get_image()
		if img == null:
			printerr("[SHOT] 取不到画面（是不是加了 --headless？）")
			quit(1)
			return true
		img.save_png(_out)
		print("[SHOT] 已保存 ", _out, " ", img.get_size())
		# 顺带把每张牌的真实矩形打出来，方便和图上对照
		var bv2 = _scene.get("_board_view")
		for ln in ["enemy_support", "front", "player_support"]:
			var xs: Array = []
			for t in (bv2.get("_tiles").get(ln, []) as Array):
				if t.visible and t.get("unit") is Unit:
					xs.append("%.0f" % t.global_position.x)
			print("  [", ln, "] x=", xs)
		quit(0)
		return true
	return false


## 拖部署时的让位提示：插入点右侧 +10、左侧 -10（与 battle_screen._update_deploy_hint 同款）。
func _hint(bv) -> Dictionary:
	var shifts := {}
	var lst: Array = bv.get("_order").get("front", [])
	for i in range(lst.size()):
		shifts[lst[i]] = (1.0 if i >= 2 else -1.0) * 10.0
	return {"line": "front", "index": 2, "shifts": shifts}


func _el(i: int) -> String:
	return ["fire", "water", "ice", "wind", "lightning"][i % 5]


func _mk(id: String, nm: String, owner: String, el: String) -> Unit:
	return Unit.from_dict({
		"id": id, "name": nm, "hp": 10, "attack": 3,
		"owner": owner, "unit_class": "infantry", "element": el,
	})
