# 第二十七轮：`snapshot()` 强类型化 —— `BattleView` 读层 + 嵌套形状锁

> 任务来源：`docs/架构总览-给外部评审.md` §7 第 4 条（「`snapshot()` 字典是隐式契约」），由 lead 拆给本子智能体。
> 工作目录：`C:\Users\LD\Desktop\资料\whk\test\M4-preview`（HEAD `87c028c`；主工作区 `reaction-card-battler` 未碰）。
> 本轮**不改** `snapshot()` 的返回、**不改**任何 UI / `src/core/battle.gd` / `src/core/query_rules.gd`；不 commit / push。

## 0. 结果一览

| 交付 | 之前 | 之后 |
|---|---|---|
| `src/core/battle_view.gd` | 不存在 | **579 行**：`of()` 入口 + **40 个顶层带类型 getter** + `raw()` + 21 个嵌套 / 按方按线便捷 getter + `validate()` |
| `tests/snapshot_schema_test.gd` | 31 项检查（顶层 key + 类型 + 部分形状） | **44 项**（+13 项 `[6]` 嵌套形状锁；`EXPECTED_CHECKS` 31→44），写法仍是自带 `SceneTree` 计数 |
| `tests/battle_view_test.gd` | 不存在 | **新测试 51 项**（`extends test_base.gd`，`EXPECTED_CHECKS := 51`） |
| `docs/snapshot-schema.md` | 188 行，嵌套只有粗略描述 | **365 行**：§4 补全字段表 / 精确 key 集合，新增 §5 `BattleView` API + `validate()` 覆盖 + 迁移建议，§6 checklist |

验证：`snapshot_schema_test` = **CHECKS=44 FAILS=0 EXPECTED=44 PASS**；`battle_view_test` = **CHECKS=51 FAILS=0 EXPECTED=51 PASS**；三个新 / 改脚本 `--check-only` 均 exit 0；逐份全量循环见 §6。

## 1. 先校正事实：嵌套条目到底是什么（与任务描述的假设不同）

读 `query_rules.gd:15` 的实现 + 用真实 Battle 探针确认：

1. **`lines` / `order` 的元素是 `Unit` 对象，不是字典**（`query_rules.gd:23` 把 `board.unit_at()` 的返回值直接 append；`order` 来自 `ordered_units_in()`）。
   → 「单位条目 dict 的 key 集合」在实现里对应「`Unit` 对象的公开字段表」，锁法是 `typeof(unit.get(field))`。
2. **`hand` / `enemy_hand` / `deck_cards` / `discard_cards` / `enemy_discard_cards` 的元素是 `Card` 对象，不是字典**。
   → 同理锁 `Card` 的字段表；`hand[0]` 还断言 `== battle.hand[0]`（同一引用）。
3. **`pending_choice.options` 是 `Array[Dictionary]`（选项字典），不是旧文档写的 `Array[Card]`**。`battle.gd` 的 `play_card()` 把 `card.choice` 的每一项 `duplicate(true)`，缺 `label` 时补 `label = card.display_name`；`choice_options()` 再 `duplicate(true)`。旧文档此处是错的，本轮已更正并在 §4.4 说明「唯一保证 `label: String`；其余键随卡数据」。
4. `equips[side][i]` 的规格字典**允许数据侧多带字段**（`add_equip` 原样 `duplicate(true)`）；测试样例故意带 `"extra": "x"`，`validate()` 只校验 5 个必备 key（`id/name/unit_class/attack/defense`），不锁 key 集合。
5. `nation.player` 在 `set_nation("player","mondstadt")` 后 `style_a` / `style_b` 均非空（8 字段）；`payoffs` 在 `charge_event` 后非空；`grave` 用真实 `_sweep_dead() → _remove_unit()` 产出（`s_grave` 不是卡 id，走 fallback 规格分支，仍是精确 12 个 key）。

## 2. 新增 `src/core/battle_view.gd`

