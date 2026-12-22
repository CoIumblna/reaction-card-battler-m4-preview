# tools/ —— 工具链目录

> 这里**不是游戏本体**（不打包进发行版），而是数据/规则/界面/特效的验收脚本、数据管线与手工工具。
> 本文件是**目录 + 运行约定**；盘点记录：第一轮 `docs/第二十六轮-tools清理.md`（2026-12-22，基线 `e844689`，删 7 个一次性诊断）；第二轮 `docs/第二十七轮-tools清理2.md`（2026-12-23，处置上一轮的 14 项待确认、又删 4 个文件）。两轮之后上一版的「⚠待确认」清单已清零。
> 当前规模（2026-12-23 00:16 实测）：本次清理后的**跟踪内文件 306 个**——113 个 `.gd` + 113 个 `.uid` + 41 个 `.py`（`_m4/` 14）+ 6 个 `.bat` + 5 个 `.ps1` + 3 个 `.sh` + 2 个 `.tscn` + 7 个原始 `.json` + `elem_src/` 7 个图标（+ 7 个 `.import`）+ 1 个 `godot_path.txt` + 1 个 `README.md`；再加本轮新增的 `_m4/README.md` 共 307。**另有并行任务在途新增（未 commit、暂无 `.uid`，数量随落盘增加）**：`fx_perf_matrix.gd`、`fx_trace_check.gd`、`data_fields_audit.py`、`_gen_workshop_scene.gd`、`_gen_settings_scene.gd`、`_gen_pvp_scene.gd`、`_gen_mechanic_lab_scene.gd`（见 §3 末尾「并行在途新增」；以 `git status --short tools` 为准）。含这些在途文件，目录内共 314 个文件（不含被忽略的 `__pycache__/`）。

## 0. 先看这里的纪律

- **改 / 删 / 改名之前先全仓 grep 引用**：`tools/preflight.ps1`、根 `run_tests.bat`、`tools/ui_check.ps1`、`tools/check.ps1`、`src/`、`tests/`、`scenes/`、`project.godot`、`.github/workflows/ci.yml`。
- **`tools/preflight.ps1` 引用的 24 个工具（连同 `check.ps1` 的 `validate_data.gd`、`ui_check.ps1` 的 `check_font.gd`）是红线**，不要改名、不要删、不要挪位置。
- **不要重命名活工具**：文档、报告、别的脚本按文件名互相引用，改名 = 断链。
- **命名约定见 §4**；新加工具请同时更新本文件的分类表。
- **编码**：`.bat` 必须 CRLF + 纯 ASCII；含中文的 `.ps1` 必须 UTF-8 **with BOM**；`.gd` / `.py` 用 UTF-8（`.py` 头部可带 `# -*- coding: utf-8 -*-`）。`preflight.ps1` 的 [6] 会检查 `.bat` / `.ps1`。

## 1. 怎么跑（统一约定）

在**仓库根目录**执行；`$env:GODOT` 指向 Godot 4.7.2 控制台 exe：

```powershell
$env:GODOT = 'C:\Users\LD\Desktop\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe'
```

| 类型 | 命令模板 |
|---|---|
| headless 自检 / 审计 / 模拟（大多数 `*_check.gd`、`*_audit.gd`、`balance_sim.gd`） | `& $env:GODOT --headless --path . --script res://tools/xxx.gd`（有参数时末尾加 `-- --games 100` 等） |
| 需要**真渲染**的截图 / 视觉验收 / 几何测量（`*_shot.gd`、`*_capture.gd`、`align_audit.gd`、`hitbox_audit.gd`、`overlap_check.gd`、`perf_check.gd`、`play_smoke.gd` 等） | `& $env:GODOT --path . --resolution 1280x800 --script res://tools/xxx_shot.gd [-- --out logs/x.png]`——**不要加 `--headless`**（不加才出像素） |
| 场景型图形工具 | `& $env:GODOT --path . tools/unit_maker.tscn` / `& $env:GODOT --path . --headless tools/unit_maker.tscn -- --selftest` / `& $env:GODOT --path . tools/deck_builder.tscn` |
| Python 生成器 / 辅助 | `python tools/xxx.py`（必须在仓库根目录跑，许多脚本用相对路径 `data/...`、`tools/...`） |
| Shell 批量模拟 | `bash tools/nation_duel.sh 1`（`GAMES=30` 可调；`GODOT` 环境变量可覆盖） |
| 只看单脚本是否还能解析（不执行） | `& $env:GODOT --headless --path . --check-only -s res://tools/xxx.gd` |
| 一键验收（平时只跑这个） | `cmd /c run_tests.bat`（PART 1 主套 + PART 2 调 `tools/preflight.ps1`） |

> 不是所有工具都带 `--out`；`*_shot.gd` 的默认输出路径写在各自文件头注释里（大多是 `logs/…png`，`logs/` 已被 `.gitignore`）。
> 参数不明确时先读脚本头部的 `## 用法` 注释。

## 2. 验收入口（不可动）

