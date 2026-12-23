# 第二十九轮：UI 读层迁移到 BattleView（P0 + board_view / board_layout）

工作副本：`C:\Users\LD\Desktop\资料\whk\test\M4-preview`（未动主工作区，未 commit/push，未跑全量 `run_tests.bat`）。
`src/core/battle_view.gd` 与 `docs/snapshot-schema.md` 零改动；只读调用现有 getter。

## 改法与范围

- 6 个文件顶部各加一行 `const BattleViewScript := preload("res://src/core/battle_view.gd")`。
- 每个读 `sheet` 的函数入口建一次 `var v := BattleViewScript.of(sheet)`；函数签名、`sheet` 参数名、文案、顺序、分支全部不变。
- 写节点 / 调 core / 调 `screen.turn_ctl` 的逻辑未动；`sheet` 仍原样传给其它函数的地方未动。
- 共替换 36 处 getter 调用（`v.xxx(`），6 个源文件 diff：+60 / −52 行（含新增 const 与 `var v` 行）。
- 改后 6 个文件 `--check-only` 全部 exit 0；6 个文件里已无 `sheet.get(` / `sheet[` 读取（只剩 `battle_hud.gd:34` 的注释）。

| 文件 | 行数 前→后 | diff +/- | 改动的函数 → getter |
|---|---|---|---|
| `src/ui/battle_hud.gd` | 120→124 | +14 / −10 | `_refresh_hud`: `enemy_hand`→`v.enemy_hand()`；`energy/max_energy/enemy_energy/enemy_max_energy`→`v.energy()/v.max_energy()/v.enemy_energy()/v.enemy_max_energy()`（去 `int()`）。`_refresh_field_zone`: `fields.player`→`v.fields_of("player")`。`_refresh_fields`: `fields.player/enemy`→`v.fields_of(...)`；`equips.player/enemy`→`v.equips_of(...)`。`_refresh_counters`: `counter_count.player`→`v.counter_count_of("player")`；`counter_slots`→`v.counter_slots()`。 |
| `src/ui/battle_skills.gd` | 90→93 | +7 / −4 | `_hq_skill_of`: `player_hq_abilities`→`v.player_hq_abilities()`；`active_used.player`→`v.active_used_of("player")`；`energy`→`v.energy()`。`_skill_flash`: `lines`→`v.lines()`（仍传给 `_board_view.call("unit_center", ...)`）。 |
| `src/ui/battle_nation.gd` | 261→255 | +17 / −23 | `_nation_id`: `nation.player.id`→`v.nation_of("player").get("id","")`。`_refresh_nation`: `nation.player`→`v.nation_of("player")`；两个流派按钮参数 `_style_skill(st,"a"/"b")`→`v.style_of("player","style_a"/"style_b")`。`_refresh_payoffs`: `st.payoffs`→`v.payoffs_of("player")`。`_on_payoff_hover` / `_nation_charge_now`: `nation.player.charge`→`v.nation_of("player").get("charge",0)`。`_on_style_hover` / `_try_style`: `_style_skill(pack, ...)`→`v.style_of("player", "style_a" if ... else "style_b")`。 |
| `src/ui/battle_overlays.gd` | 237→240 | +9 / −6 | `_update_choice`: `pending_choice`→`v.pending_choice()`；`active`→`v.pending_choice_active()`；`options`→`v.pending_choice_options()`。`_update_result`: 3 处 `outcome`→`v.outcome()`（入口建一次 `v`）。 |
| `src/ui/board_view.gd` | 802→804 | +5 / −3 | `refresh`: `lines`→`v.lines()`；`line_used`→`v.line_used()`；`line_capacity`→`v.line_capacity()`（`_line_used/_line_cap` 缓存与 `line_is_full()` 逻辑不变）。 |
| `src/ui/board_layout.gd` | 185→187 | +8 / −6 | `order_of`: `order`→`v.order()`（保留 `lst is Array` 判断与 `ordered_units(v.lines(), line)` 兜底）。 |

## 没迁的位置及原因

