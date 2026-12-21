# 第二十六轮 · tools/ 清理报告

> 执行：子智能体 `tools-cleanup`（仓库卫生工程师）
> 仓库：`C:\Users\LD\Desktop\资料\whk\test\M4-preview`，基线 HEAD `e844689`（未 commit / 未 push / 未 stage）
> 允许写入范围：`tools/` 与本文档；`src/`、`tests/`、`data/`、既有 docs、根目录脚本一律未改。
> 开工时工作区已有别的智能体的改动（`src/core/ai_brain.gd`、`data/tables/ai_weights.json`、`tests/ai_weights_test.gd` 等），本清理全程未触碰。

## 0. 结论

- 盘点 `tools/` 全部 335 个文件（其中 10 个 `.pyc` 是被 `.gitignore` 忽略的 `__pycache__` 缓存）。
- **删除 7 个一次性诊断脚本 + 7 个配套 `.uid`**，并顺手清掉 2 个被忽略的 `__pycache__` 目录（10 个 `.pyc`）。
- **没有删任何活工具**：preflight / run_tests / ui_check / check.ps1 / 测试 / `src` 引用到的工具全部原样保留，名字、路径、内容都没动。
- 重写 `tools/README.md`（旧版 42KB，停留在 11-27 的 M4 阶段，与本轮实际盘点不符）。
- 删除前后的数量、每个文件的判定依据、引用检查结果见下。

## 1. 清理前基线（清理动作之前实测）

| 扩展名 | 数量 | 说明 |
|---|---:|---|
| `.gd` | 121 | 顶层（无子目录里的 .gd） |
| `.uid` | 121 | 与 .gd 一一对应 |
| `.py` | 42 | 顶层 28 + `_m4/` 14 |
| `.ps1` | 5 | `preflight.ps1` / `check.ps1` / `ui_check.ps1` / `setup_git.ps1` / `ai_order_report.ps1` |
| `.bat` | 7 | `check` / `preflight` / `ui_smoke` / `deck_builder` / `unit_maker` / `launch_editor` / `setup_git` |
| `.sh` | 4 | `nation_duel.sh` / `nation_matrix.sh` / `nation_matrix2.sh` / `_m4/gates.sh` |
| `.tscn` | 2 | `deck_builder.tscn` / `unit_maker.tscn` |
| `.json` | 7 | `_gcg/` 6 个抓取产物 + `_kards/official_cards.json` |
| `.png` + `.import` | 7 + 7 | `elem_src/` 七元素源图标 |
| `.txt` | 1 | `godot_path.txt` |
| `.md` | 1 | `README.md`（旧） |
| `.pyc` | 10 | `.gitignore` 忽略的 `__pycache__`（未入库，属本地缓存） |
| **合计** | **335** | 其中入库文件 325（335 − 10 个未跟踪的 .pyc） |

## 2. 判定方法与引用检查口径

1. **全仓逐文件引用扫描**：对 `tools/` 下每个 `.gd/.py/.ps1/.bat/.sh/.md/.txt/.json/.tscn` 文件名（含同名 stem，防止 `import auto_cost` 这种不带扩展名的引用漏掉），在仓库内 4,598 个文本文件里做全词匹配。扫描面覆盖 `tools/` 内互相引用、`docs/`（含历史报告与 `AGENT-MEMORY.md`）、`logs/`、根目录 `*.bat/*.ps1`、`run_tests.bat`、`project.godot`、`scenes/*.tscn`、`.github/workflows/ci.yml`、`tests/`、`src/`。
2. **「活引用」单独提取**，作为不可动的红线：
   - `tools/preflight.ps1`（逐行读，提取出它调用的全部工具路径）
   - 根 `run_tests.bat`（PART 1 自动发现 `tests/*_test.gd`，PART 2 调 `tools/preflight.ps1`）
   - `tools/ui_check.ps1`、`tools/check.ps1`、各 `*.bat/*.ps1/*.sh` 的互相引用
   - `tests/`、`src/`、`project.godot`、`.github/workflows/ci.yml` 里出现的 tools 路径
   - **Python import 图**：`gen_cards.py → gen_auto / gen_characters / gen_fields / gen_hqs / gen_orders / order_value`；`gen_auto.py / gen_fields.py → auto_cost`；`gen_mini_art.py → gen_card_art`；`_m4/* → datalib` 等（`import` 不带 `.py`，必须按模块名扫）。
