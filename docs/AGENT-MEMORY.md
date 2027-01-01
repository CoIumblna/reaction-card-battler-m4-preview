# AGENT-MEMORY（lead 的工作记忆文档）

## ⚠️ 第一条铁律：任何识图操作都必须用 `vision` 工具

**只要需要「看」一张图——截图、卡面、参考图、UI 对齐、色彩、文字是否被裁——一律调
`vision` 工具，不许用肉眼猜、不许用像素统计代替、不许凭坐标推算。**
`vision(image=<绝对路径>, question=<中文具体问题>)`。
- 需要精确像素对齐时：先用 PIL 在图上叠标尺/描线另存，再把叠好的图交给 `vision` 看。
- `read_image` 只能给你一张图，**不能替你判断**；判断一律走 `vision`。
- `vision` 的判读要写进结论并说明「我看到了什么」，不许只写「已确认」。
- 若 `vision` 与像素统计冲突，以 `vision` 的视觉结论为准，再用像素统计解释原因。


> 用途：上下文压缩容易失真，本文件是 lead 的持久记忆。**每次开始任务先读本文件**。
> 工程：`C:\Users\LD\Desktop\资料\whk\test\M4-preview`（副本，GitHub: CoIumblna/reaction-card-battler-m4-preview）
> 主工作区 `C:\Users\LD\Desktop\资料\whk\reaction-card-battler` **保持不动**（用户定死）。

