# PvP / AI 操作接口（PlayerAgent）

面向「让 AI 或测试像玩家一样操控游戏」的接口文档。
配套代码：`src/core/player_agent.gd`（约 790 行）、自检 `tools/pvp_check.gd`。

> **关于本文里的行号**：`battle.gd` 与 `battle_screen.gd` 正在被其他人并行修改，
> 行号会漂。所以每条引用都**以函数名 / 代码特征为主**，行号只是「本文撰写时」的参考值
> （`battle.gd` 3808 行、`battle_screen.gd` 2173 行）。按函数名 grep 一定找得到。

---

## 1. 为什么要有这一层

`src/core/battle.gd` 里本来就有一套内置 AI（`_ai()` / `ai_step()`）。它是**写死在 core 里**的：
只能由 `run_auto()` 或界面的帧循环推着走，外部无法「替某一个玩家做一次决定」。

要做 PvP（真人 vs 真人、真人 vs 外部 AI、AI vs AI 自测），需要的是**另一条路**：
一个能代表「某一个玩家」的对象，它：
- 只能看到该玩家该看到的信息；
- 只能做该玩家当前合法的动作；
- 每个动作都落到和 UI **完全相同**的 core 入口上。

`PlayerAgent` 就是这个对象。

---

## 2. 三条设计铁律

### 2.1 只走动作入口，绝不碰数据

`PlayerAgent` 里**没有一行**写 `board.slots` / `unit.hp` / `battle.energy`。
所有动作最终都落到 core 已有的结算函数：

| PlayerAgent 动作 | core 入口 |
| --- | --- |
| `play_card`（玩家侧） | `Battle.play_card(card, target, at_pos)` |
| `play_card`（敌方侧） | `_deploy_unit` / `_play_field_card` / `_play_order_for`（见 §5 的说明） |
| `move_unit` | `Battle.move_unit(unit, to_line, to_index)` |
| `attack` | `Battle.attack_unit(attacker, target)` |
| `use_unit_skill` | `Battle.use_unit_active(unit, effect_id, target)` |
| `use_hq_skill` | `Battle.use_hq_active(owner, effect_id, target)` |
| `recall` | `Battle.recall_unit(unit, owner)` |
| `play_counter` | `Battle.play_counter(card, owner)` |
| `end_turn`（玩家侧） | `Battle.end_player_turn()` |
| `end_turn`（敌方侧） | `_begin_turn()` |

**这是一条硬约束，不是风格偏好。** 一旦代理开始直接改字段，
「AI 测出来的结果」和「玩家实际玩到的结果」就不再是同一个游戏，
所有用 AI 跑出来的平衡数据都会失去意义。

### 2.2 先验证，再执行

`do_action()` **不做「试了才知道」**。它先把请求拿去和 `legal_actions()` 当前返回的
合法动作集逐条比对；对不上就直接返回 `{"ok": false, "reason": "illegal"}`，
core 一次都不会被调用。

`legal_actions()` 内部只调纯读查询：
`battle.snapshot()` / `legal_moves()` / `legal_attacks()` / `active_skills_of()` /
`cost_of_order()` / `can_recall()`。

失败返回的 `reason` 是给机器判分支的短码：

| reason | 含义 |
| --- | --- |
| `illegal` | 动作不在当前合法集里（`detail.why` 给更细的原因） |
| `not_your_turn` | 还没轮到你 |
| `opening_phase` | 还在换牌阶段 |
| `game_over` | 对局已结束 |
| `not_enough_energy` | 指挥点不够 |
| `support_line_full` | 支援线没空位了 |
| `card_not_in_hand` | 手牌里没有这张 |
| `core_rejected` | 通过了预检但 core 仍拒绝（说明预检和 core 的判据有漂移，是 bug） |
| `no_battle` / `bad_action` | 调用方用错了 |

`core_rejected` 出现就是**需要修的东西**——它意味着 `legal_actions()` 报了一个
`battle.attack_unit()` 之类实际不接受的动作。本次开发中它抓到了两个真 bug，见 §9。

### 2.3 `view()` 是纯读

连调两次必须完全一致。`tools/pvp_check.gd` 在**每一步**都断言这一点。

`view()` 同时是**信息隔离**的边界：敌方代理看不到玩家手牌（只能看到张数），
也看不到玩家的反制席（core 的 `snapshot()` 已经把 `counter_count.enemy` 置 -1）。

---

## 3. 完整方法签名

```gdscript
class_name PlayerAgent
extends RefCounted

## 构造：side = "player"（默认，真人位）或 "enemy"（PvP 的对手位）
func _init(battle_ref, side: String = "player") -> void

## ---- 读 ----
func view() -> Dictionary                 # 该玩家能看到的全部信息（含 legal_actions）
func legal_actions() -> Array             # 当前所有合法动作
func is_my_turn() -> bool                 # 现在是不是轮到我（换牌/结束都算 false）
func last_error() -> String               # 最近一次失败的 reason 短码（成功清空）
func side() -> String                     # "player" / "enemy"

## ---- 写（全部返回 {"ok": bool, "reason": String, "detail": ...}）----
func do_action(a: Dictionary) -> Dictionary
func play_card(card_id: String, target_unit = null) -> Dictionary
func move_unit(unit, to_line: String, to_index: int = -1) -> Dictionary
func attack(attacker, target) -> Dictionary
func use_unit_skill(unit, skill_id: String, target = null) -> Dictionary
func use_hq_skill(skill_id: String, target = null) -> Dictionary
func recall(unit) -> Dictionary
func play_counter(card_id: String) -> Dictionary
func end_turn() -> Dictionary

## ---- PvP 开局 ----
func begin_pvp() -> Dictionary            # 清换牌阶段 + 摆好先手方的回合
```

### 3.1 `view()` 返回的键（稳定契约，AI 可以直接依赖）

| 键 | 说明 |
| --- | --- |
| `side` | `"player"` / `"enemy"` |
| `my_turn` | 现在是不是这一方 |
| `turn` / `turn_owner` | 公开的回合信息 |
| `opening_phase` | 是否还在换牌阶段 |
| `is_over` / `outcome` | core 原始结论（`outcome` 是**玩家视角**的 WIN/LOSE） |
| `result` | **本代理视角**的结论：`WIN` / `LOSE` / `RUNNING` |
| `energy` / `max_energy` | 自己的指挥点 |
| `hand` / `hand_size` | 自己的手牌（对手手牌永远不出现） |
| `opponent_hand_size` | 对手手牌**张数**（公开信息：桌上能看到的牌背数） |
| `deck_left` / `discard` | 自己牌库剩余 / 弃牌堆 |
| `lines` | 三条阵线的完整陈列（`Unit` 是活对象，**只读**） |
| `my_units` / `enemy_units` | 双方场上单位（顺序稳定：按 `Board.LINES` 再按下标） |
| `hq_hp` / `hq_max` / `opponent_hq_hp` / `opponent_hq_max` | 总部血量 |
| `nation` | 自己的国情包（对手在攒多少是暗信息，不给） |
| `fields` | 自己的场地 |
| `counter_count` | 自己的反制席张数 |
| `active_used` | 自己本回合已用的主动技能 key |
| `log_lines` | 战报（对手看不到的那部分本来就不进 `log_lines`） |
| `legal_actions` | 等同于 `legal_actions()`，省一次调用 |

### 3.2 `legal_actions()` 每项的形态

```gdscript
{"action": "play_card",    "card_id": String, "hand_index": int, "card": Card, "target": Unit|null, "at_pos": int}
{"action": "play_counter", "card_id": String, "hand_index": int, "card": Card}
{"action": "move",         "unit": Unit, "to_line": String, "to_index": int}
{"action": "attack",       "attacker": Unit, "target": Unit}
{"action": "skill",        "unit": Unit, "skill_id": String, "target": Unit|null}
{"action": "hq_skill",     "skill_id": String, "target": Unit|null}
{"action": "recall",       "unit": Unit}
{"action": "end"}
```

每一条都能**原样**喂回 `do_action()`。

不是自己回合 / 换牌阶段 / 对局已结束 → 返回**空数组**（连 `"end"` 都不给）：
「现在轮不到你」是一种状态，不该伪装成一个可执行动作。

---

## 4. 单步模式（怎么让外部完全接管）