3. **零活引用 ≠ 可删**：零活引用时再判断它是「一次性诊断」还是「只能手动跑的活工具 / 数据生成器 / 归档」。判据：
   - 名称或注释明确是临时/调试/探针（`debug_*`、`*_probe`、`_*`），且只有 `print` 诊断、没有断言/截图产物，或功能已被另一个仍在的检查脚本完全覆盖 → 可删；
   - 有断言（`CHECKS=… FAILS=… EXPECTED=…` / `[PASS]`）→ 回归/验收工具，**留**；
   - 截图/视觉类（`*_shot.gd`、`*_capture`、需要真渲染）→ 手动视觉验收工具，**留**；
   - 数据生成器、模拟器、审计器、迁移脚本（`gen_*.py`、`balance_sim.gd`、`*_audit.gd`、`_m4/` 等）→ **留**；
   - 拿不准 → **留**，写进本报告 §6「待确认」。

## 3. 删除清单（删除动作之前先写入本节）

共 7 个 `.gd`（合计 20,390 字节）+ 其 7 个 `.gd.uid`。**没有一个是 preflight / run_tests / ui_check / 活测试 / src 引用的。**

| # | 删除文件（连同 `.uid`） | 字节 | 判定 | 全仓引用检查结果（删除前） | 依据 / 为什么是死 |
|---|---|---:|---|---|---|
| 1 | `tools/debug_deploy_drag.gd` | 2,580 | 一次性调试 | 全仓 0 处（连 docs/logs 都没有） | 「手牌拖出去落不了地」调试期写的逐步 print 脚本：等能量 → 打 idx/center → 手工拆 `_press/_move/_release`。无断言、无输出文件；对应的真实输入回归已由 `dragdrop_check.gd`、`real_input_check.gd`、`drag_check.gd`（preflight）覆盖。第二十一轮收尾报告 §残留 第 9 项明确点名「`tools/debug_*.gd` 4 个一次性脚本」未清。 |
| 2 | `tools/debug_drag_valid.gd` | 2,125 | 一次性调试 | 全仓 0 处 | 同上问题的追查脚本：打印 `pick_at` / `line_is_full` / `_drag_kind` / `_drag_card`，定位松手时 `_drag_valid` 为何判非法。无断言。已被 `drag_check.gd`（preflight）、`dragdrop_check.gd`、`real_input_check.gd` 等拖拽检查取代。 |
| 3 | `tools/debug_hq_skill.gd` | 2,541 | 一次性调试 | 仅 `docs/第二十轮-鼠标操作与特效性能.md:214`（当轮「排障工具」记录，非可执行引用） | 专测「右键拖总部放 `hq_mondstadt`」失败的手工调试脚本，中途直接 `port.battle.set("energy", 5)` 摆状态。无断言。右键技能链路现在由 `style_btn_probe.gd`（CHECKS=36）与 `hq_skill_reach_check.gd`、`nation_check.gd`（preflight）覆盖。 |
| 4 | `tools/debug_play_trace.gd` | 4,221 | 一次性调试 | 仅 `docs/第二十轮-鼠标操作与特效性能.md:213`（同上，历史排障记录） | 逐 phase 打日志的「到底卡在哪一步」追踪器（诊断「我部署出去的单位去哪了」/ `ok=false` 卡死）。纯 print，无断言。AI 打整局的回归现由 `ai_plays_via_port.gd`（12 项）与 `play_like_human.gd`（14 项）等带断言脚本承担。 |
| 5 | `tools/align_probe.gd` | 3,728 | 一次性诊断探针（一次性截图） | 仅 `docs/AGENT-MEMORY.md:262,265`、`docs/第十九轮-复核收口报告.md:21,40,129`（第十九轮历史报告） | 第十九轮为「单位是否落在阵线底带」临时写的叠线诊断图脚本（输出 `logs/align_probe.png` 交 vision）。**仍在的工具**：`align_audit.gd`（打印底带/命中区/单位牌真实矩形 + 与背景桌布对照）、`align_shot.gd`（摆场截图）、`rule_overlay.py`（截图叠标尺），三者已覆盖同等能力。 |
| 6 | `tools/fx_leak_probe.gd` | 1,678 | 一次性诊断探针 | 全仓 0 处（仅自身） | 第十九轮为验证 `_end_stage()`「延迟 2.2s 释放舞台」临时写的探针：放 10 次 `order_fx` → 等 5s → 数子节点 print PASS/FAIL。**被 `fx_leak_check.gd` 完全覆盖**：后者 124 项断言（57 个演出 × peak>base + 归零、连打、预览、强制清场、清场后再演），是仍在的正式泄漏门禁。 |
| 7 | `tools/right_col_probe.gd` | 3,517 | 一次性几何诊断探针 | 文件名 0 处；裸名 `right_col_probe` 仅见于 `docs/AGENT-MEMORY.md:245`、`docs/第十九轮-复核收口报告.md:65`（历史报告里的「实测 overlaps = 0」） | 第十九轮 P2-1「展示窗压住提示行」时临时写的右栏矩形两两判交 print 脚本（无断言，恒 `quit(0)`）。**仍在的工具**：`cast_check.gd` 的 `[6b]`（展示窗不与右栏其它控件重叠，真实 `Rect2.intersects` 断言）+ `[6c]`（展示窗下沿 y≤548），并且 `cast_check.gd` 是 preflight 的正式检查项。 |

