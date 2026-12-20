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
## 敌方 AI 两个动作之间的停顿（秒）。用户要求「敌军出牌要有短暂的时间间隔」，
## ai_step 已经改成一次只做一个动作，这里把间隔从 0.16s 拉到 0.55s，
## 玩家能看清「它出了哪张牌 / 哪个单位在往前线走」。
const AI_STEP_INTERVAL := 0.55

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
## 场地栏：显示双方已铺的场地（名字 + 剩余回合），KARDS 桌面左侧两条窄条。
var _field_player: Label
var _field_enemy: Label
var _turn_label: Label
var _energy_label: Label
var _hq_label: Label
var _deck_label: Button      # 「牌库 N」做成了按钮，点开能看牌库里还剩什么
var _discard_label: Button   # 「弃牌 N」同理
var _pile: Control           # 牌堆查看器浮层
## 「知识池」按钮（须弥专属）：把 akasha_pool.json 摊开给玩家看。
## 用户拍板「池子公开」—— 公示的意义在于玩家能算概率，藏起来等于没公示。
var _akasha_label: Button = null
var _hover: Control          # 悬停放大卡（KARDS 的鼠标悬停看大图）
var _pending_effect: String = ""   # 右键拖技能时正在施放的特效 id
## 指向性部署：单位已上场、等玩家点目标再结算部署特效（像指向性指令一样的第二段）。
## 卡牌落地动画时长（秒）。与 fx_layer.card_drop 的下落 tween 时长对齐：
## 国家部署特效要等它走完再放，否则两段演出糊在一起。
const CARD_LAND_TIME := 0.26

## 【钳击】部署带 pincer 词条的单位后，core 会等玩家指定一个搭档。
## 与 _deploy_pending 并行但互斥使用：两者都在「落桌之后」发生，先处理部署目标
## （那是这张卡自己的效果），再处理钳击（那是词条的附带选择）。
var _pincer_pending: bool = false
var _deploy_pending: bool = false

# ---- 指令卡展示（双方都展示，用户要求「双方指令触发的时候都要像 kards 一样在侧面展示卡牌及效果」）
var _cast_panel: Control
var _cast_card: Control
var _cast_title: Label
var _cast_side: Label       # 「我方打出 / 敌方打出」醒目条
var _cast_text: Label
var _cast_timer: float = 0.0

# ---- KARDS 式 HUD（敌方手牌牌背 / 双方指挥点方框 / 场地牌展示区）
var _hud: Control = null
var _field_zone: Control = null
var _last_p_discard: int = -1
var _last_e_discard: int = -1

# ---- 版面（按 KARDS 参考图重新排的；改这里就能整体挪）
# 顶栏 54 → 棋盘 62..596 → 手牌 596..800。
# 棋盘宽 = 线名条 56 + 5 张竖牌 112*5 + 缝隙 12*4 = 664，居中在左侧 900px 的桌面区。
## 棋盘（含左侧 56px 线名条）总宽 = 56 + 5*112 + 4*12 = 720 → 水平居中
const BOARD_X := 280.0
const BOARD_Y := 58.0
## 战报收成右侧一列窄浮窗（KARDS 的行动记录也在右侧），不挤占棋盘
const LOG_X := 1012.0
const LOG_W := 252.0
## 手牌：KARDS 的手牌贴底、略微出屏，所以给到 224 高
const HAND_Y := 548.0
const HAND_H := 252.0
## 指令卡展示窗（KARDS 打出指令时会在画面左侧把那张卡竖起来给人看）
## 指令卡展示窗。左栏 = 0..BOARD_X，被三块占用：
##   敌方场地(62..154) / 展示窗(160..456) / 我方场地(462..540)
## 之前展示窗 y=132 且只有裸 Control，说明文字直接溢出到棋盘上、还压住场地栏。
## 【2026-12-09 重排】展示窗从左侧移到**右侧战报下方**：
## 左栏现在要留给「场地牌展示区」（用户 A10 要求场地牌在战斗区域左侧单开一区），
## 两者原本都在 x 0..280、y 160..500，会整块叠在一起。
## 右栏空间：战报 x1012..1264 / y58..254（高度已从 268 收到 196），
## 展示窗放在它下面 y262..542，与手牌区（y548 起）不冲突。
##
## 【2026-12-12 P2-1 修：右栏纵向重排】原排布有三处物理重叠（对着几何算出来的）：
##   · 反制标签 y258..278 与展示窗 y262..542 重叠 16px；
##   · 提示行 y340..362 落在展示窗 262..542 里面 —— 打出指令时说明文字压着提示行；
##   · 制式装备行 y526..544 也在展示窗里。
## 现在自上而下一刀切开、互不重叠：
##   战报 58..208 / 反制 212..230 / 提示行 234..256 / 展示窗 260..544 / 手牌 548 起。
## 代价是战报从 196 高收到 150（它是 ScrollContainer，本来只显示最近 14 行，不痛）；
## 换来的是展示窗仍保有 284 高、卡面仍是 132 宽（198 高）——没有为了排布去砍展示效果。
const CAST_X := 1012.0
const CAST_Y := 260.0
const CAST_W := 252.0
## 卡在窗内缩到 132 宽（252 留边），高 198
## 窗高 = 标题 20 + 敌我条 18 + 卡 198 + 间距 6 + 说明 38 + 底边 4 = 284
const CAST_CARD_W := 132.0
const CAST_H := 284.0
const CAST_SECONDS := 2.6

## 国情值「可花档位」区的版面（单位 px）。
## 左栏可用区 x 8..274 / y 62..178，棋盘的界桩在 x=280 —— 下面每个数都是
## 拿来卡住这条边界的，改之前先确认新的和仍然 < 274、底边仍然 <= 178。
const NATION_BOX_W := 170.0
## 盒子底边必须停在 178（场地展示区从 y=178 开始铺）：62 + 116 = 178。
const NATION_BOX_H := 116.0
## 两列布局下每个按钮的宽：(170 - 4) / 2 = 83
const NATION_BTN_W := 83.0
## 档位按钮高 20，行距 3 → 两行共 43。七国最多 3 档，2 列正好两行。
const PAYOFF_BTN_H := 20.0
## 档位按钮字号比流派键再小一档：加上 "(6) ×10" 后缀后，
## 11 号字最长的「有罪判决 (4) ×3」实测 79px，83 宽的按钮放不下 11 号 + 内边距。
const PAYOFF_FONT := 10
## 一次最多画几个档位按钮。nations.json 现在最多 3 档（枫丹），
## 给到 4 是给以后加档留位置；多出来的档位在 _refresh_payoffs 里会挤掉，
## 不会越出盒子（宁可少显示也不许压棋盘）。
const PAYOFF_SLOTS := 4
var _end_btn: Button
var _mulligan_btn: Button
## 国家流派：顶栏的国情点数条 + 总部两个流派按键。
var _nation_label: Label
var _style_a_btn: Button
var _style_b_btn: Button
## 国情值「可花档位」按钮区。国情值 2026-12-13 起是**消耗式资源**：
## 攒够点数必须由玩家显式花掉才生效（core 的 use_nation_payoff），
## 而之前界面上一个能花的入口都没有 —— 点数只涨不花，整个系统等于不存在。
## 这两组节点在 build 里建容器、在 _refresh_nation 里**复用**填充（每帧都会走进来）。
var _payoff_grid: GridContainer
var _style_row: HBoxContainer
var _payoff_btns: Array[Button] = []
## 需要指向目标的流派技能：点按钮后进入「等待点目标」状态，下次点场上单位就施放。
var _await_style: String = ""
## 反制席（枫丹）：顶栏一个小标签「反制 1/3」，点开看已发动的是哪几张。
## 用户定稿：发动不给任何提示，所以敌方那一侧**不显示任何东西**。
var _counter_label: Label
## 国情/流派/知识池/反制 的容器（从顶栏搬到左栏，给敌方手牌腾顶部中央）。
var _nation_box: VBoxContainer
## 抉择面板（研发牌 / 抉择关键词）：屏幕中央复制若干张卡让玩家点选。
## 用独立的 Control 而不是把逻辑塞进 _result_layer —— 两者生命周期完全不同：
## 结算面板是「对局结束」的一次性产物，抉择是每回合都可能弹的常规交互。
var _choice_layer: Control
var _result_layer: Control
var _result_label: Label
var _result_box: Control

## G10 新手引导（3 步弹窗）：只在「窗口版 + 设置里 tutorial_done=false」时出现。
var _tutorial_layer: Control
var _tutorial_step: int = 0
var _tutorial_text: Label
var _tutorial_num: Label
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
	_maybe_show_tutorial()


# ================================================================ 开局

# ================================================================ G10 新手引导

const TUTORIAL_STEPS: Array[String] = ["tutorial_step1", "tutorial_step2", "tutorial_step3"]


## 首次开局弹 3 步提示。headless（测试 / 工具）与 --demo 都跳过：
## 测试是直接调回调不是点鼠标，但多一层覆盖在所有节点上的遮罩没有意义，还会误导。
func _maybe_show_tutorial() -> void:
	if DisplayServer.get_name() == "headless":
		return
	if _demo:
		return
	var sg = load("res://src/ui/settings.gd").new()
	sg.call("load")
	if bool(sg.get("tutorial_done")):
		return
	_tutorial_step = 0
	_build_tutorial_layer()
	_show_tutorial_step()


func _build_tutorial_layer() -> void:
	_tutorial_layer = Control.new()
	_tutorial_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_tutorial_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	_tutorial_layer.z_index = 90
	add_child(_tutorial_layer)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0, 0, 0, 0.55)
	_tutorial_layer.add_child(dim)

	var box := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = UiTheme.PANEL
	sb.set_corner_radius_all(12)
	sb.set_border_width_all(2)
	sb.border_color = UiTheme.ACCENT
	sb.set_content_margin_all(24)
	box.add_theme_stylebox_override("panel", sb)
	box.position = Vector2(300, 240)
	box.custom_minimum_size = Vector2(680, 260)
	box.pivot_offset = Vector2(340, 130)
	box.scale = Vector2(0.90, 0.90)
	_tutorial_layer.add_child(box)
	var tw := create_tween()
	tw.tween_property(box, "scale", Vector2.ONE, 0.26).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	box.add_child(col)

	var head := HBoxContainer.new()
	col.add_child(head)
	var title := UiTheme.label(U("tutorial_title"), UiTheme.FONT_XL, UiTheme.ACCENT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	_tutorial_num = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	head.add_child(_tutorial_num)

	_tutorial_text = UiTheme.label("", UiTheme.FONT_MD, UiTheme.TEXT)
	_tutorial_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tutorial_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tutorial_text.custom_minimum_size = Vector2(620, 90)
	col.add_child(_tutorial_text)

	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 12)
	btns.alignment = BoxContainer.ALIGNMENT_END
	col.add_child(btns)

	var skip := Button.new()
	skip.text = U("tutorial_skip")
	skip.pressed.connect(_finish_tutorial)
	btns.add_child(skip)

	var nxt := Button.new()
	nxt.name = "TutorialNext"
	nxt.text = U("tutorial_next")
	nxt.pressed.connect(_tutorial_next)
	btns.add_child(nxt)


func _show_tutorial_step() -> void:
	if _tutorial_text == null or not is_instance_valid(_tutorial_text):
		return
	var total := TUTORIAL_STEPS.size()
	_tutorial_text.text = U(TUTORIAL_STEPS[_tutorial_step])
	_tutorial_num.text = UiText.tf("tutorial_progress", [_tutorial_step + 1, total])
	var nxt := _tutorial_layer.find_child("TutorialNext", true, false) as Button
	if nxt != null:
		nxt.text = U("tutorial_next") if _tutorial_step < total - 1 else U("tutorial_start")


func _tutorial_next() -> void:
	_tutorial_step += 1
	if _tutorial_step >= TUTORIAL_STEPS.size():
		_finish_tutorial()
		return
	_show_tutorial_step()


## 结束（点完最后一步 / 点跳过）：记到 settings.cfg，本机以后不再弹。
func _finish_tutorial() -> void:
	var sg = load("res://src/ui/settings.gd").new()
	sg.call("load")
	sg.call("set_tutorial_done", true)
	sg.call("save")
	if _tutorial_layer != null and is_instance_valid(_tutorial_layer):
		_tutorial_layer.queue_free()
	_tutorial_layer = null
	_tutorial_text = null
	_tutorial_num = null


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
		"nation": str(e.get("nation", "")),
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

## 把主题里给 Button 的样式（纸纹 StyleBoxTexture / 纯色 StyleBoxFlat）复制一份、
## 收紧内边距再挂回去。
##
## 为什么需要：主题的按钮内边距是 10/10/6/6（横向各 10px 是给顶栏那些
## 「牌库 24」大按钮留的），一个 83x20 的小按钮横向光内边距就吃掉 20px，
## 文字根本没地方放。Godot 的 Button 没有 per-button 的 padding 属性，
## 只能逐状态覆盖 stylebox —— 而且必须**整套**覆盖，只改 normal 的话
## 鼠标移上去会换上没改过的 hover，按钮会突然变高、把整列顶歪。
func _tighten_button(btn: Button, margin_x: int, margin_y: int) -> void:
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		# 从**本界面**的 theme 取，而不是 btn.get_theme_stylebox()：
		# 调用点都在 _build 里，那时 btn 还没进树，Godot 会解析不到 self.theme
		# 而退回引擎默认主题（默认按钮内边距 4/4，看起来「好像也生效了」），
		# 之后一进树又会换成纸纹样式 —— 尺寸在这一进一出之间跳变。
		var src: StyleBox = get_theme_stylebox(state, "Button")
		if src == null:
			continue
		var cp: StyleBox = src.duplicate()
		cp.content_margin_left = margin_x
		cp.content_margin_right = margin_x
		cp.content_margin_top = margin_y
		cp.content_margin_bottom = margin_y
		btn.add_theme_stylebox_override(state, cp)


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

	# ---- 顶栏：KARDS 的顶栏是一条金属板
	_top = PanelContainer.new()
	_top.add_theme_stylebox_override("panel", UiTheme.metal_box())
	_top.position = Vector2(0, 0)
	_top.size = Vector2(1280, 54)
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
	# 【顶栏中央必须留空】KARDS 的敌方手牌是「一排从屏幕顶边探出的牌背」，
	# 位置在画面顶部中央。1280 宽的顶栏里，左簇（回合/能量/总部）到 x≈398 结束，
	# 右簇（牌库/弃牌/确认换牌/结束回合/返回）从 x≈790 起，
	# 中间 398..790 这段 392px 就是给敌方手牌用的（HudPanels.HAND_RECT）。
	# 所以「国情点数 / 流派 A/B / 知识池 / 反制」这几个**曾经挤在这里**的控件
	# 全部搬到右栏 _nation_box（见下方「战报」之后），否则手牌没地方放。
	# 用 spacer 把左右两簇挤到两端：左簇靠左、右簇靠右，中间自然空出来。
	# 注意 spacer 必须放在**左簇最后一个控件之后**（hq_label 后面），
	# 且右簇的控件顺序要跟原来一致（牌库→弃牌→…→返回）。
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	_deck_label = Button.new()
	_deck_label.flat = true
	_deck_label.add_theme_font_size_override("font_size", UiTheme.FONT_MD)
	_deck_label.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	_deck_label.pressed.connect(_on_deck_pressed)
	row.add_child(_deck_label)

	_akasha_label = Button.new()
	_akasha_label.flat = true
	_akasha_label.add_theme_font_size_override("font_size", UiTheme.FONT_MD)
	_akasha_label.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	_akasha_label.pressed.connect(_on_akasha_pressed)
	_akasha_label.visible = false
	row.add_child(_akasha_label)

	_discard_label = Button.new()
	_discard_label.flat = true
	_discard_label.add_theme_font_size_override("font_size", UiTheme.FONT_MD)
	_discard_label.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	_discard_label.pressed.connect(_on_discard_pressed)
	row.add_child(_discard_label)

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
	_board_view.position = Vector2(BOARD_X, BOARD_Y)
	# 分层：board_view 不认识 Battle，把「实际攻击力查询」以 Callable 注入。
	_board_view.set("_atk_of", Callable(self, "_stat_attack_of"))
	# 阵线底带向左出血到画面左沿（board_view 本身在 BOARD_X，局部 -BOARD_X 即屏幕 0）
	_board_view.set("_band_bleed", BOARD_X)
	add_child(_board_view)

	# ---- KARDS 式 HUD：敌方手牌牌背 + 双方指挥点方框。
	# 组件自包含（不认识 Battle），数据每帧由 _refresh 灌进去。
	_hud = load("res://src/ui/hud_panels.gd").new()
	add_child(_hud)
	# ---- 场地牌展示区（左侧 2x2 正方形四槽，只贴成品卡面）
	_field_zone = load("res://src/ui/field_zone.gd").new()
	_hud.call("set_field_zone", _field_zone)
	_field_zone.connect("card_clicked", _on_field_card_clicked)
	_board_view.lane_clicked.connect(_on_lane_clicked)
	_board_view.unit_clicked.connect(_on_unit_clicked)
	_board_view.unit_right_clicked.connect(_on_unit_right_clicked)
	_board_view.unit_hovered.connect(_on_unit_hovered)
	_board_view.unit_unhovered.connect(_on_card_unhovered)
	_board_view.blank_clicked.connect(_on_blank_clicked)
	_board_view.drag_started.connect(_on_drag_started)
	_board_view.drag_moved.connect(_on_drag_moved)
	_board_view.drag_released.connect(_on_drag_released)

	# ---- 指令卡展示窗：画面左侧竖一张卡 + 效果文字（KARDS 打指令时的样子）
	_cast_panel = Control.new()
	_cast_panel.position = Vector2(CAST_X, CAST_Y)
	_cast_panel.size = Vector2(CAST_W, CAST_H)
	_cast_panel.custom_minimum_size = Vector2(CAST_W, CAST_H)
	_cast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cast_panel.visible = false
	add_child(_cast_panel)

	# 背景单独一层：容器（PanelContainer）会强制子节点铺满，绝对定位会失效，
	# 所以用 Control 承载、Panel 只做底。
	var cast_bg := Panel.new()
	cast_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	cast_bg.add_theme_stylebox_override("panel", UiTheme.paper_box(Color(1, 1, 1, 1), 6))
	cast_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cast_panel.add_child(cast_bg)

	_cast_title = UiTheme.label("", UiTheme.FONT_MD, UiTheme.ACCENT)
	_cast_title.position = Vector2(0, 0)
	_cast_title.size = Vector2(CAST_W, 20)
	_cast_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_cast_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cast_panel.add_child(_cast_title)

	# 「我方打出 / 敌方打出」醒目条：KARDS 里双方指令都会在画面侧边竖起来，
	# 必须一眼看出是谁打的。放在标题下、卡面上方，底色区分敌我。
	_cast_side = UiTheme.label("", UiTheme.FONT_SM, Color.WHITE)
	# 【P2-1b】原来 position.y=20、高 18 → 底边 38；但 Label 的实际行高是 23，
	# 画出来的字底到 43，而卡面（scale 0.66）从 y=40 起画 —— 实测重叠 3px。
	# vision 复核原话：「卡片上的文字有一部分被前面的蓝色横幅挡住了视线」。
	# 现在敌我条 23..43，卡面下移到 48 起，两者之间留 5px 空隙。
	_cast_side.position = Vector2(0, 23)
	_cast_side.size = Vector2(CAST_W, 20)
	_cast_side.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_cast_side.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cast_panel.add_child(_cast_side)

	_cast_card = CardView.new()
	# y=48 起（敌我条底边 43 + 5px 空隙）。实际绘制高 = 300*0.66 = 198 → 底边 246。
	_cast_card.position = Vector2((CAST_W - CAST_CARD_W) * 0.5, 48)
	_cast_card.scale = Vector2.ONE * (CAST_CARD_W / float(CardView.CARD_W))
	_cast_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cast_panel.add_child(_cast_card)

	_cast_text = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT)
	# 说明文字紧贴卡面绘制下沿（246）之下 4px 起，到窗底 284 留 34 高。
	_cast_text.position = Vector2(8, 250.0)
	_cast_text.size = Vector2(CAST_W - 16.0, CAST_H - 250.0 - 4.0)
	_cast_text.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_cast_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cast_panel.add_child(_cast_text)

	# ---- 战报
	_log_panel = PanelContainer.new()
	_log_panel.add_theme_stylebox_override("panel", UiTheme.paper_box(Color(1, 1, 1, 1), 6))
	_log_panel.position = Vector2(LOG_X, 58.0)
	# 高度 268 → 196 → 150：右栏纵向重排，见 CAST_Y 的注释（P2-1）。
	_log_panel.size = Vector2(LOG_W, 150)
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

	_log_label = UiTheme.label("", UiTheme.FONT_SM, Color(0.86, 0.82, 0.74, 1.0))
	_log_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_log_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_log_label)

	# ---- 提示行
	_hint = UiTheme.label("", UiTheme.FONT_MD, UiTheme.WARN)
	# 提示行贴在战报面板下面：棋盘到 438 就结束了，中间这行不再占手牌的位置，
