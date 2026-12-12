extends SceneTree
## 深入：松手时 _drag_valid 为什么判非法。

var port = null


func _initialize() -> void:
	port = load("res://tools/player_port.gd").new(self)
	await port.open_game("res://data/decks/player_deck.json", 20260101)
	await port.confirm_mulligan_if_needed()
	await port.wait_player_turn()
	for i in range(300):
		if int(port.state().get("energy", 0)) >= 4:
			break
		await port.end_turn()
		await port.wait_player_turn()

	var sc = port.screen
	var hand: Array = (port.state().get("hand", []) as Array)
	var idx := -1
	for i in range(hand.size() - 1, -1, -1):
		var c = hand[i]
		if str(c.type) == "unit" and int(c.cost) <= int(port.state().get("energy", 0)):
			idx = i
			break
	if idx < 0:
		print("没有可出的单位卡"); quit(1); return

	var bv = sc.get("_board_view")
	var drop := Vector2(640, 430)
	print("pick_at(%s) = %s" % [str(drop), str(bv.call("pick_at", drop))])
	print("line_is_full(player_support) = ", bv.call("line_is_full", "player_support"))
	print("energy = ", int(port.state().get("energy", 0)), "  card cost = ", int(hand[idx].cost))

	# 手动走一遍：先让状态机就位，再在松手前直接问 _drag_valid
	var cp = port.hand_card_center(idx)
	port.move_mouse(cp, false)
	await _f(2)
	port.press(cp)
	await _f(2)
	for i in range(1, 11):
		port.move_mouse(cp.lerp(drop, float(i) / 10.0), true)
		await _f(1)
	await _f(3)
	print("拖到位：_drag_kind='%s' _drag_card=%s" % [
		str(sc.get("_drag_kind")), str(sc.get("_drag_card"))])
	print("_drag_valid(drop) = ", sc.call("_drag_valid", drop))
	print("pick_at 当时 = ", str(bv.call("pick_at", drop)))
	# 再看 _card_is_targeted
	print("_card_is_targeted = ", sc.call("_card_is_targeted", hand[idx]))

	var hand_before = (port.state().get("hand", []) as Array).size()
	port.release(drop)
	await _f(8)
	print("松手后：手牌 %d → %d, hint='%s'" % [
		hand_before, (port.state().get("hand", []) as Array).size(),
		str((sc.get("_hint") as Label).text)])
	print("has_pending_deploy = ", port.battle.call("has_pending_deploy"))
	quit(0)


func _f(n: int) -> void:
	for i in range(n):
		await process_frame
