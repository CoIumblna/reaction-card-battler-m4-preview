# 第二十六轮：AI 评分常数数据化（`AIBrain` → `data/tables/ai_weights.json`）

- 仓库：`C:\Users\LD\Desktop\资料\whk\test\M4-preview`
- 起始 HEAD：`e844689`（未 commit / 未 push）
- 本轮可写文件：
  - `src/core/ai_brain.gd`（修改）
  - `data/tables/ai_weights.json`（新建）
  - `tests/ai_weights_test.gd`（新建）
  - `docs/第二十六轮-AI权重数据化.md`（本文件）
- 未触碰 `battle.gd`、其它 core 文件、其它 data 表、既有测试、`tools/`、`src/ui/`。

## 1. 结论

`AIBrain` 里散落在评分函数中的**可调数值**（5 个 profile 的旋钮、卡组特征推断阈值、效果/部署/指令/移动/攻击评分权重、目标选择分、风险分、收集与阶段上限等）已全部外置到 `data/tables/ai_weights.json`，由 `AIBrain` 在脚本加载时读一次并缓存；代码内保留 `DEFAULT_WEIGHTS` 作为内置默认（数值 = 数据化之前的字面量）。

- **行为逐字等价**：`tests/ui_ai_step_test.gd` 的 10-seed BASELINE 全部原样通过（`[2]` 全部 10 个 seed 的 outcome 与 turn 一致）。
- **兼容性**：`AIBrain.PROFILE_META`、`PROFILE_IDS`、`DEFAULT_PROFILE`、`ACTION_ORDER`、`LEAK_PHASES` 以及对外决策方法签名全部不变；`battle.gd` 的调用点零改动。
- **兜底**：表文件缺失、空文件、非法 JSON、条目缺失、条目类型不对 → 逐项回落 `DEFAULT_WEIGHTS`；任意层级未知 key 被忽略、不报错；显式写 `0` 会被保留（不会当成缺失）。

## 2. 数据表与加载规则

### 2.1 文件

- 路径：`res://data/tables/ai_weights.json`（`AIBrain.weights_table_path()` 返回同一常量 `AIBrain.WEIGHTS_TABLE_PATH`）
- 编码：UTF-8 **无 BOM**；顶层为 JSON 对象
- 顶层 `"version": 1` 对应 `AIBrain.WEIGHTS_VERSION`（仅元信息；当前加载器不因版本不符拒绝，仍按 key 合并；未来 schema 变更时可据此迁移）

### 2.2 加载 / 合并语义（`AIBrain` 静态方法）

| 方法 | 作用 |
|---|---|
| `weights_table_path() -> String` | 返回表路径常量 |
| `default_weights() -> Dictionary` | 返回 `DEFAULT_WEIGHTS` 的深拷贝（改副本不污染内置默认） |
| `effective_weights() -> Dictionary` | 返回当前进程已加载生效权重的深拷贝 |
| `merge_weights(data: Dictionary) -> Dictionary` | 把原始字典按 `DEFAULT_WEIGHTS` schema 深合并；未知 key 忽略；非数字叶子/容器类型不匹配时回落默认；数字叶子类型跟随默认（int 保持 int，float 保持 float） |
| `load_weights_from(path: String) -> Dictionary` | 用 `FileAccess.open(path, READ)` 读文本 → `JSON.new().parse()`；文件缺失 / 空 / 非法 JSON / 顶层非对象 → `raw = {}` → 返回整张默认表；否则 `merge_weights(raw)` |

运行时：

- `_static_init()` / `AIBrain.new()` / `_weights()` 首次调用时执行一次 `_ensure_weights_loaded()`：`_weights_cache = load_weights_from(WEIGHTS_TABLE_PATH)`，并刷新 `PROFILE_META`。
- `PROFILE_META` 由原 `const` 改为 `static var`，内容仍为 `{profile_id: {label, desc, order_cap, skill_cap, field_min, counter_chance, leak, hq_ratio, move_front_max, move_min_units}}`；`label/desc` 仍来自代码里的 `PROFILE_TEXT`（文案不是权重，未外置），数值来自合并后的 `profiles`。
- 评分函数每次从 `_weights_cache` 取对应段；表里改值即生效，无需改代码。但**改动任何默认值会改变 AI 行为，10-seed BASELINE 可能漂移**——调参后必须重跑基线并有意更新测试。

