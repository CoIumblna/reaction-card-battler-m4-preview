extends SceneTree
## 只测「出牌」这一件事：手牌拖出去到底能不能落地。

var port = null


func _initialize() -> void:
	port = load("res://tools/player_port.gd").new(self)
	var ok = await port.open_game("res://data/decks/player_deck.json", 20260101)
	print("open_game = ", ok)
	await port.confirm_mulligan_if_needed()
	await port.wait_player_turn()

	# 等到有 3 点能量（保证至少有一张付得起的单位卡）
	for i in range(300):
		var sn = port.state()
		if int(sn.get("energy", 0)) >= 4:
			break
		await port.end_turn()
		await port.wait_player_turn()

	var sn = port.state()
	print("能量=%d 手牌=%d" % [int(sn.get("energy", 0)), (sn.get("hand", []) as Array).size()])
	var hand: Array = (sn.get("hand", []) as Array)
	for i in range(hand.size()):
		var c = hand[i]
		var cp = port.hand_card_center(i)
		print("  卡%d %s type=%s cost=%d 中心=%s" % [
			i, str(c.display_name), str(c.type), int(c.cost), str(cp)])

	# 取第一张付得起的单位卡，走真实拖拽
	var idx := -1
	for i in range(hand.size() - 1, -1, -1):
		var c = hand[i]
		if str(c.type) == "unit" and int(c.cost) <= int(sn.get("energy", 0)):
			idx = i
			break
	print("挑中 index = ", idx)
	if idx < 0:
		quit(1)
		return

	var cp = port.hand_card_center(idx)
	print("按之前: _press 会先收到 move，再 press")
	# 手工拆开每一步，看状态机在哪一步断
	port.move_mouse(cp, false)
	await _f(2)
	print("  after move: hand_view._press_index = ", port.screen.get("_hand_view").get("_press_index"))
	port.press(cp)
	await _f(2)
	print("  after press: _press_index = ", port.screen.get("_hand_view").get("_press_index"))
	# 移动超过阈值
	var mid = cp.lerp(Vector2(640, 430), 0.3)
	port.move_mouse(mid, true)
	await _f(3)
	print("  after move 30%%: _drag_index = ", port.screen.get("_hand_view").get("_drag_index"),
		"  _drag_kind='", str(port.screen.get("_drag_kind")), "'")
	for i in range(2, 11):
		port.move_mouse(cp.lerp(Vector2(640, 430), float(i) / 10.0), true)
		await _f(1)
	print("  after full move: _drag_index = ", port.screen.get("_hand_view").get("_drag_index"),
		"  _drag_kind='", str(port.screen.get("_drag_kind")), "'")
	var hand_before = (port.state().get("hand", []) as Array).size()
	port.release(Vector2(640, 430))
	await _f(6)
	var hand_after = (port.state().get("hand", []) as Array).size()
	print("  after release: 手牌 %d → %d" % [hand_before, hand_after])
	print("  hint='%s'" % str((port.screen.get("_hint") as Label).text))
	quit(0)


func _f(n: int) -> void:
	for i in range(n):
		await process_frame
