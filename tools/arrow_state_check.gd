extends SceneTree
## 指向型指令的箭头合法性：核心判据是「UI 的 _drag_valid 与 core 的 legal_targets 一致」。
##
## 【为什么必须有这个脚本】用户报的关键交互是「拖指令卡 → 卡弹出不动 → 箭头跟随鼠标
## → 合法红 / 非法灰」。这条链路的合法性有两份实现（UI 的 _scope_ok、core 的
## legal_targets + hq_target_forbidden），历史上已经漂移过一次：UI 无条件拒绝总部，
## 而蒙德总部技能正是给自己总部加身材 —— 箭头永远灰、core 却认合法。
##
## 断言口径：对**每一个** core 给出来的合法目标，UI 必须判 valid；
## 对每个明显不合法的地方（屏幕空白），UI 必须判 invalid。

const EXPECTED_CHECKS := 9

var checks := 0
var fails := 0
var _scene: Node = null
var _frames := 0
var _order_idx := -1
var _from := Vector2.ZERO
var _legal: Array = []

func _initialize() -> void:
	_scene = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_scene)

func _ok(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		fails += 1
		print("  FAIL  ", msg)
	else:
		print("  ok    ", msg)

func _btn(pos: Vector2, pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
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

func _process(_d: float) -> bool:
	_frames += 1
	if _frames == 3:
		var b = _scene.get("battle")
		if bool(b.call("is_opening")):
			b.call("begin_first_turn")
		b.set("energy", 10); b.set("max_energy", 10)
		_scene.call("_refresh")
		return false
	if _frames == 6:
		var hv = _scene.get("_hand_view")
		var b2 = _scene.get("battle")
		var sheet = b2.call("snapshot")
		var hand: Array = sheet.get("hand", [])
		for i in range(hand.size()):
			var c = hand[i]
			if c == null:
				continue
			if str(c.get("type")) == "order" and bool(_scene.call("_card_is_targeted", c)):
				_order_idx = i
				break
		_ok(_order_idx >= 0, "[1] 找到一张指向型指令（index=%d）" % _order_idx)
		if _order_idx < 0:
			print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, EXPECTED_CHECKS])
			quit(1)
			return true
		var cs: Array = hv.get("_cards")
		var v = cs[_order_idx]
		_from = v.global_position + Vector2(56.0, 120.0)
		Input.warp_mouse(_from)
		_btn(_from, true)
		_mv(_from + Vector2(6.0, 6.0))
		return false
	if _frames == 8:
		# hand_view 是**轮询式**拖拽：必须位移 > DRAG_THRESHOLD(10px) 且再过一帧
		# 它的 _process 才会 emit card_drag_started。只挪 6,6（=8.49px）永远起不来。
		_mv(_from + Vector2(40.0, -30.0))
		return false
	if _frames == 10:
		var dl = _scene.get("_drag_layer")
		_ok(bool(dl.get("_active")), "[2] 拖指令卡时箭头已激活")
		_ok(bool(dl.visible), "[3] 箭头层可见")
		var from = dl.get("_from")
		_ok(typeof(from) == TYPE_VECTOR2 and (from as Vector2).y > 700.0,
			"[4] 箭头起点在卡的下沿（y=%.1f）" % (from as Vector2).y)
		var b3 = _scene.get("battle")
		var sheet2 = b3.call("snapshot")
		_legal = b3.call("legal_targets", sheet2.get("hand", [])[_order_idx])
		_ok(_legal.size() > 0, "[5] core 给出了合法目标（%d 个）" % _legal.size())
		# 不合法处：屏幕右上角空白
		_mv(Vector2(1240.0, 40.0))
		return false
	if _frames == 14:
		var dl2 = _scene.get("_drag_layer")
		_ok(not bool(dl2.get("_valid")), "[6] 指到空白处 → 箭头判非法（灰）")
		# 逐个合法目标：UI 必须与 core 一致
		var b4 = _scene.get("battle")
		var bv = _scene.get("_board_view")
		var sheet3 = b4.call("snapshot")
		var bad := 0
		var aimed := 0
		for t in _legal:
			if not (t is Unit):
				continue
			var u: Unit = t
			# 总部不在 _order 里，unit_center_sheet 对它恒返回 ZERO，必须走 hq_center。
			var p = bv.call("unit_center_sheet", sheet3, u)
			if u.is_hq:
				p = bv.call("hq_center",
					"player_support" if str(u.owner) == "player" else "enemy_support")
			if p == Vector2.ZERO:
				continue
			_mv(p)
			aimed += 1
			# 同步问一次 UI 的判据（箭头 update_to 在同一帧已跑过）
			var valid = _scene.call("_drag_valid", p)
			if not bool(valid):
				bad += 1
				print("    drift: core 认合法但 UI 判非法 -> ", str(u.display_name))
		_ok(aimed > 0, "[7] 至少瞄到一个 core 认可的合法目标（%d 个）" % aimed)
		_ok(bad == 0, "[8] UI 合法判据与 core 完全一致（漂移 %d 条）" % bad)
		return false
	if _frames == 18:
		# 【截图必须晚一帧】root.get_texture() 拿到的是**上一帧已渲染**的画面，
		# 在同一个 _process 里「先 _mv 再截图」抓到的是瞄准之前的旧帧（灰箭头）。
		# 这里已经过了至少 1 帧，箭头按合法目标重画过了。
		var dl3 = _scene.get("_drag_layer")
		_ok(bool(dl3.get("_valid")), "[9] 瞄准合法目标 → 箭头判合法（红）")
		var img := root.get_texture().get_image()
		if img != null:
			img.save_png("logs/arrow_valid_fresh.png")
			print("[SHOT] -> logs/arrow_valid_fresh.png")
		print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, EXPECTED_CHECKS])
		quit(0)
		return true
	return false
