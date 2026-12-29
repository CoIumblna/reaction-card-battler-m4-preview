extends "res://src/ui/battle_screen_base.gd"
## 战斗界面 BattleScreen：把 Battle 的只读快照画出来，把点击翻译成 core 的调用。
##
## 规格：docs/implementation-tasks.md §37.1–§37.9（M4 主干）
##
## 【分层】
## Battle（core）→ snapshot() → sheet（纯数据）→ 四个 controller（纯计算）→ 本文件 + 同目录 battle_*.gd 子域 helper（摆控件）
## 状态与常量都在父类 battle_screen_base.gd（本文件 extends 它）；controller 谁都不认识 Battle 的字段。
##
## 【本文件现在只负责】
##   · 生命周期与总调度：_ready / _new_battle / _level_entry / _confirm_mulligan / _refresh / _process
##   · 共享文案 U() 与短期反馈 _say()
##   · 每个被搬走函数的同名 thin delegate（一行转调对应 helper），外部 `screen.call("_xxx", ...)` 全部照旧
##
## 【子域 helper（组合：RefCounted + 宿主引用 screen，不是节点、不进树）】
##   · _h_layout     → battle_layout.gd       静态界面搭建（_build / _tighten_button）
##   · _h_tutorial   → battle_tutorial.gd     G10 新手引导覆盖层
##   · _h_overlays   → battle_overlays.gd     抉择面板 / 结算面板
##   · _h_cast       → battle_cast.gd         指令卡展示窗（右侧竖卡 + 入场/退场 tween）
##   · _h_hud        → battle_hud.gd          KARDS 式 HUD / 战报字段 / 场地展示区 / 反制席标签
##   · _h_inspect    → battle_inspect.gd      查看类交互（牌堆查看器入口、悬停放大卡 / 钉住、场地牌详情）
##   · _h_nation     → battle_nation.gd       国情值 / 流派 A·B / 可花档位 / 等点目标的流派技能
##   · _h_skills     → battle_skills.gd       单位 / 总部主动技能查询与释放
##   · _h_fx         → battle_fx_state.gd     演出快照 / 坐标换算 / 合法集合与指向查询
##   · _h_anim       → battle_anim.gd         动作落地与动画对账（_play / _attack / _move / _animate）
##   · _h_input      → battle_input.gd        点击 / 选择输入（手牌点击、单位点击、线点击、右键）
##   · _h_targeting  → battle_targeting.gd    拖拽状态机（手牌/单位 drag）+ 落点判据 + 伤害预览
##   · _h_multi      → battle_multi_target.gd 多目标指定（部署多目标 / 指令多目标 / 钳击搭档）与悬停箭头模式
##
## 【为什么输入要过 controller】
## 「点这张牌能打谁」「点这个单位能走哪」是规则，规则只能有一份。
## 这里只做：拿到点击 → 问 controller → 拿到 {"action": ...} → 拿着参数调 core。

# ---- 子域 helper 脚本（preload，不新增 class_name 全局类）
const SaveState := preload("res://src/core/save_state.gd")
## 【第三十七轮】性能浮层（F3 开关）。文件早已写好（docs/pvp-api §10.10 的「三行接入」），
## 但一直没挂进战斗界面 → 本轮接上；同时把 PerfStats.note_refresh / note_snapshot 两个计数口接上。
const PerfMonitorScript := preload("res://src/ui/perf_monitor.gd")
## 【自动存档 · 无头门控】无头测试进程默认不写真实槽位 1（避免 run_tests 的 UI 测试覆盖玩家存档）；
## 加用户参数 `-- --autosave-headless` 显式打开（无头验证自动存档用）。窗口游玩始终是开的。
const AUTOSAVE_HEADLESS_ARG := "--autosave-headless"
const BattleLayout := preload("res://src/ui/battle_layout.gd")
const BattleTutorial := preload("res://src/ui/battle_tutorial.gd")
const BattleLesson := preload("res://src/ui/battle_lesson.gd")
const BattleOverlays := preload("res://src/ui/battle_overlays.gd")
const BattleCast := preload("res://src/ui/battle_cast.gd")
const BattleHud := preload("res://src/ui/battle_hud.gd")
const BattleInspect := preload("res://src/ui/battle_inspect.gd")
const BattleNation := preload("res://src/ui/battle_nation.gd")
const BattleSkills := preload("res://src/ui/battle_skills.gd")
const BattleFxState := preload("res://src/ui/battle_fx_state.gd")
const BattleAnim := preload("res://src/ui/battle_anim.gd")
const BattleInput := preload("res://src/ui/battle_input.gd")
const BattleTargeting := preload("res://src/ui/battle_targeting.gd")
const BattleMultiTarget := preload("res://src/ui/battle_multi_target.gd")

# ---- helper 实例（均在 _ready() 里创建；只持有本实例引用，状态仍在本实例上）
var _h_layout: BattleLayout = null
var _h_tutorial: BattleTutorial = null
var _h_lesson: BattleLesson = null
var _h_overlays: BattleOverlays = null
var _h_cast: BattleCast = null
var _h_hud: BattleHud = null
var _h_inspect: BattleInspect = null
var _h_nation: BattleNation = null
var _h_skills: BattleSkills = null
var _h_fx: BattleFxState = null
var _h_anim: BattleAnim = null
var _h_input: BattleInput = null
var _h_targeting: BattleTargeting = null
var _h_multi: BattleMultiTarget = null


