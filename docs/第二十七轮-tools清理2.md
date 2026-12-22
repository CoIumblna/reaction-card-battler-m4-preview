# 第二十七轮 · tools/ 清理报告（二）：上一轮 14 项待确认的逐项拍板 + 二次清查

> 执行：子智能体 `tools-cleanup`（仓库卫生工程师）
> 仓库：`C:\Users\LD\Desktop\资料\whk\test\M4-preview`，基线 HEAD `e844689`（未 commit / 未 push / 未 stage）。
> 写入范围：`tools/`、本报告；另按 lead 指示只改了 3 份文档里的文件名引用/留档说明（`README-M4-PREVIEW.md:59`、`docs/implementation-tasks.md:1997`、`docs/第二十五轮-M6.md:59`）。
> 未触碰：`src/`、`tests/`、`data/`、根目录 `*.bat` / `*.ps1`、`tools/preflight.ps1`、`tools/run_tests*`、`docs/` 里的历史报告；也没碰并行智能体正在改的 `battle_screen.gd`、`fx_layer.gd`、`battle.gd`、`ai_brain.gd`、`ai_weights.json` 等。
> 并行情况：开工后工作区里其他智能体持续有改动和新文件（`tools/validate_data.gd` 被别的任务 +29 行、`tools/` 新落盘 7 个在途工具、`docs/` 新报告等），本报告只对自己改动的文件负责（§9 有 `git status` 对照）。

## 0. 结论（先看这里）

- 上一轮留下的 **14 项「待确认」全部拍板**：
  - **实跑验证**：5 个早期自检全部**仍可跑**（`damage_check` 10/10、`fx_enhanced_check` 37/37、`play_smoke` PASS、`ui_reaction_check` 通过且出图、`draw_anim_check` 9/9）；**16 个早期 `*_shot.gd` 全部出图**（共 18 张 PNG，0 个 SCRIPT ERROR / Parse Error / `[FAIL]`）。
  - **删除 4 个文件 + 1 个 `.uid`**（`Remove-Item`，未 stage）：`tools/fx_enhanced_check.gd`（+ `.uid`）、`tools/nation_matrix.sh`、`tools/nation_power.py`、`tools/launch_editor.bat`。
  - **保留并标「老」**：4 个仍有价值的老自检（`damage_check` / `play_smoke` / `ui_reaction_check` / `draw_anim_check`）+ 16 个老截图；`tools/README.md` 行内已加「老 · 实跑通过」标记。
  - **`_m4/` 保留归档**：新增 `tools/_m4/README.md`；给 5 个改数据脚本 + `gates.sh` 各加 1 行 ⚠ 头注释（只加注释，逻辑/数据未动）。
  - **`_gen_menu_scene.gd` 保留**：README 与 `docs/第二十五轮-M6.md` 补「**仅留档**、重跑会覆盖手调布局、重建前先 commit / 备份」；`docs/编辑器模式.md` 原有 ⚠ 已够，未改。
  - **未删任何活工具、未改名**；preflight 的 24 个工具（26 个路径）全部原样在位。
- **`tools/README.md` 更新**（306 → 324 行、35,457 B）：两轮盘点记录、删掉已删行、标「老」、登记并行在途新工具、新增「并行在途新增」小节、§4 命名约定补「重跑会覆盖/改数据的必须在文件头写 ⚠」、§5 拆成 5a（本轮 4 个）/ 5b（上轮 7 个）。
- **验证**：113/113 留下的跟踪内 `.gd` 通过 `--check-only`；42/42 `.py` 字节编译通过；`validate_data.gd` → `PASS`、0 错误 0 警告；活跃面（preflight / run_tests / ui_check / check / 根脚本 / project.godot / ci.yml / src / tests / scenes / tools 源码）对被删 4 个名字 **0 命中**。
- 上一轮的「待确认」已清零；剩余遗留事项见 §8（均非本轮可做/本子任务范围）。

## 1. 开工与收工时的规模（含并行在途新增，口径写清）

| 时点 | 实测文件数 | 说明 |
|---|---:|---|
| 第二十六轮收盘（2026-12-22） | 311 | 114 `.gd` + 114 `.uid` + 42 `.py` + 5 `.ps1` + 7 `.bat` + 4 `.sh` + 2 `.tscn` + 7 `.json` + 7 `.png` + 7 `.import` + 1 `.txt` + 1 `.md`（不含被忽略的 `__pycache__`）。见 `docs/第二十六轮-tools清理.md` §4 |
| 本轮开工（2026-12-23 00:04） | 315 | 上一轮之后、我动手之前，其他智能体已新增 4 个在途工具：`data_fields_audit.py`、`fx_perf_matrix.gd`、`fx_trace_check.gd`、`_gen_workshop_scene.gd`（未 commit） |
| 本轮清理后（跟踪内 + 本轮 `_m4/README.md`） | 307 | 跟踪内 306（113 `.gd` + 113 `.uid` + 41 `.py` + 6 `.bat` + 5 `.ps1` + 3 `.sh` + 2 `.tscn` + 7 `.json` + 7 `.png` + 7 `.import` + 1 `.txt` + 1 `.md`）+ 新增 `tools/_m4/README.md` |
| 本轮收官（2026-12-23 00:20） | 314 | 307 + 并行在途 7 个（6 `.gd` + 1 `.py`：上面 4 个，加上随后落盘的 `_gen_settings_scene.gd`、`_gen_pvp_scene.gd`、`_gen_mechanic_lab_scene.gd`）。此后若还有在途工具落盘，以 `git status --short tools` 为准（README 有约定句） |

