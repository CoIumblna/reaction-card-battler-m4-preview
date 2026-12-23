extends "res://tests/lib/test_base.gd"
## 第二十八轮：剧情模式「对抗圣土化」验收测试。
## 覆盖三块：
##   [1] 章节数据表 data/tables/story_chapters.json 的结构与合法性（9 章 / 7 国 / 9 个剧情敌人）
##   [2] StoryState：解锁顺序 / 通关落盘 / 默认选中章节 / 中英切换
##   [3] 接线：主菜单 StoryButton、scenes/story.tscn、battle_screen._story_level、battle_overlays 记进度
##
## 不碰玩家真实进度：StoryState.progress_path 指到临时文件，跑完恢复并删掉。

const EXPECTED_CHECKS := 114

const STORY_PATH := "res://data/tables/story_chapters.json"
const TMP_PROGRESS := "user://story_progress_test_tmp.json"
const NATIONS: Array[String] = ["mondstadt", "liyue", "inazuma", "sumeru", "fontaine", "natlan", "snezhnaya"]
const ELEMENTS: Array[String] = ["fire", "ice", "lightning", "water", "wind", "geo", "dendro", "none"]

var _old_path: String = ""
var _old_lang: String = "zh_CN"


func _initialize() -> void:
	print("========== 第二十八轮 剧情模式「对抗圣土化」测试 ==========")
	_old_path = StoryState.progress_path
	_old_lang = DataLoader.language
	StoryState.progress_path = TMP_PROGRESS
	_rm_progress()

	_test_data()
	_test_state()
	_test_wiring()
	_test_battle_hookup()
	_test_story_rules()
	_test_story_ui_extras()

	_rm_progress()
	StoryState.progress_path = _old_path
	DataLoader.language = _old_lang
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


# ---------------------------------------------------------------- [1] 章节数据表

