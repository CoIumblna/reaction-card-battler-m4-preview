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

> **卡面已补齐**：`assets/cards/` 里 155 张 PNG 全齐（七圣召唤原卡图，420×720 压到 300×514、256 色，共 14 MB）。
> 来源见每张卡的 `src` / `url` 字段。卡牌详情浮层（右键手牌）里有「查看原卡」按钮直接开 wiki 页面。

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
| `data/tables/` | cards / enemies / elements / keywords / reactions / statuses | 新增 `effects.json`（31 条）、`hqs.json`（5 张）、`ui_text.json`（界面文案）；cards 由 20 种扩到 **155 种** |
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

---

## 2026-12-04 追加：卡池扩充到 155 张 + 单位技能 + 多套牌组 + KARDS 式战场显示

这一轮按「最终效果预览」的目标把内容量补上来了。

### 1. 卡池：20 种 → 155 种（102 单位 + 53 指令）

素材来自**七圣召唤**（Genshin TCG）的官方卡牌 wiki（`https://wiki.biligame.com/ys/卡牌一览`），
用 MediaWiki API 抓到 1207 个卡牌页的 wikitext，解析出 659 条有数值的卡，再挑出适合本作的 135 张做二次设计：

| 七圣召唤牌类 | 本项目里变成 | 数量 |
|---|---|---|
| 角色牌（HP 6~12） | 单位卡（`hp/2` 向上取整 = 防御力，元素爆发充能 = 攻击力） | 83 |
| 事件牌 | 指令卡（伤害/护盾/治疗/抽牌/强化/充能六种） | 45 |
| 支援牌 | 单位卡（低攻高防的「驻地」型单位） | 7 |
| 装备牌 | 强化指令卡 | 12 |
| 项目原有 20 张 | 保留 id，数值重平衡 | 20 |

每张卡带三个溯源字段：`
src`（七圣召唤·角色牌/事件牌/…）、`url`（wiki 卡牌页）、`desc`（中文效果摘要）。
卡面图 155 张全部从 wiki 抓下来，压到 300×514 / 256 色，共 14 MB。

### 2. 单位技能：`effects.json` 15 条 → 31 条，全部接上运行时

新增 16 条 KARDS 风格常态特效，并给 `battle.gd` 补了五个派发点：

| trigger | 什么时候触发 | 已接上的特效 |
|---|---|---|
| `on_deploy` | 单位进场 | `deploy_strike`(2 伤) / `deploy_strike_big`(4 伤) / `deploy_barrier`(3 盾) / `insight`(抽 1) / `deploy_buff_aura`(相邻攻+1) / `deploy_heal_all`(全体治 2) / `deploy_deny`(对手下回合少抽 1) |
| `on_enter_front` | 移进前线 | `front_pressure`(对手断抽) / `afrika_korps`(打 HQ 3) |
| `on_attack` | 出手时 | `shock_first`(不反击) / `on_attack_aura`(全体攻+1) |
| `on_damaged` | 挨打后 | `vengeance` / `revenge_atk`（攻+1） |
| `on_destroyed` | 阵亡时 | `last_stand`(全体抽 1) / `death_draw`(抽 1) |
| `on_enemy_order` | 对手打指令 | `counter_intel` / `order_damage` |
| `turn_start` | 回合开始 | `mobilize` / `field_repair` / `hq_fortify` / `regen_small` / `turn_draw` / `turn_regen_aura` |
| `passive` | 常驻 | `engineer_battalion` / `greyhound` / `heavy_armor_1` / `entrench` / `bulwark` / `fury` |

### 3. 多套牌组：6 套玩家牌组 + 3 套敌方关卡牌组

主菜单左边选牌组（每套带自己的总部），右边选对手（每个对手带自己的牌组 + 总部 + 血量）：

| 牌组 | 总部 | 思路 |
|---|---|---|
| 烈焰快攻 | 征召站（主动：征召步兵） | 火/雷低费铺场 |
| 深水控制 | 混凝土掩体（常驻：减伤 2） | 水/冰高防，护盾与治疗 |
| 雷霆节奏 | 前线指挥所（主动：炮击 4） | 雷元素 + 冲锋单位 |
| 磐岩铁壁 | 山地要塞（常驻：每回合回 1） | 岩元素 + 高防 |
| 疾风扩散 | 前线指挥所 | 风元素 + 扩散穿透 |
| 万象中速 | 联合指挥部 | 2–5 费的均衡构筑 |

