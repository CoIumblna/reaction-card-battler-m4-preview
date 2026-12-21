# 第二十六轮 · fx_layer 拆分报告

## 结论

`src/ui/fx_layer.gd` 已从 **5013 行 / 128 个函数** 拆成 **6 个文件、继承链共享同一个 `self`**；`fx_layer.gd` 只保留 **162 行 / 29 个公开方法的同名同签名 thin delegate**。行为零变化：99 个非 delegate 函数的函数体逐字未改（脚本对比原始 `HEAD:src/ui/fx_layer.gd`，`missing=0`），节点命名、时长、颜色、偏移、层序全都不动。未新增 `class_name`，未改动任何允许范围外的文件，未 commit/push。

## 行数对照

| 文件 | 拆分前 | 拆分后 | 职责 |
|---|---:|---:|---|
| `src/ui/fx_layer.gd` | 5013 | **162** | 对外门面：29 个公开方法 thin delegate（`super.xxx()`） |
| `src/ui/fx_base.gd` | — | 690 | `extends Control`：常量、共享状态、舞台机制、粒子贴图缓存、通用绘制/文字/环工具 |
| `src/ui/fx_deploy.gd` | — | 490 | 国家部署特效 |
| `src/ui/fx_attack.gd` | — | 1405 | 攻击风格 / 彩蛋 / 国家攻击附加层 / 辉光 / 国别查表 / `warm_up` |
| `src/ui/fx_effects.gd` | — | 1148 | 通用对外演出：基础战斗反馈（伤害/治疗/护盾/攻击/死亡/附着/技能）/ 卡牌 / 横幅 / 反应 / 致命一击 / 连击 / HQ / 元素迸发 / 伤害预览 |
| `src/ui/fx_order.gd` | — | 1296 | 指令卡释放特效（国家底形 + 六种卡型叠加层 + 兜底） |
| **合计** | **5013** | **5191** | 增量来自各文件头注释（约 4 行 × 5）、facade 文档与 29 个 delegate 签名 |

## 继承链与零行为变化的依据

```
Control
 └─ fx_base.gd        共享状态 + 工具
     └─ fx_deploy.gd
         └─ fx_attack.gd
             └─ fx_effects.gd
                 └─ fx_order.gd
                     └─ fx_layer.gd   （仅 delegates）
```

- 所有 helper 用 `extends "res://src/ui/fx_*.gd"`，**没有 class_name**；外部 `load("res://src/ui/fx_layer.gd").new()` 拿到的仍是同一个 `Control` 实例。
- 继承而非组合，意味着 `create_tween()` / `add_child()` / `get_viewport()` / `self` 全部是原来的那一个对象；`_host` / `_stage` / `_enabled` / `emit_count` 语义天然不变。
- 父子依赖按调用图排序：父文件只调用自身或更早祖先的函数。原文件中真实跨域的依赖只有：
  - `_ring` → `_ring_panel`：把 `_ring_panel` 移入 base；
  - `damage/stat_change/heal/shield_break/shield/attack/death/attach/skill/card_draw/order_fx` → `_glow_pool` / `_hit_impact` / `attack_signature` 等攻击内部工具：这些公开实现放在 `fx_attack.gd` 之后的 `fx_effects.gd`（`order_fx` 在更后面的 `fx_order.gd`），父链上的攻击工具对它们可见；
  - `_host` 读取 `PREVIEW_META`：把 `const PREVIEW_META := "fxdmg_preview"` 移到 base（值不变，效果文件不再重复定义）；
  - `warm_up` 调用 `_glow_texture` / `_glow_material` / `_nation_of_card`：`warm_up` 实现移入 `fx_attack.gd`。