func _ready() -> void:
	theme = UiTheme.make_theme()
	_demo = OS.get_cmdline_user_args().has("--demo")
	hand_ctl = load("res://src/ui/hand_controller.gd").new()
	play_ctl = load("res://src/ui/play_controller.gd").new()
	board_ctl = load("res://src/ui/board_controller.gd").new()
	turn_ctl = load("res://src/ui/turn_controller.gd").new()
	fx = load("res://src/ui/fx.gd").new()

	var sg = load("res://src/ui/settings.gd").new()
	sg.call("load")
	fx.call("set_enabled", bool(sg.get("fx_enabled")))

	# 子域 helper 先就位（组合模式：只注入宿主引用，不建节点、不改树序），下面 _build()/刷新才会调到它们。
	_h_layout = BattleLayout.new(self)
	_h_tutorial = BattleTutorial.new(self)
	_h_lesson = BattleLesson.new(self)
	_h_overlays = BattleOverlays.new(self)
	_h_cast = BattleCast.new(self)
	_h_hud = BattleHud.new(self)
	_h_inspect = BattleInspect.new(self)
	_h_nation = BattleNation.new(self)
	_h_skills = BattleSkills.new(self)
	_h_fx = BattleFxState.new(self)
	_h_anim = BattleAnim.new(self)
	_h_input = BattleInput.new(self)
	_h_targeting = BattleTargeting.new(self)
	_h_multi = BattleMultiTarget.new(self)
	_load_reaction_names()
	_build()
	_new_battle(int(GameState.seed_value))
	_refresh()
	_maybe_show_tutorial()
	# 性能浮层：最后挂（_ready 里要在 _build 之后），F3 切换，初始隐藏。
	_perf_mon = PerfMonitorScript.new()
	add_child(_perf_mon)
	_perf_mon.call("setup", battle)


# ================================================================ 开局