| 入口 | 作用 | 谁引用 |
|---|---|---|
| `run_tests.bat`（根目录） | PART 1 自动发现并跑 `tests/*_test.gd`；PART 2 调 `tools/preflight.ps1` | 人 / CI |
| `preflight.ps1` + `preflight.bat` | 详细自检（数据校验 / 字体 / 词条 / 几何 / 拖拽 / 长局 / 审计…） | `run_tests.bat` |
| `check.ps1` + `check.bat` | 跑全套测试 + 进度表 + 里程碑检查点 | 人 |
| `ui_check.ps1` | UI 综合体检（开窗冒烟 / 中文字体 / 中文字面量 / 分层） | 人 |
| `ui_smoke.bat` | 只跑 `tests/ui_*_test.gd`（main + pending），聚合判定 | 人 |

`preflight.ps1` 明确引用的工具（24 个，**全在**）：

`validate_data.gd`、`balance_sim.gd`、`check_font.gd`、`keyword_check.gd`、`center_check.gd`、`drag_check.gd`、`skill_check.gd`、`tile_check.gd`、`ui_long_play.gd`、`ui_order_check.gd`、`order_audit.gd`、`ui_unit_play_check.gd`、`fuzz_check.gd`、`unit_audit.gd`、`nation_check.gd`、`field_check.gd`、`target_check.gd`、`cast_check.gd`、`fx_smoke.gd`、`test_card_lib.gd`、`unit_maker.tscn`（+ `unit_maker.gd`）、`deck_builder.tscn`（+ `deck_builder.gd`）、`test_card_view.gd`。
另外：`check.ps1` 引用 `validate_data.gd`；`ui_check.ps1` 引用 `check_font.gd`。

## 3. 分类目录

> 运行方式默认 §1 的 headless 模板；表里「跑法备注」只写**例外**。
> 标「**老**」的是早期（12-03~12-12）的一次性自检 / 截图：2026-12-22 逐个实跑过，**仍可用、有断言或出图**，所以没删；但不属常驻门禁，只作手工取证用。逐项结果见 `docs/第二十七轮-tools清理2.md` §3。

### ⓪ 被依赖的库 / 基座（不单独运行）

| 文件 | 一句话用途 |
|---|---|
| `card_lib.gd` | `class_name CardLib`：cards.json 的唯一格式入口（读 / 校验 / 序列化 / 行级手术写回），add_unit_card、unit_maker、deck_builder、validate_data、`src/core/data_loader.gd` 等共用 |
| `maker_schema.gd` | `class_name MakerSchema`：制作工具的「可编辑字段」骨架，unit_maker 读它 |
| `mechanic_levels.gd` | 每种特效/机制一个简易测试关卡的关卡数据/入口；`src/ui/mechanic_lab.gd` + `tests/mechanic_lab_test.gd` 引用 |
| `player_port.gd` | `class_name PlayerPort`：真实鼠标/键盘事件操作牌桌的端口类；`play_like_human.gd`、`ai_plays_via_port.gd`、`ai_fx_probe.gd`、`drag_attack_verdict.gd` 等加载 |
| `perf_probe_screen.gd` | `battle_screen.gd` 的性能探针子类，仅 `perf_check.gd` 使用 |

### ① 数据校验 / 审计

| 文件 | 一句话用途 | 跑法备注 |
|---|---|---|
| `validate_data.gd` | 数据合法性总校验（cards / effects / statuses / elements / decks）：`PASS` 或 `[ERROR]` 列表，退出码 0/1 | **preflight [1]**、CI |
| `lore_check.gd` | 卡牌设定核验：cards.json / effects.json 对「原神官方设定」逐条对账，输出 `LORE=P0:… P1:… P2:…` | |
| `order_audit.gd` | 逐张指令卡 / 场地卡真打一遍：打得出去、真结算、不闹鬼 | **preflight** |
| `unit_audit.gd` | 逐张单位卡（172 张）真部署 → 真结算 → 真攻击 | **preflight** |
| `hitbox_audit.gd` | 判定区审计：点击/拖放判定区 == 贴图实际大小、阵线宽度 == 背景宽度 | 需真渲染（不加 `--headless`） |
| `ui_key_check.gd` | UI 文案 key 全量校验：静态扫 `src/ui/*.gd` 里所有静态 key 是否都在 `ui_text.json`（M6.2 R4） | |
| `reaction_tier_check.gd` | 星烁 / 月耀反应档位自检 | |
| `verdict_check.gd` | 枫丹「有罪判决」验收（独立复核 P1-2） | |
| `hq_skill_reach_check.gd` | 总部主动技能可达性核验（abilities 列表 / 点得出来） | |
| `skill_reach_check.gd` | 全量扫角色主动技能能否释放（逐张单位卡开干净对局） | |
| `p0_data_check.gd` | P0 数据修复断言：卡面写的 == 实际结算的（8 类 P0 bug + D2） | |
| `p0_cards_check.gd` | P0 复核：mark/verdict 无视护盾伤害；bounce 指向总部不摘总部 | |
| `check_ai_agent_path.gd` | 架构约束可执行版：AI 必须走 `PlayerAgent.do_action` 同一动作入口 | |
| `fx_asset_check.gd` | 特效素材接口自检（headless，不读像素）：manifest 的 key 与代码调用对得上 | |
| `data_fields_audit.py` | 数据字段审计（并行新增，未 commit）：`data/tables/*.json` + `data/decks/*.json` 每个字段「谁在读」的实证盘点；`python tools/data_fields_audit.py` 打印 Markdown 表，`--check` 只查已删字段是否回潮（退出码 0/1），`--json` 机读 | python（仓库根目录） |

### ② 测试与自检（headless 断言 / 回归）

**preflight 正式调用：**

