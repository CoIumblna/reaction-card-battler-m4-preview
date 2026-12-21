# 第二十六轮 - core 拆分（battle.gd）

## 范围与结果（含第二轮追加）

- 仓库：`C:\Users\LD\Desktop\资料\whk\test\M4-preview`（基线 `e844689`；未 commit / push）
- `src/core/battle.gd`：**5131 行 → 2926 行**，净减 **2205 行（约 43.0%）**
- 按内聚子域拆出 **7 个 helper**，共 **2741 行**，搬走 **101 个函数**
- 每个被搬走的函数都在 `battle.gd` 的原位置保留**同名、同签名** thin delegate
- 未改动 `src/core/ai_brain.gd`、`data/`、`tools/`、`src/ui/`、`tests/` 或其它文档（`tests/effect_kinds_test.gd` 的 [6] 扫描范围由 lead 更新，为本轮第二轮的前提）
- 未修改任何数值、默认值、结算顺序或 `_log` 文案

> 行数说明：任务描述写约 5132 行；以仓库文本按实际行统计为 5131 行（`read` 工具显示 5131 行）。拆后以同样口径为 2926 行。
>
> 两轮记录：
> 1. 第一轮把 nation / field / pincer / ai / 特效外围 / query / stat 共 99 个函数拆出，`battle.gd` 变为 3510 行；当时 `_apply_one_effect` 因 `tests/effect_kinds_test.gd` 的 [6] 只扫描 `battle.gd` 而暂留。
> 2. lead 把 `tests/effect_kinds_test.gd` 的 [6] 扩展为扫描 `battle.gd + 全部 *_rules.gd` 后，第二轮把 `_apply_one_effect`（543 行）和 `_effect_damage`（47 行）也搬入 `effect_rules.gd`，`battle.gd` 最终为 2926 行。

## helper 文件与搬运清单

所有 helper 均 `extends RefCounted`，**没有新增 `class_name`**；由 `battle.gd` 用 `const XxxRules := preload("res://src/core/xxx_rules.gd")` 实例化。

| helper 文件 | 行数 | 搬走的函数（保持原签名） |
|---|---:|---|
| `src/core/nation_rules.gd` | 188 | `set_nation`、`_loc_field`、`nation_state`、`_style_skill`、`charge_event`、`payoff_options`、`use_nation_payoff`、`_check_payoffs`（8 个） |
| `src/core/field_rules.gd` | 213 | `_play_field_card`、`_dispatch_field_turn`、`_field_fire`、`_fire_also_field`、`_summon_token_owner`、`_field_grants_smoke`、`_field_stat_bonus`、`_field_damage_reduction`（8 个） |
| `src/core/pincer_rules.gd` | 319 | `_pincer_spec_of`、`_pincer_spec_from_raw`、`register_pincer_spec`、`pincer_active`、`_pincer_stat_bonus`、`_pincer_damage_reduction`、`_pincer_extra_attack_damage`、`pincer_needs_target`、`pincer_pending_unit`、`pincer_targets`、`set_pincer_partner`、`set_pincer_partner_unit`、`cancel_pincer`、`_link_pincer`、`_find_pincer_pending_unit`、`_find_unit_by_any_id`、`_unit_id_matches`、`_on_deploy_pincer`、`_pincer_candidates`、`_ai_pick_pincer_partner`、`_forget_pincer`（21 个） |
| `src/core/ai_rules.gd` | 540 | `run_auto`、`_ai_brain_for`、`ai_usage`、`set_ai_profile`、`ai_profile_of`、`_reset_ai_step`、`ai_step`、`_ai_note`、`_ai_do`、`_brain_to_request`、`_ai_agent_for`、`_ai_exec_hq_skill`、`_ai_exec_payoff`、`_ai_exec_skill`、`_ai_exec_deploy`、`_ai_exec_field`、`_ai_exec_order`、`_ai_exec_counter`、`_ai_exec_move`、`_ai_exec_attack`、`_ai_act`、`_ai_end_phase`、`_pick_order_target`、`_best_damage_target`、`_best_friendly_target`、`_score_order`、`_play_order_for`、`_ai`、`_ai_attack_targets`（29 个） |
| `src/core/effect_rules.gd` | 930 | `_dispatch_effects`、`_auto_target`、`_fill_target`、`_apply_effect_on_targets`、`akasha_pool`、`_discard_cheapest`、`_akasha_pull`、`_tutor_type`、`_tutor_high_cost`、`_resurrect_one`、`_summon_token`、`_effect_targets`、`_dispatch_on_enter_front`；第二轮追加 `_apply_one_effect`、`_effect_damage`（共 15 个） |
| `src/core/query_rules.gd` | 221 | `snapshot`、`legal_targets`、`legal_moves`、`_kind_is_hq_unsafe`、`hq_target_forbidden`、`_can_attack`、`legal_attacks`（7 个） |
| `src/core/stat_rules.gd` | 330 | `_absorb_by_shield`、`_shield_reaction_type`、`compute_damage`、`stat_of`、`_add_rally`、`_equip_stat_bonus`、`add_equip`、`_doctrine_bonus`、`_keyword_damage_reduction`、`_keyword_stat_bonus`、`_reaction_tiers`、`_apply_aura`、`_damage_standby`（13 个） |
| **合计** | **2741** | **101 个函数** |