func _new_battle(seed_value: int = 1) -> void:
	# 【第三十七轮 · 继续存档】主菜单「继续」把整份存档暂存在 GameState.resume_state；
	# 这里取走并立刻清空（「再来一局」/ 正常进新局都不会再读到旧档）。
	var resumed: Dictionary = GameState.resume_state
	GameState.resume_state = {}
	# 进新局：本局的自动存档回合重置（下一次玩家回合开始会写一份新的槽位 1）。
	_saved_turn = -1
	# 继续：按存档 meta 重建同一局（牌组 / 关卡 / 种子）；存在才覆盖。
	if not resumed.is_empty():
		var meta = resumed.get("meta", {})
		if typeof(meta) == TYPE_DICTIONARY:
			if meta.has("deck_path"):
				GameState.selected_deck = str(meta.get("deck_path", ""))
			if meta.has("level_index"):
				GameState.selected_level = int(meta.get("level_index", 0))
			if meta.has("seed"):
				seed_value = int(meta.get("seed", seed_value))
	# 【重开】清掉上一局残留的「等目标 / 拖拽」态（ops-audit F2）：
	# 对局若停在「等钳击搭档」时结束，再点「再来一局」→ 新局点单位会被 _resolve_pincer_pick 吞掉。
	_pincer_pending = false
	_deploy_pending = false
	_drag_kind = ""
	_drag_card = null
	_drag_unit = null
	_target_hint = ""
	_multi_card = null
	_await_style = ""
	_pinned_card = null
	if _drag_layer != null:
		_drag_layer.call("end")
		_drag_layer.visible = false

	var table := ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")

	# 玩家牌组：主菜单选的（GameState.selected_deck），没选就用默认那套。
	# 【玩法教学】tutorial_deck 非空时强制用教学那一节的牌组（不看主菜单选了什么）。
	var player_deck_path := str(GameState.selected_deck)
	if GameState.tutorial_deck != "":
		player_deck_path = GameState.tutorial_deck
	if player_deck_path == "" or not FileAccess.file_exists(player_deck_path):
		player_deck_path = PLAYER_DECK_PATH
	var deck := DataLoader.load_deck(player_deck_path)
	if deck.is_empty():
		player_deck_path = PLAYER_DECK_PATH
		deck = DataLoader.load_deck(player_deck_path)
	# 自动存档 meta 用：本局真实的牌组路径与种子（不是菜单当前高亮 / GameState 的旧值）。
	_battle_deck_path = player_deck_path
	_battle_seed = int(seed_value)
	var phq := DataLoader.load_deck_hq(player_deck_path)

	# 【对手要真的不一样】主菜单选的关卡记在 GameState 里，这里按它取 enemies.json 的条目：
	# 每个对手自带一套牌组（deck 字段）和一张总部（hq 字段）。
	# 原来这里完全不读 GameState、敌人名写死，三个对手开局一模一样。
	var level: Dictionary = _level_entry(int(GameState.selected_level))
	# 【玩法教学】tutorial_deck 非空时，对手用该节教学数据里的 enemy（enemies.json 的 id）。
	if GameState.tutorial_deck != "":
		var lesson_level := _lesson_level(GameState.tutorial_deck)
		if not lesson_level.is_empty():
			level = lesson_level
	# 【剧情模式】story_chapter 非空时，对手改成该章 story_chapters.json 里的 enemy：
	# 剧情对手不进 enemies.json（否则主菜单的关卡列表会多出 9 个），所以这里单独取。
	if GameState.story_chapter != "":
		var story_level := _story_level(GameState.story_chapter)
		if not story_level.is_empty():
			level = story_level
	var enemy_deck_path: String = str(level.get("deck", ""))
	if enemy_deck_path == "" or not FileAccess.file_exists(enemy_deck_path):
		enemy_deck_path = FALLBACK_ENEMY_DECK_PATH
	var enemy_deck := DataLoader.load_deck(enemy_deck_path)
	var ehq: Dictionary = DataLoader.load_hq(str(level.get("hq", "hq_default")))
	if ehq.is_empty():
		ehq = DataLoader.load_deck_hq(enemy_deck_path)
	# enemies.json 的 hp 是这个**关卡**的总部血量（难度），优先于总部卡自带的 defense：
	# 同一个「征召站」在简单关和挑战关里该有不同的血，否则菜单上写的防御和实战对不上。
	var lvl_hp := int(level.get("hp", 0))
	if lvl_hp > 0:
		ehq = ehq.duplicate()
		ehq["defense"] = lvl_hp
	# 【剧情模式】试炼的 HQ 元素对齐该章元素（hqs.json 里净善宫自带的是 geo，而须弥试炼是「草」）。
	if GameState.story_chapter != "" and not ehq.is_empty():
		var lvl_el := str(level.get("element", "none"))
		if lvl_el != "" and lvl_el != "none":
			ehq = ehq.duplicate()
			ehq["element"] = lvl_el
	# 【第三十七轮 · 敌人元素盾】enemies.json 的 auras（水法师 12U 水盾 §42）以前只有测试读，
	# 真对局从没接过 —— UI 的「对手」是牌组 + 总部，真正被打的是敌方总部 → 挂到敌方 HQ 上。
	var e_auras = level.get("auras", [])
	if typeof(e_auras) == TYPE_ARRAY and not (e_auras as Array).is_empty() and not ehq.is_empty():
		ehq = ehq.duplicate()
		ehq["auras"] = (e_auras as Array).duplicate(true)

	var me := Unit.from_dict({
		"id": "player", "name": UiText.t("battle_player_name"), "hp": 60, "attack": 0,
		"owner": "player",
	})
	# 敌方的「玩家位」是一具不会被打死的化身：真正的血是总部。
	# 名字 / 元素 / 免疫从 enemies.json 取，所以三个对手看得出区别。
	var foe := Unit.from_dict({
		"id": str(level.get("id", "enemy")),
		"name": str(level.get("display_name", UiText.t("battle_enemy_name"))),
		"hp": 9999, "attack": 0, "owner": "enemy",
		"element": str(level.get("element", "none")),
		"immunities": level.get("immunities", []),
	})

	battle = Battle.new()
	var foes: Array[Unit] = [foe]
	battle.setup(me, foes, deck, table, seed_value, phq, ehq, enemy_deck)
	# 【指向性部署】玩家侧部署特效改为「先上场，再点目标」；AI 仍用自动目标。
	battle.defer_deploy_for = "player"
	_deploy_pending = false
	# 国家流派：主国来自牌组文件的 nation 字段（构筑器保证总和 39 张）。
	# 敌方没有 nation 字段时回落到它总部卡上标的国家。
	var p_nation := DataLoader.load_deck_nation(player_deck_path)
	if p_nation == "":
		p_nation = str(phq.get("nation", ""))
	var e_nation := str(level.get("nation", ""))
	if e_nation == "":
		e_nation = str(ehq.get("nation", ""))
	battle.set_nation("player", p_nation)
	battle.set_nation("enemy", e_nation)
	# 【剧情模式】AI 流派的来源：AIBrain 的优先级是「显式 > enemies.json(按国家) > 牌组推断」。
	# 剧情敌人不在 enemies.json 里，所以把章节数据里的 ai_profile 显式设进去。
	var lvl_profile := str(level.get("ai_profile", ""))
	if lvl_profile != "":
		battle.set_ai_profile("enemy", lvl_profile)
	battle.ai_sides = {"player": false, "enemy": true}
	# --demo：双方都交给 AI，用来截「打了几回合」的展示图（正常游玩不加这个参数）。
	if _demo:
		battle.ai_sides = {"player": true, "enemy": true}
	# 【剧情专属规则】预留钩子：章节数据可选 "rule": {"id": "...", "params": {...}}；
	# 九章现在都没写 rule、StoryRules.handlers 也是空的 → 这里等于 no-op。
	# 时机在 start_battle() 之前，方便规则改初始状态（见 src/core/story_rules.gd 的接口说明）。
	if GameState.story_chapter != "":
		StoryRules.apply(battle, StoryState.chapter_by_id(GameState.story_chapter))
	battle.start_battle()
	# 【继续存档】把存档状态灌回刚 setup + start_battle 完的 Battle（同牌组 / 同关卡 / 同种子）。
	# 存档只在玩家回合开始写，所以这里之后不会停在换牌阶段（opening_phase 已在存档里为 false）。
	if not resumed.is_empty():
		if SaveState.apply(battle, resumed):
			# 取回合号走公开快照（UI 不裸读 Battle 内部字段，preflight [9]）。
			_saved_turn = int(battle.snapshot().get("turn", 0))
	# 【换牌阶段】start_battle() 之后停在 opening_phase，等玩家点「确认换牌」。
	# 原来这里紧跟一句 begin_first_turn()，而它第一行就是 opening_phase = false，
	# 于是换牌按钮永远不显示 —— 用户报的「没有换牌阶段」就是这个。
	if _demo:
		_confirm_mulligan()

	play_ctl.call("cancel")
	board_ctl.call("cancel")
	hand_ctl.call("clear_selection")
	hand_ctl.call("clear_mulligan")
	_last_log_len = -1
	_dirty = true

	# 【玩法教学】进入 / 重开一局时：起右侧教学面板（普通对局 = 关掉）。
	if _h_lesson != null:
		if GameState.tutorial_deck != "":
			_h_lesson.start(TutorialState.lesson_for_deck(GameState.tutorial_deck))
		else:
			_h_lesson.stop()
	# 换局后把性能浮层的被观测对象指到新的 Battle（否则「再来一局」后它还探着旧那一局）。
	if _perf_mon != null:
		_perf_mon.call("setup", battle)