### 2.3 外置原则：什么进了表，什么留在代码

- **进了表**：评分公式里的系数 / 基准分 / 加成 / 倍率 / 风险分；目标筛选与策略阈值（例如手牌 ≥ 8、敌兵 ≥ 2、总部血量比例 ≤ 0.25、有 2 张反制牌等）；5 个 profile 的节奏旋钮与漏动作概率；每回合阶段上限；保留战斗费用的上限与每单位最小值。
- **留在代码**：机制条件与合法性判断（`hp <= 0`、`is_hq`、`has_taunt()`、空场 / 槽位 / 费用是否够、`_attempted` 去重、`match` 分支本身、随机数流程）；`Battle.MAX_HAND`、`Battle.COUNTER_SLOTS`、`Battle.FIELD_SLOTS`、`battle.AI_HARD_CAPS` 等属于 `battle.gd` 的结构常量（不在本轮可写范围，保持原引用）。

## 3. Schema 与字段表

JSON 结构为纯嵌套对象 + 数字叶子（没有数组）。下表的「路径」省略顶层前缀；`profiles.<pid>` 表示 5 个 profile 各自一份。

### 3.1 `profiles`（每个 profile 的节奏旋钮，5 份）

路径：`profiles.<aggressive|midrange|control|combo|reactive>`，字段如下：

| 字段 | 含义 | aggressive | midrange | control | combo | reactive |
|---|---|---:|---:|---:|---:|---:|
| `order_cap` | 每半回合最多打出的指令卡张数 | 2 | 2 | 3 | 3 | 1 |
| `skill_cap` | 每半回合最多施放的**单位**主动技能次数 | 1 | 1 | 2 | 2 | 1 |
| `field_min` | 打场地牌所需的最低当前能量 | 4 | 3 | 2 | 2 | 2 |
| `counter_chance` | 反制阶段尝试埋牌的概率（`randf() > chance` 即跳过） | 0.10 | 0.30 | 0.55 | 0.20 | 1.00 |
| `leak` | 可选阶段（部署/场地/指令/反制/移动）故意漏动作的概率 | 0.05 | 0.04 | 0.03 | 0.05 | 0.06 |
| `hq_ratio` | 原 profile 元数据字段（当前代码未读取其值，保留以维持 `PROFILE_META` 结构兼容） | 0.75 | 0.45 | 0.30 | 0.40 | 0.25 |
| `move_front_max` | 我方前线已有单位数达到此值则不再前压 | 9 | 2 | 1 | 2 | 1 |
| `move_min_units` | 我方非总部单位数低于此值则不前压 | 0 | 0 | 2 | 1 | 2 |

### 3.2 `profile_fallbacks`（`PROFILE_META` 缺该 profile / 缺字段时的默认）

| 字段 | 含义 | 默认值 |
|---|---|---:|
| `skill_cap` | 单位技能上限缺省 | 1 |
| `field_min` | 场地最低能量缺省 | 2 |
| `counter_chance` | 反制概率缺省 | 0.2 |
| `order_cap` | 指令上限缺省 | 2 |
| `move_front_max` | 前线单位上限缺省 | 2 |
| `move_min_units` | 前压最低单位数缺省 | 0 |
| `leak` | 漏动作概率缺省 | 0.0 |

### 3.3 `infer`（`infer_profile()` 卡组特征推断阈值）

| 字段 | 含义 | 默认值 |
|---|---|---:|
| `counter_min_count` | 判为 reactive 的反制牌最少张数 | 2 |
| `counter_min_ratio` | 判为 reactive 的反制牌最低占比 | 0.03 |
| `control_min_avg_cost` | 判为 control 的平均费用下限 | 4.0 |
| `control_min_unit_ratio` | 判为 control 的单位占比下限 | 0.6 |
| `aggressive_max_avg_cost` | 判为 aggressive 的平均费用上限 | 3.6 |
| `aggressive_min_unit_ratio` | 判为 aggressive 的单位占比下限 | 0.6 |
| `reactive_min_field_ratio` | 判为 reactive 的场地牌占比下限 | 0.22 |
| `combo_min_concentration` | 判为 combo 的单元素集中度下限 | 0.40 |
| `combo_min_order_ratio` | 判为 combo 的指令牌占比下限 | 0.15 |
| `control_alt_min_avg_def` | 判为 control（末条兜底判据）的平均防御下限 | 5.0 |
| `control_alt_min_unit_ratio` | 同上，单位占比下限 | 0.7 |
| `control_alt_min_avg_cost` | 同上，平均费用下限 | 3.6 |

