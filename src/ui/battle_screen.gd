extends Control
## 战斗界面：把 Battle 的只读快照画出来，把点击翻译成 core 的调用。
##
## 规格：docs/implementation-tasks.md §37.1–§37.9（M4 主干）
##
## 【分层】
## Battle（core）→ snapshot() → sheet（纯数据）→ 四个 controller（纯计算）→ 本文件（摆控件）
## 本文件是唯一同时认识「Battle」和「节点」的地方；controller 谁都不认识 Battle 的字段。
##
## 【为什么输入要过 controller】
## 「点这张牌能打谁」「点这个单位能走哪」是规则，规则只能有一份。
## 这里只做：拿到点击 → 问 controller → 拿到 {"action": ...} → 拿着参数调 core。

const TXT := "res://data/tables/ui_text.json"
const PLAYER_DECK_PATH := "res://data/decks/player_deck.json"
## 关卡配置里没写 deck / hq 时的回落（老数据兼容）。
const FALLBACK_ENEMY_DECK_PATH := "res://data/decks/enemy_deck.json"
const ENEMIES_PATH := "res://data/tables/enemies.json"

## AI 每步之间的间隔（秒）。太小看不清，太大像卡住。
const AI_STEP_INTERVAL := 0.16

var battle: Battle = null
var hand_ctl = null
var play_ctl = null
var board_ctl = null
var turn_ctl = null
var fx = null

var _hand_view: Control
var _board_view: Control
var _top: Control
var _log_panel: Control
var _log_label: Label
var _hint: Label
var _turn_label: Label
var _energy_label: Label
var _hq_label: Label
var _deck_label: Button      # 「牌库 N」做成了按钮，点开能看牌库里还剩什么
var _discard_label: Button   # 「弃牌 N」同理
var _pile: Control           # 牌堆查看器浮层
var _hover: Control          # 悬停放大卡（KARDS 的鼠标悬停看大图）
var _skill_bar: HBoxContainer  # 选中单位时浮出的技能条
var _pending_skill: Unit = null  # 已点技能、正在等目标
var _pending_effect: String = ""
var _end_btn: Button
var _mulligan_btn: Button
var _hq_btn: Button
var _result_layer: Control
var _result_label: Label
var _result_box: Control
var _detail: Control
var _fx_layer: Control       # 演出层（动画都在这层播，不吃鼠标）
var _reaction_names: Dictionary = {}   # 反应名（从 data/tables/reactions.json 读，界面不写死）

var _ai_accum: float = 0.0
var _dirty: bool = true
var _last_log_len: int = -1
var _demo: bool = false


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

	_load_reaction_names()
	_build()
	_new_battle(int(GameState.seed_value))
	_refresh()


# ================================================================ 开局

func _new_battle(seed_value: int = 1) -> void:
	var table := ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")

	# 玩家牌组：主菜单选的（GameState.selected_deck），没选就用默认那套。
	var player_deck_path := str(GameState.selected_deck)
	if player_deck_path == "" or not FileAccess.file_exists(player_deck_path):
		player_deck_path = PLAYER_DECK_PATH
	var deck := DataLoader.load_deck(player_deck_path)
	if deck.is_empty():
		player_deck_path = PLAYER_DECK_PATH
		deck = DataLoader.load_deck(player_deck_path)
	var phq := DataLoader.load_deck_hq(player_deck_path)

	# 【对手要真的不一样】主菜单选的关卡记在 GameState 里，这里按它取 enemies.json 的条目：
	# 每个对手自带一套牌组（deck 字段）和一张总部（hq 字段）。
	# 原来这里完全不读 GameState、敌人名写死，三个对手开局一模一样。
	var level: Dictionary = _level_entry(int(GameState.selected_level))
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
	battle.ai_sides = {"player": false, "enemy": true}
	# --demo：双方都交给 AI，用来截「打了几回合」的展示图（正常游玩不加这个参数）。
	if _demo:
		battle.ai_sides = {"player": true, "enemy": true}
	battle.start_battle()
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


# ================================================================ 静态界面

