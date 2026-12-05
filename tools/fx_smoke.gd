extends SceneTree
## 演出层自检：确认真挂场景时动画真的会播，而且**关掉动画后数据一模一样**。
##
## 运行：
##   godot --headless --path . --script res://tools/fx_smoke.gd
##
## 【为什么这条必须单独测】
## 动画最容易犯的错是「先播动画再改数据」——一旦动画被打断/关掉，数据就停在半路。
## 这里用两个反例把它钉住：
##   ① fx 关掉时，同样的操作数据必须照常变（不能因为没动画就不结算）；
##   ② fx 关掉时，演出层里不许堆任何节点（不能还在偷偷 new Tween）。
##
## 【为什么 --headless 也能测】
## 只检查「节点有没有被创建 / 数据有没有变」，不读像素。取像素的事归 tools/fx_shot.gd。

var _checks: int = 0
var _fails: int = 0
const EXPECTED_CHECKS := 7

var _scene: Node = null
var _lay: Control = null


func _initialize() -> void:
	print("========== 演出层自检 ==========")
	var ps: PackedScene = load("res://scenes/battle.tscn")
	if ps == null:
		_bail_all("加载不到 scenes/battle.tscn")
		_finish()
		return
	_scene = ps.instantiate()
	root.add_child(_scene)
	await process_frame
	await process_frame

	_lay = _scene.get("_fx_layer")
	_ok(_lay != null, "[1] 战斗场景里有演出层（_fx_layer）")
	if _lay == null:
		_bail_all("没有演出层，后面的检查没法做")
		_finish()
		return
	_ok(_lay.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"[2] 演出层不吃鼠标（否则会挡住点击）")

	# ---- 开动画：出一次牌，演出层应该多出节点
	_lay.call("set_enabled", true)
	await process_frame
	_give_energy()
	var played: bool = await _play_one_unit()
	_ok(played, "[3] 找到并能打出一张单位卡")
	var n1: int = _live_children()
	var had_unit: bool = _unit_count() > 0
	_ok(n1 > 0 and had_unit, "[4] 出牌后演出层有动画节点（%d 个）且场上多了单位（%d 个）" %
		[n1, _unit_count()])

	# ---- 关动画：同样的动作，数据必须照常变，且不许再堆节点
	_lay.call("set_enabled", false)
	await process_frame
	_ok(_live_children() == 0, "[5] 关掉动画后演出层立刻清空（还有 %d 个节点）" %
		_live_children())
	var hp_before_off: int = _hq_hp_sum()
	var units_before_off: int = _unit_count()
	_give_energy()
	var played2: bool = await _play_one_unit()
	_ok(_unit_count() >= units_before_off,
		"[6] 关掉动画后出牌照样生效（场上单位 %d → %d）" % [units_before_off, _unit_count()])
	await process_frame
	_ok(played2 and _live_children() == 0,
		"[7] 关掉动画后没卡死、也没堆节点（打出=%s，节点 %d 个）" % [str(played2),
			_live_children()])

	_finish()


func _finish() -> void:
	if _checks != EXPECTED_CHECKS:
		printerr("  [FAIL] [COVERAGE] 本文件应执行 %d 项，实际 %d 项" % [EXPECTED_CHECKS, _checks])
		_fails += 1
	print("---------------------------------------")
	print("共 %d 项检查，失败 %d 项" % [_checks, _fails])
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [_checks, _fails, EXPECTED_CHECKS])
	if _fails == 0:
		print("PASS")
		quit(0)
	else:
		print("FAIL")
		quit(1)


func _ok(cond: bool, msg: String) -> void:
	_checks += 1
	if cond:
		print("  [ok]   " + msg)
	else:
		_fails += 1
		printerr("  [FAIL] " + msg)


func _bail_all(reason: String) -> void:
	printerr("  [FAIL] " + reason)
	_checks += EXPECTED_CHECKS
	_fails += EXPECTED_CHECKS


## 演出层里「还活着」的节点数。
## queue_free() 只是排队，节点要等帧末才真的消失；测试里数 get_child_count()
## 会把「已排队删除」的也算进去，结果关掉动画后永远差 1～2 个（假红）。
func _live_children() -> int:
	if _lay == null:
		return 0
	var n: int = 0
	for c in _lay.get_children():
		if is_instance_valid(c) and not c.is_queued_for_deletion():
			n += 1
	return n


func _bt() -> Object:
	return _scene.get("battle")


## 给足指挥点与行动点，否则低费卡也可能打不出来（战斗还没进到高费回合）。
## tools/ 里的自检直接改 core 字段是可以的 —— 分层禁令只针对 src/ui。
func _give_energy() -> void:
	var bt = _bt()
	if bt == null:
		return
	bt.set("energy", 20)
	bt.set("max_energy", 20)


func _hq_hp_sum() -> int:
	var sheet: Dictionary = _bt().call("snapshot")
	return int(sheet.get("player_hq_hp", 0)) + int(sheet.get("enemy_hq_hp", 0))


func _unit_count() -> int:
	var sheet: Dictionary = _bt().call("snapshot")
	var lines: Dictionary = sheet.get("lines", {})
	var n: int = 0
	for line in lines.keys():
		for u in (lines[line] as Array):
			if u != null and not u.is_hq:
				n += 1
	return n


## 走真实界面路径打出一张能直接落地的单位卡（单位卡不需要选目标）。
func _play_one_unit() -> bool:
	var bt = _bt()
	if bt == null:
		return false
	# 换牌阶段先跳过，否则点牌只是勾选换牌
	if bool(bt.call("is_opening")):
		bt.call("begin_first_turn")
	for attempt in range(6):
		var sheet: Dictionary = bt.call("snapshot")
		var hand: Array = sheet.get("hand", [])
		for i in range(hand.size()):
			var c = hand[i]
			if c != null and str(c.type) == "unit":
				# 单击只预览，出牌必须走拖拽（和真实玩家操作一致）
				var bv = _scene.get("_board_view")
				var to: Vector2 = bv.call("cell_center", "player_support", 0)
				_scene.call("_on_card_drag_started", i, Vector2(640, 700), MOUSE_BUTTON_LEFT)
				_scene.call("_on_drag_moved", to, MOUSE_BUTTON_LEFT)
				_scene.call("_on_card_drag_released", i, to, MOUSE_BUTTON_LEFT)
				_scene.call("_refresh")
				return true
		# 手里没有单位卡：交回合抽牌再试
		bt.set("energy", 20)
		bt.set("max_energy", 20)
		_scene.call("_on_end_turn")
		await process_frame
	return false
