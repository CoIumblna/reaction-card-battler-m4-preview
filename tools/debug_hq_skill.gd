extends SceneTree
## 为什么「右键拖总部放指向性总部技能」失败？（hq_mondstadt = 自由之风，scope=friendly_unit）

var port = null


func _initialize() -> void:
	port = load("res://tools/player_port.gd").new(self)
	await port.open_game("res://data/decks/deck_01.json", 20260101)
	await port.confirm_mulligan_if_needed()
	await port.wait_player_turn()
	var sc = port.screen
	var bv = sc.get("_board_view")

	# 【补能量】这一步是为了单独验证「右键拖总部」这条手势，与能量无关；
	# 正常流程里玩家会等能量够了再做。
	port.battle.set("energy", 5)
	port.battle.set("max_energy", 5)
	await _f(2)
	# 先放个流派技能造一个友军（好当目标）
	var st: Dictionary = ((port.state().get("nation", {}) as Dictionary).get("player", {})) as Dictionary
	print("nation state = ", st)
	var sk = sc.call("_style_skill", st, "a")
	print("style_a = ", sk)
	if not sk.is_empty():
		var btn = sc.get("_style_a_btn")
		print("style_a_btn visible=", (btn as Control).visible, " rect=", (btn as Control).get_global_rect())
		await port.click((btn as Control).get_global_rect().get_center())
		await port.settle()
	print("我单位 = ", port.my_units().size())
	for u in port.my_units():
		print("   ", u.display_name, " center=", port.unit_center(u))

	# 现在试「右键拖总部 → 友军」
	var hq = port._hq_unit("player")
	print("HQ = ", hq, " center=", port.unit_center(hq))
	print("hq_skill_of = ", sc.call("_hq_skill_of", hq))
	var hq_center = port.unit_center(hq)
	print("pick_at(hq_center) = ", bv.call("pick_at", hq_center))

	var target = null
	if not port.my_units().is_empty():
		target = port.my_units()[0]
	if target == null:
		print("没有友军可当目标"); quit(1); return
	var tp = port.unit_center(target)
	print("target ", target.display_name, " center=", tp)
	var payload = [
		{"action": "hq_skill", "skill_id": "hq_mondstadt", "target": target}]
	print("hq ready now = ", (sc.call("_hq_skill_of", hq) as Dictionary).get("ready"))
	print("--- 右键拖 HQ → 目标 ---")
	await port.drag_right(hq_center, tp)
	await port.settle()
	print("hint = ", (sc.get("_hint") as Label).text)
	print("_drag_kind = '", str(sc.get("_drag_kind")), "'")
	# 看能量有没有花掉
	print("energy 剩余 = ", int(port.state().get("energy", 0)))
	print("HQ buffs = ", hq.buffs if hq != null else "-")
	print("目标 buffs = ", target.buffs)
	print("目标 atk = ", int(target.attack))
	quit(0)


func _f(n: int) -> void:
	for i in range(n):
		await process_frame