### 第二轮细节：`_apply_one_effect` / `_effect_damage`

- `_apply_one_effect`（巨型 `match`，543 行含注释）原样搬入 `effect_rules.gd`，只把对 Battle 状态/函数的引用改为 `b.xxx`；`battle.gd` 保留：
  ```gdscript
  func _apply_one_effect(src: Unit, e: Dictionary, extra: Dictionary, caption: String = "") -> bool:
      return _effect_rules._apply_one_effect(src, e, extra, caption)
  ```
- `_effect_damage` 一并搬入 `effect_rules.gd`（与特效域一致），`battle.gd` 留同名同签名薄委托；`_damaged_depth` 仍为 Battle 字段，helper 经 `b._damaged_depth` 读写，递归深度上限 8 的语义不变。
- 使用自动逐 token 改写并人工审查；这两个函数内没有与 Battle 成员/常量/函数同名的局部变量，没有 `b` 局部变量遮蔽。helper 内对 `_apply_aura`、`_note_damaged`、`_dispatch_effects`、`_absorb_by_shield` 等的调用均经 Battle 上的薄委托进入原实现，仍保持单一结算路径。
- `tests/effect_kinds_test.gd` 的 [6] 现在由 lead 改为扫描 `battle.gd + effect_rules.gd + stat_rules.gd + ai_rules.gd + query_rules.gd + nation_rules.gd + field_rules.gd + pincer_rules.gd`；`effect_kinds_test.gd` 通过验证。

### 随子域移动的常量/缓存

- `DEFAULT_PINCER_SPEC`、`static var _pincer_raw_loaded`、`static var _pincer_raw_cache` 从 `battle.gd` 移入 `pincer_rules.gd`（静态缓存仍跨 Battle 实例共享，语义与原静态字段一致）。
- `AI_PHASES`、`AI_HARD_CAPS` **留在 `Battle`**：测试与 tools 直接访问 `Battle.AI_*`；helper 通过 `b.AI_*` 读取，值未改。
- `FIELD_SLOTS`、`HQ_UNSAFE_KINDS`、`AKASHA_POOL_PATH` 等仍留在 `Battle`，helper 经 `b` 引用，值未改。

## 架构说明

1. **薄委托**：101 个函数在原位置保留原签名与默认参数，函数体只有 `return _xxx.func(...)` 或 `void` 调用。脚本逐项比对 HEAD：`battle.gd` 的 186 个原函数全部存在且签名一致，另有新增 `_init`；101 个搬走的函数在 `battle.gd` 都有同名薄委托，helper 中签名与 HEAD 无偏差。
2. **回指方式**：helper 内声明
   ```gdscript
   var _b_ref: WeakRef
   var b: Battle:
       get: return _b_ref.get_ref() if _b_ref != null else null
       set(value): _b_ref = weakref(value) if value != null else null
   ```
   `Battle._init()` 里执行 `_nation.b = self` 等赋值。`b` 是带类型的 Battle 属性（保留原代码的静态类型推断），内部用弱引用**避免 Battle ↔ helper 的 RefCounted 强引用环**。
