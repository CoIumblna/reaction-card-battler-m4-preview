# 元素反应卡牌战斗（reaction-card-battler）

> **先看 [START_HERE.md](START_HERE.md)（索引）；接手/换人先看 [docs/HANDOFF-2026-11-23.md](docs/HANDOFF-2026-11-23.md)（现状 + 纪律 + 每块的备课与落地记录）。**

**元素反应 + KARDS 式战线卡牌战斗** · Godot 4.7 + GDScript —— 一个用作**工程练习**的回合制卡牌项目：规则内核可测试、内容数据驱动、界面最后才做。

> 这不是"做一个游戏"，是"用一个游戏练工程"。
> 项目计划见 [项目计划_知识储备与行动大纲.md](项目计划_知识储备与行动大纲.md)。

当前状态：**M1 / M2 / P1（E7a）/ P2（E7b）/ M3.1 / M3.2 / M3.3 / M3.3b / M3.5 / M3.7 / M3.4 前置块 / M3.4 卡池 20+ / M3.6 元素 v3 全部已完成**，
主套 **20 个测试文件 560 项全绿**；`tests/pending/` 已空（最后一份红基线 `aura_v3_test` 于 2026-11-27 启用）。
卡池从 **13 种 49 张 → 15 种 57 张 → 20 种 68 张**（2026-11-27 达标，四条验收全过）。
当前任务：**魔物元素盾**（自带元素**吸收层**，不是免疫：由元素反应按系数削盾、物理攻击少量削、同属性一分不减、破盾 3 回合重生；`immunities` 静态免疫语义一个字不改）。作业单 = [docs/implementation-tasks.md **§42**](docs/implementation-tasks.md)，施工顺序见 §42.13，备课要点见 [HANDOFF §27](docs/HANDOFF-2026-11-23.md)。
再往后：**M3.8a AI 打指令卡**（平衡调参的前置）→ M3.8 平衡调参 → M3.9 打 tag `v0.3`。
M3.6（元素 v3 + 每张卡独立 `limit`）的作业单、子 agent 规格与落地记录在 [docs/implementation-tasks.md **§41**](docs/implementation-tasks.md)（§41.6 验收实测、§41.9 坑）；
卡池块的作业单与落地记录在 **§40**（§40.4 的实测结论：`balance_sim` 对卡池零敏感；§40.10 落地记录）；
M3.4 前置块的规格、评审、红绿指纹与落地记录在 **§39**（§39.6 第一轮评审、§39.7 红绿指纹、§39.9 落地记录）。
之后的活已经在 GitHub 上开成 issue（milestone **M3**）：~~[#2](https://github.com/CoIumblna/reaction-card-battler/issues/2) 卡池 20+ 种~~（已完成关闭）· ~~[#3](https://github.com/CoIumblna/reaction-card-battler/issues/3) 元素 v3~~（2026-11-27 完成关闭）· [#4](https://github.com/CoIumblna/reaction-card-battler/issues/4) AI 打指令卡 · [#5](https://github.com/CoIumblna/reaction-card-battler/issues/5) 平衡调参 · [#6](https://github.com/CoIumblna/reaction-card-battler/issues/6) 收尾打 tag；~~#1 AI 选目标~~ 已于 2026-11-27 完成关闭。
每完成一块关一个 issue，仓库首页的进度条自动走。详见 [HANDOFF §21.3](docs/HANDOFF-2026-11-23.md)。
跑 `tools\check.bat` 看进度表 + 检查点 + pending 验收基线（它还会告诉你下一步做什么）。

### 测试文件怎么分（按"被测单元"，不是按功能点）

> 每个测试文件末尾会**硬校验"应执行的检查项数"**，对不上直接判红 —— 防止"少跑了几条却全绿"。

| 文件 | 测谁 | 项数 | 现在红 |
|---|---|---|---|
| `tests/data_test.gd` | 数据链路：JSON 加载、元素工具、反应表、状态表、牌库内容 | 46 | 0 |
| `tests/unit_test.gd` | 单位数值：护盾、致死、治疗、附着量、buff 生命周期 | 21 | 0 |
| `tests/damage_test.gd` | 纯算法：倍率、floor、免疫、effects、触发方向 | 23 | 0 |
| `tests/board_test.gd` | 棋盘：三条线、HQ、容量、位置查询 | 38 | 0 |
| `tests/combat_test.gd` | 移动 / 攻击与反击 / 行动花费 / 前线独占 / 死亡移除 | 59 | 0 |
| `tests/battle_m1_smoke_test.gd` | M1 流程：回合推进、能量、附着、伤害转接 | 54 | 0 |
| `tests/battle_m2_test.gd` | M2 流程：Kredit / 部署 / 召唤失调 / HQ 胜负 / 敌方 AI / 自动对局 | 63 | 0 |
| `tests/status_test.gd` | C8：dot / disable / 反应挂状态 | 15 | 0 |
| `tests/order_test.gd` | E14：指令卡目标（数据驱动 target）+ 死亡移除 | 36 | 0 |
| `tests/deck_test.gd` | E7a：弃牌堆 / 抽干疲劳 | 20 | 0 |
| `tests/opening_test.gd` | P2：起手 4/5 + 首回合抽牌 + mulligan | 25 | 0 |
| `tests/keywords_test.gd` | M3.1：行动经济 + 关键词 + 闪击 | 17 | 0 |
| `tests/guard_test.gd` | M3.2：Guard 相邻保护 | 8 | 0 |
| `tests/unit_class_test.gd` | M3.3：兵科 / 空军越线 / 炮兵与轰炸机无视 Guard | 21 | 0 |
| `tests/air_intercept_test.gd` | M3.3b：战斗机拦截轰炸机 | 3 | 0 |
| `tests/deck_build_test.gd` | M3.5：卡组构筑 39+1 + 每张卡独立 `limit` | 13 | 0 |
| `tests/stat_mod_test.gd` | M3.7：defense_down 数值 | 7 | 0 |
| `tests/stat_system_test.gd` | M3.7：通用 stat 系统 | 18 | 0 |
| `tests/ai_guard_test.gd` | M3.4 前置块：AI 选目标的 Guard 规则（S1–S6） | 14 | 0 |
| `tests/aura_v3_test.gd` | M3.6：元素多槽附着 v3（≤3 槽、duration、共存型反应） | 59 | 0 |
| `tests/run_battle.gd` | 不是测试：手动跑一局看日志 | — | — |

> 主套合计 **560 项 / 20 文件**，全部通过；`tests/pending/` 目前是空的。

> `run_tests.bat` 和 CI 都是**自动发现** `tests/*_test.gd`（`tests/pending/` 不算），加测试文件不用改脚本。

> **每个单文件跑都带 90 s 硬性超时**：超时杀掉进程并在日志尾部写 `[HUNG]`，该文件判红。
> 以前死循环会让整场测试永远卡住、看起来像环境坏了；现在它是一条明确的失败。
> `run_tests.bat`、`tools\check.bat`、CI 三个入口都有这个超时——只要有一个入口没有，整条工具链就还是会被死循环挂死。
> 详见 [HANDOFF §22](docs/HANDOFF-2026-11-23.md)。

## 玩法（三行版，详细设计见 docs/game-design.md）

> 参考 **KARDS** 路线：回合制卡牌战斗，费用每回合增长，单位上场后对撞，用**元素反应**打出额外伤害。
> **M1 阶段不做战线**，只验证「出牌 → 伤害 → 元素反应」这条管线；M2 才加部署、战线、移动。

- 详细玩法规格：**[docs/game-design.md](docs/game-design.md)**
- KARDS 规则底稿：**[docs/kards-rules-reference.md](docs/kards-rules-reference.md)**
- 元素反应数值：**[docs/element-reactions.md](docs/element-reactions.md)**（**v3 已落地 2026-11-27**：多槽附着 + 共存型反应；设计与迁移依据 [docs/adr/005-element-auras-v3.md](docs/adr/005-element-auras-v3.md)）
- 为什么 M1 不做战线：**[docs/adr/002-m1-scope.md](docs/adr/002-m1-scope.md)**
- 代码怎么实现：**[docs/implementation-tasks.md](docs/implementation-tasks.md)**
- M3 规格（关键词/兵科/卡池/平衡模拟）：**[docs/m3-scope.md](docs/m3-scope.md)**
- M4 规划（界面 + 存档）：**[docs/m4-plan.md](docs/m4-plan.md)**
- **接手/换人先读：**[docs/HANDOFF-2026-11-23.md](docs/HANDOFF-2026-11-23.md)**（现状 / 纪律 / 每个块的备课与落地记录）

---

## ⚠️ 这个仓库是 kata：测试是规格，实现你来写

规则只有一条：**先自己写 20 分钟，卡住了再看参考实现。看完把窗口关掉，凭记忆重写一遍。**

### 实现顺序（M1–M3 大部分已完成，当前任务）

| 任务 | 你要实现 | 验收 |
|---|---|---|
| ✅ M3.1 关键词/闪击 | 行动经济拆双标志、`blitz`、`guard`、兵科传递 | `keywords_test` 17/17（已完成） |
| ✅ M3.2 Guard | 相邻保护、被保护者不可被选、Guard 互不保护 | `guard_test` 8/8（已完成） |
| ✅ M3.3 兵科 | 空军越线、炮兵/轰炸机无视 Guard、无反击规则 | `unit_class_test` 21/21（已完成） |
| ✅ M3.3b 拦截 | 战斗机拦截轰炸机 | `air_intercept_test` 3/3（已完成） |
| ✅ M3.5 卡组构筑 | `DataLoader.load_deck()` 39+1 + 每张卡独立 `limit` | `deck_build_test` 13/13（已完成） |
| ✅ M3.7 通用 stat | `Battle.stat_of(unit, stat)` | `stat_system_test` 18/18（已完成） |
| ✅ **M3.4 前置：AI 选目标** | `_ai_attack_targets()` / `_ai_attack()` + `_is_guarded()` 两个守卫 | `ai_guard_test` 14/14（2026-11-27 已启用） |
| ✅ **M3.4 卡池 20+ 种** | `cards.json` 扩到 20 种 68 张（创意归学员） | `data_test` 46/46 动态推导，加卡不红 |
| ✅ **M3.6 元素 v3 + per-card limit** | `Unit.auras` 多槽（≤3）+ 共存型反应 + `Card.limit` | `aura_v3_test` 59/59（2026-11-27 已启用），主套 **560/560** |

作业单、施工思路、评审与落地记录都在 [docs/implementation-tasks.md](docs/implementation-tasks.md)。
**2026-11-27 已精简：259 KB → 105 KB**，开头 100 行是「当前状态 / 进度总览 / 已完成块索引 / 跨块硬规矩 14 条」，
§1–§36 折叠成一张索引表（原文在 git 历史）。
**魔物元素盾 = §42**（§42.1 为什么盾不是免疫 · §42.2 三种「额外血条」（元素盾/结晶盾/技能盾）+ 吸收顺序 · **§42.3 数据结构与破盾系数表（全部数值）** · §42.4 结算顺序 · §42.5 槽位挤占 · §42.6 三回合重生 · §42.9 测试计划 · §42.11 七个坑 · **§42.13 九步施工指引 + 六条自查** · §42.15 第一轮评审）。
已完成的三个块各留一节结论：**M3.4 前置块 = §39**（§39.1a 三档判定表 · §39.7 红绿指纹 · §39.9 落地记录）；
**M3.4 卡池 = §40**（§40.2 数据硬规则 · §40.4 `balance_sim` 对卡池零敏感 · §40.10 落地记录）；
**M3.6 元素 v3 = §41**（§41.4 per-card limit · §41.5 四条真实行为 · §41.6 验收 · §41.8 已知缺口）。

> M1/M2 的参考实现在 `..\_reference_battler\src\core\`（7 个文件，没有 `damage.gd`——那个要你自己从零想）；M3.4 这份在 `..\_ref_ai_guard`（detached worktree，已验过 499/499）。
> 参考实现都在仓库外，因为它就在那儿，你会在第 3 分钟就去看。

---

## 快速开始

```powershell
# 在项目根目录执行；脚本里的 Godot 路径是"相对仓库"的，仓库整体移动后不用改
$g = "..\..\..\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe"
# 1. 导入项目（第一次必须做，会生成 .godot/ 缓存）
& $g --headless --path . --import

# 2. 跑测试（唯一验收入口：主套 + pending 基线 + 详细自检三段式）
#    严格版：run_tests.bat —— 每个文件要求 PASS + 无 [FAIL] + 无 SCRIPT ERROR + 无 [HUNG]
#    看进度：tools\check.bat —— 进度表 + 检查点 + 下一步建议（同样带 90s 超时）
run_tests.bat

# 2b. 只跑某一个文件（调试时用）
& $g --headless --path . --script res://tests/guard_test.gd

# 2c. 数据校验 + 平衡模拟（加过卡、改过数值之后必须跑）
& $g --headless --path . --script res://tools/validate_data.gd
& $g --headless --path . --script res://tools/balance_sim.gd -- --games 200 --seed 1

# 3. 看一场自动战斗的完整日志
& $g --headless --path . --script res://tests/run_battle.gd
```

> 改过 `.gd` 之后如果出现「改了没反应」，先重跑一次 `--import`：`--script` 会吃旧的类缓存。

图形界面也能打开：Godot → Import → 选 `project.godot`（目前没有主场景，只能看文件树，M4 才做界面）。

### 第一次提交到 GitHub

```bash
git init
git add .
git commit -m "feat: 项目骨架 + 战斗内核 + 24 项冒烟测试"
git branch -M main
git remote add origin https://github.com/<你的用户名>/reaction-card-battler.git
git push -u origin main
```

> 如果 git 报 `Please tell me who you are`，先配置身份：
> `git config --global user.name "你的名字"` / `git config --global user.email "你的邮箱"`
>
> 本仓库 remote 走 `ssh://git@ssh.github.com:443`（22 端口不通时用 443）。首次 push 若报 `Host key verification failed`，
> 先 `ssh-keyscan -p 443 ssh.github.com >> %USERPROFILE%\.ssh\known_hosts`，并在 `~/.ssh/config` 为 `ssh.github.com` 补 `Port 443` + `IdentityFile`。
> 细节见 [HANDOFF §21.2](docs/HANDOFF-2026-11-23.md)。

---

## 目录结构

```
reaction-card-battler/
├── project.godot            # Godot 项目
├── run_tests.bat            # ★ 唯一验收入口（主套 + pending 基线 + 详细自检）
├── run_battle.bat           # 手动跑一局看日志
├── devlog.md                # 每周 3 行开发日志
├── START_HERE.md            # 第一次进来从这读
├── data/                    # 所有"内容"（改这里不用改代码）
│   ├── tables/              # 实际数据（elements / reactions / cards / statuses / enemies）
│   │   └── cards.json       # ← 加卡只改这里（20 种 / 展开 68 张）
│   └── schema/README.md     # 字段规范（数据契约）
├── tools/                   # 工具链（详见 tools/README.md）
│   ├── check.bat            # 进度表 + 检查点 + 下一步建议
│   ├── preflight.bat        # 详细自检 13/14 项（干净工作区 14 项；有未提交改动时 13 项）
│   ├── validate_data.gd     # 数据校验器（加卡后必跑）
│   ├── balance_sim.gd       # 平衡模拟器（--games 200 --seed 1）
│   ├── card_lib.gd          # 卡牌读写 / 校验 / 行级手术（55 项自检）
│   ├── unit_maker.bat       # 单位卡图形制作工具（中栏 = 将来的手牌组件）
│   ├── test_card_view.gd    # 卡面组件回归（7 项）
│   └── check_font.gd        # 中文字体体检
├── docs/
│   ├── HANDOFF-2026-11-23.md    # ★ 接手必读：现状 / 纪律 / 每块的备课与落地
│   ├── implementation-tasks.md  # ★ 每个文件要做啥、用什么手段、怎么验收（作业单与评审也在这里；§39 = M3.4 前置，§40 = M3.4 卡池，§41 = M3.6 元素 v3，§42 = 魔物元素盾）
│   ├── brief-*.md               # 早期历史作业单（M3.5 / M3.7 / stat 系统；M3.4 已并入 implementation-tasks §39）
│   ├── review-*.md              # 早期历史评审（M3.1 / E7b；M3.4 已并入 implementation-tasks §39.6）
│   ├── game-design.md           # 玩法规格
│   ├── kards-rules-reference.md # KARDS 原版规则（事实底稿）
│   ├── element-reactions*.md    # 元素反应设计（v3 待做）
│   ├── m3-scope.md / m4-plan.md # M3 / M4 规划
│   ├── architecture.md          # 项目结构说明书
│   └── adr/                     # 架构决策记录（001 数据驱动 / 002 M1 范围 / 004 ADR 系列）
├── src/core/                # 纯逻辑，不碰 UI（学员写这里）
│   ├── element.gd           # 元素常量 + 配对键
│   ├── damage.gd            # 伤害与元素反应（纯函数）
│   ├── card.gd              # 卡牌数据模型
│   ├── buff.gd              # 状态效果
│   ├── unit.gd              # 战斗单位（HP/护盾/附着/buff/兵科/关键词）
│   ├── board.gd             # 棋盘（三条线 / HQ / 格位）
│   ├── reaction_table.gd    # 反应表查表
│   ├── status_table.gd      # 状态表（dot/冻结）
│   ├── data_loader.gd       # JSON 加载 + 卡组构筑 load_deck()
│   └── battle.gd            # 战斗流程（回合、出牌、伤害、自动战斗 AI）
├── src/ui/                  # 界面基座（M4 沿用）
│   ├── ui_theme.gd          # 全局主题（中文字体 / 配色）
│   └── card_view.gd         # 卡面组件（unit_maker 与 M4 手牌区共用）
└── tests/                   # 20 个文件 560 项（pending/ 已空）
    ├── data_test / unit_test / damage_test / board_test / combat_test
    ├── battle_m1_smoke_test / battle_m2_test / status_test / order_test
    ├── deck_test / opening_test / keywords_test / guard_test / unit_class_test
    ├── air_intercept_test / deck_build_test / stat_mod_test / stat_system_test
    ├── ai_guard_test              # M3.4 前置块：AI 选目标（14 项，2026-11-27 启用）
    └── run_battle.gd              # 手动跑一局看日志
```

---

## 工程规矩（不是建议，是要求）

1. `main` 永远能跑：跑一遍测试再提交
2. 一个功能一个分支，自己 review diff
3. 提交信息用 `feat: / fix: / test: / docs:`
4. 核心规则**先写测试再写实现**
5. 内容不进代码，全部进 `data/`
6. 每个里程碑打 tag（`v0.1`、`v0.2`…）
7. 每周日写 `devlog.md` 三行
8. 性能数据记进 README（M5 开始记）

---

## 第 1 周清单（Phase 0，已完成，留作历史）

- [ ] fork/建仓库，第一次 push 成功
- [ ] 跑四个测试文件，确认是红的（共 86 项 / 64 失败）
- [ ] 实现 `Element` 三个函数 → `data_test` [3] 全绿
- [ ] 填 `docs/element-reactions.md`：反应表 + 附着规则 + 3 个手算例子
- [ ] 把设计写进 `data/tables/reactions.json`
- [ ] 实现 `Card` + `DataLoader` → `data_test` [1][2] 全绿
- [ ] 实现 `Damage.compute` → `damage_test` [D1–D6] 全绿
- [ ] 写 `docs/adr/001-data-driven.md`
- [ ] 写第一行 devlog

---

## 路线图

| 里程碑 | 目标 | 状态 |
|---|---|---|
| M1 | **无战线**：跑通「出牌 → 伤害 → 元素反应」+ 两套测试 | ✅ 完成（155 项） |
| M2 | **加部署 + 战线（支援/前线）+ 移动 + 行动花费 + 敌方 AI + 状态效果**，变成 KARDS-lite | ✅ 完成（320 项） |
| M3 | **关键词（闪击/Guard）+ 兵科 + 卡组构筑 + 通用 stat + 卡池 + 元素 v3 + 元素盾 + 平衡** | 🚧 进行中（560 项，剩 魔物元素盾 / M3.8a AI 打指令卡 / M3.8 平衡 / M3.9 收尾） |
| M4 | 可玩 UI + 存档迁移 | ✅ 完成（AI 在副本里补完；说明见 README-M4-PREVIEW.md） |
| M5 | 发布 itch.io + 3 篇博客 | 🚧 进行中（Windows + Web 导出已实测、性能数据、CI 导出、60s GIF、商店页文案、3 篇博客、新手引导已做；待 itch.io 上传） |

详细周计划见 [项目计划_知识储备与行动大纲.md](项目计划_知识储备与行动大纲.md)。

---

## M5 发布（进行中 · 2026-12-20 起）

> 按 `BACKLOG.md` 的 I 系列：I1 导出 Web/Windows、I2 itch.io 商店页、I3 60 秒演示 GIF/视频、I4 性能数据、I5 CI 导出检查、I6 版本 tag。
> 进度账本：`docs/第二十四轮-M5发布.md`。

### 已做：Windows 导出（I1）

```bash
# 第一次先导入
godot --headless --path . --import
# 导出 Windows x86_64（预设名 = export_presets.cfg 里的 "Windows Desktop"）
godot --headless --path . --export-release "Windows Desktop" build/windows/ReactionCardBattler.exe
```

产物在 `build/windows/`（`build/` 在 .gitignore，不入库）：

| 文件 | 大小 |
|---|---|
| `ReactionCardBattler.exe` | 109,268,480 B（≈104 MB） |
| `ReactionCardBattler.pck` | 339,320,984 B（≈324 MB） |

把这两个文件放在同一目录，双击 exe 就能玩（**不需要装 Godot**）。
导出预设要点：`include_filter="*.json"`（`DataLoader` 用 `FileAccess` 读 `data/tables/*.json`，不在 all_resources 里，漏了就缺数据；
`exclude_filter` 排掉 tools/tests/docs/logs/android/godot 等）；`application/modify_resources=false`（不依赖 rcedit）。

**Web 导出（已通）**

```bash
godot --headless --path . --export-release "Web" build/web/index.html
```

产物在 `build/web/`：`index.html` / `index.js`(≈280 KB) / `index.wasm`(≈39.5 MB) / `index.pck`(≈339.3 MB) / `index.audio.worklet.js` 等。
预设走单线程模板（`variant/thread_support=false`）→ 需要 `web_nothreads_debug.zip / web_nothreads_release.zip`（连同 `web_debug.zip / web_release.zip`）。
本机原先缺这 4 个模板：已用 HTTP Range 只取 tpz 里的 web 模板（1.28 GB 的 tpz 不必整包下）装进 `export_templates/4.7.2.stable/`。
实测：`python -m http.server` 起服务 → Edge headless（CDP）打开 → 控制台出 Godot 4.7.2 日志、canvas 1254×707、主菜单正常显示。

- 商店页文案：`store/itch-store-page.md`；截图：`store/screenshots/`（5 张）
- 60 秒演示 GIF：`store/demo_60s.gif`（960×600，`tools/gen_demo_gif.py` 可重生成）

### 性能数据（I4，`tools/perf_check.gd`，headless，2026-12-20）

```
[段A] 玩家回合空转 200 帧（热身 6）   平均帧时间 7.037 ms → 约 142.1 FPS；最慢 39.924 ms / 最快 2.161 ms
     _refresh() 24 次 / 200 帧 = 0.12 次/帧（只在战报变长时刷新，不是每帧）
[段B] AI 行动 21 步                     每步 22268.0 us（其中 _refresh 17772.0 us）；_refresh 1.19 次/步
     snapshot() 69 次 = 3.29 次/步（_fx_state 42 次，最大头）；159.0 us/次、49 个 Dictionary/Array；折合 11.0 ms ≈ 段B 的 2.3%
导出窗口版进程内存（主菜单停留）：WorkingSet 222.1 MB / Private 219.9 MB
```

跑法：`godot --headless --path . -s res://tools/perf_check.gd`（末行 `PERF …`；`CHECKS=6 FAILS=0 EXPECTED=6 PASS`）。

### CI 导出检查（I5）

`.github/workflows/ci.yml` 新增 `export-windows` 与 `export-web` 两个 job：装 Godot 4.7.2 + export templates → `--import` →
`--export-release "Windows Desktop"` / `--export-release "Web"` → 断言对应产物存在且非空。

### 多语言（G11，M6.1）

设置界面里的「语言」可在 **简体中文 / English** 间切换（写入 `user://settings.cfg`，默认简体中文）。
- `data/tables/*.json` 全量带英文列：cards(name_en/desc_en/story_en + choice label_en/desc_en)、effects(desc_en/name_en)、ui_text(texts_en)、nations、hqs、enemies、statuses、decks、keywords。
- 载入层：`DataLoader.language` / `Card.from_dict` / `CardInfo` / `EffectEngine` / `StatusTable` / `battle.nation_state·payoff_options` / `CardLib.keyword_name·keyword_desc` 按语言取字段；`UiText.set_language()` 切界面文案。
- 英文卡面：`assets/cards_full_en/<id>.webp`（835 张，由 `python tools/gen_card_art.py --lang en --all` 生成）；`CardView.full_path_of` 在 en 下优先用它。`assets/mini` 只烤数字，不需英文版。
- 测试：`tests/i18n_test.gd`（34 项）。
- 不做：战斗战报（`battle.gd` 的 `_log`）仍是中文。

### 仍待办（M5 剩余）

- **I2 itch.io 上传**：文案 + 截图 + GIF 已备（`store/`），要你的 itch.io 账号上传（步骤见 `store/itch-store-page.md` §4）。
- **G11 多语言**：已做（见下）。
- ✅ **v1.0 tag** 已打并 push（指向 `0d591bc`）；CI 结果仍无法确认（GitHub API 不可达）。
- 已做：**G10 新手引导**（3 步弹窗，`settings.cfg` 的 `tutorial_done`）、**Web 导出**、**60 秒演示 GIF**（`store/demo_60s.gif`）、**itch 商店页文案**（`store/itch-store-page.md`）、J2/J3/J5：`docs/adr/006-kredit-curve.md`、`docs/blog/01-rule-engine.md` `02-data-driven.md` `03-balance-sim.md`、`docs/简历条目.md`。