- 并行在途新增（不属本清理，**未删未改**，只在 README 登记）：`tools/data_fields_audit.py`（① 数据字段审计）、`tools/fx_perf_matrix.gd`（⑤ 逐特效定量探针）、`tools/fx_trace_check.gd`（⑤ 逐帧轨迹等价对比）、`tools/_gen_workshop_scene.gd` / `_gen_settings_scene.gd` / `_gen_pvp_scene.gd` / `_gen_mechanic_lab_scene.gd`（⑦ 场景生成器留档）。
- 另：`tools/__pycache__/` 出现过并行任务跑 python 产生的 `.pyc`（被 `.gitignore` 忽略，未入库）；不属于归档内容，本轮没去动它。
- 并行任务在本轮期间还改了 `tools/validate_data.gd`（+29 行，不是我改的）；本报告 §6 的 `validate_data PASS` 是在该改动之后（00:18）实跑的。

## 2. 第二轮判定口径（沿用上一轮，只补两点）

1. **先 grep**：被删的 4 个名字在 `tools/`（含 `_m4`）、`docs/`、`README*.md`、`*.bat`、`*.ps1`、`*.sh`、`*.gd`、`*.py`、`*.json`、`*.tscn`、`*.cfg`、`project.godot` 全仓扫描（排除 `.git/`、`.godot/`、`__pycache__/`）。
2. **零活引用 ≠ 可删**，也**实跑通过 ≠ 只能留**：
   - 实跑通过 + 断言/出图 + 仍有独有覆盖（或文档按名引用）→ **留，标「老」**；
   - 实跑通过，但断言已被仍在的活门禁**逐条覆盖**、没有任何独有断言 → 视为重复维护，**删**（`fx_enhanced_check` 是本轮唯一这类）；
   - 一次性数据迁移、自述「别再跑/再跑会叠」且已体现在当前 `data/` → **删**（`nation_power`）；
   - 已被新版取代、且新版的入口仍在 → **删旧**（`nation_matrix.sh`）；
   - 历史环境 workaround、硬编码别处盘符 → **删 + 改活跃文档引用**（`launch_editor.bat`）；
   - 留档/回溯源需要的脚本 → **留 + 加 ⚠ 警示**（`_m4/`、`_gen_*_scene.gd`）。
3. 实跑方式：headless 工具 `& $GODOT --headless --path . --script res://tools/xxx.gd`；需要真渲染的 `& $GODOT --path . --resolution 1280x800 --script res://tools/xxx.gd [-- --out logs/r27_……]`（每个 90s 超时）；`$env:GODOT='C:\Users\LD\Desktop\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe'`。**没有跑** `run_tests.bat` / `preflight.ps1`。

## 3. 上一轮 14 项「待确认」逐项拍板（含实跑证据）