## 取关卡条目（下标越界就回落第一条；enemies.json 为空就返回空字典）。
## 直接读原始 JSON 而不是 DataLoader.load_enemies()：后者返回 Unit，
## 而 deck / hq 是「关卡配置」不是单位属性，不该塞进 Unit。
func _level_entry(index: int) -> Dictionary:
	var data := DataLoader.load_json(ENEMIES_PATH)
	var list: Array = data.get("enemies", [])
	if list.is_empty():
		return {}
	var i: int = index
	if i < 0 or i >= list.size():
		i = 0
	if typeof(list[i]) != TYPE_DICTIONARY:
		return {}
	var e: Dictionary = list[i]
	return {
		"id": str(e.get("id", "")),
		"display_name": str(e.get("name", "")),
		"hp": int(e.get("hp", 0)),
		"attack": int(e.get("attack", 0)),
		"element": str(e.get("element", "none")),
		"immunities": e.get("immunities", []),
		"deck": str(e.get("deck", "")),
		"hq": str(e.get("hq", "")),
		"nation": str(e.get("nation", "")),
		# 【第三十七轮】敌人元素盾（§42）：只有 hydro_mage 有 auras；空数组 = 无盾。
		"auras": e.get("auras", []),
	}


## 【剧情模式】剧情章节的对手条目：返回值形状与 _level_entry() 完全一致，
## 直接喂给 _new_battle() 后面的建局逻辑（deck / hq / hp / element / nation / ai_profile）。
## 章节查不到 / 没有 enemy 字段 → 空字典（调用方会退回普通的 _level_entry）。
func _story_level(chapter_id: String) -> Dictionary:
	var ch: Dictionary = StoryState.chapter_by_id(chapter_id)
	if ch.is_empty():
		return {}
	var e = ch.get("enemy", {})
	if typeof(e) != TYPE_DICTIONARY or (e as Dictionary).is_empty():
		return {}
	return {
		"id": str(e.get("id", "")),
		"display_name": StoryState.localized(e, "name"),
		"hp": int(e.get("hp", 0)),
		"attack": int(e.get("attack", 0)),
		"element": str(e.get("element", "none")),
		"immunities": e.get("immunities", []),
		"deck": str(e.get("deck", "")),
		"hq": str(e.get("hq", "")),
		"nation": str(e.get("nation", "")),
		"ai_profile": str(e.get("ai_profile", "")),
	}


## 结束开局面进入第 1 回合（先手是敌方时由 core 内部跑完敌方回合）。
func _confirm_mulligan() -> void:
	if battle == null:
		return
	if battle.is_opening():
		battle.begin_first_turn()
	hand_ctl.call("clear_mulligan")
	_last_log_len = -1
	_refresh()


## 【玩法教学】教学关卡的对手条目：形状与 _level_entry() 完全一致。
## 教学数据（data/tables/deck_tutorials.json）的 enemy 字段是 enemies.json 里的 id，
## 这里按 id 找到那一行、复用 _level_entry(i) 的映射（deck / hq / hp / element / nation）。
func _lesson_level(deck_path: String) -> Dictionary:
	var ls := TutorialState.lesson_for_deck(deck_path)
	if ls.is_empty():
		return {}
	var eid := str(ls.get("enemy", ""))
	var data := DataLoader.load_json(ENEMIES_PATH)
	var list: Array = data.get("enemies", [])
	for i in range(list.size()):
		if typeof(list[i]) == TYPE_DICTIONARY and str(list[i].get("id", "")) == eid:
			return _level_entry(i)
	return {}


# ================================================================ 共享文案 / 短期反馈

func U(key: String) -> String:
	return UiText.t(key)


## 给玩家一条「这一次操作」的反馈，并保证它不被 _refresh 的常态文案盖掉。
## 用法：_say(text) 然后照常 _refresh()（顺序无所谓，_refresh 会重新贴上去）。
func _say(text: String) -> void:
	_say_text = text
	_say_until = Time.get_ticks_msec() + SAY_MS
	if _hint != null:
		_hint.text = text


# ================================================================ 刷新（总调度：快照 → 各子域 helper）