func _test_data() -> void:
	print("[1] story_chapters.json —— 九章 / 七国 / 敌人字段")
	var data: Dictionary = DataLoader.load_json(STORY_PATH)
	_check(not data.is_empty(), "[1] story_chapters.json 能读出来")
	_check(str(data.get("title_en", "")) != "" and str(data.get("subtitle_en", "")) != "",
		"[1] 表头有 title_en / subtitle_en")
	var rows: Array = data.get("chapters", [])
	_check_eq(rows.size(), 9, "[1] 共 9 章（序章 + 七国试炼 + 终章）")

	var ids := {}
	var titles := {}
	var orders: Array = []
	var bad_kind := 0
	var no_title := 0
	for r in rows:
		ids[str(r.get("id", ""))] = true
		titles[str(r.get("title", ""))] = true
		orders.append(int(r.get("order", -1)))
		if str(r.get("title", "")) == "" or str(r.get("title_en", "")) == "":
			no_title += 1
		if not ["prologue", "trial", "finale"].has(str(r.get("kind", ""))):
			bad_kind += 1
	_check_eq(ids.size(), 9, "[1] 9 个章节 id 互不重复")
	_check_eq(titles.size(), 9, "[1] 9 个章节标题互不重复")
	_check_eq(no_title, 0, "[1] 每章都有 title 与 title_en")
	_check_eq(bad_kind, 0, "[1] kind 只有 prologue / trial / finale")

	orders.sort()
	var seq_ok := true
	for i in range(orders.size()):
		if int(orders[i]) != i:
			seq_ok = false
	_check(seq_ok, "[1] order 是 0..8 连号")
	_check_eq(str(rows[0].get("kind", "")), "prologue", "[1] 第一章是序章")
	_check_eq(str(rows[8].get("kind", "")), "finale", "[1] 最后一章是终章")

	# 七国试炼：kind==trial 的 7 章，nation 正好是七国各一
	var trial_nations: Array = []
	var trial_ok := 0
	var bad_story := 0
	var bad_principle := 0
	for r in rows:
		if str(r.get("kind", "")) != "trial":
			continue
		trial_nations.append(str(r.get("nation", "")))
		if str(r.get("principle", "")) != "" and str(r.get("principle_en", "")) != "":
			trial_ok += 1
		var sz: int = (r.get("story", []) as Array).size()
		var se: int = (r.get("story_en", []) as Array).size()
		if sz == 0 or sz != se:
			bad_story += 1
	_check_eq(trial_nations.size(), 7, "[1] trial 章节有 7 章")
	_check_eq(trial_ok, 7, "[1] 七国试炼每章都有 principle 与 principle_en")
	_check_eq(bad_story, 0, "[1] 每章 story 与 story_en 段数一致且非空")
	trial_nations.sort()
	var want := NATIONS.duplicate()
	want.sort()
	_check_eq(trial_nations, want, "[1] 七国试炼的 nation 正好覆盖七国")

	# 每章文案齐全（epigraph / victory / story）
	var missing_text := 0
	for r in rows:
		for k in ["place", "place_en", "epigraph", "epigraph_en", "victory", "victory_en"]:
			if str(r.get(k, "")) == "":
				missing_text += 1
	_check_eq(missing_text, 0, "[1] 每章 place / epigraph / victory 中英齐全")

	# 敌人字段
	var enemy_ids := {}
	var bad_enemy := 0
	var bad_deck := 0
	var bad_hq := 0
	var bad_profile := 0
	var bad_elem := 0
	var bad_stat := 0
	var bad_nation := 0
	for r in rows:
		var e = r.get("enemy", {})
		if typeof(e) != TYPE_DICTIONARY or (e as Dictionary).is_empty() or str(e.get("id", "")) == "":
			bad_enemy += 1
			continue
		enemy_ids[str(e.get("id", ""))] = true
		for k in ["name", "name_en", "desc", "desc_en"]:
			if str(e.get(k, "")) == "":
				bad_enemy += 1
		if int(e.get("hp", 0)) <= 0 or int(e.get("attack", 0)) < 0:
			bad_stat += 1
		if not ELEMENTS.has(str(e.get("element", ""))):
			bad_elem += 1
		if not AIBrain.PROFILE_IDS.has(str(e.get("ai_profile", ""))):
			bad_profile += 1
		if not NATIONS.has(str(e.get("nation", ""))):
			bad_nation += 1
		var deck := str(e.get("deck", ""))
		if not FileAccess.file_exists(deck) or DataLoader.load_deck(deck).is_empty():
			bad_deck += 1
		var hq := DataLoader.load_hq(str(e.get("hq", "")))
		if hq.is_empty() or str(hq.get("nation", "")) != str(e.get("nation", "")):
			bad_hq += 1
		if str(r.get("kind", "")) == "trial" and str(e.get("nation", "")) != str(r.get("nation", "")):
			bad_nation += 1
	_check_eq(bad_enemy, 0, "[1] 每章 enemy 都带齐 id/name/name_en/desc/desc_en")
	_check_eq(enemy_ids.size(), 9, "[1] 9 个剧情敌人的 id 互不重复")
	_check_eq(bad_stat, 0, "[1] 敌人 hp > 0 且 attack >= 0")
	_check_eq(bad_elem, 0, "[1] 敌人 element 合法")
	_check_eq(bad_profile, 0, "[1] 敌人 ai_profile 合法")
	_check_eq(bad_nation, 0, "[1] 敌人 nation 合法且与试炼章节国家一致")
	_check_eq(bad_deck, 0, "[1] 敌人 deck 文件存在且能 load_deck")
	_check_eq(bad_hq, 0, "[1] 敌人 hq 能 load_hq 且总部国家与敌人国家一致")

	# 难度爬升：hp 随 order 非递减
	var hp_ok := true
	var last_hp := 0
	for r in rows:
		var e = r.get("enemy", {})
		var hp := int(e.get("hp", 0)) if typeof(e) == TYPE_DICTIONARY else 0
		if hp < last_hp:
			hp_ok = false
		last_hp = hp
	_check(hp_ok, "[1] 剧情敌人的总部血量随章节非递减（难度爬升）")


# ---------------------------------------------------------------- [2] StoryState