> 删除方式：`Remove-Item`（不 `git rm`、不 stage、不 commit）。删除的 7 个 `.gd` 对应的 7 个同名 `.gd.uid` 一并删除。
> 另外删除（非入库、纯缓存，`.gitignore` 第 20 行 `__pycache__/`）：`tools/__pycache__/`（8 个 .pyc）与 `tools/_m4/__pycache__/`（2 个 .pyc）——实际清单见 §7。

**未删的零引用文件（重点说明）**

| 文件 | 为什么留 |
|---|---|
| `align_shot.gd`、`fx_shot.gd`、`hover_shot.gd`、`pile_shot.gd`、`pin_shot.gd`、`fix_shot.gd`、`hud_shot.gd`、`showcase_shot.gd`、`shot_demo_field.gd`、`shot_field_ui.gd`、`shot_elem_auras.gd`、`tutorial_shot.gd`、`verify_shot.gd`、`ui_detail_shot.gd`、`ui_drag_shot.gd`、`ui_drag_unit_shot.gd`、`overlap_shot.gd`、`fx_combo_shot.gd`、`fx_nation_shot.gd`、`fx_order_nation_shot.gd`、`fx_style_shot.gd`、`fx_style_shot2.gd`、`mechanic_levels_shot.gd`、`lab_shot.gd`、`anim_capture.gd` | 手动视觉验收工具（`*_shot.gd` 口径）；零活引用，但随改随用。`fx_shot.gd` 还被 `anim_capture.gd`、`fx_smoke.gd` 以注释/命令形式提到。 |
| `gen_*.py`（14 个）、`classify_nation.py`、`apply_nation_decks.py`、`rebalance_units.py`、`recrop_art.py`、`reprice_orders.py`、`nation_power.py`、`auto_cost.py`、`order_value.py`、`card_value.py`、`hq_power_report.py`、`fx_asset_manifest.py`、`fetch_art_by_name.py`、`fetch_missing_art.py`、`gen_demo_gif.py` | 数据生成 / 迁移 / 估价流水线的活工具；其中 `auto_cost`、`order_value`、`gen_*` 被 Python `import` 链直接依赖。 |
| `balance_sim.gd`、`deck_matrix.gd`、`nation_isolate.gd`、`nation_matrix3.gd`、`nation_matrix2.sh`、`nation_duel.sh`、`nation_pace_probe.gd`、`fx_perf_probe.gd`、`perf_check.gd`、`hq_power_report.py`、`card_value.py`、`ai_profile_check.gd` | AI / 平衡 / 性能的手动分析工具（多数自带 CHECKS）；`balance_sim.gd` 是 preflight [5] 的正式调用对象。 |
| `ai_fx_probe.gd`（有 8 项断言）、`ai_plays_via_port.gd`（12 项）、`play_like_human.gd`（14 项）、`style_btn_probe.gd`（36 项）、`stack_probe.gd`（带 checks）、`fx_perf_probe.gd`（12 项）、`nation_pace_probe.gd` | 名字带 `probe`，但**自带 `CHECKS/FAILS/EXPECTED` 或 `ok/FAIL` 断言**，是验收/回归脚本而不是一次性诊断 → 留。 |
| `player_port.gd`、`card_lib.gd`、`maker_schema.gd`、`perf_probe_screen.gd`、`mechanic_levels.gd` | 被其他脚本/`src`/`tests` 依赖的库（`player_port.gd` 还被 `play_like_human.gd` 等加载；`mechanic_levels.gd` 被 `src/ui/mechanic_lab.gd` + `tests/mechanic_lab_test.gd` 引用）。 |
| `_gen_menu_scene.gd` | `_` 前缀但注释写明「主菜单 .tscn 生成器（留档 + 可选重建工具）」，docs/第二十五轮-M6 与 docs/编辑器模式.md 有记录；不是一次性诊断 → 留，见 §6 待确认。 |
| `_m4/`（14 个 .py + gates.sh）、`_gcg/` 6 个 json、`_kards/official_cards.json`、`elem_src/` 7 png + 7 import、`godot_path.txt` | `docs/M4数据整改交付报告.md` 明确引用 `_m4/` 的只读扫描器；`_gcg/_kards` 是 `gen_auto.py / gen_fields.py / gen_cards.py / classify_nation.py / reprice_orders.py` 的输入数据；`elem_src` 是 `gen_element_icons.py` 的源图；`godot_path.txt` 被根 `play_game.bat` 读取。 |
| `damage_check.gd`、`fx_enhanced_check.gd`、`play_smoke.gd`、`ui_reaction_check.gd`、`draw_anim_check.gd` | 早期（12-03~12-06、12-12）写的自检，零活引用但**有断言**，可能已被 `tests/` 或更晚的检查覆盖 —— 按「拿不准就留」保留，列入 §6 待确认。 |
| `nation_matrix.sh` | 12-06 的旧版七国矩阵 shell（每个对局起一个 Godot 进程），后来被单进程版 `nation_matrix3.gd` + `nation_matrix2.sh` 取代；零引用但属平衡分析脚本 → 留，列入 §6 待确认。 |
| `launch_editor.bat` | 旧 README 说「根因已修，仅后备」；仍被 `README-M4-PREVIEW.md`、`docs/implementation-tasks.md` 提到，是历史 workaround 留存 → 留，列入 §6 待确认。 |