| 文件 | 一句话用途 |
|---|---|
| `check_font.gd` | 中文字体体检：界面能把中文画成字而不是方块（**preflight**；`ui_check.ps1` 也调） |
| `keyword_check.gd` | 17 种词条逐个验证「真的有效果」（**preflight**） |
| `center_check.gd` | 战线排布居中 / 对称 / 等距（**preflight**） |
| `drag_check.gd` | 左键拖=部署/移动/攻击、右键拖=技能的统一机制（**preflight**；直接调 battle_screen 回调） |
| `skill_check.gd` | 主动技能结算：主效果 + also 追加效果（**preflight**） |
| `tile_check.gd` | 战场单位块（unit_tile）的图标 / 数值显示（**preflight**） |
| `ui_long_play.gd` | 界面长局抽检：全走 UI 回调连打 10 回合（**preflight**，可 `-- --turns 10`） |
| `ui_order_check.gd` | 界面：无目标指令卡能真的打出去（**preflight**） |
| `ui_unit_play_check.gd` | 真实界面路径抽检：玩家能操作每类单位（**preflight**） |
| `fuzz_check.gd` | 多 seed 对局 fuzz：真实牌组 × 总部 × AI，查幽灵单位/坏数/卡死（**preflight**，`-- --games 12`） |
| `nation_check.gd` | 七国流派框架自检：国情值、按键、阈值结算（**preflight**） |
| `field_check.gd` | 场地机制：每方 4 槽、duration 到期清除、turn_start 生效（**preflight**） |
| `target_check.gd` | 「单体特效不会误伤全体」——重云部署 bug 回归（**preflight**） |
| `cast_check.gd` | 指令卡展示窗自检（卡面 + 效果文字；含 `[6b]/[6c]` 右栏不重叠几何断言）（**preflight**） |
| `fx_smoke.gd` | 演出层自检：真挂场景时动画真的会播、关动画后数据一致（**preflight**） |
| `test_card_lib.gd` | CardLib 自检 61 项（读/插入/覆盖/删除/组合手术/校验/数值格式）（**preflight**） |
| `test_card_view.gd` | CardView 回归 7 项（主题共享 stylebox、多卡串色、卡图路径）（**preflight**） |

**行为 / 规则 / 界面回归（手动跑）：**

| 文件 | 一句话用途 | 跑法备注 |
|---|---|---|
| `anim_geom_check.gd` | 动画几何回归（移动/攻击/部署/指令动画的几何契约） | headless |
| `arrow_state_check.gd` | 指向型指令的箭头合法性：UI `_drag_valid` 与 core `legal_targets` 一致 | |
| `attack_parity_check.gd` | `legal_attacks()` 与 `attack_unit()` 判据一致性（bug A 回归） | |
| `audio_check.gd` | 音效系统自检 | |
| `bounce_check.gd` | 逼退规则（前线→支援线→手牌 / 支援线→手牌） | |
| `damage_check.gd` | 伤害链对账：主伤害 + 反应附加 − 减伤 − 护盾（**老** · 实跑 CHECKS=10/10 通过；与 tests 部分重叠） | |
| `deploy_target_check.gd` | 指向性部署（core 层）：先上场 → 延迟 → 点目标才结算 | |
| `ui_deploy_target_check.gd` | 指向性部署的真实界面路径（挂 battle.tscn） | |
| `dragdrop_check.gd` | 真实拖拽链路：按下 → 拖动 → 松手（指向指令 / 指向部署 / 攻击） | 需真渲染 |
| `drag_attack_verdict.gd` | 真实鼠标把单位拖到敌方单位上：`_attack` 与特效是否真的发生 | 需真渲染 |
| `draw_anim_check.gd` | 抽牌动画 / 结算面板出场的取证脚本（**老** · 实跑 CHECKS=9/9 通过：抽牌峰 26→归零、结算层淡入 alpha 0.23→0.99、scale 0.90→1） | 需真渲染 |
| `effect_dispatch_check.gd` | 特效派发缺口回归（on_destroyed / 场地 summon / also / 减伤 / 附着 / 受击 / passive also） | |
| `enter_front_check.gd` | 常态特效 / 前线触发核对 | |
| `fx_leak_check.gd` | 演出层节点泄漏自检（124 项）：57 个演出 × 峰值出现 + 结束后归零 | |
| `fx_probe_attack.gd` | 攻击特效专项自检：「打击感」与「播完自己消失」同时成立 | 需真渲染（不加 `--headless`） |
| `hq_guard_check.gd` | 总部保护回归（bug B：指向总部的 bounce 不摘总部） | |
| `lane_full_check.gd` | 阵线满员必须「看得见」：满员线判非法、不画让位预览、提示明确 | 需真渲染 |
| `novel_effects_check.gd` | 新特效 kind 的断言（14 项） | |
| `order_check.gd` | 战线顺序自检：单位死亡后再出兵，显示顺序不被「填空洞」打乱 | |
| `overlap_check.gd` | 回归：一条阵线单位多了不叠在一起（130 项） | 需真渲染 |
| `preview_clear_check.gd` | 伤害预览徽标必须能被 `clear_damage_previews()` 全部清掉 | |
| `pvp_check.gd` | PvP 接口自检：两个 PlayerAgent 各驱一侧打完整局 | |
| `pvp_lan_check.gd` | 局域网 PvP 端到端（单进程起两个 ENet peer，真跑） | |
| `real_input_check.gd` | 真实输入链路：注入真实 `InputEvent`，不直接调处理函数 | 需真渲染 |
| `skill_activation_check.gd` | 主动技能「释放链路」自检：`active_skills_of()` 字段 / scope | |
| `stack_probe.gd` | 回归：拖拽让位提示期间反复 refresh，单位牌位置幂等（不漂移） | 自带 checks |
| `style_btn_probe.gd` | 流派按键 / 总部技能可达性探针（36 项，真实玩家手势） | 需真渲染 |
| `ui_drag_unit_check.gd` | 场上拖拽：真实鼠标事件 press → motion → release 走完整事件链 | 需真渲染 |
| `ui_reaction_check.gd` | 真人操作模拟：点手牌 → 点目标，验证超载额外 2 伤（**老** · 实跑通过：雷击 5 + 超载 2 = 掉 7，出图 `logs/ui_reaction_check.png`） | 需真渲染 |
| `ui_skill_check.gd` | 界面：单位技能「右键拖动」路径能否放出来 | 需真渲染 |
| `ui_skill_click_check.gd` | 界面：单位技能「右键点按」路径（无目标技能）+ 技能列表完整性 | 需真渲染 |
| `workshop_check.gd` | 卡牌工坊页签自检：两个制作工具都能在壳里建出来并互相切换 | |
| `play_smoke.gd` | 交互冒烟 6 项：场景挂起 → 模拟点击 → 能玩（**老** · 实跑 `PLAY SMOKE PASS`：部署 / 选单位 / 结束回合 AI / 拖场地牌） | 需真渲染 |
| `play_like_human.gd` | 只用 PlayerPort 真实鼠标事件打一局（14 项，绝不直接改状态） | 需真渲染 |
| `ai_plays_via_port.gd` | AIBrain 决策 + PlayerPort 真实鼠标执行打整局（12 项） | 需真渲染 |
| `ai_fx_probe.gd` | 敌方 AI 行动时玩家看不看得见演出（8 项，带断言） | 需真渲染 |
| `playthrough_check.gd` | 完整可玩性冒烟：从主菜单真实点进去打完一局 | 需真渲染 |