| # | 文件 / 项 | 本轮实测（2026-12-22 深夜 ~ 12-23 凌晨，Godot 4.7.2） | 覆盖 / 判定 | 处置 |
|---|---|---|---|---|
| 1 | `damage_check.gd` | headless，**exit 0 / 14.3s**：`共 10 项检查，失败 0 项` / `CHECKS=10 FAILS=0 EXPECTED=10` / `PASS`。断言含：[2] 超载 5+2=7 且吃掉附着、[3] 护盾 3 被打空 + 溢出 2 打到血、[4] 重甲 2（5 点只吃 3）、[5] 静态免疫 0 伤害且不挂附着、[6] 反击 3 | tests 是多点分散覆盖（`combat_test` / `damage_test` / `elemental_shield_test` / `effect_test` 等）；`tests/` 里 `heavy_armor` 只命中 `tests/effect_test.gd` 的 ability 路径（`heavy_armor_1` / `entrench`），没有与 `[4]` 同口径的整链断言 | **留**；README ② 标「**老** · 实跑 CHECKS=10/10 通过；与 tests 部分重叠」 |
| 2 | `fx_enhanced_check.gd`（+ `.uid`） | headless，**exit 0 / 17.2s**：`CHECKS=37 FAILS=0 EXPECTED=37` / `PASS`（`deploy_nation` 七国、`special_damage` / `combo` / `hq_hit` / `card_draw` 生成节点且 2 秒后归零、未知国 id 不崩、关动画不生成节点且 `play_*` 同步返回 `false`） | **完全被活门禁覆盖**：`fx_leak_check.gd`（124 项：同 7 国 + `special_damage` / `combo` / `hq_hit` / `card_draw` 峰值与归零、连打、预览、强清、清场后再演）+ `tests/ui_fx_test.gd`（关动画契约）。37 项全落在这两处，无独有断言；留着只是更弱的副本 | **删**（含 `.uid`） |
| 3 | `play_smoke.gd` | 真渲染，**exit 0 / 26s**：`PLAY SMOKE PASS`。断言覆盖：点手牌 → 我方单位 0→1、正常模式不是 demo、点自己单位进入 `unit_selected` 且高亮/目标可查、点结束回合进入 `ai_busy` → 5 步内回 `player_turn`、回合数 +1、未结束不弹结算面板、连续多回合 3→5、拖场地牌 → 场地槽 0→1 且离手 | 是「真实点击」端到端冒烟，路径与 `playthrough_check.gd`（主菜单整局）/ `ui_long_play.gd`（preflight，UI 回调 10 回合）/ `drag_check.gd`（preflight）不同。另被 `README-M4-PREVIEW.md`（:100/:119/:264/:342/:660/:928）、`docs/pvp-api.md:690`、`tools/ui_long_play.gd:4` 注释按名提到（保留也就不用改这些文档） | **留**；README ② 标「**老** · 实跑 `PLAY SMOKE PASS`」 |
| 4 | `ui_reaction_check.gd` | 真渲染，**exit 0 / 28s**：`[UI] 点手牌 #6（雷击）→ 点目标 木桩（40 HP，火附着 1U）` / `实际掉血 7（期望 7 = 雷击 5 + 超载 2）→ 通过 ✔`；出图 `logs/ui_reaction_check.png` | 无 CHECKS 计数，但失败会 exit 1；仍是「真人手势点手牌 → 点目标」的端到端取证+出图；被 `README-M4-PREVIEW.md:162` 提到 | **留**；README ② 标「**老** · 实跑通过」 |
| 5 | `draw_anim_check.gd` | 真渲染，**exit 0 / 17.4s**：`CHECKS=9 FAILS=0 EXPECTED=9`。[3] 抽牌瞬间特效节点峰值 26（基线 12）、[4] 抽牌演完残留 0、[5] 结算层已创建、[6] 首帧 alpha=0.23 淡入、[7] scale=0.90 弹入、[8] 淡入完成 alpha=0.99、[9] 非结算态清掉结算层 | 抽牌演出清理由 `fx_leak_check` 部分覆盖，但**结算层的淡入 / 弹入曲线断言**未见同口径替代 | **留**；README ② 标「**老** · 实跑 CHECKS=9/9 通过」 |
| 6 | `nation_matrix.sh` | 读全文：bash 双层循环 21 对，每对起一个 `balance_sim.gd` 进程、`grep "玩家胜率"`、python 拼表；默认每对 60 局 | 单进程版 `nation_matrix3.gd` + 真实牌组/真实总部版 `nation_matrix2.sh` 仍在，矩阵功能不缺；本文件解析方式过时、零活引用 | **删** |
| 7 | `_m4/`（14 `.py` + `gates.sh`） | 复核：只读扫描器 9 个（`leak_check`、`promise_check`、`num_sync`、`desc_sync`、`passive_sum`、`art_stale`、`diff_report`、`report_scan`、`datalib`）；改数据 5 个（`b6_fix`、`b7_decks`、`fix_leaks`、`fix_promise`、`sync_power`）；`gates.sh` 硬编码本机路径 | `docs/M4数据整改交付报告.md` 是溯源依据；脚本本身有保留价值（读它才知道当时改了什么），但改数据脚本重跑会叠改 | **保留归档**；新增 `tools/_m4/README.md`（分类表 + 不要重跑 + 只读扫描器可复跑）；5 个改数据脚本 + `gates.sh` 各在开头加 1 行 ⚠ 注释；`README.md` ⑧ 行同步更新 |
| 8 | `_gen_menu_scene.gd` | 注释：主菜单 `scenes/main_menu.tscn` 生成器（留档 + 可选重建），重跑会覆盖 | 「留档 + 可选重建」不是诊断；删了等于丢掉节点树的唯一生成来源 | **留**；README ⑦ 行改「**仅留档** + 可选重建；重跑会覆盖手调布局；另见 `docs/编辑器模式.md`」；`docs/第二十五轮-M6.md:59` 补「**仅留档**——手改过 `scenes/main_menu.tscn` 后不要再跑，重建前先 commit 或备份当前 `.tscn`」。`docs/编辑器模式.md:130-134` 原有 ⚠「重新运行会覆盖…手调过的布局会丢」已够，未改 |
| 9 | `nation_power.py` | 读 docstring：`【一次性脚本，别在调平衡时反复跑】…跑两次就会叠两次…留在这里是为了让后人知道我当时怎么按国家补的，不是常规工具`；`DELTA` 按 2026-12-06 七国矩阵（蒙德 26% / 须弥 33% / 枫丹 39% vs 璃月 63% / 稻妻 66%）给 3~5 费常见单位 ±1 攻防，改 `data/tables/cards.json` | 一次性调数已执行完、效果已在 cards.json 里；现在七国已拉平到 44%~60%，再跑反而把天平推翻。不是日常工具、也无运行引用 | **删** |
| 10 | 早期截图 9 个：`hover_shot` / `pile_shot` / `pin_shot` / `ui_detail_shot` / `shot_demo_field` / `shot_field_ui` / `ui_drag_shot` / `ui_drag_unit_shot` / `fix_shot` | 真渲染逐个实跑：**9/9 出图**（耗时 19.6s ~ 53.4s；`ui_drag_shot` 出 `logs/drag_mid.png` + `logs/cast_panel.png`，`fix_shot` 出 `logs/fix_verify_board.png` + `logs/fix_verify_hover.png`；`shot_demo_field` 打印 `[SHOT] logs/r27_shot_demo_field.png 1280x800`）；输出无 `SCRIPT ERROR` / `Parse Error` / `[FAIL]` | 仍可跑的手动视觉验收工具 → 不删 | **全留**；README ③ 行内标「**老** · 实跑通过」 |
| 11 | fx 系截图 7 个：`fx_style_shot` / `fx_style_shot2` / `fx_combo_shot` / `fx_nation_shot` / `fx_order_nation_shot` / `mechanic_levels_shot` / `lab_shot` | 真渲染逐个实跑：**7/7 出图**（7.9s ~ 16.3s；`fx_style_shot --group styles`、`mechanic_levels_shot --level damage` 打印 `LEVELSHOT=SAVED:1`）；无报错 | 同上 → 不删 | **全留**；README ③ 行内标「**老** · 实跑通过」 |
| 12 | `launch_editor.bat` | 读全文：纯环境 workaround——把 `LOCALAPPDATA` / `APPDATA` 指到 `G:\constraction\_gduser`，绕开「这台机器 C: 写不了 Godot 用户数据」；`preflight.ps1` / `run_tests.bat` 均不引用 | 硬编码 G: 盘路径，换机即失效；根因已修、长期「仅后备」；被 2 份活跃文档当推荐启动方式提到（`README-M4-PREVIEW.md:59` 写「或者用…编辑器启动脚本」，`docs/implementation-tasks.md:1997` 的核对项）——删掉并顺手改掉这两处引用 | **删**；两处活跃文档改为「直接用 Godot 编辑器打开 `project.godot`（旧 `launch_editor.bat` 已在 tools 清理中删除）」 |
| 13 | preflight 覆盖缺口（非删除项）：`ui_key_check`、`fx_leak_check`、`ai_profile_check`、`hitbox_audit`、`overlap_check`、`pvp_check`、`pvp_lan_check` 等不在 preflight | 本轮没改 `preflight.ps1`（lead 明确不跑它；并行智能体在改 src，不宜引入新门禁项） | 不是清理问题，属覆盖度建议 | **维持遗留**；建议下轮评估把 `ui_key_check`、`fx_leak_check` 接入 preflight（注意耗时） |
| 14 | `src/` 里 4 处陈旧工具名（既有问题） | 本轮复查 `src/`：只剩 **`src/ui/fx_effects.gd:303`** 仍提 `tools/fx_probe_clock2.gd`（该文件不存在）；`player_agent.gd` / `battle_screen.gd` / `hud_panels.gd` 里那 3 处已不见（并行改动所致，不是本轮改的；本轮没碰 `src/`） | 不在本子任务写入范围 | **维持遗留**；请 src 负责人在 `fx_effects.gd:303` 改掉或删掉注释里的工具名 |

