# 第二十六轮 · battle_screen 拆分报告

## 结论

`src/ui/battle_screen.gd` 已从 **3712 行 / 156275 字节 / 127 个函数** 拆成 **`battle_screen.gd`（门面，899 行）+ `battle_screen_base.gd`（共享状态与宿主接口桩，355 行）+ 13 个按子域划分的 helper（共 3405 行）**，合计 4659 行。行为零变化：

- 127 个原方法全部仍可从 BattleScreen 实例 `screen.call("_xxx", ...)` / `screen.has_method("_xxx")` 调到（11 个保留真实实现，116 个为同名同签名 thin delegate）。
- 116 个被搬走函数的函数体逐字搬运，唯一改动是把对宿主成员/方法的裸引用改成 `screen.` / `screen.xxx`（脚本对比 `MISMATCHES: 0`）。
- 不新增 `class_name`；`scenes/battle.tscn` 入口不变；节点名/节点路径/节点顺序/tween 时长/ui_text key/z_index 全部未动（helper 是 RefCounted，不是节点，不进树）。
- `var battle: Battle`、全部成员变量/常量由 `battle_screen_base.gd` 声明、BattleScreen 继承，`screen.battle`、`screen.get("battle")`、`screen.get("_fx_layer")` 等读写照旧。
- 未 commit / push；未动 `fx_layer.gd`、`src/core/`、`data/`、`tests/`、`tools/` 或任何其它 ui 文件。

> 备注：HEAD `e844689` 的 `battle_screen.gd` 里实际并不存在 `set_battle(...)`、`battle_ended` 信号、`start_tutorial()`（已 grep 确认）。本次保留的是该 HEAD 上真实存在的全部成员与方法签名，没有额外发明 API。
> `deploy_target_count` / `order_target_count` 两个公开变量与 `set_deploy_target_count` / `set_order_target_count` 两个公开方法照旧保留。

## 行数对照

| 文件 | 拆分前 | 拆分后 | 函数数 | 职责 |
|---|---:|---:|---:|---|
| `src/ui/battle_screen.gd` | 3712 | **899** | 127 | 对外门面：生命周期（`_ready`/`_process`）、开局（`_new_battle`/`_level_entry`/`_confirm_mulligan`）、总刷新 `_refresh`、文案 `U`/`_say`、回合按钮入口（`_on_end_turn`/`_on_mulligan`/`_on_restart`），其余 116 个为 thin delegate |
| `src/ui/battle_screen_base.gd` | — | 355 | 125 桩 | `extends Control`：原文件全部成员变量与常量 + 125 个接口桩（签名逐字） |
| `src/ui/battle_layout.gd` | — | 428 | 2 | 静态界面搭建 `_build`、`_tighten_button` |
| `src/ui/battle_tutorial.gd` | — | 133 | 5 | G10 新手引导覆盖层 |
| `src/ui/battle_overlays.gd` | — | 213 | 4 | 抉择面板 / 结算面板 |
| `src/ui/battle_cast.gd` | — | 103 | 4 | 指令卡展示窗（右侧竖卡 + 入场/退场 tween） |
| `src/ui/battle_hud.gd` | — | 120 | 4 | KARDS 式 HUD（敌方手牌牌背、指挥点、场地展示区、反制标签） |
| `src/ui/battle_inspect.gd` | — | 129 | 9 | 查看类交互（牌堆/知识池/弃牌按钮、悬停放大卡、钉牌、场地牌详情） |
| `src/ui/battle_nation.gd` | — | 261 | 13 | 国情值 / 流派 A·B / 可花档位 / 等点目标的流派技能 |
| `src/ui/battle_skills.gd` | — | 90 | 5 | 单位 / 总部主动技能查询与释放 |
| `src/ui/battle_fx_state.gd` | — | 181 | 13 | 演出快照 `_fx_state`、坐标换算、合法集合与指向查询 |
| `src/ui/battle_anim.gd` | — | 457 | 12 | 动作落地与动画对账（`_play`/`_move`/`_attack`/`_animate`）、回合横幅、反应名加载 |
| `src/ui/battle_input.gd` | — | 171 | 5 | 点击 / 选择输入（手牌点击、单位点击、线点击、右键） |
| `src/ui/battle_targeting.gd` | — | 675 | 19 | 拖拽状态机（手牌 / 单位 drag）+ 落点判据 + 伤害预览 + 等点目标的流派技能落点 |
| `src/ui/battle_multi_target.gd` | — | 444 | 21 | 多目标指定（部署多目标 / 指令多目标 / 钳击搭档）与悬停箭头模式 |
| **合计** | **3712** | **4659** | 127 | 增量来自新文件头注释、基类接口桩与 116 个 delegate 签名 |