### ③ 截图 / 视觉验收（**不加 `--headless`**）

| 文件 | 一句话用途 |
|---|---|
| `screenshot.gd` | 通用：某场景跑几帧后存 PNG（`--out` / `--frames`） |
| `align_shot.gd` | 三条阵线各放一个单位后截图 → 看单位是否与桌布底带对齐 |
| `align_audit.gd` | 对齐量测（headless 也可，但真渲染更准）：打印底带 / 命中区 / 单位牌真实矩形并与背景木纹对照 |
| `anim_capture.gd` | 动画帧序列验收：走真实 UI 回调，在动作后多个时间点连拍，证明「动画真在动且会自己收尾」 |
| `fix_shot.gd`（老 · 实跑通过，出 2 张图） | 把战场摆成能看清攻/血显示、贴膜浮窗的状态并直接存图 |
| `showcase_shot.gd` | 把战斗界面塞成「中局进行时」的样子再截图 |
| `hover_shot.gd`（老 · 实跑通过） | 悬停手牌 → 右侧放大卡 |
| `pin_shot.gd`（老 · 实跑通过） | 点一张手牌 → 右侧钉住放大卡（牌效摊开） |
| `pile_shot.gd`（老 · 实跑通过） | 打开「牌库」查看器，验证三种卡片显示态不同 |
| `ui_detail_shot.gd`（老 · 实跑通过） | 卡牌详情浮层 + 悬停放大卡 |
| `right_col_shot.gd` | 右栏排布截图（P2-1 回归的可视取证）：与 `cast_check.gd` `[6b]/[6c]` 的几何断言互为补充 |
| `ui_drag_shot.gd`（老 · 实跑通过，出 2 张图） | 拖动中的手牌 + 指令触发展示窗（真实鼠标事件） |
| `ui_drag_unit_shot.gd`（老 · 实跑通过） | 场上单位拖到前线时的红色箭头 |
| `overlap_shot.gd` | 三条阵线全部摆满 → 看是否重叠 / 是否与底带对齐 |
| `hud_shot.gd` | HUD 组件自检：行为断言 + 截图 |
| `shot_demo_field.gd`（老 · 实跑通过） | 挂战斗场景开 demo（双方 AI 自动打）跑到指定帧存图 |
| `shot_field_ui.gd`（老 · 实跑通过） | 「场地」机制在界面上的样子（双方各铺 2 张后截图） |
| `shot_elem_auras.gd` | 验证「元素附着图标」在场上卡面下方居中显示（原神官方图标） |
| `fx_shot.gd` | 演出层截图：触发一个动作，在动画播到一半截一张 |
| `fx_combo_shot.gd`（老 · 实跑通过） | 「国家 × 卡型」组合指令特效对照截图（两层画法能否同时读出来） |
| `fx_nation_shot.gd`（老 · 实跑通过） | 七国部署特效对照（各截一张拼 4×2） |
| `fx_order_nation_shot.gd`（老 · 实跑通过） | 七国「国家专属指令形状」对照（4×2） |
| `fx_style_shot.gd`（老 · 实跑通过 `--group styles`） | 特效风格对照：attack_style 7 种 / order_fx 6 种 / 角色彩蛋 7 种 / 表现力若干 |
| `fx_style_shot2.gd`（老 · 实跑通过） | 七国「攻击附加层」对照（r19 任务 B 验收） |
| `mechanic_levels_shot.gd`（老 · 实跑通过） | 机制测试关卡的可视化版：真实 battle 场景播一遍并截图（`LEVELSHOT=SAVED:1`） |
| `lab_shot.gd`（老 · 实跑通过） | 机制测试关卡截图工具（`src/ui/mechanic_lab.gd` 引用） |
| `verify_shot.gd` | 卡面截图工具：指定卡卡面导出 PNG 供 vision 判读「卡面文字 vs cards.json」 |
| `tutorial_shot.gd` | 新手引导截图：3 步各截一张，并验证点完之后不再弹 |
| `rule_overlay.py` | 在截图上叠标尺（每 20px 细线、每 100px 粗线 + 数字）：`python tools/rule_overlay.py <in.png> <out.png>` |

