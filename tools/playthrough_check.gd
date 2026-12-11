extends SceneTree
## 完整可玩性冒烟：从主菜单真实点进去，完整打完一局（玩家侧用 AI 代打），
## 检查整条链路没有断点 —— 这是用户「验收其他功能」最关心的一件事。
##
## 与 ui_long_play 的区别：那个只走 4 回合，这里一局打到分出胜负。
var checks := 0
var fails := 0
var _scene: Control = null
var _t := 0
var _started := false
var _turn_marks: Array = []


func _initialize() -> void:
	print("========== 完整对局冒烟（打到分出胜负） ==========")
	_scene = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_scene)


func _process(_d: float) -> bool:
	_t += 1
	if _t < 4:
		return false
	var bt = _scene.get("battle")
	if bt == null:
		return false
	if not _started:
		if bool(bt.call("is_opening")):
			_scene.call("_confirm_mulligan")
		# 双方都交给 AI，跑一整局
		bt.set("ai_sides", {"player": true, "enemy": true})
		_started = true
		return false
	# 每帧推一步，直到结束
	if bool(bt.call("is_over")):
		_finish(bt)
		return false
	if _turn_marks.size() < 400:
		_turn_marks.append(int(bt.get("turn")))
		if not bool(bt.call("ai_step")):
			# ai_step 返回 false 但没结束 → 可能卡住
			if _turn_marks.size() > 40:
				var same := true
				for i in range(1, 20):
					if _turn_marks[_turn_marks.size() - i] != _turn_marks[_turn_marks.size() - 1]:
						same = false
				if same:
					_ok(false, "[!] ai_step 连续 20 帧无进展且未结束（卡死）turn=%d" % int(bt.get("turn")))
					_finish(bt)
					return false
	return false


func _finish(bt) -> void:
	var st: Dictionary = bt.call("snapshot")
	print("  最终：turn=%d outcome=%s 我方总部=%d 敌方总部=%d 手牌=%d 牌库=%d" % [
		int(st.get("turn", 0)), str(st.get("outcome", "?")),
		int(st.get("player_hq_hp", 0)), int(st.get("enemy_hq_hp", 0)),
		(st.get("hand", []) as Array).size(), int(st.get("deck_left", 0))])
	_ok(bool(st.get("is_over", false)), "[1] 一局能正常结束（不卡死）")
	_ok(str(st.get("outcome", "")) in ["WIN", "LOSE"], "[2] 结果是 WIN 或 LOSE：%s" % str(st.get("outcome", "")))
	_ok(int(st.get("turn", 0)) >= 3, "[3] 回合数合理（>=3）：%d" % int(st.get("turn", 0)))
	_ok(int(st.get("turn", 0)) <= 60, "[4] 回合数不过长（<=60）：%d" % int(st.get("turn", 0)))
	var lg: Array = st.get("log_lines", [])
	_ok(lg.size() > 20, "[5] 战报有足够内容（>=20 行）：%d" % lg.size())
	# 战报里不能有格式化错误
	var bad := 0
	for l in lg:
		if str(l).find("String formatting error") >= 0 or str(l).find("not all arguments") >= 0:
			bad += 1
	_ok(bad == 0, "[6] 战报里没有格式化错误：%d 条" % bad)
	_finish_out()


func _ok(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  [ok]   ", msg)
	else:
		fails += 1
		print("  [FAIL] ", msg)


func _finish_out() -> void:
	print("CHECKS=%d FAILS=%d" % [checks, fails])
	quit(0 if fails == 0 else 1)