字节：拆分前 156275 → 拆分后 `battle_screen.gd` 29637 字节（另 14 个新文件）。

## 方案：组合 + 类型化「宿主契约」基类

### 为什么不是继承链

`fx_layer.gd` 拆分用的是继承链（子类 `super.xxx()`），但本文件试跑得到三条 GDScript 事实：

1. 基类里调子类才有的方法（`_say`、`_refresh`、`_fx_layer` 等）直接 Parse Error：`Function ... not found in base self`；
2. 未类型化的 `var screen` 上 `var e := screen.size` 之类会报 `Cannot infer type`（原代码大量 `:=` 依赖成员静态类型）；
3. 唯一能让 helper 静态访问全部成员、又让编译器检查每个 `screen.xxx` 真实存在的办法，是给 `screen` 一个静态类型。

所以采用**组合（helper 是 RefCounted，持宿主引用）+ 宿主契约基类**：

```gdscript
# battle_screen_base.gd
extends Control
# 原 var/const 全部逐字搬入；125 个方法只留签名桩（pass / return 默认值）
func _refresh_hud(sheet: Dictionary) -> void: pass
...

# battle_screen.gd
extends "res://src/ui/battle_screen_base.gd"
const BattleHud := preload("res://src/ui/battle_hud.gd")
var _h_hud: BattleHud = null
func _ready() -> void:
    ...
    _h_hud = BattleHud.new(self)
    ...
func _refresh_hud(sheet: Dictionary) -> void:
    _h_hud._refresh_hud(sheet)

# battle_hud.gd
extends RefCounted
const BattleScreenBase := preload("res://src/ui/battle_screen_base.gd")
var screen: BattleScreenBase
func _init(host: BattleScreenBase) -> void:
    screen = host
func _refresh_hud(sheet: Dictionary) -> void:
    # 原文逐字；成员/方法引用加 screen. 前缀
    if screen._hud == null:
        return
    ...
```

- 基类**不写任何业务逻辑**，只有 `pass` 桩；正常运行时虚分派永远走 BattleScreen 的 override（真实实现或 delegate）。桩的唯一用途是给 helper 的 `screen.xxx` 提供静态类型与编译期校验。
- 基类不含 `_ready` / `_process`，生命周期只由 BattleScreen 实现；引擎回调行为不变。
- 13 个 helper 全部 `extends RefCounted`，由 `BattleScreen._ready()` 在 `_load_reaction_names()` 之前用 `Xxx.new(self)` 创建；构造只赋值 `screen`，不建节点、不连信号、不改树序，所以 `_build()` 时 helper 已就位。
- 原布局代码 `_build()` 里 `xxx.pressed.connect(_on_xxx)` 改写成 `screen._on_xxx`，即仍连到 BattleScreen 实例上的同一个方法（经 delegate 进对应 helper）；`Callable(self, "_stat_attack_of")` 同样改为 `Callable(screen, "_stat_attack_of")`。
- 所有 `_h_xxx.same_name()` 的 helper 内自调都不带下划线重名冲突问题：helper 自己定义了同名方法，调自身；BattleScreen 的同名 delegate 只被外部调用，互不递归（运行期已由 harness / `perf_probe_screen` 子类 / 冒烟验证）。
- 常量 `TUTORIAL_STEPS` 随 `battle_tutorial.gd`、`ORDER_NATIONS` 随 `battle_anim.gd` 放置（引用时不加 `screen.`），值未改。
- 维护提示：今后新增/修改 BattleScreen 方法签名时，要同步改 `battle_screen_base.gd` 里对应的桩（文件头已写明）。