func _refresh() -> void:
	PerfMonitorScript.PerfStats.note_refresh()
	if battle == null:
		return
	var sheet := battle.snapshot()
	# 【自动存档 · 第三十七轮】玩家回合开始时存一次槽位 1（turn 没变就不重复写盘）。
	# 判定一律走 snapshot()（sheet）的公开字段，UI 不裸读 Battle 内部字段（preflight [9]）。
	# 剧情 / 教学 / --demo 不自动存档；普通对局结束（is_over）时清掉槽位 1。
	# 【无头门控】无头自动化（run_tests 的若干 UI 测试会加载 battle.tscn 并真的走到玩家第 1 回合）
	# 默认不写真实槽位 1，避免测试把玩家存档覆盖成测试局 / 跑完测试留下测试存档；
	# 窗口游玩不受影响。无头验证自动存档时加用户参数 `-- --autosave-headless` 显式打开。
	var can_autosave: bool = not _demo and (DisplayServer.get_name() != "headless"
			or OS.get_cmdline_user_args().has(AUTOSAVE_HEADLESS_ARG))
	if can_autosave:
		var auto_mode: bool = GameState.story_chapter == "" and GameState.tutorial_deck == ""
		if bool(sheet.get("is_over", false)):
			if auto_mode and (_saved_turn != -1 or SaveSystem.has_save(1)):
				SaveSystem.delete_save(1)
			_saved_turn = -1
		elif auto_mode and str(sheet.get("turn_owner", "")) == "player" \
				and not bool(sheet.get("opening_phase", false)) \
				and int(sheet.get("turn", 0)) > 0 \
				and int(sheet.get("turn", 0)) != _saved_turn:
			var st: Dictionary = SaveState.capture(battle)
			st["meta"] = {
				"deck_path": _battle_deck_path,
				"level_index": int(GameState.selected_level),
				"seed": int(_battle_seed),
			}
			if SaveSystem.save_game(st, 1):
				_saved_turn = int(sheet.get("turn", 0))
	# 【对局结束】把「还在等目标」的态清掉（ops-audit F2：play_like_human 在残局里停在
	# 等钳击搭档，输了以后 _drag_kind='pincer_target' 一直残留；重开时也会被带进新局）。
	if bool(sheet.get("is_over", false)) and (_pincer_pending or _deploy_pending or _multi_card != null
			or _drag_kind != "" or _target_hint != "" or _await_style != ""):
		if _pincer_pending and battle != null and battle.has_method("cancel_pincer"):
			battle.call("cancel_pincer")
		_pincer_pending = false
		_deploy_pending = false
		_multi_card = null
		_drag_kind = ""
		_drag_card = null
		_drag_unit = null
		_target_hint = ""
		_await_style = ""
		_pinned_card = null
		if _drag_layer != null:
			_drag_layer.call("end")
			_drag_layer.visible = false
	var moves := _legal_moves_map(sheet)
	var attacks := _legal_attacks_map(sheet)
	_refresh_fields(sheet)
	_refresh_nation(sheet)
	_refresh_counters(sheet)

	_turn_label.text = "%s %d" % [U("battle_turn"), int(sheet.get("turn", 0))]
	_energy_label.text = "%s %d/%d" % [U("battle_energy"), int(sheet.get("energy", 0)), int(sheet.get("max_energy", 0))]
	_hq_label.text = "%s %d   %s %d" % [
		U("battle_player_hq"), int(sheet.get("player_hq_hp", 0)),
		U("battle_enemy_hq"), int(sheet.get("enemy_hq_hp", 0))]
	_deck_label.text = "%s %d" % [U("battle_deck_left"), int(sheet.get("deck_left", 0))]
	_discard_label.text = "%s %d" % [U("battle_discard_left"), (sheet.get("discard_cards", []) as Array).size()]

	var sel: int = int(hand_ctl.get("selected"))
	_hand_view.call("refresh", sheet, sel, hand_ctl.get("mulligan_picked"))

	var selected_unit: Unit = board_ctl.get("selected")
	# 主动技能的亮暗要全局能量 + 本回合已用记录，只有 battle 知道 ——
	# 这里算好交给棋盘视图，单位块自己不去读 battle（分层边界）。
	var skill_units: Array = []
	for u in battle.units_on_board("player"):
		for sk in battle.active_skills_of(u):
			if bool(sk.get("ready", false)):
				skill_units.append(u)
				break
	_board_view.call("set_skill_ready", skill_units)
	_board_view.call("refresh", sheet, moves, attacks, selected_unit)

	_check_cast(sheet)
	_refresh_hud(sheet)

	var log_text: String = str(sheet.get("log", ""))
	var lines: PackedStringArray = log_text.split("\n")
	var tail: Array = []
	var start: int = max(0, lines.size() - 14)
	for i in range(start, lines.size()):
		tail.append(lines[i])
	_log_label.text = "\n".join(tail)

	var ai_busy: bool = str(turn_ctl.call("state")) == "ai_busy"
	_end_btn.disabled = ai_busy or bool(sheet.get("is_over", false))
	_mulligan_btn.visible = bool(hand_ctl.call("is_mulligan_visible", sheet))

	if ai_busy:
		_hint.text = U("battle_ai_thinking")
	elif bool(hand_ctl.call("is_mulligan_visible", sheet)):
		_hint.text = U("battle_mulligan")
	else:
		_hint.text = U("battle_hint_idle")
	# 多目标指定中：这条必须一直挂着（「正在指定：<特效名>（第 2/3 个目标）」）。
	if _target_hint != "":
		_hint.text = _target_hint
	# 上一步操作的反馈优先显示（未过期时压过常态文案）。
	if _say_text != "" and Time.get_ticks_msec() < _say_until:
		_hint.text = _say_text
	elif _say_text != "":
		_say_text = ""

	_update_result(sheet)
	_update_choice(sheet)
	_check_turn_banner(sheet)
	# 【玩法教学】只在这里看胜负（win 步 / 失败提示）；面板不拦截任何输入。
	if _h_lesson != null:
		_h_lesson.observe(sheet)

	# 钉住的牌效优先：刷新时用最新的快照重画（手牌可能已经变了）
	if _hover != null and _pinned_card != null:
		_hover.call("show_card", _pinned_card)
		_hover.call("place_at_right", size, 92.0)
	# 悬停卡如果还开着，跟着这一帧的数据重画一次（单位掉血、手牌变化要能立刻看到）
	if _hover != null and _hover.visible and _pinned_card == null:
		var hs := battle.snapshot()
		var hu = _hover.get("_hover_unit")
		if hu != null:
			_hover.call("show_unit", hu)
		else:
			var hi: int = int(_hover.get("_hover_index"))
			var hh: Array = (hs.get("hand", []) as Array)
			if hi >= 0 and hi < hh.size():
				_hover.call("show_card", hh[hi])
			else:
				_hover.call("hide_card")


# ================================================================ 回合流程

func _on_end_turn() -> void:
	if battle == null or battle.is_over():
		return
	# 换牌阶段里「结束回合」= 不换直接开打，不能真的交回合（turn 还是 0）。
	if battle.is_opening():
		_confirm_mulligan()
		if _h_lesson != null:
			_h_lesson.note("mulligan")
		return
	AudioBus.instance().play("button")
	turn_ctl.call("request_end_turn", battle)
	AudioBus.instance().play("turn_end")
	board_ctl.call("cancel")
	play_ctl.call("cancel")
	hand_ctl.call("clear_selection")
	_ai_accum = 0.0
	if _h_lesson != null:
		_h_lesson.note("end_turn")
	_refresh()


