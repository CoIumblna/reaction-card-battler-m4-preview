# `Battle.snapshot()` 快照契约（snapshot-schema）

> 规格来源：`docs/架构总览-给外部评审.md` §7 第 4 条（「`snapshot()` 字典是隐式契约」）。
> 实现：`src/core/battle.gd` 的 `func snapshot() -> Dictionary`（**唯一**事实来源）。
> 锁：`tests/snapshot_schema_test.gd` 写死本文件的顶层 key 集合与关键类型。
>
> **改 `snapshot()` 的顶层 key（增 / 删 / 改名）必须同步改本文档与 `tests/snapshot_schema_test.gd`。**
> 只改嵌套字段时，改对应小节并补 `/ 改测试断言`。

## 1. 契约总则

- `snapshot()` 是**纯读**：不 tick buff、不抽牌、不改能量、不写日志。UI 每次刷新都会调它。
- 返回一个**新建的顶层 Dictionary**，共 **40 个 core 顶层 key**（见 §2）。
- 本文件列出的 key 都是 **core 侧**的。UI 侧（`src/ui/battle_screen.gd`）会在拿到快照后
  追加 4 个 `legal_*` key（见 §3）；**它们不在 `snapshot()` 的返回值里**，core 也不认识它们。
- 数组大多是浅拷贝（`duplicate()`）：数组壳子是新的，元素仍是**对局中同一批 `Card` / `Unit`
  对象引用**。调用方只读；改数组元素字段等于改对局状态。标了深拷贝（`duplicate(true)`）的
  子结构才是独立副本。
- GDScript 的 `Array[T]` 是类型提示；运行期 `typeof()` 只能看到 `TYPE_ARRAY` /
  `TYPE_DICTIONARY`。下面「类型」一栏写的是**元素约定**，测试只锁 `typeof()` 级别 + 关键元素类型。

## 2. core 顶层 key（40 个）

类型记号：`int` / `bool` / `String` / `Array[Card]` / `Array[Unit]` / `Dictionary` 均为 GDScript 侧约定。

### 2.1 手牌与牌库（谁能看到什么）

| key | 类型 | 含义 |
|---|---|---|
| `hand` | `Array[Card]` | 我方手牌（浅拷贝，元素为同一批 Card 对象）。 |
| `enemy_hand` | `Array[Card]` | 敌方手牌（浅拷贝，给 UI 画敌方手牌数 / 演出用；别据此做平衡外的事）。 |
| `deck_left` | `int` | 我方牌库剩余张数（= `deck.size()`，只给数量，不暴露顺序）。 |
| `enemy_deck_left` | `int` | 敌方牌库剩余张数。 |
| `deck_cards` | `Array[Card]` | 我方牌库内容（浅拷贝；给界面「看牌堆」用，元素仍是同一批 Card）。 |
| `discard_cards` | `Array[Card]` | 我方弃牌堆（浅拷贝）。 |
| `enemy_discard_cards` | `Array[Card]` | 敌方弃牌堆（浅拷贝）。 |

> 注：快照里没有「敌方牌库内容」；只有 `enemy_deck_left` 张数。

### 2.2 战场：阵线 / 场地 / 装备 / 消耗