### 改写规则（逐行、只动代码段）

- 对宿主成员变量、继承成员（`add_child` / `create_tween` / `get_theme_stylebox` / `size` / `get_tree` / `is_inside_tree` / `get_global_mouse_position` 等）以及 `self`，在代码段里改写成 `screen.` / `screen.xxx` / `screen`。
- 字符串字面量与注释**一个字都不动**；函数签名、类型标注、默认值逐字保留。
- 未做任何逻辑重写、合并、重命名或「顺手优化」。

## 每个新文件搬走的函数

### `battle_screen.gd` 保留真实实现的 11 个函数
`_ready`、`_new_battle`、`_level_entry`、`_confirm_mulligan`、`_refresh`、`_process`、`U`、`_say`、`_on_end_turn`、`_on_mulligan`、`_on_restart`

（`_ready` 是唯一有改动的真实函数：仅在某位置插入 1 行说明注释 + 13 行 `_h_xxx = Xxx.new(self)`；其余行顺序不变。`_new_battle` / `_refresh` / `_process` / `U` / `_say` 等逐字未改。）

### `battle_layout.gd`（2 个）
`_tighten_button`、`_build`

### `battle_tutorial.gd`（5 个）
`_maybe_show_tutorial`、`_build_tutorial_layer`、`_show_tutorial_step`、`_tutorial_next`、`_finish_tutorial`（+ 常量 `TUTORIAL_STEPS`）

### `battle_overlays.gd`（4 个）
`_update_choice`、`_build_choice_card`、`_on_choice_pressed`、`_update_result`

### `battle_cast.gd`（4 个）
`_check_cast`、`_show_cast`、`_animate_cast_in`、`_animate_cast_out`

### `battle_hud.gd`（4 个）
`_refresh_hud`、`_refresh_field_zone`、`_refresh_fields`、`_refresh_counters`

### `battle_inspect.gd`（9 个）
`_on_field_card_clicked`、`_on_deck_pressed`、`_on_akasha_pressed`、`_on_discard_pressed`、`_on_pile_card_picked`、`_pin_card`、`_on_card_hovered`、`_on_unit_hovered`、`_on_card_unhovered`

### `battle_nation.gd`（13 个）
`_nation_id`、`_style_skill`、`_refresh_nation`、`_refresh_payoffs`、`_on_payoff_hover`、`_on_payoff_pressed`、`_nation_charge_now`、`_set_style_button`、`_on_style_hover`、`_on_style_a`、`_on_style_b`、`_try_style`、`_consume_await_style`

### `battle_skills.gd`（5 个）
`_skill_of`、`_hq_skill_of`、`_skill_flash`、`_cast_hq_skill`、`_pick_enemy_target`

### `battle_fx_state.gd`（13 个）
`_legal_moves_map`、`_legal_attacks_map`、`_layout_lines`、`_units_of_line`、`_to_fx_rect`、`_to_fx`、`_fx_state`、`_units_in`、`_stat_attack_of`、`_mouse_global`、`_unit_fx_pos`、`_sheet_with_targets`、`_sheet_with_legal`

### `battle_anim.gd`（12 个）
`_check_turn_banner`、`_load_reaction_names`、`_play`、`_play_order_fx`、`_order_fx_kind`、`_is_all_enemy_damage`、`_move`、`_attack`、`_attack_style_of`、`_nation_of`、`_animate`、`_reaction_name_in`（+ 常量 `ORDER_NATIONS`）

### `battle_input.gd`（5 个）
`_on_card_right_clicked`、`_on_card_clicked`、`_on_unit_clicked`、`_on_lane_clicked`、`_on_unit_right_clicked`

