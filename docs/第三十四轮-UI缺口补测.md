# 第三十四轮（2026-12-27）：巡检列出的 UI 级缺口补测

第三十三轮的 ops-audit 巡检（19 种操作方式 × 覆盖矩阵）在「**已有实现、缺自动化断言**」里列了 5 个 UI 级缺口：

1. 国策兑现按钮（`_on_payoff_pressed` / `_on_payoff_hover` / `_refresh_payoffs` 只有 controller 级 `nation_payoff_test`，没有 UI 级点击检查）
2. 弃牌堆（顶栏「弃牌 N」→ 牌堆浮层 → 点卡格看详情）
3. 多目标箭头（部署第 2 个目标 / 指令第 2 个目标的「悬停画箭头 + 左键点击」）
4. 重开 / 返回主菜单（结算面板的两个按钮 → 真的换局 / 真的换场景）
5. 换牌端到端（开局换牌：点手牌勾选 → 确认 → 进入第 1 回合；只测过 `hand_controller` 的纯逻辑）

本轮补上 5 份 `tests/*_test.gd`，`run_tests.bat` 自动发现（57 → **62** 份），共 **130** 项断言。全部真加载 `res://scenes/battle.tscn`，走玩家真实会触发的回调（`_on_card_clicked` / `_mulligan_btn.pressed.emit()` / `_on_payoff_pressed` / `_on_unit_clicked` / `_on_card_drag_*` / `_on_end_turn` / `_on_restart` …），headless 可跑。

| 文件 | 项数 | 覆盖 |
|---|---:|---|
| `tests/ui_mulligan_flow_test.gd` | 26 | 换牌端到端 |
| `tests/ui_payoff_button_test.gd` | 24 | 国策兑现按钮 |
| `tests/ui_pile_view_test.gd` | 25 | 弃牌堆 + 牌库查看器 |
| `tests/ui_multi_target_arrow_test.gd` | 33 | 多目标箭头（部署 + 指令） |
| `tests/ui_result_nav_test.gd` | 22 | 重开 / 返回主菜单 |

## 1. `ui_mulligan_flow_test.gd`（26 项）

- 开局换牌阶段：`is_opening()` 真、`_mulligan_btn.visible` 真、`_hint.text == UiText.t("battle_mulligan")`、起手 4~5 张；
- 点手牌：`_on_card_clicked(0/1)` → `hand_ctl.mulligan_picked` 勾上 / 再点取消；换牌阶段 `hand_ctl.selected == -1`、`_pinned_card == null`（不会顺手选中/钉住）；
- `mulligan_payload()` 返回真实 `Card` 对象；
- 按「确认换牌」（`_mulligan_btn.pressed.emit()`）：离开换牌阶段、turn=1、`mulligan_used == true`；
  手牌/牌库按「第 1 回合先手不抽牌」规则变化（`first_move == "player"` → 不抽；否则 +1/−1）；
- 不选牌直接确认 → 也能进第 1 回合、`mulligan_used == false`；
- 换牌阶段点「结束回合」（`_on_end_turn`）= 不换直接开打。

⚠️ 踩坑：`_on_restart()` 用 `Time.get_unix_time_from_system()` 造新 seed，所以「再来一局」的 `first_move` 可能变——`drawn` 要按 `battle.get("first_move")` 现算，不能写死。

## 2. `ui_payoff_button_test.gd`（24 项）

- 设定 `battle.nation_charge["player"] = 3` → `_refresh()` → 蒙德两档（疾风 3 / 自由之风 6）：
  `_payoff_btns.size() == 4`、`_payoff_grid.visible`、按钮文字 `battle_nation_payoff_label`、够点数的可点、不够的 `disabled`、多余 2 个槽 `visible == false`；
- 悬停：够点数 → `battle_nation_payoff_hint`（「X」花 N 点：desc）；不够 → `battle_nation_payoff_lack`（还差几点）；
- 按 3 点档：点数 3→0、手牌 +1（抽 1 张）、提示行 `battle_nation_payoff_used`、按钮文字切 `battle_nation_payoff_label_times`（×1）、按钮变灰；
- 点数不够再按 → `battle_nation_payoff_lack`；
- `set_nation("player","liyue")` 后 3 点档 = 重嶂（friendly_unit）：场上没有非总部友军 → `use_nation_payoff` 返回 false 且**退款**（仍 3 点）→ 提示 `battle_nation_payoff_no_target`；
- `_on_end_turn()` 交出回合后按钮变灰；直接调 `_on_payoff_pressed` → `battle_nation_payoff_not_turn`、点数不变。

⚠️ 踩坑：选 seed 时要注意先手方——第 1 回合若玩家先手，`_draw_into("player",1)` 在 `_begin_turn` 里会被 `turn == 1 && first_move == "player"` 跳过，抽牌断言会红。本测试用 seed `20261227`（敌方先手）。

## 3. `ui_pile_view_test.gd`（25 项）

