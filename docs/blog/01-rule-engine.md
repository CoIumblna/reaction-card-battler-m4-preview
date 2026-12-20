# 技术博客 1 · 把 827 张卡牌塞进一个规则引擎

> 本项目（《反应卡牌对决》）的牌库：**827 张卡牌 / 1385 条特效 / 46 种 effect kind**。
> 这么多卡，`src/core/battle.gd` 里**没有一张卡的名字** —— 全靠「效果表 + kind 分发」。

## 1. 数据结构：卡 → 特效 → kind

```
data/tables/cards.json    每张卡：id / name / type / cost / nation / element / desc / effects(或 abilities)
data/tables/effects.json  每条特效：{kind, value?, scope?, trigger?, also?, ...}
```

一张卡由 `effects`（指令/场地）或 `abilities`（单位，`[{effect_id, trigger, cost?}]`）指向 `effects.json` 的条目。
引擎只认 `kind`：

```gdscript
match str(e.get("kind", "")):
    "damage":  ...
    "shield":  ...
    "stat_mod": ...
    "chain":   ...
    ...
```

新增一种效果 = 在 `effects.json` 里写一条、在分发里加一个分支；**不用改卡牌定义**。

## 2. 一个 effect 的字段

| 字段 | 作用 |
|---|---|
| `kind` | 分发键（46 种） |
| `value` | 主体数值（伤害/护盾/攻数…） |
| `scope` | 作用域：`self` / `enemy_unit` / `all_enemy` / `friendly_unit` / `all_friendly` / `enemy_hq` / `standby` … |
| `trigger` | 单位技能触发时机：`on_deploy` / `on_attack` / `on_destroyed` / `turn_start` / `on_damaged` / `passive` / `active` |
| `also` | 一条特效的附带效果数组（同 kind 语言） |
| `status` / `element` / `duration` … | 按 kind 取用 |

示例（简化）：

```json
{"id": "e_overload", "kind": "damage", "value": 2, "scope": "all_enemy", "trigger": "on_deploy"}
```

## 3. 新机制的 12 个 kind

为了让各国玩法有记忆点，M4 后段新增 12 种 kind（共 56 张卡用到）：

`chain`（连锁）/ `push_back`（击退）/ `drain`（吸血）/ `siphon`（吸取）/ `taunt`（守域）/ `purge`（净化）/ `element_shift`（元素染色）/ `aura_drain`（抽附着）/ `blood_pact`（自伤换攻）/ `mirror`（镜像复制）/ `steal_buff`（偷 buff）/ `reflect`（反弹）。

设计约束：12 种新机制合计用 64 次，纯 damage 卡 ≤ 12 张（实际 4 张，都是 lore 上确实只有火力的卡）。

## 4. 测试怎么防回归

- `tools/validate_data.gd`：结构校验（字段存在、kind 在枚举里、scope/trigger 合法、数字一致）。
- `tools/effect_dispatch_check.gd`：**每个 kind 都有分发分支**（防止「写了 effect 但引擎不认」）。
- `tests/effect_test.gd` 等 43 个测试文件：`run_tests.bat` 一把跑完（末行 `ALL GREEN`）。
- `docs/卡牌归类.md`：3800+ 行的卡池索引，由 `tools/gen_card_index.py` 从数据生成（不手写、不漂移）。

## 5. 两个真事

**① 「power 与 value 不一致 220 张」**
卡面右下角的大数字（`power`）与实际结算用的 `effect.value` 曾经对不上 —— 玩家按卡面决策、引擎按另一套数结算。
后来统一以 `value` 为准，批量修正 220 张（`docs/M4数据整改交付报告.md`）。

**② 死 kind**
有人加过 `buff` 作为 `kind`（22 张），但 `EFFECT_KINDS` 里根本没有这个值 → 这些卡永远不会生效。
`effect_dispatch_check` 就是为了让这类「写了但不分发」的错在 CI 里立刻红。

## 小结

数据驱动不是「把数据放 JSON」这么简单，而是：**一张卡 = 数据 + 一个 kind 分支 + 一条校验**。
827 张卡能维护住，靠的是「生成 → 校验 → 测试 → 索引」这条链，不是靠记性。