### 3.4 阶段上限与通用系数

| 字段 | 含义 | 默认值 |
|---|---|---:|
| `limits.hq_skill_cap` | 每半回合总部主动技能上限 | 1 |
| `limits.field_cap` | 每半回合打场地牌上限 | 1 |
| `limits.counter_cap` | 每半回合埋反制牌上限 | 1 |
| `payoff.min_ratio` | 国情 payoff 最低性价比（效果分 / 阈值点数），低于此值不花 | 0.8 |
| `unit_skill.attack_bonus_scale` | 单位技能选单位时的攻击力附加分系数（`attack * 系数`） | 0.1 |
| `field.aggressive_keep_energy` | aggressive 打场地后必须至少留下的能量（用于铺兵） | 2 |
| `reserve.max` | 为攻击/移动预留能量的上限 | 4 |
| `reserve.min_per_unit` | 每个还能行动的单位至少预留的能量 | 1 |
| `counter.min_energy_after` | 埋反制牌后能量必须 ≥ 此值 | 2 |
| `order.cost_penalty` | 指令评分同分时的费用惩罚（`sc -= pay * 系数`） | 0.05 |

### 3.5 `effect_score`（`_effect_score()`：主动技能 / 总部技能 / payoff 的效果分）

| 字段 | 含义 | 默认值 |
|---|---|---:|
| `damage.base` | 伤害效果基准分 | 5.0 |
| `damage.lethal_bonus` | 打死非总部单位的额外分 | 12.0 |
| `damage.profile_bonus.<pid>` | 各 profile 的伤害加分 | aggressive 2.0，control 1.0，reactive 1.0，其余 0.0 |
| `heal.base` | 治疗效果基准分 | 4.0 |
| `heal.profile_mult.<pid>` | 各 profile 的治疗倍率 | control 1.6，reactive 1.6，其余 1.0 |
| `shield.base` | 护盾效果基准分 | 4.0 |
| `shield.profile_mult.<pid>` | 各 profile 的护盾倍率 | reactive 1.7，其余 1.0 |
| `draw.value` | 抽牌效果分 | 5.0 |
| `draw.hand_limit` | 手牌 ≥ 此值不再抽牌（返回 0） | 8 |
| `ramp.value` | 涨费效果分 | 6.0 |
| `stat_mod_buff.base` | 增益/属性修正基准分 | 4.0 |
| `stat_mod_buff.value_mult` | 增益数值系数 | 1.2 |
| `stat_mod_buff.profile_bonus.<pid>` | 各 profile 的增益加分 | aggressive 3.0，combo 3.0，其余 0.0 |
| `suppress_bounce_seal.value` | 压制/弹回/封印效果分 | 6.0 |
| `execute.value` | 处决效果分 | 9.0 |
| `taunt_smoke_reduce_damage.value` | 嘲讽/烟雾/减伤主动效果分 | 3.0 |
| `sacrifice.value` | 献祭效果分 | 3.0 |
| `sacrifice.hand_limit` | 手牌 ≥ 此值不献祭 | 7 |
| `sacrifice.min_friendly` | 己方非总部单位 < 此值不献祭 | 3 |
| `blood_pact.value` | 血契效果分 | 2.5 |
| `blood_pact.min_friendly` | 己方非总部单位 < 此值不血契 | 2 |
| `recall_advocate_nightsoul.value` | 回手/护持/夜魂传递效果分 | 3.0 |
| `mark_siphon_purge.value` | 标记/汲取/驱散效果分 | 4.0 |
| `push_back.value` | 击退效果分 | 3.5 |
| `mill.value` | 磨牌效果分 | 2.0 |
| `draw_search.value` | 抽/找牌类（add_card/tutor_high/intel_pick/swap_hand/akasha）效果分 | 4.0 |
| `draw_search.hand_limit` | 手牌 ≥ 此值不打抽/找牌 | 8 |
| `equip.value` | 装备效果分 | 3.5 |
| `reset_action.value` | 重置行动效果分 | 7.0 |
| `summon.value` | 召唤效果分 | 4.0 |
| `default.value` | 未列出的 kind 的保守分 | 1.0 |