- `extends RefCounted`，**无 `class_name`**；文件内 `const SelfScript := preload("res://src/core/battle_view.gd")`（自引用，用于 `of()` 返回类型的静态检查）；使用方按约定写 `const BattleViewScript := preload("res://src/core/battle_view.gd")`。
- `static func of(raw: Variant = null) -> SelfScript`：参数不标 `Dictionary`，所以非 Dictionary / `null` / 无参都不崩，**永远返回一个视图**（`BattleViewScript.new(raw)` 亦可）；`_s` 直接存 `raw` 本身，**不复制**。
- **40 个顶层 getter 与 key 同名同类型**：`hand()` … `enemy_discard_cards()`；类型分布与文档 §2.6 一致（9 Array + 12 Dictionary + 13 int + 2 bool + 4 String）。标量 getter 用 `typeof()` 严格判断，类型不符返回零值。
- **`raw() -> Dictionary`**：底层快照字典本身（不是副本；非法输入时 `{}`）。
- **21 个便捷 getter**（按线 / 按方 / 嵌套）：
  `line(name)`, `unit_at(line, idx) -> Unit`, `ordered(line)`, `capacity_of(line)`, `used_of(line)`,
  `fields_of(side)`, `equips_of(side)`, `hq_abilities_of(side)`, `active_used_of(side)`,
  `draw_blocked_of(side)`, `insight_of(side)`, `counter_count_of(side)`, `nation_of(side)`,
  `payoffs_of(side)`, `style_of(side, slot := "style_a")`, `pending_choice_active()`,
  `pending_choice_options()`, `energy_of(side)`, `max_energy_of(side)`, `hq_hp_of(side)`, `hq_max_of(side)`。
  非法 line / side / slot、越界 / 负下标 / 空槽 → `[]` / `{}` / `0` / `false` / `null`，不报错。
- **`validate() -> Array[String]`**：纯读运行时 schema 校验，空 = 合格；不改快照、不抛异常；只在顶层「存在且类型正确」时继续向下校验（同一根因只报最具体的一层）。
  - 顶层：40 个 key 不缺；每个 `typeof()` 对 `TOP_TYPES`；未知 top-level key 报错；**放行** UI 侧 4 个 `legal_*`（带这些 key 的 sheet 也能 validate 通过）。
  - `lines`（三线精确 key、长度 5、槽 `Unit|null`）、`order`（三线精确 key、每项 `Unit`）。
  - 5 个卡数组元素 `is Card`；`log_lines` / `player_hq_abilities` / `enemy_hq_abilities` 元素 `String`。
  - `fields`（两桶、每条精确 4 key、`abilities` 是 `Array[String]`）。
  - `equips`（两桶、每条 Dictionary、5 个必备 key 对型、允许多余字段）。
  - `nation`（两方、每方精确 9 key 对型、`claimed` 为 `Array[int]`、`payoffs[i]` 精确 5 key、`style_a/style_b` 空或精确 8 key 且 `reason ∈ {"", "used", "energy"}`）。
  - `pending_choice`（精确 4 key、`options[i]` 是 Dictionary 且 `label: String`）。
  - `active_used`（两方 `Array[String]`）、`draw_blocked/insight/counter_count`（两方 int）、`line_capacity/line_used`（三线 int）。
  - `grave`（每条精确 3 key；`card` 精确 12 key，`keywords/abilities` 为 `Array[String]`）。
  - 错误文本带精确路径与期望 / 实际类型，如 `顶层 key 类型错误: energy（期望 int，实际 String）`、`lines.front[1] 应为 Unit 或 null（实际 int）`、`fields.player[0] 缺少 key: turns（期望 int）`、`nation.player.style_a.reason 值非法: "bogus"…`；测试按子串断言。
- **只读 / 零拷贝语义**：类里没有任何 setter；容器 getter 返回快照内同一容器（零拷贝），元素 `Unit` / `Card` 是对局中的同一批对象。只读是 API 约定而非隔离副本；要隔离请调用方 `duplicate(true)`（写进类头注释与文档 §5.3）。
- **破坏值兜底**：getter 对类型不符返回该类型零值（`0/false/""/[]/{}/null`）；`of()` 对非 Dictionary 的视图 `validate()` 报 1 条 `snapshot 不是 Dictionary（实际 …）`。

## 3. `tests/snapshot_schema_test.gd`：新增 `[6]` 嵌套形状锁（31 → 44）

保持原文件写法（`extends SceneTree`、自带 `checks` / `fails` / `_check` / `_finish`，末行仍打 `CHECKS=… FAILS=… EXPECTED=…`），`EXPECTED_CHECKS` 31 → **44**。写死的期望常量：`UNIT_FIELDS`（37 项）、`CARD_FIELDS`（22 项）、`LINE_KEYS`、`FIELD_ENTRY_KEYS`、`PAYOFF_ENTRY_KEYS`、`STYLE_ENTRY_KEYS`、`CHOICE_OPTION_KEYS`、`GRAVE_ENTRY_KEYS`、`GRAVE_CARD_KEYS`。

