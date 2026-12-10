extends Control
## 机制测试关卡：把 47 种特效/机制做成「可以点着玩」的一页。
##
## 【为什么要有这个场景】
## tools/mechanic_levels.gd 是 headless 断言：它证明「47 种 kind 都生效」，
## 但玩家点不到、看不见特效、也读不到战报 —— 用户明确说过「之前只有断言脚本，不算完成」。
## 所以这里把同一套逻辑搬到真实界面上：
##   左侧按钮 = 一种机制 → 点一下 → 右侧「最小战斗」里真实结算一次
##   → fx_layer 播对应的特效 → 下方战报按顺序追加 core 自己写的那几行
##   点「重置局面」回到初始布置，可以无限次反复点。
##
## 【分层】
## 和 battle_screen 一样，这里是唯一同时认识 Battle 与节点的地方：
## 规则全在 core（本文件不改任何 core 文件），本文件只负责
## 「造最小局面 / 调 core / 播特效 / 刷文字」。
##
## 【为什么自己造最小战斗，而不是嵌 battle.tscn】
## battle.tscn 是整屏 1280x800 的正式对战界面（顶部有牌库/弃牌/换牌按钮、
## 底部是玩家手牌），要演示单个机制反而看不清。这里只要一张棋盘 + 一份战报，
## 所以直接复用 board_view（它只认 snapshot）与 fx_layer（只认坐标）。

## 47 种 kind，顺序与 tools/mechanic_levels.gd 的 ALL_KINDS 完全一致。
const KIND_ORDER := [
	"draw", "deny_draw", "add_card", "no_counter", "forbid_move",
	"reduce_damage", "ramp", "mill", "insight", "swap_hand",
	"tutor_type", "akasha", "tutor_high", "resurrect", "summon",
	"equip", "intel_pick", "damage", "heal", "shield",
	"stat_mod", "suppress", "bounce", "splash", "bulwark",
	"seal", "advocate", "nightsoul", "drain", "taunt",
	"element_shift", "aura_drain", "chain", "mirror", "steal_buff",
	"purge", "siphon", "reflect", "push_back", "blood_pact",
	"mark", "verdict", "sacrifice", "recall", "smoke",
	"reset_action", "execute",
]

## 分组展示（每个 kind 必须且只能出现一次；tests/mechanic_lab_test.gd 会核对覆盖）。
const CATEGORIES := [
	{"key": "lab_cat_damage", "members": [
		"damage", "splash", "drain", "reflect", "push_back",
		"blood_pact", "verdict", "execute"]},
	{"key": "lab_cat_heal", "members": [
		"heal", "shield", "stat_mod", "bulwark", "advocate",
		"nightsoul", "reduce_damage"]},
	{"key": "lab_cat_element", "members": [
		"element_shift", "aura_drain", "chain", "purge"]},
	{"key": "lab_cat_summon", "members": [
		"summon", "resurrect", "equip"]},
	{"key": "lab_cat_mechanic", "members": [
		"draw", "deny_draw", "add_card", "no_counter", "forbid_move",
		"ramp", "mill", "insight", "swap_hand", "tutor_type",
		"akasha", "tutor_high", "intel_pick", "suppress", "bounce",
		"seal", "taunt", "mirror", "steal_buff", "siphon",
		"mark", "sacrifice", "recall", "smoke", "reset_action"]},
]

# ---------------------------------------------------------------- 版面常量
## 版面严格分区，四块互不重叠（坐标算过，不留「擦边」）：
##   左栏按钮 0..300 · 顶栏 300..1280/y0..54
##   棋盘 330..986 / y62..542（board 网格 656x480）
##   右栏读数 1002..1272 / y62..540
##   战报 330..1272 / y552..788
const SIDE_W := 300.0
const TOP_H := 54.0
const BOARD_POS := Vector2(330.0, 62.0)
const RIGHT_X := 1002.0
const RIGHT_W := 270.0
const INFO_Y := 62.0
const INFO_H := 300.0
const STATE_Y := 372.0
const STATE_H := 168.0
const LOG_X := 330.0
const LOG_Y := 552.0
const LOG_W := 942.0
const LOG_H := 236.0

# ---------------------------------------------------------------- 局面对象
var _arena: Battle = null
var _pool: Array = []
var _hero: Unit = null
var _ally: Unit = null
var _victim: Unit = null
var _sentinel: Unit = null
var _guard: Unit = null
var _weak: Unit = null
var _sibling: Unit = null

