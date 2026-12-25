extends "res://tests/lib/test_base.gd"
## 第三十三轮：牌组玩法教学关卡验收测试。
## 覆盖三块：
##   [1] 数据表 data/tables/deck_tutorials.json：15 套牌组各一节、步骤 check 合法、步骤能走通
##   [2] TutorialState：查找 / 本地化 / 进度落盘 / 脏数据防护
##   [3] 接线：GameState.tutorial_deck、菜单 TutorialButton、tutorials.tscn、
##       battle_screen 的 _lesson_level + 动作 note 钩子、battle_lesson 面板、结算返回按钮
##   [4] 每节启用 AI 对打能打完（不 RUNNING）——对手就是从 enemies.json 取的那一个，不凭空造牌
##
## 不碰玩家真实进度：TutorialState.progress_path 指到临时文件，跑完恢复并删掉。

const EXPECTED_CHECKS := 70

const TMP_PROGRESS := "user://tutorial_progress_test_tmp.json"
const REQUIRED_CHECKS: Array[String] = ["mulligan", "play_unit", "end_turn", "move", "attack", "win"]
const TEXT_KEYS: Array[String] = [
	"menu_tutorial", "tutorials_title", "tutorials_subtitle", "tutorials_list_title",
	"tutorials_progress_fmt", "tutorials_tag_cleared", "tutorials_tag_open",
	"tutorials_lesson_line_fmt", "tutorials_start", "tutorials_retry", "tutorials_back",
	"tutorials_steps_title", "tutorials_enemy_fmt", "tutorials_cleared_msg",
	"tutorials_open_msg", "lesson_step_fmt", "lesson_next_fmt", "lesson_skip",
	"lesson_done", "lesson_lost", "result_tutorial_back",
]

var _old_path: String = ""
var _old_lang: String = "zh_CN"


func _initialize() -> void:
	print("========== 第三十三轮 牌组玩法教学关卡测试 ==========")
	_old_path = TutorialState.progress_path
	_old_lang = DataLoader.language
	TutorialState.progress_path = TMP_PROGRESS
	_rm_progress()

	_test_data()
	_test_state()
	_test_wiring()
	_test_sim()

	_rm_progress()
	TutorialState.progress_path = _old_path
	DataLoader.language = _old_lang
	UiText.set_language(_old_lang)
	_finish()


func _rm_progress() -> void:
	if FileAccess.file_exists(TMP_PROGRESS):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP_PROGRESS))


