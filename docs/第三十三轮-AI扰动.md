# 第三十三轮 · AI 拟人扰动（施工报告）

> 范围：`src/core/battle.gd`（只加 1 个字段）、`src/core/ai_rules.gd`（噪声本体）、`tools/balance_sim.gd`（`--noise`）、新增 `tests/ai_noise_test.gd`、本文档、`docs/AGENT-MEMORY.md` 末尾追加一节。
> 没碰 UI / 数据 / 其它测试断言；没有 git commit / push。
> 抓数时间：2026-12-26 02:02–02:32（Asia/Shanghai），本机 Godot 4.7.2 stable console headless。

## 1. 做了什么

给 AI 加了一个「拟人随机扰动」旋钮 `Battle.ai_noise`：每一步 AI 照旧决策完之后，以 `ai_noise` 的概率**打岔**——
- 一半机会**换一个操作**：目前只支持 `attack` —— 把这一步原本的 `(attacker, target)` 换成随机另一组合法攻击（仍走原来的执行口，照常扣行动、写动作流水）；
- 否则**这次不做了**：直接放弃这一步（`_ai_do` 返回 `false`，`ai_step` 照常推进阶段）。

`ai_noise = 0.0`（默认）= 关，行为和旧代码逐位一致；`1.0` = 每一步都打岔（标准开局下等效于 AI 全程不做动作，见 §4）。

## 2. 参数与开关

| 位置 | 名称 | 默认 | 语义 |
|---|---|---|---|
| `src/core/battle.gd:72` | `var ai_noise: float = 0.0` | `0.0` | AI 每步打岔的概率（0=关，旧行为；1=每步都打岔）。紧挨 `ai_sides` 声明。 |
| `tools/balance_sim.gd:36-37` | `--noise P` | `"0"` | float，`float(str(args.get("noise", "0")))` 解析；每局 `b.setup(...)` 之后写 `b.ai_noise = noise`（:115-116）；头行打印 `noise=...`（:93-94）。 |

- UI、数据、其它 tools 默认都不设 `ai_noise` → 默认值 0.0，行为不变。任何调用方（UI / 工具 / 测试）都可以在 `setup()` 之后自行写 `battle.ai_noise = x`。
- 运行时改 `ai_noise` 立即生效（只影响之后掷的骰；RNG 不重置）。

## 3. 精确语义（`src/core/ai_rules.gd`）

`_ai_do(brain, side, phase)`（:131）：
1. `act = brain.decide_phase(b, side, phase)`；空字典 → `return false`（不掷骰）。
2. **只有 `b.ai_noise > 0.0` 才进噪声段**：`act = _ai_noise_inject(brain, side, act)`；返回空字典 → `return false`；否则拿着（可能换过的）`act` 继续 `_brain_to_request(act)` + `match` 执行，与旧路径完全一样。
3. `ai_noise <= 0.0` 时整段跳过：不建 RNG、不消耗随机数、`act` 原样往下走。

**噪声 RNG**（`_ai_noise_rng_for(brain)`，:168）：
- 噪声专用 `RandomNumberGenerator`，与牌局 `b.rng`、`AIBrain._rng` 都分开 → 同 seed 下 noise>0 不改变洗牌/先手/发牌，改的只是 AI 选择。
- 懒创建；首次使用（或 `AIBrain` 被 `setup()` 重建、或 `b.ai_seed` 被改）时播种：
  `seed = (b.ai_seed * 2654435761 + 0x9E37) & 0x7FFFFFFFFFFFFFFF`（`b.ai_seed = seed_value * 7919 + 13`，固定盐）。
- 一局一脑：`setup()` 把 `_ai_brain` 置空，下一次 `_ai_noise_rng_for(新脑)` 检测到引用变了就换新 RNG 并重新播种 → 同一个 Battle 对象再次 setup 也不会延续上一局的随机流。

