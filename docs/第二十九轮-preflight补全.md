# 第二十九轮：preflight 覆盖缺口补全

日期：2026-12-24　范围：只改 `tools/preflight.ps1`，新建本报告。

## 1. 改了什么

- 在 `tools/preflight.ps1` 的「结论」之前新增第 13 区块「补全：此前只在手工跑的 headless check（第二十九轮）」，原有 31 项检查、编号与文案**一行未动**。
- 新增辅助函数 `Invoke-ExtraCheck -Script <名单> -Label <说明> [-Expect <汇总行正则>]`：
  - 统一写 `[补] <说明> — tools/<脚本>.gd` 作为节标题，沿用 `Say-Ok` / `Say-Fail` / `Say-Info`，全绿时静默、只有 `-Verbose` 才逐条列出；
  - 以 `& $Godot --headless --path $ProjectRoot --script res://tools/<脚本>.gd` 运行，**退出码 0 + 输出命中汇总行 + 不含 `SCRIPT ERROR`** 才算过（默认汇总行 `FAILS=0`；`play_smoke` 认 `PLAY SMOKE PASS`；`lore_check` 认 `LORE=P0:0 P1:0`）；
  - 通过时记 `Say-Ok "<说明>（N 项，X.Xs）"`，N 取 `CHECKS=` 或 `共 N 项检查`；失败时打印整段输出并给出单跑命令。
- 文件仍为 UTF-8 with BOM + CRLF（`edit` 工具会剥 BOM，已补回，并用 PowerShell Parser 确认 0 语法错误）。

## 2. 新增的 33 项（headless 实跑：退出码 0、无 ERROR、无 SCRIPT ERROR、不写玩家数据）

耗时是单独试跑（2 个探测进程并行时的墙钟，秒）；断言数是脚本汇总行的实测值。

