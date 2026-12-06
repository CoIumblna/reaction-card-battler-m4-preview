# AGENT-MEMORY（lead 的工作记忆文档）

> 用途：上下文压缩容易失真，本文件是 lead 的持久记忆。**每次开始任务先读本文件**。
> 工程：`C:\Users\LD\Desktop\资料\whk\test\M4-preview`（副本，GitHub: CoIumblna/reaction-card-battler-m4-preview）
> 主工作区 `C:\Users\LD\Desktop\资料\whk\reaction-card-battler` **保持不动**（用户定死）。

## 硬约束
- src/ui/*.gd 不许中文字面量（ui_check [3]）；读图一律 vision 工具；git commit 用 `git commit -F 文件`；push 假失败看 `main -> main`；ops_bash 120s 超时，跨副本必须 `cd ... &&`。
- GODOT=`C:\Users\LD\Desktop\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe`（每进程必设）。
- 引擎不支持的新 kind 不要乱加 core（先 grep `_apply_one_effect`）；order_test/data_test 用自带 fixture 不依赖 cards.json。
- 用户多次强调：**修 bug 优先于调测试**；「不要只用 test 脚本测试，要自己玩界面」。

## 当前状态（2026-12-07 更新）
- HEAD bb2f79b，干净已推送。743 卡（55 field/520 order/168 unit）、effects 1226 条、14 套牌组。
- 门禁：validate 0 错、preflight 31 项、ui_check 5 项、32 主套 0 script error、balance 46.0%。
- fx：deploy_nation 七国动画已接线 _animate；stat_change 红/绿数字；hover_card 已获得特效浮窗（buffs/附着/盾/烟幕）。
- 指向性部署（defer_deploy_for/pending_deploy/resolve_deploy_target）已实现但 **UI 交互有 4 个未修问题（见下）**。

## 用户未修清单（m32697 最新，第十轮遗留 → 第十一轮任务）
1. **指向性指令不能释放**：用户说「应当是我松手的时候就是选中目标」——松手即选中，不需要额外点击。
2. **指向性部署看不到红箭头**（但效果能打出）——箭头没显示。
3. **部署落点判定区太怪**：坐标对应有问题；建议调场地/手牌大小关系；**部署到 AB 之间时 AB 左右平移让位**（KARDS 式提示）；加**下落动画**（卡由大变小落到桌上）。
4. **词条/主动技能也要浮窗展示**（现在只有贴膜 buff 浮窗）——hover 卡上显示 keywords 与主动技能。
5. **KARDS 配卡界面 + 自制单位生成器集成进主程序**，统一 UI 画风。

## 实现位置速查
- 拖拽状态机：battle_screen.gd `_on_card_drag_started/_on_drag_released/_drag_valid/_card_is_targeted`；hand_view.gd `pin_drag_anchored/_follow_mouse`；board_view.gd `drop_index/pick_at`。
- 落点部署：board.gd `insert_at`；battle.gd `_deploy_unit(card,owner,at_pos)`。
- 指向性部署：battle.gd `defer_deploy_for/pending_deploy_targets/resolve_deploy_target/cancel_pending_deploy`；UI `_deploy_pending`。
- 特效：fx_layer.gd（deploy_nation/special_damage/combo/hq_hit/card_draw/stat_change）；fx.gd play_* 入口；_animate 在 battle_screen。
- 浮窗：hover_card.gd `_gained`；card_detail.gd `_story`；card_info.gd 透传 story。
- 数据：cards.json 743 / effects.json 1226 / ui_text.json 文案键（新文案一律加这里）。
