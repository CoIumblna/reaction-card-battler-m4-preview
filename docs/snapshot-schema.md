# `Battle.snapshot()` 快照契约（snapshot-schema）

> 规格来源：`docs/架构总览-给外部评审.md` §7 第 4 条（「`snapshot()` 字典是隐式契约」）。
> 实现：`src/core/battle.gd` 的 `func snapshot() -> Dictionary`（委托到 `src/core/query_rules.gd:15`，**唯一**事实来源）。
> 锁：`tests/snapshot_schema_test.gd` 写死本文件的顶层 key 集合、关键类型（[1]–[5]）与**嵌套形状**（[6]，第二十七轮补）。
> 强类型读层：`src/core/battle_view.gd`（`BattleView`，无 `class_name`，preload 使用）提供 40 个带类型 getter + `validate()`，见 §5；`tests/battle_view_test.gd` 锁住「getter == raw」「validate() 对真实快照为空、对破坏快照报错」。
>
> **改 `snapshot()` 的顶层 key（增 / 删 / 改名）必须同步改本文档、`tests/snapshot_schema_test.gd` 的 `TOP_KEYS` / `TYPE_GROUPS` / `EXPECTED_CHECKS`，以及 `src/core/battle_view.gd` 的 `CORE_KEYS` / `TOP_TYPES` 与对应 getter。**
> 只改嵌套字段时，改对应小节并补 / 改测试断言（见 §6 修改流程）。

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
- **嵌套形状从第二十七轮起也被锁死**（§4 + 测试 [6]）：`lines` / `order` 的元素是 `Unit`
  **对象**，`hand` / `enemy_hand` / `deck_cards` / `discard_cards` / `enemy_discard_cards`
  的元素是 `Card` **对象**（都不是字典）；`fields` / `nation.payoffs` / `nation.style_*` /
  `grave` / `pending_choice.options` 的元素才是普通 `Dictionary`。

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
| `grave` | `Array[Dictionary]` | 「还魂」可用的阵亡记录（深拷贝）。元素：`{owner: String, card: Dictionary, name: String}`；`card` 是重建单位用的卡规格，**精确 12 个 key**（`id/name/type/element/unit_class`、`cost/attack/defense/operation_cost/count`、`keywords/abilities`，逐项类型见 §4.5）。 |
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
| `pending_choice` | `Dictionary` | 当前待抉择面板：`{active: bool, owner: String, source_name: String, options: Array[Dictionary]}`。**选项是选项字典（不是 Card）**；无待抉择时 `active=false, owner="", source_name="", options=[]`（见 §4.4）。 |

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

- `lines`：Dictionary，key **精确**为三条线；每条是**长度 5 的 Array**，槽内只有 `Unit` 或 `null`；
  两条支援线槽 0 是各自 HQ（`Board.HQ_SLOT = 0`）。
- `order`：Dictionary，key **精确**为三条线；每条是 `Array[Unit]`（只含存活非 HQ，可为空数组）。
- 线顺序常量 `Board.LINES = ["enemy_support", "front", "player_support"]`，槽数 `Board.SLOT_COUNT = 5`。

**`Unit` 字段表（37 个公开字段；测试 [6] 用 `typeof()` 逐个锁，新增 / 改名 / 改类型必须同步本表）：**

| 类型 | 字段 |
|---|---|
| `String`（6） | `id`, `display_name`, `owner`, `unit_class`, `element`, `reaction_tier` |
| `int`（16） | `max_hp`, `hp`, `shield`, `attack`, `base_attack`, `attack_count`, `operation_cost`, `innate_timer`, `bulwark`, `advocate`, `marked`, `damage_taken`, `bulwark_progress`, `nightsoul`, `taunt`, `reflect` |
| `bool`（8） | `has_moved`, `has_attacked`, `is_hq`, `smoke`, `bulwark_enabled`, `bulwark_gained`, `reborn_once`, `reflect_used` |
| `Array`（7） | `auras`, `innate_template`, `immunities`, `keywords`, `abilities`, `fired_effects`, `buffs` |

### 4.2 卡数组（`Card` 对象）与 `fields` / `equips`

`hand` / `enemy_hand` / `deck_cards` / `discard_cards` / `enemy_discard_cards` 的元素都是
`Card` **对象**（浅拷贝：数组壳子是新的，元素是同一批 Card 引用）。

