extends "res://tests/lib/test_base.gd"
## 国情值兑换按钮的 UI 级检查 —— 覆盖巡检缺口「国策兑现按钮（UI 级无检查）」。
##
## 真加载 battle.tscn，走玩家真实会点的那条路：
##   国情值攒够 → 按钮亮 / 不够 → 按钮灰 + 悬停显示还差几点 → 按下 → 扣点 + 发收益 + 「×N」徽标；
##   另验三个失败分支：点数不够再按、没有合法目标（core 退款）、不是自己回合。
##
## 运行：godot --headless --path . --script res://tests/ui_payoff_button_test.gd

const EXPECTED_CHECKS := 24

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

	var btns: Array = _scene.get("_payoff_btns")
	var hint: Label = _scene.get("_hint")
	var grid = _scene.get("_payoff_grid")
	_check(btns.size() == 4 and grid != null, "[2] 四个兑现按钮槽 + 容器就绪")

	# ---------- 攒够 3 点 ----------
	_battle.get("nation_charge")["player"] = 3
	_scene.call("_refresh")
	await process_frame
	var opts: Array = _battle.call("payoff_options", "player")
	_check(opts.size() == 2, "[3] 蒙德两档兑现（实际 %d）" % opts.size())
	if opts.size() < 2:
		_finish()
		return
	var nm0: String = str(opts[0].get("name", ""))
	var th0: int = int(opts[0].get("threshold", 0))
	var ds0: String = str(opts[0].get("desc", ""))
	var nm1: String = str(opts[1].get("name", ""))
	var th1: int = int(opts[1].get("threshold", 0))
	_check(th0 == 3 and th1 == 6, "[4] 阈值 3 / 6（实际 %d / %d）" % [th0, th1])
	_check(grid.visible, "[5] 兑现按钮区可见")
	var b0: Button = btns[0]
	var b1: Button = btns[1]
	_check(b0.visible and b0.text == UiText.tf("battle_nation_payoff_label", [nm0, th0]),
		"[6] 3 点档按钮文字（%s）" % b0.text)
	_check(not b0.disabled, "[7] 够点数 → 3 点档可点")
	_check(b1.visible and b1.disabled, "[8] 不够点数 → 6 点档灰")
	_check(not btns[2].visible and not btns[3].visible, "[9] 没用的槽隐藏")

	# ---------- 悬停提示 ----------
	_scene.call("_on_payoff_hover", b0)
	_check(hint.text == UiText.tf("battle_nation_payoff_hint", [nm0, th0, ds0]),
		"[10] 悬停够点数的档 → 「花 N 点：效果」（%s）" % hint.text)
	_scene.call("_on_payoff_hover", b1)
	_check(hint.text == UiText.tf("battle_nation_payoff_lack", [nm1, th1, 3]),
		"[11] 悬停不够点数的档 → 「还差几点」（%s）" % hint.text)

	# ---------- 按下 3 点档：扣点 + 抽 1 张 + ×1 ----------
	var hand_before: int = (_battle.get("hand") as Array).size()
	b0.pressed.emit()
	await process_frame
	_check(int(_battle.get("nation_charge")["player"]) == 0, "[12] 按下后点数 3 → 0（实际 %d）" % int(_battle.get("nation_charge")["player"]))
	_check((_battle.get("hand") as Array).size() == hand_before + 1,
		"[13] 蒙德 3 点档抽 1 张（手牌 %d → %d）" % [hand_before, (_battle.get("hand") as Array).size()])
	_check(hint.text == UiText.tf("battle_nation_payoff_used", [nm0, th0]),
		"[14] 提示行显示「发动了 X」（%s）" % hint.text)
	var opts2: Array = _battle.call("payoff_options", "player")
	_check(int(opts2[0].get("times", 0)) == 1, "[15] 该档已用次数 ×1（实际 %d）" % int(opts2[0].get("times", 0)))
	_check(b0.text == UiText.tf("battle_nation_payoff_label_times", [nm0, th0, 1]),
		"[16] 按钮文字带 ×1（%s）" % b0.text)
	_check(b0.disabled, "[17] 点数花光后按钮变灰")

	# ---------- 点数不够再按 ----------
	_scene.call("_on_payoff_pressed", b0)
	_check(hint.text == UiText.tf("battle_nation_payoff_lack", [nm0, th0, 0]),
		"[18] 点数不够再按 → 提示还差几点（%s）" % hint.text)

	# ---------- 没有合法目标：core 退款、提示「没有合法目标」 ----------
	_battle.call("set_nation", "player", "liyue")
	_battle.get("nation_charge")["player"] = 3
	_scene.call("_refresh")
	await process_frame
	var opts_l: Array = _battle.call("payoff_options", "player")
	_check(opts_l.size() >= 1 and str(opts_l[0].get("name", "")) == "重嶂",
		"[19] 切到璃月 → 3 点档是「重嶂」（%s）" % str(opts_l[0].get("name", "")))
	btns[0].pressed.emit()
	await process_frame
	_check(int(_battle.get("nation_charge")["player"]) == 3,
		"[20] 没有合法目标 → core 退款，点数仍 3（实际 %d）" % int(_battle.get("nation_charge")["player"]))
	_check(hint.text == UiText.tf("battle_nation_payoff_no_target", ["重嶂"]),
		"[21] 提示「没有合法目标，未消耗国情值」（%s）" % hint.text)

	# ---------- 不是自己回合 ----------
	_scene.call("_on_end_turn")
	await process_frame
	_check(btns[0].disabled, "[22] 交出回合后兑现按钮变灰")
	_scene.call("_on_payoff_pressed", btns[0])
	_check(hint.text == UiText.tf("battle_nation_payoff_not_turn", ["重嶂"]),
		"[23] 不是自己回合按下去 → 提示要等你的回合（%s）" % hint.text)
	_check(int(_battle.get("nation_charge")["player"]) == 3, "[24] 不是自己回合 → 点数不变（%d）" % int(_battle.get("nation_charge")["player"]))

	_finish()