> **「老」截图实跑记录（2026-12-22）**：上表 16 个标「老」的 `*_shot.gd` 逐个用真渲染跑了一遍（`--resolution 1280x800`，每个 90s 超时）：**16/16 正常退出并产出图片**——共 18 张 PNG（`ui_drag_shot` 出 `drag_mid.png` + `cast_panel.png`，`fix_shot` 出 `fix_verify_board.png` + `fix_verify_hover.png`），逐文件核对存在，输出里无 `SCRIPT ERROR` / `Parse Error` / `[FAIL]`。实跑图落在 `logs/r27_*.png` 等（`logs/` 被 `.gitignore` 忽略，不入库）。其余截图脚本（`align_shot` / `showcase_shot` / `right_col_shot` / `fx_shot` / `verify_shot` / `tutorial_shot` / `anim_capture` / `hud_shot` / `overlap_shot` / `shot_elem_auras`）本轮未实跑，原样保留。

### ④ 数据生成与迁移（Python + 1 个 CLI）

| 文件 | 一句话用途 | 跑法 / 依赖 |
|---|---|---|
| `gen_cards.py` | 卡池生成器：七圣召唤原始数据 → 本作 KARDS 化卡表（`data/tables/cards.json` 等） | `python tools/gen_cards.py`；import `gen_auto / gen_characters / gen_fields / gen_hqs / gen_orders / order_value` |
| `gen_characters.py` | 角色表：七圣召唤角色 → 单位（85 个角色手写技能） | 被 `gen_cards / gen_auto` import |
| `gen_orders.py` | 指令卡（事件牌）手写表 | 被 `gen_cards / gen_auto` import |
| `gen_auto.py` | 自动转译器：手写表里没有的七圣召唤卡批量转卡表 | import `auto_cost / gen_characters / gen_orders` |
| `gen_fields.py` | 场地牌生成（wiki 支援牌·类别=场地 42 张 → `type="field"`） | import `auto_cost / gen_auto` |
| `gen_hqs.py` | 生成七国专属总部，写进 `data/tables/hqs.json` | |
| `gen_decks.py` | 牌组生成器：从卡池组 39 张（KARDS 式国家限制） | `tests/deck_build_test.gd` 提到 |
| `gen_card_index.py` | 生成 `docs/卡牌归类.md`（cards + effects + nations + decks 实时汇总，约 3800 行） | |
| `auto_cost.py` | 自动转译卡的费用模型 + 兜底效果表（gen_auto / gen_fields 共用） | 模块，无 `__main__` |
| `order_value.py` | 指令卡统一定价（手写表与自动转译同一套锚点） | 模块 |
| `add_unit_card.gd` | 命令行往 `data/tables/cards.json` 加一张单位卡（走 CardLib 校验+行级写回） | `& $env:GODOT --headless --path . --script res://tools/add_unit_card.gd -- --id … --name … --cost 3 --attack 3 --defense 4` |
| `apply_nation_decks.py` | 给牌组文件写 `nation` / `ally_nation` 字段（M4 迁移） | 一次性迁移（已执行，留档） |
| `classify_nation.py` | 七圣召唤 659 张卡 → 七国的国家分类器（读 `_gcg/cards_parsed.json`） | |
| `rebalance_units.py` | 单位卡数值回归：把攻防拉回价值曲线（一次性，别反复叠；已执行，留档） | |
| `reprice_orders.py` | 按 KARDS 官方 1662 张卡实测锚点重定指令卡价（读 `_kards/official_cards.json`） | |

### ⑤ AI / 平衡 / 性能模拟