## 4. 第二轮删除清单（删除前已写 + 已 grep）

删除方式：`Remove-Item`（不 `git rm`、不 stage、不 commit）。共 **5 个文件 = 10,828 B**（4 个脚本/工具 + 1 个 `.uid`）。

| # | 删除文件 | HEAD 字节 | 判定 | 删除前全仓引用检查结果 | 为什么是死 / 处置 |
|---|---|---:|---|---|---|
| 1 | `tools/fx_enhanced_check.gd` | 5,559 | 被完全覆盖的早期自检 | 仅历史 docs：`docs/第二十六轮-fx_layer拆分.md:78,86`、`docs/第二十六轮-tools清理.md:78,136`、`docs/第二十六轮-重构.md:66,73`、`docs/第十九轮-复核收口报告.md:110`；+ `tools/README.md:126`（我维护）；**0** 活引用 | 实跑 37/37 通过，但 37 项断言全被 `fx_leak_check.gd`（124 项）+ `tests/ui_fx_test.gd` 覆盖（§3 #2）→ 删 |
| 2 | `tools/fx_enhanced_check.gd.uid` | 21 | 配套 `.uid` | 无（仅指向已删 `.gd`） | 随 `.gd` 一并删 |
| 3 | `tools/nation_matrix.sh` | 1,548 | 旧版矩阵脚本 | 仅历史 docs：`docs/第二十六轮-tools清理.md:25,79,140`、`docs/第二十六轮-重构.md:73`；+ `tools/README.md:216`；**0** 活引用 | 被 `nation_matrix3.gd` + `nation_matrix2.sh` 取代（§3 #6）→ 删 |
| 4 | `tools/nation_power.py` | 1,931 | 已执行完的一次性调数脚本 | 仅历史 docs：`docs/第二十六轮-tools清理.md:72,119,143`、`docs/第二十六轮-重构.md:73`；+ `tools/README.md:205`；**0** 活引用 | docstring 自述一次性、再跑会叠改且会推翻已拉平的七国（§3 #9）→ 删 |
| 5 | `tools/launch_editor.bat` | 1,769 | 历史环境 workaround 启动器 | 2 处活跃文档：`README-M4-PREVIEW.md:59`、`docs/implementation-tasks.md:1997`（**已同步改**）；历史 docs：`docs/第二十六轮-tools清理.md:24,80,122,146`、`docs/第二十六轮-重构.md:73`；+ `tools/README.md:252`；**0** 脚本引用 | 硬编码 `G:\constraction\_gduser`，根因已修仅后备（§3 #12）→ 删，并改 2 处活跃引用 |