**打岔判定**（`_ai_noise_inject(brain, side, act)`，:183）：
```
rng.randf() < b.ai_noise ？ 否 → 原样返回 act
是（打岔）→ rng.randf() < 0.5 ？ 是 → 尝试换一个操作（_ai_noise_swap_attack）
                                否 → 返回 {}（这次不做了）
```

对某个「`decide_phase` 返回了非空 `act`」的步骤，记 `P = ai_noise`：

| 结果 | 概率 | 说明 |
|---|---|---|
| 原样执行 | `1 - P` | 唯一会消耗第 1 次 `randf()` 且不继续的分支 |
| 这次不做了 | `P * 0.5` | 任何动作类型都适用 |
| 换成另一组随机合法攻击并执行 | `P * 0.5` | 仅 `act.action == "attack"` 且候选池非空；否则并回「不做了」 |

- 非 attack 动作（deploy / order / field / move / skill / hq_skill / payoff / counter）：打岔后那一半「换操作」必然换不了 → 实际「不做」概率 = `P`。
- attack：`P * 0.5` 换、`P * 0.5` 不做。
- 空转的阶段（`decide_phase` 返回 `{}`）不掷骰；`ai_noise=1.0` 时只有「本来有动作可做」的步骤才会打岔。

**「换一个操作」候选池**（`_ai_noise_swap_attack(brain, side, act, rng)`，:199）：

1. `act.action != "attack"` → 返回 `{}`。
2. 遍历 `b.units_on_board(side)`（`Board.LINES` + 座位序，稳定顺序）里的攻击手 `u`：跳过 `u == null`、`u.is_hq`、`u.hp <= 0`；跳过 `brain._failed_attackers.has(u.get_instance_id())`（与 `AIBrain._pick_attack` 同一条「本半回合试过打不出去就不再挑」规则）。
3. 先取 `legal: Array[Unit] = b.legal_attacks(u)`（合法性唯一真源，空则跳过），再遍历 `brain.ordered_attack_candidates(b, u, side)`（与正常攻击同源）。
4. 目标 `t` 过滤：非空、`t.hp > 0`、`t != u`（不能打自己）、`t.owner != side`（不攻击我方）、`legal.has(t)`（确实合法，含守域/烟幕/隐蔽/守护/射程/能量等全部判据）。
5. 排除原动作的 `(attacker, target)` 组合 —— 「换一个」不算原样。
6. 池为空 → `{}`（调用方退回「这次不做了」）；否则等概率 `pairs[rng.randi_range(0, pairs.size() - 1)]` 挑一对 → 返回 `{"action": "attack", "attacker": u, "target": t}`。

返回的 `act` 仍由原 `_ai_exec_attack` → `b._ai_act(side, req, "attack")` 落地（代理调用、成功动作流水 `ai_action_log` 照记）；被换过的攻击手不再受 `_failed_attackers` 影响以外的任何限制，也不预支行动。

## 4. 边界与取舍

- **`ai_noise == 0.0` 逐位一致**：`_ai_do` 的噪声段在 `if b.ai_noise > 0.0` 之内；`ai_step` 的 payoff 提前插入/阶段推进、`run_auto`、`_ai`、`_ai_exec_*` 一行没动。`_noise_rng` 在 noise=0 时保持 `null`（测试直接断言）。`ui_ai_step_test` 的 10-seed BASELINE、`ai_profile_check` 82 项、`ai_weights_test` 32 项全绿；`balance_sim --games 200 --seed 42 --noise 0` 与改前逐项一致（见 §6）。
- **不是每一步都消耗噪声 RNG**：只有 `decide_phase` 返回非空 `act` 的步骤才 roll。因此「同 seed 同 noise 完全可复现」依赖的是同一个决策路径产生同样多的 roll 次数（这是同 seed 复现的自然含义）。
- **`noise=1.0` 的生效范围**：标准开局（双方只有 HQ、场上没有非 HQ 单位）下，deploy/order 等非 attack 动作 100% 被打岔掉，AI 从不部署单位 → 没有己方非 HQ 单位 → 候选池始终为空 → 攻击也换不了 → `ai_action_log` 空、`ai_usage()` 全 0、连代理 `_ai_act` 都没被调用（`_ai_agent_calls == 0`）。回合照常推进，牌库照常抽空/疲劳照常结算：`tests/ai_noise_test.gd` 用 16 张纯单位牌组 seed 20261201 跑到 `WIN / turn 17 / turn_serial 34`，`run_auto(30)` 用时约 20–40 ms。
  **例外**：若棋盘上已预置「己方非 HQ、活着、有合法目标」的单位（快照/特殊模式/白盒棋盘），`noise=1.0` 下那一半「换一个操作」会成功 → 仍会出现攻击。即「1.0=每步都打岔」，不是「1.0=禁用 AI」；「一步动作都不做」是常规开局状态下的结果。