（各「己方/敌方单位数不足返回 0」的判据属机制条件，保留在 `_effect_score()` 的 if 中。）

### 3.6 `deploy`（部署评分）

#### `deploy.hold`（控制流「憋牌」`_should_hold_deploy()`）

| 字段 | 含义 | 默认值 |
|---|---|---:|
| `min_energy` | 能量低于此值不憋牌 | 3 |
| `min_friendly` | 己方非总部单位少于此值不憋牌（空场/人少不憋） | 2 |
| `max_cost_over` | 等待的大件最多允许比当前能量贵多少 | 2 |
| `min_defense_gain` | 等待的大件防御至少比当前选择高多少 | 2 |

（手牌上限 `Battle.MAX_HAND - 1` 引用 `battle.gd` 常量，保留为机制条件。）

#### `deploy.score.<pid>`（`_deploy_score()`；`default` 为未知 profile 走 `_:` 分支）

| 路径 | 含义 | 默认值 |
|---|---|---:|
| `aggressive.base` | 快攻基准分 | 12.0 |
| `aggressive.cost_weight` | 费用权重（带符号） | -2.6 |
| `aggressive.attack_weight` | 攻击权重 | 1.4 |
| `aggressive.defense_weight` | 防御权重 | 0.2 |
| `aggressive.blitz_bonus` | 带 blitz 关键词加分 | 3.0 |
| `midrange.base` | 中速基准分 | 5.0 |
| `midrange.attack_weight` | 攻击权重 | 1.0 |
| `midrange.defense_weight` | 防御权重 | 1.0 |
| `midrange.curve_weight` | 与费用曲线距离的权重（带符号） | -1.2 |
| `midrange.curve_cap` | 费用曲线取 `min(当前能量, 此值)` | 4.0 |
| `control.defense_weight` | 控制防御权重 | 1.9 |
| `control.attack_weight` | 控制攻击权重 | 0.5 |
| `control.cost_weight` | 控制费用权重 | 0.6 |
| `control.guard_bonus` | 带 guard 关键词加分 | 2.0 |
| `combo.base` | 组合技基准分 | 4.0 |
| `combo.attack_weight` | 攻击权重 | 0.8 |
| `combo.defense_weight` | 防御权重 | 0.8 |
| `combo.ability_bonus` | 有主动技能（abilities 非空）加分 | 4.0 |
| `combo.nation_element_bonus` | 元素等于本国元素加分 | 2.5 |
| `combo.other_element_bonus` | 其它非空元素加分 | 1.0 |
| `combo.reaction_step` | 每个可反应目标加分 | 3.5 |
| `combo.reaction_cap` | 反应加分上限 | 10.0 |
| `reactive.defense_weight` | 反击防御权重 | 1.7 |
| `reactive.attack_weight` | 反击攻击权重 | 0.4 |
| `reactive.cost_weight` | 反击费用权重 | 0.5 |
| `reactive.guard_bonus` | 带 guard 关键词加分 | 4.0 |
| `default.base` | 未知 profile 基准分 | 5.0 |
| `default.attack_weight` | 未知 profile 攻击权重 | 1.0 |
| `default.defense_weight` | 未知 profile 防御权重 | 1.0 |
| `default.cost_weight` | 未知 profile 费用权重（带符号） | -1.0 |

### 3.7 `order.score`（`_order_score()`：指令卡评分）