func _test_state() -> void:
	print("[2] StoryState —— 解锁顺序 / 通关落盘 / 默认章节")
	StoryState.reset_progress()
	_check_eq(StoryState.total(), 9, "[2] StoryState.total() == 9")
	_check_eq(StoryState.chapters().size(), 9, "[2] StoryState.chapters() 有 9 条")
	_check_eq(StoryState.chapter_index("trial_liyue"), 2, "[2] chapter_index('trial_liyue') == 2")
	_check_eq(StoryState.chapter_index("nope"), -1, "[2] 未知 id 的 chapter_index == -1")
	_check_eq(str(StoryState.chapter_by_id("trial_liyue").get("id", "")), "trial_liyue",
		"[2] chapter_by_id 取得到对应章节")

	_check(StoryState.is_unlocked("prologue"), "[2] 新进度下序章永远解锁")
	_check(not StoryState.is_unlocked("trial_mondstadt"), "[2] 新进度下第二章未解锁")
	_check_eq(str(StoryState.next_chapter().get("id", "")), "prologue", "[2] 新进度默认选序章")

	_check(StoryState.mark_cleared("nope") == false, "[2] mark_cleared 未知 id 返回 false")
	_check(StoryState.mark_cleared("prologue") == true, "[2] mark_cleared('prologue') 返回 true")
	_check(StoryState.is_cleared("prologue"), "[2] 序章记为已通关")
	_check_eq(StoryState.cleared_count(), 1, "[2] cleared_count == 1")
	_check(StoryState.is_unlocked("trial_mondstadt"), "[2] 通关序章后第二章解锁")
	_check(not StoryState.is_unlocked("trial_liyue"), "[2] 第二章未通关，第三章仍锁定")
	_check_eq(str(StoryState.next_chapter().get("id", "")), "trial_mondstadt",
		"[2] 默认章节跳到下一个可挑战的 trial_mondstadt")

	# 幂等：重复 mark 不重复写
	_check(StoryState.mark_cleared("prologue") == true, "[2] 重复 mark_cleared 仍返回 true")
	_check_eq(StoryState.cleared_count(), 1, "[2] 重复 mark_cleared 不增加计数")

	# 落盘文件
	_check(FileAccess.file_exists(TMP_PROGRESS), "[2] 进度写到 progress_path 指定的文件")
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(TMP_PROGRESS))
	_check(typeof(parsed) == TYPE_DICTIONARY and int(parsed.get("version", 0)) == 1
		and (parsed.get("cleared", []) as Array).has("prologue"),
		"[2] 进度文件有 version=1 且 cleared 含 prologue")
	_check_eq((StoryState.read_progress().get("cleared", []) as Array).size(), 1,
		"[2] read_progress 回读 1 条")

	# 全通关
	for r in StoryState.chapters():
		StoryState.mark_cleared(str(r.get("id", "")))
	_check_eq(StoryState.cleared_count(), 9, "[2] 全部通关后 cleared_count == 9")
	_check(StoryState.is_unlocked("finale"), "[2] 全通关后终章解锁")
	_check_eq(str(StoryState.next_chapter().get("id", "")), "finale", "[2] 全通关默认选终章")

	# 重置
	_check(StoryState.reset_progress() == true, "[2] reset_progress 返回 true")
	_check_eq(StoryState.cleared_count(), 0, "[2] reset_progress 后 cleared_count == 0")
	_check(not StoryState.is_unlocked("trial_mondstadt"), "[2] reset 后第二章重新锁定")

	# 中英切换
	var ch: Dictionary = StoryState.chapter_by_id("trial_mondstadt")
	DataLoader.language = "en"
	_check_eq(StoryState.localized(ch, "title"), str(ch.get("title_en", "")),
		"[2] en 下 localized 取 title_en")
	_check_eq((StoryState.story_paragraphs(ch) as Array).size(), (ch.get("story_en", []) as Array).size(),
		"[2] en 下 story_paragraphs 取 story_en 的段数")
	DataLoader.language = _old_lang
	_check_eq(StoryState.localized(ch, "title"), str(ch.get("title", "")),
		"[2] zh_CN 下 localized 取中文 title")

	# 脏进度文件：不能崩、不能虚增进度
	_write_raw("这不是 JSON {{{")
	_check((StoryState.read_progress().get("cleared", []) as Array).is_empty(),
		"[2] 坏 JSON → 当没进度（不崩）")
	_write_raw("{\"version\":1,\"cleared\":null}")
	_check((StoryState.read_progress().get("cleared", []) as Array).is_empty(),
		"[2] cleared:null → 空进度（不崩）")
	_write_raw("{\"version\":1,\"cleared\":\"prologue\"}")
	_check_eq(StoryState.cleared_count(), 0, "[2] cleared 是字符串 → 不拆字、不虚增")
	_write_raw("{\"version\":1,\"cleared\":[\"prologue\",\"ghost\",\"prologue\"]}")
	_check_eq(StoryState.cleared_count(), 1, "[2] ghost / 重复 id 被过滤，只留 prologue")
	_check(StoryState.is_cleared("prologue") and not StoryState.is_cleared("ghost"),
		"[2] 过滤后 prologue 仍算已通关、ghost 被忽略")
	_write_raw("{\"version\":1,\"cleared\":[\"prologue\"]}")
	_check_eq(str(StoryState.next_chapter().get("id", "")), "trial_mondstadt",
		"[2] 正常进度仍能算出下一章 trial_mondstadt")

	# 9 章顺序解锁链
	StoryState.reset_progress()
	var chain_ok := true
	var rows2: Array = StoryState.chapters()
	for i in range(rows2.size()):
		var cid_i := str(rows2[i].get("id", ""))
		if not StoryState.is_unlocked(cid_i):
			chain_ok = false
		StoryState.mark_cleared(cid_i)
	_check(chain_ok, "[2] 9 章链：每一章在通关上一章后都解锁")
	_check_eq(StoryState.cleared_count(), 9, "[2] 9 章链通关后 cleared_count == 9")
	StoryState.reset_progress()
	_check_eq(StoryState.cleared_count(), 0, "[2] 链测试后 reset 干净")

	# 真进度不受影响（临时进度文件与玩家存档路径不同）
	_check(TMP_PROGRESS != StoryState.PROGRESS_PATH, "[2] 测试用的是临时进度文件，不写玩家存档")
	_check_eq(StoryState.PROGRESS_PATH, "user://story_progress.json", "[2] 玩家进度路径固定为 user://story_progress.json")