- **`payoff` 提前插入**：`ai_step` 开头的 `b._ai_do(brain, side, "payoff")` 也经过打岔（可能放弃这次国情值消费，或换成一次随机攻击）；紧接着的阶段循环走到 `"payoff"` 时还会再问一次（多一次 roll）。可接受，不形成循环。
- **换不了 → `return false` 不卡死**：`ai_step` 把该阶段视为无动作并 `_ai_phase += 1`（或转头走 `_ai_end_phase`）；`_ai()` 同步路径的 `inner while` 遇 `false` 直接 `break`。没有新增任何循环。
- **概率范围**：`ai_noise <= 0`（含负）等于关；`ai_noise >= 1` 等价于 1（`randf() ∈ [0,1)` 恒小于它）；NaN 走 `> 0.0` 为 false → 等于关。不夹取、不报错。
- **`_failed_attackers`**：换操作只「读」这个字典（不选已失败攻击手），不写；被换的攻击不是原 `decide_phase` 选的那一对，但执行仍走 `_ai_exec_attack`，全候选失败时照旧 `mark_attack_failed`。
- **复用同一 Battle 对象**：噪声 RNG 随重建的 `AIBrain` 换新并重新播种（测试直接比对 `RandomNumberGenerator.state`）；但 `Battle.setup()` 原本就不复位 `first_move` 等全部状态，所以「同一个对象 setup 两次整局重放」不在本轮可复现契约内（既有行为，与本轮噪声无关）。可复现契约是：**新开一局 + 同 seed + 同 noise → 逐位一致**。
- **随机源隔离**：噪声 RNG 只由 `ai_seed` 播种，与 `b.rng` / `AIBrain._rng` 分开；同一 seed 下 noise 只改变 AI 的选择，不改变洗牌/先手/抽牌序列。

## 5. 改动清单

| 文件 | 位置 | 改动 |
|---|---|---|
| `src/core/battle.gd` | :72 | 加 `var ai_noise: float = 0.0  ## 【拟人扰动】…`（仅此 1 行） |
| `src/core/ai_rules.gd` | :8-13 | 噪声 RNG 状态：`_noise_rng` / `_noise_brain` / `_noise_rng_seed` |
| `src/core/ai_rules.gd` | :135-140 | `_ai_do` 里 `if b.ai_noise > 0.0: act = _ai_noise_inject(...)`；空则 `return false` |
| `src/core/ai_rules.gd` | :166-174 | `_ai_noise_rng_for(brain)`：懒创建 + 固定盐 + 一局一脑重播种 |
| `src/core/ai_rules.gd` | :177-189 | `_ai_noise_inject`：打岔 50/50 分支 |
| `src/core/ai_rules.gd` | :192-225 | `_ai_noise_swap_attack`：合法攻击候选池（见 §3） |
| `tools/balance_sim.gd` | :15-16, :36-37, :93-94, :115-116 | 文档注释、`--noise` 解析、头行 `noise=...`、每局 `b.ai_noise = noise` |
| `tests/ai_noise_test.gd` | 新建 | `EXPECTED_CHECKS := 27` |
| `docs/第三十三轮-AI扰动.md` | 新建 | 本文档 |
| `docs/AGENT-MEMORY.md` | 末尾追加 | 第三十三轮小节 |

