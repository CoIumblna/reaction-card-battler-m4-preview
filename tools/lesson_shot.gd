extends SceneTree
## 玩法教学验收截图（不能带 --headless，取不到像素）：
##   logs/lesson_menu.png     —— 主菜单（新增「玩法教学」按钮，在右列最下方）
##   logs/tutorials_screen.png  —— 教学列表界面（15 节）
##   logs/lesson_battle.png   —— 教学对局开局（右侧教学面板第 1 步）
##   logs/lesson_battle_step2.png —— 确认换牌后（第 2 步）
##   logs/lesson_battle_step3.png —— 推一步后（第 3 步）
## 进度写到临时文件 user://tutorial_progress_shot.json，不动玩家真实进度。
## 注：tools/tutorial_shot.gd 是 G10 新手引导的截图工具（别混）。

var _f := 0
var _old_path := ""


func _initialize() -> void:
	_old_path = TutorialState.progress_path
	TutorialState.progress_path = "user://tutorial_progress_shot.json"
	TutorialState.reset_progress()
	TutorialState.mark_cleared("tut_deck_02")
	GameState.tutorial_deck = ""
	GameState.story_chapter = ""
	GameState.deck_locked = true
	GameState.seed_locked = true
	GameState.seed_value = 7
	change_scene_to_file("res://scenes/main_menu.tscn")


func _process(_d: float) -> bool:
	_f += 1
	if _f == 4:
		_save("logs/lesson_menu.png")
		change_scene_to_file("res://scenes/tutorials.tscn")
	elif _f == 10:
		_save("logs/tutorials_screen.png")
		var cs = current_scene
		if cs != null and cs.get_script() == load("res://src/ui/tutorial_screen.gd"):
			cs.call("_select", 0)
			cs.call("_on_start")
	elif _f == 18:
		_save("logs/lesson_battle.png")
		var cs = current_scene
		if cs != null and cs.get("battle") != null:
			cs.call("_on_end_turn")     # 换牌阶段 → 确认换牌 → 第 2 步
	elif _f == 22:
		_save("logs/lesson_battle_step2.png")
		var cs = current_scene
		if cs != null and cs.get("_h_lesson") != null:
			cs.get("_h_lesson").call("note", "play_unit")
	elif _f == 26:
		_save("logs/lesson_battle_step3.png")
		_cleanup()
		print("LESSON SHOTS DONE")
		quit(0)
	return false


func _save(path: String) -> void:
	var img := root.get_texture().get_image()
	img.save_png(path)


func _cleanup() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://tutorial_progress_shot.json"))
	TutorialState.progress_path = _old_path
	GameState.tutorial_deck = ""
	GameState.deck_locked = false
	GameState.seed_locked = false