| key | 类型 | 含义 |
|---|---|---|
| `lines` | `Dictionary`（线名 → `Array` 长度 5） | 三条线全部 5 格的**座位槽**。key 固定为 `enemy_support` / `front` / `player_support`；值数组下标即槽位，空槽为 `null`；**总部在两条支援线的槽 0**（`player_support[0]` = 我方 HQ，`enemy_support[0]` = 敌方 HQ）。元素为 `Unit` 或 `null`。 |
| `order` | `Dictionary`（线名 → `Array[Unit]`） | 每线的**显示顺序**（`Board.ordered_units_in`）：只含 `hp > 0` 的**非 HQ** 单位，按阵线顺序排列；key 同上三条线。 |
| `fields` | `Dictionary` `{"player": Array, "enemy": Array}` | 双方已铺场地（深拷贝）。每个元素：`{id: String, name: String, abilities: Array[String], turns: int}`；每方上限 `FIELD_SLOTS = 4`。 |
| `equips` | `Dictionary` `{"player": Array, "enemy": Array}` | 双方「制式装备」槽（深拷贝）。元素为 `add_equip(owner, spec)` 的原样规格字典：至少 `id / name / unit_class / attack / defense`（随数据表可多字段）。每方上限 `equip_slots`。 |
| `equip_slots` | `int` | 制式装备每方槽位上限，常量 `EQUIP_SLOTS = 2`。 |
| `counter_slots` | `int` | 反制席上限，常量 `COUNTER_SLOTS = 3`。 |
| `grave` | `Array[Dictionary]` | 「还魂」可用的阵亡记录（深拷贝）。元素：`{owner: String, card: Dictionary, name: String}`；`card` 是重建单位用的卡规格（含 `id/name/type/cost/attack/defense/element/unit_class/keywords/abilities/operation_cost/count` 等）。 |
| `line_capacity` | `Dictionary` | 三条线可放单位数（不含 HQ 槽）：key `player_support` / `front` / `enemy_support` → `int`。`player_support = 4`、`enemy_support = 4`（支援线共 5 格，槽 0 是 HQ）、`front = 5`。 |
| `line_used` | `Dictionary` | 三条线**已占用的非 HQ、存活单位数**（= `ordered_units_in(line).size()`）：`player_support` / `front` / `enemy_support` → `int`。HQ 不计入。 |

### 2.3 总部 / 能量 / 回合

| key | 类型 | 含义 |
|---|---|---|
| `player_hq_hp` | `int` | 我方总部当前血量；HQ 不存在时为 `0`。 |
| `enemy_hq_hp` | `int` | 敌方总部当前血量；HQ 不存在时为 `0`。 |
| `player_hq_max` | `int` | 我方总部的 `max_hp`；HQ 不存在时为 `0`。 |
| `enemy_hq_max` | `int` | 敌方总部的 `max_hp`；HQ 不存在时为 `0`。 |
| `player_hq_abilities` | `Array[String]` | 我方总部携带的流派技能 / 能力 effect id 列表（拷贝）；无 HQ 时为 `[]`。 |
| `enemy_hq_abilities` | `Array[String]` | 敌方总部同上。 |
| `energy` | `int` | 我方当前指挥点（Kredit）。 |
| `max_energy` | `int` | 我方指挥点上限（≤ `KREDIT_CAP = 12`）。 |
| `enemy_energy` | `int` | 敌方当前指挥点。 |
| `enemy_max_energy` | `int` | 敌方指挥点上限（与 `max_energy` 分开，双方 ramp 可以不同）。 |
| `turn` | `int` | 全局回合数（从 0 起，`_begin_turn` 累加）。 |
| `opening_phase` | `bool` | 是否处于起手 / 换牌的开局阶段（`start_battle` 置 true，`begin_first_turn` 置 false）。 |
| `turn_owner` | `String` | 当前轮到哪方行动：`"player"` 或 `"enemy"`。 |
| `first_move` | `String` | 先手方：`"player"` / `"enemy"`；`start_battle()` 之前为空串 `""`。 |
| `is_over` | `bool` | 对局是否已结束（= `is_over()`；任一方 HQ 阵亡即结束）。 |
| `outcome` | `String` | 对局结果：`"RUNNING"` / `"WIN"` / `"LOSE"`（= `outcome()`，玩家视角）。 |
| `log` | `String` | 战报全文（= `get_log()`，由 `log_lines` 拼成）。 |
| `log_lines` | `Array[String]` | 战报逐行文本（副本）。 |

### 2.4 行动经济 / 本回合临时状态

| key | 类型 | 含义 |
|---|---|---|
| `active_used` | `Dictionary` `{"player": Array, "enemy": Array}` | 本回合已经用过的主动技能 effect id 列表（副本；回合开始/切换时清空）。元素为 `String`。 |
| `draw_blocked` | `Dictionary` `{"player": int, "enemy": int}` | 双方「断抽」剩余次数：> 0 时下一次抽牌整次作废并 -1（见 `_draw_into`）。 |
| `insight` | `Dictionary` `{"player": int, "enemy": int}` | 双方「洞察」资源计数（本回合指令卡减费；每回合清零）。 |
| `counter_count` | `Dictionary` `{"player": int, "enemy": int}` | 反制席已盖牌数。**我方 = 真实数量；敌方恒为 `-1`**（故意不暴露，见 `snapshot()` 注释）。 |