func _build() -> void:
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = UiTheme.BG
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	# KARDS 风的桌面底纹（旧地图 + 等高线 + 暗角），生成脚本见 tools/gen_ui_bg.py。
	# 没有这张图也能跑（退回上面的纯色底），所以用 ResourceLoader.exists 探一下。
	var bg_path := "res://assets/ui/bg_battle.png"
	if ResourceLoader.exists(bg_path):
		var res := load(bg_path)
		if res is Texture2D:
			var tex_bg := TextureRect.new()
			tex_bg.texture = res
			tex_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
			tex_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tex_bg.stretch_mode = TextureRect.STRETCH_SCALE
			tex_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(tex_bg)

	# ---- 顶栏
	_top = PanelContainer.new()
	var top_sb := StyleBoxFlat.new()
	top_sb.bg_color = UiTheme.PANEL
	top_sb.set_corner_radius_all(0)
	_top.add_theme_stylebox_override("panel", top_sb)
	_top.position = Vector2(0, 0)
	_top.size = Vector2(1280, 64)
	add_child(_top)

	var wrap := MarginContainer.new()
	wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	wrap.add_theme_constant_override("margin_left", 16)
	wrap.add_theme_constant_override("margin_right", 16)
	wrap.add_theme_constant_override("margin_top", 10)
	wrap.add_theme_constant_override("margin_bottom", 10)
	_top.add_child(wrap)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	wrap.add_child(row)

	_turn_label = UiTheme.label("", UiTheme.FONT_LG, UiTheme.TEXT)
	row.add_child(_turn_label)
	_energy_label = UiTheme.label("", UiTheme.FONT_LG, UiTheme.ACCENT)
	row.add_child(_energy_label)
	_hq_label = UiTheme.label("", UiTheme.FONT_LG, UiTheme.TEXT)
	row.add_child(_hq_label)
	_deck_label = Button.new()
	_deck_label.flat = true
	_deck_label.add_theme_font_size_override("font_size", UiTheme.FONT_MD)
	_deck_label.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	_deck_label.pressed.connect(_on_deck_pressed)
	row.add_child(_deck_label)

	_discard_label = Button.new()
	_discard_label.flat = true
	_discard_label.add_theme_font_size_override("font_size", UiTheme.FONT_MD)
	_discard_label.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	_discard_label.pressed.connect(_on_discard_pressed)
	row.add_child(_discard_label)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	_hq_btn = Button.new()
	_hq_btn.text = U("battle_hq_skill")
	_hq_btn.pressed.connect(_on_hq_skill)
	row.add_child(_hq_btn)

	_mulligan_btn = Button.new()
	_mulligan_btn.text = U("battle_mulligan_confirm")
	_mulligan_btn.pressed.connect(_on_mulligan)
	row.add_child(_mulligan_btn)

	_end_btn = Button.new()
	_end_btn.text = U("battle_end_turn")
	_end_btn.pressed.connect(_on_end_turn)
	row.add_child(_end_btn)

	var back := Button.new()
	back.text = U("battle_back")
	back.pressed.connect(func() -> void:
		get_tree().change_scene_to_file("res://scenes/main_menu.tscn"))
	row.add_child(back)

	# ---- 棋盘
	_board_view = load("res://src/ui/board_view.gd").new()
	_board_view.position = Vector2(12, 84)
	add_child(_board_view)
	_board_view.cell_clicked.connect(_on_cell_clicked)
	_board_view.unit_clicked.connect(_on_unit_clicked)
	_board_view.unit_right_clicked.connect(_on_unit_right_clicked)
	_board_view.unit_hovered.connect(_on_unit_hovered)
	_board_view.unit_unhovered.connect(_on_card_unhovered)
	_board_view.blank_clicked.connect(_on_blank_clicked)

	# ---- 战报
	_log_panel = PanelContainer.new()
	var lp_sb := StyleBoxFlat.new()
	lp_sb.bg_color = UiTheme.PANEL
	lp_sb.set_corner_radius_all(8)
	lp_sb.set_border_width_all(1)
	lp_sb.border_color = UiTheme.LINE
	lp_sb.set_content_margin_all(10)
	_log_panel.add_theme_stylebox_override("panel", lp_sb)
	_log_panel.position = Vector2(884, 84)
	_log_panel.size = Vector2(372, 340)
	add_child(_log_panel)

	var log_col := VBoxContainer.new()
	log_col.add_theme_constant_override("separation", 6)
	_log_panel.add_child(log_col)

	var log_title := UiTheme.label(U("battle_log"), UiTheme.FONT_LG, UiTheme.ACCENT)
	log_col.add_child(log_title)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	log_col.add_child(scroll)

	_log_label = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	_log_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_log_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_log_label)

	# ---- 提示行
	_hint = UiTheme.label("", UiTheme.FONT_MD, UiTheme.WARN)
	# 提示行贴在战报面板下面：棋盘到 438 就结束了，中间这行不再占手牌的位置，