`_test_nested()` 的满状态夹具（与 `battle_view_test._rich_battle()` 同一套步骤，全部走真实 API）：

- 放 `s_ally` 到 `player_support[2]`、`s_foe` 到 `front[1]`；
- 打出场地图腾 `f01`（`fld_f01` = passive，不触发 on_deploy 改盘面）→ `fields.player[0]`；
- 两方各装一件制式装备（敌方规格带额外 `extra` 字段）；
- `set_nation("player","mondstadt")` + `charge_event("player","turn_start")` + `nation_claimed["player"].append(3)` → `payoffs` / `style_a` / `style_b` / `claimed`；
- 给两方 HQ `abilities` 赋 `Array[String]`；`active_used["player"].append("schema_probe")`；
- 放 `s_grave`（hp=1）→ `hp=0` → `_sweep_dead()` → `grave[0]`；
- 把 `res_mondstadt` 加入手牌并 `play_card(research, null)` → `pending_choice` 活动态（2 个选项）。

13 项检查（`[ok]` 逐条）：

1. `lines` 三条线 × 5 槽，槽内只有 `Unit` 或 `null`。
2. `lines` 槽位指向放置的 Unit（我方 `[2]`、敌方 `front[1]`）；`order` 三线皆 `Array[Unit]`（只含存活非 HQ：`player_support=[ally]`、`front=[foe]`、`enemy_support=[]`）。
3. 单位条目是 `Unit` 对象：**37 个字段**写死期望 `typeof()` 全部对型（并断言 `display_name/owner/hp/attack/is_hq` 值）。
4. 两条支援线槽 0 的 HQ 也是 `Unit`（`is_hq=true`、owner 正确、`abilities` 是 Array）。
5. 5 个 Card 数组（`hand/enemy_hand/deck_cards/discard_cards/enemy_discard_cards`）元素全是 `Card`。
6. `hand[0]` 是 `Card` 且 `== battle.hand[0]`：**22 个字段**写死期望 `typeof()` 全部对型。
7. `fields.player[0]` 是写死 4 字段字典 `{id:String, name:String, abilities:Array[String], turns:int}`，值来自打出的场地卡（`f01` / 悬木人 / `turns=2`）；`fields.enemy == []`。
8. `equips.player[0]` / `equips.enemy[0]`：`id/name/unit_class` 为 String、`attack/defense` 为 int；敌方规格的额外字段 `extra` 原样保留。
9. `nation.player.payoffs[0]` 写死 5 字段对型（`threshold=3`、`times=1`）；`claimed == [3]` 且元素 int；`charge == 1`。
10. `nation.player.style_a / style_b` 非空且各为写死 8 字段字典；蒙德两技能 id 对得上；`reason` ∈ 允许集合。
11. `pending_choice` 活动态：顶层 4 key 对型；`owner=="player"`、`source_name==research.display_name`、`options` 长度 2；每个选项字典 5 个 String 字段（`label/desc/label_en/desc_en/add_card`），且 `options[0] == research.choice[0]`、`options[1] == research.choice[1]`、`options[0].add_card == "res_mondstadt_1"`。
12. `grave[0]` 写死 3 字段 + `card` 精确 12 字段对型（并断言 `id=="s_grave"`、`type=="unit"`、`count==1`、`defense==max_hp`、`cost==operation_cost`、`keywords/abilities` 元素为 String）。
13. `player_hq_abilities == ["nat_mondstadt_a"]`、`enemy_hq_abilities == ["schema_probe"]`（`Array[String]`）；`active_used.player == ["schema_probe"]`（`Array[String]`）；`line_capacity` / `line_used` 三线 key 精确且值全 int（`used` = 1/1/0，阵亡的 `s_grave` 不计）。

## 4. 新增 `tests/battle_view_test.gd`（51 项，`extends test_base.gd`）

```
const BattleViewScript := preload("res://src/core/battle_view.gd")
const EXPECTED_CHECKS := 51
```