没有改：`ai_brain.gd`、`ai_step()` 本体、`run_auto`、UI、数据表、既有测试的断言/常量。

## 6. 测试 `tests/ai_noise_test.gd`（27 项）

运行：`& $env:GODOT --headless --path . --script res://tests/ai_noise_test.gd`
实测输出尾行：`CHECKS=27 FAILS=0 EXPECTED=27` / `PASS`（本机约 38 s，限 90 s；纯单位 16 张牌组 `run_auto(30)`，共跑约 24 局 + 2 个白盒棋盘）。

| 段 | 覆盖 | 关键结果 |
|---|---|---|
| [1] 默认/0.0 | 新建 Battle `ai_noise == 0.0`；`seed 20261201 / 20261205` 各跑「不设置」+「显式 0.0」两遍，比完整指纹（outcome / turn / first_move / turn_serial / 代理调用数 / 拒绝数 / usage / 动作流水 / 战报行）；噪声 RNG 为 null | 逐位一致（20261201 WIN/17，20261205 WIN/17）；`_noise_rng == null` |
| [2] noise=1.0 | `run_auto(30)` 正常返回；回合推进；`ai_usage()` 全 0；`ai_action_log` 空、`ai_rejected` 空、代理调用 0；不卡死 | `WIN / turn 17 / serial 34`，usage `{hq_skills,payoffs,skills,orders,fields,counters}=0`，代理调用 0，用时 ~20–40 ms |
| [3] noise=0.3 | 3 个 seed 各跑两遍逐位一致；与 noise=0 有差异；同一对象再 setup 后噪声 RNG 换新且按 `b.ai_seed+盐` 重播种（state 与全新 RNG 相同、同局内取两次返回同一对象） | 20261201：LOSE/12（43 动作）vs 基线 WIN/17；20261205：WIN/15（62）vs WIN/17；20261208：LOSE/15（66）vs WIN/16；两遍指纹全等 |
| [4] 6 个 seed × 0 vs 0.4 | outcome/turn 改变数；完整指纹改变数；0.4 结果指纹种类数 | 20261201 `WIN/17→WIN/14`；20261202 `WIN/16→WIN/17`；20261203 `LOSE/17→WIN/13`；20261204 `LOSE/16→LOSE/15`；20261205 `WIN/17→WIN/17`（回合相同、动作流水不同）；20261206 `LOSE/15→WIN/16` → **outcome/turn 改变 5/6；指纹不同 6/6；指纹 6 种** |
| [5] 换操作白盒 | 摆 8 单位对峙棋盘（p1/p2 前线、p3/p4 支援线；e1/e2 前线、e3/e4 敌支援线 + HQ）：80 次换操作全部 `attack`、攻击者=己方非 HQ 存活、目标合法且 `t.owner != "player"`、`t != attacker`、在 `legal_attacks` 与 `ordered_attack_candidates` 里、≠原组合；`mark_attack_failed(p1/p2)` 后不再选中；`p3.hp=0` 后只剩 p4 仍能换；`p4.hp=0` 后返回 `{}`；非 attack（deploy）返回 `{}` | 异常 0 条；80 次出现 9 种组合；failed/dead/空池/非 attack 四项全过 |
| [6] 概率分支 | 白盒棋盘上 `_ai_noise_inject` 2000 次：`noise=1.0` 与 `noise=0.5` 的「不做了 / 换操作 / 原样」频率带 | 1.0：**48.3% / 51.7% / 0 次**；0.5：**24.6% / 25.3% / 50.1%**（期望 50/50/0 与 25/25/50） |
| [7] balance_sim 接线 | 读源码断言：`args.get("noise", "0")` + `float(str(...))`；`\t\tb.ai_noise = noise`；`noise=%s` + `str(noise)` | 3 项全过 |

## 7. 平衡模拟数字（`tools/balance_sim.gd`）

