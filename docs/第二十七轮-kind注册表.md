# 第二十七轮 · effect kind 巨型 match → 注册表

日期：2026-12-22 / 23　·　范围：`src/core/effect_rules.gd`（唯一改动的 core 文件）+ 新测试 `tests/kind_registry_test.gd`　·　未 commit

## 1. 结论

`_apply_one_effect()` 里约 543 行的 `match kind`（原 339–881 行）已拆成：

- **3 张注册表**（都在 `effect_rules.gd` 顶部）：全局表 17 项 + 逐目标表 31 项 = **48 项**（`EffectKinds.KINDS` 的 47 项 + 既有漂移项 `attach`）；外加 1 项可选前置判定 `verdict`。
- **48 个 handler**：`_apply_kind_<kind>(ctx: Dictionary)`，全部在 `effect_rules.gd` 内；handler 函数体由脚本从旧 match 分支机械搬运（仅去缩进、加 `ctx` 解包、`continue` → `return KIND_TARGET_CONTINUE`、`t = cand` 后补写 `ctx["t"]`），并用脚本逐行比对确认 **48/48 与原分支逐字一致、0 处差异**。
- **`_apply_one_effect(src, e, extra, caption)` 签名不变**，仍在 `effect_rules.gd`，Battle 上的同名委托不用动；`_apply_effect_on_targets` / `_dispatch_effects` / `_effect_targets` / `_dispatch_on_enter_front` / `_effect_damage` 均未改。
- 新增 kind 现在 = **写一个 `_apply_kind_<name>` handler + 在对应注册表加一行**（需要目标循环前判定才加 `KIND_TARGET_PRECHECKS` 一行）。

## 2. 前后行数

| 项 | 前 | 后 |
|---|---:|---:|
| `src/core/effect_rules.gd` 总行数 | 930 | 1354（+948 / −524，`git diff --numstat`） |
| `_apply_one_effect` 本体 | 543 行（339–881） | 40 行（415–454） |
| 注册表 const 区 | 0 | 74 行（339–412） |
| `_precheck_verdict` | 0（内联在 `_apply_one_effect` 里，11 行） | 17 行（457–473，逻辑原样） |
| per-kind handler | 0（内联 match 分支） | 48 个，约 820 行（480–1303，含原注释） |
| `_effect_damage` 起止 | 884–930 | 1308–1354（内容一字未改） |

行数上涨主要来自：每个 handler 的函数头 + 按需解包 `ctx` 的 2–8 行 `var x: T = ctx["x"]`，以及三张注册表本身；旧注释全部随分支搬进了对应 handler。

## 3. 设计

### 3.1 注册表形态（`src/core/effect_rules.gd:353-412`）

```gdscript
const KIND_TARGET_CONTINUE := 0   # 原分支里的 continue：跳过本目标的退场清理
const KIND_TARGET_DONE := 1       # 正常结束：执行退场清理（hp<=0 → on_destroyed + _remove_unit + 退场日志）

const KIND_GLOBAL_HANDLERS := {   # 17 项：目标解析之前调用一次，返回值就是 _apply_one_effect 的返回值
	"reduce_damage": "_apply_kind_reduce_damage",
	"deny_draw": "_apply_kind_deny_draw",
	... // 见 §4
}

const KIND_TARGET_HANDLERS := {   # 31 项：对 _effect_targets() 的每个存活目标调用一次
	"stat_mod": "_apply_kind_stat_mod",
	"damage": "_apply_kind_damage",
	...
	"attach": "_apply_kind_attach",
}

const KIND_TARGET_PRECHECKS := {  # 可选：目标循环前的前置判定；返回 false → 整条返回 false
	"verdict": "_precheck_verdict",
}
```

**为什么是两张表而不是一张 `KIND_HANDLERS`**：原 match 的 17 个分支在目标解析之前 `return bool`（不依赖目标），另外 31 个在 `for t in targets` 里逐目标执行、且用 `continue` 表达「跳过本目标退场清理」。两段的调用时机和返回值语义不同，拆成两张表后调度器不需要靠命名约定或额外字段判断阶段；「全量注册表」= `KIND_GLOBAL_HANDLERS ∪ KIND_TARGET_HANDLERS`（测试锁住它 == `EffectKinds.KINDS ∪ {"attach"}`、两表互斥、共 48 条）。加一个 kind 仍然只在一张表里加一行。