| 组 | 项数 | 内容 |
|---|---|---|
| `[1]` getters == raw | 3 | 19 个标量 / 9 个 Array / 12 个 Dictionary getter 分别与 `snapshot()[key]` 逐项比较（`typeof` 也相等）；满状态夹具 |
| `[2]` 便捷 getter | 9 | `line/unit_at/ordered`（含越界 / 负下标 / 空槽 / 非法线名）、`capacity_of/used_of`、`fields_of/equips_of`、`hq_abilities_of/active_used_of`、`draw_blocked_of/insight_of/counter_count_of`、`nation_of/payoffs_of/style_of`、`pending_choice_active/options`、`energy_of/max_energy_of/hq_hp_of/hq_max_of` |
| `[3]` validate() 真实快照 | 3 | 开局快照 → `[]`；满状态快照 → `[]` 且连调两次一致、`before == s`（不改快照）、`raw() == s` 且 40 key；追加 4 个 `legal_*` 后 44 key 仍 `[]` |
| `[4]` validate() 人为破坏 | 30 | 1 条干净基线 + **29 种单点破坏**，每种断言 `errs.size() == 1` 且命中写死的错误子串（见下） |
| `[5]` of() 非法输入 | 4 | 6 种非 Dictionary（String/int/float/Array/null/bool）不崩且 validate 恰 1 条 + getter 全零；无参 `of()` 与 `new()`；`of({})` → 40 条缺 key；半成品字典（缺 key / 坏嵌套）合法 key 照常读、坏嵌套兜底、validate 报对应路径 |
| `[6]` getter 兜底 | 2 | 顶层 + 嵌套多处类型改坏后 getter 全零且 validate 报出各路径；单点坏槽 / 坏卡不污染其它槽与标量（`validate()` 恰 2 条：`lines.front[1]` 与 `hand[0]`） |

`[4]` 的 29 种破坏（每行是一种）：顶层缺 `energy` / `energy` 变 String / 未知顶层 key；`lines` 缺 `front` / `lines.front` 少一格 / `lines.front[1]` 变 int；`order.front[0]` 变 String；`hand` 混入 String；`log_lines` 混入 int；`fields` 项缺 `turns` / `turns` 变 String / 多出 `bogus`；`equips` 项缺 `defense` / `attack` 变 String；`nation.player` 缺 `charge`；`payoffs[0]` 缺 `affordable`；`style_a` 缺 `ready` / `reason` 非法值；`pending_choice` 缺 `active`；`options[0]` 变 String / 缺 `label`；`active_used.player` 混入 int；`draw_blocked.enemy` 变 String；`line_used` 缺 `front`；`line_capacity.front` 变 float；`grave[0].card` 缺 `count`；`grave[0].owner` 变 int；`player_hq_abilities` 混入 int；`counter_count.enemy` 变 float。

> 实现注意：`snapshot()` 的 `hand` 是类型化 `Array[Card]`、`log_lines` / `hq abilities` 是类型化 `Array[String]`，`duplicate(true)` 后仍带元素类型，直接 `append(坏值)` 会在引擎层被拒。测试里用「重建普通 Array 再塞坏值」来模拟被改坏的快照（`_mut_hand_bad` / `_mut_log_lines_bad` / `_mut_hq_abilities_int` 与 `[6]` 的 hand 重建）。

## 5. 文档

- **`docs/snapshot-schema.md`**（188 → 365 行）：
  - 头部说明：实现位置（`query_rules.gd:15` 委托）、嵌套形状锁（[6]）、`BattleView` 入口，以及「改顶层 key 要同步 `battle_view.gd` 的 `CORE_KEYS` / `TOP_TYPES`」。
  - §1 补嵌套条目是对象（Unit / Card）还是字典的总则。
  - §2.2 `grave` 注明精确 12 key；§2.5 `pending_choice.options` 更正为 `Array[Dictionary]`。
  - §4 全面补全：§4.1 `lines/order` + **Unit 37 字段表**；§4.2 5 个 Card 数组 + **Card 22 字段表** + `fields` 4 字段 / `equips` 5 必备 + 允许多余；§4.3 `nation` 9 字段 + payoffs 5 / style 8 / claimed / reason 规则；§4.4 `pending_choice` 选项是字典及数据现状（42 个选项全是 5 个 String 字段）；§4.5 其他嵌套桶（`active_used` / `draw_blocked` / `insight` / `counter_count` / `line_capacity` / `line_used` / `log_lines` / HQ abilities / `grave`）。
  - 新增 **§5 `BattleView`**：用法代码块、40 个顶层 getter 表、21 个便捷 getter 表、`validate()` 校验范围 + 破坏值语义 + 零拷贝 / 只读约定 + 错误文本格式、三层分工表、**§5.5 后续可迁移点**（P0/P1/P2 文件与建议 getter）。
  - 原 §5 → **§6 修改流程**，更新为「改 `query_rules.gd` → 同步文档 → 同步两份测试 + BattleView 常量 / 破坏用例 → legal_* → 全量」。
- 本报告 `docs/第二十七轮-snapshot强类型.md`。

