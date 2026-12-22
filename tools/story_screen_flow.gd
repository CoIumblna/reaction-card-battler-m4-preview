extends SceneTree
## 剧情模式「真实入口」冒烟（--headless 可跑）：
##   story.tscn 成为当前场景 → 默认选中「下一个可挑战章节」→ 点开始试炼 → 进 battle.tscn
##   且 GameState.story_chapter == 该章 id、对手是该章剧情敌人。
## 用临时进度文件，跑完恢复，不动玩家存档。

const TMP := "user://story_progress_flow2_tmp.json"

var _f := 0
var _checks := 0
var _fails := 0
var _old_path := ""


func _initialize() -> void:
	_old_path = StoryState.progress_path
	StoryState.progress_path = TMP
	if FileAccess.file_exists(TMP):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP))
	StoryState.reset_progress()
	StoryState.mark_cleared("prologue")
	GameState.story_chapter = ""
	GameState.selected_deck = "res://data/decks/deck_01.json"
	GameState.deck_locked = true
	GameState.seed_locked = true
	GameState.seed_value = 7
	change_scene_to_file("res://scenes/story.tscn")


func _process(_d: float) -> bool:
	_f += 1
	if _f == 4:
		var cs = current_scene
		_check(cs != null and cs.get_script() == load("res://src/ui/story_screen.gd"),
			"story.tscn 成为当前场景（story_screen.gd）")
		if cs != null:
			_check(int(cs.get("_selected")) == 1,
				"默认选中「下一个可挑战章节」（实际 index=%d）" % int(cs.get("_selected")))
			cs.call("_select", 1)
			cs.call("_on_start")
	if _f == 8:
		var cs = current_scene
		var is_battle: bool = cs != null and cs.get("battle") != null
		_check(is_battle, "点开始试炼后进入 battle.tscn")
		_check(GameState.story_chapter == "trial_mondstadt",
			"GameState.story_chapter == trial_mondstadt（实际 %s）" % GameState.story_chapter)
		if is_battle:
			var bt = cs.get("battle")
			var enemies: Array = bt.get("enemies")
			var nm := str(enemies[0].display_name) if not enemies.is_empty() else ""
			_check(nm == "天钉之影 · 风", "战斗对手是 trial_mondstadt 的剧情敌人（实际 %s）" % nm)
		_cleanup()
		print("STORY SCREEN FLOW: CHECKS=%d FAILS=%d" % [_checks, _fails])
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


func _cleanup() -> void:
	if FileAccess.file_exists(TMP):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP))
	StoryState.progress_path = _old_path
	GameState.reset()
