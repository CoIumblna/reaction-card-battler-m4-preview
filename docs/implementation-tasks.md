# 实现任务卡（每个文件要你写什么、用什么手段、怎么验收）

> **▶ 现在只看这一节： [§42.16 逐步作业单 · 第 1 步](#s4216-step1) —— 魔物元素盾。**
> 九步总表与当前进度也在 §42.16 顶部。规格细节：数值 §42.3、结算顺序 §42.4、九步指引 §42.13、
> 判据 §42.10、踩坑 §42.11、上一轮评审 §42.15。
> **M3 剩余三块（M3.8a AI 指令卡 / M3.8 平衡 / M3.9 收尾）的作业单已全部写好在 [§43](#s43)。**
> 现在不用读 §43，做到那一步再回来。
>
> **本文件怎么读**（按顺序，读完前一站再往下）：
>
> | 站 | 内容 | 什么时候读 |
> |---|---|---|
> | 1 | 开头到 `## 37.` 之前：当前状态 / 进度总览 / 已完成块索引 / **跨块硬规矩 14 条** | 每次开工前 |
> | 2 | **§42**：当前块全部细节（这是唯一要你现在读的正文） | 现在 |
> | 3 | **§43**：M3 收尾三块的全部作业单（含 M3.8a 的三条规格修正、平衡判据改写） | §42 做完后 |
> | 4 | §37–§38：M4 总览与通用规矩 | M4 开工时 |
> | 5 | §44：M4 的预留规格 | 到那一步再读 |
>
> §39–§41 是刚完成的三个块，只留结论（细节在 git 历史与 `docs/HANDOFF-2026-11-23.md`）。
> §1–§36 是已完成块，已折叠成索引表。
>
> **纪律**：只给「要什么」，不给代码（m00629）。所有任务指引一律写进本文件，
> 不新建 `docs/brief-*.md` / `docs/review-*.md`（m00779）。
> `src/` 生产代码**绝不派给子 agent**（HANDOFF §2.1 硬规则，2026-11-27 翻车记录）；
> 子 agent 只能写 `tools/` 与 `tests/` 的辅助代码。

## 当前状态（一眼看完）

| | |
|---|---|
| 主套 | **20 个测试文件 / 560 项全绿**（`run_tests.bat`，PART 1 + PART 1.5 + PART 2） |
| 红基线 ① | **`tests/pending/elemental_shield_test.gd`**：全绿时应执行 **58 项**，当前 **19 红**（Godot 口径 `共 29 项检查`、`run_tests` 口径 `30 checks / 19 failed`，两者恒差 1，见 §42.16）—— 这 19 条红就是 §42 的进度条，见 §42.14 |
| 红基线 ② | **`tests/pending/ai_order_test.gd`**：全绿时应执行 **20 项**，当前 **7 红**（`共 14 项检查` / `15 checks / 7 failed`）—— 这 7 条红是 §43.A 的进度条 |
| 已完成 | M1 · M2 · P1 · P2 · M3.1 · M3.2 · M3.3 · M3.3b · M3.4（前置 + 卡池）· M3.5 · M3.6 · M3.7 |
| **当前块** | **魔物元素盾（§42）** —— 独立吸收层，不是免疫；被反应按系数削、物理少量削、同属性不削、破盾 3 回合重生 |
| **现在做** | [**第 1 步：`unit.gd` 数据结构 + 三个谓词**](#s4216-step1)（第 0 步已完成） |
| 之后 | M3.8a（§43.A）→ M3.8 平衡（§43.B）→ M3.9 tag v0.3（§43.C）→ M4 十三块（§37 + §44） |
| 卡池 | 20 种 / 展开 68 张；每张卡有独立 `limit`（缺省 4） |

## 进度总览

| # | 文件 | 任务数 | 难度 | 验收（测试分组） | 完成 |
|---|---|---|---|---|---|
| 1–9 | M1：`element` / `damage` / `card` / `buff` / `unit` / `reaction_table` / `data_loader` / `battle` / `status_table` | 41 | ★–★★★ | data / damage / unit / battle_m1_smoke | [x] |
| 10–22 | M2：`unit` 扩展 / `board` / HQ / Kredit / 部署 / 召唤失调 / 移动 / 攻击 / 行动花费 / owner / 前线独占 / 死亡移除 / 胜负 HQ / 敌方 AI / 状态效果 / 指令卡 / 牌堆弃牌 / 起手换牌 | 60 | ★★★ | board / combat / battle_m2 / status / order / deck / opening | [x] |
| 22–25 | M3.1 行动经济 + 关键词 + 闪击 · M3.2 Guard · M3.3 兵科/空军/炮兵 · M3.3b 战斗机拦截 | 10 | ★★★ | keywords 17 · guard 8 · unit_class 21 · air_intercept 3 | [x] |
| 26 | **M3.4 卡池 20+ 种**（任务卡 §40） | 1 | ★★ | data_test + validate_data | [x] 20 种 / 68 张，见 §40.10 |
| 26b | **M3.4 前置：AI 选目标**（任务卡 §39） | 1 | ★★★ | `ai_guard_test` 14 项 | [x] 499/499，见 §39.9 |
| 27 | M3.5 卡组构筑（39+1） | 1 | ★★ | `deck_build_test` 13 项 | [x] |
| 28 | **M3.6 元素 v3 多槽 + 每卡独立 limit**（任务卡 §41） | 4 | ★★★★ | `aura_v3_test` 59 项 | [x] 560/560，见 §41.7 |
| **28b** | **魔物元素盾（§42）** | 4 | ★★★ | `elemental_shield_test` **58 项**（红基线已就位：`30 checks / 19 failed / 0 script errors`） | **[~] ← 当前块，第 1 步开工（§42.16）** |
| 29 | M3.7 通用 stat 系统 | 1 | ★★★ | stat_mod 7 + stat_system 18 | [x] |
| 30 | M3.8a AI 打指令卡（§43.A） | 3 | ★★★ | `ai_order_test` **20 项**（红基线已就位：`14 checks / 7 failed`）+ 10 seed 对照 | [ ] |
| 31 | M3.8 平衡（§43.B，前置是先手补偿） | 4 | ★★★ | `docs/balance-report.md` + §43.B.0 镜像对局结论（先手侧只有 0%/100% 两值） | [ ] |
| 32 | M3.9 收尾 tag v0.3（§43.C） | 1 | ★ | 主套 **22 文件 / 641 项** + README + HANDOFF + issue 全关 + tag 已推 | [ ] |
| 33–45 | **M4.0–M4.9b 十三块**（§37，验收补全见 §44） | 30 | ★–★★★ | 各自 `ui_*_test.gd` + `tools/ui_check.ps1` | [ ] |

**完成列**：`[x]` 已完成并提交 / `[~]` 进行中 / `[ ]` 未开始。
**预计用时**：★★★★ ≈ 8×、★★★ ≈ 4×、★★ ≈ 2×、★ ≈ 0.5 h 基准。历史实测显示净编码约为乐观估值的 **1/3 ~ 1/4**
（任务卡把 API 形状与坑都写死了，实际是「照图纸填空」）——真正决定进度的是**返工轮数**，不是打字速度。

## §1–§36 已完成块索引（细节看 git / HANDOFF，这里只留一行结论）

| 节 | 文件 | 做了什么 | 验收 |
|---|---|---|---|
| 1 | `element.gd` | 元素常量、`pair_key`、`display_name` | data_test[3] |
| 2 | `damage.gd` | `compute()` 伤害与反应倍率、免疫短路 | damage_test D1–D7 |
| 3 | `card.gd` | 卡牌数据 + `from_dict` | data_test[1] |
| 4 | `buff.gd` | 状态实例（kind/stacks/duration） | unit_test[5] |
| 5 | `unit.gd` | 单位数值、护盾先行、buff tick、描述 | unit_test[1–4] |
| 6 | `reaction_table.gd` | 反应表加载与查询 | data_test[4] |
| 7 | `data_loader.gd` | JSON 入口、按 count 展开、deck 校验 | data_test[1][2] |
| 8 | `battle.gd` | 战斗内核骨架（M1） | battle_m1_smoke 全段 |
| 9 | `status_table.gd` | 状态表加载 | data_test[5] |
| 10 | `unit.gd`（M2） | 上战场要的字段 | board_test[1] |
| 11 | `board.gd` | 三条线 × 5 格、`units_in` / `position_of` | board_test[2][3] |
| 12 | HQ | HQ 占支援线 0 号格（`HQ_SLOT := 0`） | board_test[2] |
| 13 | `battle.gd`（M2） | Kredit 成长、部署、召唤失调 | battle_m2_test[1–3] |
| 14 | `board` + `battle` | 移动、攻击、行动花费 | combat_test[1–3] |
| 15 | `unit` + `battle` | `owner`、前线独占 | combat_test[2][5] |
| 16 | `board` + `battle` | 死亡与移除 | combat_test[6] |
| 17 | `battle.gd` | 胜负改为打掉 HQ | battle_m2_test[5] |
| 18 | `battle.gd` | 敌方 AI + `run_auto` | battle_m2_test[3][6][7] |
| 19 | `battle.gd` | 状态效果生效（dot / disable / stat_mod） | status_test |
| 20 | `battle.gd` | 指令卡打在棋盘单位上 | order_test |
| 21 | `battle.gd` | 牌堆 / 弃牌 / 抽干疲劳 / 起手换牌 | deck_test + opening_test |
| 22–25 | `battle.gd` | M3.1 行动经济+关键词+闪击 · M3.2 Guard · M3.3 兵科 · M3.3b 战斗机拦截 | keywords / guard / unit_class / air_intercept |
| 27 | `data_loader.gd` | M3.5 卡组构筑 39+1 | deck_build_test 13 |
| 29 | `battle.gd` | M3.7 `stat_of(unit, stat)` | stat_mod 7 + stat_system 18 |
| 33b | `battle.gd` | 轰炸机打「有敌方战斗机驻守的线」只能打战斗机 | air_intercept_test 3 |

**已归档的过时评审/背景**：§28「Guard 待拍板」、§29「M3 任务索引」、§35「M3.6 stub」都已被 §32 / §39–§41 取代。
M3.4/M3.5/M3.6 的详细评审与红绿指纹分别在 §39.6–§39.9 / §40.10 / §41.5–§41.9。

## 已完成块留下的硬规矩与坑（跨块通用，务必先读）

1. **`.gd` / `.md` 只能用编辑器或定点替换改**。PowerShell 整篇重写会带 BOM + CRLF + 中文乱码 → `Parse Error: Could not parse global class`。
2. **`.bat` 必须 CRLF + 纯 ASCII + 无 BOM；`.ps1` 必须 UTF-8 **带** BOM**（PS 5.1 否则按 936 解码炸出成片假语法错）；`.gd` / `.md` 无 BOM + LF。
3. **类型化数组就真类型化**：`func f() -> Array[Unit]` 里返回无类型 `Array` 会报 `SCRIPT ERROR` **并同时丢内容**（返回空数组）。
4. **`sort_custom` 不稳定**（实测 n≥17 起乱序）→ 多档排序用「多个桶 + `append_array`」，别依赖排序稳定性。
5. **`attack_unit()` 返回 bool 是唯一权威**。AI 侧不要复述一遍选目标规则，会分叉（`find_first_attackable` 就是被抛弃的那个副本）。
6. **`battle.gd` 的 `setup()` 双方同一副牌**，`first_move` 由 RNG 决定 → `balance_sim` 胜负 100% 由先手决定，**对卡池零敏感**（详见 §40.4）。
7. **`Board.HQ_SLOT := 0`**（支援线 0 号格是 HQ）。测试摆单位用 `index >= 1`，否则 `_settle_status` 判 `is_hq` 跳过、dot 不掉血。
8. **`_settle_status()` 每回合末会 `tick_buffs()` + `tick_auras()`**，所以结算完 `duration` 已经少了 1 —— 断言别写「一点没变」。
9. **`tests/pending/` 不在 git 里**，启用测试用 `Move-Item`（`git mv` 会报 `fatal: not under version control`）。
10. **`[详细自检]` 项数看工作区脏不脏**：干净 = **14 项**，有未提交改动 = 13 项（第 [7] 节走 `Say-Info` 不计数）。
11. **提交信息写文件 + `git commit -F`**；别用 `Out-File -Encoding utf8`（会加 BOM，subject 变 `\ufefffeat(core): ???`）。
12. **所有跑 Godot 的入口都有 90 s 墙钟超时**（`run_tests.bat` / `check.bat` / CI）。`[HUNG]` = 没跑完无裁决，`[PENDING]` = 跑完了但有 N 红，两者别混。
13. **每个测试文件末尾自校验 `EXPECTED_CHECKS`**：漏跑几条也会「全绿」，项数校验是唯一防线。改断言必须同步改这个数。
14. **`deck_build_test` 的 `.log.err` 非空是正常的**（它故意造非法输入触发 `push_error`）。判红只看 `[FAIL]` / `SCRIPT ERROR` / 退出码。

---

## 37. M4 任务卡总览（界面 + 存档）· 2026-11-26 立项

> **M4 只做一件事：让这个项目「能玩、能给人看」。**
> 能开窗口、能用手点着打完一局、中文不是方块、关掉再打开进度还在。
> **发布（导出 exe / 网页、商店页、演示 GIF）属于 M5，M4 不碰。**
>
> 完整规划（拆块理由、风险、排除项、BACKLOG 对照）见 **`docs/m4-plan.md`**。
> 本节是**施工用的任务卡**：每一块照着 §37.N 做，做完回来打勾。
>
> **前置**：M3 全部完成、`run_tests.bat` 全绿并 tag `v0.3` 之后才开 M4。
> 当前 M3 还剩 魔物元素盾（§42）/ M3.8a / M3.8 / M3.9（后三块的细化规格见 **§43**）。
>
> **分工**：`scenes/*.tscn`、`src/ui/*.gd` = 学员写；规格 / 测试 / 数据 / 文档 / CI = 教练。
> `src/core/` 只允许**新增** UI 需要的公开接口，已有的 `play_card` / `move_unit` / `attack_unit` / `stat_of`
> 行为一行都不许变（M4 期间「顺手重构 core」是明确禁止的）。

### 37.0 M4 进度表

> **验收脚本（2026-11-27 交付，用法见 §44.0）**：`tools/ui_smoke.bat`（跑全部 `ui_*_test`）与
> `tools/ui_check.ps1`（场景/字体/中文字面量/core 纯净度/pending 五项体检）。每块收工 = 本表判据 + 对应脚本退出码 0。
> **跨块接口签名已钉死，见 §44.1**（快照 / legal_* / ai_step / 状态签名 / fx / 存档六组）。

| # | 块 | 交付物 | 难度 | **预计用时** | 验收（测试 / 判据） | 完成 |
|---|---|---|---|---|---|---|
| 37.1 | **M4.0** 骨架 + 中文字体 | `project.godot`（主场景 + 窗口尺寸）、`scenes/main.tscn`、`src/ui/main_screen.gd`、`assets/fonts/README.md` | ★ | **1–1.5 h** | 退出码 0 无 `Failed to load main scene`；`[FONT OK]`；截图中文非方块 | [ ] |
| 37.2 | **M4.1a** 只读快照 + 合法动作 | `battle.gd`：`snapshot()` / `legal_targets` / `legal_moves` / `legal_attacks`；`tests/ui_snapshot_test.gd` | ★★ | **1–1.5 h** | 快照纯读（调 100 次状态不变）；`legal_*` 与 `play_card` 拒绝条件一致 | [ ] |
| 37.3 | **M4.1b** AI 单步 | `battle.gd`：`ai_step() -> bool`；`tests/ui_ai_step_test.gd` | ★★ | **1–1.5 h** | 循环调完能走完一个 AI 回合；`run_auto` 10 个固定 seed 终局逐一致 | [ ] |
| 37.4 | **M4.2** 手牌 UI | `src/ui/hand_view.gd` / `card_view.gd`（已交付）/ `hand_controller.gd`；`tests/ui_hand_flow_test.gd` | ★★ | **1–2 h** | 注入 1/4/9 张假快照断言卡宽与可见张数；9 张不溢出；换牌可用 | [ ] |
| 37.5 | **M4.3** 出牌交互 | `src/ui/play_controller.gd`、`battle_screen.gd`；`tests/ui_play_flow_test.gd` | ★★ | **1.5–2 h** | 状态机 4 步；非法目标不调 `play_card`；ESC 回 idle | [ ] |
| 37.6 | **M4.4a** 战场只读 | `src/ui/board_view.gd` / `unit_view.gd`；`tests/ui_board_view_test.gd` | ★★ | **1.5–2 h** | 3×5=15 格映射无错位；HQ 在 `HQ_SLOT`；`has_moved`/`has_attacked` 有标记 | [ ] |
| 37.7 | **M4.4b** 战场交互 | `src/ui/board_controller.gd`；`tests/ui_board_flow_test.gd` | ★★★ | **2–3 h** | 高亮集合 == `legal_moves` / `legal_attacks`；点格调 `move_unit` 一次且参数对 | [ ] |
| 37.8 | **M4.5** 回合流转与结算 | `src/ui/turn_bar.gd` / `result_panel.gd` / `turn_controller.gd` | ★★ | **1–1.5 h** | 结束回合 → `ai_step` 循环 → 回到玩家；AI 期间遮罩；胜负面板取 `outcome()` | [ ] |
| 37.9 | **M4.6** 动画与反馈（可关） | `src/ui/fx.gd`；设置项 `fx_enabled` | ★★ | **1.5–2 h** | 关掉动画后对局 turn 数不变；动画期间数据已落地；连点不重入 | [ ] |
| 37.10 | **M4.7** 主菜单 / 关卡选择 | `scenes/main_menu.tscn`、`src/ui/main_menu.gd` / `level_select.gd` | ★ | **0.5–1 h** | 关卡条目数 == `enemies.json` 条数；三场景来回切 3 次无报错 | [ ] |
| 37.11 | **M4.8** 设置 | `src/ui/settings.gd`、`user://settings.cfg` | ★ | **0.5–1 h** | 改完即写即生效；重启读回；音量走 `AudioServer`；语言占位不崩 | [ ] |
| 37.12 | **M4.9a** 存档读写 | `src/core/save_system.gd`；`tests/save_test.gd` | ★★ | **1–1.5 h** | 存读深比较一致；版本号正确；缺字段被拒；落盘在 `user://` | [ ] |
| 37.13 | **M4.9b** 存档迁移与兜底 | `src/core/save_system.gd` 的 `_migrate`；`tests/save_migrate_test.gd` | ★★ | **1–1.5 h** | v0 假档能升 v1；未知高版本被拒；坏档自动备份 `*.bad` 并重置 | [ ] |

**合计 ≈ 15–22 h 净编码**（对照 `BACKLOG.md` G 组 42h + H 组 9h = 51h，按 M3 实测倍率 ÷2.5）。
按每天 3–4 h 净编码 ≈ **5–7 个工作日**；实际日历进度由**返工轮数**决定，不是打字速度。

**关键路径**：`37.1 → 37.2 → 37.6 → 37.7 → 37.9`。这条链上任何一块延期，后面全部顺延。
**可以挪到后面**的：`37.10 / 37.11 / 37.12 / 37.13`（不阻塞「能玩」，只阻塞「能存」）。

### 37.1 M4.0 骨架 + 中文字体

#### 规则（一句话）

建出项目的**第一个场景**并注册成主场景，给所有界面装一个**能显示中文的全局主题**。

#### 要改哪里

| 文件 | 改什么 |
|---|---|
| `project.godot` | 加 `[application] run/main_scene="res://scenes/main.tscn"`；加 `[display] window/size/viewport_width=1280` / `viewport_height=800`（现在啥都没有，默认窗口放不下棋盘） |
| `scenes/main.tscn` | **手写最小结构**：一个根 `Control` + 挂 `src/ui/main_screen.gd`，节点十几行 |
| `src/ui/main_screen.gd` | `_ready()` 里 `theme = UiTheme.make_theme()`，然后用代码建控件（标题 Label + 当前块占位） |
| `assets/fonts/README.md` | 写清「当前走系统字体 `SystemFont`、依赖 Microsoft YaHei、发布前要决定是否内嵌 Noto Sans SC（SIL OFL，约 10MB）」 |

`src/ui/ui_theme.gd` 与 `src/ui/card_view.gd` **已交付**（commit `1847bc3`），不要重写。

#### 验收（4 条，逐条打勾）

| # | 判据 | 怎么验 |
|---|---|---|
| 1 | 主场景能加载 | `& $g --headless --path . --quit-after 3` 退出码 0，且**不出现** `Failed to load main scene` |
| 2 | 中文字形可用 | `& $g --headless --path . --script res://tools/check_font.gd` 打印 `[FONT OK] <字体名>` 且退出 0 |
| 3 | 中文真的是字 | 开窗口截一张图，标题的字不是方块 |
| 4 | 没弄红主套 | `run_tests.bat` 仍 `ALL GREEN`（加上场景与脚本后不许多出 `SCRIPT ERROR`） |

#### 坑（4 条）

1. **默认字体没有中文字形，且不报错**。Godot 内置 Open Sans SemiBold 完全没有 CJK 字形，中文一律显示成
   `□□□□`。这不是 bug，是字体缺字形。必须用 `SystemFont` + `font_names`，`UiTheme.make_font()` 已经做好。
2. **`Font.has_char()` 的入参是 int 码位，不是字符串**。写 `f.has_char("中")` 会静默永远 false。
   正确写法 `"中".unicode_at(0)`。`tools/check_font.gd` 里已经踩过并修好，照抄那行。
3. **`.tscn` 手写，不要用编辑器拖**。编辑器生成的场景几百行、带 `uid://` 与 `ext_resource`，
   **几乎无法 review diff**，两人改同一场景必冲突。约定：`scenes/` 只放「根节点 + script」，控件全在脚本里建。
   副作用是「在编辑器里打开场景是空的」——这是刻意换来的可维护性。
4. **改 `project.godot` 后必须 `--import`，否则新场景不注册**。而且 `run_tests.bat` 的 PART 1 不会因此报错
   （它跑的是 `--script`），只有第 1 条验收命令能发现——所以这条必须手工验。

### 37.2 M4.1a 只读快照 + 合法动作查询

#### 规则（一句话）

给 UI 一个**只能看、不能改**的数据入口，以及「这张卡能打谁」「这个单位能去哪」的权威答案。

#### 要改哪里

| 方法 | 签名 | 语义 |
|---|---|---|
| `snapshot` | `() -> Dictionary` | 纯读地打包当前局面：手牌 / 三条线每格单位 / 双方 HQ 血量 / 能量 / 回合数 / `opening_phase` / `is_over` / `outcome` / 最近 N 条日志 |
| `legal_targets` | `(card: Card) -> Array[Unit]` | 这张卡现在能打哪些单位（必须与 `play_card` 的拒绝条件完全一致） |
| `legal_moves` | `(unit: Unit) -> Array` | 这个单位能移到哪些 `(line, index)` |
| `legal_attacks` | `(unit: Unit) -> Array[Unit]` | 这个单位能打哪些单位 |

`legal_*` 的判据只有一条：**同样的输入，`play_card` / `move_unit` / `attack_unit` 会拒绝的，这里就不能返回**。
两份实现必然对不上，所以这些函数应该**内部复用**已有的校验逻辑，不要另写一套规则。

#### 验收：`tests/pending/ui_snapshot_test.gd`（≥12 项）

| # | 断言 |
|---|---|
| 1 | 快照里手牌张数 == `hand.size()` |
| 2 | 快照里三条线每格单位与 `board.unit_at()` 一致（3×5 全查） |
| 3 | 双方 HQ 血量正确 |
| 4 | `energy` / `turn` / `opening_phase` / `is_over` / `outcome` 都在 |
| 5 | **纯读**：连续调 `snapshot()` 100 次后，`get_log()`、手牌数、场上单位数完全不变 |
| 6 | `legal_targets` 返回的每个目标，`play_card` 都成功（或至少不被「非法目标」拒） |
| 7 | `play_card` 会拒的目标不在 `legal_targets` 里 |
| 8 | `legal_moves` 不含该单位当前格 |
| 9 | `legal_attacks` 与 `attack_unit` 的接受集合一致 |

#### 坑（4 条）

1. **`snapshot()` 里绝对不能有副作用**。UI 每次刷新都会调它，任何「顺手 tick buff」「顺手抽牌」
   都会变成「看一眼就改变游戏」。测试第 5 项就是抓这个的。
2. **不要在 UI 里重写规则**。`legal_targets` 内部应该调 core 已有的判定；写第二份规则，M3.6 改元素规则时必然漏。
3. **别把 `Card` / `Unit` 对象直接塞进快照的深层结构**。快照里给 `Unit` 的地方给 `Unit` 是允许的
   （UI 要读 `hp` / `attack`），但**不要给 UI 一份能改回去的引用链**（比如直接暴露 `buffs` 数组本体，要 `.duplicate()`）。
4. **`Array[Card]` 类型化数组不能直接赋 `filter()` 的结果**，要逐项 `append`。

### 37.3 M4.1b AI 单步

#### 规则（一句话）

把「AI 跑完整局」拆成「AI 走一步」，让 UI 能一步一步放动画。

#### 要改哪里

`src/core/battle.gd` 新增 `func ai_step() -> bool`：让**当前行动方**的 AI 走一步，返回「是否还有后续步」。
`run_auto()` 内部改成循环调 `ai_step()` —— 这是必须的，否则两条 AI 路径会分叉。

#### 验收：`tests/pending/ui_ai_step_test.gd`

| # | 断言 |
|---|---|
| 1 | 循环 `while b.ai_step(): pass` 能走完敌方一个回合，不卡死、无 `SCRIPT ERROR` |
| 2 | **`run_auto()` 语义不变**：取 10 个固定 seed，改动前后的终局 `turn` / `outcome` 逐一致 |
| 3 | 对局已结束时再调 `ai_step()` 返回 `false` 且不报错 |
| 4 | 玩家回合期间调 `ai_step()` 是明确的 no-op（返回 `false`），不会替玩家出牌 |

#### 坑（3 条）

1. **第 2 条是这块唯一真正重要的验收**。把 `run_auto` 改走 `ai_step` 却没跑 seed 对比，
   等于在没人看守的情况下换了 AI 的全部行为 —— 平衡基线（48.0% / 13.0 回合）会悄悄漂移。
2. **`ai_step()` 必须在「无事可做」时返回 `false`**，否则 UI 的循环会死转。
3. 别把 `_ai()` 里的逻辑复制一份到 `ai_step()`。`ai_step` 应该只是把 `_ai()` 里「做一件事」拆出来。

### 37.4 M4.2 手牌 UI

#### 规则（一句话）

把玩家手牌画出来，能选中、能换牌。**卡面用已交付的 `src/ui/card_view.gd`，不要重画。**

#### 要改哪里

| 文件 | 职责 |
|---|---|
| `src/ui/hand_view.gd`（`Control`） | 只负责把 controller 算好的位置画出来（卡宽、间距、选中态） |
| `src/ui/hand_controller.gd`（**继承 `RefCounted`，不继承 `Control`**） | 全部逻辑：给定「快照 + 手牌张数 + 一次点击」→ 返回「要做什么」。**只有它需要被测试覆盖** |
| `tests/pending/ui_hand_flow_test.gd` | 覆盖 controller |

`src/ui/card_view.gd` 已交付（`set_card(dict)` 换卡、`CARD_W=168` / `CARD_H=228`）。

#### 验收

| # | 判据 |
|---|---|
| 1 | 注入 1 / 4 / 9 张假快照，`hand_controller` 返回的「每张卡宽度 / 可见张数」断言正确 |
| 2 | 窗口里 4–9 张不重叠、不溢出屏（9 张 = `Battle.MAX_HAND` 满手牌不挤压） |
| 3 | `opening_phase` 为真时出现「换牌」按钮，点选 ≤N 张 → 调 `mulligan("player", 选中)` → 手牌刷新 |
| 4 | 选中切换的返回值正确（同一次点击两次 = 取消） |

#### 坑（3 条）

1. **逻辑必须在不继承 `Control` 的类里**。现有 17 个测试都是 `extends SceneTree`，主循环不跑，
   `Control._ready()` / 布局完全不执行 → 对 `Control` 写断言必然测不到东西（要么全空，要么 `is_inside_tree()` 假）。
2. **不要在 `_process` 里每帧重建卡面**。回合制本来不该有逐帧逻辑；只在状态签名变化时重建。
   签名可以是 `turn + energy + hand.size() + 存活单位数 + 双方 HQ 血量`。
3. **9 张是硬上限**（`Battle.MAX_HAND`）。手牌区要按「最坏情况 9 张」算卡宽，别按 4 张算。

### 37.5 M4.3 出牌交互

#### 规则（一句话）

点牌 → 高亮合法目标 → 点目标 → 调 `play_card` → 刷新；中途可取消。

#### 要改哪里

`src/ui/play_controller.gd`：一个三态状态机 `idle / card_selected / target_selected`，
入参是「快照 + 点击事件」，返回值是「要调 `play_card` 还是什么都不做」。合法目标集一律来自 `legal_targets`。

#### 验收：`tests/pending/ui_play_flow_test.gd`

| # | 断言 |
|---|---|
| 1 | 合法路径 4 步（点牌 → 点目标 → 出牌成功 → 回 idle） |
| 2 | 非法目标被拒，且 **`play_card` 一次都没被调用** |
| 3 | 右键 / ESC 回 idle 且选中态清空 |
| 4 | 出牌成功后手牌 −1、能量下降、日志新增 ≥1 行（对照 `snapshot()`） |
| 5 | 能量不够的牌点不动（不能进入 `card_selected`） |

#### 坑（3 条）

1. **「调了几次 `play_card`」必须能断言**。测试里用一个假 `Battle` 或计数器，别真的去打真对局 ——
   否则「非法目标被拒」和「合法目标成功」看起来一样。
2. 别在 UI 里判断「能量够不够」。那是 core 的规则，`legal_targets` 已经隐含了它。
3. 取消路径要清干净所有中间态，否则下一次点牌会带着脏状态。

### 37.6 M4.4a 战场只读

#### 规则（一句话）

把三条线 × 5 格画出来，HQ 单独样式，单位带攻防血与已行动标记。**先只读，不做交互。**

#### 要改哪里

`src/ui/board_view.gd` + `src/ui/unit_view.gd`。线顺序严格 `Board.LINES`
（`["enemy_support", "front", "player_support"]`），HQ 落在支持线的 `HQ_SLOT == 0`，其余 4 格。

#### 验收：`tests/pending/ui_board_view_test.gd`

| # | 断言 |
|---|---|
| 1 | 用构造快照断言「哪个 `(line, index)` 渲染到哪个格」的映射表，**3×5=15 个位置无错位** |
| 2 | HQ 只出现在两条支持线的 0 号格，不占 `UNIT_SLOTS_PER_SUPPORT` 的 4 格 |
| 3 | `has_moved` / `has_attacked` 为真时单位有可见标记（灰化或角标）——截图对比开/关两态 |

#### 坑（3 条）

1. **`HQ_SLOT == 0`，支援线 0 号格是 HQ，不是单位格**。画成「5 个平级格子」是这块最常见的错。
   参考 `tests/` 里那个老坑：`board.place(unit, "player_support", 0)` 会**静默返回 false**（格子被 HQ 占着）。
2. **线顺序不能按「上中下舒服」排**，必须按 `Board.LINES` 的顺序来，否则敌方/我方上下颠倒。
3. **只读块不要顺手加点击**。带着交互一起调，出错时分不清是「画错了」还是「点错了」——
   这就是为什么 M4.4 要拆成 a / b 两半。

### 37.7 M4.4b 战场交互

#### 规则（一句话）

选中己方单位 → 高亮可移动 / 可攻击的格 → 点下去 → 调 core 的方法。

#### 要改哪里

`src/ui/board_controller.gd`（状态机），高亮集合**必须**来自 `legal_moves` / `legal_attacks`。

#### 验收：`tests/pending/ui_board_flow_test.gd`

| # | 断言 |
|---|---|
| 1 | 选中己方单位 → 高亮格集合 **== `legal_moves` 集合**（不多不少） |
| 2 | 点格 → `move_unit` 被调用一次，参数是 `(unit, to_line, to_index)` |
| 3 | 攻击路径同理，目标集 == `legal_attacks`；打 HQ 也能选中 |
| 4 | 召唤失调的单位能选中但无高亮，点空白处取消 |

#### 坑（3 条）

1. **「不多不少」是双向断言**。只断言「`legal_moves` 里每个都高亮了」会漏掉「多高亮了非法格」，
   而那才是真 bug（玩家点了被打回来）。
2. **召唤失调 ≠ 不能选中**。要能选中看信息，只是不能行动。
3. 攻击 HQ 走的是 `legal_attacks` 里返回的那条路径，别在 UI 里特判「打 HQ」。

### 37.8 M4.5 回合流转与结算

#### 规则（一句话）

能量条 / 回合数 / 结束回合按钮 / AI 回合遮罩 / 胜负结算面板。

#### 要改哪里

`src/ui/turn_bar.gd`、`src/ui/result_panel.gd`、`src/ui/turn_controller.gd`。

#### 验收

| # | 判据 |
|---|---|
| 1 | 点「结束回合」→ `end_turn()` → 循环 `ai_step()` 直到对方回合结束 → 回到玩家回合，**全程 UI 不卡死** |
| 2 | AI 行动期间输入被遮罩（点牌无效） |
| 3 | `is_over()` 为真时弹结算面板，文字取 `outcome()`（WIN / LOSE 都要能显示），按钮「再来一局 / 回主菜单」可用 |

#### 坑（2 条）

1. **AI 回合要真的把控制权交还主循环**。用 `await` 或分帧，别在一个 `_on_pressed` 里同步跑完整个 AI 回合 ——
   那样窗口会假死，玩家看不到任何 AI 动作。
2. 结算面板出现后要**停掉输入**，否则玩家能继续点棋盘。

### 37.9 M4.6 动画与反馈（可整体关闭）

#### 规则（一句话）

伤害跳字、攻击位移、出牌飞入、回合横幅 —— **全部可 `await` 也可跳过**，且关掉不影响任何结算。

#### 要改哪里

`src/ui/fx.gd`：`play_damage / play_attack / play_card_fly / play_turn_banner`，
全部先看 `fx_enabled`，为 false 立即 return；为 true 时用 `Tween`。

#### 验收

| # | 判据 |
|---|---|
| 1 | `fx_enabled = false` 时所有动画函数立即返回；跑一局 `turn` 数与无动画版本一致 |
| 2 | **动画期间数据已落地**：先改数据再播动画，所以关掉动画不改变任何结算结果 |
| 3 | 连续快速点两次出牌不会重复触发动画（防重入） |

#### 坑（2 条）

1. **顺序反了是这块的经典 bug**：先播动画再改数据，一旦动画被打断（关掉、切场景），
   数据就停在半路 —— 出现「血条不动但单位死了」。
2. Tween 是最容易随布局改动反复重做的一层，所以放在功能稳定之后（M4.3/4.4b/4.5 之后）。

### 37.10 M4.7 主菜单 / 关卡选择

#### 规则（一句话）

启动进主菜单：新游戏 / 继续（有存档才亮）/ 设置 / 退出；关卡列表从 `data/tables/enemies.json` 生成。

#### 验收

| # | 判据 |
|---|---|
| 1 | 启动进主菜单；四个按钮状态正确 |
| 2 | 关卡条目数 == `enemies.json` 数据条数（**改 JSON 后重启界面跟着变**，不许写死） |
| 3 | 选关 → 进场 → 打完 → 回主菜单，三场景来回切 3 次 `is_instance_valid` 检查通过 |

#### 坑（2 条）

1. **UI 里不许出现中文卡名 / 关卡名字面量**。全部从 `data/` 读，这是 `docs/architecture.md` 的禁令之一，
   `preflight` 第 `[9]` 项会查 `src/ui/` 里的裸字段读取，但中文字面量要人工看一眼。
2. 场景切换要 `queue_free()` 干净，否则旧场景的 `Tween` 还在跑。

### 37.11 M4.8 设置

#### 规则（一句话）

音量、动画开关、语言（v1 只有中文，占位），存 `user://settings.cfg`。

#### 验收

| # | 判据 |
|---|---|
| 1 | 改动后立即生效并写入 `user://settings.cfg`；重启后读回（配置文件内容可机器比对） |
| 2 | 音量走 `AudioServer.set_bus_volume_db`，静音时 `0` 不报错 |
| 3 | 语言下拉只有「简体中文」且不崩溃；选其它值不会写坏配置 |

#### 坑（1 条）

**`res://` 打包后只读**。`FileAccess.open("res://settings.cfg", WRITE)` 在编辑器里能过、导出后必失败
（而且是在玩家机器上失败）。一律 `user://`，落在 `%APPDATA%\Godot\app_userdata\<项目名>\`。

### 37.12 M4.9a 存档：结构 + 读写 + 校验

#### 规则（一句话）

存「重建一局所需的最小信息」，不存整个 `Battle`。

#### 要改哪里

`src/core/save_system.gd`：`SAVE_VERSION := 1`、`save_game(state: Dictionary, slot: int) -> bool`、
`load_game(slot: int) -> Dictionary`、`has_save(slot: int) -> bool`。存档内容 = `snapshot()` 的子集 + 关卡/牌组 id。

#### 验收：`tests/pending/save_test.gd`（≥10 项）

| # | 断言 |
|---|---|
| 1 | 存 → 读，内容深比较一致 |
| 2 | 版本号写入正确 |
| 3 | 缺字段被拒（返回空字典 / false，不崩） |
| 4 | 落盘路径是 `user://saves/slot1.json`（打印实际路径人工看一眼） |
| 5 | `core/` 里不出现任何 `Control`（`preflight` `[9]` 会查） |

#### 坑（2 条）

1. **不要序列化整个 `Battle`**。里面有 `Card` / `Unit` / `Board` 三层引用，直接序列化等于把 core 的内部
   结构钉死成文件格式，以后改字段就要写迁移。
2. **`user://` 不是 `res://`**。见 37.11 坑 1。

### 37.13 M4.9b 存档：版本迁移 + 损坏兜底

#### 规则（一句话）

旧版本存档能升上来，坏存档不崩、备份、重置。

#### 要改哪里

`src/core/save_system.gd` 加 `_migrate(from: int, data: Dictionary) -> Dictionary`，
以及「读失败 → 备份成 `*.bad` → 返回空 → 界面提示」这条兜底链路。

#### 验收：`tests/pending/save_migrate_test.gd`（≥8 项）

| # | 断言 |
|---|---|
| 1 | v0 假档能升到 v1 |
| 2 | 未知**高**版本被拒（返回空，不是崩溃） |
| 3 | 手工把存档改成乱码 → 不崩、自动备份 `*.bad`、提示「存档损坏已重置」 |
| 4 | 迁移用的是**测试内构造的旧档**，不依赖仓库里留旧文件 |

#### 坑（1 条）

**迁移测试要在测试里构造旧档**，不要往仓库里提交一份 `slot1.v0.json` 当夹具 —— 那份文件会过时，
而且没人知道它对应哪个字段版本。

---

## 38. M4 全阶段通用规矩（每块都适用）

### 38.1 统一开工 / 收工动作

M4 每一块都按同一个模板走，不要临时发明流程。目的是把「返工轮数」压到 1 轮以内 ——
M3 的实测已经证明，日历进度的瓶颈是 round-trip 次数，不是打字速度。

| 阶段 | 动作 | 判据 |
|---|---|---|
| 开工前 | 报预计用时：`预计 X–Y h（依据：§37.N 难度 ★★ + 交付物 N 个文件）` | 与 §37.0 表对得上；对不上先说清为什么 |
| 开工前 | 跑一次 `run_tests.bat`，确认基线全绿 | 拿到「改动前」的绿，否则以后分不清是谁弄红的 |
| 写代码 | 只碰本块「交付物」列出的文件；**想改别的文件先停下来说明** | `git status` 里不出现计划外文件 |
| 自测 | 本块的 `tests/ui_*_test.gd` / `save_*_test.gd` 绿；无 `[FAIL]`、无 `SCRIPT ERROR` | **退出码 0 不等于通过**，必须看终端输出 |
| 收工 | `run_tests.bat` 全绿 + 三条验收判据逐条打勾 + 截一张图 | 三项都齐才算 done |
| 收工 | 记录实际用时；偏差 >2 倍时写一句原因 | 便于下一块继续校准 |

**测试落位沿用 M3**：新测试先写进 `tests/pending/`，主套全绿后 `git mv` 到 `tests/` 才启用；
启用时同步文件末尾的 `EXPECTED_CHECKS`。不要让 UI 阶段出现「测试写在 pending 里躺了三块」。

### 38.2 M4 完成判据（8 条，全部同时成立）

| # | 判据 | 怎么验 |
|---|---|---|
| 1 | 能开窗口用手打完一整局：主菜单 → 选关 → 打完 → 结算 → 回主菜单，不报错不卡死 | 人工 3 局（赢 1 / 输 1 / 中途退出 1） |
| 2 | 中文全部正常 | `tools/check_font.gd` 退出 0 + 3 张截图 |
| 3 | 能存能读：关掉重开，「继续」回到存档点 | 存档在 `user://`，读回后 turn / 血量 / 手牌一致 |
| 4 | 坏档不崩：提示 + 备份 + 重置，游戏能继续 | 人工 1 次（出现 `*.bad`） |
| 5 | `run_tests.bat` 仍 ALL GREEN，新增测试已从 pending 迁出 | `===== ALL GREEN =====` |
| 6 | core 里没有界面代码，UI 无裸字段读取 | `preflight` 第 `[9]` 项 PASS |
| 7 | 数据全部来自 `data/`：`src/ui/` 里没有中文卡名 / 关卡名字面量 | 人工 `grep` 一眼 |
| 8 | 文档同步：本节进度表打勾、`HANDOFF` 更新、`README.md` 写明「怎么开窗口玩」 | 人工读一遍 |

### 38.3 M4 明确不做（防止范围膨胀）

多语言全量翻译、联网 / 对战、美术资源（卡面图 / 立绘）、关卡编辑器、平衡调参、
音效、新手引导、导出打包 / 商店页 / 演示 GIF（M5）、重构 core。

### 38.4 三条「看着更快的错路」

| 错路 | 为什么看着快 | 实际后果 |
|---|---|---|
| 先做交互再做布局（跳过 37.6 直接做 37.7） | 「反正最后都要点」 | 布局改 3 次 → 坐标硬编码的点击判定跟着改 3 次 → 每轮都要人工点一遍，返工量比先做只读大得多 |
| UI 直接读 `battle.hand` / 直接调 `_ai()`（跳过 37.2/37.3） | 省 2–3 h | core 从此被 UI 钉死：改手牌容器、给 AI 加流派，每次都要连带改 UI。M3.6 元素 v3 就是因为早期结构没抽象才改那么久 |
| 一次把 11 个界面全搭出来再统一调 | 「先把架子搭完」 | 字体 / 主题 / 刷新策略任何一个定晚了，5 个界面一起返工；而且没有一块是可验收的 |

**一条反向判据**：如果某一块做完，你**没法用一条命令或一个截图证明它成了**，说明这块切大了 —— 回去拆。

---


## 39. M3.4 前置：AI 选目标（清 M3.2 遗留）· ✅ 已完成 2026-11-27

> **结论：已完成。** 主套 19 文件 **499/499**，`ai_guard_test` **14 项**已启用。落地数据见 §39.9。
> 开工原文（教训细节）已归档：git 历史 + `docs/HANDOFF-2026-11-23.md` §23。

### 39.0 为什么做这一块

M3.2 的 AI 选目标标准是「**不是 guard**」而不是「**没被保护**」。真实卡池出现 guard 卡后，
AI 会为了打一个被保护的 victim 白扔整个回合。M3.4 正在往卡池里加真实 guard 卡，
所以必须先清掉 —— 否则加完 guard 卡，平衡模拟会跑出一堆「敌方整回合不动」的局，读数全是废的。

### 39.1 规则（S1–S6，跨块复用）

| 编号 | 规则 |
|---|---|
| S1 | AI 的单位只要还有合法目标，就必须真的打出去，**不允许空过一整个回合** |
| S2 | 优先级：**敌方 HQ（可达且未保护）> 未保护的非 Guard 单位 > Guard 本身** |
| S3 | 被 Guard 保护的友军**永远不该被选成目标**（打了必被拒 = 白扔） |
| S4 | Guard 本身**永远是合法目标**（Guard 之间互不保护） |
| S5 | `_is_guarded()` 对不在场上的单位返回 `false`，**不能崩** |
| S6 | 目标清单扫**全部三条线**（`Board.LINES`），不能只扫 `front` |

### 39.1a S2 的三档定义（判定顺序不能乱）

| 档 | 装什么 | 怎么写 |
|---|---|---|
| 0 | 敌方 **HQ** | 先 `out.append(_opposite_hq(owner))`；**HQ 被保护也照样进档 0**，让 `attack_unit` 去拒，拒了自动落档 1/2 —— 这就是 S1 的实现方式 |
| 1 | 不受保护的**非 Guard** | `if u.is_guard(): guards.append(u)  elif not _is_guarded(u): out.append(u)` |
| 2 | 敌方 **Guard** | 同一个 `guards` 数组，最后 `out.append_array(guards)` |

排除项：己方、`null`、`u.is_hq`、**被保护的非 Guard**。**必须先判 `is_guard()` 再判 `_is_guarded()`**。
档内不排序（按 `units_in()` 的格子下标升序，稳定可复现）。

### 39.1b 实现路线：三个桶，不要堆

实测单次耗时：扫三条线收集 12.63 µs、复制 + `sort_custom` 排 15 项 36.08 µs、三桶 `append` 9.73 µs。
`sort_custom` **不稳定**（实测全同优先级输入 n≥17 起开始乱序），棋盘上限 14 碰不到，但那是运气不是保证。
清单**每次现算、不缓存**（`_is_guarded()` 依赖当前局面）。

### 39.2 病灶（`src/core/battle.gd` 原 157–168 行）

| 分支 | 病灶 |
|---|---|
| `has_unit_of("front") == owner` | 一律 `attack_unit(u, _opposite_hq(owner))`，**返回值没人接** → HQ 被保护时整个单位白过，不换目标、不报错、无日志 |
| `has_unit_of("front") == _opposite(owner)` | `find_first_attackable()` 筛的是「不是 Guard」，对方前线全是 Guard 时返回 null → **全队 `break`** |

结构性根因：`if/elif` 用「前线归谁」当总开关，**前线空 / 两边都有 → 一个都不打**。

### 39.3 要改哪里

- `src/core/battle.gd`：① `_is_guarded()` 开头补 `target == null`、`position_of` 之后补 `tmp.is_empty()`（取下标**之前**）；② `_ai()` 攻击段换成「遍历三条线所有己方攻击手 → 每人拿同一份清单依次试」；③ 新增 `_ai_attack_targets(owner) -> Array[Unit]` 与 `_ai_attack(u, owner) -> bool`。
- `src/core/board.gd`：**不动**。`find_first_attackable()` 保留（它已是「被抛弃的旧副本」，但 `guard_test` 没断言它，删了没好处）。

### 39.4 验收（`tests/ai_guard_test.gd`，14 项，2026-11-27 已启用）

| # | 断言 | 项数 |
|---|---|---|
| [1] | 玩家 HQ 被 Guard 保护 → AI 改打 **Guard 本身**，且 `has_attacked == true` | 4 |
| [2] | 玩家前线只有 Guard → 敌方支援线单位打这个 Guard，HQ 不掉血 | 3 |
| [3] | 被保护的 victim 一点血不掉，Guard 掉血 | 3 |
| [4] | 同线「Guard + 普通单位」→ 优先打普通单位，Guard 不挨打 | 3 |
| [5] | 不在场上的单位 `_is_guarded()` 返回 false，无 `SCRIPT ERROR` | 1 |

`validate_data` PASS；`balance_sim --games 200 --seed 1` → 45.0% / 13.4 / 0%（**与改动前逐位相同**；13.0 是历史笔误）。

### 39.5 三条跨块通用的坑

1. **`attack_unit()` 的返回值必须接**。GDScript 不报「你没用返回值」，只有测试能抓 —— 整个缺陷的根。
2. **别写 `while not attack_unit(u, 同一目标)`**。参数没变返回值就不会变，那是死循环（实测挂死 30 s）。
3. **类型化数组会「假红」**：`-> Array[Unit]` 里返回无类型 `Array` 报 `SCRIPT ERROR`，**而且内容一起丢**（返回空数组），看起来像「一个目标都没有」。

（另有 7 条已并入本文 §「已完成块留下的硬规矩与坑」，原文见 git 历史 §39.5。）

### 39.6 第一轮评审（2026-11-27，针对当时学员 WIP）

| 学员改的地方 | 状态 | 一句话 |
|---|---|---|
| `_is_guarded()` 两个守卫（S5） | ✅ 对 | 那条 SCRIPT ERROR 已经消失 |
| `cards.json` 加两张卡 | ✅ 对 | 15 种 / 57 张 |
| 「三个桶」思路 | 🟡 半对 | 骨架出来了，但装错了、拼错了、返回错了 |
| `_ai()` 攻击段 | ❌ 错 | 第一分支死循环、第二分支根本没改 |
| `_ai_attack()` | ❌ 空壳 | 直接 `return false`，红基线与原始一模一样 |

**`_ai_attack(attacker, owner)` 的正确职责（一句话）**：向目标清单要一份按优先级排好的敌方目标列表，
从前往后依次 `attack_unit`，**第一个成功就 `return true`**，全失败 `return false`。
**AI 里不要再复述一遍选目标规则**，复述 = 同一套规则两个副本，迟早分歧（`find_first_attackable` 就是那个被抛弃的副本）。

**为什么「再试一次」永远不可能成功**：`attack_unit` 拒一次之后局面没有任何变化 —— 被保护还是被保护、
够不着还是够不着。要换的是**目标**，不是重试次数。

### 39.7 五条实测红绿指纹（改完自己对照）

| # | 故意改成 | `ai_guard_test` 结果 |
|---|---|---|
| A | `_ai_attack` 直接 `return false` | **6 红**，与原始基线逐条相同 |
| A' | 只试清单第一个目标 | **6 红**，同上（「不换目标」=「不实现」） |
| B | 判定顺序写反（先判保护再判 Guard） | **[4] 红 2 项**：`优先打普通单位（5 → 2）（期望 2，实际 5）` + `Guard 这一回合没被打（期望 6，实际 3）` |
| C | 档 0 先过滤「HQ 被保护就不入列」 | **14/14 全绿** —— 测试区分不出这两种写法；选「不过滤」只因让 `attack_unit` 当唯一权威 |
| D | `_is_guarded` 恒 `return true` | **[1][3][4] 红** —— 证明测试真的在判保护，不是自证 |

### 39.8 施工背景（三个对象的能力边界）

| 对象 | 有什么 | 没有什么 |
|---|---|---|
| `Board` | `LINES`、`units_in`、`position_of`（不在场上返回 `[]`）、`unit_at`、`find_first_attackable`（**筛法不符合 S2**） | 不知道怎么算「被保护」（那是战斗层） |
| `Battle` | `_is_guarded()`（权威判据）、`_opposite_hq()`、`_energy_of()`、`attack_unit() -> bool` | 没有现成的「合法目标清单」 |
| `Unit` | `can_attack()`、`operation_cost`、`is_guard()`、`owner`、`is_hq` | 不知道自己被不被保护 |

**选路线 A**（一个函数出清单 + 一个函数依次试），没选「每个分支各写一遍兜底」—— 后者的第一分支打完 HQ 要接返回值换目标、
第二分支要把 `find_first_attackable` 换成三档筛选，等于同一套规则写两遍。

### 39.9 落地记录（2026-11-27 完成，学员实现 + 教练核验）

| 项 | 结果 |
|---|---|
| `run_tests.bat` | **ALL GREEN 19 file(s)**、`[详细自检] PASS（14 项）`、退出码 0 |
| 主套 | **499 项 / 0 红** |
| `validate_data` | PASS（15 种 / 57 张，两 deck 各 39） |
| `balance_sim --games 200 --seed 1` | 45.0% / 13.4 / RUNNING 0% —— 与改动前**逐位相同** |
| 反假绿 B（判定顺序写反） | **2 红**，与 §39.7 指纹完全对上 |
| 反假绿 D（`_is_guarded` 恒 true） | **8 红**（[1]–[5] 全炸；比参考实现多 3 项，因为学员版也用它做前置筛选，方向正确） |

---

## 40. M3.4 卡池 20+ 种（数据块 · 创意归学员）· ✅ 已完成 2026-11-27

> **结论：已完成。** 卡池 **15 种 / 57 张 → 20 种 / 68 张**，`validate_data` 0 错 0 警，主套全绿。

### 40.0 这块和其他块不一样在哪

**测试不会因为你加卡而变红，也不会因为卡设计得好而变绿**（见 §40.4 实测）。
创意是学员的活（BACKLOG A7 🎨）；教练侧只负责三件事：数据规则不被破、测试断言动态推导（§40.3）、
balance 判据写清（§40.4）。**教练不代写卡牌创意，也不给「你就做成这样」的成品条目。**

### 40.1 目标（开工时 → 完成时）

| 项 | 开工（15 种 / 57 张） | 完成（20 种 / 68 张） |
|---|---|---|
| 卡牌种类 | 15 | **20** ✅ |
| 展开张数 | 57 | **68**（单位 40 + 指令 28） |
| 指令 / 单位 | 7 / 8 | 7 / **13** |
| 兵科 | infantry 4 / tank 1 / artillery 1 / fighter 1 / bomber 1 | infantry 7 / tank 2 / artillery 2 / fighter 1 / bomber 1 ✅ |
| 关键词 | `blitz` 2 / `guard` 1 | `blitz` **4** / `guard` 1（Guard 仍只 guarder 一种） |
| 元素 | fire 3 / water 1 / lightning 2 / ice 1 / geo 1 / **wind 0** / none 7 | fire 4/13、geo 2/5、ice 1/2、lightning 3/9、**wind 1/3**、water 2/8、none 7/28 ✅ |

### 40.2 数据硬规则（`tools/validate_data.gd`，一条都不能破）

- `type` ∈ `unit` / `order`（漏写会被 `Card.from_dict` 默认成 `order`）。
- `cost >= 0`；`count > 0` 且 **`count <= limit`**（per-card，缺省 4）。
- `element` ∈ `none / fire / water / lightning / ice / wind / geo`（**复合元素 v3 起已删除，写就报错**）。
- 单位卡必须有 `attack >= 0`、`defense >= 0`、`unit_class` ∈ `["", infantry, tank, artillery, fighter, bomber]`。
- 指令卡 `kind` ∈ `damage / shield / heal`。
- `keywords` 只认 `blitz` / `guard`；未知词只 warning —— **拼错 `blitzz` 不会红，只会静默变成一张没关键词的卡**。
- `data/decks/*.json` 不用动（新卡不进 deck 完全合法）；decks 只校验 39 张 + 每卡 ≤ 自己的 `limit`。

### 40.3 教练侧已经证明：加卡不会弄红任何测试

- `tests/data_test.gd` 的牌库断言**动态推导**（自己读 `cards.json` 按 `count` 累加算 expect），`EXPECTED_CHECKS` 与卡数无关。
- 全仓库搜「57 / 49 / 15」搭配「张 / 种」**零命中**，没有硬编码卡数。
- 实证：连加 7 张 → 22 种 83 张，`run_tests.bat` **19 文件全绿**。
- 一个副作用：17 个测试用 `DataLoader.load_cards()` 当牌堆，加卡后牌序会变，但断言不依赖牌序（已实证）。

### 40.4 一条必须先知道的实测结论：`balance_sim` 对卡池**零敏感**

| 卡池 | `deck=` | 结果（`--games 200 --seed 1`） |
|---|---|---|
| 15 种 57 张（开工时） | 29 张 | `WIN 90 / LOSE 110` · 45.0% · 13.4 回合 · 0% |
| 22 种 83 张（+7 张正常卡） | 55 张 | **一模一样** |
| 再 +3 张明显破坏平衡的卡（atk9/def9、atk99/def99 带 blitz、atk20/def20） | 59 / 63 张 | **还是一模一样** |
| **20 种 68 张（实际交付）** | **40 张** | **还是一模一样** ✅ |

根因（已定位到行）：
- `src/core/battle.gd:51-54` `setup()` 把 `p_deck` 复制进 `deck` 和 `enemy_deck` —— **双方同一副牌**。
- `src/core/battle.gd:110-111` `first_move = "enemy" if rng.randi_range(0,1) else "player"`。
- 探针实测 seed 1..200：**玩家先手 90 次 / 敌方先手 110 次**，恰好等于 `WIN 90 / LOSE 110`；40 局比对 `first_move` 与实际结果 **match=40 / mismatch=0**。

**即胜负 100% 由「谁先手」决定，卡池组成对结果零影响。**
所以加完卡 balance **应该**还是 45.0% / 13.4 / 0%，**它不变是正常的，变了才说明你动了别的东西**。
别为了「让 balance 好看」去调卡数值 —— 平衡归 M3.8（issue #5），而 M3.8 的前置是 M3.8a + 先手补偿。

### 40.5 缺口盘点（当时给学员的思路，已完成的部分打勾）

1. ✅ **wind 元素是 0** —— 已补 1 种（`wind` 风法师）。
2. 部分 —— 稀有度/费用曲线没铺开（cost 集中在 1–4，cost 5–8 只有 2 张）。
3. ❌ **Guard 只有 guarder 一种** —— 仍然只有 1 张，加卡时没补。
4. ❌ **指令卡仍是 7 种** —— 没有新增指令卡。
5. 部分 —— 兵科分布不均（infantry 7 种，fighter / bomber 各 1）。

### 40.6 加卡的两种手段

| 手段 | 适用 | 注意 |
|---|---|---|
| `tools/add_unit_card.gd`（CLI） | 加单位卡 | `--id --name --cost --attack --defense` 必填，`--element --count --unit-class --opcost --keywords --limit` 选填；**只插一行、尾逗号自动处理** |
| 手写 `data/tables/cards.json` | 加指令卡 / 想手工排版 | **必须无 BOM + LF**；写完跑一次 `validate_data` |

编码：20 种 / 68 张时文件 **3819 B / 无 BOM / 25 LF**（学员后来重排成多行缩进格式也合法，`card_lib` 已按卡块定位）。

### 40.7 验收（四条，必须同时成立）

1. `validate_data` **PASS**（0 错 0 警）。
2. `run_tests.bat` **全绿**，`[详细自检]` 项数 **13 或 14**（干净工作区 14，有未提交改动 13）。
3. `balance_sim --games 200 --seed 1` 仍是 **45.0% / 13.4 / RUNNING 0%**（见 §40.4，不变才是对的）。
4. `cards.json` **无 BOM + 全 LF**。

### 40.8 坑

1. 忘了写 `type: "unit"` → 被默认成 `order`，`load_cards` 不会报错，但战斗里当不了单位。
2. `count` 写超过该卡的 `limit` → `validate_data` 报错（不再是统一的 4）。
3. 元素写成 `electro_charged` / `frozen` → **v3 起直接报错**（复合元素已删除）。
4. `unit_class` 空串合法但 `preflight` 会 warn（要求全部单位卡都有兵科）。
5. 多行缩进的 `cards.json` 曾让 `tools/card_lib.gd` 的写回坏掉（已修，见 git 历史 `3668d2e`）。
6. `deck` 里放新卡要自己算 39 张，`_check_decks` 只校验张数不比你要不要用新卡。
7. 加卡后 `ai_guard_test` 等用真实牌堆的测试牌序会变，但断言不依赖牌序（§40.3）。

### 40.9 收工动作（✅ 学员已于 2026-11-27 完成）

跑四条验收 → 报告结果 → 教练侧更新进度表与 README/HANDOFF → 提交 `feat(data):` → 关 issue #2。

### 40.10 落地记录（2026-11-27）

5 张新卡：`wind` 风法师（cost3 / wind / atk2 / def5 / infantry / count3）、
`water` 水之幻形（cost1 / water / atk1 / def2 / infantry / blitz / count4）、
`fire_tree` 爆炎树（cost9 / fire / atk6 / def8 / artillery / count1 / **limit 1**）、
`ret` 若陀龙王（cost9 / geo / atk7 / def9 / tank / count1 / **limit 1**）、
`dog` 忍犬（cost4 / lightning / atk5 / def2 / infantry / blitz / count2 / **limit 2**）。

四条验收全过：`validate_data` PASS（0 错 0 警 / 20 种 / 68 张）、`run_tests.bat` ALL GREEN 19 文件、
`balance_sim` 仍是 45.0% / 13.4 / 0%、`cards.json` 3819 B / 无 BOM / 25 LF。
commit `6d97374`，issue #2 已回帖并关闭。

---

## 41. M3.6 元素 v3（多槽附着）+ 每张卡独立上限 · ✅ 已完成 2026-11-27

> **结论：已完成。** 主套 **20 文件 560/560**，`aura_v3_test` **59 项**已启用。落地记录见 §41.7。

### 41.0 这一块和以往不一样在哪

**这是唯一一块把 `src/` 交给子 agent 写的**（用户 m02281 当时明确授权）。事后（2026-11-27）用户指出
「你造 tools 或测试用途的代码可以让子 agent 实现，而不是直接用子 agent 帮我写代码」，
于是 `src/` 派活被定为**硬规则禁止**（HANDOFF §2.1）。M3.6b 起 `src/` 全部由学员本人写。

### 41.1 两条已拍板的设计决策

1. **多槽（≤3）而不是单槽**：单槽无法表达「水火共存 → 再打雷」这类局面，也是感电/冻结只能靠复合 id 糊弄的根因。
2. **感电 / 冻结改共存型**：`consume 0`，只挂状态（`shock` / `immobilized`），**两个槽都保留**，`electro_charged` / `frozen` 两个复合 id 删除。

### 41.2 给子 agent 的规格（当时的写法，可复用）

要点：①只改指定文件、②只读指定文件、③不 grep 全项目、④不跑测试、⑤**只能用 `edit` 工具**（严禁 PowerShell 重写 `.gd`）、
⑥产出必须无 BOM + LF + Tab + UTF-8。两个子 agent 分别是 `core-aura`（`element` / `unit` / `damage`）与 `battle-aura`（`battle.gd`）。
**收尾永远是教练的活**：子 agent 自报的 4 处疑点里 3 处是真 bug（死分支、`immune_source` 被覆盖、裸 `pop_front`），必须逐条核。

### 41.3 数据迁移

`elements.json` → `schema_version: 3`，只剩 6 个 base，每条加 `"duration": 2`，删 `electro_charged` / `frozen`；
`reactions.json` → `schema_version: 3.0`，`lightning+water` 与 `ice+water` 都改 `consume: 0.0` 并删掉 `aura` 效果，其余 12 条不动。

### 41.4 每张卡独立上限（per-card limit）

`Card.limit`（缺省 4，`Card.DEFAULT_LIMIT`）取代全局 `MAX_SAME_CARD = 4`。六处改动：
`card.gd`（字段 + `from_dict`）· `data_loader.load_deck()`（按 `catalog[id].get("limit", 4)` 比对）·
`validate_data._check_cards()` / `_check_decks()` · `card_lib.validate_unit()` / `blank_unit()` / `add_unit_card.gd --limit`。
**`count` 与 `limit` 语义不同**：`count` 是这张卡在卡池里的展开张数（`load_cards` 用），`limit` 是一副 deck 最多带几张。

### 41.5 迁移测试时踩到的四条真实行为（别再当 bug 修）

1. `tick_auras()` 只返回**本回合到期被移除**的元素，未到期的不在列表里 → 断言写 `not expired.has(FIRE)`。
2. **2U 火打 2U 水：水剩 1U，火残留 `2 − consume(1) = 1U` 也入槽**（v2 是「残留丢弃」，v3 变了）。
3. `_settle_status()` 每回合顺手 `tick_auras()` → dot 结算后 `duration` 已经少了 1。
4. `Board.HQ_SLOT := 0`（支援线 0 号格是 HQ），测试摆单位必须 `index >= 1`，否则 `is_hq` 跳过、dot 不掉血。

### 41.6 验收实测（干净工作区，2026-11-27）

| 项 | 结果 |
|---|---|
| `run_tests.bat` | **ALL GREEN 20 file(s)**、`[详细自检] PASS（14 项）`、退出码 0 |
| 主套 | **560 项 / 0 红** |
| 项数算式 | `499 − 4（battle_m1）+ 1（order）+ 3（status）+ 2（deck_build）+ 59（aura_v3）= 560` |
| `validate_data` | PASS（20 种 / 68 张） |
| `balance_sim` | 45.0% / 13.4 / 0%（逐位不变） |
| `tools/test_card_lib.gd` | 61 项 0 失败 |

### 41.7 落地记录

21 个文件（`src/core` 6 个 / `data` 4 个 / `tests` 9 个 / `tools` 5 个）分三批提交：
`96de50e feat(core)` · `1ad7268 feat(data)` · `0771099 test(m36)` · `2bc1c5f docs(m36)`。
`tests/pending/aura_v3_test.gd` 十段（槽基础 / 叠加封顶 / 槽溢出 / duration / 反应消耗 / 共存型 / 优先级 / 风岩 / 免疫与 dot / describe），
用 `Move-Item` 搬进主套（`tests/pending/` 不在 git 里）。

### 41.8 已知缺口（诚实记录，别当已实现）

1. 反应里的 `damage` / `shield` / `heal` 三种 effects **代码至今未接**（数据里有，是历史死数据；补上会改平衡基线）。
2. `_apply_aura` 里 `Duration` 只按 `amount > 1 → 3 回合` 粗分，没有数据驱动的「强附着」字段。
3. `MAX_AURAS = 3` 是硬编码常量，数据里没有可配项。
4. 附着到期只在回合末日志里体现，UI 侧还没有可视化（M4 的活）。

### 41.9 坑（这一块踩到的新坑）

1. **子 agent 会自己「顺手优化」**：给 `tick_innate_shield` 用裸 `pop_front()`、把并列 `if` 写成恒真的 `elif` —— 必须逐行读它的 diff。
2. **`get_aura()` 返回 `{}` 不是 `null`**：断言写 `not x.is_empty()`，别写 `x != null`。
3. **`tests/pending/` 不在 git 里**，`git mv` 会报 `fatal: not under version control`，要用 `Move-Item`。
4. **`.gd.uid` 要跟着一起搬**，否则留孤儿。
5. **PowerShell 整篇重写 `.gd` 会毁文件**（BOM + CRLF + 中文乱码 → `Parse Error`）。

### 41.10 下一步

M3 剩下：**魔物元素盾（§42，当前块）** → **M3.8a（AI 打指令卡，#4）** → **M3.8 平衡调参（#5）** → **M3.9 收尾 tag v0.3（#6）**。
注意 §40.4 的结论：平衡调参的前置是**先手补偿**，否则怎么调都是 45%（先手 90/200 的随机结果）。

---

## 42. 魔物元素盾：自带元素吸收层（**不是免疫**）· 2026-11-27

> **本节是这一块的唯一文档。** 不再新建 `brief-*.md` / `review-*.md`（见文件头「文档纪律」）。
>
> **2026-11-27 19:0x 重大修正**：本节初版把元素盾写成了「免疫的变体」（新增 `immune_source = "shield"`、
> 改 `is_immune()` 语义）。**用户指出这是错的**，原话：
>
> > 「疑问：魔物的护盾确实不会被同属性元素破坏，这并不是静态免疫」
>
> 已按「独立吸收层」重写：§42.1 说明原方案错在哪，§42.2–§42.13 全部替换。
> **此前按旧版写的代码（`is_static_immune` / `immune_source` / `is_immune` 改语义）要按 §42.13 第 1 步回退。**

### 42.0 需求与已拍板决策

用户在 M3.6 完成汇报后提问：

> 「自己给自己挂元素例如深渊法师护盾、史莱姆等应当具有免疫，同时也会反应，这一点如何做到？」

**第一轮拍板（m03202）**：① 按讨论方案定规格；② 护盾 **3 回合重生**。

**第二轮拍板（m03376，本块的定稿依据）** —— 用户给了参考文章
（[米游社《原神元素护盾机制》](https://www.miyoushe.com/ys/article/25366671)）并要求简化：

1. **只由反应破盾** —— 破盾量 = 「盾的元素量 × 系数」，系数参照元素反应类型设计；
2. **物理攻击是特殊的** —— 可以**少量**削盾；
3. **盾的元素量直接决定能挡多少伤害** —— 所以盾量上限要适当放大（普通附着 2U 的上限**不适用**于盾）；
4. 可以引入一般浮点数，**显示保留 2 位小数**；
5. 数据样本：**火史莱姆改回静态免疫**，另加一个**带水盾的法师**（冰/岩史莱姆的再生护盾以后再说）。

### 42.1 为什么「盾」不能当成「免疫」（初版方案的错，务必先读）

| | 静态免疫 | 元素盾 |
|---|---|---|
| 本质 | **属性**（有 / 没有） | **资源**（还剩多少） |
| 会不会变 | 永远不变 | 被消耗、破掉、重生 |
| 破了以后 | 不存在「破」 | 掉血，进入真空期 |
| 谁在挡 | 元素豁免（连反应都不算） | 吸收池（反应照算） |
| 判定位置 | `Damage.compute()` 最前面短路 | 伤害结算里、反应算完之后 |

初版把盾写成 `is_immune()` 的第二个来源，后果有三条：

1. **反应根本算不出来**：`reaction_slot` 被置 -1，`consume` 恒为 0 → 盾没有「被啃薄」的过程，只能一刀归零。
2. **破盾瞬间表现像开关**：盾在 = 免疫火，盾破 = 怕火。玩家看到的是「免疫消失」，而不是「盾碎了」。
3. **`is_immune()` 语义被污染**：`_apply_aura()` 的跳过判断、`is_immune` 的四处既有测试全被带偏，
   而它们本来都是「静态免疫」的意思。

**结论**：`immunities` / `is_immune()` **一个字都不改**；盾是一层独立吸收，判定落在「伤害结算」，不在「免疫豁免」。

### 42.2 三种「额外血条」的对照（原 §42.2b 合并进来）

三种盾机制不同，但**都不是免疫**：

| | ① 魔物元素盾（**本块实现**） | ② 结晶盾 | ③ 技能盾 |
|---|---|---|---|
| 原神对应 | 史莱姆/深渊法师的元素护盾 | 岩元素结晶生成的护盾 | 角色技能护盾 |
| 数据载体 | `auras` 槽 `innate: true`，槽的 `amount` **就是盾量** | `Unit.shield: int` | `Unit.shield: int` |
| 挡什么 | 盾在时**吸收全部伤害**（不分元素） | 全部直接伤害 | 全部直接伤害 |
| 怎么掉 | **反应**按系数削；**物理**少量削；同元素/无反应元素**不削** | 打空为止 | 打空为止 |
| 会不会重生 | **破盾后 3 回合重生** | 不重生 | 不重生 |
| 判定位置 | 伤害结算**最前面**（反应算完之后） | `take_damage` 内先扣盾后扣血 | 同左 |
| 引擎现状 | 全新，本块实现 | `shield` 字段与扣盾顺序已存在；缺的是 geo 反应的 `shield` 效果实装（现为死数据） | 缺 `kind: "shield"` 指令卡（有分支、缺卡） |

**吸收顺序**：元素盾 → 数值盾（`Unit.shield`）→ HP。三者互不干扰。

**②③ 的排期不变**：② 结晶盾 → M3.8 平衡块（激活 `reactions.json` 里 4 条结晶的 `shield 2.0` 死数据会改平衡基线）；
③ 技能盾 → M3.8a AI 打指令卡（先有卡和分支，AI 才有得选）。

### 42.3 数据结构与系数（**全部数值都在这张表，实现不许自己发明**）

**`Unit.auras` 每一项多一个可选键**：

```json
{ "element": "water", "amount": 12.0, "duration": 0, "innate": true }
```

| 键 | 说明 |
|---|---|
| `element` | 盾元素（决定「什么反应能削它」） |
| `amount` | **盾量**，单位 U，`float`，上限 `MAX_INNATE_AMOUNT := 20.0`（**不是** `MAX_AMOUNT` 的 2.0） |
| `duration` | 盾必须写 **0**（不按回合衰减，靠 §42.6 重生） |
| `innate` | `true`。缺省 `false`，所以现有卡牌/敌人数据与既有测试**一行都不用改** |

**`Unit` 新增常量**：

| 常量 | 值 | 含义 |
|---|---|---|
| `MAX_INNATE_AMOUNT` | `20.0` | 盾量上限（普通附着上限 `MAX_AMOUNT = 2.0` 不适用于盾） |
| `SHIELD_HP_PER_U` | `2.0` | 1U 盾量能挡 2 点伤害（即 12U 盾 = 24 点吸收量） |
| `INNATE_REGEN_TURNS` | `3` | 破盾后第 3 个回合开始重生 |

**`Unit` 新增字段**：

| 字段 | 类型 | 含义 |
|---|---|---|
| `innate_template` | `Array` | `from_dict()` 时把 innate 槽**深拷贝**存一份，重生照它恢复 |
| `innate_timer` | `int` | 距离重生还剩几回合；满盾时恒等于 `INNATE_REGEN_TURNS` |

**破盾系数表（`Unit.shield_break_rate()` 的唯一依据）**：

| 受击情况 | `k` | 说明 |
|---|---|---|
| 反应 `type == "amplify"`（蒸发 / 融化） | **3.0** | 克制元素，最快 |
| 反应 `type == "transformative"`（超载 / 超导 / 扩散） | **2.0** | |
| 反应 `type == "crystallize"`（结晶） | **1.5** | |
| 反应 `type == "coexist"`（感电 / 冻结，`consume == 0`） | **0.5** | 能磨，但很慢 |
| 物理：`element == Element.NONE` | **0.25** | 「物理少量削盾」 |
| 有元素但**没触发反应** | **0.0** | 包括**同元素**——这就是「同属性打不破」 |

> `type` 字段 `reactions.json` 里本来就有（`amplify` / `transformative` / `crystallize`），
> 感电/冻结目前写的是 `transformative` 但 `consume == 0` —— 判定顺序里**先看 `consume == 0` 判共存型**，
> 再按 `type` 查系数，否则感电会走 2.0 那一档，玩家拿雷一下就把水盾打没，克制关系就反了。

**一次受击的结算（`Unit.absorb_elemental_shield()`，签名写死）**：

```
func absorb_elemental_shield(damage: int, element_id: String, reaction_type: String) -> Dictionary
```

返回 `{ "absorbed": int, "hp_damage": int, "break_u": float, "broken": bool, "shield_element": String }`，行为：

1. 没有 innate 槽 → 原样返回 `absorbed = 0`、`hp_damage = damage`、`break_u = 0.0`、`broken = false`。
2. `absorbed = min(damage, ceil(shield_amount × SHIELD_HP_PER_U))`；`hp_damage = damage − absorbed`。
3. `break_u = (float(absorbed) / SHIELD_HP_PER_U) × shield_break_rate(element_id, reaction_type)`。
4. 盾量 `-= break_u`；`<= 0.0` → 移除该槽、`broken = true`（并把 `innate_timer` 复位为 `INNATE_REGEN_TURNS`）。
5. 盾量四舍五入到 **2 位小数**（`snappedf(x, 0.01)`），避免 `0.1+0.2` 那种尾巴。

**数值举例（写测试时照这个算，别凭感觉）**：水法师 12U 水盾（吸收量 24）

| 攻击 | 伤害 | 吸收 | `k` | 破盾量 | 盾量变化 |
|---|---|---|---|---|---|
| 火卡（蒸发 amplify） | 6 | 6 | 3.0 | `6/2×3.0 = 9.0` | 12.00 → 3.00（两发破） |
| 雷卡（感电 coexist） | 6 | 6 | 0.5 | `6/2×0.5 = 1.50` | 12.00 → 10.50 |
| 物理（element none） | 6 | 6 | 0.25 | `6/2×0.25 = 0.75` | 12.00 → 11.25 |
| 水卡（同元素、无反应） | 6 | 6 | 0.0 | `0.0` | 12.00 不变 |

### 42.4 结算顺序（`Damage` 几乎不动，改动全在 `Battle` 与 `Unit`）

**`src/core/damage.gd` 只加一个字段**：返回字典里补 `"reaction_type": String`（值 = `act.get("type","")`，
无反应时 `""`）。**初版加的 `immune_source`、`is_static_immune` 判断全部撤销**，免疫那段回到原样一行不动。

**顺序（不能反）**：

1. `Damage.compute()` 照常算反应、倍率、`consume`、`effects`、`damage`（**免疫逻辑零改动**）。
2. `Battle.compute_damage()` 照常扣防御。
3. **元素盾吸收**：调 `Unit.absorb_elemental_shield(d["damage"], 攻击元素, d["reaction_type"])`，
   把 `d["damage"]` 换成 `hp_damage`，日志记「吸收 X 点，盾量 → Y」。
4. `Unit.take_damage(hp_damage)` → 先扣 `Unit.shield`（数值盾）再扣 HP（**现有代码不动**）。
5. `_apply_aura()` 照常挂附着/结算反应效果，但**命中 innate 槽时不许扣它的 `consume`**
   （盾的消耗只由第 3 步管，否则一发反应会被算两遍）。

**`Battle` 里的三个伤害入口**（现在都是 `compute_damage` → `take_damage`，中间插一步）：

| 位置 | 攻击元素 |
|---|---|
| `src/core/battle.gd` `play_card()` 的 `"damage"` 分支 | `card.element` |
| `src/core/battle.gd` `attack_unit()` 主伤害 | `attacker.element` |
| `src/core/battle.gd` `attack_unit()` 反击 | `target.element`（反击方元素） |

三处**必须走同一个私有方法**（例如 `_absorb_by_shield(target, damage, element, reaction_type) -> int`），
不要写成三种样子。返回值 = 真正打到血上的伤害。

### 42.5 槽位与挤占规则（**不改会出 bug**）

`MAX_AURAS := 3`。现有 `add_or_refresh_aura()` 满槽时 `pop_front()` 挤掉最旧的一槽 —— 如果最旧的是 innate 盾槽，
**盾会被别人随手挂的元素凭空挤掉**。必须改成：

- 满槽时只挤**最旧的、`innate == false`** 的槽；
- 三槽全是 innate → **放弃这次附着**（盾优先），日志写「附着失败：盾占满槽位」；
- **同元素分支要分辨**：普通附着不能和 innate 槽合并（否则会出一个 `innate:false` 的合并槽，把盾变成附着）；
  同元素且命中的是 innate 槽 → 也走「新槽」路径（而不是量相加）；
- 新加的普通槽**显式写 `"innate": false`**，不依赖缺省。

`tick_auras()` 必须**跳过** innate 槽（`continue`，不是 `break`），否则 `duration: 0` 的盾第一回合就被删。

### 42.6 3 回合重生（`tick_innate_shield()`）

挂在**回合开始**，位置在 `src/core/battle.gd` 的 `_settle_status()` 里 `tick_auras()` 那段**之后**、
同一个 `for u` 循环体内（`tick_auras()` 的 `for el in expired` 之后）。

规则：

1. `innate_template` 为空（这单位本来没盾）→ `return false`。
2. 当前 innate 槽**齐全**（数量 == 模板数量）→ `innate_timer = INNATE_REGEN_TURNS`，`return false`
   （**满盾时不倒计时**，破盾那一刻才开始数）。
3. 否则 `innate_timer -= 1`；`> 0` → `return false`。
4. `innate_timer <= 0` → 按模板把缺的槽补回去（`amount` 用模板值、`duration` 用 0、`innate = true`），
   `innate_timer = INNATE_REGEN_TURNS`，`return true`（要让 `battle.gd` 记一条日志）。

**为什么「破盾后才数」**：读作「破盾后最多挨 3 个自己的回合」；也避免「一直没破盾、某回合莫名回满」。

**回合结算顺序**：dot 掉血 → 死亡移除 → disable → `tick_buffs()` → `tick_auras()` → `tick_innate_shield()`。
重生放最后，所以「这回合刚回来的盾」不会被同一回合的 dot 再打掉。

**重生时补齐槽位可能撞 `MAX_AURAS`**：若此时 3 槽被普通附着占满，重生**优先**——先挤掉最旧的普通槽。
这条容易漏，测试 `[6]` 里要有一个「槽满 + 破盾 + 3 回合后盾回来了且普通槽让位」的用例。

### 42.7 数据迁移（`data/tables/enemies.json`）

| 敌人 | 改前 | 改后 |
|---|---|---|
| `slime` 史莱姆 24hp/4atk | `immunities: []` | **不动** |
| `fire_slime` 火史莱姆 20hp/4atk | `immunities: ["fire"]` | **改回静态免疫**（就是现在这样，一行不动）。它就是「真·免疫」的样本：水打它也**永远**没有反应、没有伤害 |
| `golem` 岩傀儡 40hp/6atk | `immunities: ["geo"]` | **不动**（第二个静态免疫样本） |
| `hydro_mage` 水法师 **新增** | —— | `hp: 30, attack: 5, immunities: []`，`auras: [{ "element": "water", "amount": 12.0, "duration": 0, "innate": true }]` |

**为什么这样分**：火史莱姆与岩傀儡做「静态免疫」对照（怎么打都打不破），水法师做「元素盾」样本
（不拿火/冰这类能反应的元素，就打不动它；拿火两发破盾，之后正常掉血；3 回合后盾回来）。

`_note` 要补一句：「`immunities` = 静态免疫（永久、不反应）；`auras` 里 `innate: true` 的槽 = 元素盾
（吸收伤害、被反应按系数削、破后 3 回合重生）」。

**冰/岩史莱姆的「再生护盾」本次不做**：等元素盾这套跑通、平衡调过之后再加数据即可（数据层不需要新代码）。

### 42.8 校验器缺口（`tools/validate_data.gd`，本轮必须补）

`validate_data.gd` 目前**完全没读 `enemies.json`**（`_initialize()` 只校验 elements / statuses / reactions / cards / decks）。
新增 `_check_enemies(element_ids)`：

| 检查 | 等级 |
|---|---|
| `enemies` 是数组、每项是对象 | error |
| `id` 非空且不重复 | error |
| `name` 非空 | error |
| `hp` 为整数且 `> 0`；`attack` 为整数且 `>= 0` | error |
| `immunities` 是数组、每个元素 id 在 `elements.json` 里 | error |
| `auras` 是数组、每项是对象、`element` 在 `elements.json` 里 | error |
| `auras` 项 `amount` 是数字、`> 0`、`<= MAX_INNATE_AMOUNT (20.0)` | error |
| `auras` 项 `innate` 非 bool | error |
| `innate == true` 但 `duration != 0` | **warning**（提醒作者别写错） |
| 同一元素既在 `immunities` 又在 innate 盾里 | **warning**（语义冗余：静态免疫会先短路，盾永远咬不动） |
| 结尾打印 `[info] 敌人 N 种 ✓` | —— |

`_initialize()` 里插在 `_check_cards` 与 `_check_decks` 之间。

### 42.9 测试计划

**新增 `tests/pending/elemental_shield_test.gd`**（下表「约条数」是初版估算；**实际已写成 58 项 / `EXPECTED_CHECKS := 58`**（含第 9 段「三入口接线」7 项），见 §42.14）：

| 段 | 覆盖什么 | 约条数 |
|---|---|---|
| `[1]` 数据与基本谓词 | `from_dict` 认 `innate` 与模板；`has_innate_shield(water)` 真；**`is_immune(water)` 假**（盾不是免疫，这条是本块的立身之本）；`immunities` 为空 | 5 |
| `[2]` 盾在时全挡 | 火/雷/物理/同元素打水法师 → `hp` 一点不掉、`absorbed == damage`、`hp_damage == 0`；盾量按 §42.3 表精确变化 | 6 |
| `[3]` 反应削盾最快 | 火打水盾两发破（12 → 3 → 破）；第三发火正常掉血；破盾后 `has_innate_shield` 假 | 5 |
| `[4]` 系数差异 | 同一伤害下，蒸发削减 > 超载 > 结晶 > 感电 > 物理 > 同元素(0)；**用 §42.3 的数值逐条断言** | 5 |
| `[5]` 同属性打不破 | 水打水盾：伤害 0、盾量**一分不变**、连跑 5 回合仍旧 | 3 |
| `[6]` 3 回合重生 | 破盾后第 1、2 回合不回、第 3 回合回且 `amount` == 模板值；满盾时不倒计时；**槽满时重生优先** | 5 |
| `[7]` 挤占规则 | 三槽全 innate 时普通元素挂不上；有普通槽时挤掉最旧**普通**槽、盾不动 | 3 |
| `[8]` 老契约不破 | 静态免疫（火史莱姆 / 岩傀儡）仍「伤害 0 + 不反应 + 不挂槽」；`is_immune` 语义与 560 基线完全一致 | 2 |
| `[9]` **三入口接线** | 走 `Battle.play_card` / `Battle.attack_unit` 主伤害 / 反击三条真实路径时盾确实挡住了血；**这一段的 7 项是唯一能防「公式对了但没接线」的**（§42.14 记了它抓出的 bug） | 7 |

**必须同步迁移的既有测试**：`tests/data_test.gd` 的 `_test_enemies()` 断言 `enemies.size() == 3` → **4**；
补一条「水法师有 innate 水盾、`is_immune(water)` 为假」；`EXPECTED_CHECKS` 按实际数改。
其余免疫测试（`damage_test` D5、`battle_m1_smoke`、`aura_v3` `[9]`、`order_test`）**一行都不用改** ——
因为它们走的都是静态免疫，而本块不动静态免疫。

### 42.10 验收

| 项 | 期望 |
|---|---|
| `tests/pending/elemental_shield_test.gd` | 全绿，`[READY  ]` |
| 主套 | `run_tests.bat` 全绿，**21 文件 / 621 项**（`560` + `data_test` 46→49 的 3 条 + 新文件 58 条） |
| `validate_data` | PASS，**0 错 0 警**（含新增的 `敌人 N 种 ✓`） |
| `balance_sim --games 200 --seed 1` | **必须逐位相同**（45.0% / 13.4 / 0%）。`balance_sim` 不读 `enemies.json`，变了就是碰坏了共享路径 |
| 反假绿 | ①`shield_break_rate` 恒 `0.0` → `[3][4]` 必红；②`absorb_elemental_shield` 原样返回（不吸收）→ `[2]` 必红；③`tick_innate_shield` 恒 `return false` → `[6]` 必红；④同元素 `k` 从 0 改 3.0 → `[5]` 必红 |
| 编码 | `.gd` / `.md` / `.json` **无 BOM + LF** |

### 42.11 七个坑

1. **别再把盾做成免疫**：`is_immune()` / `immunities` / `Damage.compute` 的免疫短路**一个字不改**。
   上一版就是死在这里（用户当场指出）。
2. **`_apply_aura()` 命中 innate 槽时不许扣 `consume`**，否则一发反应算两遍（盾被扣两次）。
3. **`tick_auras()` 里 innate 用 `continue` 不是 `break`**，否则盾后面的槽永不衰减。
4. **满槽挤占只挤非 innate**，否则盾被普通元素挤掉；重生时相反——**要挤普通槽给盾让位**。
5. **系数判定先看 `consume == 0`（共存型）再看 `type`**，否则感电按 `transformative` 的 2.0 削盾，克制关系反了。
6. **盾量用 `float` 且 `snappedf(_, 0.01)`**，否则 `0.75` 一路减下去会出现 `10.499999` 这种脏值，测试断言挂掉。
7. **`balance_sim` 不受影响不代表 `battle_m2_test` 不受影响**：那 63 项里有 AI 打单位的完整路径，跑一遍确认。

### 42.12 明确不做的事

- **`reactions.json` 里的 `damage` / `shield` / `heal` 三种效果仍不实装**（超载额外伤害、结晶护盾都是死数据），
  留到 M3.8 平衡调参（会改基线，必须与先手补偿一起做）。
- **技能盾（`kind: "shield"` 指令卡）与结晶盾**不动（见 §42.2 排期）。
- **冰/岩史莱姆的再生护盾**不加（数据层以后直接加即可）。
- **`Unit.shield`（数值盾）的扣盾顺序不动**：`take_damage` 已先扣盾后扣血，本块只在它**之前**插一层元素盾。
- **玩家侧不给元素盾**：只有 `enemies.json` 里能配（玩家要的是技能盾，M3.8a 再做）。

### 42.13 施工指引（按顺序做，每步都有「怎么知道这一步对了」）

> 只给**思路与判据**，函数体自己写。签名在 §42.3 已写死，照抄签名不算抄实现。
> **顺序是要求不是建议**：每一步都要能单独验证，不要一口气改完再跑测试 —— 那时红了分不清是哪步。

#### 第 0 步：先把上一版的错误代码清掉（**必须先做**）

如果你已经按 42.13 的旧版（免疫变体那一版）动过手，先回退这几处，否则后面全是歪的：

| 文件 | 要回退的东西 |
|---|---|
| `src/core/unit.gd` | `is_immune()` 里那段「遍历 auras 看 innate」**删掉**；`is_static_immune()` **删掉**（不需要了）；`SHIELD_RESET` / `shield_reset_discount` / `innate_copy` 这类规格外命名一并清掉 |
| `src/core/damage.gd` | `immune_source` 相关全部**删掉**；`compute()` 回到原来的三段（静态免疫 → 无反应 → 有反应），只在返回字典里**加一个 `reaction_type`** |
| `src/core/unit.gd` | `tick_auras` 里读的是 `"immune"` 键、`describe_auras` 也读 `"immune"` —— 统一改成 **`"innate"`**。这个键名混用是本轮最容易漏的 bug |
| `src/core/unit.gd` | `from_dict` 里 `immunities` 被 append 了**两遍**（一遍 `e` 原样、一遍 `str(e)`）—— 删掉多余那遍 |
| `src/core/unit.gd` | `innate_template` 现在把**每一个非 NONE 的槽**都塞进模板（包括普通附着）—— 只许塞 `innate == true` 的 |

**判据**：改完 `git diff src/` 里不该再出现 `immune_source`、`is_static_immune` 这两个词。

#### 第 1 步：`src/core/unit.gd`（数据结构 + 三个新谓词 + 两个常量）

产出「数据 + 查询」，**先不碰战斗流程**：

1. 常量 `MAX_INNATE_AMOUNT := 20.0`、`SHIELD_HP_PER_U := 2.0`、`INNATE_REGEN_TURNS := 3`。
2. 字段 `innate_template`（只存 innate 槽的深拷贝）与 `innate_timer`。
3. `from_dict()` 的 `auras` 循环多认一个 `innate` 键；`true` 时**深拷贝**一份进模板（不能存引用 —— 槽被移除后模板会跟着失效）。
4. `has_innate_shield(element_id) -> bool`：只在 innate 槽里找同元素。
5. `active_innate_shields() -> Array`：返回当前 innate 槽的数组（给日志/UI/测试用）。
6. `get_innate_shield(element_id) -> Dictionary`：返回那**一个槽字典本身**（改它就是改盾量；没有返回 `{}`）。

**判据**：`project` 能解析；写个一次性探针（或在 `tests/pending` 里先写两条）确认 `from_dict` 传 `innate: true` 的敌人
能读到 `has_innate_shield`、且 `is_immune` 仍是**假**（这条最关键：盾不是免疫）。

#### 第 2 步：`src/core/unit.gd` 的三个改旧方法（最容易漏）

1. `add_or_refresh_aura()`：满槽只挤最旧的**非 innate** 槽；三槽全 innate → 放弃附着；同元素若命中 innate 槽 → 不走量相加，走新槽；新普通槽显式 `"innate": false`。
2. `tick_auras()`：倒序遍历，遇到 innate **`continue`**（不减、不删、不收集）。
3. `describe_auras()`：innate 槽输出 `水12.00U(盾)`（两位小数），普通槽维持 `火1U(2)` 原样。

**判据**：这三个改完，**既有测试仍应全绿**（还没有任何数据用 `innate`）。红了说明动坏了普通附着路径，先回滚。

#### 第 3 步：`src/core/unit.gd` 的两个新方法（本块的算法核心）

1. `shield_break_rate(element_id: String, reaction_type: String) -> float` —— **只做查表**，返回 §42.3 的 `k`。
   传入的 `reaction_type` 由调用方决定语义：`""` = 没反应；`"physical"` 由**元素**判断（`element_id == Element.NONE`）
   —— 建议这个函数自己先把「`element_id == NONE` → 0.25」判掉，再查反应表，避免调用方传两种口径。
   共存型判定：`reaction_type` 传进来的时候已经带上 `"coexist"`（见第 4 步），这里只查表，不做二次推断。
2. `absorb_elemental_shield(damage, element_id, reaction_type) -> Dictionary` —— 按 §42.3 的 5 步走：
   全挡 → 算 `break_u` → 扣盾量（`snappedf` 两位）→ `<= 0` 移除槽且复位 `innate_timer` → 返回五字段字典。

**判据**：写几个临时断言（或直接在 `tests/pending` 里起头 `[2]`），数字要**逐位对得上 §42.3 的举例表**：
12U 盾 + 火 6 伤害 → `absorbed 6 / break 9.0 / 剩 3.00`。对不上就是系数或单位搞错了。

#### 第 4 步：`src/core/damage.gd`（一行）

只加返回字段 `"reaction_type"`。取值的规则：

- 没反应 → `""`；
- 有反应且 `consume == 0.0` → **`"coexist"`**（感电/冻结用它，别让它冒充 `transformative`）；
- 否则 → `act.get("type","")`。

**判据**：`damage_test` 全绿（D5 免疫四项一点没变）。

#### 第 5 步：`src/core/battle.gd`（三个入口 + 一处重生 + 一处 `_apply_aura` 例外）

1. 新增一个私有方法（如 `_absorb_by_shield(target, damage, element, reaction_type) -> int`）：
   调 `Unit.absorb_elemental_shield`，把 `absorbed / break_u / 破盾` 打进日志，返回真正打到血上的伤害。
2. 三个伤害入口都改成 `compute_damage` → **过盾** → `take_damage`（见 §42.4 那张表）。
3. `_apply_aura()` 里：如果命中的反应槽是 innate 槽，**跳过扣 `consume` 那一步**（其余不动）。
   注意别顺手改它的免疫入口 —— 静态免疫就该挡。
4. `_settle_status()` 里 `tick_auras()` 之后加 `tick_innate_shield()` 的调用与日志。

**判据**：`battle_m2_test` 的 63 项仍全绿（AI 打无盾单位的路径没变），`balance_sim` 逐位不变。

#### 第 6 步：`data/tables/enemies.json` 与 `tools/validate_data.gd`

数据：火史莱姆**保持**静态免疫（一行不动），**新增** `hydro_mage` 水法师（30hp/5atk，12U 水盾），`_note` 补两种机制的说明。
校验器：按 §42.8 的表加 `_check_enemies()`。

**判据**：`validate_data` PASS，**0 错 0 警**，且输出里有 `敌人 4 种 ✓`。

#### 第 7 步：迁移 `tests/data_test.gd`

`_test_enemies()` 的 `enemies.size() == 3` → **4**；补一条「水法师：`has_innate_shield(water)` 真、`is_immune(water)` **假**」。
`EXPECTED_CHECKS` 先跑再对齐，别先改数字。

#### 第 8 步：写 `tests/pending/elemental_shield_test.gd`（八段，按 §42.9）

实战要点：

- 造带盾单位**走 `Unit.from_dict()`** 传 `auras`，别手改数组 —— 否则模板是空的，`[6]` 永远测不过，你会误怀疑重生代码。
- `[2][4]` 的数字**照抄 §42.3 举例表**，不要自己算个大概再对 —— 系数表就是契约。
- `[6]` 要测三个时间点（第 1、2 回合不回、第 3 回合回），只测「最后回来了」抓不到 off-by-one；再补「满盾倒计时不动」。
- `[5]` 同属性要**真的连跑 5 个回合**，不是连调五次 `tick_auras()`（重生也在回合结算里，顺序错只有完整回合才暴露）。
- `[8]` 老契约用火史莱姆/岩傀儡，验证静态免疫**没有**被本块污染。

#### 第 9 步：验收与反假绿

四件套 + 四组探针（§42.10）。**任何一组没变红 = 对应断言是假绿，回去补**，不要因为「全绿了」就收工。

#### 最后：自查这六条

| # | 自查 | 错的样子 |
|---|---|---|
| 1 | `is_immune()` / `immunities` / `compute()` 免疫短路**零改动** | 盾又变成免疫了 |
| 2 | 系数判定先 `consume == 0` 再看 `type` | 感电一下把水盾打没 |
| 3 | `_apply_aura` 命中 innate 槽不扣 `consume` | 反应被算两遍 |
| 4 | 满槽挤非 innate；重生时挤普通槽让位 | 盾被挤掉 / 盾回不来 |
| 5 | 盾量 `float` + `snappedf(0.01)` | 断言挂在 `10.499999` |
| 6 | `validate_data` warning 数为 0 | 新检查写太宽 |

### 42.14 落地记录

**红基线已就位**（`tests/pending/elemental_shield_test.gd`，最初 51 项 → 补第 9 段接线后 **58 项**）：

| 项 | 值 |
|---|---|
| 九段 / 总项数 | **58 项**（`EXPECTED_CHECKS := 58`） |
| 当前状态 | `[PENDING]` **19 红** / 0 SCRIPT ERROR（第 1–7 步都还没做，正常） |
| Godot 口径 | `共 29 项检查，失败 19 项`（与 `run_tests` 的 `30 checks / 19 failed` 恒差 1，见 §42.16 顶部说明） |
| 第 0 步核对 | `git diff src/` 为空 —— 上一版「盾 = 免疫变体」的代码已全撤，`immune_source` / `is_static_immune` 在两个文件里都不再出现 |
| 主套 | 20 file / 560 项全绿不变（`tests/pending/` 不进主套） |

**逐级实测的失败数曲线**（教练在临时 worktree 里按 §42.13 九步做了一遍，数字是实测不是估算）：

| 做完第 N 步 | Godot 输出 | 主套 |
|---|---|---|
| 0（HEAD） | `29 项 / 19 红` | 20 文件全绿 |
| 1 | `30 项 / 15 红` | 全绿 |
| 2 | `30 项 / 11 红` | 全绿 |
| 3 | `50 项 / 7 红` | 全绿 |
| 4 | `50 项 / 7 红`（不动） | 全绿 |
| 5 | `58 项 / 1 红` | 全绿 |
| 6 | `58 项 / 0 红` | `data_test` 红 1 条（`敌人数量 期望 3 实际 4`，**故意**） |
| 7 | `58 项 / 0 红` | 全绿（`data_test` 49 项） |

> 项数在 3、5 两步各跳一次（30→50→58），是 `_require` 门卫转绿后那几段终于能跑到底，**不是新增断言**。只盯失败数。

**红在哪 → 由第几步转绿**（一条一条转绿就是进度条）：

| 红在哪 | 由第几步转绿 |
|---|---|
| `enemies.json` 有 4 种敌人（实际 3） | 第 6 步 |
| `from_dict` 认出了 `innate: true` / `innate_template` 存了模板 | 第 1 步 |
| `[1]` 没有 `has_innate_shield()` | 第 1 步 |
| 放弃附着时盾量没动 / 同元素不合并 / 满槽挤普通槽 / 新槽写 `innate:false` | 第 2 步 |
| `[2][3][4][5]` 没有 `absorb_elemental_shield()` | 第 3 步 |
| `[6]` 没有 `tick_innate_shield()` | 第 3 步（方法）+ 第 5 步（挂进 `_settle_status`） |
| `[9]` 三入口没接线（`play_card` / `attack_unit` / 反击） | 第 5 步 |
| 覆盖不完整（29 ≠ 58，因为上面几段提前 return 了） | 全部做完自动消 |

> `[2][3][4][5]` 最后两条断言（"盾还在" / "连跑 5 回合仍在"）依赖第 2 步的 `tick_auras` 跳过 innate，
> 只做第 3 步不做第 2 步的话它们会红 —— 这是故意的，别去改测试迁就自己。

**第 9 段是后补的，补的理由值得记一笔**：初版 51 项只测 `Unit.absorb_elemental_shield()` 的公式本身，
**没有任何一条走 `Battle.play_card` / `Battle.attack_unit` / 反击**。后果是学员第 5 步（§42.4 三入口接线）
即使一行不改，测试也全绿 —— 正好漏掉本块最易错的一步。补 `_test_battle_wiring()`（+7 项）后，
只接 `play_card` 一个入口时立刻报 `attack_unit：HP 一点没掉（期望 30，实际 21）`、`盾 12 → 3（实际 11.0）`。
**教练侧写测试的价值就在这：不是测公式，是测这个 bug 存不存在。**

> 补这一段时还踩了一个坑，写下来防你再踩：`play_card` 走 `Damage.compute`，火打水是 **amplify ×1.5**，
> 所以 `power: 6` 的火球实际造成 **9** 点伤害，不在 §42.3 契约（6 点）里。测试里要写 `power: 4`（4×1.5 = 6）。
> §42.3 的「6 点伤害 → 盾 12→3」只适用于**直接调 `absorb_elemental_shield(6, ...)`** 的场景。

（实现并验收后在此继续回填：四组反假绿红了几项、水法师实测数值、最终主套项数 621。）

### 42.15 第一轮评审（2026-11-27，学员 WIP，按旧规格写的）

> 结论：**当前 `src/core/{unit,damage}.gd` 的改动是上一版「盾 = 免疫变体」方案的产物，整体要按 §42.13 第 0 步回退重来。**
> 不要再在这份 diff 上往下加东西 —— 地基错了，加得越多拆得越久。
> `src/core/battle.gd` 还没动，这是好事：一块都还没接线，回退成本最低。

#### A. 已经做对的（回退时别一起删）

| 位置 | 做对了什么 |
|---|---|
| `src/core/unit.gd:57-62` | `from_dict` 的 auras 循环里读 `"innate"` 键并写进槽字典 —— 键名和规格一致 |
| `src/core/damage.gd:45-58` | 静态免疫**提前 return** 的思路对（静态免疫要短路，不能往下算反应） |
| `src/core/damage.gd:45` | 用 `immune_source` 三态区分来源，方向对（但本块不需要它了，见下） |

#### B. 必须改的（按严重程度）

| # | 位置 | 现象 | 为什么错 | 怎么改（思路） |
|---|---|---|---|---|
| 1 | `src/core/damage.gd:60-63` | `elif target.is_immune(element): immune = true; immune_source = "shield"; reaction_slot = -1` | **这是本块的核心错误**：把盾当成免疫 → 直接 `reaction_slot = -1` 把反应掐死。盾的整个存在意义就是「能挡伤害但**反应照算**」 | 这段整块删掉。盾不进 `Damage.compute`，判定挪到伤害结算之后（§42.13 第 5 步） |
| 2 | `src/core/unit.gd:94-101` | `is_immune()` 里多了一段「遍历 auras 看 innate」 | 污染了免疫语义；`_apply_aura` 等既有调用点会跟着误判，四处老测试（damage/battle_m1/aura_v3/order）全都建在「免疫 = 不反应」上 | 循环原样恢复成只扫 `immunities` |
| 3 | `src/core/unit.gd:87-92` | `is_static_immune()` | 本块不需要这个函数（`is_immune` 本来就只指静态免疫，没有第二种来源了） | 删掉 |
| 4 | `src/core/unit.gd:63-67` | `innate_template.append(...)` 的条件是 `element != NONE` | 把**每一个普通附着槽**都存成了模板 → 普通火附着被吃掉后也会「3 回合重生」，等于所有单位都有再生盾 | 条件换成 `innate == true`，且**深拷贝**（别存槽字典的引用） |
| 5 | `src/core/unit.gd:189` / `:205` | `tick_auras` 与 `describe_auras` 读的是 `"immune"` 键 | 与 `from_dict` 写的 `"innate"` 不是同一个键 → 护盾照样每回合掉 duration、显示也不带盾标 | 两处都改成 `"innate"`。**这是本轮最隐蔽的 bug，只有跑测试才会露头** |
| 6 | `src/core/unit.gd:68-73` | `immunities` 被 append 了**两遍**（一遍 `e` 原样、一遍 `str(e)`） | 同一个元素重复入表；虽然 `has()` 结果不变，但 `describe`/长度断言会歪 | 删掉多余那遍，只留原来就有的 `for e in d.get("immunities", []): append(str(e))` |
| 7 | `src/core/unit.gd:13` / `:28` | `const SHIELD_RESET := 3`、`var shield_reset_discount = 0` | 规格外的命名与字段（§42.3 只有 `INNATE_REGEN_TURNS`、`innate_timer`） | 删掉，重生用 `INNATE_REGEN_TURNS` + `innate_timer` 两个即可 |
| 8 | `src/core/unit.gd:104-108` | `has_innate_shield() -> bool` 缺 `element_id` 参数 | 规格签名是 `has_innate_shield(element_id: String) -> bool`；无参版本只能回答「有没有盾」不能回答「是不是这面盾」 | 按 §42.3 的签名表补齐 |
| 9 | 缺 | `MAX_INNATE_AMOUNT` / `SHIELD_HP_PER_U` / `innate_timer` / `get_innate_shield()` / `active_innate_shields()` / `shield_break_rate()` / `absorb_elemental_shield()` / `tick_innate_shield()` 全都没写 | 本块的双主体（盾量吸收 + 破盾系数）一个都还没有 | 按 §42.13 第 1、3 步补 |
| 10 | 缺 | `src/core/battle.gd` 完全没动 | 三个伤害入口与重生挂点都还没接线 | §42.13 第 5 步 |

#### C. 顺带提醒（不是错，但别在这轮顺手做）

- `src/core/damage.gd:45-58` 的静态免疫分支把整个返回字典抄了一遍，和末尾那份重复。回退时既然要删 `immune_source`，顺手把 `return` 去掉、让它继续走下面同一份返回字典即可 —— 但**先让测试绿**，其次再收拾。
- `data/tables/cards.json` 被重排成多行缩进格式（259 行）。格式本身没问题（`validate_data` 与 `test_card_lib` 现在都支持单行/多行两种），但**下轮别再做格式化重构**：一次提交里混「改数据」和「改格式」，评审时看不出哪个字段是真改的。
- 顺带修掉的教练侧 bug：`tools/card_lib.gd` 的写回逻辑原来假设「一张卡一行」，多行格式下会把逗号补到独立的 `\t\t{` 行、产成 `{,`。现已改成按**卡块（大括号配对）定位**，单行与多行两种格式各验过一次，61 项全绿。

#### D. 下一步（照 §42.13 走，别跳步）

1. 第 0 步：按上表 B 的 1–7 条清旧代码。**判据**：`git diff src/` 里搜不到 `immune_source`、`is_static_immune`、`SHIELD_RESET`、`shield_reset_discount`、`"immune"`。
2. 第 1 步：补常量/字段/三个谓词。**判据**：写个一次性探针，确认 `is_immune(water)` 对水法师是**假**、`has_innate_shield(water)` 是**真**。
3. 第 2 步：改 `add_or_refresh_aura` / `tick_auras` / `describe_auras`。**判据**：既有 560 项仍全绿（还没有数据用 `innate`）。
4. 第 3 步：写 `shield_break_rate` + `absorb_elemental_shield`。**判据**：数字逐位对上 §42.3 举例表（12U 水盾 + 火 6 伤害 → `absorbed 6` / `break 9.00` / 剩 `3.00`）。
5. 第 4 步：`damage.gd` 只加 `reaction_type`。**判据**：`damage_test` 23 项全绿、D5 四项一点没变。
6. 第 5 步：`battle.gd` 三入口 + 重生挂点 + `_apply_aura` 例外。
7. 第 6–9 步：数据（水法师）、`_check_enemies`、`data_test` 迁移、`elemental_shield_test` 八段、验收四件套 + 四组反假绿。

### 42.16 逐步作业单

> 每完成一步回来打勾。规格见 §42.3–§42.13，本节只写「动哪几行、签名、跑什么、看什么数」。

#### 进度

| 步 | 内容 | 状态 | 该步做完后 `elemental_shield_test` | 主套 |
|---|---|---|---|---|
| 0 | 清掉上一版「盾 = 免疫变体」的代码 | ✅ 教练已做 | `29 项 / 19 红` | 20 文件全绿 |
| **1** | [`unit.gd` 数据结构 + 三个谓词](#s4216-step1) | **← 做这步** | **`30 / 15`** | 全绿 |
| 2 | [`unit.gd` 三个改旧方法](#s4216-step2) | ⬜ | `30 / 11` | 全绿 |
| 3 | [`unit.gd` 算法核心](#s4216-step3) | ⬜ | `50 / 7` | 全绿 |
| 4 | [`damage.gd` 加 `reaction_type`](#s4216-step4) | ⬜ | `50 / 7`（不动） | 全绿 |
| 5 | [`battle.gd` 接线 + 重生挂点](#s4216-step5) | ⬜ | `58 / 1` | 全绿 |
| 6 | [`enemies.json` + `validate_data`](#s4216-step6) | ⬜ | **`58 / 0` 全绿** | `data_test` 红 1 条（**故意**） |
| 7 | [`data_test.gd` 迁移](#s4216-step7) | ⬜ | `58 / 0` | 全绿（`data_test` 49 项） |
| 8 | [启用测试 + 反假绿](#s4216-step8) | ⬜ | 已并入主套 | **21 文件 / 621 项** |

> 上表「N / M」= Godot 打印的 `共 N 项检查，失败 M 项`。**项数会跳（30→50→58）别慌，只盯失败数**：`19 → 15 → 11 → 7 → 7 → 1 → 0 → 0`。项数跳的两次分别是：第 3 步 [2][3][4][5] 终于能跑到底、第 5 步 [6][9] 终于能跑到底（之前 `_require` 门卫一红就 `return`，每段只记 1 条）。
> 第 6 步主套必红一条 `data_test 敌人数量（期望 3，实际 4）` 是设计好的，第 7 步修 —— 别因此回退 `enemies.json`。

第 0 步结论：`git diff src/` 为空，`immune_source` / `is_static_immune` / `SHIELD_RESET` 一处不剩。地基干净。

---

<a id="s4216-step1"></a>
#### 第 1 步 · `src/core/unit.gd`：数据结构 + 三个谓词

**只改 `src/core/unit.gd` 一个文件。** 不碰 `is_immune` / `take_damage` / `tick_auras` / `add_or_refresh_aura` / `describe_auras`。

**① 常量**（L10 `MAX_AMOUNT` 下方）

| 名称 | 值 |
|---|---|
| `MAX_INNATE_AMOUNT` | `20.0` |
| `SHIELD_HP_PER_U` | `2.0` |
| `INNATE_REGEN_TURNS` | `3` |

**② 字段**（L32 `buffs` 之后）

| 字段 | 类型 | 初值 | 含义 |
|---|---|---|---|
| `innate_template` | `Array` | `[]` | innate 槽的**深拷贝**，重生照它恢复 |
| `innate_timer` | `int` | `0` | 距重生还剩几回合；满盾时 == `INNATE_REGEN_TURNS` |

**③ 三个新方法**（L121 `get_aura()` 之后）

| 签名 | 返回 | 说明 |
|---|---|---|
| `has_innate_shield(element_id: String) -> bool` | 这**一面**盾在不在 | 只认 `innate` 槽 |
| `active_innate_shields() -> Array` | 当前所有 innate 槽 | 返回**槽本身**的数组 |
| `get_innate_shield(element_id: String) -> Dictionary` | 那一槽字典**本身**；没有返回 `{}` | 改它就是改盾量 |

**④ `from_dict()` 的 auras 循环**（L47–L55）加三件事

1. 多读 `"innate"` 键，写进槽字典（普通槽也显式写 `"innate": false`）
2. `innate == true` 时 `duplicate()` 一份 append 进 `innate_template`
3. 循环后：模板非空 → `innate_timer = INNATE_REGEN_TURNS`，否则 `0`

**三个判断点**（要能说出理由，不是照抄）

| 问题 | 答案 |
|---|---|
| 模板为什么必须深拷贝 | 破盾时槽被 `remove_at()`，共享引用会连模板一起没 → 第 6 步重生不出来，而第 1 步测不到 |
| 普通附着槽要不要进模板 | 不要。只 `innate == true`。写成「非 NONE 就进」= 所有单位白得再生盾（§42.15-B4 翻车点） |
| `get_innate_shield` 为什么返回槽本身 | 第 3 步要直接改 `amount`；返回拷贝 = 扣盾扣在空气上 |

**验收**

```powershell
# A) 红基线（约 20 秒）
& "C:\Users\LD\Desktop\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe" --headless --path . --script res://tests/pending/elemental_shield_test.gd
# B) 主套（必须仍 560/560）
$env:NO_PAUSE=1; cmd /c run_tests.bat
```

| 出处 | 现在 | 第 1 步后 |
|---|---|---|
| Godot `共 N 项检查，失败 M 项` | `22 / 14` | `23 / 11` |
| `run_tests` `[PENDING] N checks / M failed` | `23 / 14` | `24 / 11` |

> 两个口径恒差 1（末尾「覆盖不完整」直接 `failures += 1`，不进 `checks`）。**只盯失败数：14 → 11。**
> 这组数字是教练在 worktree 参考实现上实测的，不是估的。

转绿 3 条：`from_dict 认出了 innate: true`、`innate_template 存了 1 份盾的模板`、`[1] ... has_innate_shield()` 消失（换成 water 真 / fire 假）。

必须仍绿（本块立身之本）：`is_immune(water) 是假`、`immunities 是空的`。

**自查**：`git diff src/` 只有 `unit.gd`；上面那五个函数一行没动；`immunities` 只 append 一遍。

**交作业**：说一句「第 1 步改完了」。教练复核 diff + 跑两条命令 + 反假绿，然后回填进度表。

**对答案**（先自己写完跑出数字，再看）

| 判断点 | 参考做法 |
|---|---|
| 槽要不要写 `innate: false` | 要，普通槽也显式写，第 7 段断言直接过 |
| `active_innate_shields` 返回什么 | `out.append(a)` 槽本身，和 `get_innate_shield` 同口径 |
| `has_innate_shield` 怎么实现 | `return not get_innate_shield(element_id).is_empty()`，别写第二遍循环 |
| `innate_timer` 用三元还是 if/else | if/else 两块，省得 GDScript 类型推断抱怨 |

---

<a id="s4216-step2"></a>
#### 第 2 步 · `unit.gd` 改三个旧方法

**仍然只改 `src/core/unit.gd`。** 三个方法都在 `from_dict` 之后到文件末尾之间的老代码里。

**① `add_or_refresh_aura()`（现 L127–L141）—— 三处改动**

| 改哪里 | 现在 | 改成 |
|---|---|---|
| 同元素合并 | `if not cur.is_empty():` | `if not cur.is_empty() and not bool(cur.get("innate", false)):` |
| 满槽挤占 | `if auras.size() >= MAX_AURAS: auras.pop_front()` | 先找**第一个 `innate == false`** 的下标；找不到就 `return`（放弃附着） |
| 新槽字典 | 只有 3 个键 | 加第 4 个键 `"innate": false` |

> 为什么「同元素合并」也要加条件：不加上，命中 innate 槽时会走「数量相加封顶 2.0」那条路，盾从 12.0 被压成 2.0 —— 第 3 步的 `absorb_elemental_shield` 就永远读不到真实盾量。这就是原来 [7] 段四条红里最隐蔽的一条。

**② `tick_auras()`（现 L154–L163）—— 循环体第一行加 `continue`**

```gdscript
for i in range(auras.size() - 1, -1, -1):
    var a: Dictionary = auras[i]
    if bool(a.get("innate", false)):
        continue          # ← 只有这一行是新增的
    a["duration"] = int(a.get("duration", 0)) - 1
```

`duration` 写 0 的槽本来第一回合就会被移掉；`continue` 才是「盾不过期」的唯一正确写法。**不要写 `break`** —— 倒序遍历下 `break` 会让排在盾前面的普通槽永远不结算。

**③ `describe_auras()`（现 L167–L177）—— 分两路格式化**

| 槽类型 | 格式 | 例 |
|---|---|---|
| innate | `"%s%.2fU(盾)"` | `水12.00U(盾)` |
| 普通（保持原样） | `"%s%dU(%d)"` | `火1U(2)` |

普通槽那一路**一个字符都不要动** —— `aura_v3_test` 第 [10] 段 6 条断言直接比字符串。

**验收**

```powershell
& $g --headless --path . --script res://tests/pending/elemental_shield_test.gd
$env:NO_PAUSE=1; cmd /c run_tests.bat
```

| | 第 1 步后 | 第 2 步后 |
|---|---|---|
| Godot `共 N 项检查，失败 M 项` | `30 / 15` | `30 / 11` |
| 主套 | 20 文件全绿 | **20 文件全绿（项数不变）** |

转绿 4 条（这 4 条的原文顺序）：
`放弃附着时盾量一点没动（水盾仍是 5.00）`、`同元素命中 innate 槽不走量相加，盾量仍是 8.00`、`满槽新挂雷：挤掉最旧的普通槽（火）`、`新加的普通槽显式写了 innate = false`

**自查**：`git diff src/` 仍然只有 `unit.gd`；`is_immune` / `take_damage` 一行没动；`describe_auras` 的普通槽分支与改前逐字节相同。

**对答案**

| 判断点 | 参考做法 |
|---|---|
| 满槽怎么找「最旧的非 innate 槽」 | `for i in range(auras.size()): if not bool(auras[i].get("innate", false)): victim = i; break`，`victim == -1` 就 `return` |
| 放弃附着要不要日志 | 第 2 步的 `unit.gd` 里不打日志（`Unit` 没有 `_log`）；日志留给第 5 步在 `battle.gd` 打 |
| `tick_auras` 的返回值要不要包含 innate | 不要，`continue` 跳过 = 永远不会进 `expired` |

---

<a id="s4216-step3"></a>
#### 第 3 步 · `unit.gd` 算法核心（本块最重要的一步）

**仍然只改 `src/core/unit.gd`。** 在 `get_innate_shield()` 之后、`tick_auras()` 之前插两个新方法。

**① `shield_break_rate(element_id: String, reaction_type: String) -> float`**

判定顺序**不能反**，照这张表从上往下返回：

| 顺序 | 条件 | 返回 |
|---|---|---|
| 1 | `element_id == Element.NONE` | `0.25` |
| 2 | `reaction_type == ""` | `0.0` |
| 3 | `reaction_type == "coexist"` | `0.5` |
| 4 | `"amplify"` | `3.0` |
| 5 | `"transformative"` | `2.0` |
| 6 | `"crystallize"` | `1.5` |
| 7 | 其它 | `0.0` |

> 第 3 条必须在第 4–5 条**之前**：感电 / 冻结在 `reactions.json` 里 `type` 就是 `transformative`，但 `consume == 0.0`，第 4 步会把它标成 `"coexist"`。谁先判谁说了算 —— 顺序反了，克制关系直接倒过来（盾对感电的抗性从 0.5 变 2.0，反而更脆）。

**② `absorb_elemental_shield(damage: int, element_id: String, reaction_type: String) -> Dictionary`**

返回键固定五个：`{ "absorbed": int, "hp_damage": int, "break_u": float, "broken": bool, "shield_element": String }`

五步：

1. 找**第一个** `innate == true` 的槽下标 `idx`；没有 → 原样返回 `absorbed = 0, hp_damage = damage, break_u = 0.0, broken = false, shield_element = ""`
2. `absorbed = mini(damage, int(ceil(amount * SHIELD_HP_PER_U)))` —— 12U 的水盾吸收上限是 24 点
3. `break_u = snappedf((float(absorbed) / SHIELD_HP_PER_U) * shield_break_rate(element_id, reaction_type), 0.01)`
4. `left = snappedf(amount - break_u, 0.01)`；`left <= 0.0` → `auras.remove_at(idx)` + `innate_timer = INNATE_REGEN_TURNS` + `broken = true`；否则 `slot["amount"] = left`
5. `hp_damage = damage - absorbed`

**§42.3 的契约数字**（测试逐位比，必须一模一样；水法师 = 12U 水盾，吸收上限 24）

| 来的是什么 | absorbed | break_u | 盾 12.00 → |
|---|---|---|---|
| 火 + amplify | 6 | 9.0 | **3.00** |
| 雷 + coexist | 6 | 1.50 | 10.50 |
| 物理（`none`） | 6 | 0.75 | 11.25 |
| 水 + 同元素（`""`） | 6 | 0.0 | 12.00 |
| 冰 + transformative | 6 | 6.0 | 6.00 |
| 岩 + crystallize | 6 | 4.5 | 7.50 |

**验收**

| | 第 2 步后 | 第 3 步后 |
|---|---|---|
| Godot | `30 / 11` | **`50 / 7`** |
| 主套 | 全绿 | 全绿 |

> 检查项从 30 跳到 50 是因为 [2][3][4][5] 四段终于能跑到底了（之前 `_require` 门卫一红就 `return`，每段只记 1 条）。**别被项数变化吓到，只盯失败数：11 → 7。**

转绿：[2] 全挡 2 条 + [3] 反应削盾 3 条 + [4] 系数差异 5 条 + [5] 同属性打不破 3 条，共 13 条红消失。
剩下的 7 条是什么：`enemies.json 有 4 种敌人`、`[6] 还没有 tick_innate_shield()`、`[9]` 四条（三入口没接线）、`覆盖不完整`。

**自查（六条，逐条念一遍）**
1. `is_immune` / `take_damage` / `immunities` 一行没动
2. `shield_break_rate` 里 `element_id == Element.NONE` 在最前，`reaction_type == ""` 第二，`coexist` 第三
3. 盾量存的是 **U 不是 HP**（12.0 不是 24.0）；`SHIELD_HP_PER_U` 只在第 2、3 步乘除时出现
4. 所有写入 `amount` 的地方都过 `snappedf(..., 0.01)`
5. 破盾时 `innate_timer` 复位成 `INNATE_REGEN_TURNS`（不是 0）
6. 没有 innate 槽时返回的 `hp_damage` 等于**入参** `damage`，不是 0

**对答案**

| 判断点 | 参考做法 |
|---|---|
| `absorbed` 为什么用 `ceil` | 盾量是 U（半格），`ceil(amount * 2.0)` 保证「0.5U 也能挡 1 点」；用 `int()` 会让 0.5U 的残盾挡 0 点 |
| `break_u` 为什么先除后乘 | 顺序算式是 `(吸收的 HP / 每 U 的 HP) * 系数`，不是 `吸收 * 系数 / 2` —— 数值上等价但 `snappedf` 位置不同会差 0.01 |
| `broken` 判定用 `left <= 0.0` 还是 `< 0.0` | `<=`。正好扣到 0 也算破（否则留下 0.00 的僵尸槽，`has_innate_shield` 永远为真、永远不重生） |

---

<a id="s4216-step4"></a>
#### 第 4 步 · `src/core/damage.gd` 加 `reaction_type`

**只改 `src/core/damage.gd` 一个文件**，三处，一行业务逻辑都不变 —— 这一步只是把「这是什么反应」这个信息从 `compute()` 里带出来。

| 改哪里 | 现在 | 改成 |
|---|---|---|
| `compute()` 开头（现 L45 前） | 直接 `if target.is_immune(...)` | 先声明 `var reaction_type: String = ""` |
| `else:` 分支末尾（现 L57 后） | 直接 `return {` | `if consume == 0.0: reaction_type = "coexist"` / `else: reaction_type = str(act.get("type", ""))` |
| 返回字典（现 L60–L67） | 七个键 | 加第八个 `"reaction_type": reaction_type` |

**免疫分支要不要写 reaction_type**：不写，默认 `""` 就是对的 —— 免疫时根本不进元素盾吸收（第 5 步的入口会判 `immune` 跳过）。

**验收**

| | 第 3 步后 | 第 4 步后 |
|---|---|---|
| elemental_shield | `50 / 7` | `50 / 7`（**失败数不动，这一步是给第 5 步铺路**） |
| `damage_test` | 23/0 | **23/0（一条不许红，D5 免疫四项尤其）** |
| 主套 | 全绿 | 全绿 |

**自查**
1. `immune` 为真时返回的字典仍然有 `"reaction_type": ""`
2. `consume == 0.0` 的判断在取 `act.get("type")` **之前**
3. 返回字典的八个键，键名一个都不能拼错（第 5 步 `hit.get("reaction_type", "")` 拼错就是静默拿空串 → 所有反应都按「没反应」算 0.0 削盾）

**对答案**：`reaction_type` 存的值就是 `reactions.json` 里 `type` 字段的原值（`amplify` / `transformative` / `crystallize`），`coexist` 是**代码里造的**、JSON 里没有这个词。别去 `reactions.json` 里找 `coexist`。

---

<a id="s4216-step5"></a>
#### 第 5 步 · `src/core/battle.gd` 接线 + 重生挂点（改动面最大的一步）

**只改 `src/core/battle.gd`**，五处。改之前先把 §42.4 的结算顺序背下来：

```
Damage.compute（免疫短路，零改动）
  → Battle.compute_damage（扣防御）
  → 元素盾吸收   ← 新增，把 d["damage"] 换成 hp_damage
  → Unit.take_damage（先扣 Unit.shield 再扣 hp，不动）
  → _apply_aura（命中 innate 槽时不许扣 consume）
```

**① 新增两个私有方法**（放在 `compute_damage()` 之前）

| 签名 | 作用 |
|---|---|
| `_absorb_by_shield(target: Unit, damage: int, element: String, reaction_type: String) -> int` | 调 `target.absorb_elemental_shield()`；`absorbed <= 0` 就原样返回 `damage`；否则打一条日志并返回 `hp_damage` |
| `_shield_left(target: Unit) -> float` | 给日志用的「盾量还剩多少」，读 `active_innate_shields()` 第一项的 `amount`，空数组返回 `0.0` |

日志格式（`[9]` 段不校验日志，但你自己看日志时靠它判断有没有接线）：
`"%s的%s盾吸收%d点（盾量→%s）"`，盾量那一位 `"破"` 或 `"%.2f"`。

**② 三个伤害入口全走它**（一个都不能漏，`[9]` 就是专门测这个的）

| 入口 | 位置 | 改法 |
|---|---|---|
| `play_card` 的 `"damage"` 分支 | 现 L239–L247 | `var real_dmg: int = int(hit["damage"])`；`if not hit.get("immune", false): real_dmg = _absorb_by_shield(target, real_dmg, card.element, str(hit.get("reaction_type", "")))`；`target.take_damage(real_dmg)` |
| `attack_unit` 主伤害 | 现 L365–L370 | 同上，元素用 `attacker.element` |
| `attack_unit` 反击 | 现 L374–L379 | 同上，元素用 `target.element`、被吸收方是 `attacker` |

**③ `_apply_aura()` 的 innate 例外**（现 L299–L326，`var consume := ...` 那一段）

```gdscript
if bool(target.auras[idx].get("innate", false)):
    idx = -1
    residual = amount
else:
    var consume := float(act.get("consume", 0.0))
    ...（原有逻辑，一字不改）
```

> 不加这一段会怎样（实测过）：盾被 [9] 打到 3.00 之后，`_apply_aura` 按「火 + 水」找到那个 innate 槽、扣 `consume 1.0`，把盾槽整个删掉 → `get_innate_shield` 返回 `{}` → 盾量变 `nan`。**这是 [9] 最后 2 条红的唯一原因。**

**④ `_settle_status()` 挂重生**（现 L468–L493，`if u.is_alive():` 那一段，`tick_auras` 之后）

```gdscript
if u.is_alive():
    var expired := u.tick_auras()
    for el in expired:
        _log("%s的%s附着结束" % [u.display_name, Element.display_name(el)])
    if u.tick_innate_shield():            # ← 新增这三行
        _log("%s的元素盾重生" % u.display_name)
```

顺序：dot 掉血 → 死亡移除 → disable → `tick_buffs()` → `tick_auras()` → **`tick_innate_shield()`**。

**⑤ 新增 `tick_innate_shield()`** —— 注意这一步在 `unit.gd` 里，不在 `battle.gd`（并列出来是因为它跟 ④ 是一对）

| 情况 | 行为 |
|---|---|
| `innate_template` 为空 | `return false` |
| 模板第一面的元素 `has_innate_shield()` 为真（= 满盾在世） | `innate_timer = INNATE_REGEN_TURNS`，`return false`（**满盾不倒计时**） |
| 否则 `innate_timer -= 1`，还 `> 0` | `return false` |
| 归零 | 按模板逐项补槽（`duplicate()` 进 `auras`，`duration` 0、`innate` true）；槽满时**只挤最旧的非 innate 槽**（找不到就放弃）；`innate_timer` 复位；`return true` |

**验收**

| | 第 4 步后 | 第 5 步后 |
|---|---|---|
| elemental_shield | `50 / 7` | **`58 / 1`** |
| 项数 | 50 | **58**（[6] 和 [9] 终于跑到底） |
| 主套 | 全绿 | **全绿**（`battle_m2` 63 项是行为契约，一条不许红） |

只剩 1 条红：`enemies.json 有 4 种敌人（期望 4，实际 3）` —— 第 6 步的事。

**自查（这一步最容易被自己骗，逐条跑）**
1. 三个入口**都**接了，不是只接 `play_card`（只接一个的话 `[9]` 会精准报 `attack_unit：HP 一点没掉（期望 30，实际 21）`）
2. `_apply_aura` 的 innate 分支写的是 `residual = amount`（不是 `amount - consume`）
3. 重生挂在 `tick_auras()` **之后**，不是之前
4. `tick_innate_shield` 在**满盾时也把 timer 复位**（否则破盾前的倒计时会残留）
5. 免疫的伤害**不进** `_absorb_by_shield`（`if not hit.get("immune", false)` 这层门卫在）

**对答案**

| 判断点 | 参考做法 |
|---|---|
| 三个入口怎么少写重复 | 抽 `_absorb_by_shield` 一个私有方法，三个入口各两行调用；别在三处各写一遍 absorb 逻辑 |
| 反击的 `reaction_type` 从哪来 | `hurt` 词典里（`compute_damage` 的返回值透传 `Damage.compute` 的字典），和主伤害同一个来源 |
| `tick_innate_shield` 放 `unit.gd` 还是 `battle.gd` | `unit.gd` —— 它只碰 `auras` / `innate_template` / `innate_timer`，不需要 `Board` 或 `_log`；`battle.gd` 只负责调它 + 打日志 |

---

<a id="s4216-step6"></a>
#### 第 6 步 · `data/tables/enemies.json` + `tools/validate_data.gd`

这一步是你**唯一要改 `data/` 和 `tools/` 的地方**（平时这两个目录归教练，本块例外，因为数据是元素盾机制的载体）。

**① `enemies.json` 加一个敌人**（现有三个 slime / fire_slime / golem 的 `immunities` 一个字符都不动）

```json
{
  "id": "hydro_mage", "name": "水法师", "hp": 30, "attack": 5,
  "immunities": [],
  "auras": [{"element": "water", "amount": 12.0, "duration": 0, "innate": true}]
}
```

同时把文件顶部的 `_note` 补一句：`auras` 里 `innate: true` 的槽 = 元素盾（吸收伤害、由反应按系数削、破盾 3 回合重生）。

> **`enemies.json` 这个文件本身带 UTF-8 BOM**，用编辑器改没关系，但如果用脚本写，读要 `utf-8-sig`、写回要保留 BOM，否则 git diff 里会多出一整行的「首字节变了」。

**② `validate_data.gd` 加 `_check_enemies(element_ids)`**

插在 `_check_cards(...)` 与 `_check_decks(...)` 之间（现 L49–L50 之间），并在 `_initialize` 里把 enemies 读出来传给 `_check_statuses` 那一片。

| 级别 | 检查项 |
|---|---|
| error | enemies 是数组、每项是字典；`id` 非空且不重复；`name` 非空；`hp` 是整数且 > 0；`attack` 是整数且 >= 0；`immunities` 是数组且每个元素 id 合法；`auras` 是数组、每项是字典、`element` 合法、`amount` 是数字且 `0 < amount <= 20.0`、`innate` 是 bool |
| warning | `innate == true` 但 `duration != 0`；同一元素既在 `immunities` 又在 innate 盾里（自相矛盾：一个说永久免疫、一个说可被削） |

末尾打一行 `[info] 敌人 N 种 ✓`。

**验收**

| | 第 5 步后 | 第 6 步后 |
|---|---|---|
| elemental_shield | `58 / 1` | **`58 / 0` 全绿** |
| 主套 | 20 文件全绿 | **`data_test` 变红**：`共 46 项检查，失败 1 项`，红的是 `敌人数量（期望 3，实际 4）` |
| `validate_data` | 0 错 0 警 | **0 错 0 警**，且输出里有 `敌人 4 种` |

> **主套这一步必红一条，是设计好的**，第 7 步修。别因为「主套红了」就回退 `enemies.json` —— 那会让 `[1]` 段那条 `enemies.json 有 4 种敌人` 永远红。

**自查**
1. 三个老敌人的 `immunities` 没动（`fire_slime` 仍 `["fire"]`、`golem` 仍 `["geo"]`）
2. 水法师 `immunities` 是 **空数组**，不是 `["water"]` —— 它是元素盾不是免疫，这是本块立身之本
3. `amount` 是 `12.0`（float），`duration` 是 `0`（int），`innate` 是 `true`（bool），三个类型对
4. `validate_data` 跑出来 0 错 **0 警**（有 warning 说明你把 `duration` 写成别的了）

**对答案**：`_check_enemies` 的上界用 `MAX_INNATE_AMOUNT` 还是写死 `20.0`？写死 `20.0` —— `validate_data.gd` 是独立脚本，不 `preload` core 的类，引用 `Unit.MAX_INNATE_AMOUNT` 需要先有实例，不值得。

---

<a id="s4216-step7"></a>
#### 第 7 步 · `tests/data_test.gd` 迁移

**只改 `tests/data_test.gd`**，两处：

| 改哪里 | 现在 | 改成 |
|---|---|---|
| L112 | `_check_eq(enemies.size(), 3, "敌人数量")` | `_check_eq(enemies.size(), 4, "敌人数量")` |
| L126 之后 | 无 | 追加 3 条水法师断言（见下） |

```gdscript
var mage: Unit = null
for e in enemies:
    if e.id == "hydro_mage":
        mage = e
_check(mage != null, "找到了水法师 hydro_mage")
if mage != null:
    _check(mage.has_innate_shield(Element.WATER) == true, "水法师有 12U 水盾（has_innate_shield(water)）")
    _check(mage.is_immune(Element.WATER) == false, "水法师不是静态免疫水（is_immune(water) 为假）")
```

同时把文件头的 `const EXPECTED_CHECKS := 46` 改成 **`49`**。

**验收**

| | 第 6 步后 | 第 7 步后 |
|---|---|---|
| `data_test` | `46 / 1` | **`49 / 0`** |
| 主套 | 20 文件、`data_test` 红 | **20 文件全绿** |

**自查**：`EXPECTED_CHECKS` 改了没有（不改的话最后一条「覆盖不完整」会红，而且看上去像是别的地方坏了）；`has_innate_shield` 在第 7 步时已经存在（第 1 步就写了），所以这里**可以直接裸调**，不需要 `has_method` 门卫。

---

<a id="s4216-step8"></a>
#### 第 8 步 · 启用测试 + 反假绿

到这里 `tests/pending/elemental_shield_test.gd` 应该 `58 / 0` 全绿，`run_tests.bat` 的 PART 1.5 会打一行 `[READY  ]`。

**① 启用**（`tests/pending/` 不在 `.gitignore` 里，是未跟踪目录，所以 `git mv` 会报 `not under version control`）

```powershell
Move-Item tests\pending\elemental_shield_test.gd tests\elemental_shield_test.gd
Move-Item tests\pending\elemental_shield_test.gd.uid tests\elemental_shield_test.gd.uid
git add tests\elemental_shield_test.gd tests\elemental_shield_test.gd.uid
```

**② 全量验收（四件套，逐条都要数字）**

| 项 | 命令 | 判据 |
|---|---|---|
| 主套 | `$env:NO_PAUSE=1; cmd /c run_tests.bat` | **21 文件 / 621 项全绿**，PART 2 `[详细自检] PASS`（工作区干净时 14 项） |
| 数据 | `validate_data.gd` | `共 0 条错误、0 条警告` + `PASS` + `敌人 4 种` |
| 平衡 | `balance_sim --games 200 --seed 1` | **逐位不变**：`WIN 90 / LOSE 110`、`45.0%`、`13.4 回合`（它不读 `enemies.json`，变了就是误伤） |
| 项数账 | — | `560 + 3 + 58 = 621`（data_test 46→49 加 3 条，新文件 58 条），写进提交信息 |

**③ 四组反假绿**（每组跑完必须 `git checkout -- src/` 还原）

| 探针 | 怎么改 | 必须变红的条目 |
|---|---|---|
| ① | `shield_break_rate` 恒定 `return 0.0` | [3][4][5] 至少 5 条 |
| ② | `absorb_elemental_shield` 开头就 `return {"absorbed": 0, "hp_damage": damage, ...}` | [2] 全挡 3 条 |
| ③ | `tick_innate_shield` 恒定 `return false` | [6] 重生 5 条 |
| ④ | 同元素（`reaction_type == ""`）的系数从 `0.0` 改 `3.0` | [5] 至少 2 条 |

> 第 ② 组探针最值得跑：它是唯一能证明「三入口确实走了同一个 `_absorb_by_shield`」的。如果改完 `absorb_elemental_shield` 直接返回、而 [2] 段仍然绿，说明 `[2]` 绕过了 `absorb_elemental_shield` 自己算的 —— 那这个测试就是假绿。

**④ 文档回填**：把本节 8 个勾打上，§42.14 的实测记录表补最后一列（实际失败数：`19 → 15 → 11 → 7 → 7 → 1 → 0 → 0`），提交三笔：
`feat(m36b): unit.gd 元素盾数据结构与算法`、`feat(m36b): battle 三入口接线 + 3 回合重生`、`test(m36b): 启用 elemental_shield_test（58 项）`

---

<a id="s43"></a>
## 43. M3 后续三块：M3.8a / M3.8 / M3.9 · 全部作业单 · 2026-11-27

> 本节是 M3 收尾三块的**唯一文档**。三块的测试与工具**教练已全部写好**，你只写 `src/core/battle.gd`（以及 §43.B 的 `data/tables/cards.json` 数值）与 `docs/balance-report.md`。
> 老规矩：思路与判据全给，函数体自己写；`src/` 不派子 agent；给签名不给成品。

### 43.A M3.8a AI 打指令卡（issue #4）

#### 43.A.0 现状

`_ai()`（`src/core/battle.gd:140`）现在是三步：出兵 → 前压 → 攻击，**手牌里的指令卡一张都不打**。整副牌 39 张里有 **23 张是指令卡**（`player_deck.json` / `enemy_deck.json` 实测，全卡池 68 张里 28 张），AI 全烂在手里。

目标：AI 在能量允许时打出有正收益的指令卡，位置在出兵**之前**（先加强场面再上兵）。

#### 43.A.1 设计决策（已定，别再改）

| # | 决策 | 理由 |
|---|---|---|
| 1 | 顺序 = ①指令卡（可多张）→ ②出兵 → ③前压 → ④攻击 | 指令卡不占场面格子，先打能让后上的兵踩着更好的局面 |
| 2 | 阈值：`score >= 1` 才打 | 阈值高 AI 永远不打、阈值低乱打；平衡留给 §43.B |
| 3 | damage 卡：能击杀的最便宜目标 → 否则血最少的目标；**场上一个可打目标都没有时，打敌方 HQ** | 不打 HQ 的话 AI 手里永远有火球打不出去（`[1]` 段就是测这个） |
| 4 | heal / shield 卡：己方血最少的**非 HQ** 单位；没有则跳过 | HQ 吃 heal 没意义（`operation_cost` 无意义） |
| 5 | 每张牌每回合至多打一次，**禁止 `while` 原地重试** | §39.5 坑 8 的教训 |
| 6 | 打完每张牌立刻 `is_over()` 检查 | 直伤可能直接点死玩家 HQ |

#### 43.A.2 三个必须先知道的规格修正（实测踩出来的，原 §43.A 写错了）

**修正 1：`play_card()` 写死了玩家侧，AI 敌方侧不能复用它。**

`src/core/battle.gd:226` 的 `play_card(card, target)` 内部第 230 行 `return _deploy_unit(card,"player")`、第 256–257 行 `energy -= card.cost` / `hand.erase(card)` —— 全是玩家侧的裸字段。而按 owner 分流的私有方法**早就存在**：`_energy_of(owner)`(416) / `_hand_of(owner)`(431) / `_discard_of(owner)`(435) / `_spend(owner,n)`(419)。

→ **不要调 `play_card`**，新增 `_play_order_for(owner, card, target) -> bool`，内部用上面那四个方法。

**修正 2：`_pick_order_target` 必须带 `owner` 参数。**

签名 `_pick_order_target(card: Card, owner: String) -> Unit`。原规格写的 `_pick_order_target(card)` 单参数在敌方回合没法知道「哪一边是敌人」—— `owner` 是 `_ai()` 的入参，一路传下来。

**修正 3：M3.8a 一上线，5 个主套测试会红 —— 这不是你的 bug，是他们的牌组问题。**

`status_test` / `keywords_test` / `deck_test` / `battle_m2_test` / `opening_test` 这五个文件用 `b.setup(player, enemies, DataLoader.load_cards(), table, seed)`，牌组是**全卡池（含火球）**。AI 一旦会打牌，就会用火球把测试摆上去的木桩打死。

→ **这 5 个文件的改动教练已经提前落好并推送了**（`_unit_only_cards()` 只取单位卡；`opening_test:162` 那条改判牌库数）。你 `git pull` 下来就是对的，**不要碰 `tests/`**。如果做到第 2 步（`_ai()` 里调用 `_ai_play_orders`）之后这五个文件还红，先 `git status` 看是不是本地又改了 `tests/`。

#### 43.A.3 三步施工

| 步 | 改什么 | `ai_order_test` | 主套 |
|---|---|---|---|
| **1** | `battle.gd` 新增四个方法：`_score_order(card, target) -> int`、`_pick_order_target(card, owner) -> Unit`、`_play_order_for(owner, card, target) -> bool`、`_ai_play_orders(owner) -> void`（插在 `func _enemy_turn()` 之前） | `14 / 7` → **`20 / 4`** | 全绿 |
| **2** | `_ai()` 开头插 `_ai_play_orders(owner)` + `if is_over(): return` | `20 / 4` → **`20 / 0`** | 全绿 |
| **3** | 无源码改动（附带测试教练已提前落好） | `20 / 0` | **全绿** |

第 1 步后剩下的 4 条红：`[1]` 三条（卡没离手 / 手牌没少 / HQ 没掉血）+ `[4] 连打两张能量没扣` —— 因为 `_ai()` 还没调 `_ai_play_orders`，这四个方法压根没被调用过。**这是预期的，别在这时候去改测试。**

**`_score_order` 的算法**（这一步是整块的难点，公式给你，代码自己写）：

- damage：`dmg = compute_damage(card.power, card.element, target)` 的 `damage`；免疫或 `dmg <= 0` → 0；`useful = min(dmg, target.hp)`；`score = useful`；`useful >= target.hp` 时 `score *= 2`；最后 `score -= (dmg - useful)`（过量惩罚）
- heal：`min(card.power, target.max_hp - target.hp)`
- shield：`min(card.power, target.max_hp - target.hp - target.shield)`
- **不要在这里再减防御**：`compute_damage` 已经减过（§43.A.5 坑 4）

**验收**

```powershell
& $g --headless --path . --script res://tests/pending/ai_order_test.gd
$env:NO_PAUSE=1; cmd /c run_tests.bat
.	oolsi_order_report.ps1   # 10 seed 对照 + 可复现 + 指令卡计数
```

`ai_order_report.ps1` 的判据：`[1]` PASS 20 checks；`[2]` 10 个 seed 各自两次跑**逐位一致**；`[3]` 指令卡计数 > 0（实现前是 0，属正常）。

#### 43.A.4 坑

1. 遍历手牌时打牌会改手牌数组 → **先 `duplicate()` 成快照再遍历**
2. `play_card` 只服务玩家侧（修正 1）—— 抄它会写出一个「AI 花玩家的能量」的鬼 bug
3. `_pick_order_target` 的 damage 分支要跳过 `u.is_hq`（HQ 不是「可打单位」，HQ 由第 3 条规则单独兜底）
4. `_play_order_for` 里 `board.remove(target)` 之前要判 `not target.is_hq`
5. 打完一张牌必须 `is_over()` 早退，否则后面继续出兵会操作一个已经结束的战场

---

### 43.B M3.8 平衡调参（issue #5，依赖 43.A）

#### 43.B.0 前置事实（教练实测，**这一条改写了原来的判据**）

`balance_sim` 现在是**镜像对局**：双方同一副牌（`_build_deck` 从全卡池造，玩家和敌方 `enemy_deck` 是同一次 `p_deck` 的浅拷贝）、同一套 `_ai`、固定 seed 序列。实测 200 局（seed 1）的结果只有两个可能值：

| 局面 | 玩家胜率 | 先手侧胜率 | WIN/LOSE |
|---|---|---|---|
| 无补偿 | **45.0%** | **100.0%** | 90 / 110 |
| 任何「后手方 +1」补偿（能量或抽牌，甚至 +2、+3） | **55.0%** | **0.0%** | 110 / 90 |
| 后手 HQ 加血 +4 / +8 / +12 / +13 / +14 | 45.0% | 100.0% | 90 / 110 |
| 后手 HQ 加血 +15 以上 | 55.0% | 0.0% | 110 / 90 |

**每一个 seed 的对局都是「谁先手谁赢」**，一局都不例外。所以：

> **45% 这个数字不是「平衡度」，它就是「200 局里玩家刚好先手了 90 局」的比例。**
> 任何补偿的作用不是「削弱先手优势」，而是**把整个样本从「先手全赢」翻成「后手全赢」** —— 中间态不存在。

**结论（必须写进 `docs/balance-report.md`）**：
1. `先手侧胜率 42%–58%` 这条判据在**镜像对局下永远不可能达成**，无论补偿怎么调。要判它，必须先让双方牌组不对称（`player_deck.json` 与 `enemy_deck.json` 现在逐字段相同）。
2. `balance_sim` 的 `--units-only` 默认只留单位卡，`§43.A` 做完后 AI 会打指令卡，**必须用 `--all-cards` 重跑**才算 M3.8a 之后的真实基线。

#### 43.B.1 施工顺序（四步，不许跳）

| 步 | 做什么 | 判据 |
|---|---|---|
| **1** | **先手补偿**：后手方首个回合多 1 点能量。改 `_begin_turn()` 与 `_enemy_turn()` 两处，`first_move != "player"` / `!= "enemy"` 时 `energy += 1`；**别写成「enemy 永远 +1」** | 补偿后重跑 200 局，**先手侧胜率必须仍然是 0% 或 100%** —— 这个「没变化」是**正确结果**，说明你的补偿是全局翻转而不是部分削弱。把它如实记进报告 |
| **2** | 让对局**不对称**，否则第 1 步的判据无意义。最小改动：`balance_sim.gd` 加 `--enemy-deck <path>` 参数（缺省 `res://data/decks/enemy_deck.json`），与 `player_deck.json` 分开读 | 两侧牌组不同后，`先手侧胜率` 才可能出现中间值；记录「有 `--enemy-deck` 时」的数字 |
| **3** | **卡表微调**：一次只动一类（先动 `operation_cost` 最离谱的，再动白板身材），每动一次 `--all-cards` 重跑 500 局 | 每次改动都有前后对照行 |
| **4** | **定稿**：写 `docs/balance-report.md` | 报告含四步全部数字 + 结论「镜像对局无法测先手优势」 |

#### 43.B.2 验收

- `docs/balance-report.md` 含 **§43.B.0 的两张表原样复现** + 你自己每一步的前后对照；
- `run_tests.bat` 全绿（调参只动 `cards.json` 数值与 `balance_sim.gd`，断言全部动态推导，红 = 动了不该动的结构）；
- `validate_data` 0 错 0 警。

#### 43.B.3 坑

1. **不要用 `balance_sim` 调 UI 手感**，它只看胜率 / 回合数
2. 每轮只动**一个变量**，否则对照表无法归因
3. 补偿写成「谁后手谁拿」，不是「enemy 永远 +1」
4. 调参期间 `tests/` 一个字不改（「为变绿改测试」是红线）
5. **看到 0% / 100% 不要以为实现错了** —— 那是镜像对局的必然结果，§43.B.0 已经实测过六种补偿

---

### 43.C M3.9 收尾 + tag v0.3（issue #6）

| 步 | 做什么 | 判据 |
|---|---|---|
| 1 | 全量验收三件套：`run_tests.bat`、`validate_data`、`tools/check.bat` | 退出码全 0；主套 **22 文件 / 641 项**（`elemental_shield_test` + `ai_order_test` 都启用后） |
| 2 | `balance_sim --games 200 --seed 1` 与 `--games 100 --seed 42` 数字写进 README 状态段 | 与 `balance-report` 一致 |
| 3 | README「怎么开一局（命令行）」段落：直接跑 godot 的路径都对（原文的 `launch_editor.bat` 已在 tools 清理中删除） | 人工照着跑一遍 |
| 4 | HANDOFF §0/§4/§7 收口到「M3 全部完成」；issue #4/#5/#6 全关（回帖带验收数字） | milestone M3 关闭率 100% |
| 5 | `git tag -a v0.3 -m "M3 完成：关键词/兵科/卡池20+/元素v3/per-card limit/AI指令卡/元素盾/平衡"` + push tag | `git ls-remote --tags origin` 有 v0.3 |

**坑**：tag 之前 `git status` 必须干净（学生 WIP 不许混进 v0.3）；tag 打在**已 push 的 main HEAD** 上。

---

### 43.D M3 收尾总验收（M3.9 前跑一遍）

| 项 | 判据 |
|---|---|
| 主套 | `run_tests.bat` ALL GREEN，**22 文件 / 641 项**（`560` + `data_test` 46→49 的 3 + 元素盾 58 + AI 指令卡 20） |
| 数据 | `validate_data` 0 错 0 警，含 `敌人 4 种` |
| 平衡 | `docs/balance-report.md` 含 §43.B.0 的镜像对局结论；胜率 45%–55% 是唯一可达区间（±5 个百分点，不是「偏离 8 点」那种写法） |
| 反假绿 | 元素盾四组（§42.16 第 8 步）；M3.8a 两组：「`_score_order` 恒返回 -1 → 一张卡都不打 → [1] 红」「阈值改 0 → [2] 的过量惩罚断言红」 |
| 编码 | 所有 `.gd` / `.md` / `.json` 无 BOM（`enemies.json` 例外：它**本来就有** BOM，保持原样）、LF 行尾 |


---
## 44. M4 任务卡细化补全（§37 的 13 块 → 每块补「教练侧验收脚本」）· 2026-11-27

> §37 已写完 13 块的规则/改动面/坑（37.1–37.13）。本节**只补三件事**：
> ①每个 UI 块的测试**骨架**怎么写（UI 测试和 core 测试写法不同，这是 M4 最大的新坑）；
> ②教练侧验收脚本（§44.0）；③块与块之间的**接口签名定稿**（§44.1，两块之间传什么，先钉死，避免 M4.2 写完 M4.3 对不上）。
> 块内规则仍以 §37.N 为准，两节冲突时 **§37 优先**。

### 44.0 教练侧验收脚本（已交付，跑法统一）

| 脚本 | 覆盖 | 跑法 |
|---|---|---|
| `tools/ui_smoke.bat` | 逐个跑 `tests/ui_*_test.gd`（`tests/pending/` 里也有则一起），汇总 `[PASS]/[FAIL]/[HUNG]`，任一红退出码 1 | 双击或 `cmd /c tools\ui_smoke.bat` |
| `tools/ui_check.ps1` | ①`--quit-after 3` 开窗冒烟；②`check_font.gd`；③全仓 `src/ui/` 中文字面量 grep；④`preflight.ps1` 第 [9] 项（core 无界面代码）；⑤输出汇总 verdict | `powershell -File tools\ui_check.ps1` |

**M4 每块收工 = §38.1 的动作 + 对应脚本退出码 0**。两个脚本都进 CI（M4 开工时往 `.github/workflows/ci.yml` 的矩阵里加一行， coach 侧操作）。

### 44.1 接口签名定稿（写代码前先读这节）

这些签名跨块共享，**定稿后改名要同时改两块**，所以先钉死：

| 接口 | 签名 | 生产者块 → 消费者块 |
|---|---|---|
| 快照 | `battle.snapshot() -> Dictionary`（键见 §37.2） | 37.2 → 全部 UI 块 |
| 合法动作 | `legal_targets(card) / legal_moves(unit) / legal_attacks(unit)` | 37.2 → 37.5 / 37.7 |
| AI 单步 | `ai_step() -> bool` | 37.3 → 37.8 |
| 状态签名 | `sig = "%d|%d|%d|%d|%d|%d" % [turn, energy, hand.size(), 单位数, p_hp, e_hp]` | 37.4 → 37.6 / 37.9（重建节流的依据） |
| fx 入口 | `Fx.play_damage(node, from_pos, to_pos, amount)` 等四个（§37.9） | 37.9 → 37.5 / 37.7 / 37.8 调用 |
| 存档 | `SaveSystem.save_game(state, slot) / load_game(slot) / has_save(slot)` | 37.12 → 37.10 的「继续」按钮 |

### 44.1.1 四个 controller 的方法签名（**2026-12-03 定稿，测试已按此写好**）

> 这四份是**教练侧先钉死、学员照着实现**的接口。`tests/pending/` 里对应的测试文件已经写完了，
> 学员的任务是让它们从红变绿 —— **不要为了让自己好写而改签名**，改签名等于同时改测试。
>
> 共同约定（四条，违反会导致测试怎么都过不了）：
> 1. **全部 `extends RefCounted`**，绝不 `extends Control`（§44.2：SceneTree 测试里 Control 不进树）。
> 2. **controller 绝不自己调 `battle.play_card` / `move_unit` / `attack_unit`**。它只返回
>    `{"action": "play_card" | "move_unit" | "attack_unit" | "none", ...参数}`，由 `battle_screen` 去执行。
>    理由见 §37.5 坑 1：否则「非法目标被拒」和「合法但失败」在测试里长得一模一样。
> 3. **合法集合一律从 `sheet` 里读**（`sheet["legal_targets"]` / `["legal_moves"]` / `["legal_attacks"]`），
>    controller 里不许重现任何规则判断（能量够不够、能不能打隔线都算规则）。
> 4. `sheet` 是 `battle.snapshot()` 的返回**再加上**每帧由 UI 侧塞进去的 `legal_*` 三张表。

#### HandController（`src/ui/hand_controller.gd`，对应 `tests/pending/ui_hand_flow_test.gd`，21 项）

| 方法 | 签名 | 语义 |
|---|---|---|
| `layout` | `(sheet: Dictionary) -> Dictionary` | 返回 `{"card_w": float, "visible": int, "total_w": float, "positions": Array[float]}` |
| `click_card` | `(index: int) -> int` | 返回新的选中下标；点已选中的那张返回 `-1`（取消） |
| `clear_selection` | `() -> void` | 清空选中 |
| `is_mulligan_visible` | `(sheet: Dictionary) -> bool` | `sheet["opening_phase"]` 为真时才显示换牌按钮 |
| `toggle_mulligan` | `(index: int) -> void` | 选中/取消一张换牌 |
| `mulligan_payload` | `(sheet: Dictionary) -> Array` | 返回 **`Card` 对象数组**（直接喂 `battle.mulligan("player", arr)`），不是下标 |

属性：`var selected: int = -1`、`var mulligan_picked: Array = []`。

**卡宽公式**（§44.3 已给，这里给判据）：`card_w = min(CARD_W, (可用宽 - 间距×(n-1)) / n)`，
其中 `CARD_W = 200`（`src/ui/card_view.gd:29`，**不是文档早期写的 168**）。
9 张时 `card_w` 必须仍 `≥ 96`；`positions` 要横向居中即首卡 x ≈ `(1280 - total_w)/2`。

#### PlayController（`src/ui/play_controller.gd`，对应 `tests/pending/ui_play_flow_test.gd`，20 项）

| 方法 | 签名 | 语义 |
|---|---|---|
| `click_card` | `(sheet: Dictionary, card: Card) -> void` | 点手牌。`sheet["legal_targets"][card]` 为空则不进入选中态 |
| `click_target` | `(sheet: Dictionary, target: Unit) -> Dictionary` | 返回 `{"action": "play_card", "card": card, "target": target}` 或 `{"action": "none"}` |
| `cancel` | `() -> void` | 回 idle 并清空所有中间态；在 idle 时调用也必须安全 |
| `notify_played` | `() -> void` | 出牌成功后由 battle_screen 调，状态回 idle |
| `highlight` | `(sheet: Dictionary) -> Array` | 当前高亮的合法目标集合 |
| `state` | `() -> String` | `"idle"` / `"card_selected"` / `"target_selected"` |

属性：`var selected_card: Card = null`。

#### BoardController（`src/ui/board_controller.gd`，对应 `tests/pending/ui_board_flow_test.gd`，20 项）

| 方法 | 签名 | 语义 |
|---|---|---|
| `select` | `(sheet: Dictionary, unit: Unit) -> bool` | 选中己方单位返回 true；敌方单位返回 false 且状态保持 idle |
| `highlight_cells` | `(sheet: Dictionary) -> Array` | 返回 `[["front", 1], ...]`，**必须逐项等于** `sheet["legal_moves"][unit]` |
| `highlight_units` | `(sheet: Dictionary) -> Array` | 返回 `Array[Unit]`，**必须逐项等于** `sheet["legal_attacks"][unit]`（含对方 HQ） |
| `click_cell` | `(sheet: Dictionary, line: String, index: int) -> Dictionary` | 返回 `{"action": "move_unit", "unit": u, "to_line": line, "to_index": index}` 或 `{"action": "none"}` |
| `click_unit` | `(sheet: Dictionary, target: Unit) -> Dictionary` | 返回 `{"action": "attack_unit", "attacker": u, "target": t}` 或 `{"action": "none"}` |
| `click_blank` | `() -> void` | 点空白取消 |
| `cancel` | `() -> void` | 清空选中 |
| `state` | `() -> String` | `"idle"` / `"unit_selected"` |

#### BoardLayout（`src/ui/board_layout.gd`，对应 `tests/pending/ui_board_view_test.gd`，18 项）

> 纯几何、无节点。`board_view.gd` / `unit_view.gd` 只负责把 `cell_rect()` 的矩形画出来。

| 方法 | 签名 | 语义 |
|---|---|---|
| `all_cells` | `() -> Array` | 15 个 `{"line": String, "index": int, "rect": Rect2}` |
| `cell_rect` | `(line: String, index: int) -> Rect2` | 单格矩形，必须与 `all_cells()` 里那一项**逐字节一致** |
| `line_order` | `() -> Array` | 必须**原样返回 `Board.LINES`**（`enemy_support, front, player_support`），y 坐标随之递增 |
| `is_hq_cell` | `(line: String, index: int) -> bool` | 只有两条支援线的 `HQ_SLOT(0)` 为 true；前线的 0 号格是**单位格** |
| `grid_rect` | `() -> Rect2` | 整个棋盘的包围盒，15 个格子必须全在里面 |
| `action_marks` | `(unit: Unit) -> Array` | 返回 `"moved"` / `"attacked"` 的字符串列表（都做过就是两个） |

#### TurnController（`src/ui/turn_controller.gd`，对应 `tests/pending/ui_turn_flow_test.gd`，19 项）

| 方法 | 签名 | 语义 |
|---|---|---|
| `request_end_turn` | `(battle: Battle) -> void` | 点「结束回合」→ 进入 `ai_busy` |
| `next_action` | `(battle: Battle) -> void` | **手动推进一步**（调一次 `ai_step`）。真实 UI 靠 `_process` 反复调它；测试里用 while 循环。**一次不许吞掉整个 AI 回合** |
| `state` | `() -> String` | `"player_turn"` / `"ai_busy"` / `"game_over"` |
| `input_allowed` | `(sheet: Dictionary) -> bool` | `player_turn` 且未结束时为 true；`ai_busy` / `game_over` 为 false |
| `try_select_card` | `(battle: Battle, card: Card) -> void` | AI 期间调用必须被吞掉，状态不变 |
| `should_show_result` | `(sheet: Dictionary) -> bool` | `sheet["is_over"]` 为真 |
| `result_text` | `(sheet: Dictionary) -> String` | WIN 与 LOSE 必须**不同**，且各自能认出胜负 |
| `result_actions` | `() -> Array` | 必须含 `"restart"` 与 `"main_menu"` |

> **`next_action` 为什么不用 `await`**：`extends SceneTree` 的测试主循环不跑，`await` 永不恢复 → 挂到 90s
> 超时被 `run_tests.bat` 判 `[HUNG]`。所以推进必须做成「调一次走一步」的显式接口。
> 真实 UI 里在 `_process` 或 0.15s 的 Timer 里调它，这样 AI 的每一步都能被玩家看见（§37.8 坑 1）。

### 44.2 UI 测试骨架（每块的 `ui_*_test.gd` 都长这样）

**为什么 UI 测试不能像 core 测试那样写**：`extends SceneTree` 的脚本主循环不跑，
`Control` 不进树、`_ready()` 不执行、`await` 不会恢复。所以：

1. **逻辑全部放在 `RefCounted` 的 controller/view-model 类里**（§37.4 已定），测试只测这些类；
2. 测试里构造的是 `snapshot()` 风格的 **假快照 Dictionary**，不是真的 `Battle`（除了 37.2/37.3 这两个 core 块）；
3. 需要真节点的（字体、布局），用**冒烟脚本**（`--quit-after 3` + 截图）而不是断言。

骨架（每块测试都按这个形）：

```
extends SceneTree
## 【你的任务】<块名> —— 只测 controller（RefCounted），不测 Control 节点
const EXPECTED_CHECKS := N

var checks := 0
var fails := 0

func _check(cond: bool, msg: String) -> void: ...
func _check_eq(got, want, msg: String) -> void: ...

func _fake_snapshot(hand: int, p_hp: int = 20, e_hp: int = 20) -> Dictionary:
	# 造最小合法快照：hand 张假卡 + 双方 HQ + 空场
	...

func _initialize() -> void:
	_test_layout()
	...
	print("---------------------------------------")
	print("共 %d 项检查，失败 %d 项" % [checks, fails])
	if fails == 0: print("PASS")
	else: print("FAIL")
	quit(1 if fails > 0 else 0)
```

**断言的重心**：controller 的返回值（宽度/位置/该调哪个 core 方法/参数），不是节点树。

### 44.3 各块补充验收（与 §37.N 的判据合并使用）

| 块 | 额外判据（§37 没写的） |
|---|---|
| 37.4 手牌 | 卡宽公式：`min(CARD_W, (可用宽 - 间距×(n-1)) / n)`；9 张时每张 ≥ 96px（能看清费用角标） |
| 37.5 出牌 | 状态机**单测**：从 `idle` 起连续喂「点牌→点目标→点牌→ESC」四个事件，断言每步状态与返回动作；`play_card` 用计数器桩替代 |
| 37.6 战场只读 | 映射表测试用**全 15 格逐格断言**（不放 15 个单位摆不满的图片断言）；线顺序 = `Board.LINES` 原序 |
| 37.7 战场交互 | 高亮断言是**集合相等**（两边排序后逐项比）；`move_unit` 调用参数用记录桩捕获 |
| 37.8 回合流转 | `ai_step` 循环用**手动推进**测试（循环 N 次后 `turn` 增加），`await`/分帧只在真实 UI 里，测试里不碰 |
| 37.9 动画 | 关动画判据写成：`fx_enabled=false` 时四个函数**同步返回 false**（未播放），对局数据流与开动画逐位一致 |
| 37.10 菜单 | 关卡条目 = `DataLoader.load_enemies()` 条数；「继续」按钮 disabled 状态 = `not SaveSystem.has_save(1)` |
| 37.11 设置 | `settings.cfg` 读写用 `ConfigFile` 类；测试直接构造/读取该文件比对键值 |
| 37.12/13 存档 | `save_test` 全部走 `user://saves/` 真文件（测试名当文件名，测完删）；迁移测试**在测试内**构造 v0 假档 |

### 44.4 M4 期间的 RED LINE（三条，违反 = 当轮返工）
1. `src/core/` 只增不改：任何对 `play_card` / `move_unit` / `attack_unit` / `stat_of` 已有行为的改动都会打破 M3 的 560 项契约（§37 分工已写，这里给判据：`git diff main -- src/core/` 里**不允许出现已存在函数签名的改动**）。
2. UI 不许读 core 私有成员（`_hand` / `_ai` / `_energy` 等下划线开头）——`snapshot()` 就是为此而生。
3. 每块收工必须「一条命令能证明」：跑对应 `ui_*_test` + 截图。证明不了的块 = 切大了，回去拆。

### 44.5 M4 验收测试批次（2026-12-03 交付，12 份 / 全部在 `tests/pending/`）

> 本节记「哪些块已经有可执行判据了」。**学员每做完一块，对应文件从红变绿，`git mv` 进 `tests/`。**
> 跑法统一：`cmd /c tools\ui_smoke.bat`（只跑 `ui_*`），或直接单个跑
> `& $g --headless --path . --script res://tests/pending/<名>.gd`。
>
> **验收口径**：`[PENDING]` = 还红；`[READY  ]` = 0 失败且 0 `SCRIPT ERROR`。
> 红基线**必须自带「该块还没实现」的单一失败行**，不许一堆噪音 ——
> 每个文件的 `_bail_all()` 就是干这个的（把 N 项一次记红，只打一行）。

| # | 测试文件 | 块 | 项数 | 门卫对象（缺了就整份红） |
|---|---|---|---|---|
| 1 | `ui_snapshot_test.gd` | 37.2 M4.1a | 22 | `Battle.has_method("snapshot")` |
| 2 | `ui_ai_step_test.gd` | 37.3 M4.1b | 16 | `Battle.has_method("ai_step")` |
| 3 | `ui_hand_flow_test.gd` | 37.4 M4.2 | 21 | `src/ui/hand_controller.gd` 存在 |
| 4 | `ui_play_flow_test.gd` | 37.5 M4.3 | 20 | `src/ui/play_controller.gd` 存在 |
| 5 | `ui_board_view_test.gd` | 37.6 M4.4a | 18 | `src/ui/board_layout.gd` 存在 |
| 6 | `ui_board_flow_test.gd` | 37.7 M4.4b | 20 | `src/ui/board_controller.gd` 存在 |
| 7 | `ui_turn_flow_test.gd` | 37.8 M4.5 | 19 | `src/ui/turn_controller.gd` 存在 |
| 8 | `ui_fx_test.gd` | 37.9 M4.6 | 18 | `src/ui/fx.gd` 存在 |
| 9 | `ui_menu_test.gd` | 37.10 M4.7 | 16 | `src/ui/main_menu.gd` 存在 |
| 10 | `settings_test.gd` | 37.11 M4.8 | 17 | `src/ui/settings.gd` 存在 |
| 11 | `save_test.gd` | 37.12 M4.9a | 20 | `src/core/save_system.gd` 存在 |
| 12 | `save_migrate_test.gd` | 37.13 M4.9b | 16 | 同上 |

**合计 223 项**（与 M3 的 560 项平级：M4 的可执行判据一次补齐，学员不再是「照着文档猜」）。

#### 44.5.1 两条红基线写法（本批实测出来的，已在文件里落实）

1. **整文件门卫 + `_bail_all()`**。块还没开工时，直接访问不存在的成员会让**整个文件编译失败**，
   结果是「0 项检查」——比红基线更糟，`run_tests.bat` 会判覆盖不完整。
   所以先 `has_method()` / `ResourceLoader.exists()` 探一次，不存在就
   `_bail_all("还没有 X()（等 §37.N 实现）")` 把 `EXPECTED_CHECKS` 条一次记红**并只打一行**，
   然后 `quit(1)` 干净退出。
2. **`_need()` 成功时不计数**。只在失败时 `checks += 1`，
   否则全绿时实际项数会多于 `EXPECTED_CHECKS`，被自己判成「覆盖不完整」。
   （这条与 `tests/pending/elemental_shield_test.gd` 的 `_require()` 同惯例。）

#### 44.5.2 与旧文档的三处数字冲突（**以代码/本节为准**）

| 项 | 旧写法 | 实际 | 说明 |
|---|---|---|---|
| `CardView` 卡尺寸 | §37.4 写 `CARD_W=168` / `CARD_H=228` | **200 / 300**（`src/ui/card_view.gd:29-30`） | 测试按 200 写；§37.4 那段是早期值 |
| 主线测试文件数 | 20 个 | **20 个**（M4 尚未启用任何一份） | 启用后每迁一份 +1 |
| `run_auto` 平衡基线 | 早期记 48.0% / 13.0 回合 | **实测 10 seed：5 WIN / 5 LOSE，全部 turn 15** | 见 `ui_ai_step_test.gd` 里的 `BASELINE` 常量 |

### 44.6 本批的定稿决定（我已拍板，若你不同意请推翻）

> 这些是「规格原本没写死、但不定就没法写测试」的地方。每一条都写明了**为什么这么定**，
> 改起来只影响一处，不会连锁。

| # | 决定 | 理由 |
|---|---|---|
| 1 | `Battle` 新增 `var ai_sides: Dictionary = {"player": false, "enemy": true}` | `ai_step()` 的语义是「让当前行动方的 AI 走一步」，但**没定义「谁来当 AI」**。`run_auto()` 是 AI 打 AI，UI 是玩家打 AI，两者必须能区分。用字典而不是两个 bool，是为了跟 `ai_step` 的 owner 参数风格一致 |
| 2 | 四个 controller **一律不调 core**，只返回 `{"action": ...}` | 否则「非法目标被拒」与「合法但失败」在测试里无法区分（§37.5 坑 1）。这是本批最影响架构的一条 |
| 3 | `BoardLayout` 单独抽成 `RefCounted` | 15 格坐标是最容易错又最需要断言的东西，写进 `board_view`（Control）就永远测不到（§44.2） |
| 4 | `TurnController.next_action()` 手动步进，不用 `await` | `extends SceneTree` 里 `await` 永不恢复 → 挂 90s 被判 `[HUNG]` |
| 5 | 快照的 `log` 给 `Array[String]` 最近 N 条，不给整个 `log_lines` | UI 只需要追加显示；给整个数组等于把 core 的日志容器钉死 |
| 6 | 存档用 `slot` 整数（`user://saves/slot<N>.json`） | 与 §37.12 一致；多槽位以后加 `*_meta.json` 索引即可 |
| 7 | 测试里 `_new_battle()` 用**固定 seed** + `first_move = "player"` | 否则基线不可复现；§37.3 第 2 条断言就靠这个 |

## 附：常用 GDScript 手段速查

| 想做的事 | 用什么 |
|---|---|
| 数组追加/删除/查长度 | `append()` / `erase()` / `size()` |
| 复制数组（遍历时安全） | `array.duplicate()` |
| 排序 | `array.sort()` |
| 取小/取大 | `mini(a,b)` / `maxi(a,b)`（浮点用 `minf`/`maxf`） |
| 字典取值带默认 | `dict.get(key, 默认值)` |
| 判断类型 | `typeof(x) == TYPE_DICTIONARY` |
| JSON | `JSON.parse_string(text)`（失败返回 null） |
| 读文件 | `FileAccess.file_exists()` / `FileAccess.get_file_as_string()` |
| 格式化字符串 | `"%s 打了 %d 点" % [名字, 数值]` |
| 分支 | `match kind: "damage": ...` |
| 报错（不中断） | `push_error("消息")` |
| 带类型的数组 | `var a: Array[Card] = []`（**不要**直接赋 `filter()` 的结果） |

---

## 写完一个文件的验收动作

**只跑一条命令：`run_tests.bat`（在仓库根目录）。** 它现在是**三段式**，一次跑完教练手工验证的全部内容：

```
################ PART 1  main suite (tests\*_test.gd) ################
  —— 自动发现 tests\*_test.gd；每文件判 退出码 + 有 PASS + 无 [FAIL] + 无 SCRIPT ERROR
  —— 全绿时每个文件只打一行 [PASS]；有红就 dump 该文件完整日志

############ PART 1.5  pending baseline (tests\pending\*_test.gd) ############
  —— 每个待启用文件一行：[READY  ] name  N checks --> git mv ...   /  [PENDING] name  N checks / M failed
  —— 只报告，永不判失败

################ PART 2  detailed preflight (tools\preflight) ################
  [1] 数据校验               validate_data.gd 必须 PASS
  [2] 旧字段残留             src/ 里 has_acted 命中数（M3.1 启用后必须 0）
  [3] EXPECTED_CHECKS       每个测试文件都必须声明，否则少跑会假绿
  [4] 兵科覆盖               cards.json 单位卡的 unit_class 覆盖率
  [5] 平衡冒烟               balance_sim 100 场：胜率 45–60% / 8–20 回合 / RUNNING < 1%
  [6] 脚本编码               *.bat 必须 CRLF + 纯 ASCII；*.ps1 有中文必须带 UTF-8 BOM
  [7] 工作区噪音             data/tables/*.json 的行尾换行假 diff + 未提交改动清单
  —— 末行 ===== ALL GREEN ===== 才算过（PART 2 退出码非 0 也会把总结果拉成失败）
```

三段都过才是 `===== ALL GREEN =====`，退出码 0。**别只看单个文件的退出码**：

```bash
# 只想跑某一个文件、看失败数有没有变少（调试用，不算验收）
& $g --headless --path . --script res://tests/battle_m2_test.gd

# 只想跑 PART 2（比如刚补完数据、想确认真实卡池的 unit_class 齐不齐）
tools\preflight.bat

# 想手动看一局（battle.gd 写完后才用得上）
& $g --headless --path . --script res://tests/run_battle.gd
```

**全绿 = 失败 0 项 + 退出码 0 + 输出里没有 `SCRIPT ERROR` + PART 2 全通过。**
前者可能"少跑了几条也全绿"（所以每个测试文件末尾会校验应执行的项数），第二个是"报错被吞"。

改工具时注意：`preflight.ps1` 有中文，**必须存成 UTF-8 with BOM**（PowerShell 5.1 否则乱码）；
`preflight.bat` / `run_tests.bat` 必须 **CRLF + 纯 ASCII**（`.gitattributes` 已固定 `.bat → eol=crlf`）。

---

## 45. 常态特效 / 总部卡 / 牌组构筑（M3.10 数据层）· 2026-12-02

> 这一节回答一个问题：**规格里原来没有「单位能带常态特效」这件事，现在有了，跑在哪、谁写什么、怎么验收。**
> 数据表与制作器**已完成并推送**（commit `3743451`），`src/core` 侧还是空的 —— 本节下面的作业就是你的。
> 老规矩：给签名、给判据、给坑，函数体自己写；`src/` 不派子 agent。

### 45.1 为什么这么设计（先说清楚，别自己发明第四种写法）

原来的 `keywords` 只能表达「有没有这个能力」（闪击 / 护卫，布尔），表达不了「**什么时候**、**对谁**、**多少**」。
KARDS 的常态特效恰恰全是带数值带时机的：

| KARDS 实例 | 时机 | 作用域 | 数值 |
|---|---|---|---|
| 豹式坦克 A 型 | **移动进前线** | 对手 | 下回合不抽牌 |
| 第 361 非洲兵团 | 移动进前线 | 敌方 HQ | 3 点伤害 |
| 第 10 工兵营 | 常驻 | 相邻友军 | 攻击 +2 |
| M8 灰狗 | 常驻（且仅在前线时） | 全体友军 | 攻击 +1 |
| Heavy Armor (X) | 常驻 | 自己 | 受伤 -X |
| Shock | 第一次攻击 | 自己 | 敌人不反击 |
| Mobilize | 我方回合开始 | 自己 | 攻防 +1（受伤后失去） |

于是拆成**三个正交维度 + 一批扁平参数**：

```
trigger（什么时候） × scope（对谁） × kind（干什么）  +  value / stat / card_id / cost / once / condition
```

好处：加一种新特效 = 在 `data/tables/effects.json` 里加一行 JSON，**不用改代码**；
只有引入全新的 `kind`（比如「偷牌」「复制」）才动 `src/core`，那时三处一起加（见 45.5）。

### 45.2 数据表契约（这两张表已存在，**只读**，要加内容用制作器加）

**`data/tables/effects.json`**，顶层 `{"_note": ..., "_field_help": {...}, "effects": [ ... ]}`：

| 字段 | 必填 | 取值 | 说明 |
|---|---|---|---|
| `id` | ✓ | 小写标识符 | 卡上 `abilities` 引用它 |
| `name` | ✓ | 中文 | 卡面显示 |
| `desc` | | 中文 | 一句话规则，卡面/预览用 |
| `trigger` | ✓ | 见 45.3 | 什么时候触发 |
| `scope` | ✓ | 见 45.3 | 对谁生效 |
| `kind` | ✓ | 见 45.3 | 干什么 |
| `value` | 视 kind | int | 伤害 / 加减值 / 抽牌数 / 减伤点数 |
| `stat` | kind=stat_mod 必填 | `attack` / `defense` | 加哪个属性 |
| `value_defense` | | int | stat_mod 同时给防御加多少 |
| `card_id` | kind=add_card 必填 | cards.json 的 id | 加哪张卡 |
| `cost` | trigger=active 必填 | int | 发动花多少能量 |
| `once` | | bool | 一生只触发一次（如冲击） |
| `once_per_turn` | active 必须 true | bool | 每回合一次 |
| `condition` | | `self_in_front` | 只有自己在前线时才生效 |
| `src` | | 中文 | **出处**（哪张 KARDS 卡、哪次改动），只给人看，代码不读 |
| `implemented` | | bool | **false = 只有数据、代码还没认**（当前 15 条全 false） |

顶层还有 `schema_version` 与 `_field_help`（字段说明，制作器会读它做提示），改字段别动这两个键。

**`data/tables/hqs.json`**：`{ "hqs": [ {id, name, type:"hq", element, defense, abilities:[...], desc} ] }`。
总部**不是普通卡**：一个牌组带 1 张、**不进牌库、不占 39 张**、开局自动部署到己方支援线 **0 号格**（`Board.HQ_SLOT`）、
打空即输。`abilities` 里既能写常驻特效，也能写 `trigger: "active"` 的主动技能。

**牌组文件**现在多一个 `hq` 字段：`{ "name": ..., "hq": "<hqs.json 的 id>", "cards": [{id, count}, ...] }`。
`cards` 仍然必须**正好 39 张**（`CardLib.DECK_SIZE`），总部不参与计数。

### 45.3 三个枚举（**改动必须三处同步**：这里 + `src/core/effect_engine.gd` + 制作器）

| `trigger` | 含义 | | `scope` | 含义 | | `kind` | 含义 |
|---|---|---|---|---|---|---|---|
| `passive` | 常驻 | | `self` | 自己 | | `stat_mod` | 攻防加减 |
| `on_deploy` | 部署时 | | `adjacent_friendly` | 相邻友军（同线 ±1 格） | | `reduce_damage` | 减伤 |
| `on_enter_front` | 移动进前线 | | `all_friendly` | 全体友军 | | `deny_draw` | 禁止抽牌 |
| `on_attack` | 攻击时 | | `all_enemy` | 全体敌军 | | `damage` | 造成伤害 |
| `on_damaged` | 受到伤害时 | | `enemy_unit` | 敌方单个单位 | | `heal` | 治疗 |
| `on_destroyed` | 被消灭时 | | `enemy_hq` | 敌方总部 | | `draw` | 抽牌 |
| `on_enemy_order` | 敌方打出指令时 | | `friendly_hq` | 我方总部 | | `add_card` | 加卡入手牌 |
| `turn_start` / `turn_end` | 我方回合开始 / 结束 | | | | | `no_counter` | 不承受反击 |
| `active` | 主动技能（花能量点出来） | | | | | `forbid_move` | 不能移动 |

`no_counter` / `forbid_move` 没有 `value`（是布尔型效果），`stat_mod` / `damage` / `heal` / `draw` /
`reduce_damage` / `deny_draw` 必须有 `value`，`add_card` 必须有 `card_id`，`active` 必须有 `cost` 且 `once_per_turn=true`。
**这些校验已经写在 `tools/validate_data.gd` 和 `tools/card_lib.gd:validate_effect` 里了**，写错会在数据校验阶段报红，
不会拖到战斗里静默不生效。

### 45.4 作业：`src/core` 侧接线（三步，按顺序做）

现状核对（2026-12-02 实读）：
- `src/core/card.gd:57-58` **已经**在 `from_dict` 里读 `abilities`，字段 `Card.abilities: Array[String]` 存在；
- `src/core/battle.gd:202` `_deploy_unit` 已经把 `"abilities": card.abilities`（第 216 行）传进 `Unit.from_dict`；
- 但 `src/core/unit.gd:35 from_dict` **没有** `abilities` 分支，`Unit` 类也**没有** `abilities` 字段 —— 传进去被静默丢弃。
- `data_loader.gd:load_deck` 读牌组时**不读 `hq` 字段**，`battle.setup()` 也没有总部参位。

| 步 | 改哪个文件 | 具体做什么 | 自检期望 |
|---|---|---|---|
| **1** | `src/core/unit.gd` | 加两个字段 `var abilities: Array[String] = []` 与 `var fired_effects: Array[String] = []`；`from_dict` 里 `for a in d.get("abilities", []): abilities.append(str(a))`（`fired_effects` 不写进 `from_dict`，它是一生内的运行时记录，读档时才需要，现在不读） | `Unit.from_dict({"abilities":["heavy_armor_1"]}).abilities == ["heavy_armor_1"]` |
| **2** | `src/core/effect_engine.gd`（**新建**） | 见下方「45.4.1 接口清单」。`class_name EffectEngine extends RefCounted`，只做查表 + 算数 | 手工：读 15 条；`stat_bonus` 对挂了 `engineer_battalion` 的相邻单位返回 +2 |
| **3** | `src/core/battle.gd` | ①`stat_of()` 里把 `EffectEngine.stat_bonus` 叠加进去（**现有 buff 那段一个字别删**，只在后面 `res += ...`）；②`attack_unit()` 结算伤害前扣 `damage_reduction`；③`move_unit()` 成功进前线后派发 `on_enter_front`；④`_deploy_unit` 后派发 `on_deploy`；⑤`_begin_turn` 派发 `turn_start` | 见 45.6 |

#### 45.4.1 接口清单（签名照抄，实现自己写）

```
class_name EffectEngine
extends RefCounted

func load_from_file(path: String = "res://data/tables/effects.json") -> bool
func get_effect(id: String) -> Dictionary
func has_effect(id: String) -> bool

# 某个单位身上挂的常驻/触发式特效（trigger != "active"）
func passives_of(unit: Unit) -> Array
# 某个单位身上挂的主动技能（trigger == "active"）
func actives_of(unit: Unit) -> Array

# 属性加成：把 board 显式传进来，引擎自己不存棋盘引用（见下方「为什么带 board」）
func stat_bonus(board: Board, unit: Unit, stat: String) -> int
# 减伤（reduce_damage，scope=self，所以只需要 unit）
func damage_reduction(unit: Unit) -> int
# 一次性效应（once=true，如冲击）—— 读写 Unit.fired_effects
func can_fire_once(unit: Unit, effect: Dictionary) -> bool
func mark_fired_once(unit: Unit, effect: Dictionary) -> void
```

**为什么 `stat_bonus` 要带 `board`**：`engineer_battalion` 的作用域是「相邻友军」、`greyhound` 是「全体友军」——
不知道单位在哪个格子、队友在哪几个格子，根本算不出来。两种做法：

| 做法 | 问题 |
|---|---|
| 引擎里存一个 `board` 引用（`bind(board)`） | 引擎变成有状态的，`Battle` 重建棋盘后忘了重新 bind 就静默算错；测试还得先造 battle 才能测引擎 |
| **把 board 当参数传（选这个）** | 引擎保持纯函数：同样的 (board, unit, stat) 永远同一个答案；测试可以直接造一个 `Board` 传进去，不需要 `Battle` |

`damage_reduction` 不需要 board（`reduce_damage` 现在只有 `scope: self`）；将来若出现「相邻友军减伤」，
照 `stat_bonus` 的样子加 board 参数 —— **不要**改成引擎存引用。

**第 2 步为什么单独一个文件**：`battle.gd` 已经 590 行，特效要按 trigger 分发、还要跨 9 种 kind 取值，
塞进去会变成第二个"什么都干"的类。`EffectEngine` 只做「查表 + 算数」，**不碰棋盘、不碰 Unit 的可变状态**，
所以它是纯函数式的，最好测。

**触发器派发的心法**：`battle.gd` 里只写 **5 个 `_fire_xxx(unit)` 一行调用**，具体逻辑全在 EffectEngine。
不要写成 `if unit.abilities.has("front_pressure") and ...` —— 那就退回硬编码了，加第 16 条特效又得改 battle.gd。

#### 45.4.2 派发时要落地的四个具体约定（不写清楚就会各写一套）

**约定 1：`deny_draw` 记在 Battle 上，记在 Unit 上是错的。**

`front_pressure` 的效果是「敌方**下回合**不抽牌」—— 它跨越回合边界，且目标不是自己。
所以在 `Battle` 加一个字段：

```
var draw_blocked: Dictionary = {"player": 0, "enemy": 0}
```

- `on_enter_front` 派发 `deny_draw` 时：`draw_blocked[_opposite(holder.owner)] += int(value)`；
- `_draw_into(owner, n)` **开头**加：`if int(draw_blocked.get(owner, 0)) > 0: draw_blocked[owner] -= 1; return`。
  注意是 `return`（整次抽牌作废），不是少抽 n 张 —— KARDS 里是「跳过抽牌阶段」；
- `setup()` 里把 `draw_blocked` 重置为 `{"player": 0, "enemy": 0}`（否则重开一局带着上一局的计数）。

**约定 2：`turn_start` 按 kind 分三种落地方式。**

| kind | 落地写法 |
|---|---|
| `heal` | `unit.heal(int(value))`（`heal` 内部已钳到 `max_hp`） |
| `stat_mod` | `unit.attack += int(value)`（**直接改基础值**；`mobilize` 的「受伤后失去」这一条 v1 不实现，文档已注明简化） |
| `draw` | `_draw_into(unit.owner, int(value))` |

`turn_start` 只对**己方**单位派发：`_begin_turn()` 遍历 `board.units_in(_support_of("player"))` + 前线里 `owner == "player"` 的单位
（复用 `_begin_turn` 里已有的那个双层循环，别新写一遍遍历）。**总部也在其中**（`hq_fortify` 就挂在总部上）——
所以那个循环里现成的 `if u.owner != "player" || u.is_hq: continue` 必须**去掉 `|| u.is_hq`**，
否则总部永远不触发回合开始特效。这一条改完要特别当心：`reset_actions()` 只该给非 HQ 单位调。

**约定 3：`damage_reduction` 只在 `attack_unit` 里生效，不在 `compute_damage` 里。**

`compute_damage` 是纯公式转接（`battle.gd:268`），被 `_ai` 的评分、M4 的预览、`play_card` 的指令卡伤害共用。
把减伤塞进去会让「指令卡打带甲单位」也减伤 —— KARDS 里 Heavy Armor 只对**战斗伤害**生效。
所以在 `attack_unit` 里：

```
var dam: Dictionary = compute_damage(stat_of(attacker,"attack"), attacker.element, target)
var reduced: int = max(0, int(dam["damage"]) - engine.damage_reduction(target))
```

然后把 `reduced` 传给 `take_damage`（**别改 `dam` 字典本身**，反击那段还要用同一套算法重算）。

**约定 4：`once` 用 `Unit.fired_effects`，`once_per_turn` 用 Battle 上的回合标记。**

- `once = true`（如 `shock_first`）：触发一次后把特效 id 记进 `unit.fired_effects`，之后 `can_fire_once` 返回 false。
  这是**单位一生**的标记，所以挂在 Unit 上；
- `once_per_turn = true`（如 `hq_barrage`）：这是**本回合**的标记，所以挂在 Battle 上：

```
var active_used: Dictionary = {"player": [], "enemy": []}   # 本回合已发动的 active 特效 id
```

`_begin_turn()` 和 `_enemy_turn()` 里各自清空自己那一侧的数组（先手/后手两侧独立计数）。
**不要**挂在 Unit 上 —— 那会变成「一生只能用一次」，与 `once=true` 混淆。

### 45.5 加一种全新 `kind` 的三处同步（现在别做，先知道）

1. `data/tables/effects.json` 里能写（**不用改**，表是自由的）；
2. `tools/card_lib.gd` 的 `EFFECT_KINDS` + `validate_effect` 的 `match kind` 分支 + `EFFECT_KIND_NAMES`；
3. `tools/validate_data.gd` 的 `EFFECT_KINDS`（**独立复制的那份**）；
4. `src/core/effect_engine.gd` 的 `match kind` 分支。
漏一处：制作器能存、校验器放行、战斗里静默无效 —— 这是本项目最难查的一类 bug。

### 45.6 验收（**测试已就位**：`tests/pending/effect_test.gd`，40 项）

> 这份基线**已经写好了**（2026-12-02），就在 `tests/pending/effect_test.gd`。跑法：
> ```
> & $g --headless --path . --script res://tests/pending/effect_test.gd
> ```
> 现在是 **40 项全红**（因为 `src/core/effect_engine.gd` 还不存在），这是**预期的干净红**：
> 它不会挂死、不报 SCRIPT ERROR、`run_tests.bat` 的 PART 1.5 会把它列成 `[PENDING]`。
> **做完一步就重跑一次，红项数应该在降。** 降到 0 之后：`git mv tests/pending/effect_test.gd tests/`。

八段与实现步骤的对应关系（按这个顺序做，红项会按顺序掉下去）：

| 段 | 内容 | 什么时候能绿 |
|---|---|---|
| [1] 数据契约 6 条 | 表能读 15 条、字段合法、`get_effect`/`has_effect`/`passives_of`/`actives_of` | 引擎第 2 步 + unit.gd 第 1 步 |
| [2] stat_bonus 6 条 | 相邻 +2 / 不相邻 0 / 敌军不吃 / 灰狗前线 +1 / 不在前线 0 / 两条叠加 +3 | 引擎第 2 步 |
| [3] reduce_damage 5 条 | 装甲 1 / 固守 2 / 无 0 / 两条叠加 3 / **真进 `attack_unit` 结算** | 最后一条要 battle.gd 第 3 步 |
| [4] on_enter_front 5 条 | 断抽标记 / 真的跳过抽牌 / 部署不触发 / 非洲兵团打 HQ 3 / 撤出再进再触发 | battle.gd 第 3 步 |
| [5] turn_start 4 条 | 回满 / 钳上限 / 攻+1 / **总部也触发** | battle.gd 第 3 步 |
| [6] once 4 条 | 冲击首次可触发 / 标记后不可 / 单位之间独立 / active 每回合一次 | 引擎第 2 步 + `Unit.fired_effects` |
| [7] 总部主动技能 6 条 | 炮击扣 2 伤 4 / 能量不足拒 / 目标 null 拒 / 征召加 footman / 跨回合重置 / 没挂技能拒 | §45.8 第 4 步 |
| [8] 不破坏既有 4 条 | stat_of 基线 / 既有 buff / compute_damage 不减伤 / 部署后 abilities 落到 Unit | unit.gd 第 1 步 + battle.gd 第 3 步 |

**三个"必须一起改"的地方**（改漏就会看到某段一直红、却找不到原因）：

1. `stat_of` 只加不减：`res += engine.stat_bonus(board, unit, stat)` 加在**现有 buff 循环之后**，
   `res` 初值那两行（`attack` / `defense`）一个字别动；
2. `_begin_turn()` 里那个双层循环现在写的是 `if u.owner != "player" || u.is_hq: continue` ——
   **要去掉 `|| u.is_hq`**，否则 [5] 最后一条永远红（总部吃不到 `turn_start`）；
   但 `reset_actions()` 仍然只给非 HQ 调（拆成两个判断，别图省事）；
3. `Unit.fired_effects` 字段名必须**正好**是这个（[6] 段靠它读写），不要起名 `used_effects` / `once_fired`。

其余验收：
- `tools/validate_data.gd` **必须继续 0 错 0 警**（它已经在查 effects/hqs 的 15+5 条）；
- 每做完一步，`run_tests.bat` 主套必须仍 **20 文件 / 560 项全绿** —— 特效是**纯增量**，不许弄红任何既有契约。

### 45.7 五个坑（都是本块实测出来的）

1. **`Unit.from_dict` 静默丢字段**：它用 `d.get(k, 默认值)` 逐个取，没写的键就当不存在。所以第 1 步不加 `abilities` 分支，
   `_deploy_unit` 传了也白传 —— 这是「代码看着对、跑起来没效果」的头号原因。
2. **`stat_of()` 有两个调用方**（`battle.gd` 内部 + M4 UI 预览）。改它要保证 `stat == "defense"` 时**仍然是 0**
   （单位没有"防御"属性，只有 `hp`/`shield`），别顺手把总部的 `defense` 混进来。
3. **`on_enter_front` 只在「从支援线移到前线」时触发**，从手牌直接部署到前线**不算**（KARDS 里豹式就是这么判的）。
   `move_unit()` 的返回值是 `bool`，只在 `true` 分支派发。
4. **主动技能不是"自动触发"**：`trigger == "active"` 的条目在 `passives_of()` 里必须被排除，否则每回合白送一次炮击。
5. **总部已经被 `Board.setup()` 写死了，不能"再放一个"**：`src/core/board.gd:26-36` 现在在 `setup()` 里
   直接用 `HQ_DEFENSE := 20` 造了一对通用总部（`e_hq` / `p_hq`）放进 `slots[line][HQ_SLOT]`。
   接 `hqs.json` 的**正确做法是替换这两个 `Unit.from_dict` 的数据源**，不是在 `setups()` 之后又 `place()` 一个 ——
   那样 0 号格已占，`place()` 返回 false，而 `_hq_of()` 读到的还是旧那个（双 HQ，伤害打错对象）。
6. **`hq_default` 的 20 防不是随便写的**：`tests/board_test.gd:83` 断言 `Board.HQ_DEFENSE == 20`，
   `tests/battle_m2_test.gd:321-333` 断言 HQ 血量正好 20→18→16。改成读 `hqs.json` 之后，**默认总部的
   `defense` 必须仍是 20**，且 `Board.HQ_DEFENSE` 这个常量要继续存在（`board_test` 还在引用它）。

### 45.8 作业：总部开局部署（第二条线，等 45.4 的第 1 步做完再动）

目标：牌组文件里的 `"hq": "hq_xxx"` 真的决定开局那个总部的血量/元素/能力。

| 步 | 改哪个文件 | 具体做什么 |
|---|---|---|
| **1** | `src/core/data_loader.gd:69 load_deck` | 现在只返回 `Array[Card]`。**不要改它的签名**（`deck_test` / `battle_m2_test` / `opening_test` 都在用）。新增并列方法 `static func load_deck_hq(path:String) -> Dictionary`，读同一个文件的 `hq` 字段并按 `hqs.json` 取出定义；文件里没有 `hq` 键就返回 `{"id":"hq_default", ...}`（向后兼容）。 |
| **2** | `src/core/board.gd:26 setup` | 加可选参 `setup(hq_player: Dictionary = {}, hq_enemy: Dictionary = {})`。字典非空时用它替代写死的 `HQ_DEFENSE`，`hp` 取 `defense`、`element` 取 `element`、`abilities` 传进 `Unit.from_dict` 的 `abilities`；空字典 = 现在这套默认行为（20 防）。 |
| **3** | `src/core/battle.gd:51 setup` | 加可选参 `p_player_hq: Dictionary = {}, p_enemy_hq: Dictionary = {}` 并透传给 `board.setup()`。**必须带默认值**，否则 20 个测试文件全部编译失败。 |
| **4** | `src/core/battle.gd` | 新增 `use_hq_active(owner: String, effect_id: String, target: Unit = null) -> bool`（**注意第三个参数**：炮击要点目标，征召不需要，所以必须可选）。校验链：`trigger == "active"` → 本回合未用过（`active_used[owner].has(effect_id)` 取反）→ 能量 ≥ `cost` → `kind == "damage"` 时 `target != null`。扣能量、按 `kind` 结算（`damage` / `add_card` 两条）、把 id 记进 `active_used[owner]`。`once_per_turn` 的回合边界见 §45.4.2 约定 4。 |
| **5** | `src/core/battle.gd` | 加字段 `var draw_blocked: Dictionary = {"player": 0, "enemy": 0}` 与 `var active_used: Dictionary = {"player": [], "enemy": []}`；`setup()` 里同时重置这两个；`_begin_turn()` / `_enemy_turn()` 各自清空自己那一侧的 `active_used`（详见 §45.4.2）。 |

**验收**：`run_tests.bat` 仍 **20 文件 / 560 项全绿**（重点是 `board_test:83`、`battle_m2_test:321-333` 那几条不能红）；
手工验证：拿 `enemy_deck.json` 把 `hq` 从 `hq_default` 改成 `hq_bunker`（26 防），开局敌方总部血量应是 26。

---