### `battle_targeting.gd`（19 个）
`_on_card_drag_started`、`_on_drag_started`、`_update_deploy_hint`、`_card_is_targeted`、`_on_drag_moved`、`_update_damage_preview`、`_predict_attack_damage`、`_predict_order_damage`、`_no_counter_between`、`_order_needs_target_card`、`_drag_valid`、`_scope_ok`、`_energy_now`、`_can_move_to_front`、`_can_attack`、`_on_card_drag_released`、`_on_drag_released`、`_drag_valid_for`、`_on_blank_clicked`

### `battle_multi_target.gd`（21 个）
`_resolve_deploy_pick`、`_deploy_target_n`、`_order_target_n`、`set_deploy_target_count`、`set_order_target_count`、`_deploy_arrow_src`、`_deploy_effect_scopes`、`_deploy_current_effect`、`_deploy_legal_targets`、`_multi_legal_targets`、`_enter_hover_mode`、`_hover_poll`、`_gesture_tip`、`_finish_deploy_multi`、`_collect_multi_target`、`_clear_multi`、`_abort_targeting`、`_resolve_pincer_pick`、`_multi_hint`、`_deploy_effect_name`、`_order_effect_name`

### `battle_screen_base.gd`（0 个实现，125 个接口桩）
`_tighten_button`、`_build`、`_maybe_show_tutorial`、`_build_tutorial_layer`、`_show_tutorial_step`、`_tutorial_next`、`_finish_tutorial`、`_new_battle`、`_level_entry`、`_confirm_mulligan`、`_check_turn_banner`、`_load_reaction_names`、`U`、`_refresh_hud`、`_refresh_field_zone`、`_on_field_card_clicked`、`_refresh_fields`、`_refresh`、`_update_choice`、`_build_choice_card`、`_on_choice_pressed`、`_update_result`、`_legal_moves_map`、`_legal_attacks_map`、`_on_card_right_clicked`、`_on_card_clicked`、`_skill_of`、`_hq_skill_of`、`_resolve_deploy_pick`、`_on_unit_clicked`、`_on_lane_clicked`、`_on_deck_pressed`、`_on_akasha_pressed`、`_on_discard_pressed`、`_on_pile_card_picked`、`_on_unit_right_clicked`、`_check_cast`、`_show_cast`、`_animate_cast_in`、`_animate_cast_out`、`_pin_card`、`_skill_flash`、`_on_card_hovered`、`_on_unit_hovered`、`_on_card_unhovered`、`_on_card_drag_started`、`_on_drag_started`、`_update_deploy_hint`、`_card_is_targeted`、`_on_drag_moved`、`_update_damage_preview`、`_predict_attack_damage`、`_predict_order_damage`、`_no_counter_between`、`_order_needs_target_card`、`_drag_valid`、`_scope_ok`、`_energy_now`、`_say`、`_can_move_to_front`、`_can_attack`、`_on_card_drag_released`、`_on_drag_released`、`_drag_valid_for`、`_nation_id`、`_on_blank_clicked`、`_on_end_turn`、`_on_mulligan`、`_refresh_counters`、`_style_skill`、`_refresh_nation`、`_refresh_payoffs`、`_on_payoff_hover`、`_on_payoff_pressed`、`_nation_charge_now`、`_set_style_button`、`_on_style_hover`、`_on_style_a`、`_on_style_b`、`_try_style`、`_consume_await_style`、`_cast_hq_skill`、`_pick_enemy_target`、`_on_restart`、`_play`、`_play_order_fx`、`_order_fx_kind`、`_is_all_enemy_damage`、`_layout_lines`、`_units_of_line`、`_to_fx_rect`、`_move`、`_attack`、`_attack_style_of`、`_to_fx`、`_nation_of`、`_animate`、`_reaction_name_in`、`_fx_state`、`_units_in`、`_stat_attack_of`、`_mouse_global`、`_unit_fx_pos`、`_sheet_with_targets`、`_sheet_with_legal`、`_deploy_target_n`、`_order_target_n`、`set_deploy_target_count`、`set_order_target_count`、`_deploy_arrow_src`、`_deploy_effect_scopes`、`_deploy_current_effect`、`_deploy_legal_targets`、`_multi_legal_targets`、`_enter_hover_mode`、`_hover_poll`、`_gesture_tip`、`_finish_deploy_multi`、`_collect_multi_target`、`_clear_multi`、`_abort_targeting`、`_resolve_pincer_pick`、`_multi_hint`、`_deploy_effect_name`、`_order_effect_name`