`battle` 里有一个 `ai_sides: Dictionary = {"player": false, "enemy": true}`。
`ai_step()` 在 `ai_sides[turn_owner] == false` 时**直接返回 false 且不改任何状态**。

所以 PvP 的做法是：

```gdscript
battle.ai_sides = {"player": false, "enemy": false}
```

两边都不受内置 AI 控制后，节奏完全由调用方掌握：
**谁 `is_my_turn()` 为真，谁就从 `legal_actions()` 里挑一个 `do_action()`。**

`tools/pvp_check.gd` 最后还断言了这一点：对局结束后调 `ai_step()` 必须返回 false
且战报长度不变（证明它真的是 no-op）。

### 4.1 开局要调 `begin_pvp()`

**不要**直接调 `battle.begin_first_turn()`。它在 `first_move == "enemy"` 时会：

```gdscript
opening_phase = false
if first_move == "enemy":
    _enemy_turn()          # 敌方整回合被内部跑掉（含 AI）
    if is_over(): return
_begin_turn()              # 然后无条件把回合交给玩家
```

单机流程里这是对的（敌方 AI 先动，然后轮到你）。但 PvP 里这会**把敌方的第一个回合整个吃掉** ——
敌方代理一次都没出手，回合就到了玩家这边。

`begin_pvp()` 复现同样的收尾但不跑 AI：

```gdscript
if first == "player" or first == "":
    _battle.begin_first_turn()
else:
    _battle.set("opening_phase", false)   # 只清流程标记
    _battle.call("_enemy_turn", false)    # run_ai=false：只摆好开头
```

> 已知的脏点：这里用了 `battle.set("opening_phase", ...)` 和 `call("_enemy_turn", false)`。
> 前者是写字段（虽然是流程标记，不是数值），后者是调内部函数。
> 干净的解法见 §8「需要的 core 变更」第 1、2 条。

---

## 5. 敌方侧的一个 API 缺口（重要）

`Battle.play_card(card, target, at_pos)` 把 owner **硬编码**成了 `"player"`：

```gdscript
func play_card(card: Card, target: Unit, at_pos: int = -1) -> bool:
    ...
    var deployed := _deploy_unit(card, "player", at_pos)   # ← 写死
```

所以「敌方玩家」没有等价的公开入口。`PlayerAgent` 对敌方侧的做法是
`battle.call("_deploy_unit", card, "enemy", at_pos)` 等 ——
调的是 **`_ai()` 自己也在走的那条路**，仍然是「动作入口」而不是「改数据」。

其它动作没有这个问题：`move_unit` / `attack_unit` / `use_unit_active` /
`use_hq_active` / `recall_unit` / `play_counter` 都从 `unit.owner` 或显式 `owner` 参数取，
两边通用。

**建议的修法**（见 §8）是给 `play_card` 加一个 `owner` 参数，默认 `"player"`，向后兼容。

---

## 6. 一局示例：两个 Agent 互相下棋

```gdscript
# ---------------- 建局 ----------------
var table := ReactionTable.new()
table.load_from_file("res://data/tables/reactions.json")

var b := Battle.new()
var p := Unit.from_dict({"id": "p", "name": "蓝方", "hp": 60})
var e := Unit.from_dict({"id": "e", "name": "红方", "hp": 60})
var foes: Array[Unit] = [e]
b.setup(p, foes,
        DataLoader.load_deck("res://data/decks/player_deck.json"), table, 7,
        DataLoader.load_deck_hq("res://data/decks/player_deck.json"),
        DataLoader.load_deck_hq("res://data/decks/enemy_deck.json"),
        DataLoader.load_deck("res://data/decks/enemy_deck.json"))
b.set_nation("player", DataLoader.load_deck_nation("res://data/decks/player_deck.json"))
b.set_nation("enemy",  DataLoader.load_deck_nation("res://data/decks/enemy_deck.json"))

# ---------------- 单步模式 ----------------
b.ai_sides = {"player": false, "enemy": false}
b.start_battle()

var blue := PlayerAgent.new(b, "player")
var red  := PlayerAgent.new(b, "enemy")
red.begin_pvp()                    # 清换牌阶段，摆好先手方

# ---------------- 主循环 ----------------
while not b.is_over():
    var mover: PlayerAgent = null
    if blue.is_my_turn():   mover = blue
    elif red.is_my_turn():  mover = red
    else: break                    # 两边都不是 → 卡死，应该断言失败

    var acts: Array = mover.legal_actions()
    if acts.is_empty(): break      # 理论上不会（至少还有 "end"）

    var pick: Dictionary = my_policy(mover, acts)   # ← 你的 AI 在这里
    var r: Dictionary = mover.do_action(pick)
    assert(r["ok"], "非法动作 %s → %s" % [pick, r["reason"]])

print("结果：%s（回合 %d）" % [b.outcome(), b.turn])
```

### 6.1 一个能跑的「最笨策略」

`tools/pvp_check.gd` 用的就是这个，它只证明接口能用，不证明 AI 会下棋：

```gdscript
func _pick(acts: Array) -> Dictionary:
    var best := {}
    var best_score := -1
    for a in acts:
        var s := _score(a)
        if s > best_score:
            best_score = s
            best = a
    return best

func _score(a: Dictionary) -> int:
    match str(a.get("action", "")):
        "attack":
            var t = a.get("target")
            return 100 if (t is Unit and (t as Unit).is_hq) else 80
        "play_card":
            var c = a.get("card")
            if c == null: return 10
            var base := 40 - int(c.cost) * 2        # 费用越低越优先
            if str(c.type) == "unit": base += 6     # 同费时单位卡优先
            return base
        "skill":        return 60
        "hq_skill":     return 55
        "play_counter": return 50
        "move":         return 30
        "recall":       return 5
        "end":          return 0
    return 0
```

实测：30 个 seed 全部跑通，每局 74–119 个动作、8–17 回合分出胜负。

---

## 7. 怎么让 AI 接管

三种粒度，从粗到细：

### 7.1 整个 AI 换掉（最简单）

不动 core，在**调用方**掌握主循环：每帧问一次当前行动方，让它决定一步。
`_process` 里就是一个 `if mover != null: mover.do_action(pick)`。
好处是 AI 完全可以外部实现（甚至另一门语言通过 RPC 驱动）。

### 7.2 只换某一方（真人 vs AI）

```gdscript
b.ai_sides = {"player": false, "enemy": true}   # 玩家手动，敌方走内置 AI
```

这时玩家侧可以用 `PlayerAgent.new(b, "player")` 驱动，
敌方侧继续由界面的 `turn_ctl.next_action(battle)` 推 `ai_step()`。
**两边共存不冲突** —— 因为 `ai_step()` 只在 `ai_sides[turn_owner]` 为真时动。

### 7.3 双方都交给外部（PvP 真正形态）

```gdscript
b.ai_sides = {"player": false, "enemy": false}
```

这就是 §4 的单步模式。两个 `PlayerAgent`，一个人类客户端一个 AI，或者两个 AI。

---

## 8. 需要的 core 变更（建议，未实施）

下面三条能让 `PlayerAgent` 去掉所有「脏点」。都不影响现有行为。

### 8.1 `play_card` 加 owner 参数

```gdscript
# 现在
func play_card(card: Card, target: Unit, at_pos: int = -1) -> bool:
...
    var deployed := _deploy_unit(card, "player", at_pos)

# 建议
func play_card(card: Card, target: Unit, at_pos: int = -1, owner: String = "player") -> bool:
```

默认值保持 `"player"`，所有现有调用点一行不改。
改完 `PlayerAgent._do_play_card()` 的敌方分支就能直接调 `play_card`，
不必再 `call("_deploy_unit", ...)`。

### 8.2 加一个 `begin_pvp_turn()`（或给 `begin_first_turn` 加参数）

```gdscript
# 建议
func begin_first_turn(run_ai: bool = true) -> void:
    opening_phase = false
    if first_move == "enemy":
        _enemy_turn(run_ai)
        if is_over(): return
    _begin_turn()
```

默认 `true`，单机行为逐位不变。PvP 传 `false`。这样 `PlayerAgent.begin_pvp()`
就不用 `set("opening_phase", false)`。

### 8.3 `snapshot()` 补两个字段

- `enemy_max_energy`：现在只有 `enemy_energy`，敌方代理的 `view()["max_energy"]`
  只能拿当前值顶上。