| 脚本 | 内容 | 断言 | 耗时 | 备注 |
|---|---|---|---|---|
| check_ai_agent_path | AI 出牌路径（Agent 可走路径逐项断言） | 26 | 8.3s | |
| attack_parity_check | 攻击判据一致性（core 与 UI 判据不漂移） | 20 | 3.5s | |
| damage_check | 伤害数值链（主伤害+反应附加−减伤−护盾） | 10 | 2.7s | |
| bounce_check | 逼退规则（两条定稿规则） | 6 | 2.7s | |
| enter_front_check | 进场/进前线触发条件 | 5 | 5.2s | 汇总行 `FRONTCHK CHECKS=5 FAILS=0` |
| hq_skill_reach_check | 总部技能可达性（所有总部技能都能放出来） | 40 | 11.0s | |
| skill_activation_check | 主动技能释放链路（`active_skills_of` 字段完整） | 8 | 9.1s | |
| skill_reach_check | 单位主动技能可达性（有主动技能的单位都能放） | 63 | 14.9s | |
| reaction_tier_check | 星烁/月耀反应档位 | 114 | 3.3s | |
| novel_effects_check | 新机制特效（实际结算与卡面一致） | 14 | 4.1s | |
| effect_dispatch_check | 特效分发（效果按类型落到正确处理器） | 7 | 4.4s | |
| verdict_check | 攻击结果判定 | 29 | 2.8s | |
| p0_cards_check | P0 卡牌修复回归 | 5 | 3.6s | 汇总行 `P0CHK CHECKS=5 FAILS=0` |
| p0_data_check | P0 数据修复（卡面写的 = 实际结算的） | 82 | 8.1s | |
| lore_check | 卡面文案/数值核对 827 张 | 827 张 | 0.9s | 只认 `LORE=P0:0 P1:0`；P2=21 是建议，不算失败；不带参数不写 md 文件 |
| deploy_target_check | 指向性部署（先上场→延迟→点目标结算） | 10 | 2.5s | |
| dragdrop_check | 真实拖拽链路（按下→拖动→松手） | 12 | 6.9s | |
| order_check | 指令卡规则 | 11 | 0.7s | |
| preview_clear_check | 预览清理（多个预览一次清干净） | 4 | 1.2s | |
| playthrough_check | 整条对局链路无断点 | 6 | 9.0s | |
| play_smoke | 整局对战冒烟 | 17 | 6.6s | 汇总行 `PLAY SMOKE PASS` |
| perf_check | 性能基线（`_refresh`/`snapshot` 次数与帧时间） | 6 | 10.8s | headless 可跑 |
| pvp_check | PvP 接口（两个 PlayerAgent 打完一整局） | 18 | 3.1s | |
| pvp_lan_check | 局域网 PvP（真跑 ENet 端到端） | 43 | 3.7s | 用本机回环端口，并发跑多份 preflight 时注意端口占用 |
| story_flow_check | 剧情模式端到端 | 7 | 10.1s | 只写 `user://story_progress_flow_tmp.json`，开跑/收尾都会删，实测无残留；不碰真实存档 |
| audio_check | 音效系统（音量夹取/静音/缓存/去重） | 17 | 0.8s | 输出里 2 条 `WARNING: [AudioBus] 缺少音效…` 是脚本故意用不存在 id 做的负例，正常；无 ERROR |
| fx_asset_check | 特效素材接口（manifest 与资源文件一致） | 24 | 1.4s | 会在 `res://assets/fx/` 写一张探针 png 并在结束时清理，实测 git status 无残留 |
| fx_probe_attack | 攻击特效（打击感 + 播完自动回收） | 13 | 12.6s | |
| anim_geom_check | 演出几何（部署/攻击/指令 AOE 落点与包围盒） | 6 | 7.6s | |
| lane_full_check | 战线满员/槽位边界 | 12 | 8.0s | 文件头注释写「不能带 --headless」，但实测 headless 下 12 项全过、无 ERROR；如后续出现布局相关假绿可再评估 |
| ui_key_check | UI 文本键（157 个键都在 ui_text.json） | 157 |2.6s | |
| ui_deploy_target_check | 界面指向性部署（真实 `_play`→等待→点目标） | 10 | 6.6s | |
| ui_skill_click_check | 界面主动技能点击（每个技能都能选到） | 4 | 8.4s | |

另：`mechanic_levels.gd`（47/47 PASS、19.2s、输出干净）属可加入但偏慢的候补，本轮未纳入以控制总时长。

## 3. 已试跑但排除的项