### 3.2 handler 签名与 ctx

```gdscript
# 全局段：返回原分支的 bool 返回值
func _apply_kind_<name>(ctx: Dictionary) -> bool

# 逐目标段：返回 KIND_TARGET_CONTINUE(0) / KIND_TARGET_DONE(1)
func _apply_kind_<name>(ctx: Dictionary) -> int

# 可选前置判定
func _precheck_verdict(ctx: Dictionary) -> bool
```

`ctx` 由 `_apply_one_effect` 的公共前导算好后**只建一次**（`effect_rules.gd:416-426`），字段与旧局部变量同名同类型：

| key | 类型 | 来源（与旧前导一致） |
|---|---|---|
| `src` | `Unit` | 入参 |
| `e` | `Dictionary` | 入参 |
| `extra` | `Dictionary` | 入参 |
| `who_name` | `String` | `caption if caption != "" else src.display_name` |
| `value` | `int` | `int(e.get("value", 0))` |
| `scope` | `String` | `str(e.get("scope", ""))` |
| `foe` | `String` | `b._opposite(src.owner)` |
| `who` | `String` | `"我方" if src.owner == "player" else "敌方"` |
| `t` | `Unit`（仅逐目标 handler 用） | 调度器在每个目标前写入当前 `t`；`verdict` 改判时把新目标写回 `ctx["t"]` |

每个 handler 开头按需解包（`var e: Dictionary = ctx["e"]` 等，只解包函数体里真正用到的名字），随后是**与旧分支逐字相同的函数体**。没有用成员变量保存当前目标 —— 特效伤害会派发 `on_damaged` 触发，可能递归回到同一个 `EffectRules` 实例，per-call 的 `ctx` 才不会被递归覆盖。

### 3.3 调度器（`_apply_one_effect`，`effect_rules.gd:415-454`）

```gdscript
func _apply_one_effect(src, e, extra, caption = "") -> bool:
	# ① 公共前导（与旧版完全相同）：kind / who_name / value / scope / foe / who → ctx
	# ② 全局段：查 KIND_GLOBAL_HANDLERS，命中即 return bool(call(handler, ctx))
	# ③ 目标解析：var targets := b._effect_targets(src, scope, extra); 空 → return false（与旧一致）
	# ④ 前置判定：查 KIND_TARGET_PRECHECKS，命中则 call；返回 false → return false
	# ⑤ for t in targets:
	#      if t == null or t.hp <= 0: continue
	#      if target_handler != "":
	#          ctx["t"] = t
	#          var rc: int = int(call(target_handler, ctx))
	#          t = ctx["t"]                  # verdict 改判后以写回的目标为准
	#          if rc == KIND_TARGET_CONTINUE: continue   # 等价旧分支的 continue
	#      # 退场清理（旧 876-880 行原样）：hp<=0 and not is_hq → _dispatch_effects(on_destroyed) + _remove_unit + 退场日志
	# ⑥ return true
```

语义要点（均与原实现对齐）：