## 6. 验证

环境：`Godot_v4.7.2-stable_win64_console.exe`，在 `M4-preview` 下 headless 执行。

| 命令 / 测试 | 结果 |
|---|---|
| `--script res://tests/snapshot_schema_test.gd` | **CHECKS=44 FAILS=0 EXPECTED=44 PASS**（stderr 无 SCRIPT ERROR） |
| `--script res://tests/battle_view_test.gd` | **CHECKS=51 FAILS=0 EXPECTED=51 PASS**（stderr 空） |
| `--check-only`：`src/core/battle_view.gd` / `tests/battle_view_test.gd` / `tests/snapshot_schema_test.gd` | 三个都 exit 0 |
| 逐份 `tests/*_test.gd` 循环（lead 给的单行命令，非 `run_tests.bat` / `preflight.ps1`） | **见下方「全量循环结果」** |

全量循环结果（2026-12-23 00:06 跑完）：**TOTAL=51 PASS=51，无 `[FAIL]`**（当时目录里共 51 份 `tests/*_test.gd`，含并发智能体新增的 `kind_registry_test.gd` / `payoff_txn_test.gd` / `draw_charge_test.gd` 与本轮 `battle_view_test.gd`；`snapshot_schema_test.gd`、`battle_view_test.gd` 均为 `[PASS]`）。

按约定**没有**跑 `run_tests.bat` / `preflight.ps1`（其它智能体并发在跑）。

## 7. 约束遵守 / 未做事项

- 本轮只改 / 新建：`src/core/battle_view.gd`（新）、`tests/battle_view_test.gd`（新）、`tests/snapshot_schema_test.gd`、`docs/snapshot-schema.md`、`docs/第二十七轮-snapshot强类型.md`（本文件）。
- **未动**：`src/core/query_rules.gd`、`src/core/battle.gd`（lead 的未提交改动原样保留）、其它 `src`、`data`、`tools`、其它 `tests`、其它 `docs`；**未 commit / push**。
- 无新增 `class_name`；`snapshot()` 的返回（key 集合 / 值 / 嵌套）一行未改；30+ UI 文件零改动。
- 未做 UI 迁移（任务要求「判断即可，不动手」）：候选清单见 `docs/snapshot-schema.md` §5.5（P0：`battle_hud.gd`、`battle_skills.gd`、`battle_nation.gd`、`battle_overlays.gd`；P1：`board_view.gd`、`board_layout.gd`、`battle_screen.gd`、`battle_anim.gd`、`battle_fx_state.gd`；P2：`battle_inspect.gd`、`battle_cast.gd`、`battle_targeting.gd`、`hand_controller.gd`、`battle_input.gd`）。

## 8. 后续注意 / 风险

1. **Unit / Card 字段锁是完整的 37 / 22 项**：以后给 `Unit` / `Card` 增删字段或改类型，`snapshot_schema_test` [6] 会红 → 按提示同步 `UNIT_FIELDS` / `CARD_FIELDS` 与文档 §4.1 / §4.2 字段表（这是有意的契约锁；不想锁内部字段可再讨论收窄到「UI 用到的子集」）。
2. **选项字典的 5 字段样例是数据驱动的**：测试写死当前 42 个选项的 `label/desc/label_en/desc_en/add_card`；只新增字段不删旧字段时需更新该断言与 §4.4；`validate()` 本身只要求 `label: String`，不依赖这 5 个字段。
3. **`validate()` 的遍历成本**：只适合在开发期刷新入口 / 测试里调用，不建议每帧（会在每次刷新遍历整份快照 + 全部 hand / deck / grave 等）。
4. **只读是约定而非隔离**：`view.lines()` 等返回快照内同一容器；`view.raw()` 也是原字典。想要「改了也不影响原快照」的强只读语义需要加拷贝型 getter（本轮没加，以保零拷贝）。
5. **类型化数组**：`hand` / `log_lines` / `player_hq_abilities` / `enemy_hq_abilities` 是引擎级类型化数组（`Array[Card]` / `Array[String]`），`snapshot()` 的拷贝保留了元素类型；对它们的 `append(坏类型)` 会在引擎层失败，测试的破坏用例因此采用替换成普通 Array 的方式。
6. **`validate()` 放行 `legal_*`**：因为 UI 的 `_sheet_with_targets` / `_sheet_with_legal` 会追加 4 个 key；若把 `legal_targets` 等直接传 `of()` 也没问题。其它未知顶层 key 会被报错（`未预期的顶层 key: …`）。