- `enemy_deck_cards` / `enemy_grave`：敌方代理看不到自己的牌库内容。
  如果 PvP 要支持「看自己牌库」（单机 UI 有这个功能），这两个缺一不可。

### 8.4 `legal_targets()` 的玩家视角硬编码

battle.gd:1398 的 `legal_targets(card)` 把「敌方」写死成 `owner == "enemy"`：

```gdscript
var want := str(card.target)
...
    if want == "enemy" and u.owner != "enemy": continue
    if want == "self"  and u.owner != "player": continue
```

敌方代理用它会拿到自家单位。`PlayerAgent` 因此**没有使用它**，而是按
effect 的 `scope` 自己判（`_order_targets()`）。
建议改成接受 `owner` 参数，或者统一按 `scope` 判（和 `_effect_targets()` 一致）。

---

## 9. 两个 core bug（**本轮已修复**）

这两个都是 `PlayerAgent` 的「先验证再执行」设计**抓出来的**，
在单机流程里不一定能撞见，但都是真的会坏掉对局的 bug。
下面各节里的「修法」现在**已经是落地的实现**，不是建议；
回归测试：`tools/attack_parity_check.gd`（bug A，20 项）与 `tools/hq_guard_check.gd`（bug B，13 项）。

### 9.1 `legal_attacks()` 与 `attack_unit()` 判据不一致（已修复：抽出 `_can_attack()`）

`Battle.legal_attacks(unit)` 的注释写着「与 attack_unit 的接受条件一致」，
但实际少了三条（`attack_unit` 里有，`legal_attacks` 里没有）：

| 检查 | `attack_unit` 里的位置 | `legal_attacks` 里 |
| --- | --- | --- |
| 烟幕 `target.smoke`（除非 `pierce_smoke`） | `if target.smoke and not attacker.has_keyword("pierce_smoke")` | **缺** |
| 隐蔽 `target.is_covert()`（除非 `ignores_target`） | `if target.is_covert() and not attacker.ignores_target()` | **缺** |
| 守域 `taunt` 强制拦截 | `if attacker.owner != target.owner and not target.has_taunt():` 起的长块 | **缺** |

**后果**：代理会反复挑中一个 core 必然拒绝的「合法」目标。
`tools/pvp_check.gd --seed 5` 就复现了 —— **3845 次空转**，对局卡死在 turn 14。

**症状**：对局永远打不完（`outcome()` 一直是 `RUNNING`），战报反复刷同一批动作。

**修法**（已在代理侧绕过，core 侧建议照抄）：
在 `legal_attacks()` 的循环里补三条判断，和 `attack_unit` 的对应行逐字一致。
或者更彻底：把 `attack_unit` 里「改动之前」的整段判定抽成
`_can_attack(attacker, target) -> bool`，`legal_attacks()` 直接复用那个函数。
后者能保证两边永远不漂移 —— **推荐这个**，因为漂移已经发生过一次。

`PlayerAgent` 的绕过方式：`_attack_is_accepted()`（player_agent.gd）
逐条复刻那三条判据，`legal_actions()` 里对 `legal_attacks()` 的结果再过滤一遍。

### 9.2 指向总部的 `bounce` 会把总部从棋盘上摘掉 → 死局（已修复：`_hq_target_forbidden()`）

`use_unit_active(unit, effect_id, target)` 判目标只查了「活着 / 在棋盘上 / owner 对得上」，
**总部全部满足**。于是「逼退」类技能（`kind = "bounce"`，如凯瑟琳的「驱逐」，`sk_s002`）
可以指向总部。

`bounce` 对「支援线单位」的处理是「退回所有者手牌」（`_apply_effect_on_targets()` 的
`"bounce":` 分支），走的是 `board.remove(t)` —— 这会把总部从
`slots["player_support"][0]` 摘掉。

**后果是静默的死局**，比报错难查得多：

| 位置 | 摘掉之后的行为 |
| --- | --- |
| `_hq_dead(line)` 查 `slots[HQ_SLOT]` | 拿到 `null` → `is_over()` **永远 false** |
| `use_hq_active()` 里 `position_of(hq)` | 为空 → 之后的总部技能全被拒 |
| `outcome()` | 永远 `RUNNING` |

**症状**：对局打到一半突然再也打不完，总部血量还显示着 20 但已经不参与任何结算。
`tools/pvp_check.gd --seed 5` 在修 §9.1 之后立刻撞上了这个（第 46 步，敌方用 `sk_s002`
指了玩家总部）。

**修法**（core 侧）：`use_unit_active()` / `use_hq_active()` 在 scope 为
`enemy_unit` / `friendly_unit` / `ally_unit` 时，加一条 `if target.is_hq: return false`
—— 「显式指向对方总部」本来就该由 `scope = enemy_hq` 的效果来做，
不该靠单位技能指。或者更精确：只对 `kind in ["bounce","recall","push_back"]`
这几种「会移动目标」的效果拒绝总部。

`PlayerAgent` 的绕过方式：`_targets_on_board()` 默认不返回总部，
`_kind_is_hq_unsafe()` 判定那三类 kind 时连「允许总部」的开关都关掉。

---

## 10. 性能优化建议

以下是对 `src/ui/battle_screen.gd` 的实测取证与具体改法。
**这个文件不在本轮的写权限内，所以只给建议，由你实施。**

每条都标了「怎么找」：函数名 / 唯一代码特征 / 唯一调用点。
**行号仅供参照**（该文件正被并行修改，会漂）。下面是撰写时点的行号快照，
函数名才是可靠锚点：

| 符号 | battle_screen.gd 行 |
| --- | --- |
| `_refresh()` | 686 |
| `_energy_now()` | 1584 |
| `_nation_of(u)` | 2176 |
| `_animate(before, after, focus)` | 2190 |
| `_fx_state()` | 2276 |
| `_process(delta)` | 2374 |
| `var _dirty` 声明 | 122 |
| `_refresh()` 里的 `var hs := battle.snapshot()` | 750 |

（`battle.gd`：`legal_targets()` 1396、`legal_attacks()` 1443、`use_unit_active()` 1568。）

### 10.0 先看基线数字

`tools/perf_check.gd`（200 帧空转 + 若干步 AI 行动，真实 `scenes/battle.tscn`，
headless / gl_compatibility；同一台机上多次运行会有 ±5% 抖动）：

| 指标 | 数值 | 稳定性 |
| --- | --- | --- |
| 段A 玩家回合空转 · 平均帧时间 | **7.1–7.9 ms**（≈125–140 FPS，headless 无 vsync） | ±10% |
| 段A `_refresh()` | **18–38 次 / 200 帧** = 0.09–0.19 次/帧 | 随牌表变（见下） |
| 段B AI 每步 `_refresh()` | **1.19 次/步** | 稳定 |
| 段B AI 每步 `snapshot()` | **3.25–3.42 次/步** | 稳定（**对比就看这个**） |
| `snapshot()` 单次 | **噪声极大**：连跑见过 1226 / 1574 / 189 / 157 / 270 / 322 µs；中位数约 **270 µs** | 差一个数量级 |
| `snapshot()` 创建对象数 | **53–55 个** Dictionary/Array | 随牌表变化 |
| 段B 步数 `ai_steps` | 16–27 步（随牌表/手牌变化） | 随牌表变化 |

> ⚠️ **几乎每个数都会跟着牌表变**，别把这张表当验收标准。原因：段B 的动作
> 全部走真实牌组，`ai_steps` / `snapshot_objs` / 段A 的刷新次数都取决于当时的手牌
> 与效果表。本轮就实测到并行改牌表把同一份代码的 `ai_steps` 从 27 一路推到 16、
> 段A 刷新从 38 次掉到 18 次、`snapshot_objs` 53 / 55 来回跳。
>
> **唯一能跨牌表比较的是 `snapshot_per_step`（3.25–3.42）** —— 它只取决于
> `battle_screen.gd` 的调用结构（几个方法各调几次快照），与牌表无关。
> 优化前后对比就看这一个数。
>
> `snapshot_us` 更不能用：它量的是单次 `snapshot()` 的墙钟时间，headless 下受
> GC / 内存布局影响，见过 157 µs 也见过 1574 µs（差 10 倍）。**只看数量级。**
>
> 同一个工作区内是确定性的（连跑 3 次 `ai_steps` / `snapshot_per_step` /
> `snapshot_objs` 完全一致），`GameState.seed_value` 默认为 1 ——
> 所以「改之前跑一次、改完再跑一次」是可靠的；跨天 / 跨牌表比绝对值不可靠。