**`Card` 字段表（22 个公开字段；测试 [6] 用 `typeof()` 逐个锁）：**

| 类型 | 字段 |
|---|---|
| `String`（11） | `id`, `display_name`, `type`, `element`, `unit_class`, `kind`, `target`, `effect`, `desc`, `rarity`, `nation` |
| `int`（7） | `cost`, `operation_cost`, `attack`, `defense`, `power`, `duration`, `limit` |
| `float`（1） | `aura_amount` |
| `Array`（3） | `keywords`, `abilities`, `choice` |

```text
fields = {"player": [{id: String, name: String, abilities: Array[String], turns: int}, ...], "enemy": [...]}
equips = {"player": [{id: String, name: String, unit_class: String, attack: int, defense: int, ...extra}, ...], "enemy": [...]}
```

- 都是按方分桶的 `Dictionary`，key **精确**为 `player` / `enemy`；每桶是 `Array`，无内容时为 `[]`（从不为 `null`）。
- `fields[side][i]`：**精确 4 个 key**，`abilities` 的元素是 `String`；每方上限 `FIELD_SLOTS = 4`。
- `equips[side][i]`：`add_equip(owner, spec)` 的规格字典，**必备** `id` / `name` / `unit_class`
  （String）与 `attack` / `defense`（int）；**允许数据侧多带字段**（原样保留；`validate()` 只查
  这 5 个必备 key，不锁 key 集合）。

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

- `nation` 的 key 精确为 `player` / `enemy`；每方字典精确 9 个 key（上表）。
- `claimed`：`Array[int]`（已花掉的档位阈值，可重复）。
- `payoffs[i]`：**精确 5 个 key** `{threshold: int, name: String, desc: String, affordable: bool, times: int}`；缺省 `[]`。
- `style_a` / `style_b`：缺省 `{}`；非空时**精确 8 个 key**
  `{id: String, name: String, desc: String, cost: int, scope: String, needs_target: bool, ready: bool, reason: String}`，
  且 `reason ∈ {"", "used", "energy"}`。

### 4.4 `pending_choice`

顶层**精确 4 个 key**：

| 字段 | 类型 | 含义 |
|---|---|---|
| `active` | `bool` | = `not pending_choice.is_empty()`。 |
| `owner` | `String` | 等待哪一方抉择（`"player"` / `"enemy"` / `""`）。 |
| `source_name` | `String` | 发起抉择的卡名；无则 `""`。 |
| `options` | `Array[Dictionary]` | 待选**选项字典**（= `choice_options()`，深拷贝）；无则 `[]`。 |

**`options[i]` 是 `Dictionary`，不是 `Card` 对象**：`play_card()` 把卡数据 `choice` 数组的每一项
深拷贝后挂上来，缺 `label` 的选项补 `label = card.display_name`。因此唯一保证的字段是
`label: String`；其余键随卡数据而变（当前数据 42 个选项全部是
`label / desc / label_en / desc_en / add_card` 五个 `String` 字段，测试样例取 `res_mondstadt`
首选项 `add_card == "res_mondstadt_1"`，且与 `research.choice[0]` 完全相等）。
`validate()` 只要求每个选项是 Dictionary 且含 `label: String`。

UI 只要看到 `active == true` 就应拦住输入并画三选一面板；选完调 `resolve_choice(index)`（AI 走 `ai_resolve_choice()`）。

### 4.5 其他嵌套桶（测试 [6] 锁）

| key | 形状 |
|---|---|
| `active_used` | `{player: Array[String], enemy: Array[String]}`（key 精确两方） |
| `draw_blocked` / `insight` / `counter_count` | `{player: int, enemy: int}`（key 精确两方）；`counter_count.enemy` 恒为 `-1` |
| `line_capacity` / `line_used` | `{player_support: int, front: int, enemy_support: int}`（key 精确三线） |
| `log_lines` / `player_hq_abilities` / `enemy_hq_abilities` | `Array[String]` |
| `grave[i]` | **精确 3 个 key**：`{owner: String, card: Dictionary, name: String}`；`card` **精确 12 个 key**：`id` / `name` / `type` / `element` / `unit_class` 为 `String`，`cost` / `attack` / `defense` / `operation_cost` / `count` 为 `int`，`keywords` / `abilities` 为 `Array[String]` |
| `pending_choice.options[i]` | `Dictionary`，至少 `label: String`（其余键随卡数据，见 §4.4） |