- **未知 kind**：两张表都查不到 → `target_handler == ""` → 循环里不做事、只跑退场清理 → 有目标返回 true、无目标返回 false，与旧 `_: pass` 等价（测试 [10][11] 锁住）。
- **`continue`**：逐目标分支里的顶层 `continue` 改成 `return KIND_TARGET_CONTINUE`，调度器收到后 `continue` 跳过该目标的退场清理；内层 `for` 循环里的 `continue`（`chain` 的 `for other`、`verdict` 的 `for cand`）原样保留（脚本按缩进只替换顶层 continue）。
- **`verdict` 改判**：旧代码在 handler 里 `t = cand` 重绑循环变量，使后面的退场清理作用在真正被定罪的目标上。现在 handler 重绑本地 `t` 后补一行 `ctx["t"] = t`，调度器 `t = ctx["t"]` 取回再清理。测试 [13] 用「未立案 A 在 extra.target、已立案 B 只有 2 血」验证 B 被移除、A 保留 10 血。
- **`verdict` 前置判定**：原 515–532 行的「场上没有已立案敌方单位 → 打日志 + return false」移进 `_precheck_verdict(ctx)`，在 `targets.is_empty()` 判定之后、目标循环之前调用，调用时机、日志文案、返回 false 的语义都与旧版一致；表里只登记 `verdict` 一项，其它 kind 不受影响。
- **`also` 子效果**不走本层（`_apply_effect_on_targets` 仍逐个调 `_apply_one_effect`），本层未改动它。
- **kind 字面量位置**：`"<kind>": "_apply_kind_<kind>"` 全部写在 `effect_rules.gd` 的注册表里；`tests/effect_kinds_test.gd` [6] 与 `tools/order_audit.gd::_audit_kind_coverage` 扫的 core 源文本仍能找到全部 kind（含 `attach`，它只出现在 `also[]` 里，被 `order_audit` 的 also 扫描覆盖）。
- 未新增 `class_name`、未新增文件；没有把 handler 拆到 `effect_kind*.gd`：字面量必须留在 `effect_rules.gd`，而 handler 又要直接调 `b` 的私有方法，留同一脚本最直接。

### 3.4 新增一个 kind 的步骤

1. 写 `func _apply_kind_<name>(ctx: Dictionary) -> bool`（全局段）或 `-> int`（逐目标段，结束 `return KIND_TARGET_DONE`，跳过清理用 `return KIND_TARGET_CONTINUE`），按需在开头解包 `ctx` 字段。
2. 在 `KIND_GLOBAL_HANDLERS` 或 `KIND_TARGET_HANDLERS` 加一行 `"<name>": "_apply_kind_<name>",`。
3. 需要的话同步 `EffectKinds.KINDS`（契约清单）与数据；需要循环前判定才在 `KIND_TARGET_PRECHECKS` 加一行。

## 4. kind → handler 映射表

按 `EffectKinds.KINDS` 顺序（末尾是 `attach`）。全局段 17 个，逐目标段 31 个，合计 48 个。

| # | kind | 段 | handler |
|---:|---|---|---|
| 1 | `stat_mod` | 逐目标 | `_apply_kind_stat_mod` |
| 2 | `reduce_damage` | 全局 | `_apply_kind_reduce_damage` |
| 3 | `deny_draw` | 全局 | `_apply_kind_deny_draw` |
| 4 | `damage` | 逐目标 | `_apply_kind_damage` |
| 5 | `heal` | 逐目标 | `_apply_kind_heal` |
| 6 | `draw` | 全局 | `_apply_kind_draw` |
| 7 | `add_card` | 全局 | `_apply_kind_add_card` |
| 8 | `no_counter` | 全局 | `_apply_kind_no_counter` |
| 9 | `forbid_move` | 全局 | `_apply_kind_forbid_move` |
| 10 | `shield` | 逐目标 | `_apply_kind_shield` |
| 11 | `suppress` | 逐目标 | `_apply_kind_suppress` |
| 12 | `ramp` | 全局 | `_apply_kind_ramp` |
| 13 | `mill` | 全局 | `_apply_kind_mill` |
| 14 | `bounce` | 逐目标 | `_apply_kind_bounce` |
| 15 | `execute` | 逐目标 | `_apply_kind_execute` |
| 16 | `splash` | 逐目标 | `_apply_kind_splash` |
| 17 | `summon` | 全局 | `_apply_kind_summon` |
| 18 | `bulwark` | 逐目标 | `_apply_kind_bulwark` |
| 19 | `seal` | 逐目标 | `_apply_kind_seal` |
| 20 | `advocate` | 逐目标 | `_apply_kind_advocate` |
| 21 | `mark` | 逐目标 | `_apply_kind_mark` |
| 22 | `verdict` | 逐目标 + 前置判定 | `_apply_kind_verdict`（+ `_precheck_verdict`） |
| 23 | `sacrifice` | 逐目标 | `_apply_kind_sacrifice` |
| 24 | `reset_action` | 逐目标 | `_apply_kind_reset_action` |
| 25 | `smoke` | 逐目标 | `_apply_kind_smoke` |
| 26 | `insight` | 全局 | `_apply_kind_insight` |
| 27 | `akasha` | 全局 | `_apply_kind_akasha` |
| 28 | `tutor_high` | 全局 | `_apply_kind_tutor_high` |
| 29 | `resurrect` | 全局 | `_apply_kind_resurrect` |
| 30 | `recall` | 逐目标 | `_apply_kind_recall` |
| 31 | `swap_hand` | 全局 | `_apply_kind_swap_hand` |
| 32 | `tutor_type` | 全局 | `_apply_kind_tutor_type` |
| 33 | `nightsoul` | 逐目标 | `_apply_kind_nightsoul` |
| 34 | `equip` | 全局 | `_apply_kind_equip` |
| 35 | `intel_pick` | 全局 | `_apply_kind_intel_pick` |
| 36 | `taunt` | 逐目标 | `_apply_kind_taunt` |
| 37 | `drain` | 逐目标 | `_apply_kind_drain` |
| 38 | `element_shift` | 逐目标 | `_apply_kind_element_shift` |
| 39 | `aura_drain` | 逐目标 | `_apply_kind_aura_drain` |
| 40 | `chain` | 逐目标 | `_apply_kind_chain` |
| 41 | `mirror` | 逐目标 | `_apply_kind_mirror` |
| 42 | `steal_buff` | 逐目标 | `_apply_kind_steal_buff` |
| 43 | `purge` | 逐目标 | `_apply_kind_purge` |
| 44 | `siphon` | 逐目标 | `_apply_kind_siphon` |
| 45 | `reflect` | 逐目标 | `_apply_kind_reflect` |
| 46 | `push_back` | 逐目标 | `_apply_kind_push_back` |
| 47 | `blood_pact` | 逐目标 | `_apply_kind_blood_pact` |
| 48 | `attach`（KINDS 外既有漂移） | 逐目标 | `_apply_kind_attach` |