# ---------------------------------------------------------------- 界面节点
var _board: Control = null
var _fx_layer: Control = null
var _log_label: Label = null
var _log_scroll: ScrollContainer = null
var _side_scroll: ScrollContainer = null
var _state_label: Label = null
var _cur_label: Label = null
var _fired_label: Label = null
var _buttons: Dictionary = {}

# ---------------------------------------------------------------- 运行状态
var _ui_log: Array = []
var _seen_log: int = 0
var _fired: Dictionary = {}
var _last_kind: String = ""

## 给截图工具 / headless 测试读的「上一次触发是否生效」。
var last_ok: bool = true
var last_text: String = ""


func _ready() -> void:
	theme = UiTheme.make_theme()
	_pool = DataLoader.load_cards()
	_build_ui()
	reset()


# ================================================================ 建界面

func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = UiTheme.BG
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	var bg_path := "res://assets/ui/bg_battle.png"
	if ResourceLoader.exists(bg_path):
		var res := load(bg_path)
		if res is Texture2D:
			var tex := TextureRect.new()
			tex.texture = res
			tex.set_anchors_preset(Control.PRESET_FULL_RECT)
			tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tex.stretch_mode = TextureRect.STRETCH_SCALE
			tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(tex)

	# 顺序有讲究：棋盘必须先加，左栏后加。
	# board_view 的每条阵线是一个 mouse_filter=STOP 的命中区，且为了「底带横贯整桌」
	# 它从 -_band_bleed 起铺到视口右沿 —— 也就是铺满整个屏幕宽度（含左栏底下）。
	# 如果左栏先加，棋盘的命中区就盖在按钮上，真实鼠标点击会被阵线吃掉，
	# 按钮点不动（fire() 直调能过，所以只有真点才暴露）。这里让左栏后加 = 画在上层，
	# GUI 命中测试按绘制顺序从上往下，按钮先拿到点击。
	_build_stage()
	_build_sidebar()
	_build_topbar()
	_build_log_panel()

	# 演出层最后加、z_index 由 fx_layer 自己给（65）：盖在棋盘与面板之上，不吃鼠标。
	_fx_layer = load("res://src/ui/fx_layer.gd").new()
	add_child(_fx_layer)


## 左侧：标题 + 五个类别分组 + 47 个按钮（两列，可滚动）。
func _build_sidebar() -> void:
	var side := Panel.new()
	side.position = Vector2(0, 0)
	side.size = Vector2(SIDE_W, 800)
	side.add_theme_stylebox_override("panel", _box_style(UiTheme.PANEL, 0.96, 0, 8))
	side.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(side)

	var col := VBoxContainer.new()
	col.position = Vector2(12, 10)
	col.size = Vector2(SIDE_W - 24.0, 780)
	col.add_theme_constant_override("separation", 6)
	side.add_child(col)

	var title := UiTheme.label(UiText.t("lab_title"), UiTheme.FONT_LG, UiTheme.ACCENT)
	col.add_child(title)

	var hint := UiTheme.label(UiText.t("lab_hint"), UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	hint.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	hint.custom_minimum_size = Vector2(SIDE_W - 24.0, 34)
	col.add_child(hint)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(SIDE_W - 24.0, 690)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	_side_scroll = scroll

	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	scroll.add_child(list)

	for cat in CATEGORIES:
		var head := UiTheme.label(UiText.t(str(cat.get("key", ""))), UiTheme.FONT_MD,
			UiTheme.WARN)
		head.custom_minimum_size = Vector2(SIDE_W - 32.0, 22)
		list.add_child(head)
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 6)
		grid.add_theme_constant_override("v_separation", 5)
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		list.add_child(grid)
		for k in cat.get("members", []):
			var kind := str(k)
			var btn := Button.new()
			btn.text = UiText.t("lab_m_" + kind)
			btn.tooltip_text = kind
			btn.add_theme_font_size_override("font_size", UiTheme.FONT_SM)
			btn.custom_minimum_size = Vector2(128, 30)
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			btn.pressed.connect(_on_kind_pressed.bind(kind))
			grid.add_child(btn)
			_buttons[kind] = btn


