extends SceneTree
## 剧情模式验收截图（不能带 --headless，取不到像素）：
##   logs/story_screen.png      —— 剧情界面（进度造到「第二章已通关」，默认选中 trial_liyue）
##   logs/story_screen_en.png   —— 同一界面的英文文案
##   logs/main_menu_story.png   —— 主菜单（新增「剧情模式」按钮）
## 进度写到临时文件 user://story_progress_shot.json，不动玩家真实进度。

var _scene: Control = null
var _frames := 0
var _old_path := ""
var _old_lang := ""


func _initialize() -> void:
	_old_path = StoryState.progress_path
	_old_lang = DataLoader.language
	StoryState.progress_path = "user://story_progress_shot.json"
	StoryState.reset_progress()
	StoryState.mark_cleared("prologue")
	StoryState.mark_cleared("trial_mondstadt")
	GameState.selected_deck = "res://data/decks/deck_02.json"
	GameState.deck_locked = true
	_scene = load("res://scenes/story.tscn").instantiate()
	root.add_child(_scene)
	_frames = 0


func _process(_d: float) -> bool:
	_frames += 1
	if _frames == 4:
		_save("logs/story_screen.png")
	if _frames == 6:
		DataLoader.language = "en"
		UiText.set_language("en")
		_reload_scene("res://scenes/story.tscn")
	if _frames == 10:
		_save("logs/story_screen_en.png")
		DataLoader.language = _old_lang
		UiText.set_language(_old_lang)
		_reload_scene("res://scenes/main_menu.tscn")
	if _frames == 14:
		_save("logs/main_menu_story.png")
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://story_progress_shot.json"))
		StoryState.progress_path = _old_path
		GameState.deck_locked = false
		print("STORY SHOTS DONE")
		quit(0)
	return false


func _reload_scene(path: String) -> void:
	if _scene != null and is_instance_valid(_scene):
		_scene.free()
	_scene = load(path).instantiate()
	root.add_child(_scene)


func _save(path: String) -> void:
	var img := root.get_texture().get_image()
	img.save_png(path)
	print("saved ", path)