命令：`& $env:GODOT --headless --path . --script res://tools/balance_sim.gd -- --games 200 --seed 42 --noise <P>`（默认 `max_turns=40`，真实牌组 39 张镜像对局；每局 seed = 42 + i）。
「改前」= 未改任何代码时同命令实测（2026-12-26 02:02–02:04）；「改后」= 本轮改动后实测（02:23–02:32）。

| 版本 / noise | WIN / LOSE / RUNNING | 玩家胜率 | 平均回合 | RUNNING | 先手局（玩家先手） | 后手局（玩家后手） | 先手侧胜率（加权） | 耗时* |
|---|---|---:|---:|---:|---|---|---|---:|
| **改前**（无 noise 参数） | 92 / 108 / 0 | **46.0%** | **9.1** | 0.0% | 91 场：44 胜 / 47 负 → 48.4% | 109 场：48 胜 / 61 负 → 56.0% | **52.5%** | 74.8 s |
| **改后 noise=0**（缺省） | 92 / 108 / 0 | **46.0%** | **9.1** | 0.0% | 91 场：44 胜 / 47 负 → 48.4% | 109 场：48 胜 / 61 负 → 56.0% | **52.5%** | 110.2 s |
| 改后 noise=0.1 | 91 / 109 / 0 | 45.5% | 9.7 | 0.0% | 91 场：42 胜 / 49 负 → 46.2% | 109 场：49 胜 / 60 负 → 55.0% | 51.0% | 112.9 s |
| 改后 noise=0.2 | 100 / 100 / 0 | 50.0% | 9.9 | 0.0% | 91 场：40 胜 / 51 负 → 44.0% | 109 场：60 胜 / 49 负 → 45.0% | 44.5% | 108.8 s |
| 改后 noise=0.3 | 96 / 104 / 0 | 48.0% | 10.2 | 0.0% | 91 场：40 胜 / 51 负 → 44.0% | 109 场：56 胜 / 53 负 → 48.6% | 46.5% | 125.6 s |

\* 耗时受同时段其它并行任务/子智能体占 CPU 影响很大，只作记录，不能横向比较（改前 74.8 s 与改后 108–126 s 的差别不代表 noise 变慢）。

读表：

- **改后 noise=0 与改前逐项一致**：WIN 92 / LOSE 108 / RUNNING 0、46.0%、9.1、0.0%、先手局 44-47（48.4%）、后手局 48-61（56.0%）、加权 52.5% —— 与「不许改 noise=0 行为」对齐。
- 头行带上了 `noise=...`：`[balance_sim] games=200 seed=42 max_turns=40 noise=0.1 玩家牌组=39 张 敌方牌组=39 张 显式牌组=false`（`--noise 0` 打印 `noise=0.0`，不传打印 `noise=0.0`）。
- 三个 noise 档全部落在现有指标带内：玩家胜率 45.5% / 50.0% / 48.0%（目标 45–60%）、平均回合 9.7 / 9.9 / 10.2（目标 8–20）、RUNNING 0.0%（目标 <1%）、先手侧加权 51.0% / 44.5% / 46.5%（目标 42–58%）。
- 趋势：平均回合随 noise 单调变长（9.1 → 9.7 → 9.9 → 10.2）—— AI 漏动作 / 乱打让对局略拖长，符合「扰动」直觉；玩家胜率、先手侧胜率在 200 局样本下（标准误约 ±3.5 pt）有 ±2–5 pt 的起伏，属抽样波动，**不要据此下「0.2 更平衡」之类结论**，只说明 noise ≤ 0.3 没有把指标打出带。
- **没有把 noise 设成默认或写进任何数据/配置**：默认始终 0.0。若以后要把它用作正式难度旋钮，须另开一轮看更大样本（建议 ≥1000 局）并注意 0.1 时玩家胜率 45.5% 贴着 45% 下限。

## 8. 回归验证