**先纠正一个前提**：`_refresh()` **不是**每帧调用的。
`_process()`（battle_screen.gd 末尾）早已实现了「战报变长才刷新」：

```gdscript
	# 玩家回合且没结束：只在「有新日志」时重画（避免每帧重建手牌）
	var n: int = battle.log_lines.size()
	if n != _last_log_len:
		_last_log_len = n
		_refresh()
```

所以 200 帧空转只刷了 18–38 次（具体几次取决于当时牌表，因为这些刷新里多数是
AI 回合残留的战报变化）。
**真正的浪费在别处**，见下面五条。

### 10.1 【最大头】`_fx_state()` 每步调 2 次全量快照

**怎么找**：`func _fx_state() -> Dictionary:`，函数体第一行是
`var sheet := battle.snapshot()`；返回值里带 `"sheet": sheet`。
**调用点 14 处**，全都是这个形状：

```gdscript
var before := _fx_state()       # snapshot #1
... core 动作 / turn_ctl.next_action ...
_animate(before, _fx_state())   # snapshot #2
```

具体在：`_on_card_clicked` / `_play` / `_move` / `_attack` / `_resolve_deploy_pick` /
`_on_blank_clicked` / `_on_end_turn` / `_on_hq_clicked` / `_process` 的两个 AI 分支
等，以及 `_animate` 内部的若干处。

实测：AI 每步共 3.25–3.42 次快照，其中 **`_fx_state` 贡献 2.0 次（占约 60%）**。

**改法 A（省掉大部分，最直接）**
`_fx_state()` 只用到 `snapshot()` 的两项：`lines`（遍历单位取 hp/shield/attack）
和 `log_lines`（外加把整份 `sheet` 塞进返回值）。
`_animate()` 实际只读 `lines` / `hp` / `shield` / `attack` / `log_lines` / `sheet.order`。
所以给 `Battle` 加一个轻量版本 `combat_state() -> Dictionary`，只返回这几项，
省掉这些开销：

- `nation`（内部两次 `nation_state()`，每次含 `claimed.duplicate()` + payoffs + 两个 `_style_skill()` 字典）
- `grave.duplicate(true)`
- 5 个 Card 数组的 `duplicate()`
- `get_log()`（`"\n".join(log_lines)`，与日志长度成正比）

**改法 B（省另一半，改动更小）**
`_refresh()` 里那一次 `snapshot()` 和 `_animate` 的 `after` 是同一帧的同一份状态。
让 `_refresh(sheet: Dictionary = null)` 接受可选的现成 sheet：

```gdscript
var s := battle.snapshot()
_animate(before, _fx_from(s))   # 从现成 sheet 造 before/after 结构
_refresh(s)                      # 复用同一份
```

一步从 3 次降到 2 次。**A + B 一起做能降到 ~1.2 次/步。**

### 10.2 `_refresh()` 同一帧第 2 次全量快照

**怎么找**：`func _refresh()` 里搜 `var hs := battle.snapshot()`
（在「悬停卡如果还开着」那段注释下面，是函数末尾附近唯一一处）。

```gdscript
	if _hover != null and _hover.visible and _pinned_card == null:
		var hs := battle.snapshot()          # ← 第 2 次，同一帧
		var hu = _hover.get("_hover_unit")
		...
			var hh: Array = (hs.get("hand", []) as Array)
```

`hs` **只用来读 `hand`**。而函数第一行已经拿到了 `sheet`。

**改法**：删掉 `var hs := battle.snapshot()` 这一行，
把下面用到的 `hs.get("hand", [])` 换成 `sheet.get("hand", [])`。
零风险，省一次全量快照。
（触发条件是「悬停卡开着」，也就是玩家正在拖牌 / 悬停的时候 —— 正是最需要流畅的时刻。）

### 10.3 `_nation_of()` 每个单位一次全量快照

**怎么找**：`func _nation_of(u: Unit) -> String:`，函数体第 3 行是

```gdscript
	var sheet: Dictionary = battle.snapshot() if battle != null else {}
```

**唯一调用点**在 `_animate()` 的「新上场单位」分支里：

```gdscript
	for au in after_units:
		...
		if not before_units.has(au):
			# 新上场的单位：从手牌区飞过来；按国家给专属部署动画
			if not au.is_hq:
				var nid: String = str(_nation_of(au))    # 每个新单位一次全量快照
```

**一回合部署 5 个单位 = 5 次全量快照**（实测段B 里 `_nation_of` 占了 4 次）。
而它只为了拿 `nation[side].id` 一个字符串。

**改法**：`_fx_state()` 的返回值里**已经有** `"sheet"`，
`after.get("sheet")` 就是动作后那份快照。把 `_nation_of` 改成接受它：

```gdscript
func _nation_of(u: Unit, sheet: Dictionary) -> String:
	if u == null:
		return ""
	var np = sheet.get("nation", {})
	...
```

调用点改成 `_nation_of(au, after.get("sheet", {}))`。
循环里 n 次快照 → **0 次额外快照**。

### 10.4 `_energy_now()` 每次拖拽都全量快照

**怎么找**：`func _energy_now() -> int:`，函数体只有一行
`return int(battle.snapshot().get("energy", 0))`。

**调用点 5 处**，全在拖拽命中测试里（`_drag_target_valid` 一类函数中，
形如 `return _drag_card.cost <= _energy_now()`），一次鼠标移动可能触发多次。

**改法**（两个选择）：
- 在 `Battle` 上加 `func energy_now() -> int: return energy`（和已有的
  `is_opening()` / `get_log()` 同一模式的只读访问器），这里改调它。
  必须这样绕，是因为 `preflight [9]` 把 `energy` 列进了 UI 禁读字段名单，
  不能在 ui 里裸写 `battle.energy`。
- 或者拖拽开始时缓存一次：`_drag_energy = _energy_now()`，拖拽期间不再问。
  **不需要动 core，推荐这个。**

### 10.5 连带：`_refresh()` 里的 `get_log()` 字符串

**怎么找**：`_refresh()` 里 `var log_text: String = str(sheet.get("log", ""))` 起的那几行。

`snapshot()` 的 `"log"` 字段是 `"\n".join(log_lines)`，长局里是与日志总长成正比的
字符串拼接；`_refresh()` 拿到之后又 `split("\n")` 回数组，只为了取最后 14 行。

**改法**：直接用 `sheet.get("log_lines", [])` 取尾部，**不要碰 `"log"`**：

```gdscript
	var lines: Array = sheet.get("log_lines", [])
	var start: int = max(0, lines.size() - 14)
	var tail: Array = lines.slice(start)
	_log_label.text = "\n".join(tail)
```

省掉一次 join + 一次 split，两者都与日志长度成正比。
如果 10.1 的 `combat_state()` 做了，`get_log()` 本来就不会被调用，这条自动解决。

### 10.6 死代码：`_dirty`

**怎么找**：`var _dirty: bool = true`（文件头部变量区），只在 `_new_battle()` 里
被置过一次 `true`，**此后从未被读**。

说明「脏标记 + 数据变了才刷新」的方案被起了个头没做完。
现在实际用的是 `_last_log_len`（`_process()` 末尾），效果等价。建议删掉 `_dirty`，
或者把它做成真正的脏标记（见下条）。

### 10.7 更彻底的方向（可选，属行为变更）

`_last_log_len` 是「战报变长」这个**间接代理**，不是真正的原因。
更准确的判据是「界面依赖的数据变了」。如果以后要做，建议：

- `Battle` 出一个 `state_revision: int`，任何影响快照的动作都 +1；
- `_refresh()` 的守卫从 `log_lines.size()` 换成 `state_revision`。

好处是补上现在「战报没变但其实手牌变了」的漏刷（例如换牌阶段），
也让 §10.1–10.4 的合并更好做（一次 revision 对应一次快照）。

> ⚠️ 这条会改变现有刷新时机，属于**行为变更**，必须连 `tools/play_smoke.gd`
> 一起验。§10.1–10.5 则是纯收益、行为不变。

### 10.8 优化优先级与预期收益