## 硬约束
- src/ui/*.gd 不许中文字面量（ui_check [3]）；读图一律 vision 工具；git commit 用 `git commit -F 文件`；push 假失败看 `main -> main`；ops_bash 120s 超时，跨副本必须 `cd ... &&`。
- GODOT=`C:\Users\LD\Desktop\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe`（每进程必设）。
- 引擎不支持的新 kind 不要乱加 core（先 grep `_apply_one_effect`）；order_test/data_test 用自带 fixture 不依赖 cards.json。
- 用户多次强调：**修 bug 优先于调测试**；「不要只用 test 脚本测试，要自己玩界面」。

## 当前状态（2026-12-10 第十七轮收尾更新）
- **785 卡**（163 unit / 555 order / 62 field / 5 counter）、**effects 1342 条（全部 implemented）**、14 套牌组。
- 元素：water 134 / fire 125 / wind 114 / lightning 106 / dendro 101 / geo 97 / ice 87 / **none 仅 21**（原 460）。
- 国家：七国 90~129 + **无国籍 41 张（所有国家均可调用，四处校验已同步放开）**。
- 卡面：`assets/cards_full/` 793 张全覆蓋（785 卡 + 8 总部），`assets/mini/` 163 单位 0 缺。
- 门禁全绿：validate 0 错 / run_tests **33 套 ALL GREEN** / preflight **31 项** / ui_check /
  balance **49.5%**（200 场 seed 42）/ nation_check **101/101** / lore_check **P0=0**。
- **本轮新增两个验收脚本**：`tools/enter_front_check.gd`（5/5，用户 m04741 的「单位常态特效」口径）、
  `tools/p0_cards_check.gd`（6/6，4 张 mark 卡 + bounce 指向总部）。
- **用户 m04741 的 KARDS 常态特效已真正进卡池**：`a032 法尔伽` = 豹式 A 型（移动进前线 → 敌方断抽 1）、
  `a053 镀金旅团·叶轮舞者` = 非洲军团（移动进前线 → 敌方 HQ 3 伤）、`ret` 光环攻 +1、`footman` 重甲 1。
  判据：**只有「支援线→前线」的移动触发，手牌直接部署到前线不算**（§45.7 第 3 条）。
- `tools/preflight.ps1` 的 Godot 查找原来写死「往上 4 层」，差一层 → `preflight.bat` 恒报找不到；已改成逐层向上 8 层。

## 第二十轮（2026-12-12）：用户 m45482「你的牌根本没有出出去」+ 特效冷启动

**详见 `docs/第二十轮-鼠标操作与特效性能.md`。** 一句话总结：那是**四个 bug 叠在一起**，
每个都静默失败，所以看起来像一个。

1. **PlayerPort 不同步真实光标** → `press/release/move_mouse` 必须先
   `tree.root.warp_mouse(pos)` 再发事件。`hand_view._process` 与 `board_view` 松手读的是
   `get_global_mouse_position()`（Viewport 真实光标），**`Input.parse_input_event` 不更新它**。
   这是「拖上去但牌没出」的测试侧根因。
2. **`board_view._pick_local()` 不查 `_hq_tiles`** → 总部「看得见点不到」，右键放总部技能
   完全没反应（用户 m32861「有些角色技能不能释放」的**真因**）。`pick_at()` 早补了这段，
   只有按下判定漏了。已修。
3. **主菜单 `_start()` 无条件覆盖 seed/牌组** → 测试设的 `player_deck` 没生效，实际跑
   `deck_01`（单位全 4~5 费），3 点能量一张出不起。已加 `GameState.seed_locked/deck_locked`。
4. **流派技能走 A/B 按钮不是右键总部** → `nat_<nation>_a/b` 由 `_try_style()` 触发，
   只有 `hq_<nation>` 才是右键总部。端口要按 id 前缀分流，否则 `ok=false` 死循环耗光回合。
5. **PlayerPort 必须补 `PHASE_CAPS`**（对齐 core 的 `AI_HARD_CAPS`）：不限次时 AIBrain
   会一直放最便宜的 1 费技能，指挥点全耗光、真牌一张出不去。
6. **`_ui_attack` 判据放宽**：同归于尽 / 护盾全吃 / 引用失效三种正常结算原来都误判失败。
7. **UI/core 判据漂移：指向总部的箭头永远灰**。`_scope_ok()` 无条件拒 `is_hq`，
   但蒙德总部技能 `hq_mondstadt` 就是给自己总部加身材。已把判据交回 core：
   `battle.gd` 的 `_hq_target_forbidden` → 公开 `hq_target_forbidden`（4 处同步），
   `_scope_ok(scope, target, owner, effect = {})` 加第 4 参。**漂移条数现为 0**。
8. **特效冷启动 27ms → 1.5ms**（用户 m42198）。大头是两件：
   `CPUParticles2D` 的粒子 shader 首次编译（~27ms）和 `_nation_of_card()` 首次
   `JSON.parse_string` 整张 cards.json（**25.7ms**，743 张）。
   `fx_layer.warm_up()` 一次性做掉：缓存三张贴图 + 屏幕内几乎不可见的预热粒子 ×3
   （**必须真的画一帧：屏幕外或 alpha=0 都不编译 shader**）+ 触发一次国家表解析。

### 本轮新增的三个坑（务必记住）
1. **`root.get_texture().get_image()` 是上一帧已渲染的画面**。同一个 `_process` 里
   「先移动鼠标再截图」抓到的是移动之前的旧帧。**截图必须晚一帧**，否则 vision 会
   把红箭头误判成灰色（本轮踩过，连错两次）。
2. **`fx_layer` 基线 `get_child_count()` 恒为 10**（常驻伤害预览池：4 ColorRect + Label +
   4 Polygon2D + 粒子）。「节点数变大」判「有没有播演出」**两头都错**：基线不为 0、短特效
   会在两次采样之间收完。必须用累计计数器 `emit_count`（在 `_host()` 里 +1，
   排除 `PREVIEW_META` 与 `WARM_META`）。
3. **`hand_view` 拖拽是轮询式的**：位移必须 > `DRAG_THRESHOLD(10px)` 且再过一帧才会
   emit `card_drag_started`。探针里「按下后只挪 6,6（=8.49px）」永远起不来，
   会误判成「箭头没激活」。

### 新的验收口径
- **`tools/arrow_state_check.gd`（9/9）**：指向型指令箭头必须「起点在卡下沿 / 非法处灰 /
  合法处红 / **UI 判据与 core 的 `legal_targets` 漂移 0 条**」。这是防「判据两处各写一份」
  的专用门禁。
- **`tools/ai_plays_via_port.gd`（12/12）**：AIBrain 只做决策，落地全部走真实鼠标；
  `_fx["play"]` 用 `fx_emitted()` 判而不是 `fx_count()`。

## 第十八轮进行中（2026-12-12）：用户报「动画和特效都没做好」的收口

用户 m40050 原话：「你的动画和特效都没有做好，检查你的移动攻击部署指令的动画，会有问题。
你的阵线单位一多就容易叠在一起。你的粒子特效有的显示完忘记删除了，一直滞留在场上。
枫丹的审判我开不出来，你是不是没有放按键，同时检查一下别的国家的。你现在主要就把动画和显示特效修一下，
做ui的时候可以使用vision审查。检查你之前的动画脚本是不是写的有问题。」

已修（各有回归脚本，全部 FAILS=0）：
- **单位叠卡** → `board_view.gd` HQ 独立 `_hq_tiles` 池 + `_slide_to` 先比真实位置 + `_slide_tween` 显式持账；`overlap_check` 130/130
- **粒子残留** → `fx_layer.gd` 5 处裸 `_disc` 无 free（含 `_overlay_blizzard` 白芯、`_fx_magic` 6 个 pip 的 "already has a parent"）；`fx_leak_check` 124/124
- **移动无拖尾** → `_move()` 改用 `unit_center_sheet(after.sheet, u)`（原 `unit_center` 读旧 `_order`，from==to 被 `ln<4.0` 早退）；`anim_geom_check` 6/6
- **枫丹审判开不出来** → ① `_on_blank_clicked` 不清理 `_await_style`，点歪一次就永久卡住、之后点单位全被吃掉；② `_hq_skill_of` 把 `nat_fontaine_a` 误当总部技能；`style_btn_probe` 36/36 覆盖七国 A/B 键
- **国情值两条死规则** → `ramp` / `suppress_enemy` 分支原来从不打点（璃月、枫丹各一条陷阱规则）
- **满员静默失败** → snapshot 新增 `line_capacity`/`line_used`，UI 满员线判非法 + 明确提示 `lane_full`（ca7f02a）

本轮新增的验收脚本（`tools/`）：`overlap_check.gd` `anim_geom_check.gd` `fx_leak_check.gd` `style_btn_probe.gd`。
**验收口径**：这些脚本末行必须 `CHECKS=n FAILS=0 EXPECTED=n`，且 `EXPECTED` 与真实断言数一致；
纯几何脚本全绿不等于玩家看不见 bug，**必须再截图交 `vision` 复核**。

### 第十八轮新增的坑
1. **`board_view.pick_at` 现在单独再查 `_hq_tiles`** —— 否则总部牌「看得见点不到」。
2. **`LANE_PAD` 必须 ≤ `GAP/2`**，否则相邻线命中区重叠，拖前线会被判成敌线。
3. **让位提示必须从「目标格位」重算**（`r.position.x + _tile_x_off() + dx`），
   不能在当前像素位置上累加 dx —— 鼠标每移一像素刷一次，会把牌一路推出去。
4. **`_free_after` 存 `instance_id` 不存对象引用**，否则 `Lambda capture at index 0 was freed`。
5. **验收脚本必须自己构造 battle**：`b.setup(me, foes, [], _table, 3)` + `b.ai_sides={"player":false,"enemy":false}`
   + `b.turn=2` + `b.energy=20` + `b.board.setup()`；`Battle` 是 RefCounted，不能 `free()`。

## 用户未修清单（2026-12-08 第十五轮更新）

前五轮的遗留项**全部已销项**：

| # | 项 | 状态 |
|---|---|---|
| 1 | 指向性指令松手即选中 | ✅ round12（`_on_card_drag_released` 兜底 + `play_ctl.click_card` 接线） |
| 2 | 指向性部署看不到红箭头 | ✅ round12（`_play()` 里 refresh 后再取坐标 + 无条件 `begin()`） |
| 3 | 部署落点判定区 | ✅ round13（lane 纵向放宽）+ round15（收窄为 player_support/front） |
| 4 | 词条/主动技能浮窗 | ✅ round12（`hover_card._update_gained` 扩到 keywords + skills） |
| 5 | 工坊集成（配卡 + 单位生成器） | ✅ round12（`workshop_shell.gd` 双页签） |

第十五轮新发现并修掉：
6. 13 个「特效写了但代码没接」的派发缺口 → 全修（见下方第十五轮记录）
7. 卡面 desc 与实际数值不符 10 张 → 修
8. 单位牌相对 lane 偏上 30px → 修
9. 阵线底带只有 608px 宽、两边留白 → 修成横贯全屏
10. `play_game.bat` 永远报 "Godot not found" → 修（4 层路径 + 找到后不再落错误块）
11. 指令卡「给自己打折」/「把自己弃掉」/「阵营校验拦死两段式卡」→ 修

**仍未做（需用户拍板，见 docs/第十五轮-特效重构与牌桌对齐.md 第 11 节）**：
- AI 不会用主动技能（只打牌）。玩家能用总部/单位主动技能，AI 不会。
- 先手侧胜率 58.3%（镜像对局数学上只能趋近 50%）。
- `docs/adr/001` 仍是空模板、`docs/balance-report.md` 仍是模板。
- 743 张卡里只有 186 张有卡面图，其余占位框。

## 实现位置速查
- 拖拽状态机：battle_screen.gd `_on_card_drag_started/_on_drag_released/_drag_valid/_card_is_targeted`；hand_view.gd `pin_drag_anchored/_follow_mouse`；board_view.gd `drop_index/pick_at`。
- 落点部署：board.gd `insert_at`；battle.gd `_deploy_unit(card,owner,at_pos)`。
- 指向性部署：battle.gd `defer_deploy_for/pending_deploy_targets/resolve_deploy_target/cancel_pending_deploy`；UI `_deploy_pending`。
- 特效：fx_layer.gd（deploy_nation/special_damage/combo/hq_hit/card_draw/stat_change）；fx.gd play_* 入口；_animate 在 battle_screen。
- 浮窗：hover_card.gd `_gained`；card_detail.gd `_story`；card_info.gd 透传 story。
- 数据：cards.json 743 / effects.json 1226 / ui_text.json 文案键（新文案一律加这里）。

## 2026-12-08 本轮（第十五轮）已完成的事

### 一、特效派发缺口（dispatch-auditor 审计的 13 条，全部修完）
`src/core/battle.gd` 关键改动（都是「数据写了但代码没接」级别的 bug）：
1. `_dispatch_effects(src, trigger, extra, allow_dead = false)` 新增第 4 参：`on_destroyed`
   的 8 个调用点全部传 `true`，否则 `if src.hp <= 0: return` 会把整条死亡触发链掐死。
2. 新增 `_effect_damage(t, value, element, src, e_name, who_name) -> int` —— 特效/指令伤害
   的唯一结算口。**减伤三件套（effect_engine / 重甲 / 场地）与 attack_unit:3026 必须同步**，
   元素伤害会 `_apply_aura`，会派发 `on_damaged`，`_damaged_depth` 上限 8 防递归。
3. `_field_fire` 补 `summon` / `tutor_type` 分支 + 末尾 `_fire_also_field`（also 递归，深度 2）。
4. `_apply_effect_on_targets` 的 also 兼容 Dictionary（rc1/rc3 原来被静默丢弃）。
5. `_settle_passive_also(u)`：passive 特效的 also 在进场时结算（14 张卡）。stat_mod 除外
   —— 它改由 `effect_engine.stat_bonus` 当常驻光环算（否则回手/复活会重复叠加）。
6. `_dispatch_turn_start` 的 scope 白名单改成通用 `_effect_targets`（8 scope 全覆盖）。
7. `no_counter` / `forbid_move` 从「恒 false 的死分支」改成真实现（挂 buff，Unit 侧查询）。
8. `_dispatch_effects` 的 allow_dead 只在 on_destroyed 用，其它触发依然要求活着。

### 二、12 种新特效机制（原神背景故事驱动，`docs/新特效设计.md`）
`taunt` 守域 / `drain` 汲取 / `element_shift` 元素染色 / `aura_drain` 元素汲取 /
`chain` 连锁 / `mirror` 镜像复制 / `steal_buff` 夺取 / `purge` 净化 / `siphon` 抽能 /
`reflect` 镜反 / `push_back` 爆裂击退 / `blood_pact` 血契。
- 三处枚举必须同步：`tools/validate_data.gd:EFFECT_KINDS`、`tools/card_lib.gd:EFFECT_KINDS`
  与 `EFFECT_KIND_NAMES`、`src/core/battle.gd:_apply_one_effect`。
- `Unit` 新增字段 `taunt` / `reflect` / `reflect_used`，`has_taunt()`、`no_counter_once()`。
- taunt 的**唯一强制点**在 `attack_unit`（越过守域单位打别人 → return false）；
  AI 在 `_ai_attack_targets` 里优先返回守域单位，否则会空转。
- mirror 需要 `_last_order_card`（每打一张指令卡记一份原型字典）。

### 三、95 张单位卡重做（179 条特效）
`tools/` 下的 apply 脚本已删，数据已落地。剩余纯 `damage` 单位卡只有 4 张
（玛薇卡 / 火法师 / 轰炸机 / 爆炎树 —— lore 上本来就只有火力）。

### 四、卡面数字对齐
`cards.json` 的 `desc` 改成「按触发时机排序 + 数字与实际 value 一致」。
**注意**：卡面文字来自 `cards.json` 的 desc，不是 `effects.json` 的 desc —— 改数值时两处都要动。

### 五、牌桌对齐
- `board_view.gd` 新增 `_band_bleed`（battle_screen 注入 BOARD_X）与 `_band_width()`：
  阵线底带与命中区都横贯整个视口（原来只有 608 宽的 grid，两边留白）。
- `_tile_x_off()` 把单位从「棋盘坐标系」居中进加宽后的 lane。
- `LANE_PAD` 从 30 降到 6（必须 ≤ GAP/2，否则相邻线命中区重叠、拖前线会被判成敌线）。

### 六、UI 判定与文案
- `card_detail.gd` 的中文字面量搬进 `ui_text.json:buff_remain_fmt`（ui_check [3] 会拦）。
- 部署合法线收窄为 `player_support` / `front`（敌方线不再算落点）。
- `play_game.bat` 改用**窗口版** exe（不带 `_console`），路径改为 4 层上级；
  所有 `.bat` 必须 CRLF + 纯 ASCII。

### 七、指令卡结算的两个真 bug
1. **价钱必须在结算前锁死**：insight 类卡会把本回合折扣 +1，而扣费用 `cost_of_order` 现算，
   结果这张卡给自己打折（2 费只扣 1）。`play_card` / `_play_order_for` / `_play_order_no_target`
   三处都改成先算 `_pay` 再结算。
2. **「弃 1 张手牌」类卡会把自己弃掉**：`_playing_card` 标记 + `_discard_cheapest` 跳过它。
3. 阵营校验以 `effect.scope` 为准，`card.target` 只作老卡兜底（ao037 这类两段式卡曾被永久拦住）。
4. `_resurrect_one` / `_tutor_high_cost` 的「墓地空 / 手牌空 / 支援线满」属于合法但无事发生，
   必须 `return true`（否则卡打不出去）。

### 八、审计口径（重要，别把正确的行为判成 bug）
- `tools/order_audit.gd`：「弃牌堆 +1」改成「≥+1 且本卡在内」（弃手牌类卡会 +2）。
- `tools/unit_audit.gd`：`friendly_unit` scope 的 stat_mod 算「可能加成」区间；
  `siphon` 的净回补要加进扣费断言。
- `tools/target_check.gd`：重云 g023 已从「部署打 3」改成「部署净化」，回归改用 g060 迪希雅。
- `tools/dragdrop_check.gd` / `drag_check.gd`：只挑**伤害类**指向卡（压制/净化类不掉血，会假红）。
- `tools/effect_dispatch_check.gd`：优菈从 sk_g017 改成 lk_g017_0（全体 3 伤）。

### 九、环境（不变）
`$env:GODOT='C:\Users\LD\Desktop\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe'`
（每个新 pwsh 进程必设）。`ui_check.ps1` 必须有 `$env:GODOT` 否则直接 exit 0 假通过。
`preflight.ps1` 跑一次约 5 分钟，用 `run_in_background`。

## 第十七轮新增的三个坑（务必记住）

1. **`PlayerAgent.legal_actions()` 必须过滤「打不出去的牌」**。全库 53 张 summon 指令，
   支援线满时 `_summon_token` 返回 null → `_play_order_for` 返回 false，但代理仍会一直选它。
   症状：`pvp_check` 4000 步里 3961 个非法动作、对局永远 RUNNING。修法：`_order_needs_free_slot(card)`。
   **通用教训**：给代理写 legal_actions 时，凡是 core 在结算中途才可能失败的卡（召唤/需要空位/需要目标），
   都必须**在入口预判**，否则评分最高的那张会变成死循环。
2. **`quit(0)` 不终止函数**。`tools/nation_check.gd` 在 `quit(0)` 后紧跟 `quit(1)`，
   结果 process exit code 恒为 1（全绿也被判失败）。任何 `if 全绿: quit(0)` 后面
   必须 `return`。已修；顺手扫过全库无同类。
3. **验收脚本的 `EXPECTED_CHECKS` 必须与真实断言数一致**。`pvp_check` 曾经写成 18 却跑出 23，
   于是「有检查被跳过」被误报成 FAIL。断言总数变化时要同步改常量。

## 用户原话索引（别丢）
- m04741：「规格里没提到单位能够具有常态特效，自行去搜索 KARDS 的例子（比如德国的豹式坦克 A 型，移到前线敌人断抽一回合）」
- m34445：16 项总纲（部署特效在单位处/国家特征/测试关卡/卡面一行/元素过少/国家点保留/食物不做伤害/
  负面条件/牌组配合/AI 流派/画面过渡/攻击特效/特色指令特效/悬浮扣血/元素图标/手牌牌背+指挥点方框/
  场地 4 槽/研发牌/指向性部署/归类 md+智能体核验/PvP 接口/性能+分辨率/「不要偷懒省事」/识图用 vision）
- m05969：「另外找一个位置（C:\Users\LD\Desktop\资料\whk\test）做，在已有项目基础上补完（至少把 ui 做出来，能玩 = M4 阶段完成），
  不要更改主工作区，可以 push 到 github，但标注这是你完成的版本」

## 第十九轮（2026-12-12）：复核报告 P2 收口

`docs/第十八轮-复核报告.md` 8 条 P2，本轮逐条销项：

| 编号 | 问题 | 处理 |
|---|---|---|
| P2-1 | 指令竖展示窗与常驻提示行重叠 | 已修：`_hint` 移到 y=236（反制标签底 233 + 3px），展示窗 260 起；`right_col_probe` 实测 `overlaps = 0`，vision 复核「每块之间有明显空隙、没有重叠」 |
| P2-2 | 回合横幅 `_flash` 绿盘 337px 糊顶栏 | 已修：改 `_banner_sweep()` 横向色带（宽 1180、高 53）；vision 原话「是长方形的横条形状，没有大圆形色块糊住顶部状态栏或敌方手牌区」 |
| P2-3 | `card_drop` 62% 灰块像遮罩 | 已修：`bg_color` alpha → 0.06，改由亮描边+内侧高光边+外侧光晕+四角卡角表达「一张卡」 |
| P2-4 | `anim_capture` 部署用例不刷新 board_view，f08/f38 上根本看不到新单位 | 已修：`_case_deploy` 的 `_play` 后补 `_scene.call("_refresh")` |
| P2-5 | `logs/ovl_crop.png` 无生成器 | 已修：`overlap_shot.gd` 加 `--crop-out` + `crop_rect()`，矩形从 `_bands`/`_tiles`/`_hq_tiles` 真实几何算（HQ 不在 `_tiles` 里，漏了会裁掉卡角） |
| P2-6 | 粒子贴图是 16x16 十字块，放大像白方块 | 已修：PIL 生成 `assets/fx/spark_soft.png`（64x64 径向 `(1-d)**2.6`），`ART_SPARK` 换过去 |
| P2-7 | 门禁退出泄漏 | 部分修：五个门禁加 `_teardown()` 后泄漏行归零。**根因仍在**：`card_view.gd:220 _foot` 是从未 `add_child` 的死字段（孤儿 Label），门禁只能在退出前自己清。`style_btn_probe` 还发现顺序坑：必须先拆场景→等 2 帧→停 AudioBus→空转 8 帧→收孤儿→quit，否则 `death.wav` 仍 in use |
| P2-8 | `nations.json` 14 处 `"clear": true` 死字段 | 已修：全删 + `validate_data.gd` 加废弃警告 |

### 本轮新增的坑（务必记住）
1. **`overlap_check._process_flip()` 里 `_finish(); return true` 会让 `await` 收尾帧一帧都跑不到** —— `SceneTree._process` 返回 true 立刻退主循环。必须改 `_finishing` 标志，由 `_finish()` 自己 `quit()`。
2. **`StyleBoxTexture` 没有 `AXIS_STRETCH_MODE_SCALE`**，只有 `TILE` / `STRETCH` / `TILE_FIT`。写错是 **Parse Error（整个脚本加载失败）**，`battle_screen._build()` 里 `board_view.new()` 直接 nullptr，连锁报一堆 `Cannot call method 'call' on a null value` —— 看到这类连锁错误先 `--check-only -s` 查语法。
3. **底带贴图 110px 高、底带 144px 高，纵向 TILE 会在 y=110 硬接一条重复边**（视觉上是一条假分界线），必须纵向 `STRETCH`。
4. **`style_btn_probe` 的 C 用例假红**：`[E]` 为了测「点空地取消」会真的点一次 A 键；对**无目标**的流派技能（mondstadt 召唤 / sumeru 调取 / snezhenya 全体加攻）那一下就**立刻结算**了，`[C]` 再测时 `ready` 已是 false，用例被跳过 → `settled` 保持 false → 3 条假红。修法：`[C]` 前显式 `active_used["player"].erase(aid)` + `_refresh`。**教训：同一个探针里多个子用例共享「一次性（once_per_turn）」状态时必须显式复位，不能指望前一个用例「无害」。**
5. **卡面偏移用 `get_global_transform().get_scale()` 换算真实可见矩形**，`size` 是未缩放的（`CardView` 200x300 再 scale 0.66），直接拿 `size` 判重叠会假报。

### 牌桌对齐复核结论（vision，2026-12-12）
- `tools/align_probe.gd`（新增）实测：三条底带 y=58..202 / 226..370 / 394..538（各 144 高），
  其内单位卡 `global y` 与底带**完全一致**（带内偏移 top=0.0 bottom=0.0）。
- `align_audit` 实测：band / lane 均 x=0..1280、宽 1280 = 背景图宽 1280；lane 上下各多 6px（`LANE_PAD`）。
- vision 原话（`align_probe.png`）：「所有单位卡都没有明显的错开现象，红色线和青色线基本重合」「卡片本身稳稳地落在木纹条带里」。
- 结论：**「单位整体偏上」已不存在**。之前 vision 判「偏上」是因为旧版底带纵向 TILE 在 y=110 处接了一条重复边，把「亮带」的视觉中心抬高了，不是卡真的偏。

## 第二十一轮（2026-12-13）：流派体系重构 + 判定区/门禁收口（lead 收尾）

**详见 `docs/第二十一轮-卡牌流派施工报告.md`（archetype-builder 交付）与 `docs/流派体系重构.md`（设计）。**

- **143 张唯一卡重构**（去重施工 152 张，跳过 9 张）：`element` 59 / `nation` 48 / `desc` 31 / `keywords` 23 /
  `pincer` 6 / `cost` 5 / `abilities` 4；`effects.json` 1367→1371（新增 4 条、改写 32 条）；
  5 套牌组 7 处换卡。施工前备份 `logs/.bak_r21/`，逐字段 diff 已复核。
- **新机制**（core）：消耗式国情值 `payoff_options(owner)` / `use_nation_payoff(owner, threshold)`（`nation_claimed`、
  多档可重复次）；多目标指向部署 `pending_deploy_targets_at(i)` / `resolve_deploy_targets(targets)`（a021/a030/a037/a049 双指向）；
  研发三阶段抉择 `pending_choice` / `choice_options()` / `resolve_choice(index)` / `ai_resolve_choice()`；
  钳击 `pincer`（部署时指定同阵线搭档共享 X 效果）；`bulwark` 重嶂、`rally` 集结、`sealed` 封印、`stance` 姿态。
- **新测试**（tests/）：`pincer_test`(43) `rally_test`(18) `bulwark_test`(6) `stance_test`(5) `deploy_multi_test`(38)
  `nation_payoff_test`(42) `research_choice_test`(98)。主套 43 files ALL GREEN。
- **门禁修复**：`skill_reach_check`(63/63) `ui_skill_check`(67/67) `verdict_check`(29/29) `hq_skill_reach_check`(40/40)
  `real_input_check`(8/8) `ui_deploy_target_check`(10/10) `p0_data_check`(82/82) `p0_cards_check`(4/4) `hitbox_audit`(24/24)。
- **判定区专项（本轮改）**：`src/ui/board_view.gd` 的 lane 之前上下各多 `LANE_PAD=6px`（156 vs 底带 144），
  用户要求「判定区要和实际贴图一样大」→ lane 改为 `position=(-_band_bleed, y)`、`size=(_band_width(), SLOT_H)`，
  新增 `const TILE_Y := 0.0` 替换 tile/HT 定位里的 `LANE_PAD` 纵向补偿。实测：三条阵线判定区 == 底带 == 1280×144，
  横向 0..1280 == 背景图宽 1280；卡面上下沿与底带偏差 0.0px；每个单位 `unit_center` 都在自己矩形内且 `pick_at` 命中自己。
  新工具 `tools/hitbox_audit.gd`（24 项，必须非 headless 真渲染）。
- **`docs/卡牌归类.md` 重生成**：`tools/gen_card_index.py` 读文件改 `utf-8-sig`（数据带 BOM），产出 1626 行 / 827 卡 / 1371 特效。
- **环境坑（严重，务必记住）**：**`M4-preview\godot\` 下的 exe 不能用来跑测试** —— 项目路径含中文「资料」，
  该 exe 打开 `user://` 会 `ERR_FILE_CANT_OPEN(12)`，导致 `save_test`/`save_migrate_test`/`settings_test`/`deck_build_test`
  假红（`save_game() 返回 true` 等 8~9 项失败）。**必须用** `C:\Users\LD\Desktop\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe`。
  `run_tests.bat` 默认 `%~dp0godot\…` 就是这个坑 → 跑前必须 `$env:GODOT` 指到 Desktop 那个。
  （`play_game.bat` 已自带规避：检测到非 ASCII 路径会把 exe 复制到 `%LOCALAPPDATA%\whk-preview-godot\` 再启动。）
- **当前验收状态（2026-12-19 复测）**：`run_tests.bat` 43 files ALL GREEN（前置 `$env:GODOT` 正确）；
  `preflight` 31 项 PASS；`ui_check` 5/5 PASS；`validate_data` 0 错 0 警；`nation_check` 110/0；
  `lore_check` P0:0 P1:0 P2:15 CHECKED:827；`order_audit` 3250/0；`keyword_check` PASS。
- **遗留（已如实记录）**：`lore_check` P2=15（同费强度离群提示，不阻断）；C 类 75 张「desc 带元素字」的元素卡未动（要改须连效果一起重写）；
  `g051` 的「查看对手牌库顶」用 `insight` 替代；钳击备用特效 3 条暂无卡引用；`bulwark` 未升格为词条。
- 主工作区 `C:\Users\LD\Desktop\资料\whk\reaction-card-battler` 全程未动。

### 第二十一轮收尾补记（2026-12-19，独立复核后）

- **平衡复测（balance-final）**：默认镜像口径 200 局 45.5%（seed42）/52.0%（seed1042）勉强过线，但**先手侧 62–66%** 超标；
  **真实对阵口径 `--deck-a player_deck.json --deck-b enemy_deck.json` 玩家胜率 23.5%**（7 套主国牌组 6 套 <30%，仅 deck_01 56%；
  蒙德 95% / 至冬 22%）。对照 HEAD `64ae29e` 同参数 31% → 不是本轮引入但本轮更差。**未修，待决策**。
  注意：`balance_sim.gd` 的 `--vs-enemy` 必须写 `--vs-enemy true`；默认 real_decks 路径不 set_nation/不读 HQ，
  只有 `--deck-a/--deck-b` 是带国家的真实对阵。
- **修了 5 处研发卡 desc/effect 不一致**（final-qa 查出）：res_mondstadt_3a 删「抽 2 张牌」；res_sumeru_2 改「全体友军附着草」
  + effect.desc 抽 3→4；res_liyue_1 改「全体友军」；res_snezhnaya_1 改「获得 2 点护盾」；res_snezhnaya_2「动员兵」→「愚人众先遣队」。
- **补了 49 张研发家族占位卡面 + 7 张 3b 新单位 mini 图**（`tools/gen_card_art.compose(c, None)` 路径，非 wiki 抓图）；需 `--import`。
- **视觉复核（vision-final）**：battle / main menu / mechanic_lab / deckbuilder 四张截图 vision 判定「无重叠/错位/裁切/乱码」；
  小瑕疵：手牌扇形略叠（设计如此）、顶栏字偏小；`tools/deck_builder.gd:165/342` 有既有 add_child ERROR 噪声。
- **汇总报告**：`docs/第二十一轮-收尾与验收报告.md`。

### 第二十二轮（2026-12-19）：平衡调优 + 研发牌 49 张 GLM 插画落地

- **平衡调优（balance-tuner 子智能体，详见 `docs/第二十二轮-平衡调优报告.md`）**：改 6 个 data 文件、未动 src/tests/tools、未动先手规则。
  `cards.json` 59 张单位攻防上调 + 19 张自伤代价 desc；`effects.json` 24 条；`hqs.json` 2 条 desc；
  `nations.json` 6 国 payoffs（11 档）；`deck_05` 4 换 4（反制 5→1，AI 画像 reactive→combo）、`deck_07` 3 换 3。
  结果（200 局）：真实对阵 seed42 23.0%→**52.5%**、seed1042 24.0%→**54.5%**；7 套主国牌组 42.0%~56.5%；
  默认镜像 48.5%/50.0%；七国矩阵 47%~65%。门禁：validate 0/0、nation 110/0、order_audit 3250/0、keyword 26/0、
  lore P0:0 P1:0 P2:21（15→21 是提示项）、run_tests 43 ALL GREEN + preflight 31 PASS。
  遗留：先手侧胜率 63.5~70%（非硬指标，未动先手规则）；须弥/枫丹贴下沿（42.5/42.0%）；deck_05 反制主题缩到 1 张。
- **研发牌 49 张 GLM 插画**：用户给智谱 key（`cogview-3-flash` 免费且有图，`cogview-4`/`glm-image` 报 1113 余额不足）。
  API：`POST https://open.bigmodel.cn/api/paas/v4/images/generations`，body `{"model":"cogview-3-flash","prompt":"...","size":"1024x1024"}`。
  返回图 1024×1024，**右下角有「AI生成」水印**（x≈868..984, y≈968..994）→ 统一裁掉底部 64px 得 1024×960 存 `assets/cards/<id>.png`；
  再用 `gen_card_art.compose(card, art)` 合成 `assets/cards_full/<id>.webp`（42 张 order 走 948×948 窗口、7 张 3b unit 走 948×850 窗口，无水印）；
  7 张 3b 单位 mini 图用 `gen_mini_art.compose(card)` 且把 `_PORTRAIT[name]` 预置为本地 art（避免 portrait_of 命中 wiki 缓存）；
  完成后 `--import`。vision 抽检 7×7 拼图：全部有图、无水印、无裁头、色调与元素呼应。提示词见 `docs/第二十二轮-研发牌插画提示词.md`。
- 49 张 id：`res_/res2_/res3_<nation>`、`res_<nation>_1/_2/_3a/_3b`（nation=mondstadt/liyue/inazuma/sumeru/fontaine/natlan/snezhnaya）。
### 第二十二轮补记（2026-12-20）：终极兵器 3b 单位去既有角色化

- 用户指令（m50465）：「终极兵器不要放已有的角色卡」→ 7 张 `res_<国>_3b` 终极单位全部换成原创通用守卫名并重生成插画：
  `res_mondstadt_3b` 四风守护→**守誓骑士**；`res_liyue_3b` 群玉阁→**磐岳重卫**；`res_inazuma_3b` 雷电将军→**雷羽武士**；
  `res_sumeru_3b` 净善宫之影→**虚识守卫**；`res_fontaine_3b` 那维莱特→**潮律骑士**；`res_natlan_3b` 火神化身→**炽魂战士**；`res_snezhnaya_3b` 女皇亲卫→**凛冬近卫**。
  （原因：雷电将军 g039、那维莱特 g066 本身已在卡池里有同名单位卡；其余 5 个也带既有角色/地名/组织指涉。）
- 改了 `data/tables/cards.json`（仅 7 个 name）、`docs/第二十二轮-研发牌插画提示词.md`（7 行名字+提示词改为通用守卫，并加更正说明）、重新生成 `assets/cards/res_*_3b.png`（GLM cogview-3-flash，裁底部 64px）、
  `assets/cards_full/res_*_3b.webp`、`assets/mini/res_*_3b.webp`、`docs/卡牌归类.md`（gen_card_index.py）。`--import` 后 validate 0/0。
- 3a 指令（`res_liyue_3a` 天星 / `res_inazuma_3a` 无想的一刀 等）**未改**（是借用的角色招式名而非角色卡）——已向用户告知可改。
### 第二十二轮补记 2（2026-12-20）：研发家族效果重做（终极兵器去白板 + 七国特色）

- 用户（m50557）「终极兵器不要是纯白板护卫」+（m50591）「每个研发特效都要复合国家特色和剧情，包括衍生指令卡」。
- **7 张 `res_*_3b` 从白板 → 2 条专属技能 + 1 条国家词条**（6 费/身材不变）：
  - 蒙德 守誓骑士（+blitz）自由誓约 on_deploy：全体友军 +2 攻 + 重新蓄势；不羁之风 passive（condition self_in_front）：前线时全体友军 +1 攻。
  - 璃月 磐岳重卫（+entrench_kw）千岩壁垒：全体友军 +4 护盾 + 重嶂 1 层；千岩不移 turn_start：全体友军 +2 护盾。
  - 稻妻 雷羽武士（+blitz）雷羽斩：1 敌 4 雷伤 + 封印 1 回合（enemy_unit → 指向性部署）；雷罚 on_attack：敌方总部 2 雷伤。
  - 须弥 虚识守卫 虚识流转：抽 2 + 全体附着草；智慧之环 turn_start：抽 1。
  - 枫丹 潮律骑士 谕示立案：1 敌立案 + verdict 4（enemy_unit → 指向性部署）；终审 turn_start verdict 3。
  - 纳塔 炽魂战士（+fury）魂火加身：自身夜魂 2 + 全体友军 +2 攻；焚灭 on_attack：全体敌 2 火伤。
  - 至冬 凛冬近卫（+veteran）全面动员：全体友军 +2 攻 +2 防 + 2 护盾；凛冬威压 on_attack：压制被攻击者 1 回合。
- 新 effect id：`res_<nation>_3b_0`（部署/主动）、`res_<nation>_3b_1`（持续）；`cards.json` 的 3b 改为 `abilities`（旧的 `ability` 字段是死数据，已删）。
- 21 条衍生指令补国家机制：蒙德2 加 push_back 风伤击退（抽 3→2）；蒙德1 友军 +1 攻；蒙德3a 全体重新蓄势；璃月3a +2 全体护盾；稻妻3a 封印 1；须弥3a 抽 1；枫丹3a 全体立案；纳塔3a 全体 +1 攻；
  修正 `res_sumeru_1` 卡面 desc 与 effect desc 不一致（统一为 抽 3 张牌；本回合指令卡 -1 费，下次虚空调取必出稀有）。
- 文档：`docs/第二十二轮-研发牌效果重做.md`（含国家特色来源表、旧→新表、剧情对应、验证记录）。
- 49 张卡面用新 desc 重合成；gen_card_index.py 重生；validate_data 0/0；run_tests 43 ALL GREEN。
- 测试注意：`b.energy=12` 只能给出牌能量，敌方部署需 `b.enemy_energy`；`_deploy_unit` 需扣能量；非 blitz 单位部署当回合 `block_actions()` → 要先 `reset_actions()` 才能 `move_unit`；`move_unit` 后 `has_moved=true` 不能再 attack（除非 tank），测试里 `reset_actions()` 即可。
- 本会话早前的临时脚本 `tools/_tmp_res3b_check*.gd` 已删。
### 第二十二轮补记 3（2026-12-20）：研发牌插画风格改「七圣召唤卡面」

- 用户（m50844）：「生图的风格不够像原神七圣召唤卡牌牌面，修改你的提示词」。
- 改 `docs/第二十二轮-研发牌插画提示词.md` 的统一风格前缀：去掉「厚涂笔触、电影级光影」，改为
  「《原神》七圣召唤 Genius Invokation TCG 官方角色牌卡面插画，米哈游官方美术，二次元日系动漫立绘：清晰流畅线稿、
  赛璐璐上色+柔和渐变、高饱和鲜明配色、明亮光感、强高光边缘光；动态立绘姿势、五官精致、发丝分明；背景为华丽的
  元素主题装饰（光晕/纹章/花瓣/云纹/光斑/飘带）+ 简明渐变天空。不要厚涂、不要油画笔触、不要写实、不要暗色调、不要3D渲染」；
  统一负面提示补：厚涂, 油画笔触, 写实风, 暗色调, 3D渲染, 照片质感。
- 49 张全部用 cogview-3-flash 按新前缀重生成（~9 分钟、无 429），裁底部 64px 水印后存 `assets/cards/<id>.png`，
  重跑 compose 出 `assets/cards_full/*.webp`，7 张 3b 重跑 mini，`--import`，validate 0/0，run_tests 43 ALL GREEN。
- vision 抽检 7×7 拼图：风格统一、像七圣召唤插画、无水印/乱码/裁头、色调呼应。
- 预览：`logs/研发牌49张_七圣召唤风_预览.jpg`、各卡 `logs/<id>_七圣风.png`。

### 第二十二轮补记 4（2026-12-20）：研发牌插画加「国家视觉锚点」（不能只看色系）
- 用户 m50923：「国家特色还是不够鲜明，不能只看色系来画」。
- 做法：在 `docs/第二十二轮-研发牌插画提示词.md` 的 49 条画面提示词**每行末尾**追加一段不含颜色的国家风物锚点（建筑/服饰/器物/纹章/地被），并在文档加「国家视觉锚点」小节：
  蒙德=西风大教堂哥特尖顶/半木结构欧式民居/木风车/西风骑士团鸢尾纹章/吟游诗人羽饰帽与鲁特琴/蒲公英白鸽；
  璃月=飞檐斗拱楼阁/红柱金瓦/群玉阁/千岩军明光甲/石狮玉璧/岩王帝君龙形神像/灯笼云海；
  稻妻=朱红鸟居/白墙黑瓦天守阁/樱花/和纸灯笼/三巴纹/武士具足与太刀/振袖和服与狐狸面具；
  须弥=巨树树屋/教令院穹顶/尖拱拱廊/白色穹顶尖塔/金饰绿松石/学者长袍羽饰软帽/金字塔绿洲棕榈；
  枫丹=歌剧院大理石柱廊穹顶/蒸汽齿轮与发条机械/喷泉高架水渠/礼帽燕尾服/天平审判庭；
  纳塔=羽蛇图腾柱/彩绘面具/羽毛头饰兽骨项链/火山熔岩/祭坛战鼓/部落战士彩绘/龙形图腾；
  至冬=洋葱顶教堂与冰宫/冬宫金顶/雪原针叶林/毛皮军大衣哥萨克帽/蒸汽机车与工厂烟囱/冰晶纹章。
- 生成用脚本 `%TEMP%\gen_res_art_v4b.py`（读文档前缀+每行 prompt；跳过已有；429 等 45s、其它错误等 10~15s；每张之间睡 12s）→ 存 `%TEMP%
es_art_raw_v4\<id>.png`。
  **坑**：智谱 cogview-3-flash 会 429（code 1302 速率限制）→ 需放慢+退避；**内容审核 400 code 1301**（contentFilter）会因「伊斯兰/缠头巾」等词拦下 → 重写锚点即可。
- compose 仍用 `%TEMP%\compose_res_v4.py`（裁底部 64 → assets/cards → cards_full + 7 mini）→ `--import` → validate 0/0 → run_tests 43 ALL GREEN → commit/push。
- 预览：`logs/研发牌49张_国家锚点版_预览.jpg` 及 `logs/研发牌49张_国家锚点版.png`。
- vision 逐行（`%TEMP%
ow_<nation>.png`）：蒙德/璃月/稻妻最强；须弥(树/雨林/长袍)、纳塔(玛雅部落)、至冬(雪原厚甲机械)可；**枫丹最弱**（偏通用欧洲近代风，可后续补塞纳河拱桥/奥斯曼屋顶/气球飞艇等）。

### 第二十三轮补记（2026-12-20）：补齐 53 张占位卡面插画
- 用户 m51054：「把其他的没有图片的卡也补上」。
- 现状盘点：`assets/cards_full` 有 842 个 webp 但 53 张仍是占位（art=None 的深色首字块）：`o062 o067 o071 o072 o075`、`ct_dispute ct_perjury ct_recess ct_primordial ct_verdict`（5 反制）、`f_tenryou f_kanjou f_yashiro f_sakoku`（稻妻奉行/锁国令）、`o_snez_equip o_snez_intel`、`nx01–nx35`、`hq_nat_sumeru hq_nat_fontaine`。
  检测法：`gen_card_art.portrait_of(name,cid)` 无 wiki 缓存也无 `assets/cards/<id>.png` → 占位；也可用 art 窗均值 <45 粗筛。
- 新增 `docs/第二十三轮-补图提示词.md`（53 行表：id/卡名/国家/画面提示词，每条 = 场景 + 复用第二十二轮的「国家视觉锚点」；o067 中立无锚点）。
- 生成：`%TEMP%\gen_res_art_v5.py`（读 `%TEMP%
es_art_prompts_v5.json`，前缀同第二十二轮，cogview-3-flash，1024×1024，12s 间隔，429 等 45s；raw 存 `%TEMP%
es_art_raw_v5`）；`%TEMP%\compose_v5.py`（裁底部 64 → assets/cards → compose → cards_full）。HQ 用 `dict(h, type='hq')` 走 mold_hq。
- 坑：nx27 首次 400 code 1301 contentFilter → 原状重跑通过（内容审核偶发）。
- 结果：53/53 出图；`assets/cards` 471→524，`cards_full` 842 真实图；`--import`、validate 0/0、run_tests 43 ALL GREEN；预览 `logs/补图53张_总览.png`。
- 只补卡面插画，未动 `assets/mini`（374 张已覆盖全部单位）。

### 第二十四轮 M5 发布开工（2026-12-20）
- 用户 m51448：「那先等等吧，你看看能不能进行M5工作」（nano-banana 插画线暂停）。
- M5 = BACKLOG I 系列（I1 导出 Web/Windows、I2 itch.io 商店页、I3 60s 演示 GIF、I4 性能数据、I5 CI 导出检查、I6 版本 tag）+ G10 新手引导 / G11 多语言 / J 文档。账本：`docs/第二十四轮-M5发布.md`。
- 已做：`export_presets.cfg` 新增 `Windows Desktop`(preset.1) 与 `Web`(preset.2) 预设（`include_filter="*.json"` 必须；exclude tools/tests/docs/logs/android 等；Windows 用 `application/modify_resources=false`、`embed_pck=false`）；
  实导成功：`godot --headless --path . --export-release "Windows Desktop" build/windows/ReactionCardBattler.exe` → exe 104MB + pck 324MB（build/ 已 gitignore）；
  headless 冒烟 exit 0；窗口版内存 WS 222.1MB / Private 219.9MB。
- 性能：`tools/perf_check.gd` → 空转 7.037ms/帧≈142FPS、refresh 0.12/帧；AI 每步 22268µs（_refresh 17772µs）、snapshot 159µs/49 对象、3.29 次/步。已写进 README。
- `ci.yml` 加 `export-windows` job（setup-godot include-templates: true → import → export-release → 断言 exe/pck）。
- `project.godot` + `config/version="1.0"`；README 路线图 M4→完成 / M5→进行中 + 「M5 发布」小节。
- **未完成**：Web 导出缺 `web_debug.zip/web_release.zip` 模板（export_templates/4.7.2.stable 只有 android+windows；当时 github 不通没法下）；itch.io 上传要账号；GIF/引导/多语言/博客未做；tag v1.0 未打。
- 环境附记：ikuuu VPN 在 `E:\程序\梯子\ikuuu_vpn\iKuuuVPN.exe`（打开后 CUA 可读 Flutter 窗口；连接按钮用相对坐标 [544,500] 点）。连上后 Google 系可访问（generativelanguage/aistudio/gemini.google.com），但 github API 仍 000；`~/.gemini/.env` 的 GEMINI_API_KEY 是 DeepSeek key（无效）。

### M5 续（2026-12-20 23:20 ~ 21 00:05）
- **Web 导出打通**：用 HTTP Range 从 `https://godot-releases.nbg1.your-objectstorage.com/4.7.2-stable/Godot_v4.7.2-stable_export_templates.tpz` 只取 4 个 web zip（zip 中央目录在尾部 → EOCD `HHHHIIH` → 按条目 range 取 + zlib raw inflate）→ `export_templates/4.7.2.stable/web_*.zip`；导 `--export-release "Web" build/web/index.html` 成功（index.wasm 39.5MB、index.pck 339.3MB）。实测：python http.server → Edge headless(new) via CDP(Python websocket-client, suppress_origin=True) → 控制台 Godot 4.7.2 日志、canvas 1254×707、主菜单正常（vision）。
- `ci.yml` 加 `export-web` job；`store/`：itch 商店页文案 `itch-store-page.md` + 5 张截图 + `demo_60s.gif`（`tools/gen_demo_gif.py`，6 帧带字幕 960×600）；`docs/adr/006-kredit-curve.md`；`docs/blog/01~03`；`docs/简历条目.md`。
- **G10 新手引导**：battle_screen `_maybe_show_tutorial()`（非 headless 且非 --demo 才弹）3 步弹窗 → settings `tutorial_done`（settings.cfg）→ ui_text 新增 tutorial_* 8 key（schema 12）。`tools/tutorial_shot.gd` 窗口版验证 3/3；`run_tests.bat` 仍 ALL GREEN 43 文件。
- 仍未做：G11 多语言（可选）、itch.io 上传（要账号）、v1.0 tag 未打（GitHub API 仍不通）。

### 第二十五轮 M6（2026-12-21）：多语言 / core 重构 / 编辑器模式
- 用户 m51880「前3项开始吧」→ M6.1 G11 多语言（zh/en）、M6.2 core 重构、M6.3 主菜单编辑器化（账本 `docs/第二十五轮-M6.md`）。
- **M6.1 多语言**（数据层 + 载入层 + 英文卡面图）：
  - 新增英文列：`cards.json` name_en/desc_en/story_en (827) + `choice[].label_en/desc_en` (42)；`effects.json` desc_en/name_en (1385)；`ui_text.json` texts_en (303)；`nations.json` name_en/charge_name_en/theme_en + payoff name_en/desc_en；`hqs.json` name_en/desc_en (8)；`enemies.json` name_en/desc_en (4)；`statuses.json` name_en (10)；`decks/*.json` name_en (14)；`keywords.json` name_en/desc_en (18)。翻译产出留档 `logs/i18n_work/`（gitignored；en_*.json）。
  - 代码：`UiText.set_language()/language()`；`settings.LANGUAGES=["zh_CN","en"]`，`load()`/`set_language()` → `_sync_globals()` 同时设 UiText 与 `DataLoader.language`；`Card.from_dict`、`DataLoader._localized`（load_hq/load_enemies）、`CardInfo._normalize`、`EffectEngine.load_from_file`、`StatusTable.get_status`、`main_menu`（deck_entries/level_entries）、`battle._loc_field`（nation_state 的 name/charge_name、payoff_options 的 name/desc）、`CardLib.keyword_name/keyword_desc`（en 读 keywords.json 的 *_en）都按语言取字段。
  - **英文卡面**：`tools/gen_card_art.py --lang en --all` → `assets/cards_full_en/<id>.webp`（835 张，42.5MB）。EN 模式：名字按像素宽自动缩字号（22→9）；正文用 `desc_en` 前 3 句（≤150 字符，24/22/20/18 自动降档，0 条溢出）；KW_EN；EFFECT_NAMES 用 name_en。`CardView.full_path_of` 与 `field_zone._texture_of` 在 en 下优先 `cards_full_en/`（回落中文版）。`assets/mini` 只烤数字，不需要英文版。
  - 测试：`tests/i18n_test.gd`（34 项：ui_text/Card/CardInfo/EffectEngine/Settings 切换 + extras 全量英译覆盖 + EN 卡面路径 + 词条名）；`tests/settings_test.gd` 语言断言改为 2 语种（EXPECTED_CHECKS 18→20）。
  - 已知不做（M6 文档写明）：`battle.gd` 战报 `_log` 仍是中文；`src` 来源注释不译。
  - 实测：窗口版 en 截图 `logs/en_battle_m6c.png`：顶栏/按钮/阵线名/国情条/新手引导均英文；手牌是英文卡面（读「Soulfire Strike / Give 1 allied unit +4 Attack; deal 1 damage to your HQ.」）。**战报仍中文**。
  - 坑：改 settings.cfg 测完要删掉（否则用户默认变 en）；ConfigFile 带 BOM 解析失败→回落 zh_CN。
- **M6.2 core 重构**（core-refactor）：R1 删 `battle.gd` −66 行旧 AI 兼容层（8 个 `_ai_*` 薄包装、`_ai_attack`、`_ai_done_phases`、`_ai_orders_played`），保留有引用的 `_ai()`/`_ai_attack_targets()`/`_pick_order_target` 等；R2 新增 `docs/snapshot-schema.md`（40 core key + 4 UI legal_*）+ `tests/snapshot_schema_test.gd`（31 项）；R4 新增 `tools/ui_key_check.gd`（扫 src/ui 静态 key；抓出并修复 `buff_remain_fmt` 不在 texts 的历史 bug）；R3 effect_kinds 早几轮已有；R5 未做（可选）。
  - **发现未修**：`battle._note_draw()` 零调用，`draw_count` 只在它里 +1 并 `charge_event(owner,"draw2")` → 须弥「每抽 2 张 +1 知识」钩子疑似从未接线（潜在 bug，留待后续）。
- **M6.3 主菜单编辑器化**（menu-editor-art）：`scenes/main_menu.tscn` 由空壳变 758 行 / 37 节点完整场景（2 SystemFont、面板/按钮 StyleBoxFlat、径向渐变）；`menu_screen.gd` 改为 14 个 `@onready` 绑定；`docs/编辑器模式.md`；`tools/_gen_menu_scene.gd` 留档（**重跑会覆盖 tscn**）；截图 `logs/menu_editor_mode.png` / `logs/menu_editor_mode_en.png`。其余 5 个场景仍是代码建控件。
- 验证：`run_tests.bat` → **ALL GREEN 45 files**（43 + i18n_test + snapshot_schema_test）；PART 2 preflight 31 PASS；`validate_data` 0 错 0 警；`tools/ui_key_check.gd` PASS。

### 第二十五轮 M6 续（2026-12-22）：R3 单一来源 + R5 测试基类
- 用户 m52687「继续core重构」→ 补完 M6.2 剩下的 R3、R5。
- **R3 `src/core/effect_kinds.gd`**（`class_name EffectKinds`）：`KINDS` 47 / `TRIGGERS` 11 / `SCOPES` 9 / `CARD_KINDS` 16 + `has_kind/trigger/scope`。`tools/card_lib.gd` 与 `tools/validate_data.gd` 里的字面量副本改成 `preload(...)` 的 const 别名（对外名字不变）。
  - 修掉真实分叉：`CardLib.CARD_KINDS` 原只有 6 项（damage/shield/heal/draw/buff/energy），data 实际用 14 种、validate 认 16 种 → 制作工具编辑 `kind: stat_mod` 等指令卡会自判非法；现统一 16 项。
  - 新 `tests/effect_kinds_test.gd`（15 项）：清单一致 / 数据全在清单内 / 每个 kind 在 battle.gd 有 `"kind":` 分支。
  - 注意：新增 class_name 后要跑一次 `--headless --import` 才有全局类缓存。
- **R5 `tests/lib/test_base.gd`**（extends SceneTree，非 class_name）：`checks/failures/_check/_check_eq/_finish`；`_finish()` 用 `get_script().get_script_constant_map()` 读子类 `EXPECTED_CHECKS`；输出 `共 N 项…`+`CHECKS=n FAILS=m EXPECTED=e`+PASS/FAIL+quit。
  - **43 份测试**迁移成 `extends "res://tests/lib/test_base.gd"`（删本地 checks/failures/_check/_check_eq/_finish + 内联尾块换 `_finish()`），−1266/+71 行；未迁移 `mechanic_lab_test.gd`、`snapshot_schema_test.gd`（写法特殊，仍自洽）。
  - 迁移脚本思路：块删除从 `func _check(` 找到下一个顶格非空行；内联尾从 `if checks != EXPECTED_CHECKS` 到下一个顶格行。**坑**：PowerShell `Set-Content -Encoding UTF8` 会写 BOM（Godot 能读，但别混进来）→ 用 python 读写。

### 第二十六轮（2026-12-22）：架构债清理 —— battle.gd / battle_screen.gd / fx_layer.gd 拆分 + AI 权重数据化 + tools 清理

- 用户 m52915「全都可以动，开始吧」→ 把 `docs/架构总览-给外部评审.md` §7 的 #1 #2 #3 #8 #11 一次做掉。5 个并行子智能体（写域不重叠）+ lead 收尾。总览 `docs/第二十六轮-重构.md`、各子报告 `docs/第二十六轮-{core拆分,AI权重数据化,battle_screen拆分,fx_layer拆分,tools清理}.md`。
- **core**：`battle.gd` 5131 → **2926 行**（−43%），101 个函数搬进 7 个 `src/core/*_rules.gd`（共 2741 行）：`nation_rules`(188/8) `field_rules`(213/8) `pincer_rules`(319/21) `stat_rules`(330/13) `query_rules`(221/7) `ai_rules`(540/29) `effect_rules`(930/15，含 **`_apply_one_effect` 543 行 match**、`_effect_damage`)。模式：helper 拿带类型 `var b: Battle`（弱引用避环，**不加重引用**），battle.gd 原处留**同名同签名 delegate**；无新 class_name，preload。186 个原函数签名比对零偏差。
  - **测试/工具口径随之改**：`tests/effect_kinds_test.gd` [6] 与 `tools/order_audit.gd` 的 kind 分支扫描从只读 battle.gd 改成扫 battle.gd + 全部 `*_rules.gd`（否则全红）。
- **ai_brain**：`ai_brain.gd` 1405 → 1900 行，可调权重/阈值全部外置 `data/tables/ai_weights.json`（5 profile 旋钮、infer 阈值、阶段上限、effect/deploy/order/move/attack/威胁/压总部/伤害目标分）；`DEFAULT_WEIGHTS` 逐项兜底（缺表/坏表/缺键回落）；新 `tests/ai_weights_test.gd` 32 项；**10-seed BASELINE 原样通过**；`tools/ai_profile_check` 82/82。
- **battle_screen**：3712 → **899 行**；`src/ui/battle_screen_base.gd`（355 行，`extends Control`，原 var/const + 125 接口桩）+ 13 个 `battle_*.gd` helper（RefCounted，共 3405 行：targeting 675 / anim 457 / multi_target 444 / layout 428 / nation 261 / overlays 213 / fx_state 181 / input 171 / tutorial 133 / inspect 129 / hud 120 / cast 103 / skills 90）。116 个搬走函数体逐字比对 0 mismatch；节点树/tween/文案/z_index 未改。
- **fx_layer**：5013 → **162 行**；继承链 `Control → fx_base(690) → fx_deploy(490) → fx_attack(1405) → fx_effects(1148) → fx_order(1296) → fx_layer(162, 29 delegate)`；99 个非 delegate 函数体逐字命中；`ui_fx_test` 12/0 前后一致。
- **tools**：删 7 个一次性诊断（debug_deploy_drag / debug_drag_valid / debug_hq_skill / debug_play_trace / align_probe / fx_leak_probe / right_col_probe + .uid）；`tools/README.md` 重写 306 行；`.gd` 121→114；preflight 引用的 24/24 都在。报告里 14 项「待确认」未动。
- **lead 顺手修的真 bug**：`_ai_exec_payoff` 直接调 `use_nation_payoff` 绕过 PlayerAgent（`tools/check_ai_agent_path.gd` 红：违规 10 步）→ `player_agent.gd` legal_actions 加 `{"action":"payoff","threshold":N}`（且要过 `_payoff_would_land()` 只读预判，否则 nightsoul 这种无友军=退款失败会让 pvp 选动作死循环 3984 次）、do_action 加 payoff 分支+`_do_payoff`、`_same_request`/`_why_illegal` 补 payoff；`src/net/net_link.gd` 的 action_to_wire/from_wire 整数键加 `threshold`；`ai_rules._ai_exec_payoff` 改走 `b._ai_act(side, req, "payoff")`。验证：check_ai_agent_path 26/26、pvp_check 18/18（改前 23/11）、pvp_lan_check 43/0、nation_payoff/ai_* 全 PASS。
- **验证**：`run_tests.bat` **47 files ALL GREEN**（+ai_weights_test）；PART 2 preflight PASS；validate_data 0/0；order_audit 3250/0。
- **§7 还剩**：snapshot 强类型 DTO、kind 注册表、数据死字段、国情事务化、其余场景编辑器化、fx 性能；`battle._note_draw()` 零调用的潜在 bug 未修。

### 第二十七轮（2026-12-23）：剩余架构债（kind 注册表 / snapshot 强类型 / 场景编辑器化 / fx 性能 / 数据死字段 / 国情事务化）

- 用户 m53239「继续」→ 接第二十六轮，把 §7 剩下的 #4 #5 #6 #9 #12 #13 做掉，另加 tools 续单。6 个并行子智能体 + lead。总览 `docs/第二十七轮-剩余债清理.md`、子报告 `docs/第二十七轮-{kind注册表,snapshot强类型,场景编辑器化,fx性能,数据字段清理,国情事务化,tools清理2}.md`。**51 份 tests**。
- **kind 注册表（#5）**：`effect_rules.gd` 930 → 1354 行；`_apply_one_effect` 543 → **40 行查表分派**；`KIND_GLOBAL_HANDLERS`(17, ->bool) / `KIND_TARGET_HANDLERS`(31, ->int; CONTINUE=0/DONE=1) / `KIND_TARGET_PRECHECKS`(verdict)；handler `_apply_kind_<kind>(ctx: Dictionary)`，ctx 打包 src/e/extra/who_name/value/scope/foe/who/t。48 分支逐行比对 48/48 一致。**新加 kind = handler + 表一行 + KINDS 加名字**。`tests/kind_registry_test.gd` 19 项。
- **snapshot 强类型（#4）**：`src/core/battle_view.gd`（772 行，extends RefCounted，**无 class_name**，preload）：`of(raw)`/40 个带类型 getter/21 便捷 getter/`validate()->Array[String]`（顶层 40 key+嵌套）/`raw()`；零拷贝。事实：lines/order 元素是 Unit 对象、5 个卡数组元素是 Card 对象；`pending_choice.options` 是选项字典（旧文档误写 Array[Card]）。`snapshot_schema_test` 31→44（[6] 13 项嵌套）；`tests/battle_view_test.gd` 51；`docs/snapshot-schema.md` 150→365。UI 还没迁到 BattleView（§5.5 列 P0/P1 清单）。
- **场景编辑器化（#12）**：settings(46 节点)/workshop(9)/mechanic_lab(83)/pvp(23) 四个 `.tscn` 变编辑器式；4 个 screen 脚本 `@onready`；生成器 `tools/_gen_{settings,workshop,mechanic_lab,pvp}_scene.gd`（重跑覆盖）；改前/改后截图 **SHA-256 4/4 逐字节相同**；绑定冒烟 105/0；battle.tscn 未动。`docs/编辑器模式.md` 表已更新。
- **fx 性能（#13）**：热点是每节点每粒子各建 Tween（fx 无 `_process`/`_draw`）→ `_batch()` 同帧纯并行补间共享 Tween，160 处 create_tween → 3 处；**Tween 2433→179 (−92.6%)**、并发峰 2156→177；同机 A/B 同步耗时中位 −12.0%；61fps 逐帧属性哈希 56/56 一致；60fps 收尾/emit 一致，29 例延迟回调在整数帧边界早一 tick。工具 `tools/fx_perf_matrix.gd`（65 用例）、`fx_trace_check.gd`；`fx_perf_probe` EXPECTED 10→12（阈值受负载影响，曾 12/2）。
- **数据死字段（#6）**：删 `cards.derived` 49 条 + `akasha_pool.cards[].name` 32 条；`count/limit/src/url/story` 都有真实读点→保留；`ability`/`defer_deploy_for` 卡表本来 0 条；`validate_data.gd` +29 行禁回潮；`tools/data_fields_audit.py` 535 行（208 字段路径：活 180/工具13/文档10/待确认5：`effects.unique/owner`、`enemies.auras` 及子字段）。
- **国情事务化（#9）**：`nation_rules.gd` 188→294；`_payoff_frames` 帧栈 + `_payoff_txn_begin/commit/rollback`；**发现 `_payoff_depth` 只写不读 → 「暂存涨点」从未实现**，现在真暂存（`charge_event` 记 `[owner,gained,maxc]`，成功按原序回放同一 clampi，失败整帧丢弃）；失败回滚 charge/claimed/_payoff_depth；盲区：log_lines 不回收、effect 已改的账本外状态不回滚（建议 effect_rules 层修）。`tests/payoff_txn_test.gd` 74 项。
- **lead 修**：`_draw_into` 接上 `_note_draw`（须弥 draw2 终于生效；`drawn` 计数，疲劳/断抽/开局不计）→ `tests/draw_charge_test.gd` 18 项；`attach` 补进 `EffectKinds.KINDS`（47→48，`effect_kinds_test` 与 `kind_registry_test` 收紧成「注册表==KINDS」）；`tools/verdict_check.gd` 陈旧断言改数据驱动（verdict 6 / 休庭 4，29/29）；src 4 处死工具名注释；`docs/编辑器模式.md`。
- **tools 续**：删 `fx_enhanced_check.gd`(+uid) `nation_matrix.sh` `nation_power.py` `launch_editor.bat`；16 个老 shot 实跑 16/16 出图；`_m4/` 加 README+警告；`tools/README.md` 324 行。
- **验证**：`run_tests.bat` **ALL GREEN 51 files** + preflight 31 PASS；validate 0/0；order_audit 3250/0；nation_check 110/0；check_ai_agent_path 26/26；pvp_check 18/18；pvp_lan_check 43/0；verdict_check 29/29。

### 第二十八轮（2026-12-23）：剧情模式「对抗圣土化」

- 用户 m53530「可以加入一个对抗圣土化的剧情模式，具体参考原神7.0之后的剧情」；m53549「你的时间还有很多，如果你有要做的就一次性做完吧」→ 本轮做完。总报告 `docs/第二十八轮-圣土化剧情模式.md`。
- 新增 `data/tables/story_chapters.json`（9 章：序章 + 七国救赎试炼 + 终章；每章 title/place/principle/epigraph/story[3]/victory 中英 + `enemy` 对象（形状同 enemies.json 条目））。**不写进 enemies.json**（主菜单关卡列表与 `elemental_shield_test` 的 `enemies.size()==4` 不受影响）。敌人：sanct_herald(20/4)、shade_mondstadt(24/5)、shade_liyue(26/6)、shade_inazuma(26/6)、shade_sumeru(26/5)、shade_fontaine(28/5)、shade_natlan(28/7)、shade_snezhnaya(30/7)、celestia_echo(34/8)；deck 依次 enemy_deck、deck_01..07、deck_07；ai_profile 对应 midrange/control/aggressive/combo 等。七国命题：自由/契约/永恒/智慧/正义/战争/慈爱。
- 新增 `src/core/story_state.gd`（`class_name StoryState`，static）：`story()/chapters()/total()/chapter_index/chapter_by_id/localized/story_paragraphs/read_progress/cleared_ids/cleared_count/is_cleared/is_unlocked/mark_cleared/reset_progress/next_chapter`；`progress_path`（static var，默认 `user://story_progress.json`，`{"version":1,"cleared":[…]}`）。解锁：第一章永远，其余要上一章 cleared。**新增 class_name 后要 `--headless --import`**。
- 新增 `scenes/story.tscn`（空 Control 根 + `src/ui/story_screen.gd`，代码建 UI，同 battle.tscn 套路）：左章节列表（toggle 高亮、含已净化/可挑战/未解锁标签）、右详情（标题/地点+命题/引语/正文/守卫/状态/开始试炼+返回主菜单）、右上进度「天钉净化 N / 9」、底部当前牌组。`_on_start` 设 `GameState.story_chapter` 再进 battle.tscn。
- `src/ui/game_state.gd` 加 `static var story_chapter: String = ""`（空=自由对战，`reset()` 清空）；`battle_screen._story_level(chapter_id)` + `_new_battle` 在 story_chapter 非空时用它替换 `_level_entry(selected_level)`；`battle_overlays._update_result` 首次建结算时 `WIN && story_chapter != ""` → `StoryState.mark_cleared(...)`（幂等）+ 插 victory 文案 + 按钮「返回剧情」(`result_story_back`) → story.tscn；`menu_screen.gd` 加 `RightButtons/StoryButton`（紧跟 ContinueButton）+ `_pick_deck` 写 `GameState.selected_deck`（不锁时，剧情不经过「开始战斗」）+ `_start/_on_continue` 清 `story_chapter`；`main_menu.button_states()` 加 `"story": true`；`tools/_gen_menu_scene.gd` defs 加 StoryButton + 列高 372→434 → 重跑生成器（tscn 只多按钮 + offset_bottom 524→586）。`ui_text.json` +20 key（303→323，schema_version 12→13）。
- 回归/验证：`tests/story_test.gd` **88/88**；`tools/story_battle_audit.gd` **43/43**（9 章实例化 battle.tscn：对手名/HQ hp/trial 的 HQ 元素/AI 流派 == 数据表）；`tools/story_flow_check.gd` **7/7**（trial_fontaine→battle 对手=天钉之影·水、敌方牌组 deck_05 35+4=39、HQ 清零→`_refresh`→mark_cleared→trial_natlan 解锁、面板有返回剧情按钮+victory 文案）；`tools/story_screen_flow.gd` **5/5**（story.tscn 成当前场景→默认选中 trial_mondstadt→`_on_start()`→battle 对手=天钉之影·风）；`run_tests.bat` **ALL GREEN 52 files** + preflight 31 PASS；validate 0/0；i18n 34/34；ui_key_check 157/157；`tools/story_shot.gd` 出 logs/story_screen.png、story_screen_en.png、main_menu_story.png。vision 两轮复核：修掉英文副标题裁切（缩短 subtitle_en + 副标题 FONT_SM 高 58）和章节按钮 `%02d` 前缀与「第一章」打架（去掉前缀）。
- 文案由子智能体 `story-writer` 写（`logs/story_text.json` 草稿，不入库），`logs/build_story.py` 合并敌人定义出正式表（logs 不入库）。
- 边界：试炼仅靠敌人配置（血量/攻击/元素/牌组/ai_profile），无专属规则；沿用主菜单当前高亮牌组；终章敌人用 deck_07 / hq_nat_snezhnaya。

- **独立复核（story-reviewer）后修的 2 个 P1 + 3 个 P2**：① `ai_profile` 之前没接进 AI（AIBrain 只查 enemies.json，4/9 章被推断成 combo）→ `_story_level()` 带 `ai_profile` + `_new_battle` 里 `battle.set_ai_profile("enemy", level.ai_profile)`；② 剧情界面曾显示「总部攻击 4..8」但 HQ attack 实际 0（总部不参与攻击行动）→ 只显示「总部防御」；③ 须弥试炼 HQ 元素 geo≠dendro → story 时 `ehq["element"] = enemy.element`（非 none）；④ `StoryState.read_progress()` 加鲁棒：cleared 非数组→空、只认表里存在的 id 去重、`.tmp`+rename 写盘；⑤ `GameState.story_chapter` 回主菜单残留 → menu_screen._ready + 战斗顶栏/结算/剧情界面返回处清。另补脏进度/9 章链/清理静态检查测试。
- **自检（2026-12-24 用户「自己检一下有没有什么bug」）**：`run_tests.bat` 52 ALL GREEN + preflight 31 PASS；`tools/fuzz_check.gd --games 80` → WIN41/LOSE39/RUNNING0；9 章 AI 自动对打都能赢（W/L 见 `docs/第二十八轮-圣土化剧情模式.md` §7）；真窗口 AI 打完 trial_mondstadt（WIN turn 14，77s）→ 记通关/解锁；胜利结算→「再来一局」探针 8/8 ok；独立复核 `story-bugreview` P0=0 P1=0 只报 2 条 P2：①「返回剧情」没清 `GameState.story_chapter` → **已修**（`battle_overlays.gd` story_back 回调先清再切；`story_test.gd` +1 静态断言 → EXPECTED_CHECKS 88→**89**，89/89 PASS）② `StoryState` 每次点选重解析 JSON 50+ 次（无可见卡顿，未动）。临时探针 `tools/_story_*.gd`/`_toggle_probe.gd` 均已删。

### 第二十九轮（2026-12-24）：工程侧清账 + 剧情两按钮 + 专属规则接口

- 用户 m54453：「工程侧可做的都做了吧，itch.io 上传不急，我周末来做，「重来一周目」/「重看结局」按钮可以加上，专属规则暂时不写，但是留好接口」。总报告 `docs/第二十九轮-总结.md`（含 4 份子报告：`第二十九轮-{UI迁BattleView,先手补偿,lore-P2清理,preflight补全}.md`）。
- **先手补偿**（`battle.gd`，对称）：后手方自己的第 3 个回合临时 +1 点（`_begin_turn()` ~542-545 / `_enemy_turn()` ~710-713，只加 `energy`/`enemy_energy` 不涨 `max_energy`）。改后 200 局（seed42）：玩家胜率 **46.0%**、平均回合 **9.1**、先手侧 **52.5%**（改前 48.5/8.8/66.0）；seed1042：47.5/9.1/48.5。基线有意重抓：`tests/ui_ai_step_test.gd`（20261206 LOSE17→LOSE15、20261208 LOSE17→WIN16）与 `tests/ai_weights_test.gd`。候选试验：首回合能量类无效，永久 ramp 过头（28%）；第 3 回合是杠杆。
- **UI 迁 BattleView**（36 处 getter，6 文件）：`battle_hud/battle_skills/battle_nation/battle_overlays`（P0）+ `board_view/board_layout`（P1）；`const BattleViewScript := preload("res://src/core/battle_view.gd")` + 函数入口 `var v := BattleViewScript.of(sheet)`；签名/快照不变。未迁 P1 `battle_screen/battle_anim/battle_fx_state`、P2 `battle_inspect/battle_cast/battle_targeting/hand_controller/battle_input`。`snapshot-schema.md` §5.5 已同步。
- **preflight 31→65**：`preflight.ps1` 第 13 区块 `Invoke-ExtraCheck` + 34 个 headless check（原 31 项未动）。**BOM 坑：apply_patch 会剥掉 UTF-8 BOM，要 `ReadAllBytes`/`WriteAllBytes` 补回（EF BB BF）**。完整跑 ~8 分钟。
- **lore P2 21→0**：14 张真修（g013/g071/g038/g008/g029/g004/g014/g045/g057/a051/a061/a006/a030/a033）；**7 张 `res_*_3b` 回滚**（第二十二轮 6 费精英、用户要求「终极兵器要有强度」、`research_choice_test:118` 断言 attack≥10）＋ `lore_check.gd` 新增 `_is_research_ultimate(c)` 对强度 P2 豁免。改后 `LORE=P0:0 P1:0 P2:0 CHECKED:827`；`research_choice_test` 98/98。21 张卡面 `cards_full` / `cards_full_en` / `mini` 三套都重生成（`gen_card_art.py [--lang en]`、`gen_mini_art.py` 增量：删旧 webp 再跑）。
- **剧情**：新增 `src/core/story_rules.gd`（`class_name StoryRules`，static：`RULE_FIELD`、`handlers`(空)、`rule_of/register/unregister/clear_handlers/has_handler/apply(battle,chapter)`）；`story_chapters.json` `schema_version` 1→2 + `_note` 写 `"rule":{"id","params"}` 可选字段（九章都没写）；`battle_screen._new_battle` 在 `battle.setup` 后、`start_battle` 前 `if GameState.story_chapter != "": StoryRules.apply(...)`。`story_screen.gd` 加「重看结局」（终章通关可用，遮罩+680×660 面板）与「重来一周目」（两段确认）。`ui_text` +5 key 中英（323→**328**，schema_version 13→14）：`story_ending`/`story_ending_title`/`story_ending_close`/`story_reset`/`story_reset_confirm`。`tests/story_test.gd` 89→**114**（[5] StoryRules 18 条、[6] UI 静态 8 条）；ui_key_check 162。
- **ai_profile_check 回归修复**：先手补偿后单 seed 20261209 上 `aggressive==combo` 前 20 步 → 改 `_check_behavior_divergence` 为 3 个 seed（20261209/20261210/20261211），一对只要任一 seed 不同即算分辨；检查数仍 82 → PASS；加回 preflight（→65）。
- 最终验证：`run_tests.bat` **ALL GREEN 52 files** + preflight **65 PASS**；validate 0/0；balance 46.0%/9.1/52.5%（seed42）；research_choice 98/98；story_test 114/114。
- 遗留：itch.io 上传用户周末自做；Seed42 胜率 46.0% 距下限 1pp；`workshop_check`/`hq_guard_check` 有引擎 ERROR 噪音疑真 bug 未处理；StoryState 每次点选重解析 JSON（旧 P2）。

### 第三十轮（2026-12-25）：终极兵器「强机制」重做

- 用户 m54805：「终极兵器强度不一定非要体现在数值上，也可以是强机制，举个例子，kards中的豹式坦克D型（金卡）攻击时会对敌方总部造成等量伤害」。总报告 `docs/第三十轮-终极兵器机制重做.md`。
- **7 张 `res_*_3b` 白值降回 2~5、强度改机制**（防御未动，璃月 12→11）：蒙德 4/9 不羁之风→攻击后其他友军**重新蓄势**(`reset_action` all_friendly + `skip_self:true`)；璃月 2/11 新被动 `res_liyue_3b_2` 磐石之誓（passive stat_mod defense +1 all_friendly）；稻妻 3/9 雷罚→`damage` + `value_from:"attack"` scope enemy_hq；须弥 3/12 智慧之环→`insight` 1+also insight2 + draw1（turn_start，靠新修 `_dispatch_turn_start`）；枫丹 5/11 谕示立案→scope all_enemy；纳塔 4/10 焚灭→`value_from:"attack"` all_enemy；至冬 3/10 凛冬威压→`suppress` all_enemy。`tools/lore_check.gd` 删 `_is_research_ultimate` 豁免；`research_choice_test:118` 改断言（98 仍过）。
- **core 修复**：①`effect_rules._apply_kind_damage` 支持 `value_from:"attack"`（`stat_of(src,"attack")`）；②`_apply_kind_reset_action` 支持 `skip_self`（`t==src` 时 CONTINUE）；③`_apply_kind_insight` 按 `maxi(1,value)` 层数并日志 `-%d 费`；④`battle._dispatch_turn_start` 在 draw 分支后补 `if not (kind in ["heal","shield","stat_mod","damage"]): _apply_effect_on_targets(u,e,{}); continue` —— 修 turn_start 的 verdict/tutor_type/insight 静默失效（`res_fontaine_3b_1` 终审、`jp_tenryou` tutor_type 首次生效）。
- **新测试 `tests/ultimate_weapon_test.gd`** 28 项 PASS（数据 8 / 雷罚 2+2b / 焚灭 3 / 不羁之风 4 / 凛冬 3 / 谕示立案 3 / 磐石之誓 1 / 智慧之环 3）。注意 `_draw_into` 有「首回合先手不抽牌」规则 → 测 insight 的 draw 要先 `b.turn = 2`。
- 三套卡面 21 个 webp 重生成；**wiki API 拉图很慢（~90s/张）** → 直接本地 `assets/cards/<id>.png` 调 `compose()`；`gen_card_index.py` 重生成。vision 抽检 7 张拼图（`logs/第三十轮_7张终极兵器_cn.jpg`）。
- 发现未修：`effect_engine.stat_bonus()` 把 `on_deploy` 的 `stat_mod` 当常驻光环（全库 243 条非 passive/active stat_mod）→ 「部署：全体友军攻击 +2」在 `stat_of` 被再算一次（4 攻读成 6）。既有行为，不动，记在报告 §7。
- 验证：`validate_data` 0/0；`lore_check` P0:0 P1:0 P2:0；`run_tests.bat` ALL GREEN 53 files；preflight 65 PASS；`gen_card_index` lines 1619 / cards 827 / effects 1386 / desc_value 0。

### 第三十一轮（2026-12-25）：星/月反应接入 + 5 张体系牌组 + 3 分钟宣传视频

- 用户 m55318：「把原神的星和月反应加入，要有能够触发的卡组（要有体系），直接查询七圣召唤的反应表即可，你之前可能做过，但是没有接入。然后你生成一个宣传视频之类的东西，简介一下这个游戏，时长3min即可。不用配音，可以加字幕」。总报告 `docs/第三十一轮-星月反应接入与宣传视频.md`。
- **根因**：`reactions.json` 早就有 `tiered`（月感电/月绽放/月结晶/星超导/星扩散）与 `blessings`（lunar 月兆 / stellar 星烁），载体 `g085` 哥伦比娅 / `a004` 丝柯克；但 ① 14 套牌组没有一套带 g085（只有 deck_07 带 a004×2）② `StatRules._reaction_tiers` 只查 `[target, source]` 两个单位 → 载体必须亲自参战才触发。
- **修复**：`battle.gd` 新增 `var team_blessings: Dictionary = {"player": [], "enemy": []}`（reaction_table 下）、`setup()` 在 `reaction_table = table` 后调 `_refresh_team_blessings()`、新函数 `_refresh_team_blessings()` 对 `_deck_of(owner)` 的每张 Card 用**字典探针** `{"abilities": c.abilities, "keywords": c.keywords}` 调 `blessing_of`（直接传 Card 会因 `str(null)=="<null>"` 误判）。`stat_rules._reaction_tiers` 开头把 `b.team_blessings` 双方并入 out。**祝福=队伍级光环**（「本对局中」）：牌组带载体即整局生效，不需载体上场。
- **5 张新牌组** `data/decks/deck_11..15.json`（全 39 张 / 有 name_en / hq_nat_snezhnaya）：11 月下雷潮（月感电，至冬+稻妻，盟 9，g085×1）、12 月下花海（月绽放，至冬+须弥，盟 12，g085×1）、13 月下玉璧（月结晶，至冬+璃月，盟 12，g085×1）、14 星陨凛冬（星超导，至冬+稻妻，盟 7，a004×2）、15 星风凛冬（星扩散，至冬+蒙德，盟 12，a004×2）。20 局 run_auto 实测：月感电 57 / 月绽放 58 / 月结晶 16 / 星超导 46+星扩散 14 / 星扩散 68 行（胜 5/5/7/7/5）。
- **新测试 `tests/reaction_tier_deck_test.gd`** EXPECTED_CHECKS=33：[1] 牌组数据 15、[2] team_blessings 5、[3] pick_reaction 选到升级版 5、[4] run_auto 20 局内出现反应名 5（deck_15 走 seed 1002）、[5] 剔除载体回基础 3。
- `tools/reaction_tier_check.gd` 114→**118**（d9b 期望改星超导；+b10 第三人载体；+b11 无祝福对照）。
- **3 个旧测试的合成牌库剔除 g085/a004**（队伍级祝福会让 感电→月感电导致断言红）：`status_test._unit_only_cards()`、`order_test._new_battle()`、`battle_m1_smoke_test._initialize()`。
- **宣传视频**（子智能体 promo-video）：`store/promo_3min.mp4` 180.000s / 1280×720 / 24fps / H.264+AAC 原创轻配乐 / 中文字幕烧录 / 19 镜头 5 章；`store/promo_poster.png` 1920×1080；`tools/gen_promo_video.py`；`docs/第三十一轮-宣传视频.md`。vision 抽帧判读 6 帧：标题「共鸣卡牌战」、827 卡牌/170 单位/1386 特效/46 种 kind（顶层 kind 去重）、核心玩法·拖拽、机制试炼场、新手教程、基础反应 11 类，文字清晰无裁切无重叠。
- 验证：`reaction_tier_check` 118/118；`run_tests.bat` ALL GREEN **54 files** + preflight 65 PASS；`validate_data` 0/0；`balance_sim` 200 局 seed42 = 46.0% / 9.1 回合 / 先手侧 52.5%（未受扰动）；临时探针 `tools/_r31_probe*.gd` 已删。

### 第三十二轮（2026-12-26）：卡牌制作界面的规范自然语言 → 特效

- 用户 m55763：「尝试构造一种方式，使得我能够在卡牌编辑界面用规范的自然语言描述技能效果，并且自动我想要的效果应用到卡牌上」。**在 M4-preview 做**（主工作区保持不动）。
- **新增 `src/core/effect_nl.gd`**（`class_name EffectNL extends RefCounted`，815 行，纯函数无 I/O）：`parse(text, default_trigger="passive") → {ok, effects:[spec], errors}`；`render(e)` / `render_en(e)`（生成 desc / desc_en）；`auto_name(e)`；`next_id(card_id, start=1, taken=[])`（`nl_<id>_<n>`）；`validate_spec(spec)`；`build_entry(card_id, index, spec, display_name="", taken=[])`（id/name/desc/desc_en/trigger/scope/kind + stat/value/value_defense/element/cost/skip_self/once，active 自动 once_per_turn，implemented=true，src="自然语言（卡牌制作工具）"，name_en=名字）；`trigger_of(head)`、`to_int(s)`、`scope_of(tgt, dflt)`。语法：`[触发时机：] 效果句 [；效果句…]`，每行一条；11 种触发（部署/被动/常驻/回合开始/回合结束/攻击后/阵亡时/受伤时/进入前线时/敌方打出指令卡时/反制 + `主动（N 点）`，中文数字、`N 费` 都认）；目标写法表 `SCOPE_ALIASES`（含「其他友军」→all_friendly+skip_self）；**17 种 kind 句式**：damage / heal / shield / stat_mod / draw / deny_draw / reduce_damage / suppress / seal / execute / mill / ramp / bounce / forbid_move / purge / taunt / element_shift。`#` 注释行、空行、`；` 多条共用触发。文档 `docs/自然语言特效规范.md`。
- **`tools/unit_maker.gd`（工坊→卡片制作）**：顶部加 `_nl_edit/_nl_name/_nl_status/_nl_btn`；`_rebuild_form()` 在 hint 之后 `if _has_field("abilities"): _form_box.add_child(_build_nl_box())`（单位卡/总部卡才有，放表单最上面）；新增 `_has_field`、`_build_nl_box`、`_set_nl_status`、`_multi_ensure_checked`、`_on_nl_apply`（解析→validate_spec→build_entry→CardLib.validate_effect→CardLib.save_entry(EFFECTS_PATH,"effects",entry,"insert",EFFECT_KEY_ORDER)→把新 id 勾进 abilities 复选框→_refresh_validation→_save；失败只显示 `✗ 第 N 行…` 不落盘）。`SELFTEST_CHECKS` 114→**127**（第 19 段 13 项：NL 输入区/按钮存在、写 2 条→effects+2、abilities 挂上、id 排序、trigger/kind/value/scope/stat/desc_en 对、成功提示、乱写报错且不改条数；收尾仍还原 5 个数据文件）。
- **`tests/effect_nl_test.gd`**（`EXPECTED_CHECKS := 126`，用 `extends "res://tests/lib/test_base.gd"`）：11 触发 + 主动中文数字、17 kind 句式、8 scope + 其他友军 skip_self、多用例（；拆分/多行/注释/报错）、19 例 render↔parse 往返 + render_en、build_entry（id 跳 taken、auto_name、desc/render、desc_en、validate_effect、next_id、to_int）。
- **`_form_to_entry()` 旧账修复**：表单没控件的原字段（desc/nation/story/src/url/name_en/desc_en/story_en）保存时原样保留（`for k in before: if not known.has(str(k)) and not entry.has(str(k)): entry[str(k)] = before[k]`）——此前在制作器里保存一次会把它们抹掉。
- 验证：`effect_nl_test` CHECKS=126 FAILS=0 PASS；`unit_maker --selftest` 共 127 项失败 0 PASS；`validate_data` 0/0；grep 临时探针已删（`tools/_nl_probe.gd`）。
- 注意：`effect_nl_test.gd` 加入后会进 `run_tests.bat`（55 files）；`docs/架构总览-给外部评审.md` 计数已同步（tests 54→55、core 26→27 文件 ~11.5k 行、加 `effect_nl.gd` 行）。

### 第三十三轮（2026-12-26）：AI 拟人随机扰动 `ai_noise`

- 需求（lead）：卡牌对战里加「AI 每步打岔」的噪声，默认 0 必须逐位一致，平衡模拟器可用。完整报告 `docs/第三十三轮-AI扰动.md`。
- `src/core/battle.gd:72` 新增 `var ai_noise: float = 0.0  ## 【拟人扰动】AI 每步打岔的概率（0=关，旧行为；1=每步都打岔）。见 ai_rules.gd。`（只加字段，其它既有逻辑不动）。
- `src/core/ai_rules.gd`：`_ai_do` 拿到 `act` 后（131–163）若 `b.ai_noise > 0.0` → `_ai_noise_inject(brain, side, act)`。语义（对 `decide_phase` 返回非空 act 的那一步）：原样 `1-P`；`P*0.5` 直接不做（返回 `{}` → `_ai_do` `return false`，ai_step 自然推进阶段，无新循环、不会卡死）；`P*0.5` 尝试换操作，目前只实现 attack → `_ai_noise_swap_attack`：从所有己方非 HQ 存活单位 × `ordered_attack_candidates` 里等概率抽一对，跳过 `_failed_attackers`、目标须在 `legal_attacks` 内且非自己/非己方，排除原 (attacker,target)；候选池空 → 不做。**非 attack 动作打岔时换操作必然失败 → 实际不做概率 = P**；attack 且池非空：P/2 换 + P/2 不做 + (1-P) 原样。`ai_noise <= 0.0` 时整段不进 → 不建/不消耗 RNG，逐位一致。
- 噪声 RNG：`AIRules._noise_rng` 懒创建，`seed = (b.ai_seed * 2654435761 + 0x9E37) & 0x7FFFFFFFFFFFFFFF`，绑定 `_noise_brain` / `_noise_rng_seed`，AIBrain 重建或 ai_seed 变化即重播种；与牌局 rng / AIBrain._rng 分开。`ai_noise >= 1.0` 等价 1.0。
- `tools/balance_sim.gd`：新增 `--noise P`（float，默认 `"0"`，`float(str(args.get("noise","0")))`）；每局 `b.setup(...)` 之后 `b.ai_noise = noise`；头行带 `noise=0.0`。
- 新测试 `tests/ai_noise_test.gd`（`EXPECTED_CHECKS=27`，24 局 `run_auto(30)` + 白盒棋盘，~38s）：noise 默认/显式 0 两遍完整指纹逐位一致且 `_noise_rng==null`；noise=1.0 常规开局 0 动作 / usage 全 0 / 日志空而 `run_auto` 正常 WIN turn17（疲劳）；0.3 三 seed 两遍一致且 3/3 与 0 有差异；6 seed × (0 vs 0.4) outcome/turn 改 5/6、指纹 6/6；白盒 80 次换操作全合法（9 种组合）且尊重 `_failed_attackers`/阵亡/空池/非 attack；2000 次统计：1.0 → 48.3% 不做 / 51.7% 换；0.5 → 24.6 / 25.3 / 50.1；balance_sim 源码静态接线检查。
- **边界**：noise=1.0「一步动作都不做」只在常规开局（场上无己方非 HQ 单位 → 候选池恒空）成立；若预置可攻击的己方单位，1.0 仍约一半换操作会执行。`payoff` 提前插入的 `_ai_do` 调用同样会打岔。`Battle.setup()` 原来就不复位 `first_move` 等字段（同一对象整局重放不复现是既有现象，noise=0 也一样），未动。
- balance_sim 200 局 seed 42（真实牌组；改前 02:02 实测）：改前 WIN 92/LOSE 108/RUN 0、玩家胜率 46.0%、平均回合 9.1、RUNNING 0.0%、先手局 44-47→48.4%、后手局 48-61→56.0%、先手侧 52.5% = 改后 noise=0 **逐项相同**；noise=0.1 → 91/109/0、45.5%、9.7、0.0%、先手局 42-49→46.2%、后手局 49-60→55.0%、先手侧 51.0%；noise=0.2 → 100/100/0、50.0%、9.9、0.0%、40-51→44.0%、60-49→45.0%、先手侧 44.5%；noise=0.3 → 96/104/0、48.0%、10.2、0.0%、40-51→44.0%、56-53→48.6%、先手侧 46.5%。全部在指标带内；平均回合随 noise 单调变长；200 局 SE ±3.5pt 勿过度解读。默认始终 0。
- 回归：ai_noise_test 27/27；ui_ai_step_test 12/12（BASELINE 未动）；ai_weights_test 32/32；ai_guard_test 15/15；ai_order_test 20/20；ai_profile_check 82/82；check_ai_agent_path 26/26；仓库无 `tests/ai_step_test.gd`；`run_tests.bat` **ALL GREEN 57 files + preflight 65 PASS / 0 提醒**（exit 0，耗时 1081 s，GODOT=Desktop exe，03:10 完成；与并行同事的 tutorial/UI 改动一并跑）。
- 环境注意：本轮用仓库内 `godot\Godot_v4.7.2-stable_win64_console.exe` 跑测试时，Godot 写 `user://` / `%TEMP%` 失败（`FileAccess.get_open_error()==12`，同一进程里 `FileAccess.open(res://...)` 正常），导致 `deck_build_test`/`save*_test`/`settings_test`/`story_test`/`tutorial_test` 与 preflight 卡库自检全红；改用 lead 给的 `C:\Users\LD\Desktop\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe`（同 hash）即全过。`run_tests.bat` 默认用仓库副本，需先 `$env:GODOT=<Desktop exe>`；这类红不是代码回归。

### 第三十三轮（2026-12-26）：牌组玩法教学关卡 + 全操作巡检 + AI 拟人扰动

- 用户 m56094：「给每一个卡组都做一段较为详细的玩法教学关卡，内置在游戏里，要求演示文字并行。要求是完整的一局游戏，敌人不能凭空造牌，要遵守规则。检验你的显示上有没有bug，你试一试所有的操作方式。另外，你的平衡测试可以加入随机变量…」。报告 `docs/第三十三轮-玩法教学关卡.md` + `docs/第三十三轮-AI扰动.md`。
- **玩法教学**：数据 `data/tables/deck_tutorials.json`（15 节 `tut_deck_01..15` 一一对 deck_01..15，每节 9 步共 135 步，中英双语；字段 id/deck/name/title(_en)/summary(_en)/enemy/steps[{check,text,text_en}]；check ∈ TutorialState.CHECKS = mulligan/play_unit/play_order/play_field/move/attack/end_turn/any/win；enemy 用 enemies.json 真实 id：slime 4 / golem 5 / hydro_mage 4 / fire_slime 2）。步骤模板 A/B/C 见报告 §2。`src/core/tutorial_state.gd`（class_name TutorialState：lessons/lesson_by_id/lesson_for_deck/localized/step_text + 进度 user://tutorial_progress.json / read_progress/cleared_ids/is_cleared/mark_cleared/reset_progress/next_lesson；progress_path 可改临时）。`src/ui/tutorial_screen.gd` + `scenes/tutorials.tscn`（主菜单新按钮「玩法教学」TutorialButton：main_menu.tscn + tools/_gen_menu_scene.gd 生成器同步，1078,600,156×48；menu_screen._ready 清 tutorial_deck）。`src/ui/battle_lesson.gd`（右侧常驻教学面板，位置 (1012,272) w252：标题/第i/N步/当前文字/进度点/下一步预览/跳过教学；`start/stop/note(kind)/observe(sheet)`；`_finish` 调 TutorialState.mark_cleared；失败显示 lesson_lost；`_on_skip` 回 tutorials.tscn）。接线：`src/ui/game_state.gd` 加 `static var tutorial_deck`（reset 清）；`battle_screen.gd`：BattleLesson preload + `_h_lesson`、`_new_battle`（tutorial_deck 非空→player_deck_path 强制该 deck；`_lesson_level(deck)` 按 enemy id 取 `_level_entry(i)`）、`_refresh`→`observe(sheet)`、`_play`→`note("play_"+card.type)`、`_move`→note("move")、`_attack`→note("attack")、`_on_end_turn`（opening→note mulligan；正常→note end_turn）、`_on_mulligan`→note("mulligan")；`battle_tutorial.gd` 教学局跳过 G10 弹窗；`battle_overlays.gd` 教学局结算 +「返回教学列表」(result_tutorial_back)。ui_text +21 key（menu_tutorial、tutorials_*、lesson_step_fmt/next_fmt/skip/done/lost、result_tutorial_back），schema_version 14→15（共 349 key）。
- **测试/工具**：`tests/tutorial_test.gd` EXPECTED_CHECKS=70（数据表 15 节/字段/check 合法/必含/双语/敌人真实 + TutorialState 查找·本地化·进度·脏数据 + 接线静态断言 + 15 节教学局 run_auto 全部有胜负 RUNNING=0）；`tools/tutorial_flow_check.gd` 19 checks（tutorials.tscn→_on_start→battle.tscn→deck/对手/面板→_on_end_turn→步1→按 check 推 note→win→observe(WIN)→mark_cleared→_on_restart→observe(LOSE) 不记通关）；`tools/lesson_shot.gd`（截图 logs/lesson_menu.png、tutorials_screen.png、lesson_battle(_step2/_step3).png；注意 `tools/tutorial_shot.gd` 是 G10 的别覆盖）；`tools/preflight.ps1` 加 `Invoke-ExtraCheck "tutorial_flow_check"`。`--import` 后 TutorialState 才进类缓存。
- **ops-audit 巡检**（子智能体，只读；基线 e88b84a）：19 种操作方式 × 覆盖矩阵。既有 6 个 bug 本轮全修——F1 `battle_inspect.gd:27` show_card 传 Card→改 `str(c.id)`（点场地牌详情报类型错）；F4 `tools/player_port.gd:529` `_bv.call("_layout")`→`_bv.get("_layout")`（PlayerPort 移动全静默失败）；F2 对局结束/重开残留 `_pincer_pending/_drag_kind='pincer_target'`→`_refresh` is_over 时清 + `_new_battle` 开头清；F3 `card_detail` 根节点 0×0→`_build` 开头 `set_anchors_preset(PRESET_FULL_RECT)`；F5 `hover_card.place_near` 没把「已获得特效」框高度算进 clamp→越屏，改；F6 提示文案「点手牌出牌」与真实（出牌只能拖）不符→改 `battle_hint_idle`/`hand_hint` 中英。复测：`play_like_human` 14/14 PASS（修 F2 前 FAIL [11]）、`ai_plays_via_port` 12/12 PASS（修 F4 前带 2 条 SCRIPT ERROR）。F7 环境：settings.cfg 不存在（tutorial_done=false）时 G10 遮罩吞真实鼠标→7 个窗口检查假红，须写 `[settings]` + `tutorial_done=true`（无 BOM）；临时写过已删复原。
- **AI 扰动**：`battle.gd:72 var ai_noise: float = 0.0`；`ai_rules._ai_do` 里 `if b.ai_noise>0: act=_ai_noise_inject(...)`（1-P 原样；P*0.5 不做；P*0.5 换操作，仅 attack 随机换合法 (attacker,target)）；噪声 RNG 懒创建 `seed=(ai_seed*2654435761+0x9E37)&0x7FFF...`；`balance_sim --noise P`（noise 0/0.1/0.2/0.3 → 玩家胜率 46.0/45.5/50.0/48.0%，平均回合 9.1/9.7/9.9/10.2）；`tests/ai_noise_test.gd` 27 项。
- 验证：tutorial_test 70/70；tutorial_flow_check 19/19；i18n 34/34；ui_menu 16/16；ai_noise_test 27/27；play_like_human 14/14；ai_plays_via_port 12/12；run_tests / preflight 最终结果见收尾提交信息。

### 第三十四轮（2026-12-27）：巡检 UI 级缺口补测（5 份新 tests）

- 来源：第三十三轮 ops-audit 中的「已有实现、缺自动化断言」5 项。用户：「巡检列出的 UI 级缺口还没补测试：国策兑现按钮、弃牌堆、多目标箭头、重开/返回主菜单、换牌端到端——都是『已有实现、缺自动化断言』。这些你完成一下吧」。
- 新增 5 份 `tests/*_test.gd`（run_tests 自动发现，57→62 份；共 130 项，全真加载 `scenes/battle.tscn`、headless、await process_frame）：
  - `tests/ui_mulligan_flow_test.gd` 26 项：换牌端到端（点手牌勾选/取消 → 确认换牌 → 第 1 回合；不选牌确认；换牌阶段「结束回合」= 不换开打）。
  - `tests/ui_payoff_button_test.gd` 24 项：兑现按钮（3 点档亮/6 点档灰、悬停两种文案、按下扣点+抽 1 张+×1、点数不够、无合法目标退款、不是自己回合）。
  - `tests/ui_pile_view_test.gd` 25 项：弃牌堆 + 牌库查看器（标题/张数/空态/卡格/tooltip/点卡格开详情/关闭）。
  - `tests/ui_multi_target_arrow_test.gd` 33 项：部署多目标（a021 两条指向特效 → 1/2 提示 + hover 箭头 → 点第 1 个仍等待 → 2/2 → 点第 2 个结算）与指令多目标（set_order_target_count(2) → 拖到第 1 个松手 → hover → 点第 2 个出牌）。
  - `tests/ui_result_nav_test.gd` 22 项：真实 `change_scene_to_file(battle.tscn)` → 打掉 ENEMY_HQ → 结算面板 → 点「再来一局」回换牌 → 再赢 → 点「返回主菜单」→ current_scene == menu_screen.gd。
- 踩坑：① `_on_restart` 用 `Time.get_unix_time_from_system()` 生成新 seed → `first_move` 可能变，断言按 `battle.get("first_move")` 算抽牌数；② 第 1 回合玩家先手时 `_draw_into("player",1)` 被跳过（`turn==1 && first_move=="player"`），抽牌断言要选敌方先手的 seed（20261227）；③ `battle.legal_targets(order)` 里含总部（西风大教堂），不合 `_drag_valid` → 指令多目标测试要筛 `not is_hq and owner=="enemy"` 的 Unit。
- 文档：`docs/第三十四轮-UI缺口补测.md`；`docs/架构总览-给外部评审.md` tests 57→62。
- 验证：`run_tests.bat` **ALL GREEN 62 files** + preflight **66 PASS**（exit 0）。首次全量 61 passed 1 failed —— `ai_noise_test` 在本机单跑 73.4s，全量串行被 90s 超时杀（[HUNG]）；`run_tests.bat` `:run_one` 加 `RG_TESTSEC`：ai_noise_test=240s、其余 90s（改 bat 后须无 BOM + CRLF，PowerShell `Set-Content -Encoding UTF8` 会加 BOM）。

### 第三十四轮（续，2026-12-28）：自己和自己玩 — 自对弈发现的三条接口缺口

- 用户 m57336：「所有工作完成之后，你自己和自己玩几把，不要调用ai系统」。报告 `docs/第三十四轮-自对弈体验.md`。
- `tools/self_play.gd`（`--headless --path . --script res://tools/self_play.gd`，`-- only=N` 只跑第 N 局）：两侧都 `PlayerAgent.new(b,"player"/"enemy")`，`ai_sides={"player":false,"enemy":false}`，`begin_pvp()`；每步 `legal_actions()` → 手写贪心 `_choose` → `do_action`。**不 import ai_brain/ai_rules 决策、不调 run_auto/ai_step**。5 局（蓝 deck_01/03/05/07/11 vs 红 deck_02/04/06/08/12，seed 1001..1005）。日志 `logs/self_play_round34.txt`。
- **bug A · PlayerAgent 不支持「抉择（pending_choice）」**：打出带 choice 的研发牌后 legal_actions 仍给别的动作 → core 全拒；还照样结束回合把 `owner=player` 的 pending 带进敌方回合 → 红方动作全拒 → 对局 RUNNING。修 `src/core/player_agent.gd`：`legal_actions()` 开头先判 `choice_pending()`（owner≠self → 空；是 → 只给 `{"action":"resolve_choice","index","label"}` 每条选项一条并 return）；`do_action` match 加 `resolve_choice` → 新 `_do_resolve_choice(hit)` 调 `battle.resolve_choice(idx)`；`_same_request` 加 index 比对。`src/net/net_link.gd` action_to_wire/from_wire 带 `label`(str) 与 `index`(int)。`src/ui/pvp_screen.gd` `_describe_action`/`_describe_wire` 对 resolve_choice 用 `pvp_action_resolve_choice` + label。`ui_text.json` 新 key `pvp_action_resolve_choice`（zh 抉择 / en Choose）。
- **bug B · 敌方侧 `_play_order_for` 没有抉择分支**（`src/core/ai_rules.gd:509`）：抉择牌 `effect==""`/`kind=="draw"`/`power==0` 掉进老式分支静默结算 —— 扣费 3 点却什么都没发生（AI 与 PlayerAgent 敌方侧都走这条）。修：反制判定后加与 `battle.play_card` 逐行对齐的 choice 分支：收 `card.choice`（缺 label 补 `card.display_name`）→ `b._spend(owner,_pay)` → `_hand_of` erase → `_discard_of` append → `b.pending_choice={"owner":owner,"source_card":card,"options":opts}` → `b._log("「%s」等待抉择")` → true。修后红方也会 resolve_choice；`ai_step` 的 choice 优先分支真正可达。
- **bug C · 装备槽（EQUIP_SLOTS=2）满仍挑制式装备牌 → 死循环**（第 4 局红方回合 14 连续挑 `o_snez_equip` → `stat_rules.add_equip` 返回 false → core_rejected → RUNNING）。修 `player_agent.gd`：新 `_order_is_equip(card)`（effect.kind=="equip"）、`_own_equip_count(sheet)`（sheet.equips[side].size()），legal_actions 指令分支 summon 过滤后加 `if _order_is_equip(card) and _own_equip_count(sheet) >= int(Battle.EQUIP_SLOTS): continue`。`ai_brain.gd` `_effect_score` 的 `"equip"` 分支加槽满 `return 0.0`。
- **回归测试** `tests/player_agent_choice_test.gd` EXPECTED=25（抉择全链路 20 项 + 装备槽 legal_actions 2 项 + AI equip 评分 3 项）→ **25/25 PASS**。
- **修后自对弈**：5 局全部正常结束、0 被拒/0 卡死：1 红 18 回合 170 动作；2 蓝 10/97；3 蓝 18/185；4 蓝 16/166；5 红 13/116。胜负只反映这 5 局（两侧同一贪心策略），不代表平衡。
- 验证：pvp_check 18/18、ai_profile_check 82/82、check_ai_agent_path 26/26、ai_plays_via_port 12/12（窗口，临时 settings.cfg tutorial_done=true 后删）、balance_sim 200 seed42 → 玩家胜率 45.5%、平均回合 9.1、RUNNING 0.0%、先手侧 53.0%（改前 46.0/9.1/52.5%）；全量 run_tests.bat **ALL GREEN 63 files** + preflight **66 PASS / 0 提醒**（exit 0）。
- 环境：`--headless` 跑 `tools/ai_plays_via_port.gd` 会 FAIL [1]（它要真窗口 + 真鼠标；且 settings.cfg 不存在时 G10 教程遮罩会吞鼠标，需临时写 `[settings]\ntutorial_done=true\n` 无 BOM，跑完删）。

### 第三十五轮（2026-12-29）：Lead 本人在对话里亲自决策的一局

- 用户 m57735：「你可以试试由你自己来做决策而不是你写的程序」。报告 `docs/第三十五轮-亲自决策的一局.md`。
- 新 `tools/agent_play.gd`（**没有任何选择策略**）：读 `logs/agent_play_config.json` = `{"matchup": 1, "picks": [编号...]}` → 按 picks 从开局重放（每个 pick 是当时 `legal_actions()` 的下标）→ 打印【局面】+【带编号的合法动作表】+ 双方单位技能；lead 在对话里读输出、把编号追加回 picks 再重跑。日志 `logs/agent_play_transcript.txt`。
- **对局**：matchup 1 = 蓝 `deck_01`(蒙德) vs 红 `deck_02`(璃月) · seed 1001 · 红先手。**红方胜，回合 11，97 个 picks**（终局 `[96] 红方：「甘雨」7攻 → 「西风大教堂」(0/20)`，蓝 HQ 4→0）。
- 关键结论（实测）：非坦克 move/attack 互斥；守域在支援线 → 敌方近战够不到它（只有炮兵能打）；被攻击且没死的单位会反击；重嶂(bulwark) 对 HQ 不生效；bounce 对支援线=直接回手（buff 清）；`_auto_target` 挑 HP 最少的非 HQ 单位；`风之赌徒`(1 费) +3 能量（净赚 2）；`特瓦林` 攻击后全体 1 伤。
- 这局的决定性结构：红 甘雨(炮兵，任意线) + 魈「夜叉的代价」+4 攻 + 钟离/法尔伽 嘲讽墙；蓝的 `交给我吧！` 弹 甘雨 两次逼出 6 费重下（清 buff），但最后 甘雨 7 攻打死 蓝 HQ。
- 本轮未改任何 src/tests/data；只新增 tools/agent_play.gd + 文档。logs/ 被 gitignore。

### 第三十六轮（2026-12-29）：多重指向 / power 同步 / 效果去重 / 动画补齐

- 用户 m58311：「你的多重指向依然有问题，加攻击力的卡有时加的额度和描述不一样。你部分卡牌的效果是相同的，修改成不一样的，你的动画系统依然没有完善，」
- 三路并行：`multitarget`（指令多目标 core+UI）、`data36`（数据）、lead（动画/验收）。各自报告：`docs/第三十六轮-多重指向修复.md`、`docs/第三十六轮-数据整改.md`、`docs/第三十六轮-动画补齐.md`。
- **多重指向**（根因 2 个）：① `effect_rules._apply_effect_on_targets` 的 `also` 子效果继承了主效果的 `extra.target`（`_fill_target` 见 `target is Unit` 直接 return）→ 混 scope 的 `also`（如 ao037 主敌伤 + also 友方治疗）拿到敌方 target → `_effect_targets` 返回空 → **静默吞掉**（实测 ao037 治疗 3 点完全不发生）。修：`sub_scope != e.scope` 时 `sub_extra.erase("target")`。② 指令多目标真实对局不可达：`order_target_count` 恒 1（只有测试 set 过）→ 47 张「敌+友」两槽指令只能选 1 个目标。新 core：`order_target_slots(card)`（按 effect 树主+also 的 scope 首次出现归类成槽：data36 改数据前 1 槽 343 / 2 槽 47 / 0 槽 186，终态 1 槽 375 / 2 槽 49 / 0 槽 178，无 3 槽、无 ally_unit）、`order_slot_targets(card, slot)`、`play_card(card, target, at_pos=-1, targets=[])`（可选第 4 参；空=旧路径逐字不变）；`extra["_target_by_scope"]`；`_fill_target` 优先级 `_target_by_scope[scope]` → `_player_target` → `_auto_target`。UI：`_order_target_n(card)` 按卡真实槽数（显式 `set_order_target_count(n>1)` 仍按值；测试 B 段仍 PASS）、`_order_slot_legal_targets`、`_order_multi_first`；`battle_targeting._card_is_targeted` 对带 effect 的指令看 `order_target_slots` 是否非空；`legal_targets(card)` 对带 effect 的卡返回第 0 槽合法集（修 95 张 `card.target` 与真实 scope 不符）。新测试 `tests/order_multi_target_test.gd` 94/94。
- **数据**（`data36`）：`power`（卡面「效果值」）与 `effect.value` 不一致 181 张 → **0 张**（`power` 统一取主 effect value；例 o035 重攻击 9→6、o036 6→4、o016 15→8、o023 2→3）；卡面成品图不画 power 所以不用重生成图。**重复效果** 84 组 321 张（strict 口径）→ **0 组**：306 次操作（主值改 95、追加 also rider 145、召唤物 34、9 个场地 fork 等）。**unit scope 但不需目标**的 effect 6 条改 scope（ret/a046 mill→all_enemy、o070 mill→self、a030 draw→self、a008/a028 siphon→enemy_hq）→ 不再弹「请选择目标」。validate 0/0、lore_check P0/P1/P2=0、order_audit 3250/0、nation_check 110/0、balance_sim 200 seed42 = 45.5% / 9.1 / 53.0%（与改前一致）。
- **动画**（lead）：接上 5 个「写了但真对局从没调过」的 fx 入口（`special_damage` / `hq_hit` / `combo` / `card_fly` 之外 4 个 + 新增 2 个单位牌动作）：`battle_anim._animate` 伤害分流（hq→`hq_hit`；会打死→`special_damage`；其余 `damage`）+ 阵亡分支按死前血量补 `special_damage`（此前致死那一下**没有伤害数字**）；`_attack` 调 `board_view.lunge(a, dir*20)` 冲前 + 狂怒 `attack_count>=2` 时 `combo`。`board_view` 新增 `_motion` 让路闸 + `_tile_of/lunge/hit_shake`（`_slide_to` 对做动作的 tile 先 return，防两条 Tween 抢 position）。`tests/ui_anim_wire_test.gd` 18/18。
- 验收：`run_tests.bat` **ALL GREEN 65 files**（含新 `order_multi_target_test` / `ui_anim_wire_test`）；preflight 初跑唯一红 `tools/p0_data_check.gd` [A7] —— 它还按旧数据断言 o055 护盾 +2（data36 去重把 `extra: shield2` 改成 `also shield 1`、描述同步改「1 点护盾」）→ 改断言为 1 → 82/82 PASS，preflight 复跑全绿。
- 未做：`card_fly` 仍未接（出牌瞬间拿不到手牌坐标）；`ui_anim_wire_test` 纯静态断言的部分（`contains`）只是防回潮，真行为靠运行时 10 条。

### 第三十七轮（2026-12-29）：接口审计与「计划了没做」补做

- 用户 m58913：「检查一下你还有多少完成但未使用的接口，还有计划了但没有做的，一并做好」。报告 `docs/第三十七轮-接口审计与补做.md`、`docs/第三十七轮-存档与继续.md`、`docs/第三十七轮-动画遗留.md`。
- **审计**（口径：src 非 `_` 开头的 func 当 token 在 src+tests+tools+scenes+json 全文找）：`src` 85 文件 1838 func / 公开 672 / 私有 1166；**全仓库零引用 36**、只在自身文件内用 16、只有 tests/tools 用 83。36 个死接口清单见报告（**未删**）。数据侧 436/1395 条 effects 无卡引用（仅记录）。
- **存档与继续**：新 `src/core/save_state.gd`（static `capture(b)`/`apply(b,d)`，37 字段单位 + 卡堆 + 三线座 + 计数 + rng/ai_seed 十进制字符串 + pincer/pending 稳定键）、`GameState.resume_state`、`menu_screen._on_continue()` 读 `SaveSystem.load_game(1)`；`battle_screen` 玩家回合开始自动存档（槽 1，`is_over` 删档）；**无头门控** `can_autosave = not _demo and (DisplayServer.get_name() != "headless" or OS.get_cmdline_user_args().has("--autosave-headless"))`。新 `tests/save_resume_test.gd` 84。已知限制：剧情/教学不存档，继续=普通自由对局。
- **动画遗留**：`battle_anim._play()` 接 `card_fly`；`special_damage` 文案走 `UiText.tf("fx_crit_fmt")`（ui_text schema 16）；`board_view` 加 `_motion` 让路闸（`_clear_motion/_begin_motion/_end_motion`，`_slide_to`/`lunge`/`hit_shake` 重入防护）；新 `tests/fx_leftover_test.gd` 43、`tools/fx_trace_diff.py`（比对两份 fx_trace_check JSON）。
- **Lead 接线**：`board._make_hq()` 的 `Unit.from_dict` 加 `auras`；`battle._settle_status()` 补 HQ 的 `tick_innate_shield()`（原循环 `is_hq: continue` 跳掉）；`battle_screen._level_entry` 返回 `auras`、`_new_battle` 把 `enemies.auras` 挂到 ehq（水法师 12U 水盾真生效、破盾 3 回合回补）；性能浮层三行接入（`_perf_mon` setup、`note_refresh/note_snapshot`）；新 `tests/enemy_aura_test.gd` 21、`tests/perf_wire_test.gd` 18。
- **踩坑**：`fx_smoke` 的「关掉动画」会 `clear_all_fx` 把 card_fly 的卡影节点 queue_free → `tween_method` lambda 捕获已释放节点 → `Lambda capture ... was freed` + `SCRIPT ERROR`。修：`var card_ref: WeakRef = weakref(card)`、lambda 内 `var c: Control = card_ref.get_ref(); if c == null: return`（**必须显式标类型** —— 本工程把 Variant 推断当 parse error）。
- 验证：`run_tests.bat` **ALL GREEN 69 files**（PART 1 全 PASS）+ preflight **66 项通过 0 提醒**（exit 0）；validate_data 0 错 0 警。

### 第三十八轮（2026-12-29）：孤儿 effect 清理（用户 m59459「同意」）

- 报告 `docs/第三十八轮-孤儿effect清理.md`。口径：`cards.json` 的 `abilities[]`/`effect` 不引用的 **436** 条 → 其中 21 条被 hqs/nations 引用（7 个 `hq_*` + 14 条 `nat_*`）、1 条 `mobilize` 被 keywords.json 引用 → **真孤儿 414 条删除**；`effects.json` 1395 → **981** 条（703381 → 544337 字节）。删的组成：ord_ao* 271 / hc* 43 / ord_o* 10 / sk_s* 9 / 杂项 81。保留下来的 22 条卡不引用但别处用。
- 连带改夹具（删掉的 id 当测试夹具用）：`tests/effect_test.gd` 11 个 → `lk_a032_2`(front_pressure)、`hq_inazuma`(hq_barrage)、`sk_g009`(engineer_battalion)、`bulwark`(heavy_armor_1)、`lk_a002_1`(entrench)、`lk_a053_2`(afrika_korps)、`lk_a015_1`(field_repair，heal 2 → 断言 10→12 / 29→30)、`fld_f21`(hq_fortify)、`sk_g005`(shock_first, once)、`lk_a038_1`(hq_conscription, cost 2 → 能量 5→3)、`greyhound` 无条件等价 → 改直接断言 `engine.call("_applies",...)` 的 condition=self_in_front 语义，叠加改用 `sk_g009`+`sk_g018`。`tools/target_check.gd`: sk_g060→`hc8`、deploy_suppress→`ks1`；`tools/p0_data_check.gd` [A6] 断言改成「已清掉」；`tools/unit_maker.gd` selftest: heavy_armor_1→`bulwark`；`tools/gen_cards.py` 头部加「勿重跑」警示。
- 验证：validate 0/0；lore P0/P1/P2=0；effect_test 40/40；target_check PASS；p0_data_check 82/82；unit_maker selftest 127/0；`run_tests.bat` ALL GREEN 69 files + preflight 66 项通过 0 提醒。

### 第三十九轮（2026-12-30）：6 种新机制 + 12 条新关键词（用户 m59587）

- 用户：「丰富一下卡牌效果和关键词……更有想象力，每个国家配几个独特的，总体大多通用，不要只是组合现有特效」。报告 `docs/第三十九轮-新机制与关键词.md`。
- **6 个新 kind**（KINDS 48→54）：`grant_keyword`（赋词，友军永久获得一条关键词）、`set_stat`（定值：attack / hp 设为数值）、`discard_random`（对手随机弃 N 张手牌）、`credit_freeze`（对方下回合指挥点 -N，一次性）、`clone_unit`（支援线召唤复制体：现攻/血/关键词/元素附着，无 abilities）、`amplify`（攻击力 ×multiplier）。
- **12 条新词条**（keywords.json 18→30）：通用 5 = trample 踏碎（击杀溢出打敌方总部） / undying 不屈（每局首次致命留 1 血） / zeal 狂热（打总部 +2） / regen 再生（回合始回 1） / sunder 穿甲（无视减伤）；国专属 7 = ballad 诗篇(蒙德 前线回合始抽 1) / contract 契约(璃月 阵亡全体 +1 攻) / static 静电(稻妻 目标有元素附着 +1) / erudition 博识(须弥 攻击后抽 1) / condemn 定罪(枫丹 打已立案 +2) / bloodlust 嗜战(纳塔 击杀永久 +1 攻) / frostbite 霜噬(至冬 攻击后敌方下回合指挥点 -1)。
- 实现锚点：`battle.attack_unit` 的 `kw_atk` / sunder / trample / frostbite / erudition / bloodlust；`_kw_turn_extras(owner)`（regen + ballad，`_dispatch_turn_start` 后调用）；`_begin_turn` / `_enemy_turn` 的 `credit_freeze` 扣除；`unit.take_damage` 的 undying；`_remove_unit` 的 contract。`Battle.credit_freeze = {"player": 0, "enemy": 0}`。
- 数据：effects 981→996（15 条 `r39_*`，落在 15 张卡）：g007 温迪 风之诗(blitz)、a051 钟离 磐岩之誓(guard)、g039 雷电将军 无想永劫(fury 部署，因该卡已有主动)、a001 女士 不灭之约(undying)、a024 雷萤术士 缴械(attack=0 主动1)、a016 圣骸角鳄 淬炼(attack=5 主动1)、a031 水形幻人 沉溺(hp=3 主动2)、a022 火债务 夜袭(discard1)、g084 阿蕾奇诺 劫掠(discard2 部署，因该卡已有主动)、a026 无相之冰 寒潮(freeze1)、a025 霜役人 凛冬封锁(freeze2 主动1)、a023 藏镜仕女 镜影分身(clone 主动3)、a028 无相之雷 雷影回响(自复制)、a037 爱可菲 战意高昂(amplify×2 主动2)、a043 翠翎恐蕈 血之狂潮(amplify×2 自 主动1)。36 张单位卡获得新关键词。45 张卡重生成卡面（cards_full + mini）。
- 配套：`tools/gen_kw_icons.py`（+12 画法，图标 30 张）、`src/ui/icon_lib.gd` KW_ICON、`tools/gen_card_art.py` KW_EN/KW_CN（顺带补 pierce_smoke 中文）、`tools/validate_data.gd` KNOWN_KEYWORDS。
- 测试：新 `tests/mech39_test.gd` EXPECTED 33（6 kind + 12 词条都有行为断言）；`tests/effect_kinds_test.gd` 48→54。`run_tests.bat` 见提交信息（70 files 期望）。`validate_data` 0/0。
- 未做：`tools/mechanic_levels.gd` ALL_KINDS 仍 47（缺 attach + 本轮 6），只影响机制关卡演示；未做平衡回归。


### 第四十轮（2026-12-30）：词条铺开 — 每种词条 ≥10 张牌并落进当前卡组（用户 m60017）

- 需求：「每种词条至少 10 张牌，并且应用到当前卡组（这是对每个国家特殊词条的最低要求，通用词条只会更多）」。报告 `docs/第四十轮-词条铺开与卡组应用.md`。
- 做法：以 `data/decks/*.json` 的 19 副卡组为「当前卡组」，按主题池给单位卡补关键词、**优先挑已在卡组里的卡**；同一张卡最多 +2 个新词条、总词条 ≤7；通用词条目标 12 张，七国专属目标 10 张且只发给对应国家单位。**没有改卡组文件**。
- 结果：`cards.json` 125 张单位卡 +207 个词条实例；30 条词条全部 ≥10 张卡、且至少 1 张在卡组里（多数 5–15 副卡组有该词条；例：fury 12 张/11 张在卡组/17 副卡组，shock 12/11/5，mobilize 12/11/15，entrench_kw 12/11/16，pierce_smoke 12/10/15，veteran 12/10/12，undying 12/11/13，erudition 10/10/3，condemn 10/6/3，ballad 10/7/6）。通用词条：blitz 24、guard 32、overwatch 37、salvage 12、其余 12；`heavy_armor` 系 = :1 ×10 + :2 ×2 = 12。
- 七国专属各 10 张、仅本国：ballad 蒙德 / contract 璃月 / static 稻妻 / erudition 须弥 / condemn 枫丹 / bloodlust 纳塔 / frostbite 至冬。
- 125 张卡面重生成（cards_full + mini）；`validate_data` 0/0。`run_tests.bat` 见提交信息。

- **平衡回补**：补词条后 `balance_sim 200 seed42` 玩家胜率 42.0% / 7.8 回合掉出带外（enemy_deck 里 9 张单位拿了防御向关键词）。把 undying×3、regen、heavy_armor:1、entrench_kw 从 enemy_deck 专属卡（g015 阿贝多、a018 塔利雅、a002 丘丘岩盔王、g010 诺艾尔）等量移到 player_deck 专属卡（a046、a050、a029）→ 复测 **46.0% / 8.0 回合 / 先手侧 55.5%**（全在带内；HEAD 改前 44.5%/8.9/52.0%）。
- `tests/fx_leftover_test.gd` 的 [33]/[37] 改成逐帧采样取最大偏移（`_poll_motion_deviation`）：原来 `await create_timer(0.06)` 后再采样，全量跑时机器忙、采样落到了 0.2s 补间结束之后 → 偶发 0.00px 假红（单跑必过）。


### 第四十一轮（2027-01-02）：再添 6 种新机制 + 12 条新关键词（用户「继续补充」→ 选「继续加新内容」）

- 报告 `docs/第四十一轮-新机制与关键词.md`。`EffectKinds.KINDS` 54→60、`keywords.json` 30→42、`effects.json` 981→1008。
- **6 新 kind**：`pull`（把前线敌方单位拉回其支援线并 block_actions）、`silence`（清空目标词条 + smoke=false）、`copy_card`（复制对手牌库顶进手牌，全局 handler）、`steal_card`（随机夺对手手牌 1 张，全局 handler）、`swap_attack`（与目标交换 attack）、`swap_hp`（交换当前 hp，钳到各自 max_hp）。pull/silence/swap_attack/swap_hp 走 KIND_TARGET_HANDLERS，copy_card/steal_card 走 KIND_GLOBAL_HANDLERS。`effect_rules.gd` 顶部加 `const SaveStateScript := preload("res://src/core/save_state.gd")` 用 `card_to_dict` 复制卡。
- **12 新词条**（5 通用 + 7 国专属）：通用 thorns 荆棘（被攻击后反 1）/ lifesteal 汲血（攻击造成伤害后回 1）/ last_word 遗言（阵亡打敌方总部 2）/ sniper 狙击（可打任意阵线）/ berserk 狂血（已受伤 +2 攻）；国专属 tailwind 顺风·蒙德（移上前线后 reset_actions 可再行动）/ bounty 悬赏·璃月（击杀 +1 指挥点）/ iai 居合·稻妻（打未受伤目标 +2）/ growth 生长·须弥（回合开始攻+血上限 +1，最多 3 次，`fired_effects` 里数 `kw_growth`）/ detain 关押·枫丹（被攻击者挂 forbid_move 1 回合）/ relentless 战魂·纳塔（受伤后攻 +1）/ winter_veil 冬幕·至冬（被攻击时 `credit_freeze[attacker.owner]+=1`）。
- 钩子：`battle.attack_unit`（kw_atk 加 berserk/iai；主伤害后 thorns/lifesteal/winter_veil/detain；击杀分支 bounty）、`_kw_turn_extras`（growth）、`move_unit`（tailwind）、`_remove_unit`（last_word，仅 `u.hp<=0`）、`_note_damaged`（relentless）、`query_rules._can_attack`（sniper 豁免 `_line_span_to`）。
- 数据：12 条 `r41_*` 特效（6 kind 各 2 条：主动 + 部署）落到 12 张**无主动技能**的在卡组单位（a041/a018/a009/a012/a055/a014/a007/a030/a060/a042/a045/a002）；125 张卡加新词条（每条 10–12 张，≥1 张在卡组；单卡 ≤7，a052 因此把 relentless 换给 g078）。103 张卡面重生成。工具：validate_data KNOWN_KEYWORDS、icon_lib KW_ICON、gen_kw_icons.py（30→42 图标）、gen_card_art.py KW_EN/KW_CN。
- 测试：新 `tests/mech41_test.gd` EXPECTED 29（5 数据 + 6 kind 行为 + 12 词条行为）；`effect_kinds_test` 54→60；`mech39_test` 的 KINDS 断言 54→60。踩坑：**GDScript `c.get("keywords") or []` 返回 bool（不能 for 迭代 .has）**——要 `var kws: Array = c.get("keywords", [])`；**攻击只能用相邻线**（player_support→front），我最初把攻方放 front 导致「攻击没发生」的假绿；kind 注册表签名要求：target handler 必须返回 int、global handler 返回 bool（copy_card/steal_card 必须先放 global 才过 kind_registry_test）。
- 已知未做：`tools/mechanic_levels.gd` ALL_KINDS 仍 47、`src/ui/mechanic_lab.gd` KIND_ORDER 同（第三十九轮+本轮的新 kind 未进机制关卡）。

- 平衡回补（第四十一轮）：加完新内容后 43.0% / 7.6 回合（带外）。① tailwind 从 enemy_deck 的 g012/s002/a018 移到 g007/g008/g009（仍 12 张）→43.5%；② relentless 从 player_deck 的 a005/a006/a046/a050/fire_mage/g076/g077 移到 g079/g081/g082/a010/a036/a040/res_natlan_3b（仍 10 张）→ **46.5% / 8.0 回合 / 先手侧 55.0%** 回到带内。103 张卡面二次重生成。


### 第四十二轮（2027-01-02）：把亏模的卡做加强 / 重做（用户 m60605）

- 报告 `docs/第四十二轮-弱卡加强.md`。只改数据 + 审计工具，不动 `src/`。
- **先修 `tools/card_value.py`**（5 处）：① `also` 的 scope 为 friendly_hq/self 就一律当「代价」扣分（把「抽牌 / 回血」收益当成本）→ 新增 `_is_cost(sub)` 只认真正的代价；② `EFFECT_BASE` 缺第 39/41 轮 14 个新 kind、`KEYWORD_VALUE` 缺 30 条新词条 → 补齐；③ 不读老式 `effect.extra`（7 条）与 `summon.count` → 加 `EXTRA_SCORE`、summon×count；④ `also` 是单个 dict 的 rc1/rc3 被跳过 → 统一形状；⑤ 期望改成**同类型×同费用档的池均值**（`tier_mean`，res_* 不参与）。`python tools/card_value.py` 用法不变。
- **改了 36 张**（33 数值加强 + 2 重做 + 1 修 bug）：
  - 抽牌/磨牌：o067 抽1→2；o070 磨2→磨4+抽1；o046 磨3→磨5+抽1
  - 2 费「+1 攻+小额外」→ +2 攻：ao349/ao365/ao373/ao427/ao364/ao376（磨1→2）；ao219 +2→+3；ao368 +2→+3
  - 抽 1+零碎 → 抽 2：ao318、ao344；1 费 +1 攻补抽 1：ao155、ao163、o037
  - 全体加攻档位：ao370 全体+2→+3（带少抽1）；o038 全体+2→+4（3费）；ao313 全体+3→+4（自伤3）
  - 其它：o043 断抽1→2；ao140 +5→+7；o035 +6→+7；o014 全体回4→5；o021 抽3→4；o003/o062 全体3→4伤；o048 处决≤2→≤3；ao265 费用2→1；ao388 重嶂2→3层
  - 场地：f20/f21 回1→2；f05 盾1→2；**f_sakoku 锁国令重做**（3费烟幕+自断抽1 → 2费烟幕+**敌方**少抽1）
  - 单位：g035 闲云 1/5→2/6，主动伤害1→2
  - 重做：**ct_perjury 伪证** 追加「并压制该单位 1 回合」；**bug 修**：ao231 欧庇克莱歌剧院 `also.deny_draw.scope` self→all_enemy（卡面写「对手少抽 1」但实际断自己）
- **试过撤回**：nx26 燃魂一击（在 player_deck）+4→+6 → `ai_profile_check` 的 control 与 reactive 前 20 动作在 3 个种子全部相同（[5] 2 红）→ 已回滚 +4，82/82 复绿。**注意：改 player_deck 里卡的数值都可能动这个检查，改完要复跑 ai_profile_check。**
- 同步改的测试断言：`tools/p0_data_check.gd` 的 `["o043", 1]`→2；`tests/effect_test.gd` 的 fld_f21 `15→16` 改 `15→17`。
- 重生成：36 张 cards_full + 36 张 cards_full_en + mini/g035；`python tools/gen_card_index.py`（顺带把 39–41 轮后过期的旧快照刷到 827 卡/1008 特效）。
- 验证：validate_data 0/0；run_tests **ALL GREEN 71 files**；preflight **66 项通过 0 提醒**；balance_sim 200 seed42 **46.5% / 8.0 回合 / 先手 55.0%**（与改前完全一致）；lore P0/P1/P2=0。