## 4. 清理后数量（清理动作之后实测）

| 扩展名 | 清理前 | 清理后 | 变化 |
|---|---:|---:|---:|
| `.gd` | 121 | **114** | −7 |
| `.uid` | 121 | **114** | −7（与 .gd 仍一一对应） |
| `.py` | 42 | **42** | 0（顶层 28 + `_m4/` 14） |
| `.pyc`（未入库缓存） | 10 | **0** | −10（`__pycache__` 目录已删） |
| `.ps1` | 5 | 5 | 0 |
| `.bat` | 7 | 7 | 0 |
| `.sh` | 4 | 4 | 0 |
| `.tscn` | 2 | 2 | 0 |
| `.json` | 7 | 7 | 0（`_gcg/` 6 + `_kards/` 1） |
| `.png`（+ `.import`） | 7（+7） | 7（+7） | 0（`elem_src/`） |
| `.txt` | 1 | 1 | 0（`godot_path.txt`） |
| `.md` | 1 | 1 | 0（README 重写，42,833 B → 28,804 B / 306 行） |
| **目录内文件合计** | **335** | **311** | **−24** |
| 其中入库文件（不含未跟踪的 10 个 .pyc） | 325 | 311 | −14（7 个 .gd + 7 个 .uid） |

- 删除的入库字节：**20,527 B**（7 个 `.gd` 20,390 B + 7 个 `.uid` 137 B）。
- 删除后 `tools/` 目录体积 **3,385,673 B**（约 3.23 MB；大头是 `_gcg/` 与 `_kards/` 原始数据）。
- `git status --short -- tools` 应只见 14 个 `D ` 与 `?? tools/README.md` 的修改（未 stage）；其他智能体在 `src/`、`tests/`、`data/` 的改动与本清理无关。