| 优先 | 条目 | 收益 | 风险 |
| --- | --- | --- | --- |
| 1 | §10.2 删 `_refresh` 里第 2 次 snapshot | 悬停/拖拽时省 1 次全量快照 | 零 |
| 2 | §10.3 `_nation_of` 用传入的 sheet | 每回合省 n-1 次（n = 部署数） | 零 |
| 3 | §10.5 用 `log_lines` 代替 `log` | 长局省 O(日志长度) 的 join+split | 零 |
| 4 | §10.4 拖拽期间缓存能量 | 每次拖拽省多次全量快照 | 低 |
| 5 | §10.1 合并 `_fx_state` 的两次快照 | AI 每步 3.25–3.42 → ~1.2 次 | 中（要动 `_animate` 签名） |

前四条加起来能把 AI 每步的 snapshot 次数从 **3.25–3.42** 降到约 **2.0**
（`_fx_state` 的 2 次仍在），合计降幅约 40%；
再把 §10.1 的 A+B 做完能降到约 **1.2**（降 65%）。

按 `snapshot()` 单次中位数 270 µs 折算，AI 每步的纯快照开销会从
约 **880–920 µs** 降到约 **320 µs**（前者 3.25–3.42 次、后者 ~1.2 次）。
⚠️ `snapshot_us` 单次测量噪声**极大**（见过 157 / 189 / 270 / 448 / 1226 / 1574 µs，
差一个数量级），**做前后对比时只能看 `snapshot_per_step`**，它是确定性的计数。

### 10.9 怎么复测

改之前先跑一遍存基线，改完再跑，对比 `PERF` 行：

```bash
"$GODOT" --path . --headless --script res://tools/perf_check.gd
# 输出最后一行（这是优化前的基线，格式固定、数值每次略有抖动）：
# PERF frames=200 ai_steps=16 avg_ms=7.330 fps=136.4 refresh_per_frame=0.0900 \
#      refresh_per_step=1.19 snapshot_per_step=3.25 snapshot_us=189.0 snapshot_objs=53
```

关键看 `snapshot_per_step`（**确定性计数，做前后对比看这个**）。
`snapshot_us` 单次耗时噪声极大（同一版本连跑能差 10 倍：157 µs ~ 1574 µs），
只适合看数量级，**不要用来判断几个百分点的改进**。
另外 `refresh_per_step` / `refresh_per_frame` 也是确定性计数，可用。

### 10.10 `src/ui/perf_monitor.gd`：可开关的性能浮层

用户要求「让用户能自己看」。已经写好了，**但目前没有挂进战斗界面**
（`battle_screen.gd` 不在我的写权限内）。挂上只要三行：

```gdscript
# battle_screen.gd 的 _ready() 末尾
var pm = load("res://src/ui/perf_monitor.gd").new()
add_child(pm)
pm.call("setup", battle)
```

浮层行为：

| 项 | 说明 |
| --- | --- |
| 开关 | **F3**（`_input()` 里接 `KEY_F3`；不占任何现有按键） |
| 位置 | 右上角 `Vector2(1280-268-14, 12)`，半透明底板，不挡手牌 |
| 显示 | FPS / 帧时间 / peak；每帧 `_refresh()` 次数；snapshot 调用次数；snapshot 探针耗时与对象数；战报触发的刷新次数 |
| 零成本 | **关闭时 `_process()` 第一行就 return**，不测量、不绘制 |

`PerfStats` 是一个内嵌的 `class PerfStats extends RefCounted`，带 `static var on`
开关和 `note_refresh()` / `note_snapshot()` 两个静态计数口 —— 目的是让
`battle_screen.gd` 以后加计数只写一行 `PerfStats.note_refresh()`，不用管浮层是否在场：

```gdscript
static func note_refresh() -> void:
    if not on:
        return           # 关着的时候连计数都不做
    refresh_calls += 1
```

**接入前**，「每帧刷新次数」「snapshot 调用次数」两行显示 `n/a` ——
这两项必须有 `battle_screen.gd` 里的 `PerfStats.note_*()` 调用才能有数。
「log-triggered refresh」那行不需要接入（浮层直接读 `battle.log_lines.size()` 的变化），
所以即使不接 `battle_screen.gd`，装上浮层也立刻能看 FPS 和「战报驱动的刷新频率」。

> 探针文件 `tools/perf_probe_screen.gd` 是另一条路：它用 `extends "res://src/ui/battle_screen.gd"`
> 做子类，在不改任何被观测文件的前提下精确统计每个方法调用次数 ——
> **给 perf_check 用**（命令行跑），perf_monitor 是**给人在游戏里看**。两者互不依赖。

## 11. 自检

```bash
export GODOT='C:\Users\LD\Desktop\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe'

# 语法
"$GODOT" --path . --headless --check-only -s res://src/core/player_agent.gd
"$GODOT" --path . --headless --check-only -s res://src/ui/settings.gd
"$GODOT" --path . --headless --check-only -s res://src/ui/settings_screen.gd
"$GODOT" --path . --headless --check-only -s res://src/ui/perf_monitor.gd

# PvP 自对弈（默认 seed 7；-- --seed N 换种子）
# 实测 seed 1..60 全部 CHECKS=18 FAILS=0（60/60），9–14 回合分出胜负、84–179 个动作
# 单跑大约 1.2 秒
"$GODOT" --path . --headless --script res://tools/pvp_check.gd

# 本轮新增的两个 core-bug 回归
"$GODOT" --path . --headless --script res://tools/attack_parity_check.gd   # bug A，20 项
"$GODOT" --path . --headless --script res://tools/hq_guard_check.gd        # bug B，13 项

# AI 是否走玩家同一条动作入口（架构约束）
"$GODOT" --path . --headless --script res://tools/check_ai_agent_path.gd   # 26 项

# 局域网联机（真跑 ENet，单进程 server+client）
"$GODOT" --path . --headless --script res://tools/pvp_lan_check.gd         # 43 项

# 性能基线
"$GODOT" --path . --headless --script res://tools/perf_check.gd
```

`pvp_check.gd` 断言 6 类共 18 项：

1. 两个代理从开局下到分出胜负（`RUNNING` = 失败）
2. 每一步 `do_action()` 都 `ok=true`
3. 每一步 `view()` 连调两次完全一致（纯读）
4. 敌方 `view()` 不泄露玩家手牌（只看得到张数）
5. 对局结束后两边都没有合法动作、`is_my_turn()` 都为 false
6. `ai_sides` 全 false 时 `ai_step()` 是 no-op

---

## 12. 相关文件

| 文件 | 作用 |
| --- | --- |
| `src/core/player_agent.gd` | 操作代理（本文档主体） |
| `tools/pvp_check.gd` | 自我对弈自检 |
| `src/ui/perf_monitor.gd` | 性能浮层（F3 开关） |
| `tools/perf_check.gd` | 性能基线脚本 |
| `tools/perf_probe_screen.gd` | `battle_screen` 的子类探针（只给五个方法加计数 + `super()`，不改被观测文件） |
| `src/ui/settings.gd` | 分辨率/窗口配置的读写 |
| `src/ui/settings_screen.gd` | 设置界面（含显示区控件） |
| `src/net/net_link.gd` | **局域网链路**（ENet + 协议编解码），见 §13 |
| `src/ui/pvp_screen.gd` | 局域网大厅 + 牌桌（房主/客户端共用） |
| `scenes/pvp.tscn` | 局域网对战场景 |
| `tools/pvp_lan_check.gd` | 局域网端到端自检（43 项，真跑 ENet） |
| `tools/attack_parity_check.gd` | bug A 回归：`legal_attacks` 与 `attack_unit` 判据一致（20 项） |
| `tools/hq_guard_check.gd` | bug B 回归：总部不能被 bounce/recall/push_back 摘掉（13 项） |
| `tools/check_ai_agent_path.gd` | AI 必须走 `PlayerAgent.do_action()`（26 项） |

---

## 13. 局域网联机（LAN PvP）

> 本节是实现文档，不是建议。代码：`src/net/net_link.gd`、`src/ui/pvp_screen.gd`、
> `scenes/pvp.tscn`；自检：`tools/pvp_lan_check.gd`（43 项，**真跑 ENet**）。

### 13.1 怎么开一局（手填 IP，不要大厅服务器）

两端都从主菜单点「局域网对战」进 `scenes/pvp.tscn`。