# 手牌区因此能拿到 356px（CardView 实测最小高 352，少一点都不够）。
	# 【P2-1】原 y=340 落在指令展示窗（260..544）里，说明文字会压住它；移到展示窗上方。
	# 【P2-1b】236 起（反制标签底边 233 + 3px 空隙），底边 259，展示窗 260 起。
	_hint.position = Vector2(LOG_X, 236.0)
	_hint.size = Vector2(LOG_W, 22)
	# 【单行硬裁】提示行只有 252 宽、22 高（上下都被战报面板和展示窗夹着，
	# 既不能换行也不能变高）。而档位悬停要贴 payoff 的 desc —— 那是整句
	# 「对一个已立案的敌人造成…」，比这行长得多，不裁就会一直画到窗口右边界
	# 以外（实测截图里文字直接溢出屏幕）。所以这里改成超长即省略号截断：
	# 完整描述另有按钮 tooltip 兜底，提示行只负责「一眼看懂这一档干什么」。
	_hint.clip_text = true
	_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

	# ---- 场地栏：贴在棋盘左边缘，各自一条（敌上我下）----
	_field_enemy = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	# 敌方场地/装备：左栏在 y88..172 是敌方指挥点框，所以这行挪到框右侧的窄条。
	_field_enemy.position = Vector2(80.0, 88.0)
	_field_enemy.size = Vector2(196.0, 84.0)
	_field_enemy.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_field_enemy)
	_field_player = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	# 我方场地现在由「场地牌展示区」用卡面显示（见 _refresh_field_zone），
	# 这行只剩「制式装备」需要文字。
	# 【P2-1】原来绝对定位在 y526，正好插在指令展示窗（260..544）中间。
	# 现在挂进战报面板的 VBox 末尾 —— 它本质就是「我方常驻状态」的一行字，
	# 跟着战报走比占右栏一段固定高度更合理，也彻底消掉了这处重叠。
	_field_player.custom_minimum_size = Vector2(LOG_W - 16.0, 17.0)
	_field_player.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	log_col.add_child(_field_player)
	add_child(_hint)

	# ---- 国情/流派/知识池 小面板（KARDS 的「国家能力」）
	# 【为什么搬到左栏】顶栏中央必须整段空出来给敌方手牌（那排从屏幕顶边
	# 探出的牌背横跨 x400..788）。这几个控件原来挤在顶栏中间，是敌方手牌
	# 一直放不到「顶部中央」的直接原因。
	# 落点：左栏 x104..274 / y62..174 —— 正好是敌方指挥点框（8..100 x 64..174）
	# 右侧的空白，上不压顶栏、下不压场地展示区（y178 起）、右不压棋盘（x280 起）。
	#
	# 【2026-12-13 空间重排：国情值改成消耗式后必须塞进「可花档位」按钮】
	# 原来这盒子只有 112 高，装 label(34) + 两个流派键(28*2) + 间隔 3*2 就已经
	# 112 —— 一个像素都不剩，所以档位按钮当时无处可放。
	# 现在按「一行一条、靠左对齐」重算（所有高度都是实测值，不是估的）：
	#   label 23 + 流派行 22 + 两行档位 20+3+20 = 88，+ 三处间隔 2*3 = 94，
	#   须弥再加知识池那一行 18+2 = 114。盒子 116 高（62+116=178）刚好收得下。
	# 底边 178 = 场地展示区上沿（FIELD_ZONE_POS.y），所以**不能**再高；
	# 右边 274 = 棋盘左沿 280 留 6px，也**不能**再宽。
	_nation_box = VBoxContainer.new()
	_nation_box.position = Vector2(104.0, 62.0)
	_nation_box.size = Vector2(NATION_BOX_W, NATION_BOX_H)
	_nation_box.add_theme_constant_override("separation", 2)
	_nation_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_nation_box)

	_nation_label = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	# 单行就够（「蒙德·自由 3/6」实测 98 宽 < 170）。原来开了 autowrap + 34 高，
	# 那是给「国情值条 + 说明」两行预留的，现在要让位给档位按钮。
	_nation_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_nation_label.custom_minimum_size = Vector2(NATION_BOX_W, 23)
	_nation_box.add_child(_nation_label)

	# 两个流派键并排：170 拆成 83 + 4 + 83。原来各占一整行（28 高），
	# 合并成一行后省下 30px —— 正好够放第一行档位按钮。
	_style_row = HBoxContainer.new()
	_style_row.add_theme_constant_override("separation", 4)
	_style_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_nation_box.add_child(_style_row)

	_style_a_btn = Button.new()
	_style_a_btn.add_theme_font_size_override("font_size", UiTheme.FONT_SM)
	_style_a_btn.custom_minimum_size = Vector2(NATION_BTN_W, 22)
	# 名字 + 费用最长的是「游击重整 2」(54px @11)，83 宽够；仍留 clip 兜底，
	# 将来数据里冒出超长技能名时宁可截断也不要撑破左栏去压棋盘。
	_style_a_btn.clip_text = true
	_tighten_button(_style_a_btn, 4, 2)
	_style_a_btn.pressed.connect(_on_style_a)
	_style_a_btn.mouse_entered.connect(_on_style_hover.bind(_style_a_btn))
	_style_row.add_child(_style_a_btn)

	_style_b_btn = Button.new()
	_style_b_btn.add_theme_font_size_override("font_size", UiTheme.FONT_SM)
	_style_b_btn.custom_minimum_size = Vector2(NATION_BTN_W, 22)
	_style_b_btn.clip_text = true
	_tighten_button(_style_b_btn, 4, 2)
	_style_b_btn.pressed.connect(_on_style_b)
	_style_b_btn.mouse_entered.connect(_on_style_hover.bind(_style_b_btn))
	_style_row.add_child(_style_b_btn)

	# 可花档位按钮区（国情值 = 消耗式资源，这里是它唯一的出口）。
	# 2 列 × 83 宽：七国现在最多 3 档（枫丹），2 列刚好排成两行 43 高。
	# 按钮在 build 里一次性建好，_refresh_payoffs() 只改 text/disabled/visible ——
	# _refresh 每帧都跑，这里 new()/free() 会让刚按下去的鼠标事件丢掉。
	_payoff_grid = GridContainer.new()
	_payoff_grid.columns = 2
	_payoff_grid.add_theme_constant_override("h_separation", 4)
	_payoff_grid.add_theme_constant_override("v_separation", 3)
	_payoff_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_nation_box.add_child(_payoff_grid)
	for _i in range(PAYOFF_SLOTS):
		var pb := Button.new()
		pb.add_theme_font_size_override("font_size", PAYOFF_FONT)
		pb.custom_minimum_size = Vector2(NATION_BTN_W, PAYOFF_BTN_H)
		pb.clip_text = true
		pb.visible = false
		_tighten_button(pb, 4, 2)
		pb.pressed.connect(_on_payoff_pressed.bind(pb))
		pb.mouse_entered.connect(_on_payoff_hover.bind(pb))
		_payoff_grid.add_child(pb)
		_payoff_btns.append(pb)

	_akasha_label = Button.new()
	_akasha_label.flat = true
	_akasha_label.add_theme_font_size_override("font_size", PAYOFF_FONT)
	_akasha_label.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	# 须弥这一行是第 4 行，盒子只剩 116-94=22px 给它，所以同样收紧内边距 +
	# 写死 18 高。不收紧的话它按主题的 6/6 内边距要 31 高，整列会溢出到
	# y=178 以下的场地展示区（那里是禁区）。
	_akasha_label.custom_minimum_size = Vector2(NATION_BOX_W, 18)
	_tighten_button(_akasha_label, 4, 1)
	_akasha_label.pressed.connect(_on_akasha_pressed)
	_akasha_label.visible = false
	_nation_box.add_child(_akasha_label)

	# 反制席信息单独一行，贴在战报面板正下方（y254 之下、提示行 y340 之上）。
	# 不塞进 _nation_box：那个盒子只有 112 高，再塞一行会把流派按钮挤出边界。
	_counter_label = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	# 【P2-1】258..278 与展示窗（260..544）重叠，上移到 210（战报 150 高 → 底边 208）。
	# 【P2-1b】再收到 210：Label 实际行高 23（不是 size 里写的 20），
	# 写 212 时底边是 235，与提示行 234 撞 1px —— probe 抓到的就是这个。
	_counter_label.position = Vector2(LOG_X, 210.0)
	_counter_label.size = Vector2(LOG_W, 20.0)
	add_child(_counter_label)

	# ---- 手牌
	# ---- 拖拽箭头层（KARDS 的红色箭头）。
	# 【必须在手牌之前 add_child】Godot 同层按树序绘制：后加的盖在上面。
	# 箭头要在手牌卡**下面** —— 拖动时卡浮在最上，箭头从卡底伸向落点。
	# 之前它加在手牌之后，箭头整天压在卡面上，看着像卡被划了一刀。
	_drag_layer = load("res://src/ui/drag_layer.gd").new()
	add_child(_drag_layer)
	_drag_layer.visible = false

	_hand_view = load("res://src/ui/hand_view.gd").new()
	_hand_view.position = Vector2(0, HAND_Y)
	_hand_view.size = Vector2(1280, HAND_H)
	add_child(_hand_view)
	_hand_view.card_clicked.connect(_on_card_clicked)
	_hand_view.card_right_clicked.connect(_on_card_right_clicked)
	_hand_view.card_hovered.connect(_on_card_hovered)
	_hand_view.card_unhovered.connect(_on_card_unhovered)
	_hand_view.card_drag_started.connect(_on_card_drag_started)
	_hand_view.card_drag_moved.connect(_on_drag_moved)
	_hand_view.card_drag_released.connect(_on_card_drag_released)

	# ---- 演出层：盖在棋盘与手牌之上、浮层之下。整层 MOUSE_FILTER_IGNORE，不抢点击。
	_fx_layer = load("res://src/ui/fx_layer.gd").new()
	_fx_layer.call("set_enabled", bool(fx.call("is_enabled")))
	add_child(_fx_layer)
	_fx_layer.visible = true
	# 【提前预制资源】三张粒子图 + 径向渐变是整套演出里唯一会走 load() 的东西。
	# 不预热的话，全场第一次攻击要额外吃 31~35ms（开打瞬间卡一下），
	# 预热后那一下被摊到进场阶段，玩家感知不到。见 fx_layer.warm_up() 的说明。
	_fx_layer.call("warm_up")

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
var _drag_layer: Control       # 拖拽红色箭头层
## 【操作反馈文案的过期时间】见 _say()。
## 为什么需要：_refresh() 每次都会把 hint 重写为常态文案（「点手牌出牌…」），
## 所以任何「这一下操作之后该告诉玩家的话」只要写在 _refresh 之前就会被吞掉。
## 之前 counter_armed / counter_disarmed / recall_done / drag_invalid 全部中招，
## 玩家看不到任何反馈，只觉得「点了没反应」。
var _say_text: String = ""
var _say_until: int = 0
const SAY_MS := 2600

var _drag_kind: String = ""    # "" / "card" / "unit" / "skill" / "deploy_target" / "order_target"
var _drag_card: Card = null
var _drag_unit: Unit = null

## 【多目标指向】用户原话：「有些单位部署时可能需要指向两个目标，但是你只做了一次判定，
## 我提议对有需要指定多个目标的时候（包括部署和指令）分开进行指定」。
##
## 这里只放「这次要指定几个」，N 由**外部**传入（AI / 教程 / 将来的 core 都能设）：
##   · deploy_target_count = 1（默认）→ 完全保持原来的单目标行为，一个字节都不变
##   · deploy_target_count > 1        → 逐个指定，第 1 个之后继续等下一个
##   · deploy_target_count = 0        → 自动：core 的 pending_deploy.effects 里
##                                      每条「指向单位」的特效算一个目标
var deploy_target_count: int = 0
var order_target_count: int = 1
## 悬停模式的箭头起点（部署 = 新单位中心，指令 = 卡的下沿）。
## 存下来是因为「第 2 个目标起」没有按住状态，箭头要自己续上，不能重新 begin。
var _hover_src: Vector2 = Vector2.ZERO
## 指令多目标进行中的那张卡：凑齐 N 个才真正 _play。
var _multi_card: Card = null
## 【常驻指向提示】和 _say 的区别：
##   · _say 是「刚才那一下怎么样」的 2.6 秒反馈；
##   · _target_hint 是「你现在正在挑哪个目标」的状态灯，只要还在等目标就一直挂着。
## 必须常驻的原因：_refresh() 每次都会把 hint 重写成「点手牌出牌…」，
## 而「等目标」可能等很久（玩家在犹豫），中途被常态文案盖掉就等于没提示。
var _target_hint: String = ""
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

## KARDS 式 HUD 的每帧刷新：敌方手牌张数、双方指挥点、场地牌四槽。
##
## 这三块都是「看一眼就知道局势」的信息，之前完全没有（敌方手牌完全不可见、
## 指挥点只在顶栏一行小字里、场地牌只有一行「名字·回合」文字）。
func _refresh_hud(sheet: Dictionary) -> void:
	if _hud == null:
		return
	var eh: Array = sheet.get("enemy_hand", [])
	_hud.call("set_enemy_hand", eh.size())
	# 敌方上限曾经错写成 sheet["max_energy"]（=我方上限）—— 双方上限不同时
	# 指挥点框会显示错的「当前/上限」。snapshot 现在有 enemy_max_energy 了。
	_hud.call("set_energy",
		int(sheet.get("energy", 0)), int(sheet.get("max_energy", 0)),
		int(sheet.get("enemy_energy", 0)), int(sheet.get("enemy_max_energy", 0)))
	_refresh_field_zone(sheet)


## 场地牌展示区：把 snapshot 的 fields 转成 FieldZone 要的 entries。
## 只显示**我方的**四槽（敌方场地的信息保留原来那行文字，不占左栏空间）。
func _refresh_field_zone(sheet: Dictionary) -> void:
	if _field_zone == null:
		return
	var fp: Array = sheet.get("fields", {}).get("player", [])
	var byid := {}
	var entries: Array = []
	for f in fp:
		var cid := str(f.get("id", ""))
		if cid == "":
			continue
		if byid.is_empty():
			for c in DataLoader.load_cards():
				byid[str(c.id)] = c
		var c: Card = byid.get(cid, null)
		entries.append({
			"id": cid,
			"name": str(f.get("name", cid)),
			"desc": str(c.desc) if c != null else "",
			"turns": int(f.get("turns", 0)),
			"nation": str(c.nation) if c != null else "",
			"element": str(c.element) if c != null else "",
		})
	_field_zone.call("set_fields", entries)