- 扫描面：`tools/`（递归）内的 `.gd/.py/.ps1/.bat/.sh/.json/.md/.cfg` + `docs/` 全部 `.md` + 根 `*.md`/`*.bat`/`*.ps1` + `src/`、`tests/`、`scenes/` 的 `.gd/.tscn` + `project.godot` + `.github/workflows/ci.yml`（排除 `.git/`、`.godot/`、`__pycache__/`）。
- 删除后复扫（活跃面）：`preflight.ps1`、`ui_check.ps1`、`check.ps1`、`check.bat`、`preflight.bat`、`run_tests.bat`、根 `*.bat` / `*.ps1`、`project.godot`、`.github/workflows/ci.yml`、`src/**`、`tests/**`、`scenes/**`、`tools/**` 源码 → 被删 4 个名字 **0 命中**（`{}`）。
- 仍保留的被删名字只出现在：① 历史报告（`docs/第二十六轮-*.md`、`docs/第十九轮-复核收口报告.md`，属历史记录、按惯例不回改）；② `tools/README.md` §5 已删清单；③ 上面 2 处已明示「已在 tools 清理中删除」的文档句。
- 找回方式：`git checkout e844689 -- tools/fx_enhanced_check.gd tools/fx_enhanced_check.gd.uid tools/nation_matrix.sh tools/nation_power.py tools/launch_editor.bat`。

## 5. 保留 / 新增 / 修改清单（本轮动到的 `tools/` 文件）

| 动作 | 文件 | 说明 |
|---|---|---|
| 新增 | `tools/_m4/README.md` | M4 整改归档的说明：只读扫描器 9（可复跑）/ 一次性修复 5（**不要重跑**）/ `gates.sh`（归档、硬编码本机路径）；并指向 `docs/M4数据整改交付报告.md` |
| 只加 1 行 ⚠ 注释 | `tools/_m4/b6_fix.py`、`b7_decks.py`、`fix_leaks.py`、`fix_promise.py`、`sync_power.py`、`gates.sh` | 文件头加「一次性已执行、不要再跑 / --write 会重写 / 硬编码本机路径」警示；逻辑、数值、字符串一字未改（`git diff` 每个文件 +1 行）。`b7_decks.py` 原文说明「可重复执行（默认 dry-run）」所以措辞只警示 `--write` |
| 重写更新 | `tools/README.md` | 306 → 324 行、28,804 B → 35,457 B。见 §6 |
| 未动 | 其余全部 `tools/` 文件（含 `preflight.ps1`、`run_tests.bat` 不在 tools、`check.ps1`、`ui_check.ps1`、各 `.bat`/`.ps1`/`.sh`、`.tscn`、`_gcg/`、`_kards/`、`elem_src/`、`godot_path.txt`） | 活工具名字/路径/内容原样；`validate_data.gd` 的 +29 行是并行任务的改动，不是本轮 |