- 共享状态清点：
  - base：`NUM_LIFE/NUM_RISE/RING_LIFE/SLASH_LIFE/BANNER_LIFE/PARTICLE_LIFE/SHAFT_W/SHAFT_GLOW_W/PARTICLE_PX/HIT_RING_R/NUM_FONT/NUM_FONT_BIG/WARM_META/PREVIEW_META/ART_*`、`_enabled`、`_stage`、`emit_count`、`static _particle_tex_cache`；
  - attack：`SIGNATURES`、`CARDS_TABLE`、`static _nation_tbl_loaded/_nation_of`、`NATION_FX_Z`、`static _glow_mat/_glow_tex`；
  - order：`OVERLAY_SHAPES`、`NATION_ORDER_DEFAULT`。
- 舞台机制 `_with_stage` / `_end_stage` / `_host` / `_free_after` 原样留在 base；7 国 `_deploy_*`、`_atk_*`、`_sig_*`、`_order_*`、`_overlay_*` 的舞台用法一字未改，`_stage` 仍是同一成员。

## 每个新文件搬走的函数（原 fx_layer.gd 全部 128 个函数均已安置）

### `fx_base.gd`（30 个函数）
`_ready`、`_target_size`、`_fit_size`、`_particle_tex`、`set_enabled`、`clear_all_fx`、`is_enabled`、`_host`、`_with_stage`、`_free_after`、`_end_stage`、`_bar`、`_line_in`、`_bar_in`、`_fade_out`、`_float_text`、`_ring`、`_ring_slow`、`_burst`、`_poly_line`、`_stroke`、`_sparkle`、`_rays`、`_ring_panel`、`_disc`、`_pill`、`_poly`、`_line_rel`、`_seg`、`_flash`

### `fx_deploy.gd`（8 个函数）
`deploy_nation`、`_deploy_mondstadt`、`_deploy_liyue`、`_deploy_inazuma`、`_deploy_sumeru`、`_deploy_fontaine`、`_deploy_natlan`、`_deploy_snezhnaya`

### `fx_attack.gd`（34 个函数）
`warm_up`、`attack_style`、`_glow_material`、`_glow_texture`、`_glow_pool`、`_nation_of_card`、`_attack_nation_trail`、`_atk_mondstadt`、`_atk_liyue`、`_atk_inazuma`、`_atk_sumeru`、`_atk_fontaine`、`_atk_natlan`、`_atk_snezhnaya`、`_hit_impact`、`_fx_slash`、`_fx_thrust`、`_thrust_impact`、`_fx_blunt`、`_fx_arrow`、`_arrow_hit`、`_fx_magic`、`_magic_burst`、`_fx_claw`、`_fx_fist`、`attack_signature`、`_sig_plum`、`_sig_bolt`、`_sig_pillar`、`_sig_bomb`、`_bomb_pop`、`_sig_icicle`、`_sig_flame_arc`、`_sig_blink`

### `fx_effects.gd`（26 个函数）
依赖攻击内部工具的公开实现：`damage`、`stat_change`、`heal`、`shield_break`、`shield`、`attack`、`death`、`attach`、`skill`、`card_draw`；其余通用演出：`_banner_sweep`、`banner`、`card_fly`、`_arc_point`、`card_drop`、`move_trail`、`reaction`、`special_damage`、`combo`、`hq_hit`、`element_burst`、`_elem_shape`、`_elem_color`、`damage_preview`、`clear_damage_previews`、`_clear_previews_under`

### `fx_order.gd`（30 个函数）
`order_fx`、`_order_overlay`、`_overlay_carpet_bomb`、`_overlay_pop`、`_overlay_meteor`、`_overlay_meteor_hit`、`_overlay_storm`、`_overlay_tide`、`_overlay_splash`、`_overlay_quake`、`_overlay_crack_tip`、`_overlay_blizzard`、`_order_split_kind`、`_order_nation_fx`、`_order_nation_mondstadt`、`_order_nation_liyue`、`_order_nation_inazuma`、`_order_nation_sumeru`、`_order_nation_fontaine`、`_order_nation_natlan`、`_order_nation_snezhnaya`、`_order_carpet_bomb`、`_bomb_impact`、`_order_meteor`、`_meteor_impact`、`_order_storm`、`_order_tide`、`_order_quake`、`_order_blizzard`、`_order_generic_big`

