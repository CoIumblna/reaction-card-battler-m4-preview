# 第三十八轮（2026-12-29）：孤儿 effect 清理

用户 m59458 问「436 条孤儿是啥？」，解释后同意清理（m59459「同意」）。

## 1. 口径与数字

- `data/tables/effects.json` 原 1395 条。`cards.json` 的 `abilities[]` / `effect` 字段都不引用的 **436** 条。
- 其中 **21** 条仍被别的表引用：`hqs.json` 的 7 个总部主动技能 `hq_*` + `nations.json` 的 14 条国情 `nat_*_a/b`。
- 另有 **1** 条 `mobilize` 被 `keywords.json` 引用（关键词表，不是 effect 引用，但保留了）。
- 真正无人引用：**414** 条 → 本轮删除。
- 删后 effects.json：**1395 → 981** 条（703,381 → 544,337 字节）。
- 删的 414 条组成：`ord_ao*` 271、`hc*` 43、`ord_o*` 10、`sk_s*` 9、杂项 81（`act_*`/`deploy_*`/`death_*` 模板、`afrika_korps`、`greyhound`、`kfm1`、`pincer_*`、`fld_dev_*` 7 条旧研发牌、`heavy_armor_1/2`……）。
- 它们大多是数据重写（第 20/28/36 轮）后旧版 effect 的残留：334 条与现存卡同名但卡已指向新 id（如 `ord_ao156` → 卡 `f15` 现在用 `fld_f15`），81 条连同名卡都没了。

## 2. 连带改的测试夹具

删掉后 `tests/effect_test.gd` / `tools/target_check.gd` / `tools/p0_data_check.gd` / `tools/unit_maker.gd` 里当夹具用的 id 失效，改成语义等价的有效 effect：

| 旧 id | 新 id | 语义 / 断言调整 |
|---|---|---|
| `front_pressure` | `lk_a032_2` | 同 on_enter_front / all_enemy / deny_draw 1 |
| `hq_barrage` | `hq_inazuma` | 同 active / enemy_unit / damage 4 / cost 2 / once_per_turn |
| `engineer_battalion` | `sk_g009` | adjacent_friendly / stat_mod 2 / attack |
| `greyhound` | —（已无 condition=self_in_front 的现存特效） | 改直接对 `engine._applies` 断言条件语义（bd2/bd3 两条），叠加用 `sk_g009` + `sk_g018` = +3 |
| `heavy_armor_1` | `bulwark` | passive / self / reduce_damage 1 |
| `entrench` | `lk_a002_1` | passive / self / reduce_damage 2 |
| `afrika_korps` | `lk_a053_2` | on_enter_front / enemy_hq / damage 3 |
| `field_repair` | `lk_a015_1` | turn_start / self / heal 2（原 99）：断言改 10→12、29→30（钳上限） |
| `hq_fortify` | `fld_f21` | turn_start / friendly_hq / heal 1 |
| `shock_first` | `sk_g005` | `once: true`（can_fire_once 语义） |
| `hq_conscription` | `lk_a038_1` | active / self / add_card footman / cost 2（原 3 → 能量 5→3） |
| `sk_g060`（target_check） | `hc8` | on_deploy / enemy_unit / damage 3 |
| `deploy_suppress`（target_check） | `ks1` | on_deploy / enemy_unit / suppress 1 |
| `heavy_armor_1`（unit_maker selftest） | `bulwark` | 名字断言改「壁垒」 |

- `tests/effect_test.gd`：11 个 id 全换 + 三处数值断言（heal / cost）/ 文案更新；EXPECTED_CHECKS 仍 40 → 40/40 PASS。
- `tools/target_check.gd`：改 `hc8` / `ks1` 两个夹具。
- `tools/p0_data_check.gd` [A6]：断言从「sk_g060/sk_g038 定义必须留着」改成「已清掉」。
- `tools/unit_maker.gd` selftest：`heavy_armor_1` → `bulwark`。
- `tools/gen_cards.py`：老生成器仍内嵌旧 id 且会写 effects.json → 头部加「第三十八轮警示：勿重跑」，未改生成逻辑。

## 3. 没删的

- `hq_*` 7 + `nat_*` 14 + `mobilize` 1 = 22 条「卡不引用但还有别处引用」的，保留。
- 文档里历史提到旧 id 的（如 `docs/第二十一轮-*`、`docs/AGENT-MEMORY.md` 旧节）不改。
- `effects.json` 的 `unique/owner` 字段、`enemies.hydro_mage` 缺字段等其它债不在本轮。

## 4. 验证

- `tools/validate_data.gd`：共 0 条错误、0 条警告 —— 数据合法。
- `tools/lore_check.gd`：P0=0 P1=0 P2=0（827 张）。
- `tests/effect_test.gd` 40/40；`tools/target_check.gd` PASS；`tools/p0_data_check.gd` 82/82；`tools/unit_maker.tscn --selftest` 127 项 0 失败。
- `run_tests.bat`：ALL GREEN 69 files + preflight 66 项通过 0 提醒（见收尾记录）。