`tools/` 之外只改了 3 处（都是文件名引用/留档说明，其它内容未动）：

| 文件 | 行 | 改动 |
|---|---|---|
| `README-M4-PREVIEW.md` | :59 | 「或者用 `run_tests.bat` 旁边的编辑器启动脚本 `tools/launch_editor.bat`。」→「或者直接用 Godot 编辑器打开 `project.godot`（旧的 `tools/launch_editor.bat` 历史 workaround 已在 tools 清理中删除）。」 |
| `docs/implementation-tasks.md` | :1997 | 核对项里「`launch_editor.bat` / 直接跑 godot 的路径都对」→「直接跑 godot 的路径都对（原文的 `launch_editor.bat` 已在 tools 清理中删除）」 |
| `docs/第二十五轮-M6.md` | :59 | 在「`tools/_gen_menu_scene.gd` 留档（重跑会覆盖 tscn）」后补「**仅留档**——手改过 `scenes/main_menu.tscn` 后不要再跑，重建前先 commit 或备份当前 .tscn」 |

## 6. `tools/README.md` 更新后的结构

```
tools/README.md（324 行 / 35,457 B）
├─ 头部：两轮盘点记录指针 + 当前规模（跟踪内 306 + 本轮 _m4/README.md；并行在途新增另列、以 git status 为准）
├─ 0. 先看这里的纪律（先 grep；preflight 24 工具红线；不重命名活工具；编码）
├─ 1. 怎么跑（$env:GODOT 模板；headless / 真渲染 / 场景工具 / python / bash / check-only / run_tests）
├─ 2. 验收入口（run_tests.bat、preflight.ps1/.bat、check.ps1/.bat、ui_check.ps1、ui_smoke.bat；preflight 点名的 24 个工具）
├─ 3. 分类目录
│   ├─ ⓪ 被依赖的库 / 基座（card_lib、maker_schema、mechanic_levels、player_port、perf_probe_screen）
│   ├─ ① 数据校验 / 审计（… + 并行在途 `data_fields_audit.py`）
│   ├─ ② 测试与自检（preflight 正式 16 个 + 手动回归；本轮删 `fx_enhanced_check` 行；`damage_check`/`draw_anim_check`/`ui_reaction_check`/`play_smoke` 标「老 · 实跑」）
│   ├─ ③ 截图 / 视觉验收（16 个老 `*_shot.gd` 行内标「老 · 实跑通过」+ 表后一段实跑记录：16/16 出 18 张图、哪些未跑）
│   ├─ ④ 数据生成与迁移（删 `nation_power.py` 行；`apply_nation_decks`/`rebalance_units` 标注「已执行，留档」）
│   ├─ ⑤ AI / 平衡 / 性能模拟（删 `nation_matrix.sh` 行；+ 并行在途 `fx_perf_matrix.gd`、`fx_trace_check.gd`）
│   ├─ ⑥ 牌面 / 美术 / 音频管线（未变）
│   ├─ ⑦ 工具 / 编辑器 / 启动器（删 `launch_editor.bat` 行；`_gen_menu_scene.gd` 改「仅留档」；+ 并行在途 `_gen_workshop_scene.gd` / `_gen_settings_scene.gd` / `_gen_pvp_scene.gd` / `_gen_mechanic_lab_scene.gd`；`_m4/gates.sh` 备注硬编码路径）
│   ├─ ⑧ 手工调试 / 归档资产（`_m4/` 行加「先读 `_m4/README.md`」「文件头已加 ⚠」）
│   └─ 「并行在途新增」小节：7 个在途文件（6 `.gd` + 1 `.py`）按落盘时点登记，注明暂无 `.uid`、以 `git status` 为准
├─ 4. 新增工具的命名约定（`*_check` / `*_audit` / `*_probe` / `*_shot|*_capture` / `*_sim` / `gen_*` / `fetch_*` / `_*` / `_m4/` / `*.sh` / `*.ps1|*.bat`）
│     本轮改：`_*` 行补「场景生成器 / 归档」「重跑会覆盖手调 .tscn 或改 data/ 的，文件头必须写 ⚠ 警示」
└─ 5. 已删清单（两轮合计，找回命令 `git checkout e844689 -- tools/<名>`）
       ├─ 5a 第二十七轮（本轮）：4 个文件 + 1 `.uid`（即 §4 这张表）
       └─ 5b 第二十六轮：7 个一次性诊断（上一轮的报告表原样保留）
```