# ---------------------------------------------------------------- [3] 接线

func _test_wiring() -> void:
	print("[3] 接线：主菜单 / story.tscn / battle_screen / battle_overlays / ui_text")
	var menu_src := FileAccess.get_file_as_string("res://src/ui/menu_screen.gd")
	var menu_tscn := FileAccess.get_file_as_string("res://scenes/main_menu.tscn")
	var battle_src := FileAccess.get_file_as_string("res://src/ui/battle_screen.gd")
	var overlays_src := FileAccess.get_file_as_string("res://src/ui/battle_overlays.gd")

	_check(ResourceLoader.exists("res://scenes/story.tscn"), "[3] scenes/story.tscn 存在")
	_check(ResourceLoader.exists("res://src/ui/story_screen.gd"), "[3] src/ui/story_screen.gd 存在")
	_check(menu_tscn.contains("name=\"StoryButton\""), "[3] main_menu.tscn 有 StoryButton 节点")
	_check(menu_src.contains("res://scenes/story.tscn"), "[3] menu_screen.gd 里接上了 story.tscn")
	_check(menu_src.contains("StoryButton"), "[3] menu_screen.gd 引用了 StoryButton")
	_check(battle_src.contains("_story_level") and battle_src.contains("story_chapter"),
		"[3] battle_screen.gd 有 _story_level 且读 story_chapter")
	_check(overlays_src.contains("StoryState.mark_cleared"), "[3] battle_overlays.gd 胜利时调 StoryState.mark_cleared")
	_check(overlays_src.contains("result_story_back"), "[3] battle_overlays.gd 有「返回剧情」按钮文案 key")
	var back_at := overlays_src.find("result_story_back")
	var back_seg := overlays_src.substr(back_at, 300) if back_at >= 0 else ""
	_check(back_seg.contains("GameState.story_chapter = \"\""),
		"[3] 「返回剧情」离开剧情战也清 story_chapter（与其余返回路径一致）")
	var layout_src := FileAccess.get_file_as_string("res://src/ui/battle_layout.gd")
	_check(menu_src.contains("GameState.story_chapter = \"\"")
		and layout_src.contains("GameState.story_chapter = \"\"")
		and overlays_src.contains("GameState.story_chapter = \"\""),
		"[3] 回主菜单的路径都清 GameState.story_chapter（菜单 _ready + 战斗顶栏 + 结算）")
	_check(battle_src.contains("set_ai_profile"), "[3] battle_screen 把剧情敌人的 ai_profile 显式设进 battle")
	_check(battle_src.contains("ehq[\"element\"] = lvl_el"), "[3] battle_screen 把剧情试炼的 HQ 元素对齐该章元素")

	var ui: Dictionary = DataLoader.load_json("res://data/tables/ui_text.json")
	var zh: Dictionary = ui.get("texts", {})
	var en: Dictionary = ui.get("texts_en", {})
	var need := ["menu_story", "story_start", "story_back", "story_retry", "story_chapters",
		"story_tag_cleared", "story_tag_open", "story_tag_locked", "story_progress_fmt",
		"story_chapter_line_fmt", "story_enemy_fmt", "story_cleared_msg", "story_open_msg",
		"story_locked_msg", "story_principle_prefix", "story_epigraph_fmt", "story_deck_fmt",
		"story_deck_default", "story_deck_hint", "result_story_back",
		"story_ending", "story_ending_title", "story_ending_close",
		"story_reset", "story_reset_confirm"]
	var miss := 0
	for k in need:
		if not zh.has(k) or not en.has(k):
			miss += 1
	_check_eq(miss, 0, "[3] %d 个剧情 ui_text key 中英都有" % need.size())

	var story_src := FileAccess.get_file_as_string("res://src/ui/story_screen.gd")
	var used_ok := true
	for k in ["story_start", "story_back", "story_retry", "story_chapters",
			"story_tag_cleared", "story_tag_open", "story_tag_locked", "story_progress_fmt",
			"story_chapter_line_fmt", "story_enemy_fmt", "story_cleared_msg", "story_open_msg",
			"story_locked_msg", "story_principle_prefix", "story_epigraph_fmt", "story_deck_fmt",
			"story_deck_default", "story_deck_hint",
			"story_ending", "story_ending_title", "story_ending_close",
			"story_reset", "story_reset_confirm"]:
		if not story_src.contains(k):
			used_ok = false
	_check(used_ok, "[3] story_screen.gd 用到了上述剧情 key")


