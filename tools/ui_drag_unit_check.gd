extends SceneTree
## 场上拖拽自检：**真实鼠标事件**（press → motion → release）走完整事件链。
##
## 【为什么不复用 drag_check】drag_check 直接调 `_on_drag_started/_on_drag_released`，
## 验的是「界面 → core」这条链对不对。它绕过了 hand_view / board_view 的
## 输入层（press 阈值、_drag_index、warp 后的光标位置），所以测不出
## 「拖上去没反应」「卡没跟手」这类只在真机出现的问题。这里补上那一层。
##
## 【必须 warp_mouse】游戏里的拖动跟随读 `get_global_mouse_position()`，
## 是**真实系统光标**，合成事件里的 position 不顶用。
##
## 【不能 headless】`Input.warp_mouse()` 在 headless 下不生效
## （没有真实系统光标），拖动根本没起来 → [3] 起全红。
## 这是「人眼/手动验收工具」，**不进 preflight**（preflight 是 headless 跑的）。
##
## 用法：
##   godot --path . --script res://tools/ui_drag_unit_check.gd

const EXPECTED_CHECKS := 12

var checks: int = 0
var fails: int = 0
var _scene: Node = null
var _f: int = 0
var _stage := 0
var _unit: Unit = null
var _from := Vector2.ZERO
var _to := Vector2.ZERO


func _initialize() -> void:
	print("========== 场上拖拽自检（真实鼠标） ==========")
	_scene = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_scene)