- 覆盖校验（脚本比对）：`tools/` 下现存全部 `*.gd / *.py / *.ps1 / *.bat / *.sh / *.tscn` 共 **177 个文件名全部在 README 中出现**（`_m4` 的 14 个 py 以裸文件名列出；`.uid`/`.import` 不算）。反向：README 里被反引号提到的工具文件名，除已删清单里的名字、`src` 的 `battle_screen.gd`、以及在途未落盘的 `fx_trace_diff.py` 外，都能在磁盘上找到（`_m4` 的 9 个扫描器/修复脚本在 `tools/_m4/` 下）。
- 本轮 README 里已经没有 `⚠待确认` 字样；旧「标 ⚠待确认 的见…」那句被替换为「标 **老** 的…」的释义。

## 7. 验证记录

> 按 lead 要求**没有跑** `run_tests.bat` / `preflight.ps1`（要 5 分钟且会与并行智能体打架）。以下全部为本轮实跑/脚本实测。

| 验证 | 方法 | 结果 |
|---|---|---|
| 被删名字的活跃面引用 | Python 扫 preflight/ui_check/check/check.bat/preflight.bat/run_tests.bat/根 *.bat、*.ps1/project.godot/ci.yml/src/tests/scenes/tools 源码等 | **0 命中**（`{}`）；只剩历史 docs + README 已删清单 + 2 处已明示「已删除」的句子 |
| preflight 引用的工具仍在 | 正则提取 `tools/preflight.ps1` 里出现的 `tools/…​.gd|.tscn|.bat|.ps1` 路径 | **26/26 存在**：24 个工具（`balance_sim` `cast_check` `center_check` `check_font` `deck_builder.gd/.tscn` `drag_check` `field_check` `fuzz_check` `fx_smoke` `keyword_check` `nation_check` `order_audit` `skill_check` `target_check` `test_card_lib` `test_card_view` `tile_check` `ui_long_play` `ui_order_check` `ui_unit_play_check` `unit_audit` `unit_maker.tscn` `validate_data`）+ 它自己 `preflight.ps1` / `preflight.bat`；`missing: []` |
| `run_tests.bat` / `ui_check.ps1` / `check.ps1` 的引用 | 同上正则 | `run_tests.bat → tools\preflight.ps1` ✔；`ui_check.ps1 → tools/check_font.gd` ✔；`check.ps1 → tools/validate_data.gd / tools\check.bat / tools\check.ps1` ✔（全部存在） |
| 每个留下的 `.gd` 语法 | 对 `git ls-files tools` 的 `.gd` 逐个 `& $env:GODOT --headless --path . --check-only -s res://tools/<名>.gd`（结果写 `%TEMP%\tools_checkonly_r27.txt`） | **113/113 通过（exit 0）**。循环里唯一 `FAIL` 是 `res://tools/fx_enhanced_check.gd`（`Attempt to open script … file not found`）——那是已删文件仍在 git index 里的路径，不是留下的工具。在途新 `.gd` 属于并行任务、未纳入这次 check-only（本轮没改它们） |
| 每个留下的 `.py` 语法 | 按字节 `compile()` 全部 41 个跟踪内 `.py` + 在途 `data_fields_audit.py` | **42/42 通过、0 SyntaxError**（含本轮加了 ⚠ 注释的 4 个 `.py`） |
| `gen_demo_gif.py` 的 BOM 备注 | 用 `ast.parse(str)` 读会报 `invalid non-printable character U+FEFF`（文件头 UTF-8 BOM）；按字节 `compile()` 通过 | CPython 对带 BOM 的源文件本就正常处理 → **不是坏工具**，本轮未改该文件（仅记录） |
| 数据校验 | `& $env:GODOT --headless --path . --script res://tools/validate_data.gd`（00:18） | `共 0 条错误、0 条警告 —— 数据合法` / `PASS` / exit 0 |
| 5 个老自检实跑 | §3 #1~#5 | `damage_check` 10/10 PASS；`fx_enhanced_check` 37/37 PASS（已删）；`play_smoke` `PLAY SMOKE PASS`；`ui_reaction_check` exit 0 + 通过 + 出图；`draw_anim_check` 9/9 PASS |
| 16 个老截图实跑 | 16 个脚本逐个真渲染（90s 超时/个）；结果记 `%TEMP%\tools_shots_r27.txt`；逐个核对输出 PNG 存在；扫 `%TEMP%\r27_*.err` 里 `SCRIPT ERROR|Parse Error|[FAIL]` | **16/16 出图**（18 张：`ui_drag_shot` 2 张、`fix_shot` 2 张）；`err` 扫描 0 命中；耗时 7.9s ~ 53.4s。产物在 `logs/`（被 `.gitignore` 忽略） |
| `.sh` 语法 | 本机没有可用 bash（`bash -n` 对**未改过**的 `nation_duel.sh` 等同样 exit 1 且输出乱码） | `_m4/gates.sh` 仅加了 1 行 `#` 注释，未做 bash 语法验证；脚本本体未改 |
| README 覆盖 | 脚本比对（见 §6 最后一段） | 177/177 文件名全在 README |
| 工作区状态 | `git status --short -- tools`（最终 00:20） | 本轮 `D`：`fx_enhanced_check.gd`、`fx_enhanced_check.gd.uid`、`nation_matrix.sh`、`nation_power.py`、`launch_editor.bat`；本轮 `M`：`tools/README.md` + 6 个 `_m4` 文件；本轮 `??`：`tools/_m4/README.md`；并行 `M`：`tools/validate_data.gd`（别人）；并行 `??`：7 个在途工具。**没有 stage / commit / push** |