| 路径 | 含义 | 默认值 |
|---|---|---:|
| `damage.aoe.base` | `all_enemy` 伤害基准分 | 9.0 |
| `damage.aoe.value_per_target` | 每点伤害每目标系数（`value * enemy_units * 系数`） | 0.6 |
| `damage.aoe.min_targets` | 敌方非总部单位少于此值不打 AOE | 2 |
| `damage.enemy_hq.lethal` | 敌方总部可被 `enemy_hq` 伤害直接击杀时的分 | 40.0 |
| `damage.enemy_hq.aggressive_ratio` | aggressive 总部血量比例 ≤ 此值才考虑打脸 | 0.45 |
| `damage.enemy_hq.aggressive_base` | 上述打脸的基准分（再加 `value`） | 8.0 |
| `damage.no_units.lethal` | 场上无单位可打、对总部斩杀时的分 | 40.0 |
| `damage.no_units.base` | 场上无单位可打、非斩杀打总部的基准分（再加 `value`） | 6.0 |
| `damage.single.base` | 普通单体伤害基准分 | 6.0 |
| `damage.single.lethal_bonus` | 打死非总部单位的加分 | 12.0 |
| `damage.single.profile_bonus.<pid>` | 各 profile 的单体伤害加分 | midrange 2.0，control 2.0，其余 0.0 |
| `execute.value` | 处决指令分（目标合法性成立时） | 10.0 |
| `suppress_bounce_seal.base` | 压制/弹回/封印基准分 | 5.0 |
| `suppress_bounce_seal.profile_bonus.<pid>` | 各 profile 的加分 | reactive 3.0，其余 0.0 |
| `heal.group.base` | 群体/总部治疗基准分 | 4.0 |
| `heal.group.value_mult` | 群体治疗数值系数 | 0.5 |
| `heal.group.safe_hq_ratio` | 己方无掉血且敌方总部血量比例 > 此值 → 不群疗 | 0.6 |
| `heal.single.base` | 单体治疗基准分 | 5.0 |
| `heal.single.value_mult` | 单体治疗数值系数 | 0.6 |
| `heal.single.profile_bonus.<pid>` | 各 profile 单体治疗加分 | control 3.0，reactive 3.0，其余 0.0 |
| `shield.base` | 护盾指令基准分 | 4.0 |
| `shield.value_mult` | 护盾数值系数 | 0.6 |
| `shield.profile_bonus.<pid>` | 各 profile 护盾加分 | reactive 4.0，其余 0.0 |
| `draw.hand_max` | 手牌 ≥ 此值不打抽牌 | 6 |
| `draw.low_hand` | 手牌 < 此值视为低手牌 | 3 |
| `draw.low_hand_base` | 低手牌抽牌基准分（再加 `value`） | 8.0 |
| `draw.normal` | 中等手牌抽牌分 | 3.0 |
| `ramp.base` | 涨费指令基准分（再加 `value`） | 5.0 |
| `stat_mod_buff.attack_base` | 攻击增益基准分 | 4.0 |
| `stat_mod_buff.attack_value_mult` | 攻击增益数值系数 | 1.4 |
| `stat_mod_buff.profile_bonus.<pid>` | 各 profile 增益加分 | aggressive 3.0，combo 3.0，其余 0.0 |
| `stat_mod_buff.other_stat` | 非攻击属性增益分 | 3.0 |
| `summon.value` | 召唤指令分 | 4.0 |
| `reduce_damage_smoke_taunt.by_profile.<pid>` | 减伤/烟雾/嘲讽指令按 profile 的分 | reactive 5.0，其余 2.0 |
| `reduce_damage_smoke_taunt.default` | 未知 profile 的缺省分 | 2.0 |
| `default.value` | 未列出的指令 kind 的保守分 | 1.5 |

### 3.8 `move.score`（`_move_score()`：选择前压单位）

| 路径 | 含义 | 默认值 |
|---|---|---:|
| `aggressive.attack_weight` | 攻击力权重 | 2.0 |
| `aggressive.attack_stat_weight` | 攻击力面板再加权的权重 | 1.0 |
| `midrange.attack_weight` | 攻击力权重 | 1.5 |
| `midrange.hp_weight` | 当前血量权重 | 0.5 |
| `control.hp_weight` | 当前血量权重 | 1.5 |
| `control.attack_weight` | 攻击力权重 | 0.3 |
| `combo.attack_weight` | 攻击力权重 | 1.0 |
| `combo.hp_weight` | 当前血量权重 | 0.4 |
| `combo.same_element_penalty` | 与前线友军同元素时的加分（带符号，即扣分） | -4.0 |
| `combo.different_element_bonus` | 与前线友军不同元素时的加分 | 5.0 |
| `reactive.hp_weight` | 当前血量权重 | 1.4 |
| `reactive.guard_taunt_bonus` | 带守护/嘲讽时的加分 | 6.0 |
| `default.attack_weight` | 未知 profile 攻击权重 | 1.0 |
| `default.hp_weight` | 未知 profile 血量权重 | 0.5 |