## 验证结果

### 1) 语法
- `--headless --path . --check-only -s res://src/ui/battle_screen.gd` → exit 0（连带解析基类与 13 个 helper；期间有两次因其它 agent 正在改 `src/core/` 出现与本次无关的 parse error，稍后复跑恢复 0）。

### 2) 全量 `tests/*_test.gd`（最终文件上逐份跑，0 FAIL）
- **47 / 47 PASS，0 FAIL**（命令同任务说明里的循环；输出写入临时文件逐行判定 `PASS` 且无 `[FAIL]`/`SCRIPT ERROR`）。
- 覆盖 46 个原有测试 + 期间其它 agent 新增的 `ai_weights_test.gd`。
- 其中 9 个 UI 测试：`ui_snapshot_test`、`ui_hand_flow_test`、`ui_play_flow_test`、`ui_board_flow_test`、`ui_board_view_test`、`ui_turn_flow_test`、`ui_fx_test`、`ui_menu_test`、`ui_ai_step_test` 全 PASS。
- 拆分前基线：同样 9 个 UI 测试 PASS；其中 `ui_play_flow_test` 基线 15/15。

### 3) tools（headless）
| 工具 | 结果 |
|---|---|
| `drag_check.gd` | PASS |
| `dragdrop_check.gd` | `CHECKS=12 FAILS=0` PASS |
| `cast_check.gd` | `CHECKS=10 FAILS=0` PASS |
| `ui_deploy_target_check.gd` | `CHECKS=10 FAILS=0` PASS |
| `ui_order_check.gd` | PASS |
| `ui_skill_check.gd` | `CHECKS=3 FAILS=0` PASS |
| `ui_skill_click_check.gd` | `CHECKS=4 FAILS=0` PASS |
| `ui_unit_play_check.gd` | `CHECKS=14 FAILS=0` PASS |
| `style_btn_probe.gd` | `CHECKS=36 FAILS=0 EXPECTED=36` |
| `target_check.gd` | PASS |
| `lane_full_check.gd` | `CHECKS=12 FAILS=0 EXPECTED=12` PASS |
| `workshop_check.gd` | `CHECKS=9 FAILS=0 EXPECTED=9` |
| `hq_skill_reach_check.gd` | `CHECKS=40 FAILS=0 EXPECTED=40` PASS |
| `perf_check.gd`（用 `perf_probe_screen.gd` 子类 `set_script` 挂 BattleScreen） | `CHECKS=6 FAILS=0 EXPECTED=6` PASS |
| `play_smoke.gd` | `共 17 项检查，失败 0 项 / PLAY SMOKE PASS` |
| `real_input_check.gd` | headless 下自带 `[SKIP] 需要真实窗口，headless 下跳过`（非失败，未改逻辑） |
| `arrow_state_check.gd` / `ui_drag_unit_check.gd` | 本次 headless 下分别 5/9、6/12 FAIL；**已用原 `battle_screen.gd` 临时换回做 A/B：基线同样失败**（headless 下 `Input` 注入不触发 HandView 拖拽/悬停），非本次回归；未改这两个工具 |
| `ui_reaction_check.gd` | 可视化工具（注释说明要真实窗口出图；headless 下 `await` 渲染帧会挂起），未跑完；已终止自己启动的进程 |