# ---------------------------------------------------------------- [4] 战斗接线

func _test_battle_hookup() -> void:
	print("[4] battle_screen._story_level —— 剧情敌人被正确喂给建局逻辑")
	var scr = load("res://src/ui/battle_screen.gd")
	var inst = scr.new()
	var lv: Dictionary = inst.call("_story_level", "trial_fontaine")
	_check(not lv.is_empty(), "[4] _story_level('trial_fontaine') 返回非空字典")
	_check_eq(str(lv.get("id", "")), "shade_fontaine", "[4] id == shade_fontaine")
	_check_eq(str(lv.get("display_name", "")), "天钉之影 · 水", "[4] display_name 取到中文敌人名")
	_check_eq(int(lv.get("hp", 0)), 28, "[4] hp == 28")
	_check_eq(str(lv.get("hq", "")), "hq_nat_fontaine", "[4] hq == hq_nat_fontaine")
	_check_eq(str(lv.get("nation", "")), "fontaine", "[4] nation == fontaine")
	_check_eq(str(lv.get("deck", "")), "res://data/decks/deck_05.json", "[4] deck == deck_05")
	_check_eq(str(lv.get("element", "")), "water", "[4] element == water")
	_check_eq(str(lv.get("ai_profile", "")), "control", "[4] ai_profile == control（会被设进 battle）")
	_check(inst.call("_story_level", "nope").is_empty(), "[4] 未知章节返回空字典")
	_check(inst.call("_story_level", "prologue").get("id", "") == "sanct_herald",
		"[4] 序章敌人 id == sanct_herald")
	inst.free()