| 文件 | 一句话用途 | 跑法备注 |
|---|---|---|
| `balance_sim.gd` | 批量自动对局 → 统计胜率 / 回合 / 超时，可写 CSV | **preflight [5]**：`-- --games 100`；参数 `--seed` `--max-turns` `--out` `--all-cards` `--deck-a` `--deck-b` |
| `ai_profile_check.gd` | 流派 AI 自检：五种 profile 判定 / 行为差异 / 攻击优先级 / 阶段契约 | |
| `deck_matrix.gd` | 牌组强度矩阵：两国用同一个国家机制（默认蒙德）只换牌组 | |
| `nation_matrix3.gd` | 七国两两对打矩阵（单进程版，`nation_matrix2.sh` 的重写） | |
| `nation_matrix2.sh` | 七国两两对打矩阵（真实牌组 + 真实总部/流派技能；`GAMES=30 bash tools/nation_matrix2.sh`） | bash |
| `nation_duel.sh` | 单国 vs 其他国胜率（`GAMES=30 tools/nation_duel.sh 1` → deck_01 打 deck_02..07） | bash |
| `nation_isolate.gd` | 国情值 / 总部技能的「纯机制」强度测量（隔离牌组差异） | |
| `nation_pace_probe.gd` | 七国国情值达阈速度对比（多少回合吃到 T3 / T6 payoff） | |
| `hq_power_report.py` | 总部技能 / 流派技能强度体检（每点指挥点换多少力量分；引用 `card_value.py`） | python |
| `card_value.py` | 卡牌价值模型（KARDS 口径，给每张卡估「力量分」对比费用） | python |
| `perf_check.gd` | 性能基线：真实战斗界面统计 `_refresh()` / `snapshot()` 次数与帧时间（配 `perf_probe_screen.gd`） | 需真渲染 |
| `fx_perf_probe.gd` | 特效性能定量：一次攻击 / 一次指令新建多少节点、卡多少毫秒（12 项） | headless |
| `fx_perf_matrix.gd` | fx 层逐特效定量探针（并行新增，未 commit）：每个对外演出单独播一次，记 `sync_ms` / `nodes` / `children` / `tweens` / `tw_peak` / `frames` / `frame_ms` / `work_ms` / `emit`，并查脚本有无 `_process` / `_draw` / `queue_redraw` | headless + `--fixed-fps 60` |
| `fx_trace_check.gd` | fx 层视觉等价性逐帧轨迹对比（并行新增，未 commit）：固定种子播演出，每帧把所有子孙节点关键可见属性序列化取 SHA-256 写 JSON（`-- --out=…`）；只证「视觉/时长/节点树没变」，配合同批的 `fx_trace_diff.py` 对比（该文件截至 2026-12-23 00:13 尚未落盘，以该任务交付为准） | headless + `--fixed-fps 60` |

### ⑥ 牌面 / 美术 / 音频管线

| 文件 | 一句话用途 |
|---|---|
| `gen_card_art.py` | 把七圣召唤立绘合成进 KARDS 官方卡框 → `assets/cards_full/*.webp`（KARDS 风格成品卡面） |
| `gen_mini_art.py` | 生成「战场版」单位卡面 `assets/mini/<id>.webp`（小手牌 200×300 之外的场上小图）；import `gen_card_art` |
| `gen_element_icons.py` | 生成七元素图标（`tools/elem_src/*.png` → `assets/ui/elem/…`，64×64 RGBA） |
| `gen_kw_icons.py` | 生成词条 / 状态小图标（20×20 白色线稿 PNG，运行时 modulate 亮暗） |
| `gen_sfx.py` | 程序化合成卡牌对战音效占位素材 → `assets/audio/<id>.wav`（44.1kHz 单声道 16-bit） |
| `gen_demo_gif.py` | 生成 60 秒演示 GIF：`store/screenshots/*.png` → `store/…gif` |
| `fx_asset_manifest.py` | 特效贴图素材清单 `assets/fx/manifest.json` 的扫描 / 初始化 / 校验（`--scan` 只报告、`--init`、`--check`） |
| `fetch_art_by_name.py` | 按「卡名 → 七圣召唤 wiki 卡面」抓图写到该卡自己的 id（网络依赖） |
| `fetch_missing_art.py` | 补齐缺失卡图：从 wiki 抓卡面并裁成上半身 300×400（网络依赖） |
| `recrop_art.py` | 把 `assets/cards/*.png` 统一裁成卡面展示用的「横向画带」 |
| `rule_overlay.py` | （也列在 ③）截图叠标尺辅助，实际是 python 图片工具 |

### ⑦ 工具 / 编辑器 / 启动器

| 文件 | 一句话用途 |
|---|---|
| `unit_maker.gd` + `unit_maker.tscn` + `unit_maker.bat` | **单位卡图形制作工具**（选卡 → 预览 → 改字段 → Ctrl+S 写回 cards.json）；`--selftest` 端到端 30 项（preflight [11]） |
| `deck_builder.gd` + `deck_builder.tscn` + `deck_builder.bat` | **牌组构筑器**（M3.10）：散装卡拼一套牌组；`--selftest`（preflight [12]） |
| `preflight.ps1` / `preflight.bat` | 详细自检（数据校验、字体、词条、几何、拖拽、长局、审计、编码…） |
| `check.ps1` / `check.bat` | 验收 / 进度工具：跑全套测试 + 项数 / 失败统计 + 检查点 |
| `ui_check.ps1` | M4 UI 综合体检（开窗冒烟 / 字体 / 字面量 / 分层 / pending） |
| `ui_smoke.bat` | 只跑 `tests/ui_*_test.gd` 的冒烟 runner |
| `ai_order_report.ps1` | M3.8a AI 打指令卡验收报表（固定 seed 可复现 + 每局打了几张指令卡） |
| `setup_git.ps1` / `setup_git.bat` | 另一台机器 / 新克隆首次配 git（身份、remote、autocrlf、safe.directory） |
| `_gen_menu_scene.gd` | 主菜单 `scenes/main_menu.tscn` 生成器（**仅留档** + 可选重建；**重跑会覆盖手调布局**，手改过就先别跑；`--headless` 可跑，另见 `docs/编辑器模式.md`） |
| `_gen_workshop_scene.gd` | 卡牌工坊壳 `scenes/workshop.tscn` 的初版生成器（**仅留档** + 可选重建；重跑会覆盖手调布局）（并行新增，未 commit） |
| `_gen_settings_scene.gd` | 设置界面 `scenes/settings.tscn` 的初版生成器（**仅留档** + 可选重建；重跑会覆盖手调布局）（并行新增，未 commit） |
| `_gen_pvp_scene.gd` | 局域网对战大厅 `scenes/pvp.tscn` 的初版生成器（**仅留档** + 可选重建；重跑会覆盖手调布局）（并行新增，未 commit） |
| `_gen_mechanic_lab_scene.gd` | 机制测试场 `scenes/mechanic_lab.tscn` 的初版生成器（**仅留档** + 可选重建；重跑会覆盖手调布局）（并行新增，未 commit） |
| `godot_path.txt` | Godot exe 路径（根 `play_game.bat` 读取） |
| `_m4/gates.sh` | M4 数据整改的门禁批跑脚本（归档，一次性；硬编码了本机路径与 Godot exe 路径） |

