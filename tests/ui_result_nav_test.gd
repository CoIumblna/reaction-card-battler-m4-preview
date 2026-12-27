extends "res://tests/lib/test_base.gd"
## 结算面板的「再来一局 / 返回主菜单」按钮 —— 覆盖巡检缺口「重开 / 返回主菜单（UI 级无检查）」。
##
## 端到端（真的换场景）：
##   change_scene_to_file(battle.tscn) → 打掉敌方总部 → 弹结算 → 点「再来一局」→ 新一局回到换牌阶段
##   → 再打掉敌方总部 → 点「返回主菜单」→ current_scene 变成 main_menu.tscn 的 MenuScreen。
##
## 运行：godot --headless --path . --script res://tests/ui_result_nav_test.gd

const EXPECTED_CHECKS := 22

var _screen: Control = null
var _battle = null


func _initialize() -> void:
	GameState.story_chapter = ""
	GameState.tutorial_deck = ""
	GameState.selected_deck = "res://data/decks/deck_01.json"
	GameState.selected_level = 0
	GameState.seed_value = 20261227
	GameState.seed_locked = true
	GameState.deck_locked = true
	var err: int = int(change_scene_to_file("res://scenes/battle.tscn"))
	_check(err == OK, "[1] change_scene_to_file(battle.tscn) 成功（%d）" % err)
	await process_frame
	await process_frame
	await process_frame
	_screen = current_scene
	_check(_screen != null and str(_screen.get_script().resource_path).ends_with("battle_screen.gd"),
		"[2] current_scene 是 BattleScreen（%s）" % (str(_screen.get_script().resource_path) if _screen != null else "null"))
	if _screen == null:
		_finish()
		return
	_battle = _screen.get("battle")
	_check(_battle != null, "[3] battle 就绪")
	if _battle == null:
		_finish()
		return
	if bool(_battle.call("is_opening")):
		_screen.call("_confirm_mulligan")
	await process_frame
	_check(int(_battle.get("turn")) == 1 and not bool(_battle.call("is_opening")), "[4] 进入第 1 回合")

	# ---------- 打掉敌方总部 → 弹结算 ----------
	var hq = _battle.get("board").ENEMY_HQ
	hq.hp = 0
	_screen.call("_refresh")
	await process_frame
	_check(bool(_battle.call("is_over")), "[5] 敌方总部归零 → battle.is_over()")
	var layer = _screen.get("_result_layer")
	var box = _screen.get("_result_box")
	_check(layer != null and is_instance_valid(layer), "[6] 结算层已创建")
	_check(box != null and is_instance_valid(box), "[7] 结算面板已创建")
	if box == null:
		_finish()
		return
	var label: Label = _screen.get("_result_label")
	_check(label != null and label.text == str(_screen.get("turn_ctl").call("result_text", _battle.snapshot())),
		"[8] 结算标题 = 胜负文案（%s）" % (label.text if label != null else "null"))
	var btn_restart := _find_button(box, UiText.t("result_restart"))
	_check(btn_restart != null, "[9] 结算里有「再来一局」按钮（%s）" % UiText.t("result_restart"))
	var btn_menu := _find_button(box, UiText.t("result_main_menu"))
	_check(btn_menu != null, "[10] 结算里有「返回主菜单」按钮（%s）" % UiText.t("result_main_menu"))
	if btn_restart == null or btn_menu == null:
		_finish()
		return

	# ---------- 点「再来一局」→ 新一局回到换牌阶段 ----------
	var old_battle = _battle
	btn_restart.pressed.emit()
	await process_frame
	await process_frame
	_battle = _screen.get("battle")
	_check(_battle != null and _battle != old_battle, "[11] 「再来一局」换了一个新的 Battle")
	_check(bool(_battle.call("is_opening")), "[12] 新一局回到换牌阶段")
	_check(int(_battle.get("turn")) == 0, "[13] 新一局 turn 归 0（实际 %d）" % int(_battle.get("turn")))
	_check(not bool(_battle.call("is_over")), "[14] 新一局不是结束状态")
	_check(_screen.get("_result_layer") == null, "[15] 结算层被清掉")
	var mbtn: Button = _screen.get("_mulligan_btn")
	_check(mbtn != null and mbtn.visible, "[16] 换牌按钮重新可见")
	_check(str(_screen.get("_hint").text) == UiText.t("battle_mulligan"),
		"[17] 提示行回到换牌文案（%s）" % str(_screen.get("_hint").text))

	# ---------- 再打掉敌方总部 → 点「返回主菜单」 ----------
	_battle.get("board").ENEMY_HQ.hp = 0
	_screen.call("_refresh")
	await process_frame
	var box2 = _screen.get("_result_box")
	_check(box2 != null and is_instance_valid(box2), "[18] 第二次胜利又弹结算")
	var btn_menu2: Button = null
	if box2 != null and is_instance_valid(box2):
		btn_menu2 = _find_button(box2, UiText.t("result_main_menu"))
	_check(btn_menu2 != null, "[19] 第二次结算里有「返回主菜单」按钮")
	if btn_menu2 == null:
		_finish()
		return
	btn_menu2.pressed.emit()
	await process_frame
	await process_frame
	await process_frame
	var cur = current_scene
	_check(cur != null and cur != _screen, "[20] 点了「返回主菜单」→ current_scene 换了")
	_check(cur != null and str(cur.get_script().resource_path).ends_with("menu_screen.gd"),
		"[21] 新场景是主菜单 MenuScreen（%s）" % (str(cur.get_script().resource_path) if cur != null else "null"))
	_check(GameState.story_chapter == "" and GameState.tutorial_deck == "",
		"[22] 回主菜单后 story_chapter / tutorial_deck 都是空")

	_finish()


func _find_button(n: Node, text: String) -> Button:
	if n is Button and (n as Button).text == text:
		return n as Button
	for c in n.get_children():
		var got := _find_button(c, text)
		if got != null:
			return got
	return null