## 5. `tools/README.md` 新目录结构

旧 README（42,833 B，2026-11-27）停留在 M4 阶段：写的是 12 项 preflight、`tests/pending` 未清、「计划中的工具」，与现状（46 个测试、preflight 已 24 个工具、大量 M5/M6 新工具）完全不符。**整篇重写**为 28,804 B / 306 行的现行目录（不改任何工具名）：

```
tools/README.md
├─ 0. 先看这里的纪律（红线工具、不重命名、编码、先 grep 引用）
├─ 1. 怎么跑（$env:GODOT 模板；headless / 真渲染 / 场景工具 / python / bash / check-only / run_tests）
├─ 2. 验收入口（run_tests.bat / preflight / check / ui_check / ui_smoke；preflight 的 24 个工具点名）
├─ 3. 分类目录
│   ├─ ⓪ 被依赖的库 / 基座（5：card_lib、maker_schema、mechanic_levels、player_port、perf_probe_screen）
│   ├─ ① 数据校验 / 审计（validate_data、lore_check、order_audit、unit_audit、hitbox_audit、ui_key_check、reaction_tier_check、verdict_check、hq_skill_reach_check、skill_reach_check、p0_data_check、p0_cards_check、check_ai_agent_path、fx_asset_check）
│   ├─ ② 测试与自检（17 个 preflight headless 项 + 38 个行为/界面回归，共 55 行；标出哪些需要真渲染）
│   ├─ ③ 截图 / 视觉验收（29 行：*_shot / *_capture / 截图类 + align_audit + rule_overlay.py）
│   ├─ ④ 数据生成与迁移（gen_*.py 8 个、auto_cost / order_value、add_unit_card.gd、apply_nation_decks、classify_nation、rebalance_units、reprice_orders、nation_power）
│   ├─ ⑤ AI / 平衡 / 性能模拟（balance_sim、ai_profile_check、deck_matrix、nation_matrix3/2.sh/duel.sh、nation_isolate、nation_pace_probe、hq_power_report.py、card_value.py、perf_check、fx_perf_probe）
│   ├─ ⑥ 牌面 / 美术 / 音频管线（gen_card_art、gen_mini_art、gen_element_icons、gen_kw_icons、gen_sfx、gen_demo_gif、fx_asset_manifest.py、fetch_art_by_name、fetch_missing_art、recrop_art）
│   ├─ ⑦ 工具 / 编辑器 / 启动器（unit_maker*、deck_builder*、preflight*、check*、ui_check、ui_smoke、ai_order_report、launch_editor、setup_git*、_gen_menu_scene.gd、godot_path.txt、_m4/gates.sh）
│   └─ ⑧ 手工调试 / 归档资产（_gcg/、_kards/、elem_src/、_m4/ 的定位与「不要重跑」清单）
├─ 4. 新增工具的命名约定（*_check / *_audit / *_probe / *_shot|*_capture / *_sim / gen_* / fetch_* / _* / *.sh / *.ps1|*.bat，含每条硬性要求）
└─ 5. 已删清单（本轮 7 个 + 找回命令 git checkout e844689 -- tools/<名>）
```