- `battle_hud.gd`：`fields` / `equips` 数组元素的 `id/name/turns` 仍用原 dict 读取（条目内字段，无对应 getter）；`screen._refresh_field_zone(sheet)` 仍传 `sheet`。
- `battle_skills.gd`：`_skill_of` 读 `screen.battle.active_skills_of(unit)`、`_cast_hq_skill` / `_pick_enemy_target` 走 battle API，非快照读取。
- `battle_nation.gd`：`_style_skill(state, which)` 保留原样（参数是 dict 不是 sheet；外部 `player_port.gd:588` 直接 `screen.call("_style_skill", st, which)`，`battle_screen.gd` 也有同名 delegate）；`st.get("id"/"charge_name"/"charge"/"max")` 仍从 `v.nation_of("player")` 的字典读（这些嵌套字段无专用 getter，`max` 的默认 6 保留）；`_refresh_payoffs(sheet, st)` 的 `st` 参数为保持签名保留（函数体已改用 `v.payoffs_of("player")`，参数变为未使用）；`screen.turn_ctl.call("input_allowed", sheet)`、`_on_payoff_pressed` 里 `use_nation_payoff` / `is_over()` / `_nation_charge_now()` 原样。
- `battle_overlays.gd`：`pending_choice` 的 `owner` / `source_name` 仍从 `v.pending_choice()` 字典读（`BattleView` 只有 `pending_choice_active()` / `pending_choice_options()`，无 owner/source_name 专用 getter）；`should_show_result` / `result_text` 仍传 `sheet` 给 `turn_ctl`。
- `board_view.gd`：`_render_line(line, sheet_lines, sheet)` / `unit_center_sheet(sheet, unit)` 里 `sheet` 传给 `_layout.order_of(sheet, line)`（已由 board_layout 内部建 `BattleView`，`sheet` 透传不改）；`_hq_of_line(sheet_lines, line)`、`_layout.ordered_units(sheet_lines, line)` 的参数是 `lines` 字典不是快照（且 `_render_line` 的 `sheet` 为空时走这条兜底），保留 `sheet_lines.get(...)`；`unit_center(unit, lines)` 同理。
- `board_layout.gd`：`ordered_units(sheet_lines, line)` 收的是 `lines` 字典，保留原样。
- `legal_*`（`legal_targets/legal_moves/legal_attacks/legal_deploy_targets`）：这 6 个文件里没有读取它们的代码，无需处理；`BattleViewScript.of(sheet)` 对带 `legal_*` 的 sheet 照常可用（`UI_EXTRA_KEYS`）。

## BattleView getter 与旧 `sheet.get` 的语义差异（重要）

对**合法快照**（`BattleView.validate()` 通过、`TOP_TYPES` 成立）逐项等价；差异只出现在快照缺 key / 类型不符的手造 sheet 上。本次没有为迁就这些差异去改 getter，也没有改变真实快照下的行为：

1. `battle_hud._refresh_counters` 的 `counter_slots`：旧 `int(sheet.get("counter_slots", 3))` 缺 key 时兜底 **3**；`v.counter_slots()` 返回 `_int("counter_slots")`，缺 key 或非 int 时兜底 **0**。真实 `snapshot()` 恒有 `counter_slots = 3`（`snapshot_schema_test` [3] 锁住），实际等价；仅「缺 key 的局部 sheet」会从 `n/3` 变成 `n/0`。旁注：范围外的 `battle_targeting.gd:445-446` 仍用 `sheet0.get("counter_slots", 3)`，本轮未动。
2. `battle_hud._refresh_hud` / `battle_skills._hq_skill_of` 的 `energy`、`max_energy`、`enemy_energy`、`enemy_max_energy`：旧写法包了 `int(...)`，对 float/数字字符串会做强转；getter 只接受 `TYPE_INT`，其它类型返回 0。合法快照里它们是 int（`TOP_TYPES`），等价。
3. `battle_hud._refresh_counters` 的 `counter_count`：旧 `int((sheet.get("counter_count", {}) as Dictionary).get("player", 0))` 对 float/字符串可强转、`counter_count` 非 Dictionary 时会崩；`v.counter_count_of("player")` 只认 int，否则 0，且非 Dictionary 时返回 0 不崩。合法快照等价（player 为 int）。
4. `battle_overlays._update_choice` 的 `active`：旧 `bool(pc.get("active", false))` 是 GDScript 真值转换（如 `1`、非空串算 true）；`v.pending_choice_active()` 只认 `TYPE_BOOL == true`。合法快照 `active` 为 bool，等价。`options`：旧 `pc.get("options", [])` 非 Array 时会在 `opts.is_empty()` / `opts[i]` 处出错；`v.pending_choice_options()` 非 Array 返回 `[]`（更安全）。
5. `board_layout.order_of`：旧仅判 `od is Dictionary`；新 `v.order()` 恒为 Dictionary（坏值→`{}`）、`v.lines()` 坏值→`{}`，仍走 `ordered_units(lines, line)` 兜底，且不会在 `lines` 非字典时崩。注意**没有**改成 `v.ordered(line)`：`ordered()` 在 `order` 缺该线时返回 `[]`，而旧逻辑会回退到从 `lines` 过滤非 HQ 单位，这里保留了回退语义。合法快照两条路径结果一致。
6. `battle_nation._refresh_payoffs(sheet, st)`：`payoffs` 现在从 `sheet` 的 `nation.player.payoffs`（`v.payoffs_of("player")`）读，而非入参 `st`。库内唯一调用链是 `_refresh_nation` 把 `v.nation_of("player")` 当 `st` 传来，两者同一份对象，等价；若有外部直接 `_refresh_payoffs(sheet, 另一份 st)` 才会不同（全仓 grep 未发现这种调用）。`st` 形参保留以不改 delegate 签名，函数内不再使用（仅 GDScript 未用参数告警，不影响 `--check-only`）。
7. `battle_nation` 的 `style_of` 替换：`v.style_of("player", "style_a"/"style_b")` 与 `screen._style_skill(v.nation_of("player"), "a"/"b")` 等价（都取 `nation.player.style_a/style_b`，非 Dictionary 归 `{}`）。`_style_skill` 本身保留原样，外部调用不受影响。
8. `battle_nation` 的 `nation` 非 Dictionary / `nation.player` 非 Dictionary：旧代码 `as Dictionary` 后直接 `.get` 会运行时报错；新 `v.nation_of("player")` 返回 `{}`（`id=""`、`charge=0`、`max` 走默认 6）不崩。合法快照等价。
9. 容器 getter 零拷贝：`v.lines()` / `v.line_used()` / `v.line_capacity()` 返回的就是 `sheet` 里的同一容器，`board_view` 缓存引用与旧行为一致；没有任何 getter 结果被写回或 duplicate。
10. 未发现 getter 返回「与合法快照实际值不符」的情况。

