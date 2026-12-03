# 共鸣卡牌战 — M4 效果预览版（AI 完成的版本）

> **这是 AI（DeepSeek Harness 的 agent）在原作者项目基础上补完的「最终效果预览版」，不是原作者的作品。**
> 原项目位置：`C:\Users\LD\Desktop\资料\whk\reaction-card-battler`
> 本副本位置：`C:\Users\LD\Desktop\资料\whk\test\M4-preview`
> 用途：**只看最终长什么样、能不能玩**。原工作区一个字节都没动。

---

## 这是什么

作者已有的是一套纯逻辑的卡牌对战内核（`src/core/`，M1–M3 阶段完成，560+ 项测试全绿），
以及卡牌数据编辑器（`tools/unit_maker.tscn`、`tools/deck_builder.tscn`），但**完全没有界面**——
`src/ui/` 里只有卡面组件 `card_view.gd` 和主题 `ui_theme.gd`，没有场景、没有主菜单、没有战斗界面。

这个副本把 **M4 阶段（界面 + 可玩）** 从头实现了：

| 交付 | 内容 |
|---|---|
| 四个输入控制器 | 手牌 / 出牌 / 棋盘 / 回合，全是 `RefCounted`，只吐 `{"action": ...}` 字典，绝不碰 core |
| 棋盘布局与视图 | `board_layout.gd` 纯几何计算 + `board_view.gd` 只负责画 |
| 战斗界面 | 顶栏（回合/能量/双方总部/牌库）、3×5 棋盘、战报滚动区、手牌区、提示行 |
| 主菜单 / 设置 / 结算面板 | 关卡选择、音量与动画开关、胜负结算 |
| 存档 | `save_system.gd`：版本号 + 坏档隔离 + v0→v1 迁移 |
| 常态特效运行时 | `effect_engine.gd`：15 条 KARDS 风格特效（进前线禁抽、重甲减伤、总部炮击…） |
| 总部 | 5 张总部数据 + 开局自动部署 + 主动技能（炮击 / 征召） |
| 单步 AI | `battle.ai_step()`：界面每帧推进一步，能看到敌方逐个出兵、逐个攻击 |

---

## 怎么跑

需要 Godot 4.7.2（标准版，非 .NET）。

```bat
:: 直接开玩（编辑器里也行）
"C:\Users\LD\Desktop\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64.exe" --path .
```

或者用 `run_tests.bat` 旁边的编辑器启动脚本 `tools/launch_editor.bat`。

主场景是 `res://scenes/main_menu.tscn`（`project.godot` 里已注册），窗口 1280×800，`canvas_items` 拉伸。

**操作方式**

- 点手牌里的单位卡 → 直接部署到支援线最左边的空格
- 点手牌里的指令卡 → 进入选目标状态 → 点敌方单位或总部
- 点自己的单位 → 高亮可移动格与可攻击目标 → 点目标格 / 目标单位
- 右上角「结束回合」→ 敌方 AI 逐步行动 → 回到你的回合
- 总部带主动技能时会多出「总部技能」按钮

---

## 界面截图

主菜单（对手从 `data/tables/enemies.json` 动态读，没有硬编码）：

![主菜单](docs/screenshots/01_main_menu.png)

战斗界面（这一张是 `--demo` 参数让双方 AI 对打 10 回合后的样子）：

![战斗界面](docs/screenshots/02_battle.png)

设置界面：

![设置](docs/screenshots/03_settings.png)

> 卡图是占位——`assets/cards/` 里只有 README，`CardView` 找不到图就画「卡图占位 + 文件名」。
> 这是原项目本来就没有的素材，不是漏做。想补图就把 `footman.png` 之类丢进 `assets/cards/`。

---

## 验证结果

本副本跑通的全部门禁：

```
run_tests.bat          33 file(s) ALL GREEN   （主套；其中 13 份是本次从 pending 转入的 M4 基线）
tools/preflight.ps1    [详细自检] PASS（14 项通过、0 条提醒）
tools/ui_check.ps1     [UI CHECK PASS]        （场景冒烟 / 中文字体 / 无中文字面量 / core 无界面代码）
tools/play_smoke.gd    14 项检查全过           （真挂场景 + 模拟点击：出牌、选中、结束回合、AI 推进）
```

`tests/pending/` 里还剩 2 份是红的，**这是故意的**——它们是作者留给学员的作业基线，与界面无关：

- `ai_order_test.gd`（M3.8a 指令卡 AI 排序，7 项红）
- `elemental_shield_test.gd`（§42 元素盾机制，19 项红）

---

## 与原始工程的关系

| | 原始工程 | 本副本 |
|---|---|---|
| `src/core/` | 作者实现 | **在其基础上新增** `effect_engine.gd`、`save_system.gd`；`battle.gd` 加 `snapshot()` / `legal_*()` / `ai_step()` / `use_hq_active()` 等只读与单步接口 |
| `src/ui/` | 只有 `card_view.gd`、`ui_theme.gd` | 新增 12 个文件（控制器、视图、三个 Screen） |
| `scenes/` | 空 | 3 个场景 |
| `data/tables/` | cards / enemies / elements / keywords / reactions / statuses | 新增 `effects.json`（15 条）、`hqs.json`（5 张）、`ui_text.json`（界面文案） |
| `tests/pending/` | 15 份红基线 | 其中 13 份做完后移入 `tests/` |
| `tools/` | 制作器 + 校验链 | 新增 `screenshot.gd`、`play_smoke.gd`；`ui_check.ps1` 修了 3 个假绿 bug |

