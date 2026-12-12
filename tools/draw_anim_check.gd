extends SceneTree
## 抽牌动画 / 结算面板出场：走真实 UI 回调的取证脚本。
##
## 背景：`_animate()` 原来是按「单位身份 + 血量/护盾/攻击」对账的，
## 手牌数量变化根本不在对账范围里 —— 所以抽牌一直没有演出
## （玩家看到的是「牌库数字跳一下，手里凭空多一张牌」）。
## 本脚本证明三件事：
##   [1] 抽一张牌之后，fx_layer 里真的出现了 card_draw 的节点
##   [2] 这些节点会自己收干净（残留 0）
##   [3] 结算面板出现时是淡入的（首帧 alpha < 1），不是「瞬间怼上来」
##
## 用法（**不能 --headless**，要真渲染）：
##   Godot --path . --script res://tools/draw_anim_check.gd
## 末行 CHECKS=n FAILS=m EXPECTED=n

const EXPECTED_CHECKS := 9

var checks := 0
var fails := 0
var _scene: Node = null
var _battle = null
var _lay = null


func _initialize() -> void:
	print("========== 抽牌 / 结算 演出取证 ==========")
	_scene = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_scene)
	await process_frame
	await process_frame
	await _run()
	_finish()


func _ok(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		fails += 1
		print("  FAIL  ", msg)
	else:
		print("  ok    ", msg)


func _kids() -> int:
	if _lay == null or not is_instance_valid(_lay):
		return -1
	return _lay.get_child_count()


func _run() -> void:
	_battle = _scene.get("battle")
	_lay = _scene.get("_fx_layer")
	_ok(_battle != null and _lay != null, "[1] battle / fx_layer 就绪")
	if _battle == null or _lay == null:
		return
	if bool(_battle.call("is_opening")):
		_battle.call("begin_first_turn")
	_battle.set("energy", 99)
	_battle.set("max_energy", 99)
	# AI 全关：只测 UI 演出，不要 AI 插进来打乱帧数
	_battle.set("ai_sides", {"player": false, "enemy": false})
	await process_frame

	# ---------------- [2] 抽牌：走 _animate 的真实路径
	var base := _kids()
	var before: Dictionary = _scene.call("_fx_state")
	# 直接给玩家塞一张牌（core 的 draw 会顺手打日志，这里只要手牌 +1）
	_battle.call("_draw_into", "player", 1)
	var after: Dictionary = _scene.call("_fx_state")
	var bhand := int(before.get("hand_n", -1))
	var ahand := int(after.get("hand_n", -1))
	_ok(ahand == bhand + 1, "[2] 手牌确实 +1（%d → %d）" % [bhand, ahand])
	_scene.call("_animate", before, after)
	await process_frame
	var peak := _kids()
	_ok(peak > base, "[3] 抽牌瞬间有特效节点（峰值 %d，基线 %d）" % [peak, base])
	var img: Image = root.get_texture().get_image()
	img.save_png("logs/draw_check_f03.png")

	# ---------------- [4] 收尾
	var settled := await _wait_settle()
	_ok(settled == 0, "[4] 抽牌演出播完自动清空（残留 %d）" % settled)

	# ---------------- [5] 结算面板：淡入首帧 alpha 应 < 1
	# `_update_result` 判的是 sheet["is_over"]（走 turn_controller._is_over_of），
	# 不是 outcome —— 只造 outcome 字段它不会弹。
	_scene.call("_update_result", {"is_over": true, "outcome": "WIN",
		"player_hq_hp": 0, "enemy_hq_hp": 20})
	await process_frame
	var layer = _scene.get("_result_layer")
	_ok(layer != null and is_instance_valid(layer), "[5] 结算层已创建")
	if layer != null and is_instance_valid(layer):
		var a0: float = (layer as Control).modulate.a
		_ok(a0 < 0.99, "[6] 结算层是淡入出现的（首帧 alpha=%.2f < 1）" % a0)
		var box = _scene.get("_result_box")
		_ok(box != null and is_instance_valid(box) and (box as Control).scale.x < 1.0,
			"[7] 结算面板从小于 1 倍弹入（scale=%.2f）" %
			((box as Control).scale.x if box != null and is_instance_valid(box) else 1.0))
		# 等演出结束应该变成完全不透明
		var waited := 0
		while waited < 40 and is_instance_valid(layer) and (layer as Control).modulate.a < 0.99:
			await process_frame
			waited += 1
		var a1: float = (layer as Control).modulate.a if is_instance_valid(layer) else 1.0
		_ok(a1 >= 0.99, "[8] 结算层淡入完成（alpha=%.2f）" % a1)
		var img2: Image = root.get_texture().get_image()
		img2.save_png("logs/result_check_f12.png")

	# ---------------- [9] 结算层清理
	_scene.call("_update_result", {"is_over": false, "outcome": "RUNNING",
		"player_hq_hp": 5, "enemy_hq_hp": 5})
	await process_frame
	_ok(_scene.get("_result_layer") == null, "[9] 非结算态会清掉结算层")


func _wait_settle() -> int:
	var t0 := Time.get_ticks_msec()
	var zero := 0
	while true:
		await process_frame
		var n := _kids()
		if n <= 0:
			zero += 1
			if zero >= 4:
				return 0
		else:
			zero = 0
		if Time.get_ticks_msec() - t0 > 3000:
			return _kids()
	return _kids()


func _finish() -> void:
	print("---------------------------------------")
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, EXPECTED_CHECKS])
	if checks != EXPECTED_CHECKS:
		print("  WARN  实际断言数 %d != EXPECTED %d" % [checks, EXPECTED_CHECKS])
	quit(0 if fails == 0 else 1)