## 测试结果（headless，逐个 `--headless --path . --script res://tests/<x>.gd`）

| 测试 | 结果 |
|---|---|
| `tests/ui_snapshot_test.gd` | `CHECKS=29 FAILS=0 EXPECTED=29` PASS（exit 0） |
| `tests/ui_board_view_test.gd` | `CHECKS=21 FAILS=0 EXPECTED=21` PASS（exit 0） |
| `tests/ui_board_flow_test.gd` | `CHECKS=19 FAILS=0 EXPECTED=19` PASS（exit 0） |
| `tests/ui_fx_test.gd` | `CHECKS=12 FAILS=0 EXPECTED=12` PASS（exit 0） |
| `tests/ui_turn_flow_test.gd` | `CHECKS=16 FAILS=0 EXPECTED=16` PASS（exit 0） |
| `tests/ui_play_flow_test.gd` | `CHECKS=15 FAILS=0 EXPECTED=15` PASS（exit 0） |
| `tests/ui_hand_flow_test.gd` | `CHECKS=22 FAILS=0 EXPECTED=22` PASS（exit 0） |
| `tests/battle_view_test.gd` | `CHECKS=51 FAILS=0 EXPECTED=51` PASS（exit 0） |
| `tests/snapshot_schema_test.gd` | `CHECKS=44 FAILS=0 EXPECTED=44` PASS（exit 0） |
| `tests/story_test.gd` | `CHECKS=89 FAILS=0 EXPECTED=89` PASS（exit 0） |
| `tools/story_flow_check.gd` | `STORY FLOW: CHECKS=7 FAILS=0` + `PASS`（本次 exit 0，无 leak 警告） |

- 6 个改动文件逐个 `--headless --path . --check-only -s res://src/ui/<x>.gd` 全部 exit 0。
- `story_test` 第一次跑时 `CHECKS=78 FAILS=1`：同副本内别的协作者正在写 `src/core/story_rules.gd` / `src/ui/battle_screen.gd`，当时 `battle_screen.gd:188` 的 `StoryRules` 尚未进全局类缓存（`Identifier "StoryRules" not declared`），与这 6 个文件无关；对方落盘/导入后重跑即 `CHECKS=89 FAILS=0` PASS。日志里的 `ERROR: Parse JSON failed. Error at line 0: Unexpected character` 是 `story_test.gd:238` 故意喂坏 JSON 的预期输出，不影响 exit 0。
- 未跑 `run_tests.bat` 全量（按要求留给 lead）；本轮期间副本里 `battle_screen.gd`、`battle.gd`、`story_screen.gd`、`story_chapters.json`、`ui_text.json`、`tools/preflight.ps1`、`src/core/story_rules.gd`、`tests/_probe_tmp.gd` 另有他人改动，非本报告范围。