### 4) 拆分专用冒烟（临时脚本 `%TEMP%\bs_split\verify_smoke.gd`，headless `--script` 跑真实 `battle.tscn`）
`CHECKS=24 FAILS=0` / `PASS`：
- 127 个原方法名 `has_method` 全部为真；`_ready`/`_process`/`U`/`_say` 在 BattleScreen 上；13 个 `_h_*` 实例非空；
- `get("battle")` 是 `Battle`（继承成员可读）、`get("_fx_layer")`/`get("_board_view")`/`get("_hand_view")`/`get("_drag_layer")` 非空、初始 `_tutorial_layer == null` 与拆分前一致；外部 `screen.call("_style_skill", {}, "a")` 可调；
- 走了 headless 测试通常到不了的路径：教程层 `_build_tutorial_layer` → `_show_tutorial_step` → `_tutorial_next`（文案/步号/按钮正常）；`_show_cast`（面板可见、标题=卡名、计时=2.6、退场 tween 完成后隐藏）；`_update_choice`（建层 → `_on_choice_pressed` 失败走 `_say` 改写 `_hint` → 清层）；`_update_result`（建层 → 复用 → `is_over=false` 释放）。
- （脚本退出时只有引擎常规的 ObjectDB leak / resources in use 警告，与功能无关。）

### 5) 逐函数等价性脚本（`%TEMP%\bs_split\roundtrip.py`）
- 输出：`helpers impl funcs: 116  main funcs: 127  extra _init: 13` / `_ready: original body 17 lines; new 31 (+14 helper init/comment lines)` / `MISMATCHES: 0`。
- 116 个 helper 函数体与原文逐行对比（helper 去 `screen.` 前缀、原文 `self`→`screen`，字符串/注释原样）0 处不一致；签名（含默认值/返回类型）逐字一致。
- BattleScreen 的 11 个真实函数中 10 个函数体逐字一致；`_ready` 为「原文 + 插入的 14 行（1 行注释 + 13 行 helper 构造）」。
- 116 个 delegate 全部是单行转调：`return _h_xxx._name(args)` 或 `_h_xxx._name(args)`，签名与原函数逐字一致。

## 放弃项与未做项

- **放弃项：无。** 建议的五个方向（目标选择/拖拽输入、表现/动画桥、HUD/国情/技能/日志刷新、教程覆盖层、查看类与辅助查询）全部拆出，并按调用关系细分为 13 个 helper；没有任何一块因耦合过深被放弃。
- 留在 `battle_screen.gd` 的 11 个是**有意保留**：`_ready`/`_process` 生命周期、`_new_battle`/`_level_entry`/`_confirm_mulligan` 开局编排、`_refresh` 刷新总控（大量顺序调用各子域，作为门面/编排者保留）、`_say`/`U` 两个被几乎所有子域反向调用的基础服务、`_on_end_turn`/`_on_mulligan`/`_on_restart` 三个很短且是回合/重开按钮入口的逻辑。
- 未改 `fx_layer.gd` 或做跨文件小改（没有需要改的地方）；未动 `board_view/hand_view/card_detail/hud_panels/field_zone/drag_layer` 等。
- 未做窗口化截图/逐像素比对；未跑 `run_tests.bat` / `preflight.ps1`（按要求）；`ui_reaction_check`、`real_input_check` 需要真实窗口，headless 未做窗口验证。
- 未 commit / push。

## 文件清单（本次新增/修改）

修改：`src/ui/battle_screen.gd`

新增：`src/ui/battle_screen_base.gd`、`src/ui/battle_layout.gd`、`src/ui/battle_tutorial.gd`、`src/ui/battle_overlays.gd`、`src/ui/battle_cast.gd`、`src/ui/battle_hud.gd`、`src/ui/battle_inspect.gd`、`src/ui/battle_nation.gd`、`src/ui/battle_skills.gd`、`src/ui/battle_fx_state.gd`、`src/ui/battle_anim.gd`、`src/ui/battle_input.gd`、`src/ui/battle_targeting.gd`、`src/ui/battle_multi_target.gd`、`docs/第二十六轮-battle_screen拆分.md`