## 点场地牌 → 打开详情（用户要求「点击要能够查看效果」）。
func _on_field_card_clicked(id: String) -> void:
	if id == "":
		return
	for c in DataLoader.load_cards():
		if str(c.id) == id:
			_detail.call("show_card", c)
			_detail.visible = true
			return


## 场地栏：「名字×2」。没有场地时显示占位，让玩家知道这个机制存在。
func _refresh_fields(sheet: Dictionary) -> void:
	var fp: Array = sheet.get("fields", {}).get("player", [])
	var fe: Array = sheet.get("fields", {}).get("enemy", [])
	var parts: Array[String] = []
	for f in fp:
		parts.append(UiText.tf("battle_field_fmt", [str(f.get("name", "")),
			int(f.get("turns", 0))]))
	# 制式装备挂同一行：它也是「我方阵营里常驻的东西」，
	# 单开一行会让左侧空隙更碎，所以拼在场地后面。
	var eq: Array = sheet.get("equips", {}).get("player", [])
	for e2 in eq:
		parts.append(U("battle_equip_short") + str(e2.get("name", "")))
	# 没场地就整行隐藏：常驻两行「-」会把战线上的空白挤得很脏。
	if parts.is_empty():
		_field_player.text = ""
		_field_player.visible = false
	else:
		_field_player.text = UiText.t("field_player") + " " + " ".join(parts)
		_field_player.visible = true
	var parts2: Array[String] = []
	for f in fe:
		parts2.append(UiText.tf("battle_field_fmt", [str(f.get("name", "")),
			int(f.get("turns", 0))]))
	var eq2: Array = sheet.get("equips", {}).get("enemy", [])
	for e3 in eq2:
		parts2.append(U("battle_equip_short") + str(e3.get("name", "")))
	if parts2.is_empty():
		_field_enemy.text = ""
		_field_enemy.visible = false
	else:
		_field_enemy.text = UiText.t("field_enemy") + " " + " ".join(parts2)
		_field_enemy.visible = true


func _refresh() -> void:
	if battle == null:
		return
	var sheet := battle.snapshot()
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