### 2.5 国家 / 流派（`nation`），待抉择（`pending_choice`）

| key | 类型 | 含义 |
|---|---|---|
| `nation` | `Dictionary` `{"player": Dictionary, "enemy": Dictionary}` | 双方国情 / 流派面板数据，每方是 `nation_state(owner)` 的返回值（结构见 §4.3）。未选国家时是固定空壳。 |
| `pending_choice` | `Dictionary` | 当前待抉择面板：`{active: bool, owner: String, source_name: String, options: Array[Card]}`。无待抉择时 `active=false, owner="", source_name="", options=[]`（见 §4.4）。 |

**合计 40 个**：手牌与牌库 7 + 战场 9 + 总部/能量/回合 18 + 行动经济/临时状态 4 + 国家/抉择 2 = 40（与 §2.6 的机器可读清单一致）。

### 2.6 机器可读清单（与测试一致）

```text
hand, enemy_hand, lines, order, player_hq_hp, enemy_hq_hp, player_hq_max, enemy_hq_max,
energy, max_energy, enemy_energy, enemy_max_energy, turn, opening_phase, is_over, outcome,
log, log_lines, turn_owner, fields, equips, equip_slots, first_move, deck_left,
enemy_deck_left, player_hq_abilities, enemy_hq_abilities, active_used, draw_blocked,
counter_slots, counter_count, nation, insight, grave, line_capacity, line_used,
pending_choice, deck_cards, discard_cards, enemy_discard_cards
```

按 `typeof()` 分组（测试逐个核对，共 40）：

| 运行时类型 | 数量 | key |
|---|---|---|
| `TYPE_ARRAY` | 9 | `hand`, `enemy_hand`, `log_lines`, `player_hq_abilities`, `enemy_hq_abilities`, `grave`, `deck_cards`, `discard_cards`, `enemy_discard_cards` |
| `TYPE_DICTIONARY` | 12 | `lines`, `order`, `fields`, `equips`, `active_used`, `draw_blocked`, `counter_count`, `nation`, `insight`, `line_capacity`, `line_used`, `pending_choice` |
| `TYPE_INT` | 13 | `player_hq_hp`, `enemy_hq_hp`, `player_hq_max`, `enemy_hq_max`, `energy`, `max_energy`, `enemy_energy`, `enemy_max_energy`, `turn`, `equip_slots`, `deck_left`, `enemy_deck_left`, `counter_slots` |
| `TYPE_BOOL` | 2 | `opening_phase`, `is_over` |
| `TYPE_STRING` | 4 | `outcome`, `log`, `turn_owner`, `first_move` |

## 3. UI 侧附加的 `legal_*` key（不是 `snapshot()` 的一部分）

`src/ui/battle_screen.gd` 把 `battle.snapshot()` 的结果**再包一层**给 controller / view 用：

| key | 类型 | 由谁、何时附加 | 含义 |
|---|---|---|---|
| `legal_targets` | `Dictionary`（`Card` → `Array[Unit]`） | `_sheet_with_targets(sheet)`（`battle_screen.gd`） | 手牌里每张卡当前可指定的目标（`battle.legal_targets(card)`）；单位卡 → 空数组。以 **Card 对象**为 key。 |
| `legal_moves` | `Dictionary`（`Unit` → `Array`） | `_sheet_with_legal(sheet)` → `_legal_moves_map(sheet)` | 我方场上每个非 HQ 单位可移动到的空格，元素 `[line: String, index: int]`（`battle.legal_moves(u)`）。 |
| `legal_attacks` | `Dictionary`（`Unit` → `Array[Unit]`） | `_sheet_with_legal(sheet)` → `_legal_attacks_map(sheet)` | 我方场上每个非 HQ 单位当前可攻击的目标（`battle.legal_attacks(u)`）。 |
| `legal_deploy_targets` | `Array[Unit]` | 仅 `_resolve_deploy_pick()` 里临时附加（`battle_screen.gd`） | 「指向性部署」当前还可选的合法目标（按当前特效 `scope` 计算，排除 HQ、已阵亡、已选过的）。不在 `snapshot()` 里，也**不在** `_sheet_with_legal` 的常规返回里。 |