func _write_raw(text: String) -> void:
	var f := FileAccess.open(TMP_PROGRESS, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(text)
	f.close()


func _enemy_ids() -> Dictionary:
	var out := {}
	var data: Dictionary = DataLoader.load_json("res://data/tables/enemies.json")
	for r in data.get("enemies", []):
		if typeof(r) == TYPE_DICTIONARY:
			out[str(r.get("id", ""))] = true
	return out


# ---------------------------------------------------------------- [1] 数据表

func _test_data() -> void:
	print("[1] data/tables/deck_tutorials.json")
	var data: Dictionary = TutorialState.table()
	_check(not data.is_empty(), "[1] deck_tutorials.json 能读到")
	var rows: Array = TutorialState.lessons()
	_check_eq(rows.size(), 15, "[1] 恰好 15 节教学（15 套牌组各一节）")

	var ids := {}
	var decks := {}
	var enemies := _enemy_ids()
	for r in rows:
		var d: Dictionary = r
		ids[str(d.get("id", ""))] = true
		decks[str(d.get("deck", ""))] = true
	_check_eq(ids.size(), rows.size(), "[1] 教学 id 全部唯一")
	_check_eq(decks.size(), rows.size(), "[1] 每节挂到不同牌组上")
	var missing_deck := ""
	for i in range(1, 16):
		var p := "res://data/decks/deck_%02d.json" % i
		if not decks.has(p):
			missing_deck = p
	_check(missing_deck == "", "[1] deck_01..deck_15 全部有教学（缺 %s）" % missing_deck)

	# 逐节校验字段 / 步骤
	var bad_fields := 0
	var bad_checks := 0
	var missing_checks := 0
	var bad_steps_count := 0
	var bad_endpoints := 0
	var bad_enemy := 0
	var bad_text := 0
	var field_on_five := 0
	for r in rows:
		var d: Dictionary = r
		for k in ["id", "deck", "name", "title", "title_en", "summary", "summary_en"]:
			if str(d.get(k, "")).strip_edges() == "":
				bad_fields += 1
		if not enemies.has(str(d.get("enemy", ""))):
			bad_enemy += 1
		var steps: Array = d.get("steps", [])
		if steps.size() < 6 or steps.size() > 9:
			bad_steps_count += 1
		if steps.is_empty():
			bad_endpoints += 1
			continue
		if str((steps[0] as Dictionary).get("check", "")) != "mulligan":
			bad_endpoints += 1
		if str((steps[steps.size() - 1] as Dictionary).get("check", "")) != "win":
			bad_endpoints += 1
		var seen := {}
		for s in steps:
			if typeof(s) != TYPE_DICTIONARY:
				bad_checks += 1
				continue
			var ck := str((s as Dictionary).get("check", ""))
			if not TutorialState.CHECKS.has(ck):
				bad_checks += 1
			seen[ck] = true
			if str((s as Dictionary).get("text", "")).strip_edges() == "" \
					or str((s as Dictionary).get("text_en", "")).strip_edges() == "":
				bad_text += 1
			# deck_11..15 没有 field 牌，不该出现 play_field 步骤
			if ck == "play_field" and ["tut_deck_11", "tut_deck_12", "tut_deck_13", "tut_deck_14", "tut_deck_15"].has(str(d.get("id", ""))):
				field_on_five += 1
		for ck in REQUIRED_CHECKS:
			if not seen.has(ck):
				missing_checks += 1
	_check_eq(bad_fields, 0, "[1] 每节 id/deck/name/title/title_en/summary/summary_en 非空")
	_check_eq(bad_enemy, 0, "[1] 每节 enemy 都是 enemies.json 里真实存在的 id")
	_check_eq(bad_steps_count, 0, "[1] 每节 steps 数量在 6~9 之间")
	_check_eq(bad_endpoints, 0, "[1] 每节首步 check=mulligan、末步 check=win")
	_check_eq(bad_checks, 0, "[1] 所有 check 都在 TutorialState.CHECKS 允许清单里")
	_check_eq(missing_checks, 0, "[1] 每节都含 mulligan/play_unit/end_turn/move/attack/win")
	_check_eq(bad_text, 0, "[1] 每步 text / text_en 都非空（双语齐全）")
	_check_eq(field_on_five, 0, "[1] deck_11..15（无 field 牌）没有 play_field 步骤")

	# 教学 id 与牌组一一对应
	_check_eq(str(TutorialState.lesson_for_deck("res://data/decks/deck_01.json").get("id", "")), "tut_deck_01",
		"[1] lesson_for_deck(deck_01) → tut_deck_01")
	_check_eq(str(TutorialState.lesson_for_deck("res://data/decks/deck_15.json").get("id", "")), "tut_deck_15",
		"[1] lesson_for_deck(deck_15) → tut_deck_15")
	_check(TutorialState.lesson_for_deck("res://data/decks/nope.json").is_empty(), "[1] 未知牌组 → 空")
	_check(TutorialState.lesson_for_deck("").is_empty(), "[1] 空路径 → 空")


# ---------------------------------------------------------------- [2] TutorialState

func _test_state() -> void:
	print("[2] TutorialState：查找 / 本地化 / 进度")
	_check_eq(TutorialState.total(), 15, "[2] TutorialState.total() == 15")
	var ls: Dictionary = TutorialState.lesson_by_id("tut_deck_03")
	_check(not ls.is_empty(), "[2] lesson_by_id(tut_deck_03) 查得到")
	_check(TutorialState.lesson_by_id("nope").is_empty(), "[2] 未知 id → 空")

	DataLoader.language = "zh_CN"
	var zh_title := TutorialState.localized(ls, "title")
	DataLoader.language = "en"
	var en_title := TutorialState.localized(ls, "title")
	DataLoader.language = "zh_CN"
	_check(zh_title != "" and en_title != "" and zh_title != en_title, "[2] localized 跟随 DataLoader.language 取中/英")
	var st0: Dictionary = (ls.get("steps", []) as Array)[0]
	DataLoader.language = "en"
	var en_text := TutorialState.step_text(st0)
	DataLoader.language = "zh_CN"
	var zh_text := TutorialState.step_text(st0)
	_check(zh_text != "" and en_text != "" and zh_text != en_text, "[2] step_text 也有中/英")

	# 进度落盘
	TutorialState.reset_progress()
	_check_eq(TutorialState.cleared_count(), 0, "[2] reset_progress 后 0 条")
	_check(not TutorialState.is_cleared("tut_deck_01"), "[2] 初始未通关")
	_check(TutorialState.mark_cleared("tut_deck_01"), "[2] mark_cleared(tut_deck_01) 成功")
	_check(TutorialState.is_cleared("tut_deck_01"), "[2] 之后 is_cleared 为 true")
	_check_eq(TutorialState.cleared_count(), 1, "[2] cleared_count == 1")
	_check(TutorialState.mark_cleared("tut_deck_01"), "[2] 重复 mark_cleared 仍返回 true")
	_check_eq(TutorialState.cleared_count(), 1, "[2] 重复 mark 不重复计数")
	_check(not TutorialState.mark_cleared("ghost_id"), "[2] 未知 id 的 mark_cleared 返回 false")
	_check(TutorialState.is_cleared("tut_deck_01"), "[2] 进度文件重读仍在（真落盘了）")
	_check_eq(str(TutorialState.next_lesson().get("id", "")), "tut_deck_02", "[2] next_lesson = 第一未通关那节")
	TutorialState.reset_progress()
	_check_eq(str(TutorialState.next_lesson().get("id", "")), "tut_deck_01", "[2] 清空后 next_lesson = 第一节")

	# 脏数据防护
	_write_raw("{ this is not json")
	_check_eq(TutorialState.cleared_count(), 0, "[2] 坏 JSON → 当没进度，不崩")
	_write_raw("{\"version\": 1, \"cleared\": [\"tut_deck_02\", \"ghost\", \"tut_deck_02\"]}")
	var cl: Array = TutorialState.cleared_ids()
	_check_eq(cl.size(), 1, "[2] 幽灵 id 与重复项被剔除")
	_check_eq(str(cl[0]), "tut_deck_02", "[2] 合法 id 保留")
	_write_raw("{\"version\": 1, \"cleared\": 123}")
	_check_eq(TutorialState.cleared_count(), 0, "[2] cleared 不是数组 → 当没进度")
	TutorialState.reset_progress()

	# 全通关后 next_lesson = 最后一节
	for r in TutorialState.lessons():
		TutorialState.mark_cleared(str((r as Dictionary).get("id", "")))
	_check_eq(TutorialState.cleared_count(), 15, "[2] 15 节全部 mark_cleared")
	_check_eq(str(TutorialState.next_lesson().get("id", "")), "tut_deck_15", "[2] 全通关后 next_lesson = 最后一节")
	TutorialState.reset_progress()


# ---------------------------------------------------------------- [3] 接线

func _test_wiring() -> void:
	print("[3] 接线：GameState / 菜单 / 场景 / battle_screen / battle_lesson / i18n")
	_check(FileAccess.file_exists("res://src/core/tutorial_state.gd"), "[3] src/core/tutorial_state.gd 存在")
	_check(FileAccess.file_exists("res://src/ui/battle_lesson.gd"), "[3] src/ui/battle_lesson.gd 存在")
	_check(FileAccess.file_exists("res://src/ui/tutorial_screen.gd"), "[3] src/ui/tutorial_screen.gd 存在")
	_check(FileAccess.file_exists("res://scenes/tutorials.tscn"), "[3] scenes/tutorials.tscn 存在")

	# GameState.tutorial_deck 字段存在且默认空（本测试进程里没人设过它）
	_check(str(GameState.tutorial_deck) == "", "[3] GameState.tutorial_deck 默认为空串")
	var old_story := GameState.story_chapter
	GameState.tutorial_deck = "res://data/decks/deck_01.json"
	GameState.story_chapter = "prologue"
	GameState.reset()
	_check(GameState.tutorial_deck == "" and GameState.story_chapter == "", "[3] GameState.reset() 会清 tutorial_deck 与 story_chapter")
	GameState.story_chapter = old_story

	var ms := FileAccess.get_file_as_string("res://src/ui/menu_screen.gd")
	_check(ms.contains("$TutorialButton"), "[3] menu_screen 绑了 TutorialButton")
	_check(ms.contains("scenes/tutorials.tscn"), "[3] menu_screen 的入口指向 tutorials.tscn")
	_check(ms.contains("menu_tutorial"), "[3] 教学按钮文案走 UiText menu_tutorial")
	_check(ms.contains("GameState.tutorial_deck = \"\""), "[3] 回主菜单清 tutorial_deck")
	_check(FileAccess.get_file_as_string("res://scenes/main_menu.tscn").contains("TutorialButton"),
		"[3] main_menu.tscn 里有 TutorialButton 节点")
	_check(FileAccess.get_file_as_string("res://tools/_gen_menu_scene.gd").contains("TutorialButton"),
		"[3] 菜单生成器同步加了 TutorialButton")

	var bs := FileAccess.get_file_as_string("res://src/ui/battle_screen.gd")
	_check(bs.contains("BattleLesson"), "[3] battle_screen preload 了 battle_lesson")
	_check(bs.contains("_h_lesson.start("), "[3] battle_screen 调用 _h_lesson.start")
	_check(bs.contains("_h_lesson.observe(sheet)"), "[3] battle_screen 的 _refresh 调 observe")
	_check(bs.contains("note(\"play_\""), "[3] _play 后记 note(\"play_\")")
	_check(bs.contains("note(\"move\")"), "[3] _move 后记 note(move)")
	_check(bs.contains("note(\"attack\")"), "[3] _attack 后记 note(attack)")
	_check(bs.contains("note(\"end_turn\")"), "[3] 结束回合记 note(end_turn)")
	_check(bs.contains("note(\"mulligan\")"), "[3] 换牌确认记 note(mulligan)")
	_check(bs.contains("TutorialState.lesson_for_deck("), "[3] 按牌组路径取教学")
	_check(bs.contains("_lesson_level("), "[3] 教学对手走 _lesson_level(deck)")
	_check(FileAccess.get_file_as_string("res://src/ui/battle_tutorial.gd").contains("tutorial_deck"),
		"[3] G10 新手引导在教学关里让位给教学面板")
	var bo := FileAccess.get_file_as_string("res://src/ui/battle_overlays.gd")
	_check(bo.contains("result_tutorial_back"), "[3] 结算里有「返回教学列表」")
	var bl := FileAccess.get_file_as_string("res://src/ui/battle_lesson.gd")
	_check(bl.contains("mark_cleared("), "[3] 通关会 TutorialState.mark_cleared")
	_check(bl.contains("lesson_lost"), "[3] 失败有提示文案")
	_check(bl.contains("UiText.tf(\"lesson_step_fmt\""), "[3] 步骤计数走 lesson_step_fmt")
	_check(bl.contains("lesson_next_fmt"), "[3] 下一步预览走 lesson_next_fmt")

	# ui_text 中英齐全
	var ut: Dictionary = DataLoader.load_json("res://data/tables/ui_text.json")
	var zh: Dictionary = ut.get("texts", {})
	var en: Dictionary = ut.get("texts_en", {})
	var miss := 0
	for k in TEXT_KEYS:
		if str(zh.get(k, "")).strip_edges() == "" or str(en.get(k, "")).strip_edges() == "":
			miss += 1
	_check_eq(miss, 0, "[3] %d 个新 ui_text key 中英都非空（缺 %d）" % [TEXT_KEYS.size(), miss])


# ---------------------------------------------------------------- [4] 教学对局能打完

func _test_sim() -> void:
	print("[4] 每节教学对局（真实账号建局 → AI 对打）能打完")
	var table := ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")
	var running := 0
	var checked := 0
	var enemies_raw: Array = DataLoader.load_json("res://data/tables/enemies.json").get("enemies", [])
	for r in TutorialState.lessons():
		var ls: Dictionary = r
		var deck_path := str(ls.get("deck", ""))
		var eid := str(ls.get("enemy", ""))
		var row: Dictionary = {}
		for e in enemies_raw:
			if typeof(e) == TYPE_DICTIONARY and str(e.get("id", "")) == eid:
				row = e
				break
		if deck_path == "" or row.is_empty():
			continue
		checked += 1
		var deck := DataLoader.load_deck(deck_path)
		var phq := DataLoader.load_deck_hq(deck_path)
		var enemy_deck := DataLoader.load_deck(str(row.get("deck", "")))
		var ehq: Dictionary = DataLoader.load_hq(str(row.get("hq", "hq_default")))
		if int(row.get("hp", 0)) > 0:
			ehq = ehq.duplicate()
			ehq["defense"] = int(row.get("hp", 0))
		var me := Unit.from_dict({"id": "player", "name": "t", "hp": 60, "attack": 0})
		var foe := Unit.from_dict({"id": eid, "name": "e", "hp": 9999, "attack": 0, "owner": "enemy"})
		var foes: Array[Unit] = [foe]
		var b := Battle.new()
		b.setup(me, foes, deck, table, 424242, phq, ehq, enemy_deck)
		b.set_nation("player", DataLoader.load_deck_nation(deck_path))
		b.set_nation("enemy", str(row.get("nation", "")))
		var prof := str(row.get("ai_profile", ""))
		if prof != "":
			b.set_ai_profile("enemy", prof)
		var res := b.run_auto(40)
		if res != "WIN" and res != "LOSE":
			running += 1
	_check_eq(checked, 15, "[4] 15 节都有牌组 + 合法 enemy，能建局")
	_check_eq(running, 0, "[4] 15 节教学对局都能分出胜负（RUNNING=%d）" % running)