func _on_mulligan() -> void:
	var sheet := battle.snapshot()
	if not bool(hand_ctl.call("is_mulligan_visible", sheet)):
		return
	var payload: Array = hand_ctl.call("mulligan_payload", sheet)
	if not payload.is_empty():
		battle.mulligan("player", payload)
	_confirm_mulligan()
	if _h_lesson != null:
		_h_lesson.note("mulligan")


func _on_restart() -> void:
	_saved_turn = -1
	_new_battle(int(Time.get_unix_time_from_system() * 1000.0) % 1000000007)
	_refresh()


# ================================================================ 帧循环：推进 AI

func _process(delta: float) -> void:
	if battle == null:
		return
	# 指令展示窗倒计时（与 AI 推进无关，任何状态下都要走）
	if _cast_timer > 0.0:
		_cast_timer -= delta
		if _cast_timer <= 0.0 and _cast_panel != null:
			_animate_cast_out()
	# 【悬停指向轮询】部署 / 指令第 2 个起的目标：不按键也要画箭头。
	# 用户原话「箭头绘画应当是在鼠标悬空的时候就开始绘画，左键点击选定，
	# 因为部署需要松开鼠标」—— 松手之后没有任何 drag_moved 事件可听，
	# 只能每帧按 get_global_mouse_position() 自己重画。
	_hover_poll()
	var st := str(turn_ctl.call("state"))
	# --demo：玩家侧也归 AI，自动一路打下去（仅供截图/演示，不参与正常游玩）
	if _demo and st == "player_turn" and not battle.is_over():
		_ai_accum += delta
		if _ai_accum >= AI_STEP_INTERVAL:
			_ai_accum = 0.0
			var b0 := _fx_state()
			battle.ai_step()
			_animate(b0, _fx_state())
			_refresh()
		return
	if st == "ai_busy":
		_ai_accum += delta
		if _ai_accum >= AI_STEP_INTERVAL:
			_ai_accum = 0.0
			var b1 := _fx_state()
			turn_ctl.call("next_action", battle)
			_animate(b1, _fx_state())
			_refresh()
			return
	# 玩家回合且没结束：只在「有新日志」时重画（避免每帧重建手牌）
	var n: int = battle.log_lines.size()
	if n != _last_log_len:
		_last_log_len = n
		_refresh()


# ================================================================ 以下转调 battle_layout.gd（静态界面搭建（_build / _tighten_button））：同名 thin delegate，行为逐字等价


func _tighten_button(btn: Button, margin_x: int, margin_y: int) -> void:
	_h_layout._tighten_button(btn, margin_x, margin_y)


func _build() -> void:
	_h_layout._build()


# ================================================================ 以下转调 battle_tutorial.gd（G10 新手引导覆盖层）：同名 thin delegate，行为逐字等价


func _maybe_show_tutorial() -> void:
	_h_tutorial._maybe_show_tutorial()


func _build_tutorial_layer() -> void:
	_h_tutorial._build_tutorial_layer()


func _show_tutorial_step() -> void:
	_h_tutorial._show_tutorial_step()


func _tutorial_next() -> void:
	_h_tutorial._tutorial_next()


func _finish_tutorial() -> void:
	_h_tutorial._finish_tutorial()


# ================================================================ 以下转调 battle_overlays.gd（抉择面板 / 结算面板）：同名 thin delegate，行为逐字等价


func _update_choice(sheet: Dictionary) -> void:
	_h_overlays._update_choice(sheet)


func _build_choice_card(holder: Control, index: int, opt: Dictionary, w: float) -> void:
	_h_overlays._build_choice_card(holder, index, opt, w)


func _on_choice_pressed(index: int) -> void:
	_h_overlays._on_choice_pressed(index)


func _update_result(sheet: Dictionary) -> void:
	_h_overlays._update_result(sheet)


# ================================================================ 以下转调 battle_cast.gd（指令卡展示窗（右侧竖卡 + 入场/退场 tween））：同名 thin delegate，行为逐字等价


func _check_cast(sheet: Dictionary) -> void:
	_h_cast._check_cast(sheet)


func _show_cast(card: Card, side: String = "") -> void:
	_h_cast._show_cast(card, side)


func _animate_cast_in() -> void:
	_h_cast._animate_cast_in()


func _animate_cast_out() -> void:
	_h_cast._animate_cast_out()


# ================================================================ 以下转调 battle_hud.gd（KARDS 式 HUD / 战报字段 / 场地展示区 / 反制席标签）：同名 thin delegate，行为逐字等价


func _refresh_hud(sheet: Dictionary) -> void:
	_h_hud._refresh_hud(sheet)


func _refresh_field_zone(sheet: Dictionary) -> void:
	_h_hud._refresh_field_zone(sheet)


func _refresh_fields(sheet: Dictionary) -> void:
	_h_hud._refresh_fields(sheet)


func _refresh_counters(sheet: Dictionary) -> void:
	_h_hud._refresh_counters(sheet)


# ================================================================ 以下转调 battle_inspect.gd（查看类交互（牌堆查看器入口、悬停放大卡 / 钉住、场地牌详情））：同名 thin delegate，行为逐字等价


func _on_field_card_clicked(id: String) -> void:
	_h_inspect._on_field_card_clicked(id)


func _on_deck_pressed() -> void:
	_h_inspect._on_deck_pressed()


func _on_akasha_pressed() -> void:
	_h_inspect._on_akasha_pressed()


func _on_discard_pressed() -> void:
	_h_inspect._on_discard_pressed()


func _on_pile_card_picked(card_id: String) -> void:
	_h_inspect._on_pile_card_picked(card_id)


func _pin_card(card: Card) -> void:
	_h_inspect._pin_card(card)