- `legal_moves` / `legal_attacks` 的 key 集合来自快照 `lines` 里 `owner == "player"` 且非 HQ 的单位。
- 如果需要在 UI 以外复用 `legal_*`，请直接调 core 的 `legal_targets / legal_moves / legal_attacks`，不要依赖这三个 map 的包装。

## 4. 嵌套结构细节

### 4.1 `lines` / `order`

```text
lines = {
  "enemy_support":  [Unit(HQ), Unit|null, Unit|null, Unit|null, Unit|null],
  "front":          [Unit|null x 5],
  "player_support": [Unit(HQ), Unit|null, Unit|null, Unit|null, Unit|null],
}
order = {
  "enemy_support":  [Unit, ...],   # 仅存活非 HQ，显示顺序
  "front":          [Unit, ...],
  "player_support": [Unit, ...],
}
```
线顺序常量 `Board.LINES = ["enemy_support", "front", "player_support"]`，槽数 `Board.SLOT_COUNT = 5`，总部槽 `Board.HQ_SLOT = 0`。

### 4.2 `fields` / `equips`

```text
fields = {"player": [{id, name, abilities: [effect_id...], turns: int}, ...], "enemy": [...]}
equips = {"player": [{id, name, unit_class, attack, defense, ...}, ...], "enemy": [...]}
```
都是按方分桶的 `Dictionary`；每桶是 `Array`，无内容时为 `[]`（从不为 `null`）。

### 4.3 `nation.player` / `nation.enemy`（`nation_state(owner)`）

| 字段 | 类型 | 含义 |
|---|---|---|
| `id` | `String` | 国家 id（如 `"mondstadt"`）；未指定时 `""`。 |
| `name` | `String` | 国家显示名；未指定时 `""`。 |
| `charge` | `int` | 当前国情值（可花点数）。 |
| `max` | `int` | 国情值上限（表里 `max_charge`，缺省 6）。 |
| `charge_name` | `String` | 国情值名称；未指定时 `""`。 |
| `claimed` | `Array[int]` | 已花掉的档位阈值列表（可重复，按花费顺序）；`times` 据此统计。 |
| `payoffs` | `Array[Dictionary]` | 可花档位（按 `threshold` 升序）。每项 `{threshold: int, name: String, desc: String, affordable: bool, times: int}`；未指定国家时为 `[]`。 |
| `style_a` | `Dictionary` | 流派 A 技能；未指定 / 无技能时为 `{}`，否则 `{id, name, desc, cost: int, scope: String, needs_target: bool, ready: bool, reason: String}`（`reason` ∈ `""`/`"used"`/`"energy"`）。 |
| `style_b` | `Dictionary` | 流派 B 技能，结构同 `style_a`。 |

未选国家（`nation_id` 为空）时固定返回：
`{id: "", name: "", charge: 0, max: 6, charge_name: "", claimed: [], payoffs: [], style_a: {}, style_b: {}}`。

### 4.4 `pending_choice`

- `active`：`bool`，= `not pending_choice.is_empty()`。
- `owner`：`String`，等待哪一方抉择（`"player"` / `"enemy"` / `""`）。
- `source_name`：`String`，发起抉择的卡名；无则 `""`。
- `options`：`Array[Card]`，待选卡（= `choice_options()`，深拷贝）；无则 `[]`。

UI 只要看到 `active == true` 就应拦住输入并画三选一面板；选完调 `resolve_choice(index)`（AI 走 `ai_resolve_choice()`）。

## 5. 修改流程（Checklist）

1. 改 `src/core/battle.gd` 的 `snapshot()`。
2. 同步本文件 §2 的表格、§2.6 清单与 `TYPE_*` 分组计数。
3. 同步 `tests/snapshot_schema_test.gd` 的 `TOP_KEYS`、类型分组与检查数 `EXPECTED_CHECKS`（先跑一次看 `CHECKS=` 实际值）。
4. 若涉及 UI 侧 `legal_*`，同步 §3 与 `src/ui/battle_screen.gd` 的 `_sheet_with_targets` / `_sheet_with_legal` / `_deploy_legal_targets`。
5. 跑 `run_tests.bat`，确认 `snapshot_schema_test` 与 `ui_snapshot_test` 全绿。