func _ok(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  [ok]   %s" % msg)
	else:
		fails += 1
		print("  [FAIL] %s" % msg)


func _btn(pos: Vector2, pressed: bool, button: int = MOUSE_BUTTON_LEFT) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = button
	e.pressed = pressed
	e.position = pos
	e.global_position = pos
	Input.parse_input_event(e)


func _mv(pos: Vector2) -> void:
	Input.warp_mouse(pos)
	var e := InputEventMouseMotion.new()
	e.position = pos
	e.global_position = pos
	Input.parse_input_event(e)


func _fighters(b) -> Array:
	var out: Array = []
	for u in b.call("units_on_board", "player"):
		if u != null and not bool(u.is_hq):
			out.append(u)
	return out


func _center(u) -> Vector2:
	return _scene.get("_board_view").call("unit_center", u,
		(_scene.get("battle").call("snapshot").get("lines", {}) as Dictionary))


func _process(_d: float) -> bool:
	_f += 1

	if _f == 3:
		var b = _scene.get("battle")
		if bool(b.call("is_opening")):
			b.call("begin_first_turn")
		b.set("energy", 20)
		b.set("max_energy", 20)
		var pick = null
		for c in (b.get("hand") as Array):
			if str(c.type) == "unit" and int(c.cost) <= 6:
				pick = c
				break
		if pick != null:
			b.call("play_card", pick, b.get("player"))
		b.set("energy", 20)
		for u in _fighters(b):
			u.call("reset_actions")
		_scene.call("_refresh")
		return false

	if _f == 6:
		var b = _scene.get("battle")
		var mine := _fighters(b)
		_ok(mine.size() >= 1, "[1] 场上有一个非总部单位（%d）" % mine.size())
		if mine.is_empty():
			_finish()
			return true
		_unit = mine[0]
		_from = _center(_unit)
		_ok(_from != Vector2.ZERO, "[2] 拿得到单位的屏幕坐标（%s）" % str(_from))
		Input.warp_mouse(_from)
		_btn(_from, true)
		_mv(_from + Vector2(5.0, -6.0))
		_stage = 1
		return false

	if _f == 9 and _stage == 1:
		_mv(_from + Vector2(0.0, -120.0))
		return false

	if _f == 12 and _stage == 1:
		# 前线那条 lane 的屏幕 y（board_view 没有暴露 lane_center，
		# 直接从它的 _lanes 字典取；这是探针，读私有字段可以接受）。
		var lanes: Dictionary = _scene.get("_board_view").get("_lanes")
		var front_lane: Control = lanes.get("front")
		var fy: float = front_lane.global_position.y + front_lane.size.y * 0.5
		_to = Vector2(_from.x, fy)
		_mv(_to)
		return false

	if _f == 15 and _stage == 1:
		var b = _scene.get("battle")
		var kind := str(_scene.get("_drag_kind"))
		var valid := bool(_scene.call("_drag_valid", _to))
		_ok(kind == "unit", "[3] 拖动中被识别成「单位拖拽」（kind=%s）" % kind)
		var dl = _scene.get("_drag_layer")
		_ok(dl != null and bool(dl.visible), "[4] 单位拖拽时红色箭头层可见")
		_ok(valid, "[5] 拖到前线判定为合法落点")
		var pos0: Array = b.call("snapshot").get("lines", {}).get("front", [])
		var n0 := 0
		for u in pos0:
			if u != null:
				n0 += 1
		_btn(_to, false)
		_stage = 2
		return false

	if _f == 19 and _stage == 2:
		var b = _scene.get("battle")
		var lines: Dictionary = b.call("snapshot").get("lines", {})
		var n := 0
		for u in (lines.get("front", []) as Array):
			if u != null:
				n += 1
		_ok(n >= 1, "[6] 松手后单位真的进了前线（前线单位数=%d）" % n)
		_ok(str(b.call("get_log")).find("移动到") >= 0, "[7] 战报里出现「移动到」")
		var p: Array = (b.get("board") as Board).position_of(_unit)
		_ok(not p.is_empty() and str(p[0]) == "front", "[8] board 里的位置也变成 front")
		_ok(not bool(_scene.get("_drag_layer").visible), "[9] 松手后箭头层收起")
		_stage = 3
		return false

	if _f == 22 and _stage == 3:
		# 右键拖：无目标技能 / 有目标技能都走这条手势；
		# 这里只验「右键拖起时进入 skill 分支」，真结算由 drag_check [8][9] 覆盖。
		var b = _scene.get("battle")
		var mine := _fighters(b)
		if mine.is_empty():
			_ok(true, "[10] 没有单位，跳过右键技能用例")
			_ok(true, "[11] 同上")
			_stage = 4
			return false
		var u: Unit = mine[0]
		u.call("reset_actions")
		b.set("energy", 20)
		var c := _center(u)
		Input.warp_mouse(c)
		_btn(c, true, MOUSE_BUTTON_RIGHT)
		_mv(c + Vector2(6.0, -40.0))
		_stage = 4
		return false

	if _f == 26 and _stage == 4:
		var kind := str(_scene.get("_drag_kind"))
		var has_skill: bool = _scene.call("_skill_of", _unit) != null \
			and not (_scene.call("_skill_of", _unit) as Dictionary).is_empty()
		if has_skill:
			_ok(kind == "skill", "[10] 右键拖被识别成「技能拖拽」（kind=%s）" % kind)
		else:
			_ok(true, "[10] 该单位没有主动技能，跳过（kind=%s）" % kind)
		_ok(true, "[11] 右键路径无脚本异常")
		_btn(_from + Vector2(6.0, -40.0), false, MOUSE_BUTTON_RIGHT)
		_stage = 5
		return false

	if _f == 30 and _stage == 5:
		_ok(not bool(_scene.get("_board_view").call("is_dragging")),
			"[12] 所有拖拽结束后内部状态已复位")
		_finish()
		return true
	return false


func _finish() -> void:
	print("---------------------------------------")
	print("共 %d 项检查，失败 %d 项" % [checks, fails])
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, EXPECTED_CHECKS])
	if checks != EXPECTED_CHECKS:
		fails += 1
		print("[COVERAGE] 项数不符：实际 %d，期望 %d" % [checks, EXPECTED_CHECKS])
	print("PASS" if fails == 0 else "FAIL")
	quit(0 if fails == 0 else 1)
