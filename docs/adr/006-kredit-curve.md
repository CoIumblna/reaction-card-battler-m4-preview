# ADR-006：Kredit 曲线与国情点经济

- 状态：**已采纳**（按实现回填，2026-12-20）
- 日期：2026-12-20
- 关联：`src/core/battle.gd`（`KREDIT_CAP` / `_begin_turn` / `charge_event` / `payoff_options` / `use_nation_payoff`）、`data/tables/nations.json`、`tests/nation_payoff_test.gd`、`tools/balance_sim.gd`、`docs/第二十二轮-平衡调优报告.md`

## 背景

- 玩法骨架参考 KARDS：指挥点（Kredit）每回合涨上限、回合内花、不跨回合存。
- 初始只有 Kredit 一个资源，七国差异全靠卡牌，国家特色不够鲜明；于是 M4 加了**国情点**（`nation_charge`）。
- 两个经济必须互不打架：Kredit 管「这一回合花多少」，国情点管「长线攒一条国家特色的大招」。

## 决策

### 1. Kredit 曲线

| 项 | 值 | 位置 |
|---|---|---|
| 上限 | `KREDIT_CAP := 12` | `battle.gd:17` |
| 增长 | `max_energy = min(max_energy + 1, KREDIT_CAP)`，`energy = max_energy` | `_begin_turn` :639-641 / `_enemy_turn` :1005-1006 |
| 起始 | `max_energy = 0` → 第 1 回合只有 1 点 | `start_battle` :184-186 |
| 不保留 | 回合开始时直接覆盖为 `max_energy`，没花完的作废 | 同上 |
| 额外加费 | `energy = mini(KREDIT_CAP, energy + n)`（effect 可以给/扣点） | :5001-5003 |
| 起手 | 先手 4 张（`FIRST_HAND`）/ 后手 5 张（`SECOND_HAND`），手牌上限 9（`MAX_HAND`） | :14-16、:604-605 |
| 先手第一回合 | **不抽牌**（`if turn == 1 && first_move == "player": return`；敌方同理 :1008） | :644、:1008 |

说人话：每回合你的指挥点上限 +1，到 12 封顶；回合开始回满、回合结束清零。
先手第 1 回合只 1 点、也不多抽；后手起手多 1 张。

### 2. 国情点（`nation_charge`）

| 项 | 值 |
|---|---|
| 上限 | `max_charge`，7 国全部 = 6 |
| 来源 | 按 `nations.json` 的 `charge_rules`：`{"event": "...", "value": n}`，事件触发时 `charge_event(owner, event, amount=1)` 累加 |
| 通用规则 | 7 国都有 `turn_start +1`（每回合自动 +1） |
| 国家特色事件 | 蒙德 `move_front / recall / swap_hand` +1；璃月 `ramp` +1；稻妻 `seal_enemy` +1；须弥 `draw2 +2 / discard2 +1`；枫丹 `counter_trigger / suppress_enemy / advocate` +1；纳塔 `ally_death / nightsoul_return` +1；至冬 `equip / intel / doctrine` +1 |
| 消费档位 | `payoffs[].threshold`：每国 3 点与 6 点两档；枫丹多一档 4 点（3 休庭 / 4 有罪判决 / 6 终审） |
| 点数清不清 | **不清**。国情点是长线资源，跨回合保留（区别于 Kredit） |
| 可用性 | `payoff_options(owner)` 给出 `{threshold, name, desc, affordable, times}`；UI 点亮按钮 / AI 按 `affordable` 挑 |
| 上限溢出 | `charge_event` 用 `clampi(..., 0, maxc)`，`amount=99` 也只到 6 |

### 3. 结算顺序（踩过的坑）

旧写法「先扣点、再结算」，而且**忽略了 `_apply_effect_on_targets` 的返回值**。
后果：己方场上没有非 HQ 友军时，璃月/至冬/纳塔的 3 点档按钮是亮的，点了 → 点数照扣、效果一点没发生（`_auto_target` 返回 null → 目标集为空 → `return false`）。

修法（`use_nation_payoff` :536-560）：
1. 先扣点、记 `nation_claimed`、`_payoff_depth += 1`（注释里说明：必须保留「先扣」的语义，否则枫丹「辩护」自己会 `charge_event` 把花的点赚回来 = 白嫖）
2. 调 `_apply_effect_on_targets(...)`
3. **`applied == false` → 全额退还 + 回滚 claimed**（当作没发生过）

回归测试：`tests/nation_payoff_test.gd`（42 项）。

### 4. 平衡口径

- `tools/balance_sim.gd` 默认跑**真实牌组**（`--deck-a/--deck-b` 可指定，镜像对局则不带参数）；`--games` 默认 100、`--seed` 默认 42、`--max-turns` 默认 40。
- 2026-12-20 快照：玩家胜率约 50–53%，先手方 ~60% 上下，平均回合 ~10–15。
- 详见 `docs/第二十二轮-平衡调优报告.md`（57 张单位卡属性上调、24 条特效修正、6 国国情微调、2 套牌组各 3–4 张换卡）。

## 备选/否决

- **国情点每回合清空**：玩家不敢攒 → 国家特色弱 → 否决，改为跨回合保留。
- **取消 Kredit 只留一种资源**：七国差异会被压平 → 否决。
- **国情点上限 10+**：6 点档都能拖到很晚，节奏慢 → 定 6。
- **先手补偿（多抽/多点）**：实测先手本来就偏高，没加 → 否决。

## 后果

- 正面：两层资源节奏不同（短回合 vs 长线），七国有可感知的玩法差异；国情点给「3 点即可用」的兜底档，不至于全期空置。
- 负面 / 待办：
  - 先手胜率仍偏高（~60%），`docs/balance-report.md` 里记录的「先手补偿」待议；
  - 6 点档在快局里经常到结束都刷不出来（部分国家只能用到 3 点档）；
  - 数值改动的入口只有 `nations.json` + `KREDIT_CAP`，改完记得重跑 `balance_sim` 与 `tests/nation_payoff_test.gd`。