## 抉择面板：屏幕中央把选项各画成一张卡，玩家点一张生效。
##
## 【为什么是「复制的卡牌」】用户对研发牌的原话是「在屏幕中央复制三个该卡牌，
## 卡牌描述分别改为需要抉择的不同特效，玩家点选」。所以这里不是普通按钮列表：
## 每张都是一个立着的卡面（有名字 + 描述），横排居中，像三张牌摊在桌上。
func _update_choice(sheet: Dictionary) -> void:
	var pc: Dictionary = sheet.get("pending_choice", {})
	var active := bool(pc.get("active", false)) and str(pc.get("owner", "")) == "player"
	if not active:
		if _choice_layer != null and is_instance_valid(_choice_layer):
			_choice_layer.queue_free()
		_choice_layer = null
		return
	if _choice_layer != null and is_instance_valid(_choice_layer):
		return   # 已经画好了就别每帧重建（会被玩家点到一半的 tween 重置）
	var opts: Array = pc.get("options", [])
	if opts.is_empty():
		return
	_choice_layer = Control.new()
	_choice_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_choice_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_choice_layer)

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.52)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_choice_layer.add_child(dim)

	var title := UiTheme.label(U("choice_title"), UiTheme.FONT_LG, UiTheme.ACCENT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.position = Vector2(0, 150)
	title.size = Vector2(size.x, 26)
	_choice_layer.add_child(title)

	var sub := UiTheme.label(str(pc.get("source_name", "")), UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.position = Vector2(0, 176)
	sub.size = Vector2(size.x, 20)
	_choice_layer.add_child(sub)

	# 横排居中：卡宽 200，间距 24
	var card_w := 200.0
	var gap := 24.0
	var total := float(opts.size()) * card_w + float(maxi(0, opts.size() - 1)) * gap
	var x0 := (size.x - total) * 0.5
	var row_y := 216.0
	for i in range(opts.size()):
		var o: Dictionary = opts[i]
		var holder := Control.new()
		holder.position = Vector2(x0 + float(i) * (card_w + gap), row_y)
		holder.custom_minimum_size = Vector2(card_w, 300)
		holder.size = Vector2(card_w, 300)
		_choice_layer.add_child(holder)
		_build_choice_card(holder, i, o, card_w)


## 画一张抉择选项卡（立牌样式，点击生效）。
func _build_choice_card(holder: Control, index: int, opt: Dictionary, w: float) -> void:
	var btn := Button.new()
	btn.flat = true
	btn.position = Vector2.ZERO
	btn.size = Vector2(w, 300)
	btn.focus_mode = Control.FOCUS_NONE
	btn.pressed.connect(func() -> void: _on_choice_pressed(index))
	holder.add_child(btn)

	var panel := PanelContainer.new()
	panel.position = Vector2.ZERO
	panel.size = Vector2(w, 300)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = UiTheme.PANEL
	sb.border_color = UiTheme.ACCENT
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(12)
	panel.add_theme_stylebox_override("panel", sb)
	holder.add_child(panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(col)

	var nm := UiTheme.label(str(opt.get("label", "")), UiTheme.FONT_LG, UiTheme.TEXT)
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nm.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(nm)

	var sep := HSeparator.new()
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(sep)

	var ds := UiTheme.label(str(opt.get("desc", "")), UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	ds.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	ds.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ds.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(ds)

	# 悬停整张卡微微抬起来，给出「这是可以点的牌」的反馈
	btn.mouse_entered.connect(func() -> void:
		if is_instance_valid(holder):
			holder.position.y -= 10.0)
	btn.mouse_exited.connect(func() -> void:
		if is_instance_valid(holder):
			holder.position.y += 10.0)


func _on_choice_pressed(index: int) -> void:
	if battle == null:
		return
	if not battle.resolve_choice(index):
		_say(U("choice_failed"))
		return
	if _choice_layer != null and is_instance_valid(_choice_layer):
		_choice_layer.queue_free()
		_choice_layer = null
	_fx_layer.call("card_drop", Vector2(size.x * 0.5, 300.0), Color(1, 1, 1, 1))
	_refresh()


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
	# 胜负音只在「第一次弹出结算」时响（_result_layer 空 → 新建）。
	AudioBus.instance().play("win" if str(sheet.get("outcome", "")) == "WIN" else "lose")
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
	_result_box.pivot_offset = Vector2(240, 100)
	_result_box.scale = Vector2(0.86, 0.86)
	var btw := create_tween()
	btw.tween_property(_result_box, "scale", Vector2.ONE, 0.30)\
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_result_layer.add_child(_result_box)
	# 【结算也要有出场】原来面板是「下一帧就整个怼在屏幕上」，和别的演出完全脱节：
	# 玩家刚打赢，画面先静一帧再突然黑掉一半。这里给整层一个淡入 + 给面板一个
	# 从 0.86 倍弹到 1.0 的缩放（BACK/EASE_OUT，和手牌、展示窗同一套手感）。
	_result_layer.modulate = Color(1, 1, 1, 0.0)
	var rtw := create_tween()
	rtw.set_parallel(true)
	rtw.tween_property(_result_layer, "modulate:a", 1.0, 0.26)\
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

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

	# 【操作约定】左键单击手牌 = **只看效果**，绝不自动出牌。
	# 出牌唯一方式是左键按住拖到目标上（用户：「卡在手中的时候，应当是左键按住拖动部署（唯一方式）」）。
	var card: Card = hand[index]
	if _pinned_card == card:
		_pin_card(null)
		hand_ctl.call("clear_selection")
		play_ctl.call("cancel")
	else:
		hand_ctl.call("click_card", index)
		_pin_card(card)
		# 指向性指令：点一下也进入「待点目标」态（KARDS 两种手感都支持：
		# 拖到目标上松手，或者点牌再点目标）。只喂合法目标非空的牌。
		if _card_is_targeted(card):
			play_ctl.call("click_card", _sheet_with_targets(sheet), card)
		else:
			play_ctl.call("cancel")
	_refresh()


## 主动技能：每个单位最多一个，所以不画技能条 —— 直接用**右键拖动**释放。
## 与左键的移动/攻击共用同一套拖拽状态机（见下面「拖拽」一节）。
func _skill_of(unit: Unit) -> Dictionary:
	if battle == null or unit == null:
		return {}
	var skills: Array = battle.active_skills_of(unit)
	if skills.is_empty():
		return {}
	return skills[0]


## 总部的主动技能（形状和单位技能一致，好让拖拽状态机复用）。
## 为什么单独写：总部不在 board 的「单位」遍历里，core 有独立入口 use_hq_active()。
func _hq_skill_of(hq: Unit) -> Dictionary:
	if battle == null or hq == null:
		return {}
	var sheet := battle.snapshot()
	var ids: Array = sheet.get("player_hq_abilities", [])
	if hq.owner != "player":
		return {}
	for eid in ids:
		var e := battle.effect_engine.get_effect(str(eid))
		if e.is_empty() or str(e.get("trigger", "")) != "active":
			continue
		# 【bug 修复】只认「总部自己的招牌技能」（id 以 hq_ 开头）。
		# 原来这里返回 abilities 列表里**第一个**主动技能 —— 而璃月/纳塔的招牌是
		# 被动（ramp / turn_start），列表里第一个主动技能其实是流派 A 的
		# nat_liyue_a / nat_natlan_a，等于把已经摆在 A 按钮上的技能又给了右键一份，
		# 而且盖住了「这个总部没有主动技能」的事实。
		if not str(eid).begins_with("hq_"):
			continue
		var used: Array = sheet.get("active_used", {}).get("player", [])
		var ready: bool = not used.has(str(eid)) and int(sheet.get("energy", 0)) >= int(e.get("cost", 0))
		return {
			"id": str(eid),
			"name": str(e.get("name", eid)),
			"cost": int(e.get("cost", 0)),
			"ready": ready,
			"scope": str(e.get("scope", "")),
			"needs_target": str(e.get("scope", "")) in ["enemy_unit", "friendly_unit", "ally_unit"],
			"desc": str(e.get("desc", "")),
		}
	return {}




## 指向性部署：玩家点中目标 → 结算部署特效 → 收起箭头。
##
## 【多目标】用户原话要求「分开进行指定」。所以这里不再一次判定就完事，
## 而是每点一下交给 board_controller 记一笔：
##   · 还不够（target_collected）→ 箭头保持、提示切到「第 i+1/N 个」、继续等
##   · 凑齐了（resolve_deploy）→ 才真的调 core
## N == 1 时第一次点击就返回 resolve_deploy，与老路径完全一致。
func _resolve_deploy_pick(target: Unit) -> void:
	if not _deploy_pending or battle == null:
		return
	var sheet := _sheet_with_targets(battle.snapshot())
	sheet["legal_deploy_targets"] = _deploy_legal_targets()
	var resp: Dictionary = board_ctl.call("accept_deploy_target", sheet, target)
	var act := str(resp.get("action", "none"))
	if act == "none":
		# 非法目标：不能把等待态吃掉，也不能把「正在指定」的提示顶掉。
		# 用 _say 而不是直接写 _hint —— _refresh() 会把 _target_hint 贴回去，
		# 直接写等于没写（这条老 bug 在本轮一起修）。
		_say(U("deploy_invalid_target"))
		_refresh()
		return
	if act == "target_collected":
		var idx := int(resp.get("index", 1))
		var total := int(resp.get("total", 1))
		# 【不能把玩家卡住】下一轮那条特效可能一个合法目标都没有（对方空场 /
		# 我方没有别的单位）。这时没有东西可点，直接把已收的目标交给 core 收摊，
		# 否则玩家会看到一个永远红不起来的箭头、点哪儿都没反应。
		if _deploy_legal_targets().is_empty():
			_finish_deploy_multi(resp.get("target", target))
			return
		_deploy_pending = true
		_drag_kind = "deploy_target"
		_target_hint = _multi_hint(_deploy_effect_name(idx + 1), idx + 1, total)
		# 收到一个就清掉上一轮的短反馈，让「正在指定」立刻可见。
		_say_text = ""
		# 起点不重新算（新单位没动），只用悬停模式把箭头续上。
		_enter_hover_mode(_hover_src if _hover_src != Vector2.ZERO else _deploy_arrow_src())
		_refresh()
		return
	var before := _fx_state()
	# 【core 缺口】Battle 目前只有 resolve_deploy_target(Unit)：它把 pending 里那批
	# 特效**全部**按这一个目标结算一次，没有「第 i 条特效用第 i 个目标」的接口，
	# 而且它内部还用 effects[0] 的 scope 校验目标 —— 所以 N > 1 时第 2 个目标
	# （scope 往往不同）会被 core 判非法。
	# 这里做前向兼容：core 一旦补上 resolve_deploy_targets(Array)，这一行自动切过去，
	# 界面代码不用再动。缺口清单写在报告里。
	var collected: Array = resp.get("targets", [])
	if collected.is_empty():
		collected = [resp.get("target", target)]
	var ok: bool = false
	if battle.has_method("resolve_deploy_targets"):
		ok = bool(battle.call("resolve_deploy_targets", collected))
	else:
		ok = battle.resolve_deploy_target(collected[0])
	if ok:
		_deploy_pending = false
		_drag_kind = ""
		_target_hint = ""
		if _hint != null:
			_hint.tooltip_text = ""
		board_ctl.call("clear_deploy_targets")
		_drag_layer.call("end")
		_drag_layer.visible = false
		_animate(before, _fx_state(), target)
		_hint.text = ""
	else:
		_hint.text = U("deploy_invalid_target")
	_refresh()


## 点场上单位（左键原地松开、没拖动）：
##   · 先看是不是要点选/攻击（旧的点选手感保留，拖拽是主路径）
##   · 没有选中态时 = 选中它（右侧浮出介绍，这是「点击查看」而不是悬停）
func _on_unit_clicked(u: Unit) -> void:
	# 指向性部署：等玩家点目标（优先级最高，不触发选中/看详情）
	if _deploy_pending:
		_resolve_deploy_pick(u)
		return
	# 【钳击】等玩家选搭档：点合法搭档 = 建链，点别的 = 取消。
	if _pincer_pending:
		_resolve_pincer_pick(u)
		return
	# 指令多目标的第 2 个起：悬停+左键点击（和部署同一种手势）
	if _multi_card != null:
		_collect_multi_target(u)
		return
	if _await_style != "":
		_consume_await_style(u)
		return
	if not bool(turn_ctl.call("input_allowed", battle.snapshot())):
		return
	var sheet := _sheet_with_targets(battle.snapshot())
	if str(play_ctl.call("state")) == "card_selected":
		var resp: Dictionary = play_ctl.call("click_target", sheet, u)
		if str(resp.get("action", "")) == "play_card":
			_play(resp.get("card", null), resp.get("target", null))
			play_ctl.call("notify_played")
			hand_ctl.call("clear_selection")
		_refresh()
		return
	var sel: Unit = board_ctl.get("selected")
	if sel != null and sel != u:
		var resp2: Dictionary = board_ctl.call("click_unit", _sheet_with_legal(sheet), u)
		if str(resp2.get("action", "")) == "attack_unit":
			_attack(resp2.get("attacker", null), resp2.get("target", null))
			board_ctl.call("cancel")
			_refresh()
			return
	board_ctl.call("select", sheet, u)
	# 左键点单位 = 看详情（用户要求：介绍只在点击时出现，不要悬停弹窗）
	if u != null and not u.is_hq:
		# 点击详情也要带上「已获得特效」—— 以前只有 hover_card 会算，
		# 而详情浮层是另一套（card_detail），用户点开看不到贴膜。
		_detail.call("show_card", str(u.id))
		_detail.call("show_gained", u)
		# 详情打开时收起悬停浮窗，两块别叠在一起
		if _hover != null:
			_hover.set("_hover_unit", null)
			_hover.call("hide_card")
	_refresh()


## 点「一条线」（不是某个格子 —— KARDS 的落点是线，不是座位）。
func _on_lane_clicked(line: String) -> void:
	if not bool(turn_ctl.call("input_allowed", battle.snapshot())):
		return
	if str(play_ctl.call("state")) == "card_selected":
		play_ctl.call("cancel")
		hand_ctl.call("clear_selection")
		_pin_card(null)
		_refresh()
		return
	var sel: Unit = board_ctl.get("selected")
	if sel == null:
		return
	var sheet := _sheet_with_legal(battle.snapshot())
	var moves: Array = (sheet.get("legal_moves", {}) as Dictionary).get(sel, [])
	for m in moves:
		if typeof(m) == TYPE_ARRAY and m.size() == 2 and str(m[0]) == line:
			_move(sel, line, int(m[1]))
			break
	board_ctl.call("cancel")
	_refresh()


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


## 点「知识池」→ 把须弥的公共池摊开（卡名 + 稀有标记）。
## 这里刻意复用牌堆查看器：它已经是「一堆卡格的浮层」，知识池就是另一堆卡。
func _on_akasha_pressed() -> void:
	if battle == null:
		return
	var pool: Array = battle.akasha_pool()
	var byid := {}
	for c in DataLoader.load_cards():
		byid[str(c.id)] = c
	var cards: Array = []
	for e in pool:
		var cid := str(e.get("id", ""))
		var c: Card = byid.get(cid, null)
		if c != null:
			cards.append(c)
	cards.sort_custom(func(a: Card, b: Card) -> bool:
		return int(a.cost) < int(b.cost))
	_pile.call("show_pile", "pile_akasha", cards, cards.size())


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


## 右键点按单位（没拖动）= 释放「不需要目标」的技能。
## 用户约定：无目标技能右键点按释放，有目标技能右键拖到目标上释放。
func _on_unit_right_clicked(u: Unit) -> void:
	if u == null or u.owner != "player":
		return
	if not bool(turn_ctl.call("input_allowed", battle.snapshot())):
		return
	var sk := _hq_skill_of(u) if u.is_hq else _skill_of(u)
	if sk.is_empty():
		if not u.is_hq:
			_detail.call("show_card", str(u.id))
		return
	var scope := str(sk.get("scope", ""))
	if scope in ["enemy_unit", "friendly_unit", "ally_unit"]:
		_hint.text = UiText.t("skill_need_drag")
		return
	if not bool(sk.get("ready", false)):
		_hint.text = UiText.tf("skill_not_ready", [str(sk.get("name", "")), int(sk.get("cost", 0))])
		return
	if u.is_hq:
		_cast_hq_skill(str(sk.get("id", "")), null)
	else:
		var before := _fx_state()
		if battle.use_unit_active(u, str(sk.get("id", "")), null):
			_animate(before, _fx_state(), u)
			_skill_flash(u)
		_refresh()


## 有人打出指令卡 → 在左侧竖起来展示（双方都算）。
## 判据用弃牌堆增量：指令卡打完一定进弃牌堆，而这条路径对玩家/AI 完全一致，
## 不用在 core 里埋任何回调，也不破坏分层。
func _check_cast(sheet: Dictionary) -> void:
	var pc: Array = sheet.get("discard_cards", [])
	var ec: Array = sheet.get("enemy_discard_cards", [])
	if _last_p_discard < 0:
		_last_p_discard = pc.size()
	if _last_e_discard < 0:
		_last_e_discard = ec.size()
	var shown: Card = null
	var side: String = ""
	if pc.size() > _last_p_discard:
		shown = pc[pc.size() - 1]
		side = "player"
	if ec.size() > _last_e_discard:
		shown = ec[ec.size() - 1]
		side = "enemy"
	_last_p_discard = pc.size()
	_last_e_discard = ec.size()
	if shown == null or _cast_panel == null:
		return
	if str(shown.type) != "order":
		return
	_show_cast(shown, side)


## 把一张指令卡竖到左侧展示 CAST_SECONDS 秒。
func _show_cast(card: Card, side: String = "") -> void:
	if _cast_panel == null or card == null:
		return
	_cast_card.call("set_card", {
		"id": card.id, "name": card.display_name, "type": card.type,
		"cost": card.cost, "element": card.element, "attack": card.attack,
		"defense": card.defense, "keywords": card.keywords,
		"unit_class": card.unit_class, "kind": card.kind, "power": card.power,
		"target": card.target, "count": 1, "desc": card.desc,
		"abilities": card.abilities, "operation_cost": card.operation_cost,
	})
	_cast_title.text = str(card.display_name)
	_cast_side.text = U("cast_by_enemy") if side == "enemy" else U("cast_by_player")
	var csb := StyleBoxFlat.new()
	csb.bg_color = Color(0.55, 0.16, 0.14, 0.95) if side == "enemy" else Color(0.14, 0.38, 0.55, 0.95)
	csb.set_corner_radius_all(3)
	_cast_side.add_theme_stylebox_override("normal", csb)
	_cast_text.text = str(card.desc)
	_cast_panel.visible = true
	_cast_timer = CAST_SECONDS
	_animate_cast_in()


## 【A3 指令卡过渡】打出指令时不再「瞬现瞬消」。
## 用户原话：「打出的指令卡应该有一个过渡动画，不要瞬间出现又瞬间消失」。
## 入场：从左侧屏幕外滑入 + 淡入（KARDS 那种「牌从手里甩到侧边」的观感）。
## 出场：淡出 + 轻微左移。两段都用 Tween，不阻塞任何逻辑（规范禁 await）。
func _animate_cast_in() -> void:
	if _cast_panel == null:
		return
	var home_x := CAST_X
	_cast_panel.position = Vector2(home_x - 46.0, CAST_Y)
	_cast_panel.modulate = Color(1, 1, 1, 0.0)
	_cast_panel.pivot_offset = Vector2(CAST_W * 0.5, CAST_H * 0.5)
	_cast_panel.scale = Vector2(0.94, 0.94)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(_cast_panel, "position:x", home_x, 0.20).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(_cast_panel, "modulate:a", 1.0, 0.16)
	tw.tween_property(_cast_panel, "scale", Vector2.ONE, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _animate_cast_out() -> void:
	if _cast_panel == null:
		return
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(_cast_panel, "modulate:a", 0.0, 0.22)
	tw.tween_property(_cast_panel, "position:x", CAST_X - 30.0, 0.22)
	tw.chain().tween_callback(func() -> void:
		if _cast_panel != null:
			_cast_panel.visible = false
			_cast_panel.position = Vector2(CAST_X, CAST_Y)
			_cast_panel.modulate = Color(1, 1, 1, 1)
			_cast_panel.scale = Vector2.ONE)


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


## 【不再做「鼠标悬停就浮出介绍」】
## 用户明确要求：介绍只在**点击**时显示。悬停回调保留空实现，
## 只用来清掉上一次遗留的浮层状态。
func _on_card_hovered(_index: int) -> void:
	if _hover != null and _pinned_card == null and _hover.visible:
		_hover.call("hide_card")


## 悬停场上单位 → 打开「贴膜浮窗」（buffs / 元素附着 / 护盾 / 词条 / 主动技能）。
## 之前这里是空实现，而 refresh() 里读的是 _hover._hover_unit —— 从来没人写过它，
## 所以浮窗永远不出现（用户报的「贴膜浮窗显示没有做」）。
## 用户同时要求「介绍只在点击时出现」，所以悬停只给**贴膜信息**，不给背景故事。
func _on_unit_hovered(u: Unit) -> void:
	if _hover == null or u == null or u.is_hq:
		return
	if _pinned_card != null:
		return
	_hover.set("_hover_unit", u)
	_hover.set("_hover_index", -1)
	_hover.call("show_unit", u)
	_hover.call("place_near", _mouse_global(), size)


func _on_card_unhovered() -> void:
	if _hover == null:
		return
	if _pinned_card != null:
		return
	# 清掉「正在悬停的单位」，否则 refresh() 会一直拿旧单位重画浮窗
	_hover.set("_hover_unit", null)
	_hover.set("_hover_index", -1)
	_hover.call("hide_card")


# ================================================================ 拖拽（KARDS 式，只有一套机制）
#
# 四种来源，一个状态机：
#   手牌左键拖 → 部署（拖到我方支援线）/ 施放指令（拖到敌方单位）
#   场上左键拖 → 移动（拖到前线）/ 攻击（拖到敌人）
#   场上右键拖 → 释放该单位的主动技能（每个单位最多一个）
#
# 拖拽期间由 drag_layer 画红色箭头；落点是否合法由 _drag_valid() 统一判，
# 不合法箭头变灰、松手即取消。**不合法绝不产生任何效果**（这是上一版技能
# 「点了没反应」的根因：按钮回调里 core 静默 return false，界面没提示）。

## 手牌开始拖（左键）。
func _on_card_drag_started(index: int, global_pos: Vector2, _button: int) -> void:
	# 正在挑目标时又去拖别的牌：先放弃这次指定（否则 begin() 会把悬停箭头掐掉，
	# 旧的等待态又留在原地，两套状态打架）。
	if _deploy_pending or _multi_card != null:
		_abort_targeting("multi_target_cleared")
	if _await_style != "":
		return
	if not bool(turn_ctl.call("input_allowed", battle.snapshot())):
		return
	var sheet := battle.snapshot()
	if bool(hand_ctl.call("is_mulligan_visible", sheet)):
		return
	var hand: Array = sheet.get("hand", [])
	if index < 0 or index >= hand.size():
		return
	var card: Card = hand[index]
	if card == null:
		return
	_drag_kind = "card"
	_drag_card = card
	_drag_unit = null
	# 【两种手感，按 KARDS 分】
	#   · 单位/无目标指令/场地/反制：卡完整跟鼠标走，不画箭头（光标恒在卡中央，
	#     箭头起点终点重合只会变成一根穿卡红线）。
	#   · **指向型指令**：卡从手牌里稍微弹出后**保持不动**，改由红/灰箭头跟随鼠标
	#     指向合法/非法目标（用户明确要求）。箭头起点是这张卡的下沿。
	if card.type == "order" and _card_is_targeted(card):
		# 【必须喂给 controller】play_controller 的合法目标表来自 sheet 的
		# legal_targets；不 click_card 一次，它的 selected_card 恒 null，
		# 后面松手时的 click_target() 只会返回 {"action":"none"} ——
		# 这就是「指向性指令永远选不中目标」的真因（测试直接调 _play 绕过了它）。
		play_ctl.call("click_card", _sheet_with_targets(sheet), card)
		_drag_layer.call("begin", global_pos, false)
		_hand_view.call("pin_drag_anchored", index)
		_drag_layer.visible = true
		# 第一次指向的手势说明：按住拖动、松手选定（第 2 个目标起改成悬停点击）。
		_gesture_tip("multi_target_hold_tip")
	else:
		_drag_layer.visible = false
	_refresh()


## 场上单位开始拖：左键 = 移动/攻击，右键 = 技能。
func _on_drag_started(unit: Unit, global_pos: Vector2, button: int) -> void:
	# 等目标期间又去拖场上单位 = 玩家改主意了：先放弃这次指定，再照常拖。
	# （不能直接 return —— 会把玩家锁死在「只能点目标」里，见 _abort_targeting）
	if _deploy_pending or _multi_card != null:
		_abort_targeting("multi_target_cleared")
	if not bool(turn_ctl.call("input_allowed", battle.snapshot())):
		return
	if unit == null or unit.owner != "player":
		return
	_drag_unit = unit
	_drag_card = null
	if button == MOUSE_BUTTON_RIGHT:
		# 总部没有「单位技能」，它有自己的主动技能（hqs.json 的 abilities）。
		# 用户要求删掉顶栏的总部技能按钮 —— 改成和单位技能同一套手势：
		# 无目标 = 右键点按；有目标 = 右键拖到目标上。
		var sk := _skill_of(unit) if not unit.is_hq else _hq_skill_of(unit)
		if sk.is_empty():
			_hint.text = UiText.t("skill_none")
			return
		_drag_kind = "skill"
		_pending_effect = str(sk.get("id", ""))
		_drag_layer.call("begin", global_pos, true)
		var e := battle.effect_engine.get_effect(_pending_effect)
		if not bool(sk.get("ready", false)):
			_hint.text = UiText.tf("skill_not_ready", [str(sk.get("name", "")), int(sk.get("cost", 0))])
		else:
			_hint.text = UiText.tf("skill_hint_text", [str(sk.get("name", "")), str(e.get("desc", ""))])
	else:
		_drag_kind = "unit"
		board_ctl.call("select", _sheet_with_targets(battle.snapshot()), unit)
		_drag_layer.call("begin", global_pos, false)
		_refresh()
	_drag_layer.visible = true


## 这张指令卡是否需要指向目标（决定拖拽时「卡跟手」还是「卡弹出+箭头跟手」）。
## 与 _drag_valid / _order_needs_target_card 保持同一套判据，避免两处不一致。
## 拖部署卡时计算「让位」提示：线内单位两侧各平移 HINT_SHIFT。
func _update_deploy_hint(global_pos: Vector2) -> void:
	if _board_view == null:
		return
	var hint: Dictionary = {}
	if _drag_card != null and _drag_card.type == "unit":
		var hit: Dictionary = _board_view.call("pick_at", global_pos)
		var ln: String = str(hit.get("line", ""))
		# 让位提示按「玩家看到的线」给（拖到前线就在前线让位，虽然实际落到支援线）
		if ln == "player_support" or ln == "front":
			var pv: Dictionary = _board_view.call("drop_preview", global_pos, ln)
			if not pv.is_empty():
				var idx: int = int(pv.get("index", 0))
				var rects: Array = pv.get("rects", [])
				var shifts: Dictionary = {}
				for i in range(rects.size()):
					var e: Dictionary = rects[i]
					var u = e.get("unit")
					if u is Unit:
						# 插入点右侧的往右让，左侧的往左让
						shifts[u] = (1.0 if i >= idx else -1.0) * 10.0
				hint = {"line": ln, "index": idx, "shifts": shifts}
	_board_view.call("set_deploy_hint", hint)


func _card_is_targeted(card: Card) -> bool:
	if card == null or card.type != "order":
		return false
	if card.effect != "":
		var e := battle.effect_engine.get_effect(card.effect)
		return str(e.get("scope", "")) in ["enemy_unit", "friendly_unit", "ally_unit"]
	return str(card.target) == "enemy" or str(card.kind) in ["damage", "shield", "heal", "buff"]


func _on_drag_moved(global_pos: Vector2, _button: int) -> void:
	if _drag_layer == null or not _drag_layer.visible:
		return
	if _deploy_pending:
		var hit: Dictionary = _board_view.call("pick_at", global_pos)
		var t = hit.get("unit")
		var legal: Array = battle.pending_deploy_targets()
		_drag_layer.call("update_to", global_pos, (t is Unit) and legal.has(t))
		return
	# 手牌拖拽：卡跟着鼠标走了，箭头起点也要跟着挪到卡的当前下沿，
	# 否则箭头固定在原位、从卡面中间穿过去（看着像卡被划了一刀）。
	if _drag_kind == "card" and _hand_view != null:
		var origin = _hand_view.call("dragged_card_bottom")
		# 部署让位提示：单位卡悬停在支援线上 → 该线单位向两侧让开一点
		_update_deploy_hint(global_pos)
		# 拿不到有效起点（没在拖 / 卡已被回收）就不要动 —— 设成 (0,0) 会让
		# 箭头从屏幕左上角斜着飞过来，比不跟随更难看。
		if typeof(origin) == TYPE_VECTOR2 and (origin as Vector2) != Vector2.ZERO:
			_drag_layer.call("set_from", origin)
	_drag_layer.call("update_to", global_pos, _drag_valid(global_pos))
	_update_damage_preview(global_pos)


## 【A7 悬浮伤害预览】鼠标指到哪个目标，就在它头上画「圆形扣血 / 骷髅」。
##
## 用户原话：「攻击时鼠标悬浮到目标上，要在攻守双方卡牌上显示圆形扣血提示，
## 如果是击杀就显示骷髅头像」。
##
## 三种来源都要覆盖（用户说的「攻守双方」）：
##   · 场上单位拖过去攻击 → 预测攻击者造成 / 承受的伤害
##   · 手牌指令卡拖到目标上 → 预测这张指令的伤害（damage / chain / execute 类）
##   · 指向性部署等待点目标 → 预测第一条部署特效的伤害
func _update_damage_preview(global_pos: Vector2) -> void:
	if _fx_layer == null:
		return
	_fx_layer.call("clear_damage_previews")
	if battle == null:
		return
	var hit: Dictionary = _board_view.call("pick_at", global_pos)
	var t = hit.get("unit")
	var target: Unit = t if t is Unit else null
	if target == null:
		return

	# ---- 1) 场上单位拖去攻击
	if _drag_kind == "unit" and _drag_unit != null:
		var atk: Unit = _drag_unit
		var dmg: int = _predict_attack_damage(atk, target)
		if dmg >= 0:
			var lethal: bool = (not target.is_hq) and target.hp - dmg <= 0
			_fx_layer.call("damage_preview", _unit_fx_pos(target, _fx_state()), dmg, lethal, false)
			# 守方反击：只在「对方还活着且不是总部」时才有意义
			if not target.is_hq and not lethal and not _no_counter_between(atk, target):
				var back: int = _predict_attack_damage(target, atk)
				if back > 0:
					_fx_layer.call("damage_preview", _unit_fx_pos(atk, _fx_state()), back,
						atk.hp - back <= 0, true)
		return

	# ---- 2) 指令卡拖到目标
	if _drag_kind == "card" and _drag_card != null and _drag_card.type != "unit":
		var d: int = _predict_order_damage(_drag_card, target)
		if d > 0:
			_fx_layer.call("damage_preview", _unit_fx_pos(target, _fx_state()), d,
				(not target.is_hq) and target.hp - d <= 0, false)
		return

	# ---- 2.5) 钳击等搭档（同一种手势）
	if _pincer_pending:
		return
	# ---- 3) 指向性部署等目标
	if _deploy_pending:
		var pd: Dictionary = battle.pending_deploy if battle.pending_deploy != null else {}
		for e in (pd.get("effects", []) as Array):
			var kind := str((e as Dictionary).get("kind", ""))
			if kind in ["damage", "chain", "execute"]:
				var d2: int = int((e as Dictionary).get("value", 0))
				if kind == "execute":
					d2 = maxi(d2, target.hp)
				if d2 > 0:
					_fx_layer.call("damage_preview", _unit_fx_pos(target, _fx_state()), d2,
						(not target.is_hq) and target.hp - d2 <= 0, false)
				break


## 预测「atk 打 target」实际掉多少血（走 core 的 compute_damage，含防御/反应/免疫）。
## 返回 -1 表示这次攻击根本打不出去。
func _predict_attack_damage(atk: Unit, target: Unit) -> int:
	if atk == null or target == null or battle == null:
		return -1
	if atk.owner == target.owner:
		return -1
	if target.smoke and not atk.has_keyword("pierce_smoke"):
		return -1
	if target.is_covert() and not atk.ignores_target():
		return -1
	if target.has_taunt() == false:
		pass
	var dam: Dictionary = battle.compute_damage(int(battle.stat_of(atk, "attack")), str(atk.element), target)
	if bool(dam.get("immune", false)):
		return 0
	var d := int(dam.get("damage", 0))
	var red := battle.effect_engine.damage_reduction(target)
	if red > 0:
		d = maxi(0, d - red)
	return d


## 预测一张指令卡打在 target 上的伤害（取它第一条 damage/chain 类特效）。
func _predict_order_damage(card: Card, target: Unit) -> int:
	if card == null or target == null or battle == null:
		return -1
	for aid in card.abilities:
		var e: Dictionary = battle.effect_engine.get_effect(str(aid))
		var scope := str(e.get("scope", ""))
		if scope == "enemy_unit" and target.owner != "player":
			continue
		if scope == "friendly_unit" and target.owner == "player":
			continue
		var kind := str(e.get("kind", ""))
		if kind in ["damage", "chain"]:
			return int(e.get("value", 0))
		if kind == "execute":
			return maxi(int(e.get("value", 0)), target.hp)
	return -1


## 这一对攻击/反击会不会被「无反击」规则挡住（守方不还手）。
func _no_counter_between(atk: Unit, target: Unit) -> bool:
	if atk == null or target == null:
		return true
	if target.no_counter_once():
		return true
	if atk.has_keyword("covert"):
		return true
	return false



## 这张指令卡需不需要指定单位目标（界面用它决定「拖到空白处松手能不能打出去」）。
## 与 core 的 Battle._order_needs_target 是同一套规则，这里只是包一层：
## UI 不能直接调 core 的私有方法，也不想把规则抄第二遍。
func _order_needs_target_card(card: Card) -> bool:
	if card == null:
		return false
	if str(card.effect) == "":
		return not (str(card.kind) in ["draw", "energy"])
	var e := battle.effect_engine.get_effect(card.effect)
	if e.is_empty():
		return true
	return str(e.get("scope", "")) in ["enemy_unit", "friendly_unit", "ally_unit"]

## 落点合法性：唯一判据。红箭头 = 能落，灰箭头 = 松手也没事发生。
func _drag_valid(global_pos: Vector2) -> bool:
	var hit: Dictionary = _board_view.call("pick_at", global_pos)
	var line: String = str(hit.get("line", ""))
	var t = hit.get("unit")
	var tu: Unit = t if t is Unit else null

	if _drag_kind == "card":
		if _drag_card == null:
			return false
		if _drag_card.type == "counter":
			# 反制牌没有落点：拖出一定距离松手就算「发动」，拖回手牌区算「关闭」。
			# 这里只判「能不能发」（费用 + 槽位），松手时再按位置决定发/关。
			return _drag_card.cost <= _energy_now()
		if _drag_card.type == "unit":
			# 【落点几乎全屏合法】单位卡拖到棋盘任意一条线松手都算部署，
			# 实际落位统一进我方支援线（KARDS 也是「拖到桌面下半区即部署」）。
			# 之前只认 player_support 一条带子，拖到最显眼的前线反而判非法，
			# 用户体感就是「拖上去了没反应」。
			# 【敌方线不算合法落点】单位只能部署在自己半场。
			# round13 为了放宽「判定区太小」把 enemy_support 也放行了，
			# 结果拖到自己一半之外的敌方线上松手也会部署 —— 视觉上像「越界投放」。
			# 前线（front）保留：它是可争夺的中间带，玩家拖到中间线部署符合直觉。
			if line in ["player_support", "front"]:
				# 【满员线判非法】core 会把单位塞进 player_support，满了就拒绝。
				# 以前 UI 不知道容量，照样给绿箭头/让位提示，松手静默失败 ——
				# 用户体感就是「单位拖上去没反应」。这里按 core 的同一目标线判。
				if _board_view.call("line_is_full", "player_support"):
					return false
				return _drag_card.cost <= _energy_now()
			# 线之间的空隙 / 支援线与手牌区之间的空隙也算
			if line == "" and global_pos.y >= BOARD_Y * 0.5 and global_pos.y < HAND_Y:
				if _board_view.call("line_is_full", "player_support"):
					return false
				return _drag_card.cost <= _energy_now()
			return false
		if _drag_card.type == "field":
			# 场地牌不指定目标：拖到桌面任意处松手就铺（代价只是能量 + 一个槽）
			return _drag_card.cost <= _energy_now()
		if _drag_card.effect != "":
			var e := battle.effect_engine.get_effect(_drag_card.effect)
			var sc := str(e.get("scope", ""))
			if sc in ["enemy_unit", "friendly_unit", "ally_unit"]:
				return _scope_ok(sc, tu, "player", e)
			return true
		# 老式指令卡（没有 effect）：draw / energy 不需要目标，拖到哪儿都合法；
		# damage / shield / heal / buff 必须拖到单位上。
		if str(_drag_card.kind) in ["draw", "energy"]:
			return _drag_card.cost <= _energy_now()
		# 老式指令卡：只需有个敌方单位
		return tu != null and tu.owner != "player"

	if _drag_kind == "unit":
		if _drag_unit == null:
			return false
		if tu != null and tu.owner == "enemy":
			return _can_attack(_drag_unit, tu)
		return line == "front" and _can_move_to_front(_drag_unit)

	if _drag_kind == "skill":
		var sk := _hq_skill_of(_drag_unit) if _drag_unit.is_hq else _skill_of(_drag_unit)
		if sk.is_empty() or not bool(sk.get("ready", false)):
			return false
		var e2 := battle.effect_engine.get_effect(str(sk.get("id", "")))
		var sc2 := str(e2.get("scope", ""))
		if not (sc2 in ["enemy_unit", "friendly_unit", "ally_unit"]):
			return true      # 不需要目标的技能：拖出去松手就放
		return _scope_ok(sc2, tu, "player", e2)

	return false


## scope 与目标的匹配（enemy_unit / friendly_unit / ally_unit 三种要指人）。
##
## 【总部能不能当目标，必须问 core，不能一刀切】
## 旧版这里无条件 `target.is_hq → false`，于是**指向总部的箭头永远是灰的**，
## 但 core 的 `legal_targets()` 会把总部一并返回 —— 两边判据漂移。
## 实际情况分两种，只有 core 分得清：
##   · 合法：蒙德总部「千风万福」(hq_mondstadt) 就是给自己总部加身材，
##     kind=stat_mod / scope=friendly_unit / 目标 = 己方总部；
##   · 非法：`_kind_is_hq_unsafe()` 那三个位移类（bounce / recall / push_back）
##     会把总部从棋盘上摘掉 → 死局（core 有专门注释）。
## 所以这里把判据交回 core（`hq_target_forbidden`），**单一真源仍在 core**。
## effect 为空（老式指令卡 / 无 effect 字段）时按宽松处理：那种卡没有 kind，
## core 侧也不会拿它去位移总部，拦下来只会造成「灰箭头但 core 认合法」。
func _scope_ok(scope: String, target: Unit, owner: String, effect: Dictionary = {}) -> bool:
	if target == null or target.hp <= 0:
		return false
	if target.is_hq:
		return not bool(battle.call("hq_target_forbidden", effect, target))
	if scope == "enemy_unit":
		return target.owner != owner
	return target.owner == owner


func _energy_now() -> int:
	return int(battle.snapshot().get("energy", 0))


## 给玩家一条「这一次操作」的反馈，并保证它不被 _refresh 的常态文案盖掉。
## 用法：_say(text) 然后照常 _refresh()（顺序无所谓，_refresh 会重新贴上去）。
func _say(text: String) -> void:
	_say_text = text
	_say_until = Time.get_ticks_msec() + SAY_MS
	if _hint != null:
		_hint.text = text


func _can_move_to_front(u: Unit) -> bool:
	var moves: Array = battle.legal_moves(u)
	for m in moves:
		if typeof(m) == TYPE_ARRAY and m.size() == 2 and str(m[0]) == "front":
			return true
	return false


func _can_attack(a: Unit, t: Unit) -> bool:
	return battle.legal_attacks(a).has(t)


## 手牌松手。
func _on_card_drag_released(index: int, global_pos: Vector2, _button: int) -> void:
	# 【注意顺序】不能无条件 end：部署指向型单位卡后若进入「点目标」等待态，
	# _play 内部会重新 begin 箭头 —— 这里先 end 会把它立刻掐灭（用户报的
	# 「指向性部署看不到红箭头，但效果能打出」）。所以 end 提到类型分流之后，
	# 只在非等待态执行（见函数尾部）。
	# 先判合法再清状态：_drag_valid() 依赖 _drag_kind / _drag_card，
	# 清早了它只会返回 false（上一版「拖上去没反应」就是这个顺序写反）。
	if _fx_layer != null:
		_fx_layer.call("clear_damage_previews")
	var valid := _drag_valid(global_pos)
	var kind := _drag_kind
	var card := _drag_card
	_drag_kind = ""
	_drag_card = null
	if kind != "card" or card == null:
		_refresh()
		return
	var hit: Dictionary = _board_view.call("pick_at", global_pos)
	var t = hit.get("unit")
	# 满员是「看得见的合法区但放不下」，和「这里放不了」要分开提示，
	# 否则玩家会以为是自己拖歪了。
	# 【注意】不能在这里直接写 _hint.text —— 函数末尾的 _refresh() 会把提示
	# 重置成「点手牌出牌…」的常态文案，写早了等于没写（实测 [12] 就是这条）。
	var lane_full_hit: bool = card.type == "unit" and not valid \
		and bool(_board_view.call("line_is_full", "player_support"))
	if card.type == "counter":
		# 松手位置决定：还在手牌区（y 偏下）→ 关闭；否则 → 发动。
		# 用户要求「向上拖动控制开和关」，所以判据是纵向位置。
		if global_pos.y < HAND_Y:
			if battle.play_counter(card, "player"):
				_say(UiText.tf("counter_armed", [card.display_name, card.cost]))
			else:
				var sheet0 := battle.snapshot()
				var n := int((sheet0.get("counter_count", {}) as Dictionary).get("player", 0))
				if n >= int(sheet0.get("counter_slots", 3)):
					_say(UiText.tf("counter_full", [n, int(sheet0.get("counter_slots", 3))]))
				else:
					_say(UiText.tf("counter_no_energy", [card.display_name, card.cost]))
		else:
			# 拖回手牌区 = 取消（仅自己的回合 + 全额返还）
			if battle.disarm_counter(card, "player"):
				_say(UiText.tf("counter_disarmed", [card.display_name]))
			else:
				_say(UiText.t("drag_invalid"))
		_drag_card = null
		hand_ctl.call("clear_selection")
		_pin_card(null)
		_refresh()
		return
	if card.type == "unit" or card.type == "field":
		if valid:
			var drop_pos: int = -1
			if card.type == "unit":
				# 不管松手在哪条线，插位都按我方支援线的横向位置算 ——
				# 玩家拖到前线中部时，单位会插到支援线中间，符合直觉。
				var ln2 := "player_support"
				var di: int = int(_board_view.call("drop_index", global_pos, ln2))
				if di >= 0:
					drop_pos = di
			_play(card, null, drop_pos)
			# 场地牌没有落点，靠左侧展示栏告诉玩家「已经铺上了」。
			if card.type == "field":
				_show_cast(card)
	elif card.type == "order" and valid and not (t is Unit) and not _order_needs_target_card(card):
		# 【无目标指令】抽牌 / 获得指挥点 / 全场治疗 这类卡拖到桌面空白处松手即可。
		# 之前这里只认「拖到单位上」，于是这类卡在界面上**永远打不出去**
		# （core 修好了、UI 仍然卡着 —— 两层各有一道门）。
		_play(card, null)
		hand_ctl.call("clear_selection")
		_pin_card(null)
		_refresh()
		return
	elif valid and t is Unit:
		# 【多目标指令】N > 1 时这一下「松手」只是**第 1 个目标**，不立刻出牌：
		# 记下之后进入悬停模式，第 2 个起改成「移动鼠标画箭头 + 左键点击」。
		# 用户原话：「指令第一次指向的时候，箭头绘画应该是按住的时候开始绘画，
		# 松手选定，第二次及以后指向就应该是与单位部署的方式相同」。
		var nt := _order_target_n()
		if nt > 1:
			var sheet_m := _sheet_with_targets(battle.snapshot())
			if not bool(play_ctl.call("begin_targets", sheet_m, card, nt)):
				play_ctl.call("click_card", sheet_m, card)
				play_ctl.call("begin_targets", sheet_m, card, nt)
			var rm: Dictionary = play_ctl.call("accept_target", sheet_m, t)
			if str(rm.get("action", "")) == "target_collected":
				# 【别把人晾在灰箭头上】收下一个之后场上已经没有别的合法目标时，
				# 继续等下去箭头永远是灰的、点哪都不生效。按已收到的目标收摊。
				_multi_card = card
				if _multi_legal_targets().is_empty():
					var got0: Array = play_ctl.call("targets_collected")
					_multi_card = null
					_drag_kind = ""
					_drag_card = null
					_target_hint = ""
					if _hint != null:
						_hint.tooltip_text = ""
					_drag_layer.call("end")
					_drag_layer.visible = false
					play_ctl.call("notify_played")
					hand_ctl.call("clear_selection")
					_pin_card(null)
					_board_view.call("set_deploy_hint", {})
					var first0: Unit = null
					if not got0.is_empty() and got0[0] is Unit:
						first0 = got0[0]
					if first0 != null:
						_play(card, first0)
					_refresh()
					return
				var im := int(rm.get("index", 1))
				var tm := int(rm.get("total", 1))
				_drag_card = card
				_drag_kind = "order_target"
				_target_hint = _multi_hint(_order_effect_name(card, im + 1), im + 1, tm)
				_say_text = ""
				_gesture_tip("multi_target_hover_tip")
				# 箭头从松手前那一刻的起点续上（_drag_layer 记着最后一次 set_from）。
				_enter_hover_mode(_drag_layer.call("from_point"))
				hand_ctl.call("clear_selection")
				_board_view.call("set_deploy_hint", {})
				_refresh()
				return
		var sheet := _sheet_with_targets(battle.snapshot())
		var resp: Dictionary = play_ctl.call("click_target", sheet, t)
		var played := false
		if str(resp.get("action", "")) == "play_card":
			_play(resp.get("card", null), resp.get("target", null))
			play_ctl.call("notify_played")
			played = true
		if not played:
			# 兜底：controller 状态没同步上时，直接按 core 的合法集合判 ——
			# 松手在合法目标上就该出牌，不能因为 UI 状态机漏了一步而静默失败。
			var legal: Array = battle.legal_targets(card)
			if legal.has(t):
				_play(card, t)
				play_ctl.call("notify_played")
	# 指向性部署等待态：箭头保持（_play 里已重新 begin），不能 end。
	if not battle.has_pending_deploy():
		_drag_layer.call("end")
		_drag_layer.visible = false
	board_ctl.call("cancel")
	hand_ctl.call("clear_selection")
	_pin_card(null)
	if _board_view != null:
		_board_view.call("set_deploy_hint", {})
	_refresh()
	# 【必须放在 _refresh 之后】_refresh 会重写 hint 文案，任何「松手后的提示」
	# 都要晚于它写，否则立刻被常态文案盖掉。
	if lane_full_hit:
		_say(UiText.t("lane_full"))


## 场上松手（移动 / 攻击 / 技能三选一，由 _drag_kind 决定）。
func _on_drag_released(global_pos: Vector2, _button: int) -> void:
	if _deploy_pending or _multi_card != null:
		return
	if _fx_layer != null:
		_fx_layer.call("clear_damage_previews")
	_drag_layer.call("end")
	_drag_layer.visible = false
	var kind := _drag_kind
	var u := _drag_unit
	var eid := _pending_effect
	_drag_kind = ""
	_drag_unit = null
	_pending_effect = ""
	if u == null:
		board_ctl.call("cancel")
		_refresh()
		return

	var valid := _drag_valid_for(kind, u, eid, global_pos)
	var hit: Dictionary = _board_view.call("pick_at", global_pos)
	var line: String = str(hit.get("line", ""))
	var t = hit.get("unit")
	var tu: Unit = t if t is Unit else null

	# 【提示要延后写】函数末尾的 _refresh() 会把 hint 重写成常态文案，
	# 所以这里只记「该说什么」，等 _refresh 之后统一落地（见函数尾部）。
	var say: String = ""
	if not valid:
		say = UiText.t("drag_invalid")
	else:
		match kind:
			"skill":
				if u.is_hq:
					_cast_hq_skill(eid, tu)
				else:
					var before := _fx_state()
					if battle.use_unit_active(u, eid, tu):
						_animate(before, _fx_state(), tu)
						_skill_flash(u)
			"unit":
				if tu != null and tu.owner == "enemy":
					_attack(u, tu)
				elif global_pos.y >= HAND_Y:
					# 蒙德回手：单位回手牌，下一次部署会重放 on_deploy。
					if battle.recall_unit(u, "player"):
						say = UiText.tf("recall_done", [u.display_name])
				elif line == "front":
					var moves: Array = battle.legal_moves(u)
					for m in moves:
						if typeof(m) == TYPE_ARRAY and m.size() == 2 and str(m[0]) == "front":
							_move(u, str(m[0]), int(m[1]))
							break
	board_ctl.call("cancel")
	_refresh()
	if say != "":
		_say(say)


## 松手时的合法性（独立成函数，因为松手前状态已被清掉）。
func _drag_valid_for(kind: String, u: Unit, eid: String, global_pos: Vector2) -> bool:
	var hit: Dictionary = _board_view.call("pick_at", global_pos)
	var line: String = str(hit.get("line", ""))
	var t = hit.get("unit")
	var tu: Unit = t if t is Unit else null
	if kind == "unit":
		if tu != null and tu.owner == "enemy":
			return _can_attack(u, tu)
		# 拖到下方手牌区 = 蒙德「回手」（把单位收回手牌，再部署会重放部署特效）。
		# 只有蒙德有这个动作：别的国家拖到手牌区就是「取消」，不产生任何效果。
		if global_pos.y >= HAND_Y:
			return _nation_id() == "mondstadt" and battle.can_recall(u, "player")
		return line == "front" and _can_move_to_front(u)
	if kind == "skill":
		var e := battle.effect_engine.get_effect(eid)
		var sc := str(e.get("scope", ""))
		if not (sc in ["enemy_unit", "friendly_unit", "ally_unit"]):
			var sk := _hq_skill_of(u) if u.is_hq else _skill_of(u)
			return not sk.is_empty() and bool(sk.get("ready", false))
		return _scope_ok(sc, tu, u.owner, e)
	return false


## 当前玩家主国 id（UI 层需要它来判「这个动作只有某国才有」）。
func _nation_id() -> String:
	var pack = (battle.snapshot().get("nation", {}) as Dictionary).get("player", {})
	if typeof(pack) != TYPE_DICTIONARY:
		return ""
	return str((pack as Dictionary).get("id", ""))


func _on_blank_clicked() -> void:
	# 【bug 修复】流派技能「等点目标」必须能取消。
	# 提示行写的是「点空地取消」，但这里以前从不清理 _await_style，
	# 于是点歪一次就永久卡在等待态：后续每次点单位都被 _consume_await_style 吃掉，
	# 玩家看到的就是「这个技能死活开不出来，而且场上也点不动了」。
	if _await_style != "":
		_await_style = ""
		_hint.text = ""
		_refresh()
		return
	if _deploy_pending:
		# 点空地 = 用自动目标结算（等价于「取消但效果不丢」），和 core 的旧行为一致。
		var before := _fx_state()
		battle.cancel_pending_deploy()
		_deploy_pending = false
		_drag_kind = ""
		_target_hint = ""
		board_ctl.call("clear_deploy_targets")
		_drag_layer.call("end")
		_drag_layer.visible = false
		_animate(before, _fx_state())
	# 指令多目标：点空地取消剩下的目标（已经收下的也一起丢，不出牌）
	if _multi_card != null:
		_clear_multi()
		_say(U("multi_target_cleared"))
	_refresh()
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
	AudioBus.instance().play("button")
	turn_ctl.call("request_end_turn", battle)
	AudioBus.instance().play("turn_end")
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


## 右键点按总部 = 放总部技能（不需要目标的那些）。
## 反制席标签。只在真有牌时显示 —— 空的时候连「0/3」都不写，
## 否则玩家一眼就知道「对面有没有反制」，而规则要求他不知道。
func _refresh_counters(sheet: Dictionary) -> void:
	if _counter_label == null:
		return
	var n := int((sheet.get("counter_count", {}) as Dictionary).get("player", 0))
	if n <= 0:
		_counter_label.text = ""
		_counter_label.visible = false
		return
	var cap := int(sheet.get("counter_slots", 3))
	_counter_label.visible = true
	var names: Array[String] = []
	for c in battle.counters_of("player"):
		names.append(str(c.get("name", "")))
	_counter_label.text = UiText.tf("battle_counter_slot", [n, cap])
	# 顿号也是文案：拼在 tooltip 里一样属于界面文字，走 key 而不是字面量。
	_counter_label.tooltip_text = UiText.t("battle_list_sep").join(names)


# ================================================================ 国家流派（P1）
## 顶栏两个按键 = 总部的流派 A / B 技能。数据全在 nations.json，
## 这里只做三件事：把「能不能点」画出来、点下去问 core、需要目标就等一次点击。

func _style_skill(state: Dictionary, which: String) -> Dictionary:
	var key := "style_a" if which == "a" else "style_b"
	var sk = state.get(key, {})
	return sk if typeof(sk) == TYPE_DICTIONARY else {}


## 刷新国情条与两个按键的文字/可用性（在 _refresh 里调）。
func _refresh_nation(sheet: Dictionary) -> void:
	if _nation_label == null:
		return
	var pack = (sheet.get("nation", {}) as Dictionary).get("player", {})
	var st: Dictionary = pack if typeof(pack) == TYPE_DICTIONARY else {}
	var nid := str(st.get("id", ""))
	if nid == "":
		_nation_label.text = ""
		_style_a_btn.visible = false
		_style_b_btn.visible = false
		_refresh_payoffs(sheet, st)
		return
	var names := {"mondstadt": "nation_mondstadt", "liyue": "nation_liyue",
		"inazuma": "nation_inazuma", "sumeru": "nation_sumeru",
		"fontaine": "nation_fontaine", "natlan": "nation_natlan",
		"snezhnaya": "nation_snezhnaya"}
	var disp := U(names.get(nid, "nation_none"))
	_nation_label.text = UiText.tf("battle_nation_charge_line", [disp,
		str(st.get("charge_name", "")), int(st.get("charge", 0)), int(st.get("max", 6))])
	# 「知识池」只在须弥出现（别的国家没有这个公共池，按钮摆着只会误导）。
	if _akasha_label != null:
		_akasha_label.visible = nid == "sumeru"
		if _akasha_label.visible:
			_akasha_label.text = U("battle_akasha_pool")
	_set_style_button(_style_a_btn, _style_skill(st, "a"))
	_set_style_button(_style_b_btn, _style_skill(st, "b"))
	_refresh_payoffs(sheet, st)


## 国情值「可花档位」按钮区（消耗式国情值的唯一出口）。
##
## 【为什么必须复用节点】这个函数被 _refresh 牵着**每帧**跑一遍：AI 每一步、
## 每次日志增长、每帧状态变化都会进来。在里面 new()/queue_free() 按钮的话，
## 一是每帧生成/销毁十几个控件（帧时间抖动），二是玩家刚按下去、还没有抬手
## 的那个按钮会被 free 掉 —— 鼠标松开时目标已经不在，点击直接丢失。
## 所以节点在 _build 里一次建好（PAYOFF_SLOTS 个），这里只改
## text / disabled / visible。
func _refresh_payoffs(sheet: Dictionary, st: Dictionary) -> void:
	if _payoff_grid == null:
		return
	var opts = st.get("payoffs", [])
	if typeof(opts) != TYPE_ARRAY:
		opts = []
	# 不是自己回合（AI 在动 / 已经结束）时，档位键一律灰掉：
	# 花点数是即时结算的动作，让它在对手回合生效会打乱回合制。
	# 用 _refresh 已经算好的 sheet 判，不再额外打一次 snapshot()。
	var allowed: bool = bool(turn_ctl.call("input_allowed", sheet))
	var shown := 0
	for i in range(_payoff_btns.size()):
		var btn: Button = _payoff_btns[i]
		var p = opts[i] if i < opts.size() else null
		if typeof(p) != TYPE_DICTIONARY:
			btn.visible = false
			continue
		var th := int(p.get("threshold", 0))
		var nm := str(p.get("name", ""))
		var times := int(p.get("times", 0))
		var afford := bool(p.get("affordable", false))
		# 文字：名字 + 花费点数；已经花过 N 次的档位在末尾补 ×N。
		# 两个模板都放在 ui_text.json 里 —— 这里的 × 也是文案，不能写死。
		if times > 0:
			btn.text = UiText.tf("battle_nation_payoff_label_times", [nm, th, times])
		else:
			btn.text = UiText.tf("battle_nation_payoff_label", [nm, th])
		btn.disabled = not (afford and allowed)
		# 攒不够时整体压暗一档，让「哪一档现在能花」在一堆灰键里也一眼看得出。
		btn.modulate = Color(1, 1, 1, 1) if afford else Color(0.62, 0.62, 0.62, 1)
		# 悬停要用的数据挂到节点上，_on_payoff_hover 就不必每次再翻快照。
		btn.set_meta("threshold", th)
		btn.set_meta("payoff_name", nm)
		btn.set_meta("payoff_desc", str(p.get("desc", "")))
		btn.set_meta("affordable", afford)
		btn.tooltip_text = str(p.get("desc", ""))
		btn.visible = true
		shown += 1
	_payoff_grid.visible = shown > 0


## 悬停某个档位键 → 把这一档的说明贴到提示行（和 _on_style_hover 同一套写法）。
## 攒不够时给的是「还差点数」而不是干巴巴的禁用 —— 玩家才知道还要攒几下。
func _on_payoff_hover(btn: Button) -> void:
	if btn == null or not btn.has_meta("threshold"):
		return
	var nm := str(btn.get_meta("payoff_name", ""))
	var desc := str(btn.get_meta("payoff_desc", ""))
	var th := int(btn.get_meta("threshold", 0))
	if bool(btn.get_meta("affordable", false)):
		_hint.text = UiText.tf("battle_nation_payoff_hint", [nm, th, desc])
		return
	var cur := 0
	if battle != null:
		var pack = (battle.snapshot().get("nation", {}) as Dictionary).get("player", {})
		if typeof(pack) == TYPE_DICTIONARY:
			cur = int((pack as Dictionary).get("charge", 0))
	_hint.text = UiText.tf("battle_nation_payoff_lack", [nm, th, cur])


## 点档位键 → 花点数（core 的 use_nation_payoff 是唯一出口），然后重画。
##
## 【为什么必须区分三种失败】core 的 use_nation_payoff 在「一个目标都没打到」时
## 会全额退款（点数还原、claimed 回滚）并返回 false —— 典型例子是枫丹的
## 「有罪判决」只有在敌方单位被打上「立案」(unit.marked > 0) 时才成立。
## 这时候若还按「点数不够」去提示，玩家会以为是点数问题；更糟的是若顺手把
## 界面按「已花掉」重画，玩家会看到点数没扣但按钮状态错乱。所以这里按
## 真实原因分三路提示，且失败一律以 battle.snapshot() 为准重画（core 已经
## 把账回滚好了，界面跟着快照走就不会说谎）。
func _on_payoff_pressed(btn: Button) -> void:
	if btn == null or battle == null or not btn.has_meta("threshold"):
		return
	var th := int(btn.get_meta("threshold", 0))
	var nm := str(btn.get_meta("payoff_name", ""))
	if not bool(turn_ctl.call("input_allowed", battle.snapshot())):
		# 出手权在对面时按钮本来就 disabled，这里只是兜底（键盘/程序触发）。
		_say(UiText.tf("battle_nation_payoff_not_turn", [nm]))
		_refresh()
		return
	var before := _fx_state()
	var ok := battle.use_nation_payoff("player", th)
	if not ok:
		# 失败原因只可能是「点数不够」或「没有合法目标」（core 已退款回滚）。
		# 用当前点数判断是哪一种，别把「白打一次」说成「点数不够」。
		# 对局已结束时只说结果面板，不在这里补话（_refresh 会处理）。
		var cur := _nation_charge_now()
		if cur < th:
			_say(UiText.tf("battle_nation_payoff_lack", [nm, th, cur]))
		elif not battle.is_over():
			_say(UiText.tf("battle_nation_payoff_no_target", [nm]))
		_refresh()
		return
	_animate(before, _fx_state())
	var hq_pos: Vector2 = _board_view.call("hq_center", "player_support")
	if hq_pos != Vector2.ZERO and _fx_layer != null:
		_fx_layer.call("skill", _to_fx(hq_pos), UiTheme.ACCENT)
	_say(UiText.tf("battle_nation_payoff_used", [nm, th]))
	_refresh()


## 当前国情点数（提示文案里要显示「现在只有几点」）。
func _nation_charge_now() -> int:
	if battle == null:
		return 0
	var pack = (battle.snapshot().get("nation", {}) as Dictionary).get("player", {})
	if typeof(pack) != TYPE_DICTIONARY:
		return 0
	return int((pack as Dictionary).get("charge", 0))


func _set_style_button(btn: Button, sk: Dictionary) -> void:
	if sk.is_empty():
		btn.visible = false
		return
	btn.visible = true
	var ready := bool(sk.get("ready", false))
	btn.disabled = not ready and not bool(turn_ctl.call("input_allowed", battle.snapshot()))
	btn.text = UiText.tf("battle_nation_style_fmt", [str(sk.get("name", "")),
		int(sk.get("cost", 0))])
	btn.tooltip_text = str(sk.get("desc", ""))
	btn.modulate = Color(1, 1, 1, 1) if ready else Color(0.62, 0.62, 0.62, 1)


func _on_style_hover(btn: Button) -> void:
	if btn == null or battle == null:
		return
	var sheet := battle.snapshot()
	var pack = (sheet.get("nation", {}) as Dictionary).get("player", {})
	var sk := _style_skill(pack if typeof(pack) == TYPE_DICTIONARY else {},
		"a" if btn == _style_a_btn else "b")
	if sk.is_empty():
		return
	if bool(sk.get("ready", false)):
		_hint.text = UiText.tf("skill_hint_text", [str(sk.get("name", "")), str(sk.get("desc", ""))])
	else:
		_hint.text = UiText.tf("skill_not_ready", [str(sk.get("name", "")), int(sk.get("cost", 0))])


func _on_style_a() -> void:
	_try_style("a")


func _on_style_b() -> void:
	_try_style("b")


## 点流派按键：可用就直接发（不需要目标的），需要目标就进入「等你点一个人」。
func _try_style(which: String) -> void:
	if battle == null or not bool(turn_ctl.call("input_allowed", battle.snapshot())):
		return
	var sheet := battle.snapshot()
	var pack = (sheet.get("nation", {}) as Dictionary).get("player", {})
	var sk := _style_skill(pack if typeof(pack) == TYPE_DICTIONARY else {}, which)
	if sk.is_empty():
		return
	var eid := str(sk.get("id", ""))
	if not bool(sk.get("ready", false)):
		_hint.text = UiText.tf("skill_not_ready", [str(sk.get("name", "")), int(sk.get("cost", 0))])
		return
	if bool(sk.get("needs_target", false)):
		_await_style = eid
		_hint.text = UiText.t("skill_pick_target")
		return
	_cast_hq_skill(eid, null)


## 等待点目标的流派技能：在 _on_unit_clicked 开头先问一句。
## 返回 true 表示这次点击已经被流派技能吃掉了，不要再走选中/攻击逻辑。
func _consume_await_style(u: Unit) -> bool:
	if _await_style == "":
		return false
	var eid := _await_style
	_await_style = ""
	if u == null:
		_refresh()
		return true
	var e := battle.effect_engine.get_effect(eid)
	var scope := str(e.get("scope", ""))
	if scope == "enemy_unit" and u.owner != "enemy":
		_hint.text = UiText.t("skill_pick_target")
		return true
	if scope != "enemy_unit" and u.owner != "player":
		_hint.text = UiText.t("skill_pick_target")
		return true
	_cast_hq_skill(eid, u)
	return true


func _cast_hq_skill(effect_id: String, target: Unit = null) -> void:
	var before := _fx_state()
	var ok := battle.use_hq_active("player", effect_id, target)
	if ok:
		_animate(before, _fx_state(), target)
		var hq_pos: Vector2 = _board_view.call("hq_center", "player_support")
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

func _play(card: Card, target: Unit, at_pos: int = -1) -> void:
	if card == null:
		return
	_pin_card(null)   # 牌已经出去了，牌效预览随之收起
	var before := _fx_state()
	if card.type == "unit":
		battle.play_card(card, battle.player, at_pos)
	else:
		battle.play_card(card, target)
	_animate(before, _fx_state(), target)
	AudioBus.instance().play("card_play")
	# 【A6 特色指令特效】指令卡不再只是「左侧竖一张牌 + 数字飘一下」。
	# 按「元素 + 作用范围」挑一个战场级大特效：全屏轰炸 / 陨石 / 雷暴 / 潮涌 /
	# 地震 / 暴雪 / 通用爆闪。地毯式轰炸是用户点名要的（7 架机影 + 10 颗炸弹）。
	if card.type == "order" or card.type == "counter":
		_play_order_fx(card, target)
	# 指向性部署第二段：若 core 留下待选目标，进入「点目标」状态，画箭头等点击。
	if battle.has_pending_deploy():
		# 没有合法目标（敌方空场）时不能卡在等待态：立刻用自动目标结算。
		if (battle.pending_deploy_targets() as Array).is_empty():
			battle.cancel_pending_deploy()
			_refresh()
			return
		_deploy_pending = true
		_drag_kind = "deploy_target"
		var n := _deploy_target_n()
		board_ctl.call("begin_deploy_targets", n)
		# 【必须先把新单位排进 board_view 再取坐标】
		# unit_center() 查的是 board_view 内部的显示顺序表，只有 refresh() 之后
		# 才有这个单位；早一步取会拿到 Vector2.ZERO，箭头就不会 begin ——
		# 用户报的「指向性部署看不到红色箭头，但效果能打出」正是这个。
		_refresh()
		var src_pos := _deploy_arrow_src()
		# 单目标沿用老文案（老行为一个字不改）；多目标才换成「第 i/N 个」。
		if n > 1:
			_target_hint = _multi_hint(_deploy_effect_name(1), 1, n)
			# 手势说明走 tooltip / 战报，**绝不走 _say**：
			# _say 是 2.6 秒的短反馈，会把「正在指定：X（1/3）」这条常驻提示顶掉，
			# 而用户明确要求「每次指定应当提示本次生效的是哪个指向特效」。
			_gesture_tip("multi_target_hover_tip")
		else:
			_target_hint = U("deploy_pick_target") % _deploy_effect_name(1)
		# 【悬停即画】部署是「先松手落桌、再挑目标」，所以此刻根本没有按下状态：
		# 箭头只能进入悬停模式，由 _process 每帧按鼠标位置重画。
		_enter_hover_mode(src_pos)
		_refresh()
		return
	# 【钳击】部署出来的单位带 pincer 词条 → core 挂起一个「待指定搭档」。
	# 与上面同理：没有可选的搭档就立刻收摊，不能把玩家卡在等待态。
	if battle.has_method("pincer_needs_target") and bool(battle.call("pincer_needs_target", "player")):
		var cands: Array = battle.call("pincer_targets", "player")
		if cands.is_empty():
			battle.call("cancel_pincer")
			_refresh()
			return
		_pincer_pending = true
		_drag_kind = "pincer_target"
		_refresh()
		var p_src := _deploy_arrow_src()
		_target_hint = U("pincer_pick_target")
		_gesture_tip("multi_target_hover_tip")
		_enter_hover_mode(p_src)
		return
	_refresh()


## 指令卡的战场级特效。矩形取「敌方三条阵线的包围盒」（AOE）或目标单位所在格。
func _play_order_fx(card: Card, target: Unit) -> void:
	if _fx_layer == null or card == null:
		return
	var kind := _order_fx_kind(card)
	if kind == "":
		return
	var col: Color = UiTheme.element_color(str(card.element))
	var rect := Rect2()
	# 先看这条指令是不是打全场的（scope 里有 all_enemy / all_friendly）
	var eng := EffectEngine.new()
	eng.load_from_file()
	var aoe := false
	for aid in card.abilities:
		var e: Dictionary = eng.get_effect(str(aid))
		if str(e.get("scope", "")) in ["all_enemy", "all_friendly"]:
			aoe = true
			break
	if aoe:
		var sheet := battle.snapshot()
		var lines: Dictionary = sheet.get("lines", {})
		var minp := Vector2(1e9, 1e9)
		var maxp := Vector2(-1e9, -1e9)
		for line in _layout_lines():
			for u in _units_of_line(lines, str(line)):
				if u == null or u.is_hq:
					continue
				var p: Vector2 = _unit_fx_pos(u, {"sheet": sheet, "lines": lines})
				if p == Vector2.ZERO:
					continue
				minp = Vector2(minf(minp.x, p.x), minf(minp.y, p.y))
				maxp = Vector2(maxf(maxp.x, p.x), maxf(maxp.y, p.y))
		if minp.x < 1e8:
			rect = Rect2(minp - Vector2(70, 60), (maxp - minp) + Vector2(140, 120))
	if rect.size.x < 4.0 and target != null:
		var tp: Vector2 = _unit_fx_pos(target, _fx_state())
		if tp != Vector2.ZERO:
			rect = Rect2(tp - Vector2(90, 70), Vector2(180, 140))
	_fx_layer.call("order_fx", _to_fx_rect(rect), kind, col)


## 指令 → 战场特效形态。判定顺序：名字点名（轰炸）> 元素 > 通用。
##
## 【为什么带国家前缀】用户要求「特效要有国家特色」，而 fx_layer 的 6 种 order 形态
## 是按元素分的（火=陨石、雷=雷暴…），同一个元素在七国长得一模一样。
## 现在返回 "<nation>:<shape>"：shape 决定「放什么动作」，nation 决定「用哪国的形状语言」。
## fx_layer.order_fx() 会先剥掉冒号前半段、按 shape 挑动作，再用 nation 换形状。
## nation 为空（无国籍卡）/ 不在七国内时退回纯 shape，行为和以前完全一样。
const ORDER_NATIONS := ["mondstadt", "liyue", "inazuma", "sumeru", "fontaine", "natlan", "snezhnaya"]


func _order_fx_kind(card: Card) -> String:
	var shape := "generic"
	# 【为什么不再按卡名 contains「轰炸/地毯」判定】
	# 那是一条中文字符串字面量，`tools/ui_check.ps1` [3] 会判红（UI 里不许硬编码中文），
	# 而且它只认得卡名带这两个词的卡 —— 数据里其实**一张都没有**
	# （"轰炸机"是单位卡 bomber，不是指令）。真正该触发地毯式轰炸的是
	# **「对所有敌方单位造成伤害」这一类**：数据里 9 张（o003 / o062 / ao112 / ao204 /
	# ao210 / nx08 / nx15 / nx23 / nx28）。改成读数值判据，既过 lint 又覆盖全部 9 张。
	if _is_all_enemy_damage(card):
		shape = "carpet_bomb"
	else:
		match str(card.element):
			"fire":
				shape = "meteor"
			"lightning":
				shape = "storm"
			"water":
				shape = "tide"
			"geo":
				shape = "quake"
			"ice":
				shape = "blizzard"
			"wind", "dendro":
				shape = "storm"
	var nat := str(card.nation)
	if ORDER_NATIONS.has(nat):
		return nat + ":" + shape
	return shape


## 这张指令卡是不是「地毯式轰炸」型（对所有敌方单位造成伤害）。
## 判据：卡片挂的效果里有一条 scope == "all_enemy" 且 kind 属于伤害类。
## 这样新加同类卡不用改代码，也不会因为卡名没含特定词而漏掉。
func _is_all_enemy_damage(card: Card) -> bool:
	if card == null or battle == null:
		return false
	for aid in card.abilities:
		var e: Dictionary = battle.effect_engine.get_effect(str(aid))
		if e.is_empty():
			continue
		var sc := str(e.get("scope", ""))
		var kd := str(e.get("kind", ""))
		if (sc == "all_enemy" or sc == "all_units_enemy") \
				and kd in ["damage", "special_damage", "chain"]:
			return true
	# card.effect 是「新卡池统一走特效引擎」的入口，老卡可能只写 kind/power
	if card.effect != "":
		var e2: Dictionary = battle.effect_engine.get_effect(card.effect)
		if str(e2.get("scope", "")) in ["all_enemy", "all_units_enemy"] \
				and str(e2.get("kind", "")) in ["damage", "special_damage", "chain"]:
			return true
	return false


func _layout_lines() -> Array:
	return ["enemy_support", "front", "player_support"]


func _units_of_line(lines: Dictionary, line: String) -> Array:
	var out: Array = []
	for u in (lines.get(line, []) as Array):
		if u is Unit:
			out.append(u)
	return out


func _to_fx_rect(r: Rect2) -> Rect2:
	if _fx_layer == null:
		return r
	return Rect2(r.position - _fx_layer.global_position, r.size)


func _move(u: Unit, line: String, index: int) -> void:
	if u == null:
		return
	var before := _fx_state()
	# 起点用「当前已渲染」的位置（这时 board_view 还没刷新，取到的就是旧位置）。
	var from: Vector2 = _board_view.call("unit_center", u, (before.get("lines", {}) as Dictionary))
	battle.move_unit(u, line, index)
	var after := _fx_state()
	_animate(before, after, u)
	# 【bug 修复 · 移动没有拖尾】
	# 这里原来用 unit_center(u, after.lines) —— 但 unit_center 读的是 board_view._order，
	# 而 _refresh() 是在本函数返回之后才调用的。所以那一刻 _order 还是旧的，
	# 取回来的 to 与 from 是同一个点 → move_trail 里 `ln < 4.0` 直接 return，
	# 玩家看到的就是「单位瞬移，没有移动动画」。
	# 改用 unit_center_sheet(after.sheet, u)：它按快照的 order 表 + 纯布局公式算，
	# 不依赖 board_view 是否已刷新（部署特效那边早就改成同一套了）。
	var to: Vector2 = _board_view.call("unit_center_sheet",
		(after.get("sheet", {}) as Dictionary), u)
	if from != Vector2.ZERO and to != Vector2.ZERO:
		_fx_layer.call("move_trail", _to_fx(from), _to_fx(to))


func _attack(a: Unit, t: Unit) -> void:
	if a == null or t == null:
		return
	var before := _fx_state()
	var from: Vector2 = _board_view.call("unit_center", a, (before.get("lines", {}) as Dictionary))
	var to: Vector2 = _board_view.call("unit_center", t, (before.get("lines", {}) as Dictionary))
	battle.attack_unit(a, t)
	_animate(before, _fx_state(), t)
	if from != Vector2.ZERO and to != Vector2.ZERO:
		var col: Color = UiTheme.element_color(str(a.element))
		var style := _attack_style_of(a)
		var caster: String = str(a.id)
		# 【A5 攻击特效】先播「按兵种决定的通用攻击形态」
		# （步兵斩击 / 坦克炮击 / 炮兵重击 / 战斗机突刺 / 轰炸机投弹 / 法师法术），
		# 再叠一层「角色专属彩蛋」（只有 g027/g039/a051/a011/g026/g005/g024 七张有）。
		# 之前所有攻击都是同一个白色 slash，看不出是谁在打、用什么打。
		_fx_layer.call("attack_style", _to_fx(from), _to_fx(to), style, col, caster)
		var dir: Vector2 = to - from
		_fx_layer.call("attack_signature", _to_fx(to), dir, caster, col)
		# 【音效也跟着「怎么打」分家】
		# 原来所有攻击都只播 damage（= 挨打的声音），玩家听到的永远是「被打」，
		# 听不出是谁在用什么打。刀刃类用 attack_slash（清脆划切），
		# 钝器/炮弹/法术/突刺用 attack_hit（闷重命中）。两个 wav 早就躺在
		# assets/audio 里，却一直没有调用点 —— 这就是它们「存在但没声音」的原因。
		AudioBus.instance().play("attack_slash" if style == "slash" else "attack_hit")


## 这个单位攻击时该用哪种形态。判定优先级：角色专属 > 兵种。
## 返回值必须是 fx_layer.attack_style 认的 7 种之一，未知回落 slash。
func _attack_style_of(u: Unit) -> String:
	if u == null:
		return "slash"
	# 角色彩蛋已经在 attack_signature 里单独播，这里的形态只看「用什么武器打」。
	match str(u.unit_class):
		"tank":
			return "blunt"      # 炮弹/车体撞击：闷重
		"artillery":
			return "blunt"      # 炮击
		"bomber":
			return "blunt"
		"fighter":
			return "thrust"     # 机炮/俯冲：细长直线
	var el := str(u.element)
	match el:
		"fire", "water", "lightning", "ice", "wind", "geo", "dendro":
			# 有元素 = 用神之眼施法打，不是拿剑砍
			return "magic"
	return "slash"


## 棋盘坐标（全局）→ 演出层坐标。
func _to_fx(p: Vector2) -> Vector2:
	if _fx_layer == null:
		return p
	return p - _fx_layer.global_position


## 两份快照对账，把「血量掉了多少 / 谁死了 / 谁新上场 / 触发了什么反应」变成动画。
## 全部按 sheet 里的数据算，不读任何 core 内部状态。
## 某单位的国家 id（从 snapshot 的 nation 包反查）。
## snapshot["nation"] = {"player": {...}, "enemy": {...}}；包里是牌组主国，不是单位字段 ——
## 但部署动画按「谁部署的」分组就够用：玩家侧用玩家主国，敌方侧用敌方主国。
func _nation_of(u: Unit) -> String:
	if u == null:
		return ""
	var sheet: Dictionary = battle.snapshot() if battle != null else {}
	var np = sheet.get("nation", {})
	if typeof(np) != TYPE_DICTIONARY:
		return ""
	var side = "player" if u.owner == "player" else "enemy"
	var d = (np as Dictionary).get(side, {})
	if typeof(d) != TYPE_DICTIONARY:
		return ""
	return str((d as Dictionary).get("id", ""))


func _animate(before: Dictionary, after: Dictionary, focus: Unit = null) -> void:
	if _fx_layer == null or not bool(fx.call("is_enabled")):
		return
	var bl: Dictionary = before.get("lines", {})
	var al: Dictionary = after.get("lines", {})
	var bhp: Dictionary = before.get("hp", {})
	var bsh: Dictionary = before.get("shield", {})
	var ahp: Dictionary = after.get("hp", {})
	var ash: Dictionary = after.get("shield", {})
	var batk: Dictionary = before.get("attack", {})
	var aatk: Dictionary = after.get("attack", {})
	var baura: Dictionary = before.get("aura", {})
	var aaura: Dictionary = after.get("aura", {})

	# ---- 按「单位身份」对账，不按格子下标。
	# 战线现在是居中排布、没有固定格子，用坐落下标取坐标会把数字飘到错的地方。
	var before_units: Array = _units_in(bl)
	var after_units: Array = _units_in(al)

	for au in after_units:
		var pos: Vector2 = _unit_fx_pos(au, after)
		if not before_units.has(au):
			# 新上场的单位：从手牌区飞过来；按国家给专属部署动画
			# （fx_layer.deploy_nation 里未知国家走通用落点，不会崩）。
			if not au.is_hq:
				var nid: String = str(_nation_of(au))
				# KARDS 手感：先「卡由大变小落到桌上」，落定后再放国家特效。
				# 两段是串行演出（用户 m32923：「先落地再释放特效」），
				# CARD_LAND_TIME 必须与 fx_layer.card_drop 的下落时长一致。
				_fx_layer.call("card_drop", pos, UiTheme.element_color(str(au.element)))
				if nid != "":
					_fx_layer.call("deploy_nation", Vector2(640, 700), pos, nid,
						UiTheme.element_color(str(au.element)), CARD_LAND_TIME)
					AudioBus.instance().play("deploy")
			continue
		var dhp: int = int(bhp.get(au, ahp.get(au, 0))) - int(ahp.get(au, 0))
		if dhp > 0:
			_fx_layer.call("damage", pos, dhp)
			AudioBus.instance().play("damage")
			if au.is_hq:
				# 总部挨打要更重：damage 之外再叠一记 hq_hit（两条不同音色，
				# 玩家能从声音分辨「掉的是单位还是总部」）。
				AudioBus.instance().play("hq_hit")
		elif dhp < 0:
			# 回血 / 上限提升也要飘绿字（原来只处理掉血，治疗完全没提示）
			_fx_layer.call("heal", pos, -dhp)
			AudioBus.instance().play("heal")
		var dsh: int = int(ash.get(au, 0)) - int(bsh.get(au, 0))
		if dsh > 0:
			_fx_layer.call("shield", pos, dsh)
			AudioBus.instance().play("shield")
		elif dsh < 0:
			# 护盾被打破：飘灰蓝字，不叫「伤害」（那部分不是掉血）
			_fx_layer.call("shield_break", pos, -dsh)
			AudioBus.instance().play("shield_break")
		# KARDS 数字颜色规范：降低 = 红，升高 = 绿（用户 m32575）。
		# 血量：dhp>0 是掉血 → 红；攻击：batk>aatk 是被削 → 红，aatk>batk 是 buff → 绿。
		var datk: int = int(aatk.get(au, batk.get(au, 0))) - int(batk.get(au, 0))
		if datk != 0:
			_fx_layer.call("stat_change", pos, datk)
		# ---- 元素附着：新出现了一层附着 → 该元素色的「吸附脉冲」+ 一圈元素碎屑。
		# 【为什么需要】附着是纯状态变化，血量/护盾/攻击都不动，前面所有对账分支
		# 全都命中不了 —— 之前玩家打完一张挂元素的牌，场上单位毫无反应，
		# 只有卡面下方凭空多出一个小图标（用户 m34445「元素机制看不出发生什么」）。
		# 同一回合叠第二层同元素（量增加但元素集合不变）不重播，避免刷屏；
		# 真正的「反应」由下面独立的分支播（reaction 名 + 爆炸）。
		var prev_els: Array = baura.get(au, [])
		for el in (aaura.get(au, []) as Array):
			if prev_els.has(el):
				continue
			var ec: Color = UiTheme.element_color(str(el))
			_fx_layer.call("attach", pos, ec)
			# 元素碎屑（fx_layer.element_burst）顺手有了真实调用点：
			# 附着那一下要「有东西飞出来」，单一个光环读起来太素。
			_fx_layer.call("element_burst", pos, str(el), 8)
		if not (aaura.get(au, []) as Array).is_empty() \
			and (baura.get(au, []) as Array).is_empty():
			AudioBus.instance().play("shield")

	# ---- 阵亡：旧快照里有、新快照里没有
	for bu in before_units:
		if bu.is_hq or after_units.has(bu):
			continue
		var p2: Vector2 = _unit_fx_pos(bu, before)
		_fx_layer.call("death", p2)
		AudioBus.instance().play("death")

	# ---- 抽牌：手牌张数变多 → 从牌库位置飞一张卡到手牌区。
	# 放在「反应」之前，因为下面 new_lines 为空时会 return，抽牌不该被那条早退吃掉。
	var bhand: int = int(before.get("hand_n", -1))
	var ahand: int = int(after.get("hand_n", -1))
	if bhand >= 0 and ahand > bhand:
		var got := ahand - bhand
		var from_p := Vector2(1150, 44)
		if _deck_label != null and is_instance_valid(_deck_label):
			from_p = _deck_label.global_position + _deck_label.size * 0.5
		var to_p := Vector2(640, HAND_Y + 70.0)
		# 一次抽多张就横着摊开几个落点，避免所有卡影叠在同一个像素上。
		for k in range(mini(got, 5)):
			var off := float(k) * 54.0 - float(mini(got, 5) - 1) * 27.0
			_fx_layer.call("card_draw", _to_fx(from_p),
				_to_fx(to_p + Vector2(off, 0)), UiTheme.ACCENT)
		AudioBus.instance().play("card_play")

	# ---- 反应：日志增量里找 reaction 名字（名字来自数据表，不写死）
	var new_lines: Array = []
	var all_lines: Array = after.get("log_lines", [])
	var old_n: int = (before.get("log_lines", []) as Array).size()
	for i in range(old_n, all_lines.size()):
		new_lines.append(str(all_lines[i]))
	if new_lines.is_empty():
		return
	var react_name: String = _reaction_name_in(new_lines)
	if react_name != "":
		var p3: Vector2 = Vector2(640, 400)
		if focus != null:
			var fp: Vector2 = _unit_fx_pos(focus, after)
			if fp != Vector2.ZERO:
				p3 = fp
		_fx_layer.call("reaction", p3, react_name, Color(1.0, 0.80, 0.36))
		AudioBus.instance().play("reaction")


## 这一批新日志里有没有出现某个反应名？（名字表从 data 读，不写死在界面里）
func _reaction_name_in(lines: Array) -> String:
	for key in _reaction_names.keys():
		for l in lines:
			if str(l).contains(str(key)):
				return str(_reaction_names[key])
	return ""


## 演出用的「值快照」：snapshot() 里的 Unit 是活的（board.unit_at 直接返回对象），
## 两帧之间同一个对象读到的 hp 已经变了，所以这里必须把数值抄出来。
func _fx_state() -> Dictionary:
	var sheet := battle.snapshot()
	var hp: Dictionary = {}
	var sh: Dictionary = {}
	var atk: Dictionary = {}
	var aura: Dictionary = {}
	var lines: Dictionary = sheet.get("lines", {})
	for line in lines.keys():
		var arr: Array = lines[line]
		for x in arr:
			if x is Unit:
				hp[x] = int((x as Unit).hp)
				sh[x] = int((x as Unit).shield)
				# 元素附着也进快照：附着是「新加了一层元素」这种状态变化，
				# 和血量/护盾无关，光靠数值对账抓不到 —— 不抄它附着就完全没有演出。
				var els: Array = []
				for a in (x as Unit).auras:
					var el := str(a.get("element", ""))
					if el != "" and el != "none":
						els.append(el)
				aura[x] = els
				# KARDS：攻击力变化也要飘字（buff 绿 / debuff 红）。
				# 必须用 stat_of 的实际值，不能用 u.attack —— 否则卡面写着的数
				# 和飘出来的差值不是同一个坐标系（用户报的「攻击力显示和实际不符」）。
				atk[x] = _stat_attack_of(x as Unit)
	return {
		"lines": lines,
		"hp": hp,
		"shield": sh,
		"attack": atk,
		"aura": aura,
		# 【抽牌动画需要】手牌张数也抄进快照：两张快照一比就知道「这一批多抽了几张」。
		# 单位/血量对账抓不到「手牌变化」，所以之前抽牌完全没有演出 ——
		# 玩家看到的就是「牌库数字跳了一下，手里凭空多一张牌」。
		"hand_n": (sheet.get("hand", []) as Array).size(),
		"log_lines": (sheet.get("log_lines", []) as Array).duplicate(),
		# 整份 sheet 也带上：_animate 需要 order 表来算「单位将会出现在哪」
		# （unit_center_sheet 不依赖 board_view 是否已 refresh）。
		"sheet": sheet,
	}


## 快照里所有非空单位（展平三条线）。
func _units_in(lines: Dictionary) -> Array:
	var out: Array = []
	for line in lines.keys():
		var arr: Array = lines[line]
		for x in arr:
			if x is Unit:
				out.append(x)
	return out


## 单位在演出层坐标系里的中心；取不到就退回棋盘中心（宁可能偏，也不要不显示）。
## 单位此刻的**实际攻击力**（含 buff / 光环 / 常态特效 / 国家加成）。
## board_view 通过注入的 Callable 调它来显示数值 —— 显示与结算必须同源。
func _stat_attack_of(u: Unit) -> int:
	if battle == null or u == null:
		return 0
	return int(battle.stat_of(u, "attack"))


func _mouse_global() -> Vector2:
	return get_global_mouse_position() if is_inside_tree() else Vector2(640, 400)


## 单位在特效层坐标系里的位置。
## 参数可以是 lines（旧调用）或整份 fx_state（新调用）：传 fx_state 时优先走
## `unit_center_sheet` —— 它用快照的 order 表算，不要求 board_view 已经 refresh 过。
## 【为什么必须这样】_animate() 是在 _refresh() 之前调的，新单位还没进 board_view 的
## _order，旧路径只能返回 ZERO 再兜底成 (640,400) —— 那是我方支援线（总部行）的正中，
## 于是「所有部署特效都炸在我方总部上」。用户 m34445 报的就是这个。
func _unit_fx_pos(u: Unit, lines: Variant) -> Vector2:
	var sheet: Dictionary = {}
	var ln: Dictionary = {}
	if lines is Dictionary:
		var d: Dictionary = lines
		if d.has("lines") and d.has("sheet"):
			sheet = d.get("sheet", {})
			ln = d.get("lines", {})
		else:
			ln = d
	var p := Vector2.ZERO
	if not sheet.is_empty():
		p = _board_view.call("unit_center_sheet", sheet, u)
	if p == Vector2.ZERO:
		p = _board_view.call("unit_center", u, ln)
	if p == Vector2.ZERO:
		return Vector2(640, 400)
	return _to_fx(p)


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


# ================================================================ 多目标指向（悬停 + 点击）
#
# 两种手势、一个箭头：
#   · 指令卡**第 1 个**目标：按住拖动就开始画（drag_layer.begin），松手选定
#   · 部署 / 指令**第 2 个起**：松手之后卡已落桌，鼠标一动就画（begin_hover），
#     左键点一下选定
# 差别只在「谁在驱动 update_to()」：前者是 drag_moved 信号，后者是 _process 轮询。
# 箭头层本身只有 begin / begin_hover / update_to / end 四个入口，长得一模一样。

## 这次部署要指定几个目标。>0 用外部的，==0 表示自动推。
func _deploy_target_n() -> int:
	if deploy_target_count > 0:
		return deploy_target_count
	# 只有「指向某个单位」的特效才需要玩家点；damage(all_enemy) 之类不要。
	# 复用 _deploy_effect_scopes()，两处判据不许出现第二份（会漂移）。
	return maxi(1, _deploy_effect_scopes().size())


## 这次指令要指定几个目标（外部传入，默认 1）。
func _order_target_n() -> int:
	return maxi(1, order_target_count)


## 外部（AI / 教程 / 将来的 core）设置本局的部署目标个数。
## 传 0 = 按 core 的 pending_deploy.effects 自动推。
func set_deploy_target_count(n: int) -> void:
	deploy_target_count = n


func set_order_target_count(n: int) -> void:
	order_target_count = maxi(1, n)


## 箭头起点：刚部署的那个单位的中心（拿不到就退回屏幕中央）。
## 注意必须在 _refresh() 之后取 —— unit_center() 查的是 board_view 的显示序列表。
func _deploy_arrow_src() -> Vector2:
	if battle == null or not battle.has_pending_deploy():
		return Vector2(640.0, 400.0)
	var src: Unit = (battle.pending_deploy as Dictionary).get("unit")
	if src == null:
		return Vector2(640.0, 400.0)
	var p: Vector2 = _board_view.call("unit_center", src,
		(battle.snapshot().get("lines", {}) as Dictionary))
	return p if p != Vector2.ZERO else Vector2(640.0, 400.0)


## 部署这一轮该点的目标（第几个 = deploy_got.size()）。
##
## 【为什么不能只用 core 的 pending_deploy_targets()】
## 它只按 `effects[0]` 的 scope 算（见 battle.gd 的注释），而真实数据里有 8 张单位
## 的两条部署特效 scope 不同（例如 a021「冰萤附身」是友军、「霜封」是敌军）。
## 拿 effects[0] 的集合去点第 2 个目标，玩家会看到「敌军永远灰箭头」。
## 所以每一轮按「这一轮那条特效」的 scope 重新算 —— 用的是本文件已有的
## _scope_ok()，和 core 的 legal_targets 是同一套判据，没有新造规则。
func _deploy_effect_scopes() -> Array:
	var out: Array = []
	if battle == null or not battle.has_pending_deploy():
		return out
	for e in ((battle.pending_deploy as Dictionary).get("effects", []) as Array):
		if typeof(e) != TYPE_DICTIONARY:
			continue
		var sc := str((e as Dictionary).get("scope", ""))
		if sc in ["enemy_unit", "friendly_unit", "ally_unit"]:
			out.append(e)
	return out


## 当前轮次（deploy_got.size() 起）对应的那条特效；越界返回 {}。
func _deploy_current_effect() -> Dictionary:
	var effs := _deploy_effect_scopes()
	var i: int = int((board_ctl.get("deploy_got") as Array).size())
	if i < 0 or i >= effs.size():
		return {}
	return effs[i]


## 部署的合法目标集合：按当前这条特效的 scope 算，再扣掉已经选过的。
func _deploy_legal_targets() -> Array:
	var out: Array = []
	if battle == null or not battle.has_pending_deploy():
		return out
	var e := _deploy_current_effect()
	if e.is_empty():
		return out
	var src: Unit = (battle.pending_deploy as Dictionary).get("unit")
	if src == null:
		return out
	var scope := str(e.get("scope", ""))
	var want_enemy := scope == "enemy_unit"
	var got: Array = board_ctl.get("deploy_got")
	for u in battle.units_on_board("enemy" if want_enemy else "player"):
		if u == null or u.hp <= 0 or u.is_hq:
			continue
		if got.has(u):
			continue
		if not _scope_ok(scope, u, str(src.owner), e):
			continue
		out.append(u)
	return out


## 指令多目标还剩哪些合法目标（core 的 legal_targets 减去已选的）。
func _multi_legal_targets() -> Array:
	var out: Array = []
	if _multi_card == null or battle == null:
		return out
	var sheet := _sheet_with_targets(battle.snapshot())
	var all_t: Array = play_ctl.call("highlight", sheet)
	var got: Array = play_ctl.call("targets_collected")
	for u in all_t:
		if not got.has(u):
			out.append(u)
	return out


## 进入悬停模式：箭头立刻出现，终点由 _hover_poll() 每帧喂。
func _enter_hover_mode(src: Vector2) -> void:
	if _drag_layer == null:
		return
	_hover_src = src
	_drag_layer.call("begin_hover", src)
	_drag_layer.visible = true


## 每帧按鼠标位置重画箭头（只在「等目标」的两种状态下工作）。
func _hover_poll() -> void:
	if _drag_layer == null or _board_view == null:
		return
	if not _deploy_pending and _multi_card == null and not _pincer_pending:
		return
	if not bool(_drag_layer.call("is_active")):
		return
	var gp := _mouse_global()
	var hit: Dictionary = _board_view.call("pick_at", gp)
	var t = hit.get("unit")
	var target: Unit = t if t is Unit else null
	# 钳击等搭档时，合法集合是 core 给的 pincer_targets
	var legal: Array = []
	if _pincer_pending:
		legal = battle.call("pincer_targets", "player")
	elif _deploy_pending:
		legal = _deploy_legal_targets()
	else:
		legal = _multi_legal_targets()
	_drag_layer.call("update_to", gp, target != null and legal.has(target))
	# 悬浮伤害预览（A7）复用同一条鼠标位置，玩家能边挑边看要掉多少血。
	_update_damage_preview(gp)


## 手势说明：挂到提示行的 tooltip 上（鼠标停一下就能看到），不进 _hint.text。
## 讲清「这一次该按住还是该悬停」，但不抢「正在指定：X（i/N）」这条常驻提示的位置。
func _gesture_tip(key: String) -> void:
	if _hint == null:
		return
	_hint.tooltip_text = U(key)


## 部署多目标收摊（凑齐 / 下一轮没得选两种情况共用）。
func _finish_deploy_multi(last_target) -> void:
	if battle == null:
		return
	var before := _fx_state()
	var collected: Array = board_ctl.get("deploy_got")
	if collected.is_empty() and last_target is Unit:
		collected = [last_target]
	var ok: bool = false
	if battle.has_method("resolve_deploy_targets"):
		ok = bool(battle.call("resolve_deploy_targets", collected))
	elif not collected.is_empty():
		ok = battle.resolve_deploy_target(collected[0])
	_deploy_pending = false
	_drag_kind = ""
	_target_hint = ""
	if _hint != null:
		_hint.tooltip_text = ""
	board_ctl.call("clear_deploy_targets")
	if _drag_layer != null:
		_drag_layer.call("end")
		_drag_layer.visible = false
	if not ok:
		# core 拒了（多目标目前只认 effects[0] 的 scope，见上面的缺口说明）：
		# 必须让它把 pending 落定，否则 core 里永远留着一份 pending_deploy，
		# 之后任何一次拖拽都会被「还有待选目标」的判断搅乱。
		battle.cancel_pending_deploy()
	_animate(before, _fx_state(), last_target if last_target is Unit else null)
	_refresh()
	if not ok:
		_say(U("deploy_invalid_target"))


## 指令多目标：收下一个目标（左键点击）。
func _collect_multi_target(target: Unit) -> void:
	var card := _multi_card
	if card == null or battle == null:
		_clear_multi()
		return
	var sheet := _sheet_with_targets(battle.snapshot())
	var r: Dictionary = play_ctl.call("accept_target", sheet, target)
	var act := str(r.get("action", "none"))
	if act == "none":
		_say(U("deploy_invalid_target"))
		_refresh()
		return
	if act == "target_collected":
		var idx := int(r.get("index", 1))
		var total := int(r.get("total", 1))
		# 【别把人晾在灰箭头上】收下一个之后若场上已经没有合法目标（例如这张指令
		# 只认总部，而总部唯一），再继续等下去箭头永远是灰的、点哪都不生效。
		# 这时按已收到的目标收摊（core 目前只吃单目标，见 _play 的注释）。
		if _multi_legal_targets().is_empty():
			var got: Array = play_ctl.call("targets_collected")
			var first: Unit = null
			if not got.is_empty() and got[0] is Unit:
				first = got[0]
			_clear_multi()
			if first != null:
				_play(card, first)
				play_ctl.call("notify_played")
				hand_ctl.call("clear_selection")
			_refresh()
			return
		_target_hint = _multi_hint(_order_effect_name(card, idx + 1), idx + 1, total)
		_say_text = ""
		_enter_hover_mode(_hover_src if _hover_src != Vector2.ZERO else _drag_layer.call("from_point"))
		_refresh()
		return
	# 凑齐了：才真正出牌（core 侧同样只有单目标接口，见 _play 的注释）。
	var targets: Array = r.get("targets", [])
	var first: Unit = target
	if not targets.is_empty() and targets[0] is Unit:
		first = targets[0]
	_clear_multi()
	_play(card, first)
	play_ctl.call("notify_played")
	hand_ctl.call("clear_selection")
	_refresh()


## 收尾：清掉「指令多目标」的全部中间态（不动 core，因为还没出牌）。
func _clear_multi() -> void:
	_multi_card = null
	_target_hint = ""
	if _hint != null:
		_hint.tooltip_text = ""
	if _drag_kind == "order_target":
		_drag_kind = ""
		_drag_card = null
	if _drag_layer != null:
		_drag_layer.call("end")
		_drag_layer.visible = false
	play_ctl.call("cancel")


## 放弃当前的目标指定（玩家去拖别的牌 / 拖场上单位、或点空白）。
##
## 【为什么要放弃而不是「一律不接」】等待目标期间如果把手势全部吞掉，玩家就
## 被锁在「只能点目标」这一种操作里：想反悔、想先做别的，都没有出口
## （tools/drag_check.gd 的 [7] 就是这么红的：上一步的指向性部署还没选完，
## 后面每一次拖动都被挡）。这里改成「另起一个手势 = 放弃这次指定」，
## 与拖回手牌取消的口径一致，并且会明确告诉玩家。
func _abort_targeting(notice_key: String = "") -> void:
	var had: bool = _deploy_pending or _multi_card != null or _pincer_pending
	_deploy_pending = false
	if _pincer_pending:
		_pincer_pending = false
		if battle != null and battle.has_method("cancel_pincer"):
			battle.call("cancel_pincer")
	if _multi_card != null or _drag_kind == "order_target":
		_clear_multi()
	else:
		board_ctl.call("clear_deploy_targets")
		if battle != null and battle.has_pending_deploy():
			battle.cancel_pending_deploy()
	_multi_card = null
	_target_hint = ""
	if _hint != null:
		_hint.tooltip_text = ""
	if _drag_layer != null:
		_drag_layer.call("end")
		_drag_layer.visible = false
	if _drag_kind == "deploy_target":
		_drag_kind = ""
	if had and notice_key != "":
		_say(U(notice_key))


## 【钳击】玩家点了一个候选搭档。
## 合法就建链并收摊；不合法（点错了不是候选的单位）就只提示一句、
## 保持等待态 —— 点错不应该把整个钳击机会没掉。
func _resolve_pincer_pick(u: Unit) -> void:
	if battle == null or u == null:
		return
	var cands: Array = battle.call("pincer_targets", "player")
	if not cands.has(u):
		_say(U("pincer_invalid_target"))
		_refresh()
		return
	var pu = battle.call("pincer_pending_unit", "player")
	var ok: bool = false
	if pu != null and battle.has_method("set_pincer_partner_unit"):
		ok = bool(battle.call("set_pincer_partner_unit", pu, u))
	if not ok:
		_say(U("pincer_invalid_target"))
		_refresh()
		return
	_pincer_pending = false
	_drag_kind = ""
	_target_hint = ""
	if _hint != null:
		_hint.tooltip_text = ""
	if _drag_layer != null:
		_drag_layer.call("end")
		_drag_layer.visible = false
	_say(U("pincer_linked"))
	_refresh()


## 「正在指定：<特效名>（第 i/N 个目标）」—— 每次都告诉玩家本轮生效的是哪条特效。
func _multi_hint(effect_name: String, index: int, total: int) -> String:
	return UiText.tf("multi_target_pick", [effect_name, index, total])


## 部署 pending 里第 i 条（1 起）需要指向的特效名；越界退回第一条/空串。
func _deploy_effect_name(i: int) -> String:
	if battle == null or not battle.has_pending_deploy():
		return ""
	var effs: Array = (battle.pending_deploy as Dictionary).get("effects", [])
	var names: Array = []
	for e in effs:
		if typeof(e) != TYPE_DICTIONARY:
			continue
		if str((e as Dictionary).get("scope", "")) in ["enemy_unit", "friendly_unit", "ally_unit"]:
			names.append(str((e as Dictionary).get("name", "")))
	if names.is_empty():
		return ""
	var k: int = clampi(i - 1, 0, names.size() - 1)
	return str(names[k])


## 指令卡第 i 条（1 起）特效名（用卡自己的 abilities 顺序，和 core 一致）。
func _order_effect_name(card: Card, i: int) -> String:
	if card == null or battle == null:
		return ""
	var names: Array = []
	for aid in card.abilities:
		var e: Dictionary = battle.effect_engine.get_effect(str(aid))
		if e.is_empty():
			continue
		if str(e.get("scope", "")) in ["enemy_unit", "friendly_unit", "ally_unit"]:
			names.append(str(e.get("name", "")))
	if names.is_empty():
		names = [card.display_name]
	var k: int = clampi(i - 1, 0, names.size() - 1)
	return str(names[k])