| 项 | 结果 |
|---|---|
| `tests/ai_noise_test.gd` | `CHECKS=27 FAILS=0 EXPECTED=27` + `PASS`（~38 s） |
| `tests/ui_ai_step_test.gd`（BASELINE 常量，未改） | `CHECKS=12 FAILS=0 EXPECTED=12` + `PASS`；10 个 seed 的 `run_auto(30)` 真值与改前一致 → noise=0 逐位不变 |
| `tests/ai_step_test.gd` | 仓库里**没有**这个文件（`Test-Path` = False）；以 `ai_weights_test` / `ai_guard_test` / `ai_order_test` 补位 |
| `tests/ai_weights_test.gd` | `CHECKS=32 FAILS=0 EXPECTED=32` + `PASS` |
| `tests/ai_guard_test.gd` | `CHECKS=15 FAILS=0 EXPECTED=15` + `PASS` |
| `tests/ai_order_test.gd` | `CHECKS=20 FAILS=0 EXPECTED=20` + `PASS` |
| `tools/ai_profile_check.gd` | `CHECKS=82 FAILS=0 EXPECTED=82` + `PASS` |
| `tools/check_ai_agent_path.gd` | `CHECKS=26 FAILS=0 EXPECTED=26` + `PASS` |
| `balance_sim --games 200 --seed 42 --noise 0` | 与改前逐项一致（见 §7） |
| `cmd /c run_tests.bat`（含 preflight） | （见下） |

`run_tests.bat` 结果：**ALL GREEN 57 files**（`===== ALL GREEN =====  57 file(s) passed`，exit 0，耗时 1081 s），preflight **`[详细自检] PASS（65 项通过、0 条提醒）`**。57 files 含新增的 `ai_noise_test`，也含并行同事的 `tutorial_test` 与 UI/数据改动，一并跑未见本轮的回归。

> 环境备注：本轮第一次用仓库内 `godot\Godot_v4.7.2-stable_win64_console.exe` 跑全量时，Godot 写 `user://` / `%TEMP%` 全部失败（`FileAccess.get_open_error()==12`，同一进程里 `FileAccess.open("res://...", WRITE)` 正常），导致 `deck_build_test`、`save_migrate_test`、`save_test`、`settings_test`、`story_test`、`tutorial_test` 与 preflight 的卡库自检（`user://_cardlib_scratch.json`）因写不进文件而红；改用 lead 给的 `C:\Users\LD\Desktop\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe`（与仓库副本同 SHA256、同文件大小）重跑后**全部通过**。该首次失败与本轮 `ai_noise` 无关（同一轮 `ai_noise_test`、`ui_ai_step_test`、`ai_*` 均绿）。`run_tests.bat` 默认取仓库内副本（`godot\...console.exe`），此环境下需先 `$env:GODOT=<Desktop exe>` 再 `cmd /c run_tests.bat`。

## 9. 未决 / 备注

- 没有阻塞项。
- 「换一个操作」目前只有 `attack` 有候选集；以后要扩展到 deploy/order/move 等，只需在 `_ai_noise_swap_attack`（或改名后的 `_ai_noise_swap`）里按 `act.action` 分派，`_ai_noise_inject` 的 50/25/25 概率骨架不用动。
- `noise=1.0` 的「一步动作都不做」是常规开局（场上无己方非 HQ 单位）的推论，不是硬保证；若以后想在预置棋盘上也「全不做」，需要另加「1.0 时直接跳换操作分支」的语义——本轮按需求原文「一半机会换、一边不做」实现，未加。
- 现有测试没有对「先手补偿 / 平衡指标」做硬断言（除 preflight 的 100 局平衡冒烟，它仍用默认 noise=0），本轮未改 preflight。preflight [5] 的 100 局冒烟输出头行多带了 `noise=0.0` 字段，正则匹配的仍是「玩家胜率 / 平均回合 / 超时/RUNNING」三行，未受头行影响。
- 环境备注见 §8：仓库内 `godot\` 副本在本机当前环境下写不了 `user://` / `%TEMP%`，全量验证请用 lead 给的 Desktop console exe（`$env:GODOT=...`）。
