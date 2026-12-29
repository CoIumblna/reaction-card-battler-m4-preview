extends Control
## BattleScreen 的共享状态与「宿主契约」基类（battle_screen.gd 的父类）。
##
## 【为什么存在】
## battle_screen.gd 已按子域拆到 src/ui/battle_*.gd 的 helper（组合模式，helper 是 RefCounted）。
## helper 持有 `var screen: BattleScreenBase`，通过它读写 BattleScreen 的状态、调它的方法。
## 为了让 `var sheet := screen.battle.snapshot()` 这类 `:=` 类型推断与拆分前完全一致（也为了编译器
## 检查每个 `screen.xxx` 都真实存在），helper 里的 screen 必须有静态类型；而 `class_name` 被禁用，
## 于是把「所有状态 + BattleScreen 对外/对内的方法签名」放在这个基类里，BattleScreen `extends` 它。
##
## 【这里放什么】
##   1. 原 battle_screen.gd 的全部成员变量与常量（逐字搬来，类型/初值不变）。
##      BattleScreen 实例照样能 `screen.get("_fx_layer")`、`screen.battle`（继承来的脚本成员仍是实例属性）。
##   2. 所有方法的「接口桩」：只有签名，由 battle_screen.gd 逐一 override（真实实现或 thin delegate）。
##      桩只用于给 helper 的 `screen.xxx` 提供类型；正常运行时永远走 BattleScreen 的 override（GDScript 虚分派）。
##      本类不直接实例化（无 class_name，入口仍是 scenes/battle.tscn → battle_screen.gd）。
##
## 【不要在这里写业务逻辑】逻辑在 battle_screen.gd（生命周期/编排）或对应子域 helper 里。
## 新增/修改 BattleScreen 方法签名时，同步改这里的桩。

# ================================================================ 成员变量 / 常量（原样搬自 battle_screen.gd）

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
## 【第三十七轮 · 自动存档】本局最近一次写进槽位 1 的回合号（-1 = 本局还没写过 / 已清）。
## 每个玩家回合只在 _refresh() 里存一次：turn 没变就不重复写盘。
var _saved_turn: int = -1
## 本局实际用的随机种子 / 玩家牌组路径（_on_restart 会换新种子，不能只信 GameState）。
## 自动存档的 meta 用它们，保证「继续」能按同一牌组、同一关卡、同一种子重建这一局。
var _battle_seed: int = 1
var _battle_deck_path: String = ""
## 【第三十七轮】性能浮层节点（F3 开关；perf_monitor.gd）。_ready 末挂进来，换局时重新 setup(battle)。
var _perf_mon = null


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
## 指令卡目标数：1（默认）= 按卡的 effect 树自动推（core.order_target_slots）；
## >1 = 外部显式设置（set_order_target_count，测试 / 脚本），仍按设的值覆盖。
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



# ================================================================ 宿主接口桩（签名与 battle_screen.gd 完全一致；实现一律在子类）

