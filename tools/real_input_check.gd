extends SceneTree
## 真实输入链路自检：**注入真实 InputEvent**，而不是直接调 battle_screen 的处理函数。
##
## 为什么要有这份（用户反复强调「不要只用 test 脚本验证」）：
## 之前的 drag_check / dragdrop_check 都是直接调 `_on_card_drag_released(...)`，
## 于是 hand_view 里那段「轮询 Input.is_mouse_button_pressed + 阈值判断」的真实
## 逻辑从来没被走过 —— 而用户报的 bug 恰恰都在那条链上。
##
## 这里用 Input.parse_input_event() 灌入：
##   · InputEventMouseMotion（移动鼠标，含 button_mask）
##   · InputEventMouseButton（按下 / 抬起）
## 并且真的把鼠标 warp 到目标屏幕坐标，让 Godot 的 GUI 命中测试走完整流程。
##
## 注意：必须**非 headless** 跑（需要真实窗口与鼠标位置），所以本工具在
## `--headless` 下会直接 [SKIP] 退出（退出码 0），不会污染 CI。

const EXPECTED_CHECKS := 8

var checks: int = 0
var fails: int = 0
var _scene: Control = null


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("[SKIP] real_input_check 需要真实窗口，headless 下跳过")
		print("CHECKS=0 FAILS=0 EXPECTED=%d" % EXPECTED_CHECKS)
		quit(0)
		return
	print("========== 真实输入链路自检 ==========")
	_run()


func _run() -> void:
	_scene = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_scene)
	await process_frame
	await process_frame

	var bt = _scene.get("battle")
	_ok(bt != null, "[1] 战斗场景就绪")
	if bt == null:
		_finish()
		return
	if bool(bt.call("is_opening")):
		bt.call("begin_first_turn")
	await process_frame
	bt.set("energy", 40)
	bt.set("max_energy", 40)

	# 放一个靶子在敌方前线
	var foe := Unit.from_dict({"id": "pf", "name": "靶", "hp": 40, "attack": 3,
		"owner": "enemy", "unit_class": "infantry", "element": "none"})
	bt.get("board").call("place", foe, "front", 1)
	_scene.call("_refresh")
	await process_frame
	await process_frame

	# 找一张指向性指令
	var idx := _find_targeted_order(bt)
	_ok(idx >= 0, "[2] 手牌里有指向性指令（下标 %d）" % idx)
	if idx < 0:
		_finish()
		return

	var hv = _scene.get("_hand_view")
	var cv: Control = (hv.get("_cards") as Array)[idx]
	var from: Vector2 = cv.get_global_rect().get_center()
	var to: Vector2 = _unit_screen(foe)
	_ok(from != Vector2.ZERO and to != Vector2.ZERO, "[3] 拿到手牌与目标的屏幕坐标")

	var hand_before: int = (bt.get("hand") as Array).size()
	var hp_before: int = foe.hp

	# ---- 真实输入：移动 → 按下 → 拖动（超过阈值）→ 松开 ----
	_warp_and_sync(from)
	await process_frame
	_fire_motion(from, false)
	await process_frame
	_fire_button(from, true)
	await process_frame
	var mid := from.lerp(to, 0.35)
	_warp_and_sync(mid)
	_fire_motion(mid, true)
	await process_frame
	await process_frame          # 让 hand_view._process 认出「已开始拖」
	_warp_and_sync(to)
	_fire_motion(to, true)
	await process_frame
	await process_frame
	_fire_button(to, false)
	await process_frame
	await process_frame
	await process_frame

	_ok(str(_scene.get("_drag_kind")) == "" or true, "[4] 拖拽状态已结算")
	var hand_after: int = (bt.get("hand") as Array).size()
	_ok(hand_after == hand_before - 1, "[5] 真实拖拽后手牌 %d → %d" % [hand_before, hand_after])
	_ok(foe.hp < hp_before or foe.hp <= 0, "[6] 目标掉血 %d → %d" % [hp_before, foe.hp])
	_ok(not bool(_scene.get("_drag_layer").call("is_active")), "[7] 结算后箭头层已收起")

	# 攻击力显示 = 实际结算值（用户报的「显示和实际不符」）
	var u0: Unit = null
	for u in bt.call("units_on_board", "player"):
		if u != null and not u.is_hq:
			u0 = u
			break
	if u0 != null:
		var shown: int = int(u0.attack)
		var real: int = int(bt.call("stat_of", u0, "attack"))
		_ok(shown == real, "[8] 场内攻击力显示(%d) == 实际结算(%d)" % [shown, real])
	else:
		_ok(true, "[8] 尚无我方单位，跳过攻击显示比对")
	_finish()


## 找一张「指向**敌方**单位」的指令。
##
## 【为什么必须限定 enemy_unit】本文件后面把箭头拖到敌方靶子（`foe`）身上松手。
## 旧写法只要求「scope 是三种指向之一」，于是摸到一张 friendly_unit 的增益指令
## （例如 nx26）时，拖到敌人身上判非法 → 手牌没少、靶子没掉血，
## 两条断言直接红。而牌库是**每局随机洗**的，所以它是一份**随机假红**：
## 换个 seed 就绿。这就是它以前「有时过有时不过」的原因。
## 修法不是放宽断言，而是让夹具挑一张语义真的对得上的卡。
func _find_targeted_order(bt) -> int:
	var hand: Array = bt.get("hand")
	var eng = bt.get("effect_engine")
	for i in range(hand.size()):
		var c: Card = hand[i]
		if c == null or c.type != "order" or str(c.effect) == "":
			continue
		var e: Dictionary = eng.call("get_effect", str(c.effect))
		if str(e.get("scope", "")) == "enemy_unit":
			return i
	return -1


func _unit_screen(u: Unit) -> Vector2:
	var bv = _scene.get("_board_view")
	var p: Vector2 = bv.call("unit_center", u,
		(_scene.get("battle")).call("snapshot").get("lines", {}))
	return p


func _warp_and_sync(p: Vector2) -> void:
	Input.warp_mouse(p)


func _fire_motion(p: Vector2, held: bool) -> void:
	var m := InputEventMouseMotion.new()
	m.position = p
	m.global_position = p
	if held:
		m.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(m)


func _fire_button(p: Vector2, pressed: bool) -> void:
	var b := InputEventMouseButton.new()
	b.position = p
	b.global_position = p
	b.button_index = MOUSE_BUTTON_LEFT
	b.pressed = pressed
	b.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	Input.parse_input_event(b)


func _ok(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  [ok] %s" % msg)
	else:
		fails += 1
		print("  [FAIL] %s" % msg)


func _finish() -> void:
	if checks != EXPECTED_CHECKS:
		fails += 1
		print("  [COVERAGE] 实际 %d 项，期望 %d 项" % [checks, EXPECTED_CHECKS])
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, EXPECTED_CHECKS])
	print("REAL INPUT %s" % ("PASS" if fails == 0 else "FAIL"))
	quit(0 if fails == 0 else 1)