# 手牌区因此能拿到 356px（CardView 实测最小高 352，少一点都不够）。
	_hint.position = Vector2(884, 428)
	_hint.size = Vector2(372, 20)
	add_child(_hint)

	# ---- 手牌
	_hand_view = load("res://src/ui/hand_view.gd").new()
	_hand_view.position = Vector2(0, 444)
	_hand_view.size = Vector2(1280, 356)
	add_child(_hand_view)
	_hand_view.card_clicked.connect(_on_card_clicked)
	_hand_view.card_right_clicked.connect(_on_card_right_clicked)
	_hand_view.card_hovered.connect(_on_card_hovered)
	_hand_view.card_unhovered.connect(_on_card_unhovered)

	# ---- 技能条（选中带主动技能的己方单位时出现）
	_skill_bar = HBoxContainer.new()
	_skill_bar.add_theme_constant_override("separation", 6)
	_skill_bar.position = Vector2(12, 442)
	_skill_bar.size = Vector2(860, 26)
	add_child(_skill_bar)

	# ---- 演出层：盖在棋盘与手牌之上、浮层之下。整层 MOUSE_FILTER_IGNORE，不抢点击。
	_fx_layer = load("res://src/ui/fx_layer.gd").new()
	_fx_layer.call("set_enabled", bool(fx.call("is_enabled")))
	add_child(_fx_layer)
	_fx_layer.visible = true

	# ---- 牌堆查看器（点顶栏「牌库 N」/「弃牌 N」打开）
	_pile = load("res://src/ui/pile_view.gd").new()
	add_child(_pile)
	_pile.visible = false
	_pile.card_picked.connect(_on_pile_card_picked)

	# ---- 悬停放大卡（鼠标停在哪张牌上就浮出来，不抢左键语义）
	_hover = load("res://src/ui/hover_card.gd").new()
	add_child(_hover)
	_hover.visible = false

	# ---- 卡牌详情浮层（右键手牌 / 右键棋盘单位打开；最后加 = 盖在最上层）
	_detail = load("res://src/ui/card_detail.gd").new()
	add_child(_detail)
	_detail.visible = false


## 被「钉住」的悬停卡：点了手牌之后，放大卡不再跟着鼠标走，
## 一直显示这张牌的效果，直到出牌/取消（KARDS 也是点一下就把牌效摊开）。
var _pinned_card: Card = null
var _last_turn_owner: String = ""
var _banner_shown_turn: int = -1


## 回合归属变了就滑一个横幅出来（KARDS 里是「你的回合 / 对手回合」那种大提示）。
func _check_turn_banner(sheet: Dictionary) -> void:
	var owner := str(sheet.get("turn_owner", ""))
	var turn_no := int(sheet.get("turn", 0))
	if owner == "" or bool(sheet.get("is_over", false)):
		return
	if owner == _last_turn_owner and turn_no == _banner_shown_turn:
		return
	_last_turn_owner = owner
	_banner_shown_turn = turn_no
	if _fx_layer == null:
		return
	# 第一帧（开局）不播，避免一进战斗就糊一条横幅
	if turn_no <= 1 and not bool(sheet.get("opening_phase", false)):
		return
	# demo 模式下双方都自动打，横幅会一张接一张糊满屏幕
	if _demo:
		return
	if owner == "player":
		_fx_layer.call("banner", UiText.t("fx_turn_player"), UiTheme.OK)
	else:
		_fx_layer.call("banner", UiText.t("fx_turn_enemy"), UiTheme.ERR)


## 反应名表：{反应名字符串: 反应名字符串}，只为了在日志里认出「蒸发/超载」这些词。
## 从数据表读，界面里不出现任何反应名 —— 加/改反应不用动界面。
func _load_reaction_names() -> void:
	_reaction_names.clear()
	var d: Dictionary = DataLoader.load_json("res://data/tables/reactions.json")
	var rs = d.get("reactions", {})
	if typeof(rs) != TYPE_DICTIONARY:
		return
	for key in rs.keys():
		var one = rs[key]
		if typeof(one) != TYPE_DICTIONARY:
			continue
		var nm := str(one.get("name", ""))
		if nm != "":
			_reaction_names[nm] = nm


