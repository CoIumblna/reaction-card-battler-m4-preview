extends SceneTree
## 剧情模式端到端冒烟（--headless 可跑）：
##   A. GameState.story_chapter = trial_fontaine → 实例化 battle.tscn 后对手是 story_chapters.json 的
##      shade_fontaine（不是 enemies.json 的普通关卡）。
##   B. 把敌方总部血量清零 → _refresh() 弹结算 → StoryState 记下 trial_fontaine 已通关、下一章解锁，
##      结算面板上出现「返回剧情」按钮。
## 用临时进度文件，跑完恢复，不动玩家存档。
##
## 运行：godot --headless --path . -s res://tools/story_flow_check.gd

const TMP := "user://story_progress_flow_tmp.json"

var _scene: Control = null
var _frames := 0
var _fails := 0
var _checks := 0
var _old_path := ""


func _initialize() -> void:
	_old_path = StoryState.progress_path
	StoryState.progress_path = TMP
	_del_tmp()
	StoryState.reset_progress()
	GameState.story_chapter = "trial_fontaine"
	GameState.selected_deck = "res://data/decks/deck_02.json"
	GameState.deck_locked = true
	GameState.seed_value = 42
	GameState.seed_locked = true
	_scene = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_scene)


func _process(_d: float) -> bool:
	_frames += 1
	if _frames == 3:
		_check_enemy()
	if _frames == 5:
		_force_win()
	if _frames == 8:
		_check_result()
		_cleanup()
		print("STORY FLOW: CHECKS=%d FAILS=%d" % [_checks, _fails])
		print("PASS" if _fails == 0 else "FAIL")
		quit(0 if _fails == 0 else 1)
	return false


func _check(cond: bool, msg: String) -> void:
	_checks += 1
	if cond:
		print("  [ok]   " + msg)
	else:
		_fails += 1
		printerr("  [FAIL] " + msg)


func _check_enemy() -> void:
	var bt = _scene.get("battle")
	var foe_name := ""
	var enemies: Array = bt.get("enemies")
	if not enemies.is_empty():
		foe_name = str(enemies[0].display_name)
	_check(foe_name == "天钉之影 · 水", "对手是剧情敌人 shade_fontaine（实际：%s）" % foe_name)
	var want_deck: int = DataLoader.load_deck("res://data/decks/deck_05.json").size()
	var got_deck: int = (bt.get("enemy_deck") as Array).size() + (bt.get("enemy_hand") as Array).size()
	_check(got_deck == want_deck and want_deck > 0,
		"敌方牌组来自 deck_05（牌库 %d + 手牌 %d == %d 张）" % [
			(bt.get("enemy_deck") as Array).size(), (bt.get("enemy_hand") as Array).size(), want_deck])
	# 敌方的牌组/总部确实是本章数据：enemies.json 里没有这个 id
	var raw: Dictionary = DataLoader.load_json("res://data/tables/enemies.json")
	var found := false
	for e in raw.get("enemies", []):
		if str(e.get("id", "")) == "shade_fontaine":
			found = true
	_check(not found, "shade_fontaine 不在 enemies.json（剧情敌人不污染主菜单关卡表）")


func _force_win() -> void:
	var bt = _scene.get("battle")
	var hq = bt.get("board").ENEMY_HQ
	hq.hp = 0
	_scene.call("_refresh")


func _check_result() -> void:
	_check(StoryState.is_cleared("trial_fontaine"), "通关后 StoryState 记下 trial_fontaine")
	_check(StoryState.is_unlocked("trial_natlan"), "通关 trial_fontaine 后 trial_natlan 解锁")
	var box = _scene.get("_result_box")
	var found := false
	if box != null and is_instance_valid(box):
		found = _find_button_text(box, UiText.t("result_story_back"))
	_check(found, "结算面板里有「返回剧情」按钮")
	var label_found := false
	if box != null and is_instance_valid(box):
		var ch: Dictionary = StoryState.chapter_by_id("trial_fontaine")
		label_found = _find_label_text(box, str(ch.get("victory", "")))
	_check(label_found, "结算面板里有本章 victory 文案")


func _find_button_text(n: Node, text: String) -> bool:
	for c in n.get_children():
		if c is Button and (c as Button).text == text:
			return true
		if _find_button_text(c, text):
			return true
	return false


func _find_label_text(n: Node, text: String) -> bool:
	for c in n.get_children():
		if c is Label and (c as Label).text == text:
			return true
		if _find_label_text(c, text):
			return true
	return false


func _del_tmp() -> void:
	if FileAccess.file_exists(TMP):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP))


func _cleanup() -> void:
	_del_tmp()
	StoryState.progress_path = _old_path
	GameState.story_chapter = ""
	GameState.deck_locked = false
	GameState.seed_locked = false