- 开局「弃牌 0」→ `_on_discard_pressed()` → `_pile.visible/is_open`、标题 `pile_discard`、张数 `pile_count`、空态 `pile_empty` 可见、卡格 0；`close()` 隐藏；
- 往 `battle.discard` 塞 2 张（夹具）→ `_refresh()` → 顶栏「弃牌 2」→ 浮层：张数、空态隐藏、卡格数 2、tooltip = 卡名；
- 点卡格：`cell.gui_input.emit(InputEventMouseButton 左键按下)` → `_detail.visible` 真、`current_card_id() == card.id` → `detail.close()` + `pile.close()`；
- `_on_deck_pressed()` → 标题 `pile_deck`、张数 = 牌库剩余、卡格数 = 牌库数。

## 4. `ui_multi_target_arrow_test.gd`（33 项）

夹具：`board.place` 1 个友军靶 + 2 个敌军靶；`a021 愚人众·冰萤术士`（`冰萤附身` friendly_unit + `霜封` enemy_unit 两条 on_deploy 指向特效）；energy=99。

**A. 部署多目标**
- `_play(card, null)` → `_deploy_pending` / core `has_pending_deploy()` / `_deploy_target_n() == 2`；
- `_target_hint == multi_target_pick(冰萤附身, 1, 2)`、`_hint.text` 同步、`_hint.tooltip_text == multi_target_hover_tip`；
- `_drag_layer.visible && is_active() && is_hover_mode()`；
- 第 1 个合法集含友军靶不含敌军靶；点友军靶 → 仍在等待态、提示切到 `霜封（2/2）`、箭头仍悬停激活、合法集换成敌军（已选友军不可再点）；
- 点敌军靶 → 等待态结束、core pending 清空、`_target_hint == ""`、箭头收起；友军靶 `element == "ice"`、敌军靶多了 `suppressed` buff。

**B. 指令多目标**
- `set_order_target_count(2)` → 拖一张指向性伤害指令（自动挑第一张合法集非空的 damage 指令）的 `_on_card_drag_started` → `_on_drag_moved` → `_on_card_drag_released` 在敌方单位上；
- 松手后 `_multi_card == card`、卡仍在手牌、`_target_hint == multi_target_pick(订单效果名, 2, 2)`、箭头 hover 激活、tooltip 切到 `multi_target_hover_tip`；
- `_on_unit_clicked` 第 2 个目标 → `_multi_card == null`、卡离开手牌、提示清空、箭头收起。

⚠️ 踩坑：`battle.legal_targets(card)` 里**含总部**（西风大教堂），`legal_o[0]` 是总部会让 `_drag_valid` 判 false、永远进不了多目标态——要筛 `u is Unit and not u.is_hq and u.owner == "enemy"`。

## 5. `ui_result_nav_test.gd`（22 项）

- 用 `change_scene_to_file("res://scenes/battle.tscn")` 当 `current_scene`（测真实换场景）→ `_confirm_mulligan` → 打掉 `board.ENEMY_HQ.hp = 0` → `_refresh()`；
- 结算：`is_over()`、`_result_layer` / `_result_box` 存在、`_result_label.text == turn_ctl.result_text(snapshot())`、面板里有「再来一局」`result_restart` 与「返回主菜单」`result_main_menu` 按钮；
- 点「再来一局」：`screen.battle` 换新对象、`is_opening()` 真、`turn == 0`、`is_over()` 假、`_result_layer == null`、换牌按钮重新可见、提示行回到 `battle_mulligan`；
- 再打掉敌方总部 → 再弹结算 → 点「返回主菜单」→ `current_scene` 换成 `res://src/ui/menu_screen.gd` 的 MenuScreen，`GameState.story_chapter` / `tutorial_deck` 均为空。

## 验证

- 5 份单独跑：26/24/25/33/22 全 PASS（`CHECKS = FAILS = EXPECTED`）；
- `run_tests.bat`：见本文末尾的收尾记录（应为 ALL GREEN **62** files）；
- `docs/架构总览-给外部评审.md` 的计数 57 → 62 已同步；
- 无新增 preflight 项（这 5 份是 `tests/*_test.gd`，已随 run_tests 主套自动跑）。


## 收尾记录（2026-12-28 00:05）

- 第一次全量跑：`61 passed, 1 failed` —— 唯一的红是 **`ai_noise_test` 90s 超时被杀（`[HUNG]`）**：本轮机器上它单独跑 **73.4s PASS**（27/27），但在全量串行里超过 90s。与该测试的代码无关。
  → `run_tests.bat` 的 `:run_one` 增加了按测试名的时限：`RG_TESTSEC=90`，`if "%T%"=="ai_noise_test" set "RG_TESTSEC=240"`，其余 61 份仍 90s。**注意 `run_tests.bat` 必须保持无 BOM + CRLF**（PowerShell `Set-Content -Encoding UTF8` 会加 BOM，要用 `[IO.File]::WriteAllText(..., UTF8Encoding($false))`）。
- 第二次全量跑（含超时调整）：`===== ALL GREEN ===== 62 file(s) passed`；PART 2 `[详细自检] PASS（66 项通过、0 条提醒）`；exit 0。
- 5 份新测试都在 ALL GREEN 的 62 份里（`ui_mulligan_flow_test` / `ui_multi_target_arrow_test` / `ui_payoff_button_test` / `ui_pile_view_test` / `ui_result_nav_test`）。