func U(key: String) -> String:
	return UiText.t(key)


# ================================================================ 刷新

func _refresh() -> void:
	if battle == null:
		return
	var sheet := battle.snapshot()
	var moves := _legal_moves_map(sheet)
	var attacks := _legal_attacks_map(sheet)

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
	_board_view.call("refresh", sheet, moves, attacks, selected_unit)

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
	_hq_btn.visible = not (sheet.get("player_hq_abilities", []) as Array).is_empty()

	if ai_busy:
		_hint.text = U("battle_ai_thinking")
	elif bool(hand_ctl.call("is_mulligan_visible", sheet)):
		_hint.text = U("battle_mulligan")
	else:
		_hint.text = U("battle_hint_idle")

	_update_result(sheet)
	_refresh_skill_bar()
	_check_turn_banner(sheet)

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


func _update_result(sheet: Dictionary) -> void:
	var over := bool(turn_ctl.call("should_show_result", sheet))
	if not over:
		if _result_layer != null and is_instance_valid(_result_layer):
			_result_layer.queue_free()
			_result_layer = null
		return
	if _result_layer != null and is_instance_valid(_result_layer):
		_result_label.text = str(turn_ctl.call("result_text", sheet))
		return
	_result_layer = Control.new()
	_result_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_result_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_result_layer)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0, 0, 0, 0.62)
	_result_layer.add_child(dim)

	_result_box = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = UiTheme.PANEL
	sb.set_corner_radius_all(12)
	sb.set_border_width_all(2)
	sb.border_color = UiTheme.ACCENT
	sb.set_content_margin_all(28)
	_result_box.add_theme_stylebox_override("panel", sb)
	_result_box.position = Vector2(400, 280)
	_result_box.custom_minimum_size = Vector2(480, 200)
	_result_layer.add_child(_result_box)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 18)
	_result_box.add_child(col)

	_result_label = UiTheme.label(str(turn_ctl.call("result_text", sheet)), UiTheme.FONT_XL, UiTheme.TEXT)
	_result_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_result_label)

	var btns := HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_CENTER
	btns.add_theme_constant_override("separation", 16)
	col.add_child(btns)

	var again := Button.new()
	again.text = U("result_restart")
	again.pressed.connect(_on_restart)
	btns.add_child(again)

	var menu := Button.new()
	menu.text = U("result_main_menu")
	menu.pressed.connect(func() -> void:
		get_tree().change_scene_to_file("res://scenes/main_menu.tscn"))
	btns.add_child(menu)