## 顶栏：标题 + 上一次触发了什么 + 重置 / 返回。
func _build_topbar() -> void:
	var top := Panel.new()
	top.position = Vector2(SIDE_W, 0)
	top.size = Vector2(1280.0 - SIDE_W, TOP_H)
	top.add_theme_stylebox_override("panel", _box_style(UiTheme.PANEL_HI, 0.97, 0, 0))
	add_child(top)

	var row := HBoxContainer.new()
	row.position = Vector2(14, 10)
	row.size = Vector2(1280.0 - SIDE_W - 28.0, 34)
	row.add_theme_constant_override("separation", 14)
	top.add_child(row)

	var t := UiTheme.label(UiText.t("lab_title"), UiTheme.FONT_LG, UiTheme.TEXT)
	row.add_child(t)

	_fired_label = UiTheme.label("", UiTheme.FONT_MD, UiTheme.ACCENT)
	row.add_child(_fired_label)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	var reset_btn := Button.new()
	reset_btn.text = UiText.t("lab_reset")
	reset_btn.custom_minimum_size = Vector2(120, 32)
	reset_btn.pressed.connect(_on_reset)
	row.add_child(reset_btn)

	var back := Button.new()
	back.text = UiText.t("lab_back")
	back.custom_minimum_size = Vector2(130, 32)
	back.pressed.connect(_on_back)
	row.add_child(back)


## 右侧舞台：棋盘（复用 board_view）+ 右栏「当前机制 / 局面读数」。
## 棋盘只占 330..986，右栏从 1002 起 —— 两块之间有 16px 实缝，不靠「恰好没错位」。
func _build_stage() -> void:
	_board = load("res://src/ui/board_view.gd").new()
	_board.position = BOARD_POS
	# board_view 不认识 Battle：攻击力的真实值由这里注入（与 battle_screen 同样的分层）。
	_board.set("_atk_of", Callable(self, "_attack_of"))
	# 阵线底带向左出血：底带是半透明装饰，从 board_view 的 x 一直铺到屏幕左沿。
	# 左栏面板是不透明的且后加（在上层），会把出血段盖住，视觉上正好被切断在 300px 处。
	_board.set("_band_bleed", BOARD_POS.x)
	add_child(_board)

	var card := Panel.new()
	card.position = Vector2(RIGHT_X, INFO_Y)
	card.size = Vector2(RIGHT_W, INFO_H)
	card.add_theme_stylebox_override("panel", _box_style(UiTheme.PANEL, 0.92, 1, 6))
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(card)

	var ccol := VBoxContainer.new()
	ccol.position = Vector2(8, 8)
	ccol.size = Vector2(RIGHT_W - 16.0, INFO_H - 16.0)
	ccol.add_theme_constant_override("separation", 6)
	card.add_child(ccol)

	ccol.add_child(UiTheme.label(UiText.t("lab_current"), UiTheme.FONT_SM, UiTheme.TEXT_DIM))
	_cur_label = UiTheme.label(UiText.t("lab_hint_pick"), UiTheme.FONT_MD, UiTheme.TEXT)
	_cur_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_cur_label.custom_minimum_size = Vector2(RIGHT_W - 16.0, 120)
	ccol.add_child(_cur_label)

	_state_label = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT)
	_state_label.position = Vector2(RIGHT_X, STATE_Y)
	_state_label.size = Vector2(RIGHT_W, STATE_H)
	_state_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	add_child(_state_label)