### 3.9 `attack.value`（`_attack_value()`：选择攻击者/攻击动作价值）

| 路径 | 含义 | 默认值 |
|---|---|---:|
| `base_damage_weight` | 基础期望伤害权重 | 1.6 |
| `lethal_hq` | 一击击杀敌方总部的直接返回分 | 1000.0 |
| `hq_damage_weight` | 非斩杀打总部的伤害权重 | 1.2 |
| `hq_damage_mult.<pid>` | 各 profile 非斩杀打总部的伤害倍率 | aggressive 1.15，其余 1.0 |
| `lethal_unit_bonus` | 一击打死非总部单位的加分 | 25.0 |
| `risk.chip_threshold` | 反击方攻击力 ≥ 己方血量 × 此比例时计入擦伤风险 | 0.6 |
| `risk.lethal_risk.<pid>` | 反击方攻击力 ≥ 己方血量时的风险扣分 | control 12.0，reactive 12.0，其余 3.0 |
| `risk.chip_risk.<pid>` | 达到 `chip_threshold` 但未达致死线时的风险扣分 | control 4.0，reactive 4.0，其余 1.0 |
| `hq_press_bonus.<pid>` | 目标为敌方总部时的加分 | aggressive 6.0，其余 0.0 |

### 3.10 `attack.threat`（`_threat()`：单位威胁分）

| 字段 | 含义 | 默认值 |
|---|---|---:|
| `attack_weight` | 攻击力权重 | 3.0 |
| `hp_weight` | 当前血量权重 | 0.35 |
| `high_attack_threshold` | 攻击力 ≥ 此值视为高攻 | 4 |
| `high_attack_bonus` | 高攻额外加分 | 2.0 |
| `ready_skill_bonus` | 有可用主动技能加分（只加一次） | 3.0 |
| `guard_bonus` | 带守护（is_guard）加分 | 1.0 |
| `taunt_bonus` | 带嘲讽（has_taunt）加分 | 1.5 |
| `reactive_aura_bonus` | 身上有可被我方引爆的元素附着加分（只加一次） | 2.0 |

（`atk >= 高攻阈值` 里的 4 是阈值已表化；`atk` 仍由 `int(battle.stat_of(...))` 取得，属机制。）

### 3.11 `attack.press_hq`（`_should_press_hq()`：是否压总部）

| 字段 | 含义 | 默认值 |
|---|---|---:|
| `low_hq_ratio` | 敌方总部血量比例 ≤ 此值 → 压脸 | 0.25 |
| `aggressive_hq_ratio` | aggressive 专属：敌方总部血量比例 ≤ 此值且… | 0.45 |
| `aggressive_max_enemy_units` | aggressive 专属：…敌方非总部单位数 ≤ 此值 → 压脸 | 2 |

（「对面场上没人」「本轮齐射伤害 ≥ 总部血量」「独占前线且打不死任何单位」「己方牌库抽空」四条仍为代码里的机制条件。）

### 3.12 `attack.damage_target`（`_pick_damage_target()`：伤害效果选目标）

| 字段 | 含义 | 默认值 |
|---|---|---:|
| `hq_base` | 对总部的基础目标分 | 2.0 |
| `hq_lethal` | 伤害 ≥ 总部血量的目标分 | 60.0 |
| `hq_low_ratio` | 总部血量比例 ≤ 此值 → 低血目标分 | 0.35 |
| `hq_low_score` | 低血总部的目标分 | 8.0 |
| `unit_base` | 对非总部单位的基础分（再加 `_threat()`） | 6.0 |
| `unit_lethal_bonus` | 伤害 ≥ 单位血量的加分 | 25.0 |
| `unit_taunt_bonus` | 目标带嘲讽的加分 | 6.0 |

## 4. 改了哪些函数（`src/core/ai_brain.gd`）