**房主**（一般是配置更好的那台，它跑真正的 `Battle`）：
1. 端口留默认 `8910`（读 `project.godot` 的 `[pvp] default_port`，见 §13.7）。
2. 点 **Host**。状态变成「等待对手」。
3. 查自己的局域网 IPv4：Windows `ipconfig` 看「IPv4 地址」（形如 `192.168.1.23`）。
   把这个地址口头/微信告诉对手。
4. **Windows 防火墙第一次会弹窗问是否放行**，必须允许（专用网络即可）。
   没弹窗或被拒 → 对手连不上，见 §13.6 的排查表。

**客户端**：
1. IP 填房主的那个 `192.168.x.x`（同一台机器自测填 `127.0.0.1`）。
2. 端口填**和房主一样**的 `8910`。
3. 点 **Join**。连上后状态变「已连接」，房主那边的快照会推过来。

两端都不需要外网、不需要账号、不需要开任何中心服务。整个局域网就是两台机器 + 一个 UDP 端口。

**为什么不做大厅 / 中继服务器**：用户的原话是「同一局域网手填 IP + 端口即可，不做大厅服务器、
不依赖外网」。加一个中转反而引入三个新失败面（服务器挂了、NAT 打洞失败、隐私），
而局域网直连的失败模式只有「IP 填错 / 防火墙挡了」两种，都能在 §13.6 里用一句话定位。

### 13.2 权威模型：房主唯一持有 `Battle`

```
        房主 (host)                                客户端 (client)
  ┌──────────────────────┐                  ┌──────────────────────┐
  │  Battle 实例（唯一）  │                  │   **没有 Battle**     │
  │  PlayerAgent(player) │                  │   只有一份快照字典      │
  │  PlayerAgent(enemy)  │                  │   和 NetLink          │
  └──────────┬───────────┘                  └──────────┬───────────┘
             │  ① 客户端点按钮 → send_intent(wire)  ◄───┘
             │  ② 房主 action_from_wire() 解码
             │  ③ agent_remote.do_action() —— 先验证再执行
             │  ④ snapshot_to_wire(sheet, "enemy") + 合法动作列表
             └──► send_snapshot_to(peer) ──────────────► ⑤ 只渲染
```

三条硬边界（这就是用户说的「AI 要像玩家一样操控，不许直改牌桌状态」的延伸）：

| 铁律 | 落地方式 |
| --- | --- |
| 客户端**不能**改战斗状态 | 它**根本没有** `Battle` 对象。`_setup_host_battle()` 只在 `_is_host` 为真时调用；客户端路径里 `_battle == null`，想改也改不了。`tools/pvp_lan_check.gd` 有一条断言专门证明这点。 |
| 客户端**不需要懂规则** | 房主每帧快照里附带 `actions`（`NetLink.actions_to_wire()` 编出来的当前合法动作列表）。客户端把每项渲染成一个按钮，点哪个发哪个。**合法性只有房主算一遍**，于是不可能出现「客户端以为能打、房主一拒」的漂移 —— 那正是 bug A 的教训。 |
| 房主必须**校验**再做 | 房主收到意图后先 `action_from_wire()` 还原成 `Unit` 对象，再交给 `PlayerAgent.do_action()`。`do_action()` 内部会把请求和 `legal_actions()` 逐条比对，**对不上就一次 core 都不调**。所以恶意/过期的包改不了任何东西。 |

被拒的意图也会回一帧快照：客户端据此重建按钮，不会一直点一个已经失效的动作。

### 13.3 协议

传输：**Godot 内置 ENet**（`ENetMultiplayerPeer`），UDP + 可靠有序通道。
不用 `Node.rpc` / `MultiplayerAPI` 的场景同步 —— 那些假设「每帧同步一堆节点」，
卡牌游戏是回合制，只需要「一帧快照 + 一条意图」，用裸 peer 直接收发更可控，
也不需要在场景树里搭 RPC 路由。

一个包 = 一个 UTF-8 JSON 字符串：

```json
{"v": 1, "t": "intent", "seq": 12, "p": { ... }}
```

| 字段 | 含义 |
| --- | --- |
| `v` | 协议版本。**两端必须一致**，不一致房主直接把对端踢掉（见 `hello`） |
| `t` | `hello` / `intent` / `snapshot` / `bye` |
| `seq` | 本端发送序号（只增，调试/抓包用；不做重传 —— ENet 可靠通道已经保证了顺序） |
| `p` | 载荷，见下 |

四种消息：

| `t` | 方向 | 载荷 | 说明 |
| --- | --- | --- | --- |
| `hello` | 客户端 → 房主 | `{"v": 1}` | 连上后立刻自报版本。房主据此拒绝对不上的对端，避免用错格式互相喂垃圾。 |
| `intent` | 客户端 → 房主 | 一个动作（见 §13.4） | 「我要执行这个动作」。房主校验后执行。 |
| `snapshot` | 房主 → 客户端 | 一份裁剪后的局面 + `actions` | 逐人裁剪（见下面的手牌保密）。 |
| `bye` | 双向 | `{}` | 主动退出。收到就**立刻**当作断线处理，不等 ENet 的超时把 socket 判死（默认要好几十秒）。 |

**为什么用 JSON 而不是 `var_to_bytes()`**：卡牌游戏的包很小（一帧快照几 KB），
JSON 的可读性带来两个实际好处 —— 抓包能直接看懂、协议改字段不会让旧客户端解成乱码。
`var_to_bytes` 更快但一旦版本不一致就是崩溃而不是报错。

**手牌保密（逐人裁剪）**：`snapshot_to_wire(sheet, side)` 的 `side` 是**接收方**的阵营。
同一条 `snapshot` 里的 `hand` 只放接收方自己的手牌，对手手牌只给张数 `opponent_hand_size` ——
和 `PlayerAgent.view()` 的保密口径完全一致。**所以不能用一份 payload 广播给所有人**，
必须对每个 peer 各调一次。`NetLink.send_snapshot_to(peer_id, payload)` 就是干这个的。

**为什么协议不复用 `Battle.snapshot()`**：那会让协议永久绑死 core 内部结构，
以后 core 改一个字段名就全网断。`snapshot_to_wire()` 显式挑字段 = 协议是独立契约。

### 13.4 动作怎么跨端引用单位

`PlayerAgent` 的动作字典里带的是 `Unit` / `Card` **对象引用**。对象在两端是完全不同
的一批实例，`get_instance_id()` 跨进程毫无意义。所以用**棋盘坐标**当跨端引用：

```json
{"action":"attack","attacker":["front",2],"target":["enemy_support",1]}
```

| brain / agent 字段 | wire 字段 | 说明 |
| --- | --- | --- |
| `unit` / `attacker` / `target` 的 `Unit` | `[line, index]` 坐标 | `NetLink.action_to_wire(action, pos_of)`，`pos_of` 由房主提供（它知道棋盘） |
| `card` 对象 | `card_id` + `hand_index` | 手牌顺序在快照里就是权威顺序，所以按序号引用即可 |
| `effect_id` / `skill_id` | `skill_id` | 字符串，直接过 |
| `index` | `to_index` | 移动落点 |
| `at_pos` | `at_pos` | 部署落点 |

解码时坐标上没单位 → 该字段给 `null`，让 `PlayerAgent` 去拒（返回 `illegal`），
**而不是崩**。这条被 `tools/pvp_lan_check.gd` 单测覆盖。

> 坐标表示还有一个额外好处：它正是客户端**看到的**东西。客户端渲染的就是房主发来的
> 坐标快照，所以「点哪个就发哪个」天然成立，不需要两端共享任何单位 id 概念。

### 13.5 延迟处理

卡牌游戏不是实时游戏，不做插值、不做预测、不做回滚。策略是**降低发包频率 + 乐观 UI**：