func _on_card_hovered(_index: int) -> void:
	_h_inspect._on_card_hovered(_index)


func _on_unit_hovered(u: Unit) -> void:
	_h_inspect._on_unit_hovered(u)


func _on_card_unhovered() -> void:
	_h_inspect._on_card_unhovered()


# ================================================================ 以下转调 battle_nation.gd（国情值 / 流派 A·B / 可花档位 / 等点目标的流派技能）：同名 thin delegate，行为逐字等价


func _nation_id() -> String:
	return _h_nation._nation_id()


func _style_skill(state: Dictionary, which: String) -> Dictionary:
	return _h_nation._style_skill(state, which)


func _refresh_nation(sheet: Dictionary) -> void:
	_h_nation._refresh_nation(sheet)


func _refresh_payoffs(sheet: Dictionary, st: Dictionary) -> void:
	_h_nation._refresh_payoffs(sheet, st)


func _on_payoff_hover(btn: Button) -> void:
	_h_nation._on_payoff_hover(btn)


func _on_payoff_pressed(btn: Button) -> void:
	_h_nation._on_payoff_pressed(btn)


func _nation_charge_now() -> int:
	return _h_nation._nation_charge_now()


func _set_style_button(btn: Button, sk: Dictionary) -> void:
	_h_nation._set_style_button(btn, sk)


func _on_style_hover(btn: Button) -> void:
	_h_nation._on_style_hover(btn)


func _on_style_a() -> void:
	_h_nation._on_style_a()


func _on_style_b() -> void:
	_h_nation._on_style_b()


func _try_style(which: String) -> void:
	_h_nation._try_style(which)


func _consume_await_style(u: Unit) -> bool:
	return _h_nation._consume_await_style(u)


# ================================================================ 以下转调 battle_skills.gd（单位 / 总部主动技能查询与释放）：同名 thin delegate，行为逐字等价


func _skill_of(unit: Unit) -> Dictionary:
	return _h_skills._skill_of(unit)


func _hq_skill_of(hq: Unit) -> Dictionary:
	return _h_skills._hq_skill_of(hq)


func _skill_flash(unit: Unit) -> void:
	_h_skills._skill_flash(unit)


func _cast_hq_skill(effect_id: String, target: Unit = null) -> void:
	_h_skills._cast_hq_skill(effect_id, target)


func _pick_enemy_target() -> Unit:
	return _h_skills._pick_enemy_target()


# ================================================================ 以下转调 battle_fx_state.gd（演出快照 / 坐标换算 / 合法集合与指向查询）：同名 thin delegate，行为逐字等价


func _legal_moves_map(sheet: Dictionary) -> Dictionary:
	return _h_fx._legal_moves_map(sheet)


func _legal_attacks_map(sheet: Dictionary) -> Dictionary:
	return _h_fx._legal_attacks_map(sheet)


func _layout_lines() -> Array:
	return _h_fx._layout_lines()


func _units_of_line(lines: Dictionary, line: String) -> Array:
	return _h_fx._units_of_line(lines, line)


func _to_fx_rect(r: Rect2) -> Rect2:
	return _h_fx._to_fx_rect(r)


func _to_fx(p: Vector2) -> Vector2:
	return _h_fx._to_fx(p)


func _fx_state() -> Dictionary:
	PerfMonitorScript.PerfStats.note_snapshot()
	return _h_fx._fx_state()


func _units_in(lines: Dictionary) -> Array:
	return _h_fx._units_in(lines)


func _stat_attack_of(u: Unit) -> int:
	return _h_fx._stat_attack_of(u)


func _mouse_global() -> Vector2:
	return _h_fx._mouse_global()


func _unit_fx_pos(u: Unit, lines: Variant) -> Vector2:
	return _h_fx._unit_fx_pos(u, lines)


func _sheet_with_targets(sheet: Dictionary) -> Dictionary:
	return _h_fx._sheet_with_targets(sheet)


func _sheet_with_legal(sheet: Dictionary) -> Dictionary:
	return _h_fx._sheet_with_legal(sheet)


# ================================================================ 以下转调 battle_anim.gd（动作落地与动画对账（_play / _attack / _move / _animate））：同名 thin delegate，行为逐字等价


func _check_turn_banner(sheet: Dictionary) -> void:
	_h_anim._check_turn_banner(sheet)


func _load_reaction_names() -> void:
	_h_anim._load_reaction_names()


func _play(card: Card, target: Unit, at_pos: int = -1, targets: Array = []) -> void:
	_h_anim._play(card, target, at_pos, targets)
	if _h_lesson != null:
		_h_lesson.note("play_" + str(card.type))


func _play_order_fx(card: Card, target: Unit) -> void:
	_h_anim._play_order_fx(card, target)


func _order_fx_kind(card: Card) -> String:
	return _h_anim._order_fx_kind(card)


func _is_all_enemy_damage(card: Card) -> bool:
	return _h_anim._is_all_enemy_damage(card)


func _move(u: Unit, line: String, index: int) -> void:
	_h_anim._move(u, line, index)
	if _h_lesson != null:
		_h_lesson.note("move")


func _attack(a: Unit, t: Unit) -> void:
	_h_anim._attack(a, t)
	if _h_lesson != null:
		_h_lesson.note("attack")


func _attack_style_of(u: Unit) -> String:
	return _h_anim._attack_style_of(u)


func _nation_of(u: Unit) -> String:
	return _h_anim._nation_of(u)


func _animate(before: Dictionary, after: Dictionary, focus: Unit = null) -> void:
	_h_anim._animate(before, after, focus)


func _reaction_name_in(lines: Array) -> String:
	return _h_anim._reaction_name_in(lines)


# ================================================================ 以下转调 battle_input.gd（点击 / 选择输入（手牌点击、单位点击、线点击、右键））：同名 thin delegate，行为逐字等价