- 覆盖校验：脚本比对 `tools/` 下现存全部 `*.gd / *.py / *.ps1 / *.bat / *.sh / *.tscn` 共 174 个文件名，**全部在 README 中出现**（`git` 自动生成的 `.uid` / `.import` 不算）；README 里提到的文件名除已删清单 / 仓库根目录脚本（`run_tests.bat`、`play_game.bat`）/ `src` 文件外，全部在磁盘上存在。
- README 里每个类别的每行都写了「一句话用途」，`*_shot` 类统一标注「**不加 `--headless`**」，需要的参数写在各工具行或文件头注释指引。

## 6. 待确认清单（本轮未动，请 lead 决定）

| # | 文件 / 目录 | 现状 | 为什么没删 / 待确认什么 | 建议 |
|---|---|---|---|---|
| 1 | `damage_check.gd` | 12-05；自带 checks；零活引用 | 早期「伤害链对账」，现在 `tests/damage_test.gd` 等已覆盖同类断言，可能重复；但有断言、不属一次性打印探针 | 跑一次与 `tests/damage_test.gd` 对比后决定删留 |
| 2 | `fx_enhanced_check.gd` | 12-06；自带 checks；零活引用 | 「增强特效逐个调用不崩 + 归零」的功能已被 124 项的 `fx_leak_check.gd` 覆盖，是早期版本 | 候选删除（建议下轮） |
| 3 | `play_smoke.gd` | 12-03 建 / 12-06 改；6 项 checks；零活引用 | 早期「交互冒烟」；`playthrough_check.gd`、`ui_long_play.gd`（preflight）、`drag_check.gd`（preflight）已是更晚的真实 UI 门禁。仍被 `README-M4-PREVIEW.md`、`docs/pvp-api.md` 按文件名提到 | 候选删除；删前改这两处文档（本轮不许改既有 docs） |
| 4 | `ui_reaction_check.gd` | 12-03；无断言、需真渲染出图；零活引用 | 早期一次性「点手牌→点目标」超载取证；同类由 `tests/` 反应/状态测试与 `play_smoke`/`ui_long_play` 覆盖 | 候选删除 |
| 5 | `draw_anim_check.gd` | 12-12；带 checks；零活引用 | 第 20 轮抽牌动画/结算面板的取证脚本，可能已被 `tests/ui_*` 覆盖 | 建议保守保留或由 lead 评估 |
| 6 | `nation_matrix.sh` | 12-06；零引用 | 旧版七国矩阵（每个对局起一个 Godot 进程），已被单进程 `nation_matrix3.gd` + `nation_matrix2.sh` 取代；但属平衡分析脚本 | 候选删除（删前确认无人再跑 bash 版） |
| 7 | `_m4/`（14 py + gates.sh） | M4 数据整改归档；仅 docs 引用 | 只读扫描器可复跑；`b6_fix.py / b7_decks.py / fix_leaks.py / fix_promise.py / sync_power.py` 是改数据的一次性修复脚本（重跑会叠改）。`gates.sh` 硬编码本机路径 `C:/Users/LD/.../M4-preview` | 保留作溯源；若要收口，建议整体移到 `tools/_archive/m4/` 或删除并同步 docs 引用 |
| 8 | `_gen_menu_scene.gd` | 12-21 M6 新增；docs/第二十五轮-M6、docs/编辑器模式.md 引用 | 名为 `_` 前缀，但注释是「主菜单 .tscn 生成器（留档 + 可选重建）」，**重跑会覆盖 `scenes/main_menu.tscn`** | 保留；若保留，建议在 M6 文档注明「重建前先 commit 当前 .tscn」 |
| 9 | `nation_power.py` | 12-06；注释自称「一次性脚本，别在调平衡时反复跑……跑两次就会叠两次」 | 属数据迁移而非诊断；保留在 README ④ 并标了警告 | 是否删除待定；若要删，cards.json 已是调后结果，无需脚本 |
| 10 | 早期截图脚本：`hover_shot.gd`、`pile_shot.gd`、`pin_shot.gd`、`ui_detail_shot.gd`、`shot_demo_field.gd`、`shot_field_ui.gd`、`ui_drag_shot.gd`、`ui_drag_unit_shot.gd`、`fix_shot.gd` | 12-04~12-08；零活引用 | 按 lead 给的「`*_shot.gd` 是活工具」口径**一律没删**；但这几个是随某个功能一次性的截图，UI 已迭代多轮，可能已过时 | 建议 lead 抽查是否能跑；不能跑的再删 |
| 11 | `fx_style_shot.gd` / `fx_style_shot2.gd` / `fx_combo_shot.gd` / `fx_nation_shot.gd` / `fx_order_nation_shot.gd` / `mechanic_levels_shot.gd` / `lab_shot.gd` | 12-10~12-12；零活引用 | 同上，`*_shot` 口径保留；`lab_shot.gd` 被 `src/ui/mechanic_lab.gd` 按名提到 | 保留 |
| 12 | `launch_editor.bat` | 旧 README 说根因已修、仅后备；README-M4-PREVIEW / implementation-tasks 仍提到 | 历史 workaround | 保留；是否删由 lead 定 |
| 13 | preflight 覆盖缺口（非删除项） | `ui_key_check.gd`（139 项）、`fx_leak_check.gd`（124 项）、`ai_profile_check.gd`、`hitbox_audit.gd`、`overlap_check.gd`、`pvp_check.gd`、`pvp_lan_check.gd` 等**不在 preflight**，只能手动跑 / 只靠文档 | 本轮不改 `preflight.ps1`（避免与并行智能体冲突；它也要求 5 分钟） | 建议下轮把 `ui_key_check`、`fx_leak_check` 接入 preflight（注意别拖慢） |
| 14 | `src/` 里 4 处陈旧工具名（**既有问题，非本次造成**） | `src/core/player_agent.gd:53` 提到 `tools/ai_agent_path_check.gd`（实际文件叫 `check_ai_agent_path.gd`）；`src/ui/battle_screen.gd:468` → `tools/gen_ui_bg.py`；`src/ui/fx_effects.gd:309` → `tools/fx_probe_clock2.gd`；`src/ui/hud_panels.gd:20` → `tools/_hud_probe2.gd` / `_hud_probe5.gd` | 这 4 个名字在 **HEAD `e844689` 的 `tools/` 里就不存在**（`git cat-file -e HEAD:tools/<名>` 全为 false），不是本次删的；`src/` 不在本子任务允许写入范围 | 请 lead 让 src 负责人把注释改成现存工具名或删掉注释 |