### 4.1 新增常量 / 加载层

- 新增 `WEIGHTS_TABLE_PATH`、`WEIGHTS_VERSION`、`PROFILE_TEXT`、`DEFAULT_WEIGHTS`（原 `PROFILE_META` 的数值 + 全部外置字面量）。
- 删除原 `const PROFILE_META`，改为 `static var PROFILE_META`（合并后的生效值）；新增 `static var _weights_cache`、`_weights_loaded`。
- 新增静态方法：`_static_init()`、`weights_table_path()`、`default_weights()`、`effective_weights()`、`merge_weights()`、`load_weights_from()`、`_merge_weights()`、`_is_number()`、`_ensure_weights_loaded()`、`_weights()`、`_build_profile_meta()`。
- `_init()` 开头调用 `_ensure_weights_loaded()`。

### 4.2 改为读表的函数（括号内为读取的段）

| 函数 | 读取的权重段 | 说明 |
|---|---|---|
| `infer_profile()` | `infer.*` | 6 组卡组特征推断阈值 |
| `_pick_payoff()` | `payoff.min_ratio` | 国情 payoff 最低性价比 |
| `_pick_hq_skill()` | `limits.hq_skill_cap` | 总部技能每回合上限 |
| `_pick_unit_skill()` | `profile_fallbacks.skill_cap`、`unit_skill.attack_bonus_scale` | 单位技能上限与攻击力附加分 |
| `_effect_score()` | `effect_score.*` | 全部主动效果打分与手牌/单位数阈值 |
| `_should_hold_deploy()` | `deploy.hold.*` | 控制憋牌 4 个阈值 |
| `_deploy_score()` | `deploy.score.*` | 5 个 profile + default 的部署公式 |
| `_pick_field()` | `limits.field_cap`、`profile_fallbacks.field_min`、`field.aggressive_keep_energy` | 场地上限/最低能量/快攻留费 |
| `_reserve_for_combat()` | `reserve.max`、`reserve.min_per_unit` | 战斗预留能量上限与每单位预留 |
| `_pick_counter()` | `limits.counter_cap`、`profile_fallbacks.counter_chance`、`counter.min_energy_after` | 反制上限/概率/留能量 |
| `_pick_order()` | `profile_fallbacks.order_cap`、`order.cost_penalty` | 指令上限与同分费用惩罚 |
| `_order_score()` | `order.score.*` | 全部指令 kind 打分与手牌阈值 |
| `_pick_move()` | `profile_fallbacks.move_front_max`、`profile_fallbacks.move_min_units` | 前压人数/单位数阈值 |
| `_move_score()` | `move.score.*` | 5 个 profile + default 的移动打分 |
| `_attack_value()` | `attack.value.*` | 伤害、斩杀、总部倍率、反击风险、快攻压脸加分 |
| `_threat()` | `attack.threat.*` | 威胁分全部权重与高攻阈值 |
| `_should_press_hq()` | `attack.press_hq.*` | 压总部血量比例与快攻单位数阈值 |
| `_leak()` | `profile_fallbacks.leak` | 漏动作概率缺省 |
| `_pick_damage_target()` | `attack.damage_target.*` | 伤害目标选择分 |

### 4.3 未改动的函数 / 接口

- 对外公开 API：`decide()`、`decide_phase()`、`resolve_profile()`、`infer_profile()`、`describe_profile()`、`all_profiles()`、`pick_attack_target()`、`ordered_attack_candidates()`、`rank_attack_targets()`、`pick_order_target()`、`reset_turn_state()`、`mark_attack_failed()` 的签名与逻辑流程均不变。
- 常量 `ACTION_ORDER`、`LEAK_PHASES`、`PROFILE_IDS`、`DEFAULT_PROFILE` 不变。
- 纯机制函数不变：`_append_units()`、`_pick_effect_target()`、`_pick_friendly_target()`、`_has_damaged_friendly()`、`_friendly_lost_hp()`、`_friendly_count()`、`_enemy_unit_count()`、`_nation_element()`、`_deck_cards()`、`_profile_from_enemy_table()`、`_est_damage()`、`_sort_by_threat()`、`_holds_front_alone()`、`_can_kill_any_unit()`。
- `battle.gd` 对 `AIBrain.PROFILE_META`、`AIBrain.PROFILE_IDS`、`AIBrain.ACTION_ORDER`、`AIBrain.new(seed)` 的读取全部原样可用。