func _on_card_right_clicked(index: int) -> void:
	_h_input._on_card_right_clicked(index)


func _on_card_clicked(index: int) -> void:
	_h_input._on_card_clicked(index)


func _on_unit_clicked(u: Unit) -> void:
	_h_input._on_unit_clicked(u)


func _on_lane_clicked(line: String) -> void:
	_h_input._on_lane_clicked(line)


func _on_unit_right_clicked(u: Unit) -> void:
	_h_input._on_unit_right_clicked(u)


# ================================================================ 以下转调 battle_targeting.gd（拖拽状态机（手牌/单位 drag）+ 落点判据 + 伤害预览）：同名 thin delegate，行为逐字等价


func _on_card_drag_started(index: int, global_pos: Vector2, _button: int) -> void:
	_h_targeting._on_card_drag_started(index, global_pos, _button)


func _on_drag_started(unit: Unit, global_pos: Vector2, button: int) -> void:
	_h_targeting._on_drag_started(unit, global_pos, button)


func _update_deploy_hint(global_pos: Vector2) -> void:
	_h_targeting._update_deploy_hint(global_pos)


func _card_is_targeted(card: Card) -> bool:
	return _h_targeting._card_is_targeted(card)


func _on_drag_moved(global_pos: Vector2, _button: int) -> void:
	_h_targeting._on_drag_moved(global_pos, _button)


func _update_damage_preview(global_pos: Vector2) -> void:
	_h_targeting._update_damage_preview(global_pos)


func _predict_attack_damage(atk: Unit, target: Unit) -> int:
	return _h_targeting._predict_attack_damage(atk, target)


func _predict_order_damage(card: Card, target: Unit) -> int:
	return _h_targeting._predict_order_damage(card, target)


func _no_counter_between(atk: Unit, target: Unit) -> bool:
	return _h_targeting._no_counter_between(atk, target)


func _order_needs_target_card(card: Card) -> bool:
	return _h_targeting._order_needs_target_card(card)


func _drag_valid(global_pos: Vector2) -> bool:
	return _h_targeting._drag_valid(global_pos)


func _scope_ok(scope: String, target: Unit, owner: String, effect: Dictionary = {}) -> bool:
	return _h_targeting._scope_ok(scope, target, owner, effect)


func _energy_now() -> int:
	return _h_targeting._energy_now()


func _can_move_to_front(u: Unit) -> bool:
	return _h_targeting._can_move_to_front(u)


func _can_attack(a: Unit, t: Unit) -> bool:
	return _h_targeting._can_attack(a, t)


func _on_card_drag_released(index: int, global_pos: Vector2, _button: int) -> void:
	_h_targeting._on_card_drag_released(index, global_pos, _button)


func _on_drag_released(global_pos: Vector2, _button: int) -> void:
	_h_targeting._on_drag_released(global_pos, _button)


func _drag_valid_for(kind: String, u: Unit, eid: String, global_pos: Vector2) -> bool:
	return _h_targeting._drag_valid_for(kind, u, eid, global_pos)


func _on_blank_clicked() -> void:
	_h_targeting._on_blank_clicked()


# ================================================================ 以下转调 battle_multi_target.gd（多目标指定（部署多目标 / 指令多目标 / 钳击搭档）与悬停箭头模式）：同名 thin delegate，行为逐字等价


func _resolve_deploy_pick(target: Unit) -> void:
	_h_multi._resolve_deploy_pick(target)


func _deploy_target_n() -> int:
	return _h_multi._deploy_target_n()


func _order_target_n(card: Card = null) -> int:
	return _h_multi._order_target_n(card)


func _order_slot_legal_targets(card: Card, slot_idx: int = 0) -> Array:
	return _h_multi._order_slot_legal_targets(card, slot_idx)


func _order_multi_first(card: Card, first_target: Unit, from_point: Vector2 = Vector2.ZERO) -> bool:
	return _h_multi._order_multi_first(card, first_target, from_point)


func set_deploy_target_count(n: int) -> void:
	_h_multi.set_deploy_target_count(n)


func set_order_target_count(n: int) -> void:
	_h_multi.set_order_target_count(n)


func _deploy_arrow_src() -> Vector2:
	return _h_multi._deploy_arrow_src()


func _deploy_effect_scopes() -> Array:
	return _h_multi._deploy_effect_scopes()


func _deploy_current_effect() -> Dictionary:
	return _h_multi._deploy_current_effect()


func _deploy_legal_targets() -> Array:
	return _h_multi._deploy_legal_targets()


func _multi_legal_targets() -> Array:
	return _h_multi._multi_legal_targets()


func _enter_hover_mode(src: Vector2) -> void:
	_h_multi._enter_hover_mode(src)


func _hover_poll() -> void:
	_h_multi._hover_poll()


func _gesture_tip(key: String) -> void:
	_h_multi._gesture_tip(key)


func _finish_deploy_multi(last_target) -> void:
	_h_multi._finish_deploy_multi(last_target)


func _collect_multi_target(target: Unit) -> void:
	_h_multi._collect_multi_target(target)


func _clear_multi() -> void:
	_h_multi._clear_multi()


func _abort_targeting(notice_key: String = "") -> void:
	_h_multi._abort_targeting(notice_key)


func _resolve_pincer_pick(u: Unit) -> void:
	_h_multi._resolve_pincer_pick(u)


func _multi_hint(effect_name: String, index: int, total: int) -> String:
	return _h_multi._multi_hint(effect_name, index, total)


func _deploy_effect_name(i: int) -> String:
	return _h_multi._deploy_effect_name(i)


func _order_effect_name(card: Card, i: int) -> String:
	return _h_multi._order_effect_name(card, i)