敌方的三关：史莱姆（24 防/均衡）、火史莱姆（22 防/免疫火/快攻）、岩傀儡（34 防/免疫岩/铁壁）。
**关卡的血量现在真的生效**——`enemies.json` 的 `hp` 是这一关的总部防御，优先于总部卡自带的 `defense`。

### 4. 战场单位显示：按 KARDS 的信息布局重做

原来棋盘上的单位只有「名字 + 攻/血」一行小字。现在每个格子是一张**小卡**：

- 中间铺卡面图（能一眼认出是谁）
- 顶部深色名字带
- **左上角行动花费圆牌**：黄色 = 这回合还能动，灰白 = 已经动过了（KARDS 的做法，比写「已移动」两个字省地方）
- **左下角攻击力（红框）/ 右下角血量（绿框）**，底部还有一条血量比例条
- 底部一行只放真正有信息量的状态：护盾数、元素附着、总部技能

### 5. 卡牌详情 + 原卡链接

**右键手牌里的任意一张卡**（棋盘上的单位也行）弹出详情浮层：卡图大图、费用、攻防/效果值、
中文描述、来源（七圣召唤·角色牌…），底部「查看原卡」直接打开 wiki 页面（135 张卡有链接，20 张自创卡没有）。
指令卡的底部数值区也从「攻 0 / 御 0」改成了「效果 N / 指向 敌·己」。

### 6. 平衡与随机

- **数值模型**（参考 KARDS 的「花费 ≈ 属性价值」）：单位 `cost ≈ (defense×1.0 + attack×1.5) / 2.6`；
  指令卡 1 费 ≈ 3 点收益（伤害/治疗/护盾同价），元素反应溢价单独算。
  所以原来「1 费打 5」的火球/水刃/雷击统一改成 **1 费打 3**，「2 费打 10」的重击改成 **2 费打 6**。
- **随机数是真的随机**：主菜单每次「开始战斗」用 `Time.get_unix_time_from_system()*1000 % 1000000007` 做种子，
  `_on_restart` 同理；测试里要复现就显式设 `GameState.seed_value`。
- 实测 `balance_sim --games 100`：**玩家胜率 49.0%、平均 9.3 回合、超时 0%**（目标带 45–60% / 8–20 / <1%）。

### 7. 这一轮的验证

```
run_tests.bat        33 file(s) ALL GREEN
tools/preflight.ps1  [详细自检] PASS（15 项通过、0 条提醒）
tools/ui_check.ps1   [UI CHECK PASS]
tools/play_smoke.gd  14 项全过
tools/validate_data  0 错 0 警（卡片 155 种 / 特效 31 条全实装 / 9 份牌组各 39 张 + 总部）
```

顺带修掉的真 bug：

- `data_loader.gd` 的 `if cnt.get(id,"") == ""` 在值已是数字时会抛 `Invalid operands 'int' and 'String'`，
  牌组里同一张卡出现两次就整份读不出来（已改成 `has()` 判存在）
- `hand_view` 里指令卡全部显示「兵科：未标注」（指令卡没有兵科，现在显示指令种类）
- `tools/unit_maker.gd` 的自检把 `golem.hp == 40` 之类的数值写死了，卡池重平衡后必红（改成从数据表现读）

---

## 2026-12-04 追加：技能逐条转译 + KARDS 定价 + 三种卡片显示态

### 1. 角色技能改成「逐条手写转译」

上一版是用正则从七圣召唤的技能文本里猜效果，猜出来千篇一律（大部分变成「部署打 2」）。
这一版改成 `tools/gen_characters.py` 里**一个角色一条手写记录**，招式名保留、机制翻成 KARDS 的说法：

