extends SceneTree
## 九章剧情战斗配置审计（--headless 可跑）：逐章把 GameState.story_chapter 设成本章 id，
## 实例化 battle.tscn，核对「数据表里写的」与「战斗里实际生效的」是否一致：
##   · 对手 display_name == enemy.name
##   · ENEMY_HQ.hp == enemy.hp
##   · ENEMY_HQ.element == enemy.element（trial 章节；prologue/finale 用 HQ 自带元素）
##   · battle.ai_profile_of("enemy") == enemy.ai_profile
## 用临时进度文件，跑完恢复，不动玩家存档。
##
## 运行：godot --headless --path . -s res://tools/story_battle_audit.gd

const TMP := "user://story_progress_audit_tmp.json"

var _chs: Array = []
var _i: int = -1
var _scene: Control = null
var _wait: int = 0
var _checks: int = 0
var _fails: int = 0
var _old_path: String = ""


func _initialize() -> void:
	_old_path = StoryState.progress_path
	StoryState.progress_path = TMP
	_chs = StoryState.chapters()
	GameState.selected_deck = "res://data/decks/player_deck.json"
	GameState.deck_locked = true
	GameState.seed_locked = true
	GameState.seed_value = 11
	_next()


func _next() -> void:
	if _scene != null and is_instance_valid(_scene):
		_scene.free()
		_scene = null
	_i += 1
	if _i >= _chs.size():
		print("STORY BATTLE AUDIT: CHECKS=%d FAILS=%d" % [_checks, _fails])
		print("PASS" if _fails == 0 else "FAIL")
		GameState.story_chapter = ""
		GameState.deck_locked = false
		GameState.seed_locked = false
		StoryState.progress_path = _old_path
		if FileAccess.file_exists(TMP):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP))
		quit(0 if _fails == 0 else 1)
		return
	GameState.story_chapter = str(_chs[_i].get("id", ""))
	_scene = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_scene)
	_wait = 2


func _process(_d: float) -> bool:
	if _wait > 0:
		_wait -= 1
		if _wait == 0:
			_audit()
			_next()
	return false


func _check(cond: bool, msg: String) -> void:
	_checks += 1
	if cond:
		print("  [ok]   " + msg)
	else:
		_fails += 1
		printerr("  [FAIL] " + msg)


func _audit() -> void:
	var ch: Dictionary = _chs[_i]
	var cid := str(ch.get("id", ""))
	var e: Dictionary = ch.get("enemy", {})
	var bt = _scene.get("battle")
	var enemies: Array = bt.get("enemies")
	var nm := str(enemies[0].display_name) if not enemies.is_empty() else ""
	_check(nm == str(e.get("name", "")), "[%s] 对手名 == %s（实际 %s）" % [cid, str(e.get("name", "")), nm])

	var hq = bt.get("board").ENEMY_HQ
	_check(int(hq.hp) == int(e.get("hp", 0)), "[%s] HQ hp == %d（实际 %d）" % [cid, int(e.get("hp", 0)), int(hq.hp)])
	_check(int(hq.attack) == 0, "[%s] HQ 攻击=0（现版本总部不参与攻击行动）" % cid)
	if str(ch.get("kind", "")) == "trial":
		_check(str(hq.element) == str(e.get("element", "")),
			"[%s] HQ 元素 == %s（实际 %s）" % [cid, str(e.get("element", "")), str(hq.element)])
	var prof := str(bt.call("ai_profile_of", "enemy"))
	_check(prof == str(e.get("ai_profile", "")),
		"[%s] AI 流派 == %s（实际 %s）" % [cid, str(e.get("ai_profile", "")), prof])