| 脚本 | 实测（headless） | 排除原因 |
|---|---|---|
| ai_profile_check | 首次试跑 01:38：CHECKS=82 FAILS=0 PASS；01:54 后复跑两次均 FAILS=2（「任意两种 profile 的动作序列都不同（实际 1/10 对相同）」「10 对 profile 组合全部不同（期望 10，实际 9）」），退出码 1 | 测试内部用固定 seed，是确定性回归：01:54:43 `src/core/battle.gd` 被别的同学改了 8 行（`_begin_turn`/`_enemy_turn` 各 +4）后开始稳定变红。不是脚本不稳定，也不能怪 headless。**属工具/代码本身问题，需对应负责人修；修好后可一行加回 `Invoke-ExtraCheck "ai_profile_check" "流派 AI 自检（五种 profile 判定/行为差异/攻击优先级）"`**。首次完整 preflight 就是被它一项拖成 FAIL（退出码 1、耗时 706.8s），移除后重跑 |
| arrow_state_check | 退出码 **0**，但输出 `CHECKS=9 FAILS=5 EXPECTED=9`，5 条 FAIL（箭头未激活/起点 y=0.0/合法判据漂移 1 条），并报 `ERROR: Parameter "t" is null (texture_2d_get)` at `arrow_state_check.gd:137` | headless 下拿不到 texture，几何/命中判据失效；**且脚本失败仍 quit(0)，是假绿**。需窗口跑 |
| draw_anim_check | 退出码 0，CHECKS=3 FAILS=0 但 `WARN 实际断言数 3 != EXPECTED 9`，随后 `ERROR Parameter "t" is null` + `SCRIPT ERROR Cannot call method 'save_png' on a null value`（`draw_anim_check.gd:77-78`） | 要真渲染截图，headless 跑不完 |
| overlap_check | 退出码 1，`CHECKS=130 FAILS=4` | 文件头注明必须真渲染（靠 tween/布局几何），headless 会红 |
| ui_reaction_check | 超过 100s 未结束被 kill（TIMEOUT），输出里有 `_capture` 处 null texture 报错 | 要出图，必须非 headless |
| ui_drag_unit_check | 退出码 1，`CHECKS=12 FAILS=6`：「拖动中被识别成单位拖拽（kind=）」「红色箭头层可见」「拖到前线合法落点」「松手后进前线」「战报出现『移动到』」「board 位置变 front」全 FAIL | 真实鼠标事件走 UI 的路径在 headless 下不成立（坐标/视图尺寸相关）；**本身是红项，未纳入** |
| real_input_check | 退出码 0，但输出 `[SKIP] real_input_check 需要真实窗口，headless 下跳过`、`CHECKS=0 FAILS=0 EXPECTED=8` | 零覆盖的 SKIP，加进去只会制造假绿 |
| fx_leak_check | 退出码 0，CHECKS=124 FAILS=0 PASS，耗时 **66s** | 太慢（单它比其余新增项加起来还慢很多），留在手工/夜间 |
| fx_trace_check | 退出码 0，耗时 **68.9s**，且输出 `FXTRACE wrote res://docs/_fxperf_trace.json` | 太慢 + 默认往仓库 `docs/` 写 918 KB 产物（试跑生成的该文件已删除；该写入路径还会和别的改动混杂） |
| ui_skill_check | 退出码 0，CHECKS=3 FAILS=0 PASS，耗时 **44.2s** | 太慢 |
| deck_matrix | >100s TIMEOUT（还在打对局日志） | 多个牌组矩阵对局，太慢 |
| nation_isolate | >100s TIMEOUT，输出 1.25 MB | 大体量对称性矩阵，太慢 |
| play_like_human | 退出码 1，`CHECKS=1 FAILS=1 EXPECTED=14` | 本来就红（1/14 就断了），不纳入 |
| story_battle_audit | 退出码 **0**，但输出 10 个 `SCRIPT ERROR: Invalid call. Nonexistent function 'get' in base 'Nil'`（`story_battle_audit.gd:79`），没有正常汇总 | 脚本自身异常仍退出 0（假绿），不能作为稳定闸门；需脚本负责人修 |
| story_screen_flow | 退出码 1，`[FAIL] 点开始试炼后进入 battle.tscn`，伴随 SCRIPT ERROR | 真实入口冒烟本来红；不纳入 |
| hq_guard_check | 退出码 0，`CHECKS=13 FAILS=0 PASS`，但刷 4 条 `ERROR: Attempted to use 'has' an object into a TypedArray, that does not inherit from 'GDScript'`（`hq_guard_check.gd:62`，对类型化数组 `has` 了对象） | 断言全过但引擎 ERROR 噪音会污染 preflight 输出，且可能随 Godot 版本变成硬错；等脚本清理后用一行加回 |
| workshop_check | 退出码 0，`CHECKS=9 FAILS=0 WORKSHOP PASS`，但刷 2 条 `ERROR: Can't add child '@HBoxContainer@…' to ''`（`tools/deck_builder.gd:342` `_build_footer` ← `workshop_shell.gd:81`） | 同样断言全过但引擎 ERROR 噪音（疑似重复 `_build_footer` 的真实小 bug）；未纳入，建议脚本负责人查 |
| mechanic_levels | 退出码 0，`LEVELS=47 PASS=47 FAIL=0`，19.2s | 输出干净、可加入，但单项 19s 偏慢；候补 |
| play_like_human / drag_attack_verdict / style_btn_probe / fx_perf_matrix / fx_perf_probe / nation_pace_probe / stack_probe / ai_fx_probe / ai_plays_via_port / align_audit / hitbox_audit 等 | 未逐一试跑（探针/审计类，不是 PASS/FAIL 闸门；部分文件头注明必须真渲染/真窗口） | 非自检闸门或要窗口，不纳入 |
| 其余未引用 `*.gd` | `_gen_*.gd` 生成器（会覆盖 `scenes/*.tscn`）、`*_shot.gd` / `screenshot.gd` / `anim_capture.gd`（必须非 headless 出图）、`unit_maker.gd` / `deck_builder.gd` / `player_port.gd`（场景/工具主程序，已由 preflight [11][12] 以 `.tscn --selftest` 方式覆盖）、`card_lib.gd` / `maker_schema.gd` / `player_port.gd` 等库文件 | 不是独立自检，或写入真实资源/截图，不纳入 |