### `fx_layer.gd`（29 个 delegate，签名与原文件逐字一致）
`warm_up`、`set_enabled`、`clear_all_fx`、`is_enabled`、`banner`、`damage`、`stat_change`、`heal`、`shield_break`、`shield`、`attack`、`card_fly`、`card_drop`、`move_trail`、`reaction`、`death`、`attach`、`skill`、`deploy_nation`、`special_damage`、`combo`、`hq_hit`、`card_draw`、`attack_style`、`attack_signature`、`order_fx`、`element_burst`、`damage_preview`、`clear_damage_previews`
（`_ready` 由基类继承，引擎照常回调；`emit_count` 等成员经继承照常可读写。）

## 验证结果

基线（拆分前，HEAD `e844689`）：
- `tests/ui_fx_test.gd`：`CHECKS=12 FAILS=0 EXPECTED=12` / `PASS`

拆分后：
- `--headless --path . --check-only -s res://src/ui/fx_layer.gd`：exit 0，无 parse error（连带解析整条继承链）。
- `tests/ui_fx_test.gd`：`CHECKS=12 FAILS=0 EXPECTED=12` / `PASS`（与基线一致；00:53 复跑再次 PASS；期间有一次因 core 并发改动导致测试中途脚本错误、覆盖率检查报 9/12，立即复跑即恢复 12/0）。
- `tests/ui_play_flow_test.gd`：`CHECKS=15 FAILS=0 EXPECTED=15` / PASS。
- `tests/ui_board_flow_test.gd`：`CHECKS=19 FAILS=0 EXPECTED=19` / PASS。
- `tests/ui_turn_flow_test.gd`：`CHECKS=16 FAILS=0 EXPECTED=16` / PASS。
- `tools/fx_smoke.gd`：`CHECKS=7 FAILS=0 EXPECTED=7` / PASS。
- `tools/fx_leak_check.gd`：`CHECKS=124 FAILS=0 EXPECTED=124` / PASS（每个演出 peak 增长且收尾归零）。
- `tools/fx_enhanced_check.gd`：`CHECKS=37 FAILS=0 EXPECTED=37` / PASS。
- 函数体一致性脚本：原文件 128 个函数中 99 个非 delegate 函数体逐字存在于新 helper（`checked=99 missing=0`），29 个为 delegate。

全量 47 份 `tests/*_test.gd` 的说明：运行期间同仓库其他智能体正在改 `src/core/`（`battle.gd`、`ai_brain.gd` 改动中，新增 `pincer_rules.gd` 等），全量脚本当次得到 38 PASS / 9 FAIL；失败项（air_intercept、ai_guard、ai_order、ai_weights、aura_v3、battle_m1_smoke、battle_m2、ui_fx_test、ui_turn_flow）的 stderr 指向 `res://src/core/pincer_rules.gd:38` 的 `_pincer_raw_loaded` 访问错误等 core 并发改动，与 FX 无关；其中 `ui_fx_test` 自身仍输出 `CHECKS=12 FAILS=0` / PASS。该全量失败已在任务前/并发状态下复现于非 fx 测试，不是本次拆分引入。

## 放弃项与未做项

- **放弃项：无。** 建议的四块（部署 / 攻击 / 指令 / 共享工具）全部拆出，另拆出通用演出与依赖攻击工具的反馈。
- 未做窗口化截图逐像素对比（`tools/fx_style_shot.gd` 属窗口截图工具）：本次通过“函数体逐字搬运 + 继承链同一 self + fx_leak_check/fx_enhanced_check 全接口烟测 + ui_fx_test 基线一致”验证等价；headless 下未额外生成 `logs/` 对比图。
- 未 commit / push；未动 `battle_screen.gd`、`core/`、`data/`、`tests/`、`tools/` 或其他 ui 文件。