func _legal_moves_map(sheet: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var lines: Dictionary = sheet.get("lines", {})
	for line in lines.keys():
		var arr = lines[line]
		if typeof(arr) != TYPE_ARRAY:
			continue
		for u in arr:
			if u is Unit and u.owner == "player" and not u.is_hq:
				out[u] = battle.legal_moves(u)
	return out


func _legal_attacks_map(sheet: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var lines: Dictionary = sheet.get("lines", {})
	for line in lines.keys():
		var arr = lines[line]
		if typeof(arr) != TYPE_ARRAY:
			continue
		for u in arr:
			if u is Unit and u.owner == "player" and not u.is_hq:
				out[u] = battle.legal_attacks(u)
	return out


# ================================================================ 输入

## 右键卡牌 = 看详情（不消耗任何行动）。
func _on_card_right_clicked(index: int) -> void:
	if battle == null:
		return
	var hand: Array = battle.hand
	if index < 0 or index >= hand.size():
		return
	var card: Card = hand[index]
	if card == null:
		return
	_detail.call("show_card", str(card.id))


func _on_card_clicked(index: int) -> void:
	if not bool(turn_ctl.call("input_allowed", battle.snapshot())):
		return
	var sheet := battle.snapshot()
	var hand: Array = sheet.get("hand", [])
	if index < 0 or index >= hand.size():
		return
	# 先手换牌阶段：点牌 = 勾选要换掉的
	if bool(hand_ctl.call("is_mulligan_visible", sheet)):
		hand_ctl.call("toggle_mulligan", index)
		_refresh()
		return

	var card: Card = hand[index]
	var sel: int = int(hand_ctl.get("selected"))
	if sel == index:
		# 再点同一张 = 取消
		hand_ctl.call("clear_selection")
		play_ctl.call("cancel")
		_pin_card(null)
		_refresh()
		return

	hand_ctl.call("click_card", index)
	board_ctl.call("cancel")
	# 点一下就把这张牌的效果摊开看（放大卡钉在右侧，不再跟鼠标）
	_pin_card(card)
	var with_targets := _sheet_with_targets(sheet)
	play_ctl.call("click_card", with_targets, card)
	if str(play_ctl.call("state")) == "card_selected":
		# 需要指定目标：等玩家点单位
		_refresh()
		return

	# legal_targets 为空：单位卡 / 无需目标的指令卡，直接落地
	_play(card, null)
	hand_ctl.call("clear_selection")
	play_ctl.call("cancel")
	_refresh()


## 选中己方单位且有主动技能时，把技能按钮摆出来。
## 「技能不是一次行动」——用完还能移动/攻击，所以这里不做任何禁用联动，只按 ready 置灰。
func _refresh_skill_bar() -> void:
	if _skill_bar == null:
		return
	for c in _skill_bar.get_children():
		if is_instance_valid(c):
			c.queue_free()
	if battle == null or _pending_skill != null:
		return
	var unit: Unit = board_ctl.get("selected")
	if unit == null or unit.owner != "player" or unit.is_hq:
		return
	var skills: Array = battle.active_skills_of(unit)
	if skills.is_empty():
		return
	for sk in skills:
		var e: Dictionary = sk
		var b := Button.new()
		b.text = "%s (%d)" % [str(e.get("name", "")), int(e.get("cost", 0))]
		b.disabled = not bool(e.get("ready", false))
		b.tooltip_text = UiText.t("skill_hint")
		var eid := str(e.get("id", ""))
		var needs := bool(e.get("needs_target", false))
		b.pressed.connect(func() -> void: _on_skill_pressed(unit, eid, needs))
		_skill_bar.add_child(b)


## 点技能按钮：要目标的进入等待目标状态，不要目标的立刻施放。
func _on_skill_pressed(unit: Unit, effect_id: String, needs_target: bool) -> void:
	if battle == null or unit == null:
		return
	if needs_target:
		_pending_skill = unit
		_pending_effect = effect_id
		_hint.text = UiText.t("skill_pick_target")
		return
	var before := battle.snapshot()
	battle.use_unit_active(unit, effect_id, null)
	_animate(before, battle.snapshot())
	_skill_flash(unit)
	_refresh()


## 技能等待目标时，点敌方单位就是选目标。
func _try_cast_pending_skill(u: Unit) -> bool:
	if _pending_skill == null:
		return false
	if u == null or u.owner != "enemy" or u.is_hq:
		return false
	var caster := _pending_skill
	var before := battle.snapshot()
	var ok := battle.use_unit_active(caster, _pending_effect, u)
	_pending_skill = null
	_pending_effect = ""
	if ok:
		_animate(before, battle.snapshot(), u)
		_skill_flash(caster)
	_refresh()
	return ok


## 技能施放的一道向上光柱。
func _skill_flash(unit: Unit) -> void:
	if unit == null or _fx_layer == null:
		return
	var sheet := battle.snapshot()
	var p: Vector2 = _board_view.call("unit_center", unit, (sheet.get("lines", {}) as Dictionary))
	if p != Vector2.ZERO:
		_fx_layer.call("skill", _to_fx(p), UiTheme.element_color(str(unit.element)))


## 悬停手牌 → 右侧浮出放大卡（KARDS 的看大图）。
## 左键已经用于「选中出牌」，所以放大只能靠悬停/右键，不能抢左键。
## 钉住 / 解除钉住一张牌（null = 解除）。钉住时放大卡固定在右侧。
func _pin_card(card: Card) -> void:
	_pinned_card = card
	if _hover == null:
		return
	if card == null:
		_hover.set("_hover_unit", null)
		_hover.set("_hover_index", -1)
		_hover.call("hide_card")
		return
	_hover.set("_hover_unit", null)
	_hover.set("_hover_index", -1)
	_hover.call("show_card", card)
	_hover.call("place_at_right", size, 92.0)


func _on_card_hovered(index: int) -> void:
	if battle == null:
		return
	var sheet := battle.snapshot()
	var hand: Array = sheet.get("hand", [])
	if index < 0 or index >= hand.size():
		return
	if _pinned_card != null:
		return     # 已经钉住一张了，别让鼠标一扫就把牌效换掉
	_hover.set("_hover_unit", null)
	_hover.set("_hover_index", index)
	_hover.call("show_card", hand[index])
	_hover.call("place_near", get_local_mouse_position(), size)


## 悬停场上单位 → 同样浮出放大卡（单位用 id 去数据表查说明）。
func _on_unit_hovered(u: Unit) -> void:
	if u == null or u.is_hq:
		return
	_hover.set("_hover_unit", u)
	_hover.set("_hover_index", -1)
	_hover.call("show_unit", u)
	_hover.call("place_near", get_local_mouse_position(), size)


func _on_card_unhovered() -> void:
	if _hover == null:
		return
	if _pinned_card != null:
		return     # 钉住中，鼠标移开也继续显示牌效
	_hover.call("hide_card")


## 点「牌库 N」→ 看牌库里还剩哪些牌（按费用排序，方便判断还能抽到什么）。
func _on_deck_pressed() -> void:
	if battle == null:
		return
	var sheet := battle.snapshot()
	var cards: Array = (sheet.get("deck_cards", []) as Array).duplicate()
	cards.sort_custom(func(a: Card, b: Card) -> bool:
		if a.cost != b.cost:
			return a.cost < b.cost
		return str(a.display_name) < str(b.display_name))
	_pile.call("show_pile", "pile_deck", cards, int(sheet.get("deck_left", 0)))


## 点「弃牌 N」→ 看已经打掉/被弃掉的牌。
func _on_discard_pressed() -> void:
	if battle == null:
		return
	var sheet := battle.snapshot()
	_pile.call("show_pile", "pile_discard", sheet.get("discard_cards", []))


## 点牌堆里的某张卡 → 打开它的详情（牌堆里的卡也能看效果，和手牌一致）。
func _on_pile_card_picked(card_id: String) -> void:
	_detail.call("show_card", card_id)


## 右键场上单位 → 打开详情浮层（与手牌右键同一个 CardDetail）。
func _on_unit_right_clicked(u: Unit) -> void:
	if u == null or u.is_hq:
		return
	_detail.call("show_card", str(u.id))


func _on_unit_clicked(u: Unit) -> void:
	if not bool(turn_ctl.call("input_allowed", battle.snapshot())):
		return
	# 技能在等目标 → 这次点击就是选目标
	if _try_cast_pending_skill(u):
		return

	var sheet := _sheet_with_targets(battle.snapshot())
	# 有指令卡在选中态 → 把这次点击当成「选目标」
	if str(play_ctl.call("state")) == "card_selected":
		var resp: Dictionary = play_ctl.call("click_target", sheet, u)
		if str(resp.get("action", "")) == "play_card":
			_play(resp.get("card", null), resp.get("target", null))
			play_ctl.call("notify_played")
			hand_ctl.call("clear_selection")
		_refresh()
		return

	# 否则当作棋盘操作：选中 / 攻击
	var sel: Unit = board_ctl.get("selected")
	if sel != null and sel != u:
		var resp2: Dictionary = board_ctl.call("click_unit", _sheet_with_legal(sheet), u)
		if str(resp2.get("action", "")) == "attack_unit":
			_attack(resp2.get("attacker", null), resp2.get("target", null))
			board_ctl.call("cancel")
			_refresh()
			return
	board_ctl.call("select", sheet, u)
	_refresh()


func _on_cell_clicked(line: String, index: int) -> void:
	if not bool(turn_ctl.call("input_allowed", battle.snapshot())):
		return
	var sheet := _sheet_with_legal(battle.snapshot())
	var sel: Unit = board_ctl.get("selected")
	if sel == null:
		return
	var resp: Dictionary = board_ctl.call("click_cell", sheet, line, index)
	if str(resp.get("action", "")) == "move_unit":
		_move(resp.get("unit", null), str(resp.get("to_line", "")), int(resp.get("to_index", -1)))
		board_ctl.call("cancel")
	else:
		board_ctl.call("cancel")
	_refresh()


func _on_blank_clicked() -> void:
	if _pending_skill != null:
		_pending_skill = null
		_pending_effect = ""
		_refresh()
		return
	board_ctl.call("cancel")
	play_ctl.call("cancel")
	hand_ctl.call("clear_selection")
	_refresh()


func _on_end_turn() -> void:
	if battle == null or battle.is_over():
		return
	# 换牌阶段里「结束回合」= 不换直接开打，不能真的交回合（turn 还是 0）。
	if battle.is_opening():
		_confirm_mulligan()
		return
	turn_ctl.call("request_end_turn", battle)
	board_ctl.call("cancel")
	play_ctl.call("cancel")
	hand_ctl.call("clear_selection")
	_ai_accum = 0.0
	_refresh()


func _on_mulligan() -> void:
	var sheet := battle.snapshot()
	if not bool(hand_ctl.call("is_mulligan_visible", sheet)):
		return
	var payload: Array = hand_ctl.call("mulligan_payload", sheet)
	if not payload.is_empty():
		battle.mulligan("player", payload)
	_confirm_mulligan()


func _on_hq_skill() -> void:
	var sheet := battle.snapshot()
	var ids: Array = sheet.get("player_hq_abilities", [])
	if ids.is_empty():
		return
	var before := battle.snapshot()
	var eff: Dictionary = battle.effect_engine.get_effect(str(ids[0]))
	var target: Unit = null
	if str(eff.get("kind", "")) == "damage":
		target = _pick_enemy_target()
		if target == null:
			return
		battle.use_hq_active("player", str(ids[0]), target)
	else:
		battle.use_hq_active("player", str(ids[0]), null)
	_animate(before, battle.snapshot(), target)
	var hq_pos: Vector2 = _board_view.call("cell_center", "player_support", 0)
	if hq_pos != Vector2.ZERO:
		_fx_layer.call("skill", _to_fx(hq_pos), UiTheme.ACCENT)
	_refresh()


func _pick_enemy_target() -> Unit:
	# 不直接遍历 battle.board（preflight [9] 禁止 src/ui 碰 board），改问 core。
	for u in battle.units_on_board("enemy"):
		if not u.is_hq:
			return u
	return null


func _on_restart() -> void:
	_new_battle(int(Time.get_unix_time_from_system() * 1000.0) % 1000000007)
	_refresh()


# ================================================================ 动作落地
#
# 所有动作都是这个顺序：**先拍 before → 让 core 改数据 → 拍 after → 拿两份对账出动画**。
# 动画永远在数据落地之后，所以被打断/关掉也不会留下半截状态。

func _play(card: Card, target: Unit) -> void:
	if card == null:
		return
	_pin_card(null)   # 牌已经出去了，牌效预览随之收起
	var before := battle.snapshot()
	if card.type == "unit":
		battle.play_card(card, battle.player)
	else:
		battle.play_card(card, target)
	_animate(before, battle.snapshot(), target)


func _move(u: Unit, line: String, index: int) -> void:
	if u == null:
		return
	var before := battle.snapshot()
	var from: Vector2 = _board_view.call("unit_center", u, (before.get("lines", {}) as Dictionary))
	battle.move_unit(u, line, index)
	var after := battle.snapshot()
	_animate(before, after, u)
	var to: Vector2 = _board_view.call("unit_center", u, (after.get("lines", {}) as Dictionary))
	if from != Vector2.ZERO and to != Vector2.ZERO:
		_fx_layer.call("move_trail", _to_fx(from), _to_fx(to))


func _attack(a: Unit, t: Unit) -> void:
	if a == null or t == null:
		return
	var before := battle.snapshot()
	var from: Vector2 = _board_view.call("unit_center", a, (before.get("lines", {}) as Dictionary))
	var to: Vector2 = _board_view.call("unit_center", t, (before.get("lines", {}) as Dictionary))
	battle.attack_unit(a, t)
	_animate(before, battle.snapshot(), t)
	if from != Vector2.ZERO and to != Vector2.ZERO:
		_fx_layer.call("attack", _to_fx(from), _to_fx(to),
			UiTheme.element_color(str(t.element)))


## 棋盘坐标（全局）→ 演出层坐标。
func _to_fx(p: Vector2) -> Vector2:
	if _fx_layer == null:
		return p
	return p - _fx_layer.global_position


## 两份快照对账，把「血量掉了多少 / 谁死了 / 谁新上场 / 触发了什么反应」变成动画。
## 全部按 sheet 里的数据算，不读任何 core 内部状态。
func _animate(before: Dictionary, after: Dictionary, focus: Unit = null) -> void:
	if _fx_layer == null or not bool(fx.call("is_enabled")):
		return
	var bl: Dictionary = before.get("lines", {})
	var al: Dictionary = after.get("lines", {})

	# ---- 同一格：掉血 / 护盾
	for line in al.keys():
		var aarr: Array = al[line]
		var barr: Array = bl.get(line, [])
		for i in range(aarr.size()):
			var au = aarr[i]
			if au == null:
				continue
			var bu = barr[i] if i < barr.size() else null
			var pos: Vector2 = _to_fx(_board_view.call("cell_center", str(line), i))
			if bu != null and bu == au:
				var dhp: int = int(bu.hp) - int(au.hp)
				if dhp > 0:
					_fx_layer.call("damage", pos, dhp)
				var dsh: int = int(au.shield) - int(bu.shield)
				if dsh > 0:
					_fx_layer.call("shield", pos, dsh)
			elif bu == null and au != null and not au.is_hq:
				# 新上场的单位：从手牌区飞过来
				_fx_layer.call("card_fly", Vector2(640, 700), pos,
					UiTheme.element_color(str(au.element)))

	# ---- 旧位置有、新位置没有 → 阵亡
	for line in bl.keys():
		var barr2: Array = bl[line]
		for i in range(barr2.size()):
			var bu2 = barr2[i]
			if bu2 == null or bu2.is_hq:
				continue
			if not _unit_still_on_board(al, bu2):
				var p2: Vector2 = _to_fx(_board_view.call("cell_center", str(line), i))
				_fx_layer.call("death", p2)

	# ---- 反应：日志增量里找 reaction 名字（名字来自数据表，不写死）
	var new_lines: Array = []
	var all_lines: Array = after.get("log_lines", [])
	var old_n: int = (before.get("log_lines", []) as Array).size()
	for i in range(old_n, all_lines.size()):
		new_lines.append(str(all_lines[i]))
	if new_lines.is_empty():
		return
	var react_name := _reaction_name_in(new_lines)
	if react_name != "":
		var p3: Vector2 = Vector2(640, 400)
		if focus != null:
			var fp: Vector2 = _board_view.call("unit_center", focus, al)
			if fp != Vector2.ZERO:
				p3 = _to_fx(fp)
		_fx_layer.call("reaction", p3, react_name, Color(1.0, 0.80, 0.36))


## 这一批新日志里有没有出现某个反应名？（名字表从 data 读，不写死在界面里）
func _reaction_name_in(lines: Array) -> String:
	for key in _reaction_names.keys():
		for l in lines:
			if str(l).contains(str(key)):
				return str(_reaction_names[key])
	return ""


func _unit_still_on_board(lines: Dictionary, u: Unit) -> bool:
	for line in lines.keys():
		var arr: Array = lines[line]
		for x in arr:
			if x == u:
				return true
	return false


## sheet + legal_targets（手牌卡 → 可打目标）。
func _sheet_with_targets(sheet: Dictionary) -> Dictionary:
	var out := sheet.duplicate()
	var table: Dictionary = {}
	for card in out.get("hand", []):
		table[card] = battle.legal_targets(card)
	out["legal_targets"] = table
	return out


## sheet + legal_moves / legal_attacks。
func _sheet_with_legal(sheet: Dictionary) -> Dictionary:
	var out := sheet.duplicate()
	out["legal_moves"] = _legal_moves_map(sheet)
	out["legal_attacks"] = _legal_attacks_map(sheet)
	return out


# ================================================================ 帧循环：推进 AI

func _process(delta: float) -> void:
	if battle == null:
		return
	var st := str(turn_ctl.call("state"))
	# --demo：玩家侧也归 AI，自动一路打下去（仅供截图/演示，不参与正常游玩）
	if _demo and st == "player_turn" and not battle.is_over():
		_ai_accum += delta
		if _ai_accum >= AI_STEP_INTERVAL:
			_ai_accum = 0.0
			var b0 := battle.snapshot()
			battle.ai_step()
			_animate(b0, battle.snapshot())
			_refresh()
		return
	if st == "ai_busy":
		_ai_accum += delta
		if _ai_accum >= AI_STEP_INTERVAL:
			_ai_accum = 0.0
			var b1 := battle.snapshot()
			turn_ctl.call("next_action", battle)
			_animate(b1, battle.snapshot())
			_refresh()
			return
	# 玩家回合且没结束：只在「有新日志」时重画（避免每帧重建手牌）
	var n: int = battle.log_lines.size()
	if n != _last_log_len:
		_last_log_len = n
		_refresh()