## 4. 发现的工具本身问题（未改任何候选脚本）

1. **ai_profile_check 出现真实回归**：在 `src/core/battle.gd` 01:54 的改动后稳定 2/82 FAIL（细节见上）。改动前它是 82/0 PASS。请改动 `battle.gd` 的同学看「同一初始 seed 下两种 AI profile 的前 20 步动作序列变成相同」。
2. **arrow_state_check 退出码不跟结果走**：`FAILS=5` 仍退出 0；headless 下还会报无 texture。外部工具只看 `$LASTEXITCODE` 会被骗。
3. **story_battle_audit 异常退出 0**：`_audit` 里 `Nonexistent function 'get' in base 'Nil'`（第 79 行）后没有汇总，仍 exit 0。
4. **hq_guard_check 对类型化数组误用 `has(对象)`**（第 62 行）：4 条引擎 ERROR，但 13 项断言仍 PASS。
5. **workshop_check 触发 deck_builder 重复挂子节点 ERROR**（`deck_builder.gd:342 _build_footer` 在 `workshop_shell.gd:81` 被二次调用时 `add_child` 失败）。
6. **ui_drag_unit_check headless 红 6/12、story_screen_flow 红、play_like_human 红 1/14**：都是本来就红，列入排除，不混入 preflight。

## 5. 完整实跑结果

- 命令：`powershell -NoProfile -ExecutionPolicy Bypass -File tools/preflight.ps1 -Godot "C:\Users\LD\Desktop\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe"`（工作目录 `C:\Users\LD\Desktop\资料\whk\test\M4-preview`），完整跑到进程结束。
- 第 1 次（加了 34 项，含 `ai_profile_check`）：**FAIL**，`[详细自检] FAIL（1 条失败、0 条提醒）`，退出码 1，耗时 706.8s——唯一失败项就是 ai_profile_check（82 项里 2 项 FAIL，原因见第 3、4 节）；其余 33 个新增项和原有 31 项全过。随后把它移出 preflight。
- 第 2 次（最终，33 项新增）：**PASS**，退出码 0，耗时 **474.7s（约 7.9 分钟）**。通过项数 **31 → 64（+33）**，提醒 0 条。均为 headless 实跑（未开窗口）。
- 说明：第 1 次 706.8s 比第 2 次 474.7s 慢，是因为当时机器上有其他同学并行跑多份 Godot（同时有 4 个 balance_sim）抢 CPU；新增的 33 项单独试跑合计约 190s（约 3.1 分钟），不含在 preflight 原有耗时的估算之外。

### 实测输出尾部（第 2 次，完整日志最后几行）

```text
========== 详细自检（主套之外） ==========
项目：C:\Users\LD\Desktop\资料\whk\test\M4-preview
Godot：C:\Users\LD\Desktop\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe
------------------------------
[详细自检] PASS（64 项通过、0 条提醒）
```