## 5. 等价性核对

- 用一次性脚本（放在 `%TEMP%`，未进仓库）把 `git show HEAD:src/core/effect_rules.gd` 的 17 个全局分支 / 31 个逐目标分支与 48 个新 handler 函数体逐行比对：全局分支去 2 层缩进、逐目标分支去 3 层缩进并施加 §3.3 的三处机械替换后，**48/48 完全一致，0 mismatch**；新调度器里不存在残留 `match kind`。
- 所有数值、条件、顺序、日志格式串、注释（含历史 bug 修复说明）原样保留；只改控制流的外壳。

## 6. 验证结果（全部在 `C:/Users/LD/Desktop/资料/whk/test/M4-preview` 直接调 Godot 4.7.2 headless，未跑 run_tests.bat / preflight.ps1）

| 验证 | 结果 |
|---|---|
| `--check-only -s res://src/core/effect_rules.gd` | 无报错、无警告输出 |
| `tests/effect_test.gd` | **40/40 PASS**（CHECKS=40 FAILS=0 EXPECTED=40） |
| `tests/effect_kinds_test.gd` | **15/15 PASS**（含 [4] 1385 条数据 kind 全在 KINDS、[6] 47 种 kind 的 `"<kind>":` 字面量扫描缺 0） |
| `tests/kind_registry_test.gd`（新，19 项） | **19/19 PASS**（见下） |
| 全量 `tests/*_test.gd` 循环（2026-12-23 00:04 快照） | **51/51 PASS**（48 份原有 + 本轮的 kind_registry_test + 并发其他智能体新增的 `battle_view_test.gd` / `payoff_txn_test.gd`） |
| `tools/order_audit.gd` | **3250 项，失败 0，PASS**（CHECKS=3250 FAILS=0；含 kind 分支覆盖，含 `also[]` 里的 `attach`） |
| `tools/effect_dispatch_check.gd` | **7/7 PASS**（CHECKS=7 FAILS=0 EXPECTED=7） |
| `tools/validate_data.gd` | **0 错误 0 警告，PASS** |

新测试 `tests/kind_registry_test.gd`（`extends "res://tests/lib/test_base.gd"`，`EXPECTED_CHECKS := 19`，末尾 `_finish()`）覆盖：

