extends "res://tests/lib/test_base.gd"
## 换牌（mulligan）端到端 —— 覆盖巡检缺口「换牌端到端（只测过 controller 单测）」。
##
## 真加载 battle.tscn，走玩家真实会点的那条路：
##   开局换牌阶段 → 点手牌勾选 / 再点取消 → 按「确认换牌」→ 进入第 1 回合。
## 另验两个入口：不选牌直接按「确认换牌」、开局按「结束回合」（= 不换直接开打）。
##
## 运行：godot --headless --path . --script res://tests/ui_mulligan_flow_test.gd

const EXPECTED_CHECKS := 26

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

	# ---------- 开局：换牌阶段 ----------
	_check(bool(_battle.call("is_opening")), "[2] 开局处于换牌阶段")
	var hc = _scene.get("hand_ctl")
	var mbtn: Button = _scene.get("_mulligan_btn")
	var hint: Label = _scene.get("_hint")
	_check(mbtn != null and mbtn.visible, "[3] 「确认换牌」按钮可见")
	_check(hint != null and hint.text == UiText.t("battle_mulligan"), "[4] 提示行是换牌文案")
	var hand: Array = _battle.get("hand")
	var n0: int = hand.size()
	_check(n0 >= 4 and n0 <= 5, "[5] 起手 4~5 张（实际 %d）" % n0)
	_check(bool(hc.call("is_mulligan_visible", _battle.snapshot())), "[6] hand_ctl 判定当前可换牌")

	# ---------- 点手牌：勾选 / 再点取消 ----------
	_scene.call("_on_card_clicked", 0)
	_check((hc.get("mulligan_picked") as Array).has(0), "[7] 点第 1 张 → 进入换牌勾选")
	_check(int(hc.get("selected")) == -1, "[8] 换牌阶段点牌不会进入「选中待出牌」")
	_check(_scene.get("_pinned_card") == null, "[9] 换牌阶段点牌不会钉住牌效预览")
	_scene.call("_on_card_clicked", 1)
	_check((hc.get("mulligan_picked") as Array).size() == 2, "[10] 再点第 2 张 → 勾选 2 张")
	_scene.call("_on_card_clicked", 0)
	_check(not (hc.get("mulligan_picked") as Array).has(0), "[11] 再点第 1 张 → 取消勾选")
	_check((hc.get("mulligan_picked") as Array) == [1], "[12] 换牌勾选只剩第 2 张")
	_scene.call("_on_card_clicked", 0)
	var payload: Array = hc.call("mulligan_payload", _battle.snapshot())
	_check(payload.size() == 2 and payload.has(hand[0]) and payload.has(hand[1]),
		"[13] mulligan_payload 是真实 Card 对象（2 张）")

	# ---------- 按「确认换牌」 ----------
	var deck_before: int = (_battle.get("deck") as Array).size()
	# 回合开始玩家会抽 1 张（先手第 1 回合不抽）。这里先记下本局先手是谁，后面按它算手牌数。
	var drawn: int = 0 if str(_battle.get("first_move")) == "player" else 1
	mbtn.pressed.emit()
	await process_frame
	_check(not bool(_battle.call("is_opening")), "[14] 确认后离开换牌阶段")
	_check(int(_battle.get("turn")) == 1, "[15] 进入第 1 回合（turn=%d）" % int(_battle.get("turn")))
	_check(bool(_battle.get("mulligan_used")), "[16] core 记下玩家换过牌")
	_check((_battle.get("hand") as Array).size() == n0 + drawn,
		"[17] 换牌后手牌数 = 起手 %d + 回合开始抽 %d（实际 %d）" % [n0, drawn, (_battle.get("hand") as Array).size()])
	_check((_battle.get("deck") as Array).size() == deck_before - drawn,
		"[18] 牌库数 = %d - %d（实际 %d）" % [deck_before, drawn, (_battle.get("deck") as Array).size()])
	_check((hc.get("mulligan_picked") as Array).is_empty(), "[19] 换牌勾选被清空")
	_check(not mbtn.visible, "[20] 换牌按钮隐藏")
	_check(hint.text == UiText.t("battle_hint_idle"), "[21] 提示行回到常态操作提示")

	# ---------- 不选牌直接按「确认换牌」 ----------
	_scene.call("_on_restart")
	await process_frame
	_battle = _scene.get("battle")
	_check(bool(_battle.call("is_opening")), "[22] 再来一局 → 又是换牌阶段")
	mbtn = _scene.get("_mulligan_btn")
	var n1: int = (_battle.get("hand") as Array).size()
	var drawn1: int = 0 if str(_battle.get("first_move")) == "player" else 1
	mbtn.pressed.emit()
	await process_frame
	_check(not bool(_battle.call("is_opening")) and int(_battle.get("turn")) == 1,
		"[23] 不选牌直接确认也能进第 1 回合")
	_check(not bool(_battle.get("mulligan_used")), "[24] 没选牌 → 不记换牌")
	_check((_battle.get("hand") as Array).size() == n1 + drawn1,
		"[25] 手牌数 = %d + %d（实际 %d）" % [n1, drawn1, (_battle.get("hand") as Array).size()])

	# ---------- 换牌阶段按「结束回合」= 不换直接开打 ----------
	_scene.call("_on_restart")
	await process_frame
	_battle = _scene.get("battle")
	_scene.call("_on_end_turn")
	await process_frame
	_check(not bool(_battle.call("is_opening")) and int(_battle.get("turn")) == 1
		and not bool(_battle.get("mulligan_used")),
		"[26] 换牌阶段点「结束回合」= 不换牌直接进第 1 回合")

	_finish()
