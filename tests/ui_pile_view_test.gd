extends "res://tests/lib/test_base.gd"
## 弃牌堆 / 牌库查看器（牌堆浮层）的 UI 级检查 —— 覆盖巡检缺口「弃牌堆（UI 级无检查）」。
##
## 真加载 battle.tscn：顶栏「弃牌 N」→ 打开牌堆浮层 → 张数/标题/空态 → 点一张卡格 → 卡牌详情；
## 再验牌库（同一条 show_pile 路）与关闭。牌堆内容是直接塞进 battle.discard 的夹具（不考 core 出牌）。
##
## 运行：godot --headless --path . --script res://tests/ui_pile_view_test.gd

const EXPECTED_CHECKS := 25

var _scene: Control = null
var _battle = null


func _initialize() -> void:
	GameState.story_chapter = ""
	GameState.tutorial_deck = ""
	GameState.selected_deck = "res://data/decks/deck_01.json"
	GameState.selected_level = 0
	GameState.seed_value = 20261227
	GameState.seed_locked = true
	GameState.deck_locked = true
	_scene = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_scene)
	await process_frame
	await process_frame
	_battle = _scene.get("battle")
	_check(_battle != null, "[1] battle.tscn 就绪")
	if _battle == null:
		_finish()
		return
	if bool(_battle.call("is_opening")):
		_scene.call("_confirm_mulligan")
	await process_frame

	var pile = _scene.get("_pile")
	var dlabel: Button = _scene.get("_discard_label")
	_check(pile != null and dlabel != null, "[2] 牌堆浮层 + 顶栏弃牌按钮就绪")
	if pile == null or dlabel == null:
		_finish()
		return
	var discard: Array = _battle.get("discard")
	_check(discard.is_empty(), "[3] 开局弃牌堆为空")
	_check(dlabel.text == "%s 0" % UiText.t("battle_discard_left"),
		"[4] 顶栏显示「弃牌 0」（%s）" % dlabel.text)

	# ---------- 空弃牌堆 ----------
	_scene.call("_on_discard_pressed")
	_check(bool(pile.visible) and bool(pile.call("is_open")), "[5] 点「弃牌」→ 浮层打开")
	_check(str(pile.get("_title").text) == UiText.t("pile_discard"),
		"[6] 浮层标题 = 弃牌堆（%s）" % pile.get("_title").text)
	_check(str(pile.get("_sub").text) == UiText.tf("pile_count", [0]), "[7] 浮层张数 = 共 0 张")
	_check(bool(pile.get("_empty").visible), "[8] 空态文案可见")
	_check((pile.get("_grid") as Node).get_child_count() == 0, "[9] 空弃牌堆没有卡格")
	pile.call("close")
	_check(not bool(pile.visible), "[10] 关闭后浮层隐藏")

	# ---------- 塞两张牌进弃牌堆 ----------
	var hand: Array = _battle.get("hand")
	var c0: Card = hand.pop_back()
	var c1: Card = hand.pop_back()
	discard.append(c0)
	discard.append(c1)
	_scene.call("_refresh")
	await process_frame
	_check(dlabel.text == "%s 2" % UiText.t("battle_discard_left"),
		"[11] 顶栏显示「弃牌 2」（%s）" % dlabel.text)
	_scene.call("_on_discard_pressed")
	_check(bool(pile.visible), "[12] 再点「弃牌」→ 浮层打开")
	_check(str(pile.get("_sub").text) == UiText.tf("pile_count", [2]), "[13] 浮层张数 = 共 2 张")
	_check(not bool(pile.get("_empty").visible), "[14] 有牌时空态文案隐藏")
	var grid: Node = pile.get("_grid")
	_check(grid.get_child_count() == 2, "[15] 卡格数 = 2（实际 %d）" % grid.get_child_count())
	var cell: Control = grid.get_child(0)
	_check(str(cell.tooltip_text) != "", "[16] 卡格 tooltip = 卡名（%s）" % cell.tooltip_text)

	# ---------- 点一张卡格 → 卡牌详情 ----------
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	cell.gui_input.emit(mb)
	await process_frame
	var detail = _scene.get("_detail")
	_check(bool(detail.visible), "[17] 点卡格 → 卡牌详情打开")
	_check(str(detail.call("current_card_id")) == str(c0.id),
		"[18] 详情显示的就是那张卡（%s）" % str(detail.call("current_card_id")))
	detail.call("close")
	_check(not bool(detail.visible), "[19] 详情可关闭")
	pile.call("close")
	_check(not bool(pile.visible), "[20] 牌堆浮层可关闭")

	# ---------- 牌库（同一个查看器） ----------
	_scene.call("_on_deck_pressed")
	await process_frame
	_check(bool(pile.visible), "[21] 点「牌库」→ 浮层打开")
	_check(str(pile.get("_title").text) == UiText.t("pile_deck"), "[22] 标题 = 牌库（%s）" % pile.get("_title").text)
	var deck_n: int = (_battle.get("deck") as Array).size()
	_check(str(pile.get("_sub").text) == UiText.tf("pile_count", [deck_n]), "[23] 张数 = 牌库剩余 %d 张" % deck_n)
	_check((pile.get("_grid") as Node).get_child_count() == deck_n,
		"[24] 卡格数 = %d（实际 %d）" % [deck_n, (pile.get("_grid") as Node).get_child_count()])
	pile.call("close")
	_check(not bool(pile.visible), "[25] 牌库浮层可关闭")

	_finish()