1. 注册表覆盖 `EffectKinds.KINDS` 全部 47 种（缺 0）；
2. 注册表相对 KINDS 只多出 `attach`；
3. 全局表 / 逐目标表互斥；
4. 合计 48 条 = 47 + 1（g=17，t=31）；
5. 每个注册项都等于 `_apply_kind_<kind>`，`has_method` 为真，且源码里有对应签名（全局 `(ctx: Dictionary) -> bool:` / 逐目标 `-> int:`）；
6. `KIND_TARGET_PRECHECKS` 只引用逐目标 kind、方法存在、签名 `-> bool`，且含 `verdict`；
7. 48 个 kind 的 `"<kind>":` 字面量全在 `effect_rules.gd` 源文本里；
8. 行为冒烟 12 项（经 Battle 委托 `b._apply_one_effect` 走真实路径）：
   - 全局：`ramp` 返回 true / 能量 0→2 / 战报正确；`draw` 返回 true / 手牌 0→2 / 战报正确；`add_card` 找不到原型 → false；
   - 逐目标：`damage`（hp 5→3）、`shield`（护盾 0→4）、`attach`（附着 1 槽）；
   - `bounce` 对总部 → `KIND_TARGET_CONTINUE` 语义：返回 true、总部仍在棋盘、战报「对总部无效」；
   - `execute` 击杀 → `KIND_TARGET_DONE` 后仍做退场清理：hp≤0、从 `units_on_board` 移除、末行战报「退场」；
   - 未知 kind：有目标 → true 且目标 hp 不变；无目标 → false；
   - `verdict` 前置判定：无已立案敌人 → false + 专属战报；
   - `verdict` 改判 + `ctx["t"]` 写回：extra.target 为未立案 A，改打已立案 B（2 血）→ B 被定罪并退场移除、A 保持 10 血。

## 7. 未做 / 留给后续（附理由）

1. **`attach` 不在 `EffectKinds.KINDS` 的既有漂移未修**：`data/tables/effects.json` 的 `also[]` 里有 100 处 `"attach"`，`match` 也有 `"attach"` 分支，但 `KINDS` 的 47 项没列它（`effect_kinds_test [4]` 只校验主效果 kind，所以一直没红）。本轮允许写范围不含 `src/core/effect_kinds.gd`，所以注册表照实登记 `attach`（不登记的话 `also[]` 的纯附着会静默失效），新测试锁「注册表 = KINDS ∪ {attach}」。**建议下一轮把 `"attach"` 补进 `KINDS`（并复核 `effect_kinds_test [6]` 仍绿）**，届时把 `kind_registry_test` 里 `extra == ["attach"]` 的断言收紧为「与 KINDS 完全相等」即可。
2. **`src/core/effect_kinds.gd:13` 的注释过时**：仍写着「`battle.gd _apply_one_effect` 加对应的 match 分支」，实际现在是 `effect_rules.gd` 的注册表；该文件不在本轮可写范围，未改。
3. **`_dispatch_on_enter_front`（`effect_rules.gd:314-336`）里的小 `match` 保留**：它是 `on_enter_front` 触发时机的特例（只认 `deny_draw` / `damage` 两种），不属于 `_apply_one_effect` 的 kind 分派，且改动会牵动行为；未纳入本轮。
4. **未把 handler 拆去新文件**：`tests/effect_kinds_test.gd [6]` 只扫 core 源文本（battle.gd + `*_rules.gd`），字面量必须留在 `effect_rules.gd`；handler 直接访问 `b` 的私有方法/字段，留在同类里最省心。故本轮没有新建 `effect_kind*.gd` / `effect_handlers*.gd`。
5. **性能未专门基准**：每次结算多分配一个 `ctx` Dictionary、每次分派走一次 `Object.call`；`order_audit` 3250 项、全量 51 份测试耗时未见异常，但没有做微基准对比，如果后续有性能诉求可把 ctx 换成轻量内部类或内联参数。
6. 未 commit / 未 push（按要求）。工作区里 `battle.gd` 的 `_draw_into` 段、`tests/draw_charge_test.gd` 及其他并发智能体的改动均未触碰。