### ⑧ 手工调试 / 归档资产

| 路径 | 内容 |
|---|---|
| `_gcg/*.json`（6 个） | 七圣召唤抓取原始数据（`cards_parsed.json`、`auto_cards.json`、`auto_fields.json`、`fields_raw.json`、`nations.json`、`nations_real.json`）：`gen_auto.py / gen_fields.py / gen_cards.py / classify_nation.py` 的输入 |
| `_kards/official_cards.json` | KARDS 官方 1662 张卡库（`reprice_orders.py` 的锚点数据） |
| `elem_src/*.png` + `.import` | 七元素图标源图（`gen_element_icons.py` 的输入） |
| `_m4/*.py`（14 个） | M4 数据整改批次：只读扫描器（`leak_check.py`、`promise_check.py`、`num_sync.py`、`desc_sync.py`、`passive_sum.py`、`art_stale.py`、`diff_report.py`、`report_scan.py`、`datalib.py`）可复跑；修复脚本（`b6_fix.py`、`b7_decks.py`、`fix_leaks.py`、`fix_promise.py`、`sync_power.py`）是**一次性改数据，不要重跑**（文件头已加 ⚠ 警示）。**先读 `_m4/README.md`**，完整记录见 `docs/M4数据整改交付报告.md` |

> 现在**没有**纯调试的 `debug_*.gd` / 临时探针了——已删清单见 §5（两轮共删 11 个文件 + 9 个 `.uid`/`.uid` 配套）。

**并行在途新增（2026-12-22/23 其他任务落盘、尚未 commit，本表按落盘时点登记）**：`data_fields_audit.py`（①）、`fx_perf_matrix.gd` 与 `fx_trace_check.gd`（⑤）、`_gen_workshop_scene.gd` / `_gen_settings_scene.gd` / `_gen_pvp_scene.gd` / `_gen_mechanic_lab_scene.gd`（⑦，场景生成器留档）。这些在途 `.gd` 暂无 `.uid`（等 `--import`），内容以各自文件头注释与对应任务报告为准；若其后又有新文件未列入本表，以 `git status --short tools` 为准并顺手补表。

## 4. 新增工具的命名约定

| 后缀 / 前缀 | 含义 | 硬性要求 |
|---|---|---|
| `*_check.gd` | 自检 / 回归断言（gate、preflight、CI 候选） | `extends SceneTree`；打印 `CHECKS=… FAILS=… EXPECTED=…` 或 `[PASS]`/`[FAIL]`；失败 `quit(1)`；默认 headless 可跑（若必须真渲染，在文件头 `## 用法` 里写明「不要加 `--headless`」） |
| `*_audit.gd` | 全量审计 / 量测（逐张卡、几何、文案） | 输出带统一前缀（`[AUDIT]` / `[LEAK]`…）方便 grep；能判红就判红 |
| `*_probe.gd` | 手工诊断探针（print 为主，允许一次性） | **不要**把 print-only 探针当作长期门禁；若要长期跑，改名 `*_check.gd` 并加断言（现有 `style_btn_probe.gd` / `ai_fx_probe.gd` / `fx_perf_probe.gd` / `stack_probe.gd` 是历史例外，自带断言） |
| `*_shot.gd` / `*_capture.gd` | 截图 / 连拍 / 视觉验收 | 需要真渲染，**不加 `--headless`**；输出路径写进 `logs/`（被忽略）或支持 `--out`；文件头写清跑法 |
| `*_sim.gd` | 批量模拟（对局、统计） | 参数可复现（固定 seed）；输出 CSV / 汇总 |
| `gen_*.py` | 数据 / 素材生成器（可重复跑） | 输出进 `data/` 或 `assets/`；依赖 `_gcg/`、`_kards/`、`elem_src/`；新模块放 `tools/` 顶层，脚本 `sys.path` 已含 `tools/` |
| `fetch_*.py` | 从外部抓素材 | 网络依赖，失败要能重试 |
| `_*.gd` / `_*.py` / `_m4/` | 留档脚本 / 场景生成器 / 归档（如 `_gen_*_scene.gd`、`_m4/`） | 默认不进 preflight；**重跑会覆盖手调 `.tscn` 或改 `data/` 的，文件头必须写 ⚠ 警示**；不要再往 `_m4/` 加新东西 |
| `*.sh` | bash 下的批量模拟循环 | 可用 `GODOT` 环境变量覆盖引擎路径 |
| `*.ps1` / `*.bat` | 验收入口 / 启动器 | `.bat`：CRLF + 纯 ASCII；`.ps1` 含中文：UTF-8 **with BOM** |