## 5. 验证

环境：`C:\Users\LD\Desktop\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe`，`--headless --path . --script res://tests/<file>.gd`。

| 验证项 | 结果 |
|---|---|
| `tests/ui_ai_step_test.gd`（12 项，含 10-seed BASELINE） | **PASS**，`CHECKS=12 FAILS=0 EXPECTED=12`；`[2]` 10 个 seed 的 outcome/turn 与改动前基线逐一致 |
| `tests/ai_weights_test.gd`（新增，32 项） | **PASS**，`CHECKS=32 FAILS=0 EXPECTED=32`（表存在/无 BOM/合法 JSON/version、5 profile 齐全、schema 无缺键/无多键、表值==代码默认、运行时生效权重==默认、PROFILE_META 兼容、缺表/坏表/空路径/空表/类型错回落、显式 0、未知 key、深拷贝、10-seed run_auto 基线） |
| `tools/ai_profile_check.gd`（82 项，AI 流派契约/行为差异/技能上限/日志） | **PASS**，`CHECKS=82 FAILS=0 EXPECTED=82` |
| 全量 `tests/*_test.gd`（逐份循环，见下） | 见下方「全量结果」 |

### 5.1 全量结果

全量按 `tests/*_test.gd` 逐份运行（每份独立 Godot 进程、单份 40~45s 超时保护；未使用 `run_tests.bat` / `preflight.ps1`）：

- 共 **47** 份测试（原有 46 份 + 本轮新增 `ai_weights_test.gd`）。
- **46 份 PASS**（含 `ai_guard_test`、`ai_order_test`、`ai_weights_test`、`ui_ai_step_test` 及全部 ui_* / save_* / effect_* 等）。
- **1 份 FAIL：`tests/effect_kinds_test.gd`**（`CHECKS=15 FAILS=1`，仅 `[6]` 失败：「KINDS 里每种 kind 在 battle.gd 都有 `\"kind\":` 分支（缺 35…）」）。
  - 这是**并发改动**导致的：另一名智能体在同一工作区拆 `src/core/battle.gd`（`git diff --stat` 显示 battle.gd 已 -1479/+119 行，新增 `src/core/effect_rules.gd` 等），把原 `battle.gd` 的 35 个 `"kind":` 分支搬走了；该测试仍要求分支字面量出现在 `battle.gd` 源码里。
  - 与本轮改动（`ai_brain.gd` / `ai_weights.json` / `ai_weights_test.gd` / 文档）无关；本轮未触碰 `battle.gd`、`effect_kinds_test.gd`、`effect_rules.gd`。合并/验收时需由拆 battle 的那一路同步更新该测试或在其新归属文件里满足断言。

AI 相关验证（均在本轮改动后运行，全部 PASS）：

- `ai_guard_test.gd` 15/15 PASS
- `ai_order_test.gd` 20/20 PASS
- `ai_weights_test.gd` 32/32 PASS（新增）
- `ui_ai_step_test.gd` 12/12 PASS（10-seed BASELINE 原样）
- `tools/ai_profile_check.gd` 82/82 PASS（工具，不计入 `tests/*_test.gd`）

## 6. 已知说明与后续

1. `profiles.<pid>.hq_ratio` 在数据化前就未被当前 `ai_brain.gd` 读取；本轮按「原样外置」保留在表与 `PROFILE_META` 中，避免外部工具结构变化。若后续确认是死字段，可另开一轮删除。
2. 表里的 `/` 默认值刻意与数据化前字面量一致（含浮点常量），因此当前结果逐字等价；之后调权重只改 JSON，并需同步重抓 `tests/ui_ai_step_test.gd` / `tests/ai_weights_test.gd` 的 BASELINE（两份表的 10 个 seed 必须保持一致）。
3. 本轮未改动 `tests/ui_ai_step_test.gd`、`tools/` 或 `battle.gd`；所有测试兼容性通过「表默认值 == 原字面量」与「`PROFILE_META` 静态变量保持原结构」实现。