3. **跨函数调用**：helper 统一通过 `b.xxx(...)` 走 Battle 上的薄委托，因此调用仍进入同一实现，不复制业务规则。
4. **命名冲突**：AI helper 字段在 `Battle` 中命名为 `_ai_rules`，避免与已有的 `func _ai()` 同名。
5. **局部变量遮蔽**：`stat_of` / `_add_rally` 原先有 `for b in ...` 的局部循环变量，会遮蔽 helper 的 `b`；在 helper 内将其改名为 `_buff`，行为不变（已用 `stat_system_test` / `stat_mod_test` 验证）。`payoff_options` 的排序 lambda `func(a, b)` 参数作用域不影响外层 helper 的 `b`（lambda 内没有 Battle 成员访问）。

## 验证结果

命令均使用任务指定的 Godot console，不跑 `run_tests.bat` / `preflight.ps1`：

- 第二轮结束后：
  - `& $env:GODOT --headless --path . --check-only -s res://src/core/battle.gd` → 退出码 **0**
  - `& $env:GODOT --headless --path . --check-only -s res://src/core/effect_rules.gd` → 退出码 **0**
- 第二轮全量回归：当前 `tests/*_test.gd` **47 / 47 PASS**，无 `[FAIL]`、无 `SCRIPT ERROR`；重点 `effect_kinds_test.gd`、`effect_test.gd`、`battle_m2_test.gd`、`ai_weights_test.gd`、`mechanic_lab_test.gd`、`damage_test.gd` 及全部 `ui_*` 均通过。
  - 拆前首轮基线为 **46 / 46 PASS**；之后并发智能体新增了 `tests/ai_weights_test.gd`（文件时间 00:44:34），收尾回归时目录共 47 份，全部通过。该文件及其它并发改动不是本轮拆分所改。
- 第一轮分阶段针对性验证（每拆完一个子域先跑）：
  - Nation：`nation_payoff_test.gd`、`battle_m1_smoke_test.gd` → PASS
  - Field：`stat_mod_test.gd`、`effect_test.gd`、`battle_m2_test.gd` → PASS
  - Pincer：`pincer_test.gd`、`ai_guard_test.gd` → PASS
  - AI：`ai_order_test.gd`、`ai_guard_test.gd`、`ui_ai_step_test.gd`、`nation_payoff_test.gd` → PASS
  - Effect 外围：`effect_test.gd`、`mechanic_lab_test.gd`、`battle_m2_test.gd` → PASS
  - Query：`snapshot_schema_test.gd`、`ui_snapshot_test.gd`、`ai_guard_test.gd`、`ai_order_test.gd`、`guard_test.gd` → PASS
  - Stat：`damage_test.gd`、`stat_system_test.gd`、`stat_mod_test.gd`、`aura_v3_test.gd`、`elemental_shield_test.gd` → PASS
- 开发过程中曾出现一个临时问题（已修复并回归）：`stat_rules.gd` 的 `stat_of` 在循环里用 `_buff` 替代局部 `b` 时，`status_table` 调用需保留 `b.status_table`；修复后 `stat_system_test` / `stat_mod_test` 通过。

## 未搬 / 放弃项与原因

1. **`_apply_one_effect` / `_effect_damage` 已在第二轮搬入 `effect_rules.gd`**（见上）；第一轮因测试 [6] 源码扫描范围暂留的限制已由 lead 更新测试解除。
2. **未继续拆分的候选**：`play_card` / `_deploy_unit` / `_play_order_effect` / `_apply_extra` 的牌与部署生命周期、`attack_unit` / `_note_damaged` / `_remove_unit_impl` 的攻击受击与退场流程，以及回合流程/状态结算。它们依赖运行时状态多、分支密集，本轮已拆出 101 个函数、helper 2741 行且全量验证全绿，优先保证零行为变化，这些留作下一轮候选。
3. 本轮未发现必须改动 `ai_brain.gd`、`data/`、`tools/`、`src/ui/` 才能完成拆分的问题；测试文件由 lead 更新，不是本轮拆分改动。

## 改动文件清单（本轮）

- `src/core/battle.gd`
- `src/core/effect_rules.gd`（第二轮追加 `_apply_one_effect`、`_effect_damage`）
- `src/core/nation_rules.gd`（第一轮新建）
- `src/core/field_rules.gd`（第一轮新建）
- `src/core/pincer_rules.gd`（第一轮新建）
- `src/core/ai_rules.gd`（第一轮新建）
- `src/core/query_rules.gd`（第一轮新建）
- `src/core/stat_rules.gd`（第一轮新建）
- `docs/第二十六轮-core拆分.md`（本报告）