| 手段 | 实现 | 理由 |
| --- | --- | --- |
| 广播节流 | `BROADCAST_INTERVAL := 0.12` 秒 | 只有 `_needs_broadcast` 为真才真发。一回合最多几十帧，局域网 1~3ms 延迟下完全够。 |
| 快照自带动作列表 | 每帧快照附 `actions` | 客户端**不需要为「本地状态是否最新」发问**：它拿到的最新快照里就写着「你现在能做哪些事」。省掉一整轮请求-应答。 |
| 不做客户端预测 | 点了就发，等下一帧快照刷新界面 | 卡牌游戏的动作间隔是「人思考那么久」，1 个 RTT 的延迟（局域网 ~2ms）完全感觉不到。做预测反而要写回滚，成本远大于收益。 |
| 拒绝要回包 | 房主拒绝意图时也 `_broadcast()` | 否则客户端会一直显示一个已经被拒的动作按钮，玩家反复点 → 观感上像卡死。 |
| 单步提交 | 一次意图只做一个动作 | 和 `PlayerAgent.do_action()` 的粒度一致，天然不会出现「半个动作」的中间态。 |

**已知不做的事**：没有「重发队列」。`intent` 走 ENet 可靠有序通道，丢包会由 ENet 自己重传；
如果连接真的断了，重发也没有意义（对局已经没法继续）—— 那走 §13.6 的断线流程。

### 13.6 断线处理

| 场景 | 检测方式 | 行为 |
| --- | --- | --- |
| 对端主动退出（点返回/关窗口） | 收到 `bye` | **立刻** `_on_peer_disconnected()` → `peer_left` 信号 → 状态栏「对手已离开」。不等 ENet 超时。 |
| 对端掉线/拔网线 | ENet 的 `peer_disconnected` 信号（UDP 超时，默认数十秒） | 同上。**这段时间界面会停在最后一帧** —— 这是 UDP 的固有代价，不做更激进的超时（会把局域网的瞬时抖动误判成掉线）。 |
| 房主掉线 | 客户端 `peer_disconnected`（房主是唯一对端） | 客户端切回「对手已离开」，牌桌区停止更新。**客户端不试图接管对局** —— 它没有 `Battle`，也不该有。 |
| 断线后房主广播 | `client_ids()` 为空 | `_broadcast()` 直接返回 0，不崩、不报错。 |

**设计取舍：不做主机迁移（host migration）。** 理由：权威模型里 `Battle` 只存在于房主内存里，
客户端从来只有「裁剪过的快照」。要迁移就得先把完整对局状态（含双方手牌、牌库顺序、
所有 `buff`/`aura`/随机数状态）序列化传给客户端 —— 那等于实现第二套协议，
且暴露对手全部手牌。而局域网对局通常十几分钟，房主崩了的成本 = 重开一局，
远小于实现并维护一套完整状态同步的风险。这条是**有意的取舍，不是没做完**。

**断线后能不能续？** 不能。重连等于重开。同样是有意的：一局才 10~15 回合。

### 13.7 `project.godot` 的 `[pvp]` 段

```ini
[pvp]
default_port=8910
max_clients=3
```

这两个不是引擎内置配置，是本项目的约定（`NetLink.configured_port()` /
`configured_max_clients()` 用 `ConfigFile` 读）。两端**端口必须一致**；
`max_clients=3` 是给「一局 1 个 + 观战/调试留 2 个」的余量。

> 端口为什么是 8910：`NetLink.DEFAULT_PORT`。想换端口不需要改代码，
> 改 `project.godot` 或直接在界面里填。测试工具用 `8911`（`tools/pvp_lan_check.gd`
> 的 `TEST_PORT`），这样**即使你已经开着房也能跑测试**，不会撞端口假红。

### 13.8 自检：`tools/pvp_lan_check.gd`

**这是真端到端，不是分层退化测。** 单进程内起两个 ENet peer（`create_server` +
`create_client` 连 `127.0.0.1`），两个 peer 互发的是**真实的 UDP 回环包**，
走完整的 ENet 握手、可靠通道、序列号。不是 mock，也不是「直接调函数」。

```bash
export GODOT='C:\Users\LD\Desktop\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe'
"$GODOT" --path . --headless --script res://tools/pvp_lan_check.gd
# CHECKS=43 FAILS=0 EXPECTED=43 / PASS
```

四段共 43 项：

1. **协议编解码**（10 项）：动作 → wire → 动作往返；坐标解不出单位时给 `null` 不崩；
   快照按视角裁剪手牌（己方完整、对手只给张数）。
2. **ENet 建连**（8 项）：`create_server`/`create_client` 返回码、握手完成、
   双向 `put_packet`/`get_packet` 到达、版本不匹配被踢。
3. **房主权威跑完整一局**（19 项）：客户端只发意图；房主校验执行后广播。
   断言意图全部送达（49/49）、房主零拒绝、对局分出胜负、客户端最后一帧快照的
   回合/总部血量/胜负/行动方**与房主完全一致**，以及「客户端身上没有 `Battle` 引用」。
4. **断线**（4 项）：客户端 `close()` → 房主收到 `peer_left`、对端数归零、
   此时广播返回 0 且不崩。

**建这个测试时踩到的三个坑**（都是真实 bug，记在这里免得下次重踩）：

- **GDScript 的 lambda 按值捕获**。在 `connect(func(...): stats["n"] += 1)` 里改外层
  `int` 变量是**改不到**的，症状是「对局明明跑完了，却报 0 个意图送达」的假红。
  改用 `Dictionary`（引用类型）当计数器就好了。
- **peer → 阵营的绑定必须写死，不能靠「谁发的」推断**。第一版按「包从哪来」决定
  该谁行动，结果单客户端把双方都驱动了。现在房主永远自己是 `player`、
  远端 peer 永远是 `enemy`。
- **ENet 是异步的，收尾必须排空**。循环退出（对局结束）时最后一帧广播还在 socket
  队列里，不 `poll()` 几十次就比对，会看到「客户端停在上一帧」的假红。

### 13.9 与「AI 走玩家同一条路」的关系

局域网联机把这件事**强制**了：客户端物理上没有 `Battle`，所以它只能用动作入口。
内置 AI 在这一轮也改成了同一条路（见 §14），三条路径现在完全重合：

```
人类玩家 ─┐
内置 AI  ─┼──► PlayerAgent.do_action() ──► core 结算函数
远程客户端 ┘        （先验证再执行）
```

---

## 14. 内置 AI 也走 PlayerAgent（本轮改造）

### 14.1 改之前

`battle.gd` 的 `_ai_do()` 按 action 名分派到 8 个 `_ai_exec_*`，每个执行器
**直接调 core 的结算函数**：

```gdscript
# 改之前：AI 有特权通道
func _ai_exec_deploy(side: String, act: Dictionary) -> bool:
	var card: Card = act.get("card", null)
	if card == null:
		return false
	if not _deploy_unit(card, side):     # ← 直改牌桌
		return false
	_ai_note(side, "deploy", card.id)
	return true
```

这就是「AI 有特权通道」：它能做任何 core 内部允许的事，而人类只能做
`legal_actions()` 里的事。两条路径迟早会漂 —— bug A（`legal_attacks` /
`attack_unit` 判据漂移）就是这种结构的必然产物。

### 14.2 改之后

`AIBrain` 仍然是**唯一决策源**（`decide_phase()` 一行没改）。变化只在「怎么执行」：

```
AIBrain.decide_phase()  →  动作字典（effect_id / card / index）
                              ↓  _brain_to_request()   ← 唯一的翻译层
                          PlayerAgent 请求（skill_id / card_id / to_index）
                              ↓  do_action()           ← 先验证再执行
                          core 结算函数（人类玩家走的同一条）
```

关键代码（`battle.gd`）：

```gdscript
func _ai_do(brain: AIBrain, side: String, phase: String) -> bool:
	var act: Dictionary = brain.decide_phase(self, side, phase)
	if act.is_empty():
		return false
	var req := _brain_to_request(act)          # ← 唯一的字段翻译
	if req.is_empty():
		return false
	match str(act.get("action", "")):          # ← 只剩「限额 + 记账」，不再调 core
		"deploy": return _ai_exec_deploy(side, req, act)
		...
```

```gdscript
## 把一条请求交给该方的 AI 代理执行（AI 与人类共用的入口）。
func _ai_act(side: String, req: Dictionary, label: String) -> bool:
	var agent := _ai_agent_for(side)           # ← 惰性建、一局一个
	var r: Dictionary = agent.do_action(req)   # ← 先验证再执行
	if bool(r.get("ok", false)):
		return true
	ai_rejected.append({...})                  # ← 漂移诊断，正常应为空
	return false
```