原工程的 `git log` 停在 `d79f688`，工作区干净，未受影响。

---

## 设计上刻意守住的几条线

1. **core 不许出现界面类型**（`Control`/`Node2D`/`Tween`…），由 `preflight.ps1 [9]` 与 `ui_check.ps1 [4]` 双重把关。
2. **ui 不许裸读 Battle 内部字段**（`battle.energy` / `battle.board` / `battle.turn`…），一律走 `battle.snapshot()` 只读快照。做这一条时踩到两个真实违规点，都改成了 core 侧的新方法（`replace_enemy_deck()` / `units_on_board()`）。
3. **ui 里不许有中文字面量**，全部走 `UiText.t("key")` ← `data/tables/ui_text.json`。
4. **不用协程**。`fx.gd` 的四个动画接口全是同步返回 `bool`，不 `await`——`ui_fx_test` 会验证「返回值必须是 bool，不能是协程」。
5. **controller 不调 core 的写方法**，只返回 `{"action": "play_card" | "move_unit" | "attack_unit" | "none", ...}`，由 Screen 统一派发。

---

## 已知的粗糙之处（预览版范围之外）

- 卡图全是占位图（原项目没有素材）
- 没有音效（设置里的「音量」目前只写进 `user://settings.cfg`，没有接 AudioServer）
- 没有动画补间，只有高亮与被选中的位移
- 敌方 AI 还是 M3 那套贪心打法，没有分流派

这些都不影响「能玩、能看到最终样子」这个目的。

---

## 2026-12-03 追加：反应表改为「七圣召唤」

用户拍板：元素反应整体改用**七圣召唤（Genshin TCG）**那套，不再用原神本体的倍率。

| | 改之前（原神本体 v3） | 改之后（七圣召唤 v4） |
|---|---|---|
| 蒸发 / 融化 | 火打水 ×1.5、水打火 ×2.0（有方向、吃攻击力） | **固定 +2**，与附着顺序无关 |
| 超载 | 额外伤害 2 | **固定 +2**（不变） |
| 超导 | +1 伤害 + `defense_down` 2 回合 | 对**同线其它单位**各 1 点穿透（去掉 `defense_down`） |
| 扩散 | 额外伤害 1（单体） | 对**同线其它单位**各 1 点穿透 |
| 感电 | 状态 `shock` | 对**同线其它单位**各 1 点穿透 + `shock` |
| 结晶 | 护盾 2（给施法方） | 护盾 **1**（给施法方） |
| 主伤害 | 按倍率变化 | **永远等于基础值** |

- 数据：`data/tables/reactions.json`（`schema_version` 4.0，已无 `multiplier_by_attacker`）
- 实现：`Damage.compute()` 不再算倍率；`Battle._apply_aura()` 结算四种 effect；
  新增 `Battle._damage_standby()` 处理 `effects[].scope == "standby"` 的穿透伤害
- 实测（真实界面路径，`tools/ui_reaction_check.gd`）：雷击 5 + 超载 2 = **7**（改之前也是 7，因为超载本来就是 +2）；
  变化最大的是蒸发 —— 火球打水附着目标从 9 变成 **6+2=8**，且水打火从 12 变成 **6+2=8**（不再有方向优势）
- 影响：`balance_sim --games 100` 玩家胜率 57.0%、平均 10.9 回合（仍在 45–60% / 8–20 的目标带内）
- 测试：`damage_test` 重写为 35 项（含冻结/超载/扩散/结晶的逐条断言）、`aura_v3_test` 3 处、`battle_m1_smoke_test` 1 处、
  `order_test` 1 处、`data_test` 3 处；全库 `run_tests.bat` **33 文件 ALL GREEN**，`preflight.ps1` PASS

**2026-12-03 追加：共存型反应的「每回合一次」约束**

七圣召唤没有附着量，一次攻击必定消耗附着，所以不会出现重复结算；但我们保留了 v3 的共存设计
（感电/冻结 `consume = 0`，两槽都留），于是「1 水 + N 雷」每一发雷都能重刷一次感电的 1 点穿透，
一回合能把对面同线备战区清空。

定案：**共存型反应（`consume == 0`）对同一目标每回合只结算一次 `effects`**，消耗型不受限
（2U 火能连吃两发蒸发是预期行为）。实现在 `Battle.coexist_settled` + `_apply_aura()` 里，
换回合清零。`aura_v3_test` 由 59 项增到 **64 项**（新增 5 条：同回合第二发不再追加、共存状态还在、
换回合可再结算、消耗型第一发/第二发各 +2）。文档见 `docs/element-reactions.md` §5.1。