| 七圣召唤原文 | 本作实现 |
|---|---|
| 安柏·爆弹玩偶「召唤兔兔伯爵」 | 部署：召唤 1 个 1/2 的兔兔伯爵 |
| 刻晴·天街巡游「造成 4 雷 + 对后台 3 穿透」 | 部署：对 1 个敌方单位造成 4 点伤害，同线其它敌人各 3 点 |
| 芭芭拉·闪耀奇迹「治疗全体 4」 | 部署：全体友军恢复 4 点 |
| 迪卢克·黎明「8 火 + 附魔」 | 攻击后：攻击力 +2（一场一次） |
| 甘雨·降众天华「2 冰 + 后台 1 穿透」 | 部署：对 1 个敌方单位造成 2 点伤害，同线其它敌人各 1 点 |

85 个角色、85 条专属特效（每条 id 是 `sk_<卡 id>`，不跟别人共用）。
它们在 `data/tables/effects.json` 里是**独立条目**，不是套模板 —— 想改哪一个只改那一行。

### 2. 指令卡按 KARDS 实测锚点重新定价

把官方 1662 张卡里 64 张纯伤害指令拉出来统计，得到的锚点写进了 `tools/reprice_orders.py`：

| 效果 | KARDS 实测 | 定价公式 |
|---|---|---|
| 单体伤害（通用） | 1 伤 0~1 费、3 伤 3 费、5 伤 5 费 | `费 = 伤害`（封顶 8） |
| 单体伤害（限定兵种） | 铁锤 6 伤 3 费（限陆军） | 打七折 |
| 打总部 | 空中闪击 3 伤 3 费、俾斯麦 8 伤 10 费 | `费 ≈ 1.25 × 伤害` |
| 全体伤害 | 地毯式轰炸 3 伤 7 费、冬季攻势 4 伤 7 费 | `费 ≈ 2 + (伤害-1) × 1.6` |

于是「1 费打 5」这一类全部被修掉：现在 1 费最多打 1、3 费打 3、5 费打 5、打总部 8 伤要 10 费。
66 张指令卡、211 条特效（含 85 条专属技能）、17 种词条。

### 3. 三种位置的卡，三种显示方式

用户提过「KARDS 的卡面在场上、手中、牌库里显示不一样」。现在：

- **手牌**（`card_view.gd`）：整张卡 —— 名字条 / 左上费用徽标 / 卡图 / 元素·兵科 / 词条 /
  **规则文字带（深色底，2 行）** / 左下攻 右下御 / 页脚。
- **场上**（`unit_tile.gd`）：名字带 / 卡图 / **左上行动花费圆牌（黄=还能动，灰白=动过了）** /
  **左下攻（红框）右下血（绿框）** / 血量比例条 / **词条带（深色底）**。
  悬停显示词条完整说明，右键开详情。
- **牌库 / 弃牌堆**（`pile_view.gd`，新）：紧凑方格 —— 只露卡图缩略 + 左上费用 + 底部名字。
  一堆牌要一眼数得清张数，细节这时候是噪音。

顶栏的「牌库 N」「弃牌 N」都变成了按钮，点开就能看还剩什么牌（牌库按费用排序），
点任一格直接开它的详情。

### 4. AI 会打指令卡了

原来 `_ai_deploy_best()` 明确 `if u.type == "order": continue`，指令卡永远烂在手里，
所以 `balance_sim` 有 4% 的对局打到回合上限也分不出胜负。
现在 `ai_step()` 多了第 4 个相位 `_ai_play_orders()`：按 kind 打分（能一击打死的伤害牌 10 分、
处决 9、治疗/护盾/强化 6、干扰 5、抽牌/补给 3），一轮最多出 2 张。

`balance_sim` 也改成默认用**真实牌组镜像对局**（同一套牌两边各拿一份，只量卡池平衡和先后手），
回合上限 30 → 40。实测：**59.0% 胜率 / 13.3 回合 / RUNNING 0%**。

### 5. 这一轮的验证

```
run_tests.bat        33 file(s) ALL GREEN
tools/preflight.ps1  [详细自检] PASS（14 项通过、1 条提醒）
tools/ui_check.ps1   [UI CHECK PASS]
tools/play_smoke.gd  14 项全过
tools/validate_data  0 错 0 警（卡牌 176 种 / 特效 211 条全实装 / 词条 17 / 9 份牌组）
assets/cards/        229 张卡图（统一裁成 368×300 的横向画带，不再切头）
```