## 5. 强类型读层：`BattleView`（`src/core/battle_view.gd`）

第二十七轮新增。**没有 `class_name`**（避免并发 import 冲突），统一用 preload 常量：

```gdscript
const BattleViewScript := preload("res://src/core/battle_view.gd")
var view := BattleViewScript.of(battle.snapshot())   # 入口：不崩、不复制、永远返回视图
var errors: Array[String] = view.validate()          # [] = 合格；否则每条形如「路径…（期望 X，实际 Y）」
if not errors.is_empty():
	push_warning("snapshot 契约破坏：\n" + "\n".join(errors))
var e: int = view.energy()
var u: Unit = view.unit_at("front", 0)               # 空槽 / 越界 / 非法线名 → null
```

### 5.1 顶层 getter（40 个，与 key 同名、与 §2.6 分组同型）

| 返回类型 | getter |
|---|---|
| `Array`（9） | `hand()`, `enemy_hand()`, `log_lines()`, `player_hq_abilities()`, `enemy_hq_abilities()`, `grave()`, `deck_cards()`, `discard_cards()`, `enemy_discard_cards()` |
| `Dictionary`（12） | `lines()`, `order()`, `fields()`, `equips()`, `active_used()`, `draw_blocked()`, `counter_count()`, `nation()`, `insight()`, `line_capacity()`, `line_used()`, `pending_choice()` |
| `int`（13） | `player_hq_hp()`, `enemy_hq_hp()`, `player_hq_max()`, `enemy_hq_max()`, `energy()`, `max_energy()`, `enemy_energy()`, `enemy_max_energy()`, `turn()`, `equip_slots()`, `deck_left()`, `enemy_deck_left()`, `counter_slots()` |
| `bool`（2） | `opening_phase()`, `is_over()` |
| `String`（4） | `outcome()`, `log()`, `turn_owner()`, `first_move()` |

另有 `raw() -> Dictionary` 返回底层快照字典本身（不是副本；非法输入时为 `{}`）。

### 5.2 嵌套 / 按方按线便捷 getter

| getter | 返回 | 说明 / 非法参数 |
|---|---|---|
| `line(line_name) -> Array` | `lines[line_name]` | 非法线名 → `[]` |
| `unit_at(line_name, index) -> Unit` | `lines[line_name][index]` | 空槽 / 越界 / 负下标 / 非法线名 → `null` |
| `ordered(line_name) -> Array` | `order[line_name]` | 非法线名 → `[]` |
| `capacity_of(line_name) -> int` | `line_capacity[line_name]` | 非法线名 → `0` |
| `used_of(line_name) -> int` | `line_used[line_name]` | 非法线名 → `0` |
| `fields_of(side) -> Array` / `equips_of(side) -> Array` | `fields[side]` / `equips[side]` | 非法 side → `[]` |
| `hq_abilities_of(side) -> Array` | `player_hq_abilities` / `enemy_hq_abilities` | 非法 side → `[]` |
| `active_used_of(side) -> Array` | `active_used[side]` | 非法 side → `[]` |
| `draw_blocked_of(side) -> int` / `insight_of(side) -> int` / `counter_count_of(side) -> int` | 同名桶的 `[side]` | 非法 side → `0` |
| `energy_of(side) -> int` / `max_energy_of(side) -> int` / `hq_hp_of(side) -> int` / `hq_max_of(side) -> int` | 按 side 映射到对应标量 getter | 非法 side → `0` |
| `nation_of(side) -> Dictionary` | `nation[side]` | 非法 side → `{}` |
| `payoffs_of(side) -> Array` | `nation[side].payoffs` | 非法 side → `[]` |
| `style_of(side, slot := "style_a") -> Dictionary` | `nation[side][slot]` | slot 只能 `"style_a"` / `"style_b"`；非法 → `{}` |
| `pending_choice_active() -> bool` | `pending_choice.active` | 类型不符 → `false` |
| `pending_choice_options() -> Array` | `pending_choice.options` | 类型不符 → `[]` |

### 5.3 `validate() -> Array[String]`

对 `of()` 传入的字典做**运行时 schema 校验**，返回问题列表（空 = 合格）。纯读、不抛异常；
只在顶层存在且类型正确时继续向下校验（同一个根因只报最具体的一层）。校验范围与
`tests/snapshot_schema_test.gd` [6] 一一对应：