其它约定：
- 新工具放 `tools/` 顶层；**加文件后同步更新本 README 的分类表**。
- 若希望成为常驻门禁，再把它接进 `tools/preflight.ps1`（大段注释 `# ---- N. 标题`，抄一段改判定与 `Say-Ok`/`Say-Fail`）；接之前确认 `run_tests.bat` 的 PART 2 不受影响。
- 文件名**不要**动已有活工具；要废弃就走「删 `.gd` + `.uid`，在本 README §5 与清理报告里记一笔」。
- 不依赖界面、一条命令能跑、输出能直接看出「哪一行错了」。

## 5. 已删清单（两轮合计：第二十六轮 2026-12-22 + 第二十七轮 2026-12-23）

删除动作未 commit；需要找回时 `git checkout e844689 -- tools/<文件名> [tools/<文件名>.uid]` 即可（第二十七轮删的 4 个文件在 `e844689` 里也都还在，同一条命令可找回）。

### 5a. 第二十七轮（2026-12-23）· 4 个文件 + 1 个 `.uid`

| 已删文件 | 原用途 | 为什么删 |
|---|---|---|
| `fx_enhanced_check.gd`（+ `.uid`） | 早期增强特效自检（37 项：`deploy_nation` 七国 / `special_damage` / `combo` / `hq_hit` / `card_draw` 逐个调用不崩、2 秒后节点归零、关动画同步返回 false） | 2026-12-22 实跑 `CHECKS=37 FAILS=0 EXPECTED=37` 通过，但断言已被仍在的活门禁**完全覆盖**：`fx_leak_check.gd`（124 项：同样 7 国 + special_damage / combo / hq_hit / card_draw 的峰值与归零、连打、清场）+ `tests/ui_fx_test.gd`（关动画契约）——留着只是一份更弱的重复维护 |
| `nation_matrix.sh` | 12-06 旧版七国两两对打矩阵：每个对局起一个 `balance_sim.gd` 进程，grep「玩家胜率」，默认 60 局 | 已被单进程版 `nation_matrix3.gd` + `nation_matrix2.sh`（真实牌组 + 真实总部/流派技能）取代；无任何活引用 |
| `nation_power.py` | 12-06「按国家给 3~5 费常见单位 ±1 攻防」的一次性调数脚本（改 `data/tables/cards.json`） | docstring 自述「【一次性脚本，别在调平衡时反复跑】…跑两次就会叠两次…留在这里是为了让后人知道我当时怎么按国家补的」；属已执行完的历史迁移、不是常规工具，且再跑会把 12-06 的补偿叠到已拉平的七国上 |
| `launch_editor.bat` | 带 user-data 重定向（`G:\constraction\_gduser`）的编辑器启动脚本 | 这台机器早期「C: 写不了 Godot 用户数据」的环境 workaround，根因已修、长期标「仅后备」；硬编码 G: 盘路径换机器即失效。活跃文档引用已同步改为「直接用 Godot 打开 `project.godot`」 |

### 5b. 第二十六轮（2026-12-22）· 7 个一次性诊断（+ 7 个 `.uid`）

| 已删文件 | 原用途 | 为什么删 |
|---|---|---|
| `debug_deploy_drag.gd`（+ `.uid`） | 出牌拖拽逐步骤 print 调试 | 一次性调试，无断言；真实输入回归由 `drag_check.gd` / `dragdrop_check.gd` / `real_input_check.gd` 覆盖 |
| `debug_drag_valid.gd`（+ `.uid`） | 追查松手时 `_drag_valid` 判非法 | 同上 |
| `debug_hq_skill.gd`（+ `.uid`） | 右键拖总部放 `hq_mondstadt` 调试 | 一次性调试，直接 `battle.set("energy", 5)` 摆状态；由 `style_btn_probe.gd` / `hq_skill_reach_check.gd` / `nation_check.gd` 覆盖 |
| `debug_play_trace.gd`（+ `.uid`） | 逐 phase print「卡在哪一步」 | 一次性调试，纯 print；AI 整局由 `ai_plays_via_port.gd` / `play_like_human.gd` 覆盖 |
| `align_probe.gd`（+ `.uid`） | 第十九轮叠线对齐诊断图 | 一次性探针；由 `align_audit.gd`（矩形量测）+ `align_shot.gd`（截图）+ `rule_overlay.py` 覆盖 |
| `fx_leak_probe.gd`（+ `.uid`） | 第十九轮 `order_fx` 子节点泄漏探针 | 一次性探针；被 `fx_leak_check.gd`（124 项断言）完全覆盖 |
| `right_col_probe.gd`（+ `.uid`） | 第十九轮右栏矩形两两判交 print | 一次性探针；被 `cast_check.gd` `[6b]/[6c]`（preflight 正式项）覆盖 |

另外清掉了被 `.gitignore` 忽略的本地缓存 `tools/__pycache__/`（8 个 `.pyc`）与 `tools/_m4/__pycache__/`（2 个 `.pyc`），不入库。

> 更完整的删除前引用检查（每个文件在 docs / logs / 脚本里的命中位置）见 `docs/第二十六轮-tools清理.md` §3。