## 战报面板（右侧下方，滚动到底）。
func _build_log_panel() -> void:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel",
		_box_style(UiTheme.PANEL, 0.94, 1, 6))
	panel.position = Vector2(LOG_X, LOG_Y)
	panel.size = Vector2(LOG_W, LOG_H)
	add_child(panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	panel.add_child(col)

	col.add_child(UiTheme.label(UiText.t("lab_log"), UiTheme.FONT_MD, UiTheme.ACCENT))

	_log_scroll = ScrollContainer.new()
	_log_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(_log_scroll)

	_log_label = UiTheme.label("", UiTheme.FONT_SM, Color(0.88, 0.85, 0.78, 1.0))
	_log_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_log_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log_scroll.add_child(_log_label)


## 深色面板底（纸/金属贴图在左栏这种大面积上会糊，所以用纯色 + 细边）。
func _box_style(fill: Color, alpha: float, border: int, radius: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(fill.r, fill.g, fill.b, alpha)
	sb.set_corner_radius_all(radius)
	sb.set_border_width_all(border)
	sb.border_color = UiTheme.LINE
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb


# ================================================================ 造局面

## 搭一份最小战斗：我方 3 个单位（支援线）、敌方 4 个（前线），能量 8。
## 覆盖 47 种机制需要的全部目标：友军目标（血契 / 献祭 / 回手）、
## 敌方前线目标（击退 / 逼退 / 穿透 / 处决）、同线同伴（穿透 / 连锁）。
func reset() -> void:
	var table := ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")

	var deck: Array[Card] = []
	for i in range(mini(12, _pool.size())):
		deck.append(_pool[i])

	_hero = _mk_unit("lab_hero", UiText.t("lab_unit_hero"), 30, 2, "player")
	_sentinel = _mk_unit("lab_sentinel", UiText.t("lab_unit_sentinel"), 12, 1, "enemy")
	var foes: Array[Unit] = [_sentinel]
	_ally = _mk_unit("lab_ally", UiText.t("lab_unit_ally"), 10, 2, "player")
	_victim = _mk_unit("lab_victim", UiText.t("lab_unit_victim"), 6, 1, "player")
	_guard = _mk_unit("lab_guard", UiText.t("lab_unit_guard"), 12, 1, "enemy")
	_weak = _mk_unit("lab_weak", UiText.t("lab_unit_weak"), 5, 1, "enemy")
	_sibling = _mk_unit("lab_sibling", UiText.t("lab_unit_sibling"), 8, 1, "enemy")

	_arena = Battle.new()
	# setup 的形参是 Array[Unit] / Array[Card]，必须用**类型化数组**，
	# 否则运行时报「Trying to assign an array of type Array to Array[Unit]」，
	# 而且 enemies 会静默变空 → 后面全是空指针。
	_arena.setup(_hero, foes, deck, table, 20261210)
	_arena.ai_sides = {"player": false, "enemy": false}
	_arena.board.setup()

	_arena.board.place(_hero, "player_support", 1)
	_arena.board.place(_ally, "player_support", 2)
	_arena.board.place(_victim, "player_support", 3)
	_arena.board.place(_guard, "front", 1)
	_arena.board.place(_sentinel, "front", 2)
	_arena.board.place(_weak, "front", 3)
	_arena.board.place(_sibling, "front", 4)

	# 与 mechanic_levels.gd 的 _mkb() 保持一致：turn=3（跳过开局）、能量 8
	# （KREDIT_CAP=12，别设到上限，否则「+指挥点」类机制看不出变化）。
	_arena.turn = 3
	_arena.energy = 8
	_arena.enemy_energy = 8
	# 手牌先垫 3 张：swap_hand / akasha / tutor_high 这类「弃 1 抽 1」空手牌会直接 return false。
	for i in range(3):
		if i < _pool.size():
			_arena.hand.append(_pool[i])
		if i + 4 < _pool.size():
			_arena.enemy_hand.append(_pool[i + 4])

	_ui_log.clear()
	_seen_log = (_arena.snapshot().get("log_lines", []) as Array).size()
	_last_kind = ""
	last_ok = true
	last_text = ""
	_fired_label.text = ""
	_cur_label.text = UiText.t("lab_hint_pick")
	_refresh_view()


func _mk_unit(id: String, nm: String, hp: int, atk: int, owner: String) -> Unit:
	return Unit.from_dict({
		"id": id, "name": nm, "hp": hp, "attack": atk, "owner": owner,
		"unit_class": "infantry", "element": "none", "operation_cost": 1,
	})


# ================================================================ 触发一种机制

## 触发一种 kind：真实调用 core 的 _apply_one_effect，再播特效、追加战报。
## 按钮与 tools/lab_shot.gd / tests/mechanic_lab_test.gd 都走这一个入口。
func fire(kind: String) -> void:
	if _arena == null or not KIND_ORDER.has(kind):
		return
	_respawn()
	_prep(kind)

	var spec := _spec(kind)
	var name_txt := UiText.t("lab_m_" + kind)
	var target: Unit = _target_for(kind)
	var extra: Dictionary = {}
	if target != null:
		extra["target"] = target

	var e: Dictionary = {"kind": kind, "name": name_txt}
	if spec.has("value"):
		e["value"] = int(spec["value"])
	if spec.has("scope"):
		e["scope"] = str(spec["scope"])
	if spec.has("element"):
		e["element"] = str(spec["element"])
	match kind:
		"summon":
			e["unit"] = {"id": "lab_token", "name": UiText.t("lab_summon_name"),
				"hp": 3, "attack": 2}
		"equip":
			e["id"] = "lab_equip"
			e["unit_class"] = "infantry"
			e["equip_attack"] = 1
			e["equip_defense"] = 1
		"tutor_type":
			e["card_type"] = "unit"
		"add_card":
			e["card_id"] = "footman"
		"no_counter", "forbid_move", "reduce_damage":
			e["duration"] = 1
		"stat_mod":
			e["stat"] = "attack"
		"intel_pick":
			while _arena.enemy_hand.size() < 2 and not _pool.is_empty():
				_arena.enemy_hand.append(_pool[0])

	var pos_map := _capture_positions()
	# caption 传我方名字：core 的战报会写成「我方勇者的「打击」对敌方哨兵造成 4 点伤害」，
	# 比拿特效名当主语更像一份真实战报。
	var ok := bool(_arena.call("_apply_one_effect", _hero, e, extra, _hero.display_name))
	_arena.call("_sweep_dead")

	last_ok = ok
	_play_fx(kind, pos_map, target)
	_harvest_log()
	_ui_log.append(UiText.tf("lab_click_fmt", [name_txt,
		UiText.t("lab_ok") if ok else UiText.t("lab_fail")]))
	if _ui_log.size() > 240:
		_ui_log = _ui_log.slice(_ui_log.size() - 200)

	_last_kind = kind
	_fired[kind] = int(_fired.get(kind, 0)) + 1
	last_text = "%s  %s" % [name_txt, UiText.t("lab_ok") if ok else UiText.t("lab_fail")]

	_cur_label.text = "%s\n\n%s" % [name_txt, kind]
	_fired_label.text = UiText.tf("lab_fired_fmt",
		[name_txt, int(_fired.get(kind, 0))])
	_refresh_view()


func _on_kind_pressed(kind: String) -> void:
	fire(kind)


## 给测试/工具用：47 种 kind 的分组覆盖自检。
func coverage_check() -> Dictionary:
	var seen: Dictionary = {}
	for cat in CATEGORIES:
		for k in cat.get("members", []):
			seen[str(k)] = int(seen.get(str(k), 0)) + 1
	var missing: Array = []
	var dup: Array = []
	for kind in KIND_ORDER:
		var n := int(seen.get(str(kind), 0))
		if n == 0:
			missing.append(str(kind))
		elif n > 1:
			dup.append(str(kind))
	var extra: Array = []
	for k in seen.keys():
		if not KIND_ORDER.has(k):
			extra.append(str(k))
	return {"kinds": KIND_ORDER.size(), "covered": seen.size(),
		"missing": missing, "duplicated": dup, "unknown": extra}


## 47 种 kind 各需要什么参数（value / scope / element）。
## 数值全部取自 tools/mechanic_levels.gd 的断言用例，保证「界面看到的」与「断言测过的」是同一套。
func _spec(kind: String) -> Dictionary:
	match kind:
		"draw": return {"value": 2}
		"deny_draw": return {"value": 1}
		"add_card": return {}
		"no_counter": return {"scope": "self"}
		"forbid_move": return {"scope": "enemy_unit", "value": 1}
		"reduce_damage": return {"scope": "friendly_unit", "value": 3}
		"ramp": return {"value": 3}
		"mill": return {"value": 3}
		"insight": return {"value": 1}
		"swap_hand": return {"value": 1}
		"tutor_type": return {"value": 1}
		"akasha": return {"value": 1}
		"tutor_high": return {"value": 1}
		"resurrect": return {"value": 1}
		"summon": return {"value": 1}
		"equip": return {}
		"intel_pick": return {"value": 1}
		"damage": return {"scope": "enemy_unit", "value": 4}
		"heal": return {"scope": "self", "value": 6}
		"shield": return {"scope": "self", "value": 4}
		"stat_mod": return {"scope": "self", "value": 2}
		"suppress": return {"scope": "enemy_unit", "value": 1}
		"bounce": return {"scope": "enemy_unit", "value": 1}
		"splash": return {"scope": "enemy_unit", "value": 2}
		"bulwark": return {"scope": "self", "value": 1}
		"seal": return {"scope": "enemy_unit", "value": 2}
		"advocate": return {"scope": "self", "value": 2}
		"nightsoul": return {"scope": "self", "value": 1}
		"drain": return {"scope": "enemy_unit", "value": 3, "element": "fire"}
		"taunt": return {"scope": "enemy_unit", "value": 2}
		"element_shift": return {"scope": "self", "element": "ice"}
		"aura_drain": return {"scope": "enemy_unit", "value": 2}
		"chain": return {"scope": "enemy_unit", "value": 3, "element": "fire"}
		"mirror": return {"scope": "self", "value": 0}
		"steal_buff": return {"scope": "enemy_unit", "value": 1}
		"purge": return {"scope": "enemy_unit", "value": 1}
		"siphon": return {"scope": "enemy_unit", "value": 2}
		"reflect": return {"scope": "self", "value": 1}
		"push_back": return {"scope": "enemy_unit", "value": 2}
		"blood_pact": return {"scope": "friendly_unit", "value": 2}
		"mark": return {"scope": "enemy_unit", "value": 2}
		"verdict": return {"scope": "enemy_unit", "value": 4}
		"sacrifice": return {"scope": "friendly_unit", "value": 1}
		"recall": return {"scope": "friendly_unit", "value": 1}
		"smoke": return {"scope": "self", "value": 1}
		"reset_action": return {"scope": "self", "value": 1}
		"execute": return {"scope": "enemy_unit", "value": 3}
	return {}


## 这一种机制打谁。null = scope 是 self / 全局，不需要显式目标。
func _target_for(kind: String) -> Unit:
	match kind:
		"damage", "drain", "chain", "splash", "push_back", "bounce", "taunt", \
		"seal", "steal_buff", "purge", "mark", "verdict", "aura_drain", \
		"siphon", "suppress", "forbid_move":
			return _sentinel
		"execute":
			return _weak
		"blood_pact":
			return _ally
		"sacrifice":
			return _victim
		"recall":
			return _ally
		"reduce_damage":
			return _hero
	return null


## 触发前的特殊布置（让每种机制都有「看得见的变化」）。
func _prep(kind: String) -> void:
	match kind:
		"heal":
			# 先扣血，治疗才有绿色飘字可看（满血 heal 什么都不显示）。
			_hero.hp = maxi(1, _hero.max_hp - 8)
		"blood_pact":
			_hero.hp = _hero.max_hp
		"aura_drain":
			if not _has_aura(_sentinel, "water"):
				_sentinel.auras.append({"element": "water", "amount": 1.0, "duration": 2})
		"chain":
			if not _has_aura(_sentinel, "fire"):
				_sentinel.auras.append({"element": "fire", "amount": 1.0, "duration": 2})
			if not _has_aura(_sibling, "fire"):
				_sibling.auras.append({"element": "fire", "amount": 1.0, "duration": 2})
		"steal_buff", "purge":
			_sentinel.add_buff(Buff.make("guard_up", 2, 2))
			if not _has_aura(_sentinel, "fire"):
				_sentinel.auras.append({"element": "fire", "amount": 1.0, "duration": 2})
		"verdict":
			# 定罪要求先立案，否则 core 会 continue（战报「未立案」）。
			_sentinel.marked = 3
			_sentinel.shield = 5
		"resurrect":
			var ghost := _mk_unit("lab_ghost", UiText.t("lab_unit_ghost"), 4, 1, "player")
			_arena.board.place(ghost, "player_support", 4)
			ghost.hp = 0
			_arena.call("_remove_unit", ghost)
		"mirror":
			if not _pool.is_empty():
				var proto: Card = _pool[0]
				_arena.set("_last_order_card", {
					"id": proto.id, "name": proto.display_name, "type": "order",
					"cost": proto.cost, "element": proto.element,
					"kind": proto.kind, "power": proto.power, "count": 1,
				})
		"siphon":
			_arena.enemy_energy = 6
		"reset_action":
			_hero.block_actions()
		"draw", "mill", "tutor_type", "tutor_high", "akasha", "swap_hand", \
		"insight", "add_card":
			_ensure_deck()
	return


## 前面点过抽牌 / 弃牌后牌库会变空，这里补几张，保证「反复点」始终有牌可抽。
func _ensure_deck() -> void:
	if _arena == null:
		return
	var left := int(_arena.snapshot().get("deck_left", 0))
	var i := 0
	while left < 6 and i < _pool.size():
		_arena.deck.append(_pool[i])
		left += 1
		i += 1


func _has_aura(u: Unit, elem: String) -> bool:
	if u == null:
		return false
	for a in u.auras:
		if typeof(a) == TYPE_DICTIONARY and str(a.get("element", "")) == elem:
			return true
	return false


## 被击杀 / 被逼退 / 被收回的演示单位重新就位，保证任何一个按钮都能反复点。
func _respawn() -> void:
	_revive(_hero, "player_support", 1)
	_revive(_ally, "player_support", 2)
	_revive(_victim, "player_support", 3)
	_revive(_guard, "front", 1)
	_revive(_sentinel, "front", 2)
	_revive(_weak, "front", 3)
	_revive(_sibling, "front", 4)


func _revive(u: Unit, line: String, idx: int) -> void:
	if u == null:
		return
	var pos: Array = _arena.board.position_of(u)
	if not pos.is_empty() and u.hp > 0:
		return
	u.hp = u.max_hp
	u.shield = 0
	u.bulwark = 0
	u.advocate = 0
	u.nightsoul = 0
	u.marked = 0
	u.taunt = 0
	u.reflect = 0
	u.reflect_used = false
	u.has_moved = false
	u.has_attacked = false
	u.attack_count = 0
	u.smoke = false
	u.buffs.clear()
	u.auras.clear()
	if (_arena.board.position_of(u) as Array).is_empty():
		if _arena.board.unit_at(line, idx) == null:
			_arena.board.place(u, line, idx)
		else:
			var slot: int = _arena.board.first_empty_unit_slot(line)
			if slot != -1:
				_arena.board.place(u, line, slot)


# ================================================================ 演出

## 触发前把每个演示单位的屏幕坐标拍下来：触发后单位可能位移 / 阵亡，
## 那时候再算就会把特效飘到空处（battle_screen 踩过这个坑，见它的 _unit_fx_pos 注释）。
func _capture_positions() -> Dictionary:
	var out: Dictionary = {}
	if _arena == null:
		return out
	var sheet := _arena.snapshot()
	for u in [_hero, _ally, _victim, _sentinel, _guard, _weak, _sibling]:
		if u == null:
			continue
		var p: Vector2 = _board.call("unit_center_sheet", sheet, u)
		if p == Vector2.ZERO:
			p = Vector2(790.0, 300.0)
		out[u] = p - _fx_layer.global_position
	return out


func _play_fx(kind: String, pos_map: Dictionary, target: Unit) -> void:
	if _fx_layer == null:
		return
	var tpos: Vector2 = Vector2(790.0, 300.0)
	if target != null:
		tpos = pos_map.get(target, tpos)
	var hpos: Vector2 = pos_map.get(_hero, Vector2(560.0, 470.0))
	var apos: Vector2 = pos_map.get(_ally, Vector2(680.0, 470.0))
	var vpos: Vector2 = pos_map.get(_victim, Vector2(800.0, 470.0))
	var spos: Vector2 = pos_map.get(_sibling, Vector2(940.0, 300.0))
	var wpos: Vector2 = pos_map.get(_weak, Vector2(880.0, 300.0))
	var elem := "none"
	if target != null:
		elem = str(target.element)
	var col: Color = UiTheme.element_color(elem)
	var name_txt := UiText.t("lab_m_" + kind)

	match kind:
		"damage":
			_fx_layer.call("attack", hpos, tpos, col)
			_fx_layer.call("damage", tpos, 4, col)
		"splash":
			_fx_layer.call("attack", hpos, tpos, col)
			_fx_layer.call("damage", tpos, 2, col)
			_fx_layer.call("special_damage", spos, 2)
		"drain":
			_fx_layer.call("damage", tpos, 3, col)
			_fx_layer.call("heal", hpos, 3)
		"chain":
			_fx_layer.call("damage", tpos, 3, col)
			_fx_layer.call("special_damage", spos, 2)
		"verdict":
			_fx_layer.call("special_damage", tpos, 6)
		"execute":
			_fx_layer.call("death", wpos)
		"push_back":
			_fx_layer.call("damage", tpos, 2, col)
			_fx_layer.call("move_trail", tpos, Vector2(tpos.x, 150.0))
		"bounce":
			_fx_layer.call("move_trail", tpos, Vector2(tpos.x, 150.0))
		"reflect":
			_fx_layer.call("skill", hpos, Color(0.68, 0.86, 1.0))
		"blood_pact":
			_fx_layer.call("damage", hpos, 2)
			_fx_layer.call("stat_change", apos, 4)
		"heal":
			_fx_layer.call("heal", hpos, 6)
		"shield":
			_fx_layer.call("shield", hpos, 4)
		"stat_mod":
			_fx_layer.call("stat_change", hpos, 2)
		"bulwark":
			_fx_layer.call("shield", hpos, 2)
			_fx_layer.call("skill", hpos, UiTheme.WARN)
		"advocate":
			_fx_layer.call("shield", hpos, 3)
		"nightsoul":
			_fx_layer.call("skill", hpos, Color(0.72, 0.60, 1.0))
		"reduce_damage":
			_fx_layer.call("shield", hpos, 3)
		"element_shift":
			_fx_layer.call("attach", hpos, UiTheme.element_color("ice"))
			_fx_layer.call("skill", hpos, UiTheme.element_color("ice"))
		"aura_drain":
			_fx_layer.call("attach", tpos, UiTheme.element_color("water"))
			_fx_layer.call("shield", hpos, 2)
		"purge":
			_fx_layer.call("skill", tpos, Color(0.90, 0.95, 1.0))
		"taunt":
			_fx_layer.call("skill", tpos, UiTheme.WARN)
		"seal", "suppress", "forbid_move", "mark", "steal_buff":
			_fx_layer.call("skill", tpos, UiTheme.ERR)
		"siphon":
			_fx_layer.call("skill", tpos, Color(0.80, 0.70, 1.0))
			_fx_layer.call("stat_change", hpos, 2)
		"smoke":
			_fx_layer.call("attach", hpos, Color(0.55, 0.55, 0.60))
			_fx_layer.call("skill", hpos, Color(0.55, 0.55, 0.60))
		"reset_action":
			_fx_layer.call("skill", hpos, UiTheme.OK)
		"summon":
			_fx_layer.call("card_drop", Vector2(790.0, 250.0), UiTheme.OK)
		"resurrect":
			_fx_layer.call("card_drop", vpos, UiTheme.OK)
		"equip":
			_fx_layer.call("skill", hpos, UiTheme.ACCENT)
		"sacrifice":
			_fx_layer.call("death", vpos)
		"recall":
			_fx_layer.call("card_fly", apos, Vector2(640.0, 740.0), UiTheme.ACCENT)
		"mirror":
			_fx_layer.call("card_draw", Vector2(1150.0, 700.0), Vector2(640.0, 740.0),
				UiTheme.ACCENT)
		"draw", "add_card", "tutor_type", "tutor_high", "akasha", \
		"swap_hand", "insight":
			_fx_layer.call("card_draw", Vector2(1150.0, 700.0), Vector2(640.0, 740.0),
				UiTheme.ACCENT)
			_fx_layer.call("banner", name_txt, UiTheme.ACCENT)
		"mill", "intel_pick":
			_fx_layer.call("card_fly", Vector2(1150.0, 120.0), Vector2(1080.0, 120.0),
				UiTheme.ERR)
			_fx_layer.call("banner", name_txt, UiTheme.ERR)
		_:
			# deny_draw / no_counter / ramp 这类没有落点的全局机制：用横幅宣告。
			_fx_layer.call("banner", name_txt, UiTheme.ACCENT)
			_fx_layer.call("skill", hpos, UiTheme.ACCENT)


# ================================================================ 刷新

func _attack_of(u: Unit) -> int:
	if _arena == null or u == null:
		return 0
	return int(_arena.stat_of(u, "attack"))


func _refresh_view() -> void:
	if _arena == null or _board == null:
		return
	var sheet := _arena.snapshot()
	_board.call("set_skill_ready", [])
	_board.call("refresh", sheet, {}, {}, null)
	_update_state(sheet)
	_update_log()


func _update_state(sheet: Dictionary) -> void:
	if _state_label == null:
		return
	var rows: Array[String] = []
	rows.append(UiText.tf("lab_state_fmt", [int(sheet.get("turn", 0)),
		int(sheet.get("energy", 0)), int(sheet.get("max_energy", 0)),
		int(sheet.get("enemy_energy", 0))]))
	for u in [_hero, _ally, _victim, _sentinel, _guard, _weak, _sibling]:
		if u == null or u.hp <= 0:
			continue
		var pos: Array = _arena.board.position_of(u)
		if pos.is_empty():
			continue
		rows.append("%s  HP %d/%d  ATK %d  SH %d  AURA %d" % [
			u.display_name, u.hp, u.max_hp, _attack_of(u), u.shield,
			(u.auras as Array).size()])
	_state_label.text = "\n".join(rows)


func _harvest_log() -> void:
	var lines: Array = _arena.snapshot().get("log_lines", [])
	for i in range(_seen_log, lines.size()):
		_ui_log.append(str(lines[i]))
	_seen_log = lines.size()


func _update_log() -> void:
	if _log_label == null:
		return
	var tail: Array = []
	var start: int = maxi(0, _ui_log.size() - 18)
	for i in range(start, _ui_log.size()):
		tail.append(str(_ui_log[i]))
	_log_label.text = "\n".join(tail)
	if _log_scroll != null:
		_log_scroll.set_deferred("scroll_vertical",
			int(_log_scroll.get_v_scroll_bar().max_value))


func _on_reset() -> void:
	reset()


func _on_back() -> void:
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