- **顶层**：40 个 key 一个不能少；每个 `typeof()` 对上 `BattleView.TOP_TYPES`；未知 key 报错
  （UI 侧追加的 `legal_targets` / `legal_moves` / `legal_attacks` / `legal_deploy_targets`
  四个 key 放行）。
- **`lines`**：三条线精确 key；每条长度 5 的 Array；槽内 `Unit` 或 `null`。
- **`order`**：三条线精确 key；每条 `Array[Unit]`。
- **5 个卡数组**：元素 `is Card`；`log_lines` / `player_hq_abilities` / `enemy_hq_abilities`：元素 `String`。
- **`fields`**：两桶；每条精确 4 key 且对型，`abilities` 为 `Array[String]`。
- **`equips`**：两桶；每条是 Dictionary 且 5 个必备 key 对型（允许多余字段）。
- **`nation`**：两方；每方精确 9 key 对型；`claimed` 为 `Array[int]`；`payoffs[i]` 精确 5 key 对型；
  `style_a` / `style_b` 为空或精确 8 key 对型且 `reason ∈ {"", "used", "energy"}`。
- **`pending_choice`**：精确 4 key 对型；`options[i]` 是 Dictionary 且含 `label: String`。
- **状态桶**：`active_used` 两方 `Array[String]`；`draw_blocked` / `insight` / `counter_count`
  两方 int；`line_capacity` / `line_used` 三线 int。
- **`grave`**：每项精确 3 key 对型；`card` 精确 12 key 对型，`keywords` / `abilities` 为 `Array[String]`。

**破坏值语义**：`validate()` 只报告、不改快照；getter 对类型不符的值返回该类型的零值
（`0` / `false` / `""` / `[]` / `{}` / `null`），所以 UI 在契约被改坏时不会因
`null.get()` 之类崩掉，但 `validate()` 会明确报出路径。

**零拷贝 / 只读约定**：`of(raw)` 不复制 `raw`；容器型 getter 返回快照里同一个容器，元素
`Unit` / `Card` 是对局中的同一批对象。只读是 API 约定（类里没有任何 setter）；要隔离请自己
`duplicate(true)`。`of()` 收到非 Dictionary（含 `null` / 无参）时返回的视图 `validate()`
报一条「snapshot 不是 Dictionary」，全部 getter 为零值。

**错误文本格式**（测试按子串断言）：
`顶层缺少 key: energy`、`顶层 key 类型错误: energy（期望 int，实际 String）`、
`未预期的顶层 key: xxx`、`lines.front[1] 应为 Unit 或 null（实际 int）`、
`fields.player[0] 缺少 key: turns（期望 int）`、`fields.player[0].turns 类型错误（期望 int，实际 String）`、
`fields.player[0] 多出 key: bogus`、`nation.player.payoffs[0] 缺少 key: affordable（期望 bool）`、
`nation.player.style_a.reason 值非法: "bogus"…`、`pending_choice.options[0] 应为 Dictionary（实际 String）`…

### 5.4 三层分工

| 层 | 锁什么 | 在哪 |
|---|---|---|
| 契约文本 | 顶层 40 key、类型分组、嵌套形状、字段表 | 本文档 §2 / §4 |
| 静态锁（写死期望） | 真实 `snapshot()` 的顶层 + 嵌套形状（[1]–[6]，44 项） | `tests/snapshot_schema_test.gd` |
| 运行时校验 | 任意字典的 schema 校验 + 报错路径；29 种人为破坏各恰好报 1 条（51 项） | `src/core/battle_view.gd` + `tests/battle_view_test.gd` |

### 5.5 后续可迁移点（第二十七轮**未动**任何 UI 文件；**第二十九轮已迁 P0 四文件 + `board_view` / `board_layout`**）

`snapshot()` 的返回本轮没改，30+ UI 文件零改动照常工作。想迁到 `BattleView` 的调用点按收益 / 风险排序：