## 7. 验证记录

> 按 lead 要求**没有跑** `run_tests.bat` / `preflight.ps1`（5 分钟且会与并行智能体打架）；只做了静态引用核对 + 逐脚本 `--check-only` + 3 个只读工具冒烟。

| 验证 | 命令 / 方法 | 结果 |
|---|---|---|
| preflight 引用的工具仍在 | 正则提取 `preflight.ps1` 中 `tools\<名>.gd|.tscn`：`balance_sim / cast_check / center_check / check_font / deck_builder(gd+tscn) / drag_check / field_check / fuzz_check / fx_smoke / keyword_check / nation_check / order_audit / skill_check / target_check / test_card_lib / test_card_view / tile_check / ui_long_play / ui_order_check / ui_unit_play_check / unit_audit / unit_maker.tscn / validate_data` | **24/24 存在** |
| ui_check / check.ps1 引用 | `ui_check.ps1` → `check_font.gd`；`check.ps1` → `validate_data.gd` | 存在 |
| 其它活依赖 | `run_tests.bat` → `tools\preflight.ps1`；`unit_maker.tscn` → `unit_maker.gd`；`deck_builder.tscn` → `deck_builder.gd` → 还查了 card_lib / maker_schema / mechanic_levels / player_port / perf_probe_screen / godot_path.txt / 7 个 bat / 5 个 ps1 / 4 个 sh | **18/18 存在** |
| 活引用扫描（清理后） | 扫 `preflight.ps1 / ui_check.ps1 / check.ps1 / run_tests.bat / *.bat / project.godot / .github/workflows/ci.yml / src/ / tests/ / scenes/` 里出现的 `tools/…` 路径 | 被删的 7 个文件 **0 命中**；全仓中只有 4 条 `src/` 注释提到不存在的工具（见 §6 #14，均为 HEAD 既有，不是本次造成） |
| 每个留下的 `.gd` 语法 | 逐个 `& $env:GODOT --headless --path . --check-only -s res://tools/<名>.gd`，114 个全跑 | **114/114 退出码 0、无 Parse Error**。第一次跑时 108 OK + 6 个 FAIL（`target_check` / `ui_long_play` / `ui_order_check` / `ui_skill_check` / `ui_skill_click_check` / `unit_audit`），原因都是 `Could not resolve class "Battle"`，根因是并行智能体正在改 `src/core/battle.gd`（`Cannot find member "run_auto"/"_ai_brain_for"/"ai_usage" in base "Callable"`，battle.gd:728/768/773）；等其改完复跑这 6 个 → **全部 exit 0**。与 tools 清理无关。 |
| 每个留下的 `.py` 语法 | `ast.parse` 全部 42 个（不写入 `__pycache__`） | **42/42 解析通过，0 SyntaxError** |
| 数据校验器 | `& $env:GODOT --headless --path . --script res://tools/validate_data.gd` | `共 0 条错误、0 条警告 —— 数据合法` / `PASS`，exit 0 |
| CardLib 自检 | `... --script res://tools/test_card_lib.gd` | `共 61 项检查，失败 0 项` / `PASS`，exit 0 |
| UI key 校验 | `... --script res://tools/ui_key_check.gd` | `CHECKS=139 FAILS=0 EXPECTED=139` / `PASS`，exit 0 |
| `.uid` 对应 | 清理后 `.gd` 114 / `.uid` 114 | 一一对应（删除时同步删了 7 个 `.uid`） |
| 工作区状态 | `git status --short -- tools docs` | 14 个 `D tools/...`（未 stage）+ `M tools/README.md` + `?? docs/第二十六轮-tools清理.md`；**没有 commit / push / stage** |

## 8. 备注

- 本次未改任何 `*.gd/*.py` 工具代码（没发现坏掉的活工具：`res://` 路径检查只报出 `balance.csv`、测试用临时文件 `_does_not_exist.json` / `custom.png` 等刻意不存在的路径；`ast` 与 `check-only` 均通过）。
- 未改 `preflight.ps1` / `run_tests.bat` / `ui_check.ps1` / `check.ps1` / 任何 `*.bat` / `*.ps1`。
- 找回已删文件：只需 `git checkout e844689 -- tools/<已删文件>`（工作区里新改动不会被覆盖，因为只涉及本轮删除的 14 个路径）。
- 本轮改动都集中在 `tools/` 与本文档；其它智能体同期的 `src/` `tests/` `data/` 改动与本报告无关。
