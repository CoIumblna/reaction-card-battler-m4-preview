extends SceneTree
## 回归：拖拽让位提示期间反复 refresh，单位牌位置必须**幂等**（不能一路累加漂移）。
## 用户报的「几个单位叠在一起」= 旧代码 t.position.x + dx 每次刷新再累加一次。
var checks := 0
var fails := 0
var _scene: Control = null
var _t := 0
var _snap1: Array = []
var _snap2: Array = []


func _initialize() -> void:
	_scene = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_scene)


func _proc_frame() -> void:
	pass


func _process(_d: float) -> bool:
	_t += 1
	if _t == 3:
		var bt = _scene.get("battle")
		if bool(bt.call("is_opening")):
			bt.call("begin_first_turn")
		bt.set("energy", 50)
		bt.set("max_energy", 50)
		var b = bt.get("board")
		for i in range(4):
			var u: Unit = Unit.from_dict({"id": "p%d" % i, "name": "u%d" % i, "hp": 10,
				"attack": 2, "owner": "player", "unit_class": "infantry", "element": "fire"})
			b.call("place", u, "player_support", i + 1)
		_scene.call("_refresh")
		return false
	if _t == 6:
		var bv = _scene.get("_board_view")
		# 第一次：设定让位提示 → refresh
		bv.call("set_deploy_hint", _hint(bv))
		_scene.call("_refresh")
		_snap1 = _positions(bv)
		# 再刷 5 次（模拟鼠标移动时的高频 refresh）——位置必须不变
		for i in range(5):
			_scene.call("_refresh")
		_snap2 = _positions(bv)
		return false
	if _t == 9:
		var bv = _scene.get("_board_view")
		print("第1次 refresh: ", _snap1)
		print("再刷 5 次后:   ", _snap2)
		var same: bool = _snap1 == _snap2
		_ok(same, "[1] 让位提示下反复 refresh 位置幂等（不累加漂移）")
		# 相邻单位不能重叠：x 间距必须 >= 半个卡宽
		var ok_gap := true
		for i in range(_snap2.size() - 1):
			if int(_snap2[i + 1]) - int(_snap2[i]) < 40:
				ok_gap = false
		_ok(ok_gap, "[2] 单位之间保持间距（无重叠）: %s" % [_snap2])
		# 清掉让位提示后，位置必须回到无提示时的基准
		bv.call("set_deploy_hint", {})
		_scene.call("_refresh")
		var after := _positions(bv)
		var back := true
		for i in range(mini(after.size(), _snap1.size())):
			if int(after[i]) > int(_snap1[i]):
				back = false
		_ok(back, "[3] 清掉让位提示后回到原格位（不残留偏移）: %s" % [after])
		_finish()
	return false


func _hint(bv) -> Dictionary:
	var shifts := {}
	for u in (bv.call("_ordered_tiles", "player_support") as Array):
		if u is Unit and not u.is_hq:
			shifts[u] = 10.0
	return {"line": "player_support", "index": 2, "shifts": shifts}


func _positions(bv) -> Array:
	var out: Array = []
	for t in (bv.get("_tiles").get("player_support", []) as Array):
		if t.visible and t.get("unit") != null and not t.get("unit").is_hq:
			out.append(int(round(t.position.x)))
	out.sort()
	return out


func _ok(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  [ok]   ", msg)
	else:
		fails += 1
		print("  [FAIL] ", msg)


func _finish() -> void:
	print("CHECKS=%d FAILS=%d" % [checks, fails])
	quit(0 if fails == 0 else 1)