| 优先级 | 文件（`src/ui/`） | 现在读的 key → 建议 |
|---|---|---|
| P0 | `battle_hud.gd` | `energy` / `max_energy` / `enemy_energy` / `enemy_max_energy` / `fields` / `equips` / `counter_count` / `counter_slots` → `energy_of(side)` / `fields_of(side)` / `equips_of(side)` / `counter_count_of(side)` … |
| P0 | `battle_skills.gd` | `player_hq_abilities` / `active_used` / `energy` → `hq_abilities_of("player")` / `active_used_of(side)` / `energy()` |
| P0 | `battle_nation.gd` | `nation` 及 `payoffs` / `style_a` / `style_b` 字段 → `nation_of(side)` / `payoffs_of(side)` / `style_of(side, slot)` |
| P0 | `battle_overlays.gd` | `pending_choice.active/owner/source_name/options`、`outcome` → `pending_choice_active()` / `pending_choice_options()` / `outcome()` |
| P1 | `board_view.gd` / `board_layout.gd` | `lines` / `order` / `line_capacity` / `line_used` → `unit_at(line, i)` / `ordered(line)` / `capacity_of(line)` / `used_of(line)` |
| P1 | `battle_screen.gd` / `battle_anim.gd` / `battle_fx_state.gd` | `is_over` / `turn` / `turn_owner` / `opening_phase` / `log` / `log_lines` / `hand` → 同名 getter |
| P2 | `battle_inspect.gd` / `battle_cast.gd` | 牌堆 / 弃牌堆（`deck_cards` / `discard_cards` / `enemy_discard_cards` / `deck_left`）→ 同名 getter |
| P2 | `battle_targeting.gd` / `hand_controller.gd` / `battle_input.gd` | `hand` / `counter_count` / `counter_slots` / `energy` → 同名 getter |

迁移手法：UI 拿到 sheet 后建一次 `var view := BattleViewScript.of(sheet)`（sheet 可带 `legal_*`，
`validate()` 放行），把 `sheet.get("energy", 0)` 换成 `view.energy()`，
`sheet["lines"][line][i]` 换成 `view.unit_at(line, i)`。没迁的调用点保持原样即可。
`view.validate()` 适合在刷新入口做开发期断言（`OS.is_debug_build()` 下 `push_error`），
不建议每帧跑（会遍历整个快照）。

**第二十九轮进度**（详见 `docs/第二十九轮-UI迁BattleView.md`）：已迁 `battle_hud.gd`、`battle_skills.gd`、
`battle_nation.gd`、`battle_overlays.gd`（P0）与 `board_view.gd`、`board_layout.gd`（P1）——6 个文件共 36 处
`sheet.get`/`sheet[...]` 只读读取换成 `BattleView` getter（各文件顶部 `const BattleViewScript := preload(...)`，
函数入口 `var v := BattleViewScript.of(sheet)`），行为逐字等价、函数签名不变、无 `snapshot()` 字段改动。
仍未迁：P1 的 `battle_screen.gd` / `battle_anim.gd` / `battle_fx_state.gd`，P2 的 `battle_inspect.gd` /
`battle_cast.gd` / `battle_targeting.gd` / `hand_controller.gd` / `battle_input.gd`；另 `fields`/`equips` 条目
内部字段（`id/name/turns`）与 `pending_choice.owner/source_name` 等无专用 getter 的字典读取保留原样。

## 6. 修改流程（Checklist）

1. 改 `src/core/query_rules.gd` 的 `snapshot()`（`Battle.snapshot()` 委托到它）。
2. 同步本文件 §2 的表格、§2.6 清单与 `TYPE_*` 分组计数；改了嵌套字段就同步 §4 与字段表（Unit 37 字段 / Card 22 字段 / 各字典 key 集合）。
3. 同步 `tests/snapshot_schema_test.gd` 的 `TOP_KEYS`、类型分组与 `EXPECTED_CHECKS`（含 [6] 嵌套形状锁；先跑一次看 `CHECKS=` 实际值）。
4. 顶层 key 变了还要同步 `src/core/battle_view.gd` 的 `CORE_KEYS` / `TOP_TYPES` 与对应 getter；嵌套形状变了就同步 `validate()` 里的 `*_ENTRY_TYPES` 常量表和 `tests/battle_view_test.gd` 的破坏用例，并重跑两份测试。
5. 若涉及 UI 侧 `legal_*`，同步 §3 与 `src/ui/battle_screen.gd` 的 `_sheet_with_targets` / `_sheet_with_legal` / `_deploy_legal_targets`。
6. 跑 `tests/snapshot_schema_test.gd`、`tests/battle_view_test.gd` 与 `ui_snapshot_test`；全量 `run_tests.bat`，确认全绿。