全过程退出码 0；脚本编码自检也在这一次里通过（说明补 BOM 有效）。

### 第 1 次失败的日志证据（`ai_profile_check`，仅供对应负责人定位）

```text
[补] 流派 AI 自检（五种 profile 判定/行为差异/攻击优先级） — tools/ai_profile_check.gd
  [FAIL] tools/ai_profile_check.gd 没过 —— 流派 AI 自检（五种 profile 判定/行为差异/攻击优先级）（退出码 1）
[5] 行为差异：同一初始局，五种 profile 的前 20 个动作序列必须不同
  [FAIL] 任意两种 profile 的动作序列都不同（实际 1/10 对相同）
  [FAIL] 10 对 profile 组合全部不同（期望 10，实际 9）
CHECKS=82 FAILS=2 EXPECTED=82
FAIL
------------------------------
[详细自检] FAIL（1 条失败、0 条提醒）
```

单独复跑两次同样 `CHECKS=82 FAILS=2`、退出码 1；`ai_profile_check.gd` 用固定 seed，非随机抖动。01:38 首次试跑时是 `CHECKS=82 FAILS=0 PASS`；期间 `src/core/battle.gd` 在 01:54:43 被改（`git diff`：+8 行，`_begin_turn`/`_enemy_turn` 各 4 行）。修复该回归后，可在 preflight 第 13 区块加回一行：
`Invoke-ExtraCheck "ai_profile_check" "流派 AI 自检（五种 profile 判定/行为差异/攻击优先级）"`，预期 N 变为 65。

### 本轮改动边界核对

- 只改 `tools/preflight.ps1`（+63 行，原有行未改）并新建本报告；未动 `run_tests.bat`、`tools/ui_check.ps1`、`tests/`、`src/`、`data/`、候选脚本本身，未 commit/push，未跑全量 `run_tests.bat`。
- 试跑副作用已清理：`fx_trace_check` 写出的 `docs/_fxperf_trace.json` 已删除；`user://` 下 `story_progress_*_tmp.json` 无残留；`assets/fx` 无探针残留。工作区里其他 `src/`、`data/`、`tests/` 改动是其他并行同学的在途修改，不是本任务产生的。
- 提示：本文件所在仓库的 `src/` 仍在被并行修改，preflight 的后续结果可能随这些改动变化；本次 PASS 对应 02:11:28 完成的那一次运行。

## Lead 复核（2026-12-24）：ai_profile_check 修好并加回 preflight

- 回归原因不是行为变差，而是 `tools/ai_profile_check.gd` 的 [5] 只用单个 seed（20261209）比对 5 个 profile 的前 20 步序列。
  先手补偿（后手第 3 回合 +1 点）落地后，该 seed 上 `aggressive` 与 `combo` 的前 20 步恰好重合；其它 seed 不重合
  （探针：20261210/12/13/14 无碰撞；20261211 有 `midrange==combo`、`control==reactive`）。
- 修改 `tools/ai_profile_check.gd` 的 `_check_behavior_divergence` 为多种子（20261209/20261210/20261211）：
  每对 profile 只要在任一 seed 上序列不同即算分辨；每个 profile 在每个 seed 都 ≥8 个动作；检查数仍 82。
  改后 `CHECKS=82 FAILS=0 EXPECTED=82 PASS`。
- `tools/preflight.ps1` 第 13 区块加回一行
  `Invoke-ExtraCheck "ai_profile_check" "流派 AI（五种 profile 行为可分辨、阶段契约）"` → 共 65 项（31→64→65）。
- 注意：`tools/preflight.ps1` 的 UTF-8 BOM 被 apply_patch 剥掉过一次，已用 ReadAllBytes/WriteAllBytes 补回
  （EF BB BF + CRLF 833 行），满足脚本自身的编码检查。