# ---------------------------------------------------------------- [5] 剧情专属规则接口

func _test_story_rules() -> void:
	print("[5] StoryRules —— 专属规则预留接口（第二十九轮）")
	_check(ResourceLoader.exists("res://src/core/story_rules.gd"), "[5] src/core/story_rules.gd 存在")
	_check_eq(StoryRules.RULE_FIELD, "rule", "[5] RULE_FIELD == rule")
	_check(StoryRules.rule_of({}).is_empty(), "[5] 无 rule 的章节 → rule_of 空字典")
	_check(StoryRules.rule_of({"rule": "x"}).is_empty(), "[5] rule 非字典 → 忽略")
	_check(StoryRules.rule_of({"rule": {"id": ""}}).is_empty(), "[5] rule.id 为空 → 忽略")
	var r := StoryRules.rule_of({"rule": {"id": "demo", "params": {"turns": 3}}})
	_check_eq(str(r.get("id", "")), "demo", "[5] rule_of 返回 id")
	_check(not StoryRules.apply(null, {"rule": {"id": "_no_such_rule_"}}),
		"[5] 未注册的规则 id → apply false 且不崩")
	var got_battle := [null]
	var got_id := [""]
	var got_turns := [0]
	var handler := func(b, ch, rule) -> void:
		got_battle[0] = b
		got_id[0] = str(rule.get("id", ""))
		got_turns[0] = int((rule.get("params", {}) as Dictionary).get("turns", 0))
	_check(StoryRules.register("_probe_rule", handler), "[5] register 成功")
	_check(StoryRules.has_handler("_probe_rule"), "[5] has_handler 为 true")
	var dummy := {"fake": true}
	var chapter := {"id": "x", "rule": {"id": "_probe_rule", "params": {"turns": 5}}}
	_check(StoryRules.apply(dummy, chapter), "[5] 已注册规则 → apply true")
	_check(typeof(got_battle[0]) == TYPE_DICTIONARY and bool(got_battle[0].get("fake", false)),
		"[5] handler 收到 battle 参数")
	_check_eq(got_id[0], "_probe_rule", "[5] handler 收到 rule.id")
	_check_eq(got_turns[0], 5, "[5] handler 收到 rule.params.turns")
	StoryRules.unregister("_probe_rule")
	_check(not StoryRules.has_handler("_probe_rule"), "[5] unregister 生效")
	_check(not StoryRules.register("", handler), "[5] 空 id 不能注册")
	var bad := 0
	for ch in StoryState.chapters():
		if (ch as Dictionary).has("rule"):
			var rr = ch.get("rule")
			if typeof(rr) != TYPE_DICTIONARY or str((rr as Dictionary).get("id", "")) == "":
				bad += 1
	_check_eq(bad, 0, "[5] 章节表里没有非法 rule 字段（当前九章都没写 rule）")
	var bsrc := FileAccess.get_file_as_string("res://src/ui/battle_screen.gd")
	_check(bsrc.contains("StoryRules.apply("), "[5] battle_screen 在 start_battle 前调 StoryRules.apply")
	StoryRules.clear_handlers()


# ---------------------------------------------------------------- [6] 界面新增按钮

func _test_story_ui_extras() -> void:
	print("[6] 剧情界面新增：重看结局 / 重来一周目")
	var src := FileAccess.get_file_as_string("res://src/ui/story_screen.gd")
	_check(src.contains("_ending_btn"), "[6] story_screen 有 _ending_btn")
	_check(src.contains("_reset_btn"), "[6] story_screen 有 _reset_btn")
	_check(src.contains("reset_progress()"), "[6] 重来一周目调 StoryState.reset_progress()")
	_check(src.contains("func _show_ending"), "[6] story_screen 有 _show_ending（结局回顾层）")
	_check(src.contains("story_ending_title"), "[6] story_screen 用 story_ending_title")
	_check(src.contains("story_ending_close"), "[6] story_screen 用 story_ending_close")
	_check(src.contains("story_reset_confirm"), "[6] story_screen 用 story_reset_confirm")
	_check(src.contains("_reset_armed"), "[6] 重来一周目是二次确认（_reset_armed）")
