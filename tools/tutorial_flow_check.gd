extends SceneTree
## 玩法教学「真实入口」冒烟（--headless 可跑）：
##   tutorials.tscn 成为当前场景 → 15 节列表 → 点「开始教学」→ battle.tscn
##   → GameState.tutorial_deck == deck_01、玩家牌组是 deck_01（不是主菜单里选的 deck_05）、
##     对手是教学数据里的 enemy（史莱姆）→ 右侧教学面板在
##   → 换牌阶段点结束回合（_on_end_turn 的 opening 分支）→ 第 0 步推进
##   → 之后每步按自己的 check 推 note() → 走到最后的 win 步 → observe(WIN) → 记通关
##   → 失败局（observe LOSE）不记通关
## 用临时进度文件，跑完恢复，不动玩家存档。

const TMP := "user://tutorial_progress_flow_tmp.json"

var _f := 0
var _checks := 0
var _fails := 0
var _old_path := ""
var _hl = null
var _cs = null


func _initialize() -> void:
	_old_path = TutorialState.progress_path
	TutorialState.progress_path = TMP
	if FileAccess.file_exists(TMP):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP))
	TutorialState.reset_progress()
	GameState.tutorial_deck = ""
	GameState.story_chapter = ""
	GameState.seed_locked = true
	GameState.seed_value = 7
	GameState.selected_deck = "res://data/decks/deck_05.json"
	change_scene_to_file("res://scenes/tutorials.tscn")


func _process(_d: float) -> bool:
	_f += 1
	if _f == 4:
		var cs = current_scene
		_check(cs != null and cs.get_script() == load("res://src/ui/tutorial_screen.gd"),
			"tutorials.tscn 成为当前场景（tutorial_screen.gd）")
		if cs != null:
			var lessons: Array = cs.get("_lessons")
			_check(lessons.size() == 15, "列表 15 节（实际 %d）" % lessons.size())
			_check(int(cs.get("_selected")) == 0, "默认选中第一节")
			cs.call("_select", 1)
			_check(int(cs.get("_selected")) == 1, "_select(1) 生效")
			cs.call("_select", 0)
			cs.call("_on_start")
	if _f == 10:
		var cs = current_scene
		var is_battle: bool = cs != null and cs.get("battle") != null
		_check(is_battle, "点开始教学后进入 battle.tscn")
		if is_battle:
			_check(GameState.tutorial_deck == "res://data/decks/deck_01.json",
				"GameState.tutorial_deck == deck_01（实际 %s）" % GameState.tutorial_deck)
			var bt = cs.get("battle")
			var want := {}
			for c in DataLoader.load_deck("res://data/decks/deck_01.json"):
				want[str(c.id)] = true
			var have: Array = []
			for c in bt.get("deck"):
				have.append(str(c.id))
			for c in bt.get("hand"):
				have.append(str(c.id))
			for c in bt.get("discard"):
				have.append(str(c.id))
			var same := have.size() >= 30
			for cid in have:
				if not want.has(cid):
					same = false
			_check(same, "玩家牌组 == deck_01（被教学覆盖，不是 selected_deck 的 deck_05；%d 张都对得上）" % have.size())
			var en: Array = bt.get("enemies")
			_check(en.size() == 1 and str(en[0].display_name) == "史莱姆",
				"对手 == 教学数据的 enemy（期望 史莱姆，实际 %s）" % (str(en[0].display_name) if en.size() > 0 else "?"))
			var hl = cs.get("_h_lesson")
			_check(hl != null and bool(hl.get("active")), "教学面板 active")
			_check(hl != null and hl.get("_panel") != null, "面板节点已建")
			_check(hl != null and hl.get("_text") != null and str(hl.get("_text").text) != "",
				"面板已显示当前步骤文字")
			_cs = cs
			_hl = hl
			var steps: Array = hl.get("steps")
			_check(str((steps[0] as Dictionary).get("check", "")) == "mulligan", "首步 check == mulligan")
			cs.call("_on_end_turn")     # 换牌阶段点结束回合 == 确认换牌
			_check(int(hl.get("index")) == 1, "确认换牌后推进到第 2 步（index=%d）" % int(hl.get("index")))
			var dots := str(hl.get("_dots").text)
			_check(dots.count("●") == 2 and dots.count("○") == steps.size() - 2,
				"进度点更新为 ●×2 ○×%d（实际 %s）" % [steps.size() - 2, dots])
	if _f == 12 and _hl != null:
		var steps: Array = _hl.get("steps")
		var guard := 0
		while int(_hl.get("index")) < steps.size() and guard < 60:
			guard += 1
			var cur: Dictionary = steps[int(_hl.get("index"))]
			var ck := str(cur.get("check", "any"))
			if ck == "win":
				break
			_hl.call("note", "play_unit" if ck == "any" else ck)
		_check(int(_hl.get("index")) == steps.size() - 1,
			"按各步 check 推 note() 后走到最后的 win 步（index=%d / %d）" % [int(_hl.get("index")), steps.size()])
		_hl.call("observe", {"is_over": true, "outcome": "WIN"})
		_check(bool(_hl.get("done")), "observe(WIN) → done = true")
		_check(TutorialState.is_cleared("tut_deck_01"), "通关写入 TutorialState 进度")
		# 失败不记通关：新开一节（deck_02）→ observe LOSE
		_cs.call("_on_restart")
		_hl.call("observe", {"is_over": true, "outcome": "LOSE"})
		_check(not TutorialState.is_cleared("tut_deck_02"), "observe(LOSE) 不记通关")
		_check(str(_hl.get("_text").text) == UiText.t("lesson_lost"), "失败后面板显示 lesson_lost 文案")
		_cleanup()
		print("TUTORIAL FLOW: CHECKS=%d FAILS=%d" % [_checks, _fails])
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
	TutorialState.progress_path = _old_path
	GameState.tutorial_deck = ""
	GameState.deck_locked = false
	GameState.seed_locked = false
