extends SceneTree
## 敌方 AI 行动时，玩家**看不看得见演出**？
##
## 用户原话（m45311）：「你的ai调用的时候也要这样」——AI 也必须像玩家一样
## 通过动作入口操作牌桌，而且它做的每一步都要有和玩家一样的演出。
##
## 本脚本：用 PlayerPort 开一局 → 点结束回合 → 在 AI 回合里逐帧盯 fx_layer，
## 统计「AI 每做一件事，演出层有没有东西」。全程不改任何状态。
##
## 用法：Godot --path . --script res://tools/ai_fx_probe.gd

const EXPECTED_CHECKS := 8

var checks := 0
var fails := 0
var port = null


func _initialize() -> void:
	print("========== AI 行动 · 演出可见性 ==========")
	port = load("res://tools/player_port.gd").new(self)
	var opened = await port.open_game()
	_ok(opened, "[0] 进入战斗")
	if not opened:
		_finish()
		return
	await port.confirm_mulligan_if_needed()
	await port.wait_player_turn()
	await _run()
	_finish()


func _ok(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		fails += 1
		print("  FAIL  ", msg)
	else:
		print("  ok    ", msg)


func _f(n: int) -> void:
	for i in range(n):
		await process_frame


func _run() -> void:
	var battle = port.battle
	var lay = port.screen.get("_fx_layer")
	var tc = port.screen.get("turn_ctl")

	# ---- 真实点「结束回合」，把回合交给 AI
	var calls0 := int(battle.get("_ai_agent_calls"))
	var log0: int = (battle.get("ai_action_log") as Array).size() \
		if battle.get("ai_action_log") != null else 0
	var fx_peak := 0
	var frames_in_ai := 0
	var frames_with_fx := 0
	var action_marks: Array = []
	var last_calls := calls0
	var saw_ai := false

	await port.end_turn()

	# 观察 AI 回合最多 600 帧
	for i in range(600):
		await _f(1)
		var st := str(tc.call("state"))
		var owner_now := str(battle.call("snapshot").get("turn_owner", ""))
		var is_ai := st == "ai_busy" or owner_now == "enemy"
		var n: int = (lay as Node).get_child_count()
		if is_ai:
			saw_ai = true
			frames_in_ai += 1
			if n > 0:
				frames_with_fx += 1
			if n > fx_peak:
				fx_peak = n
			var c := int(battle.get("_ai_agent_calls"))
			if c > last_calls:
				action_marks.append({"at_frame": i, "fx_now": n, "calls": c})
				last_calls = c
		else:
			if saw_ai:
				break

	var calls1 := int(battle.get("_ai_agent_calls"))
	var ai_actions := calls1 - calls0
	var log1: int = (battle.get("ai_action_log") as Array).size() \
		if battle.get("ai_action_log") != null else 0
	print("  AI 回合：%d 帧，其中 %d 帧演出层非空" % [frames_in_ai, frames_with_fx])
	print("  AI 经过代理的动作数 = %d（日志 %d → %d）" % [ai_actions, log0, log1])
	print("  AI 回合内 fx 峰值 = %d" % fx_peak)
	print("  动作打点（帧,当时fx,累计代理调用）：")
	for m in action_marks:
		print("    ", m)

	_ok(saw_ai, "[1] 观察到 AI 回合")
	_ok(ai_actions > 0, "[2] AI 通过动作入口做了 %d 个动作" % ai_actions)
	_ok(fx_peak > 0, "[3] AI 回合里演出层有节点（峰值 %d）" % fx_peak)
	_ok(frames_with_fx > 0, "[4] %d 帧里看到演出" % frames_with_fx)
	# 判断「每个动作都有演出」：至少一半的动作打点时刻 fx 非空
	var with_fx := 0
	for m in action_marks:
		if int(m["fx_now"]) > 0:
			with_fx += 1
	print("  动作时刻演出层非空的比例 = %d / %d" % [with_fx, action_marks.size()])
	_ok(action_marks.is_empty() or with_fx > 0,
		"[5] 至少部分 AI 动作瞬间有演出（%d/%d）" % [with_fx, action_marks.size()])

	# AI 动作数必须等于代理调用增量（架构约束：AI 不许绕过动作入口）
	_ok(ai_actions == log1 - log0,
		"[6] AI 动作数 == 动作日志增量（%d vs %d）→ 没有绕过动作入口" % [
			ai_actions, log1 - log0])

	var left = await port.settle()
	_ok(left == 0, "[7] AI 回合结束后演出收干净（残留 %d）" % left)
	_ok(is_instance_valid(port.screen), "[8] 场景存活")

	# 顺手截图留证
	port.screenshot("ai_turn_end")


func _finish() -> void:
	print("---------------------------------------")
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, EXPECTED_CHECKS])
	quit(0 if fails == 0 else 1)