**代理绝对不能缓存在 `Battle` 里。** `Battle` 与 `PlayerAgent` 都是 `RefCounted`，
代理握着 `_battle`，一旦把代理存回 Battle 的字段就形成引用环（Battle → 代理 → Battle），
而 Godot 的 RefCounted **不做循环回收** —— 整局对弈连同棋盘会一起泄漏。
实测：缓存版本跑 30 局后 `ObjectDB instances were leaked` 从 0 变成 **25376**；
改成每次 `PlayerAgent.new()` 后归零。新建成本可忽略（`_init` 只赋两个字段），
而 `legal_actions()` 本来每步都要算一遍。玩家 PvP 那边是外部持有引用，不构成环。

`_brain_to_request()` 是**唯一**的字段翻译函数（`effect_id`→`skill_id`、
`card`→`card_id`、`index`→`to_index`），不允许散落到各分支 —— 否则又是一个
「三份判据」的温床。

### 14.3 什么留在了 `battle.gd`

只有两类，都是**AI 的节奏旋钮，不是 core 规则**：

| 留下 | 为什么 |
| --- | --- |
| `AI_HARD_CAPS`（hq_skills 1 / skills 2 / orders 3 / fields 1 / counters 1） | 防死循环的最后一道闸。人类玩家不受它限制，所以它不该进 `PlayerAgent`。 |
| `_ai_usage` 计数、`_ai_note()` 动作流水、`ai_action_log` | 给 `tools/ai_profile_check.gd` 和 UI 用的观测数据。 |
| `_ai_agent_calls` / `_ai_agent_rejects` / `ai_rejected` | 架构约束的观测点（见 §14.5）。**记在 Battle 上而不是代理上** —— 代理不能缓存，见 §14.2 末。 |

### 14.4 行为漂移与为什么这不是 bug

改造后 `balance_sim` 的玩家胜率从 **44.0% → 49.0%**（落入 45%~60% 目标带），
平均回合 10.9 → 10.8。`tests/ui_ai_step_test.gd` 的 10-seed `BASELINE`
**没有重抓**——它仍然匹配（没有出现全 WIN / 全 LOSE）。

漂移方向是「AI 变强了一点」，原因是可解释的：旧路径里 `_deploy_unit()` 不看
`hand_index`，而 `PlayerAgent` 会先按 `legal_actions()` 校验（例如支援线满、能量不够
这类边界情况以前是「调了再说，失败就算了」，现在根本不发请求）。也就是说
**AI 浪费的动作变少了**，不是因为规则变了。

`ai_rejected` 在对局里始终为 **0**，说明 brain 的决策与代理的合法集完全对齐
—— 没有「brain 想做、代理认为不合法」的漂移。

### 14.5 回归：`tools/check_ai_agent_path.gd`（26 项）

架构约束光靠注释守不住（有人图省事直接调 `_deploy_unit()` 也不会让功能测试变红），
所以把它变成会变红的检查：

```bash
"$GODOT" --path . --headless --script res://tools/check_ai_agent_path.gd
# CHECKS=26 FAILS=0 EXPECTED=26 / PASS
```

核心断言是**逐步对账**：`ai_step()` 一次只产生一个可见动作（`_ai_note()` 记一行），
所以「这一步日志 +1」必须对应「经过代理的次数 +1」。只要某个阶段被改回
直改牌桌，那一步就会「日志涨了、计数没涨」→ 立刻红。

计数存在两处，各有分工：
- `Battle._ai_agent_calls` / `_ai_agent_rejects` —— 测试与诊断用。**必须记在 Battle 上**
  因为代理不缓存（见 §14.2 末），代理身上攒不了跨整局的数。
- `PlayerAgent.do_action_calls` / `do_action_rejects` —— 单个代理实例自己的计数，
  排查 PvP 时「这个代理一共被要求做了多少事」直接看它。

两层一起守：

| 层 | 抓什么 | 抓不到什么 |
| --- | --- | --- |
| **运行时对账**（`[1]`/`[2]`） | 「这一步日志涨了、代理计数没涨」= 真的走了后门 | 本局没触发的罕见分支 |
| **源码静态扫描**（`[4]`） | `_ai_exec_*` 函数体里出现 `_deploy_unit(` / `attack_unit(` 等 10 个 core 变更函数，哪怕这条分支这局没跑 | 绕过执行器的其它写法 |

**反向验证（实测过）**：把 `_ai_exec_deploy` 临时改回 `_deploy_unit(card, side)`：

```
  [FAIL] [1] 没有「做了动作却没经过代理」的步骤（违规 22 步）
  [FAIL] [1] 代理调用次数 >= 动作数（88 >= 110）
  [FAIL] [4] 执行器里没有直改牌桌的调用（命中 ["_deploy_unit("]）
CHECKS=26 FAILS=3 EXPECTED=26
FAIL
```

恢复后立刻回到 `CHECKS=26 FAILS=0`。说明这个测试**真的能抓**，不是摆设。

> 两条自己踩的坑：
> ① 第一版把执行器源码切片写成「从第一个 `_ai_exec_` 拼到文件尾」，于是 `_ai_exec_*`
> **之后**的整个 core（`play_card` / `attack_unit` / `move_unit` …）全被算进来，扫描必然假红。
> 正确切法是「顶格 `func ` 开始新函数」逐个切。
> ② `_ai_exec_attack` 第一版直接调 `do_action()` 而不是 `_ai_act()`，攻击这一个分支
> 绕过了计数 —— 运行时对账立刻报「日志 110 行、代理调用只有 90 次」。修好后 `[1]` 才绿。
> **这条正是「测试真能抓」的证据：它抓到了我自己刚写的代码。**

### 14.6 顺带确认的已知缺陷（**未修，不在本轮写域**）

`battle_screen.gd` 的 `_hq_skill_of()` **只取第一条 `trigger=active`** 的总部技能。
8 张总部一共 21 条 `active` 技能，所以**每张总部都有 1~2 条主动技能永远点不到**
（AI 侧不受影响 —— 它自己遍历 `hq.abilities` 全表，见 `ai_brain._pick_hq_skill`）。
这是本轮已知缺陷，修复要改 `battle_screen.gd` 的 UI 侧和 `battle.gd` 的取技能入口，
**不在本轮的写权限内**，此处仅记录。

---

## 15. 附：分辨率 / 窗口（任务 2，与 PvP 无关但同一轮交付）

### 15.1 `settings.gd` 新增的字段

| 字段 | 类型 | 默认 | 说明 |
| --- | --- | --- | --- |
| `resolution_scale` | `float` | `1.0` | 窗口物理尺寸倍率，档位 `0.75 / 1.0 / 1.25 / 1.5` |
| `window_width` | `int` | `1280` | 窗口物理宽（px） |
| `window_height` | `int` | `800` | 窗口物理高（px） |
| `fullscreen` | `bool` | `false` | 全屏 |
| `borderless` | `bool` | `false` | 无边框 |

全部落在 `user://settings.cfg` 的 `[settings]` 段（和 volume / fx / language 同一段）。
新增写入方法 `set_resolution_scale()` / `set_window_size(w,h)` /
`set_fullscreen()` / `set_borderless()`，读取辅助 `available_scales()` /
`bounds()` / `presets()` / `preset_index()` / `scale_index()`，
应用入口 `apply_to_window(win: Window = null) -> bool`。

边界：宽高限制在 **960x600 ~ 3840x2400**，越界回落默认 1280x800。

### 15.2 预设

| 预设 | 倍率 | 说明 |
| --- | --- | --- |
| 1280x800 | 1.00x | 设计基准（默认） |
| 1600x1000 | 1.25x | |
| 1920x1200 | 1.50x | |
| 2560x1600 | 2.00x | 4K/2K 屏用；**不在档位表里**，下拉框显示「自定义」 |

> 注意 2560x1600 = 2.0 倍，而档位表只到 1.5。
> 所以 `set_window_size()` **不做倍率吸附**（否则界面会显示 1.5x 但窗口实际 2560 宽）。

### 15.3 `project.godot` 改了什么

`[display]` 段新增 `window/size/mode=0`、`window/size/resizable=true`、
`window/size/borderless=false`、`window/stretch/aspect="keep"`；
`[rendering]` 段显式关 `msaa_2d` / `screen_space_aa` 并设了清屏色。
**viewport 仍是 1280x800 + `canvas_items`**，没有改 ——
改窗口大小会自动等比缩放整个画面（这是正确行为，不是 bug）。