## 8. 遗留 / 待确认（本轮之后，无「未动」的待确认项）

| # | 事项 | 现状 / 建议 | 归属 |
|---|---|---|---|
| 1 | preflight 覆盖缺口（上一轮 #13） | `ui_key_check`、`fx_leak_check`、`ai_profile_check`、`hitbox_audit`、`overlap_check`、`pvp_check`、`pvp_lan_check` 等不在 preflight；本轮未改 `preflight.ps1`。建议下轮先试挂 `ui_key_check`、`fx_leak_check` 并计时 | 门禁负责人 / lead |
| 2 | `src/ui/fx_effects.gd:303` 注释仍提 `tools/fx_probe_clock2.gd`（文件不存在） | 上一轮 4 处陈旧注释中最后 1 处；`src/` 不在本子任务写入范围。改成现存工具名或删掉工具名即可 | src 负责人 |
| 3 | 并行在途新增的 7 个工具（`data_fields_audit.py`、`fx_perf_matrix.gd`、`fx_trace_check.gd`、`_gen_workshop_scene.gd`、`_gen_settings_scene.gd`、`_gen_pvp_scene.gd`、`_gen_mechanic_lab_scene.gd`） | 不属本清理；README 已按落盘时点登记，但**没有逐个实测/验收**（归各自任务）。若其后还有新工具落盘，README 的列表可能滞后，以 `git status --short tools` 为准 | 各自任务 |
| 4 | `fx_trace_diff.py` 尚未落盘 | `fx_trace_check.gd` 头注释里提到的对比脚本；截至 00:13 在 `tools/` 中不存在，README ⑤ 已注明 | 该工具负责任务 |
| 5 | 4 个在途 `_gen_*_scene.gd` 尚未有 `.uid` | 未 commit、未 `--import`，属正常；以各自任务交付为准 | 各自任务 |
| 6 | 4 个新场景生成器（workshop / settings / pvp / mechanic_lab）重跑会覆盖手调 `.tscn` | 文件头已自带「重新运行会覆盖…」警示；README ⑦ 统一标「仅留档 · 重跑会覆盖手调布局」。后续若场景已在编辑器手调定稿，是否继续保留留档生成器可再议 | 各场景任务 / lead |
| 7 | 16 个老截图 + 4 个老自检以后还留着吗 | 目前都实跑可用、已标「老」；若后续有人想瘦身，可按 §3 的覆盖证据逐个再评估（如 `play_smoke` 需先改 3 处文档引用再删） | lead 决定 |
| 8 | 本轮实跑产物 | `logs/r27_*.png`、`logs/drag_mid.png`、`logs/cast_panel.png`、`logs/drag_unit.png`、`logs/fix_verify_board.png`、`logs/fix_verify_hover.png`、`logs/detail_panel.png`、`logs/shot_field_ui.png`、`logs/r27_r19_atk_nation.png`、`logs/r27_level_damage.png`、`logs/r27_lab.png`、`logs/ui_reaction_check.png` 留作人工查看（`logs/` 被 `.gitignore` 忽略，不入库）；临时 runner/日志在 `%TEMP%\r27_*`、`%TEMP%\run_r27_shots.ps1`、`%TEMP%\tools_checkonly_r27.txt` | 不产物入库 |

## 9. 备注

- 未改 `tools/preflight.ps1`、`tools/ui_check.ps1`、`tools/check.ps1`、任何 `*.bat`/`*.ps1`，未跑它们。
- 未改 `src/`、`tests/`、`data/`、根目录脚本；未 commit / push / stage。
- 本轮在 `tools/` 内改动的 9 个跟踪文件 + 新增 1 个 README、删除 5 个文件，`git diff --stat -- tools/README.md tools/_m4 README-M4-PREVIEW.md docs/implementation-tasks.md docs/第二十五轮-M6.md` 为 `10 files changed, 64 insertions(+), 40 deletions(-)`（不含 5 个删除与新增的 `_m4/README.md` / 本报告）。
- 工作区里其它 `M`/`??`（`src/*`、`tests/*`、`docs/第二十七轮-kind注册表.md`、`docs/snapshot-schema.md`、`docs/_fxperf_trace_*.json`、`tools/validate_data.gd` 等）都是并行智能体的，与本清理无关；提交时请按文件分开挑。