func _maybe_show_tutorial() -> void: pass
func _build_tutorial_layer() -> void: pass
func _show_tutorial_step() -> void: pass
func _tutorial_next() -> void: pass
func _finish_tutorial() -> void: pass
func _new_battle(seed_value: int = 1) -> void: pass
func _level_entry(index: int) -> Dictionary: return {}
func _confirm_mulligan() -> void: pass
func _tighten_button(btn: Button, margin_x: int, margin_y: int) -> void: pass
func _build() -> void: pass
func _check_turn_banner(sheet: Dictionary) -> void: pass
func _load_reaction_names() -> void: pass
func U(key: String) -> String: return ""
func _refresh_hud(sheet: Dictionary) -> void: pass
func _refresh_field_zone(sheet: Dictionary) -> void: pass
func _on_field_card_clicked(id: String) -> void: pass
func _refresh_fields(sheet: Dictionary) -> void: pass
func _refresh() -> void: pass
func _update_choice(sheet: Dictionary) -> void: pass
func _build_choice_card(holder: Control, index: int, opt: Dictionary, w: float) -> void: pass
func _on_choice_pressed(index: int) -> void: pass
func _update_result(sheet: Dictionary) -> void: pass
func _legal_moves_map(sheet: Dictionary) -> Dictionary: return {}
func _legal_attacks_map(sheet: Dictionary) -> Dictionary: return {}
func _on_card_right_clicked(index: int) -> void: pass
func _on_card_clicked(index: int) -> void: pass
func _skill_of(unit: Unit) -> Dictionary: return {}
func _hq_skill_of(hq: Unit) -> Dictionary: return {}
func _resolve_deploy_pick(target: Unit) -> void: pass
func _on_unit_clicked(u: Unit) -> void: pass
func _on_lane_clicked(line: String) -> void: pass
func _on_deck_pressed() -> void: pass
func _on_akasha_pressed() -> void: pass
func _on_discard_pressed() -> void: pass
func _on_pile_card_picked(card_id: String) -> void: pass
func _on_unit_right_clicked(u: Unit) -> void: pass
func _check_cast(sheet: Dictionary) -> void: pass
func _show_cast(card: Card, side: String = "") -> void: pass
func _animate_cast_in() -> void: pass
func _animate_cast_out() -> void: pass
func _pin_card(card: Card) -> void: pass
func _skill_flash(unit: Unit) -> void: pass
func _on_card_hovered(_index: int) -> void: pass
func _on_unit_hovered(u: Unit) -> void: pass
func _on_card_unhovered() -> void: pass
func _on_card_drag_started(index: int, global_pos: Vector2, _button: int) -> void: pass
func _on_drag_started(unit: Unit, global_pos: Vector2, button: int) -> void: pass
func _update_deploy_hint(global_pos: Vector2) -> void: pass
func _card_is_targeted(card: Card) -> bool: return false
func _on_drag_moved(global_pos: Vector2, _button: int) -> void: pass
func _update_damage_preview(global_pos: Vector2) -> void: pass
func _predict_attack_damage(atk: Unit, target: Unit) -> int: return 0
func _predict_order_damage(card: Card, target: Unit) -> int: return 0
func _no_counter_between(atk: Unit, target: Unit) -> bool: return false
func _order_needs_target_card(card: Card) -> bool: return false
func _drag_valid(global_pos: Vector2) -> bool: return false
func _scope_ok(scope: String, target: Unit, owner: String, effect: Dictionary = {}) -> bool: return false
func _energy_now() -> int: return 0
func _say(text: String) -> void: pass
func _can_move_to_front(u: Unit) -> bool: return false
func _can_attack(a: Unit, t: Unit) -> bool: return false
func _on_card_drag_released(index: int, global_pos: Vector2, _button: int) -> void: pass
func _on_drag_released(global_pos: Vector2, _button: int) -> void: pass
func _drag_valid_for(kind: String, u: Unit, eid: String, global_pos: Vector2) -> bool: return false
func _nation_id() -> String: return ""
func _on_blank_clicked() -> void: pass
func _on_end_turn() -> void: pass
func _on_mulligan() -> void: pass
func _refresh_counters(sheet: Dictionary) -> void: pass
func _style_skill(state: Dictionary, which: String) -> Dictionary: return {}
func _refresh_nation(sheet: Dictionary) -> void: pass
func _refresh_payoffs(sheet: Dictionary, st: Dictionary) -> void: pass
func _on_payoff_hover(btn: Button) -> void: pass
func _on_payoff_pressed(btn: Button) -> void: pass
func _nation_charge_now() -> int: return 0
func _set_style_button(btn: Button, sk: Dictionary) -> void: pass
func _on_style_hover(btn: Button) -> void: pass
func _on_style_a() -> void: pass
func _on_style_b() -> void: pass
func _try_style(which: String) -> void: pass
func _consume_await_style(u: Unit) -> bool: return false
func _cast_hq_skill(effect_id: String, target: Unit = null) -> void: pass
func _pick_enemy_target() -> Unit: return null
func _on_restart() -> void: pass
func _play(card: Card, target: Unit, at_pos: int = -1, targets: Array = []) -> void: pass
func _play_order_fx(card: Card, target: Unit) -> void: pass
func _order_fx_kind(card: Card) -> String: return ""
func _is_all_enemy_damage(card: Card) -> bool: return false
func _layout_lines() -> Array: return []
func _units_of_line(lines: Dictionary, line: String) -> Array: return []
func _to_fx_rect(r: Rect2) -> Rect2: return Rect2()
func _move(u: Unit, line: String, index: int) -> void: pass
func _attack(a: Unit, t: Unit) -> void: pass
func _attack_style_of(u: Unit) -> String: return ""
func _to_fx(p: Vector2) -> Vector2: return Vector2.ZERO
func _nation_of(u: Unit) -> String: return ""
func _animate(before: Dictionary, after: Dictionary, focus: Unit = null) -> void: pass
func _reaction_name_in(lines: Array) -> String: return ""
func _fx_state() -> Dictionary: return {}
func _units_in(lines: Dictionary) -> Array: return []
func _stat_attack_of(u: Unit) -> int: return 0
func _mouse_global() -> Vector2: return Vector2.ZERO
func _unit_fx_pos(u: Unit, lines: Variant) -> Vector2: return Vector2.ZERO
func _sheet_with_targets(sheet: Dictionary) -> Dictionary: return {}
func _sheet_with_legal(sheet: Dictionary) -> Dictionary: return {}
func _deploy_target_n() -> int: return 0
func _order_target_n(card: Card = null) -> int: return 0
func _order_slot_legal_targets(card: Card, slot_idx: int = 0) -> Array: return []
func _order_multi_first(card: Card, first_target: Unit, from_point: Vector2 = Vector2.ZERO) -> bool: return false
func set_deploy_target_count(n: int) -> void: pass
func set_order_target_count(n: int) -> void: pass
func _deploy_arrow_src() -> Vector2: return Vector2.ZERO
func _deploy_effect_scopes() -> Array: return []
func _deploy_current_effect() -> Dictionary: return {}
func _deploy_legal_targets() -> Array: return []
func _multi_legal_targets() -> Array: return []
func _enter_hover_mode(src: Vector2) -> void: pass
func _hover_poll() -> void: pass
func _gesture_tip(key: String) -> void: pass
func _finish_deploy_multi(last_target) -> void: pass
func _collect_multi_target(target: Unit) -> void: pass
func _clear_multi() -> void: pass
func _abort_targeting(notice_key: String = "") -> void: pass
func _resolve_pincer_pick(u: Unit) -> void: pass
func _multi_hint(effect_name: String, index: int, total: int) -> String: return ""
func _deploy_effect_name(i: int) -> String: return ""
func _order_effect_name(card: Card, i: int) -> String: return ""
