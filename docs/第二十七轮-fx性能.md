# 第二十七轮 · fx 层性能：先量化，再合并 Tween

范围：`src/ui/fx_base.gd`、`fx_deploy.gd`、`fx_attack.gd`、`fx_effects.gd`、`fx_order.gd`（`fx_layer.gd` 未改）；`tools/fx_perf_matrix.gd`、`tools/fx_trace_check.gd` 为本轮新增，`tools/fx_perf_probe.gd` 只修了 `EXPECTED_CHECKS`。未 commit。

## 1. 结论摘要

- **真正的热点不是 `_process` / `_draw`，而是 Tween 对象爆炸。** 改前 fx 六个文件静态扫描无 `_process`、`_physics_process`、`_draw`、`queue_redraw`、`call_deferred`；`fx_layer.gd` 只是 29 个 delegate。一次 `order_fx("snezhnaya:carpet_bomb")` 会创建 ~199 个 Tween，`blizzard` ~72～119 个；65 个用例累计 **2433 个 Tween 对象、并发峰值合计 2156**。
- **优化：同一帧发起、纯并行的补间共用一条 `Tween`。** `create_tween()` 可执行调用 **160 处 → 3 处**（`_batch()` 工厂 + 攻击签名炸弹 / 璃月方块两个 holder 顺序链）；剩余代码全走按帧共享的并行时间线。65 个用例实测 **Tween 总数 2433 → 179（-92.6%）**，**Tween 并发峰值合计 2156 → 177（-91.8%）**；**发射节点数 emit_total 2355 → 2355（0 变化）**，节点峰值合计 2767 → 2763（仅 4 个用例在同一帧内的瞬时重叠峰有 ±1～5 变化，见 §5.3）。
- **墙钟收益（同机交错 A/B，3 轮）：** 同步创建耗时中位合计 129.59 → 114.05 ms（**-12.0%**；三轮 -9.4% / -12.0% / -22.3%）；逐帧净 work 中位合计 888.3 → 832.3 ms（**-6.3%**；三轮 -11.3% / -6.3% / -5.6%）。独立初测：171.10 → 153.88 ms（-10.1%）、1245.8 → 1108.2 ms（-11.0%）。收益小于 Tween 数降幅，因为 Tween *对象*少了，但推进的 property 数（视觉动画本身）基本不变，且渲染/节点绘制成本未动。本机并发负载很重，绝对毫秒波动大、不可逐项比较，见 §5。
- **行为等价：** `tests/ui_fx_test.gd` **CHECKS=12 FAILS=0**；`fx_smoke` **7/0**；`fx_leak_check` **124/0**；`fx_enhanced_check` **37/0**（该文件被并行的 tools 清理智能体从工作区删除，改后以 `git show HEAD:tools/fx_enhanced_check.gd` 临时复原运行后删除）；最终工作区全部 `tests/*_test.gd` **51/51 PASS**（并发新增了 3 份测试）。
- **严格逐帧轨迹：** 新增 `fx_trace_check.gd`，`--fixed-fps 61` 下 **56/56 用例所有采样点逐字节一致**（每个节点 modulate/位置/旋转/缩放/尺寸/StyleBox/Line2D 点/Polygon/文字/粒子参数全序列化 SHA-256）。`--fixed-fps 60` 下 56 个用例的收尾帧数、emit 全一致，但 29 个用例在整数帧边界上延迟回调早一 tick（详见 §6.2；61fps 已证明连续时间线/时长/视觉属性等价）。

## 2. 测量方法

Godot 4.7.2 stable（`Godot_v4.7.2-stable_win64_console.exe`），仓库 `M4-preview`，HEAD `87c028c`。不要与本机其他智能体的并发改动混淆：本报告只对 fx 文件负责。

1. **静态审计：** `grep create_tween|_process|_draw|queue_redraw|call_deferred|StyleBoxFlat.new`。改前 fx 六文件 `create_tween` 160 处；无每帧轮询/重绘/延迟队列；`StyleBoxFlat.new` 共 17 处直接 new（另有 `_disc/_pill/_ring/_ring_slow/_ring_panel/_flash` 等工具内部 new）。已有缓存：`_particle_tex_cache`（3 张粒子贴图，`warm_up` 后稳定）、`_glow_mat/_glow_tex`、`_nation_of`；无 Tween 泄漏（改前 `fx_leak_check` 124/0）。**故未盲改 `_process` / `queue_redraw`（不存在），也没把优化写成“砍节点”。**
2. **`tools/fx_perf_matrix.gd`（新增，headless `--fixed-fps 60`）：** 每个用例新建一层 `fx_layer` → `warm_up` → 等稳定 → 调一次演出；记录：
   - `sync_ms`：调用本身耗时的中位数（9 个同步批次），反映建节点/建 Tween/同步脚本开销；
   - `nodes` / `children`：演出期间全部子孙节点峰值 / 直接子节点峰值；
   - `tweens`：从 `SceneTree.get_processed_tweens()` 观察到的新 Tween 对象总数；`tw_peak`：同时存活峰值；
   - `frames`：从调用到节点=0 且连续 6 帧无残留 Tween 的帧数；`frame_mean/p95/max`、`work_ms`：活跃帧的 `process_frame` 墙钟减空场 idle 中位的合计/均值。
   覆盖 65 个用例：21 个基础/表现力用例 + 7 种 attack_style + 6 个 attack_style 带角色签名 + 4 个 attack_signature + 8 个 deploy_nation（7 国+默认） + 8 个 element_burst + 11 个 order_fx（6 种招牌 + unknown + 国×卡组合）。
3. **`tools/fx_trace_check.gd`（新增，headless `--fixed-fps 61` / `60`）：** 每用例固定 `seed(20260101)`，新建层 → warm_up → 等 30 帧 → 调用；调用前和每推进一帧各做一次完整视觉快照并 SHA-256（属性范围见 `_collect()`）；`label` 文本/字号/描边、`CPUParticles2D` 全部参数、Panel 的 StyleBoxFlat bg/border/width/corner、Line2D 点与宽度颜色、Polygon2D 颜色与顶点等全部入哈希。改前基线分别存 61fps 与 60fps 轨迹；改后同参数重跑逐项比 `frame_hashes`。61fps 用于证明“连续时间线上每帧取值完全一致”（刻意避开 60fps 的整数 tick 浮点边界；见 §6.2）。
4. **同机交错 A/B（用于墙钟耗时）：** 用 `git archive HEAD` 把基线 HEAD 导出到系统临时目录（不写仓库），只拷入同一个 `fx_perf_matrix.gd`，以本机 `.godot` 的只读 junction 复用缓存；然后 base→after→base→after→base→after 交错跑 3 轮，每轮单独存日志。这样两版共享同一负载环境，避免“改前在闲时、改后在忙时”。A/B 使用 `docs/_fxperf_ab_{base,after}_{1..3}.log`（交付前已清理临时日志，数字固化在 §5）。
5. **既有渲染探针 `tools/fx_perf_probe.gd`（非 headless，真渲染）与 `tools/perf_check.gd`（headless）：** 改前/改后各跑。注意渲染探针受共享机器实时调度影响极大，见 §5.4。
6. **静态/动态基线原始日志：** 改前 `fx_perf_matrix.gd` 第一版输出（65 例 `sync_ms` 171.098 / `work_ms` 1245.807 / `emit_total` 2355 / `tweens_total` 2433）与改后第一轮（153.884 / 1108.209 / 2355 / 179）一并保留在报告中作参考；主表使用交错 A/B 的 3 轮中位。

## 3. 基线热点（为什么动 Tween）

- 改前每个 `_ring`、`_disc`、`_flash`、每颗粒子条、每个雨丝/雪片、每条飘字、每个格子的爆点都各自 `create_tween()`；同一帧发起的它们起点完全相同，却被 SceneTree 当作 N 个独立 Tween 分别加入、排序、每帧逐个推进、最后注销。`order_fx` 11 个用例占 1058/2433 个 Tween；`deploy_nation` 8 个占 255；`attack_style` 7 个占 264；`attack_style_sig` 6 个占 274。
- 最重：`order_fx/snezhnaya:carpet_bomb` 199 个 Tween（183 节点）；`liyue:carpet_bomb` 177（146 节点）；`snezhnaya:blizzard` 119；`liyue:blizzard` 97；`carpet_bomb` 152（97 节点，峰值 82）；`blizzard` 72；`tide` 92；`storm` 61（基线日志）。
- 已有 `StyleBoxFlat.new` 的 17 处属于“每次少量固定构造”，而 Tween 是 O(粒子数/线条数/节点数) 的爆炸量；先解决量级最大的。
- 改前 `_process/_draw/queue_redraw/call_deferred` 均不存在；`fx_layer.gd` 是纯 delegate。**所以没有“每帧无谓重绘”可关，也没有常驻 `_process` 可降频；不能编造该方向的收益。**

## 4. 优化内容与理由、风险

### 4.1 `fx_base.gd`：按帧共享并行 Tween `_batch()`

```gdscript
var _batch_tw: Tween = null
var _batch_frame: int = -1
func _batch() -> Tween:
    var fr := Engine.get_process_frames()
    if _batch_tw == null or _batch_frame != fr or not _batch_tw.is_valid() \
            or _batch_tw.get_total_elapsed_time() > 0.0:
        _batch_tw = create_tween()
        _batch_tw.set_parallel(true)
        _batch_frame = fr
    return _batch_tw
```

- **原理：** 同一帧创建、尚未被推进（`get_total_elapsed_time()==0`）的纯并行补间，共用一条 `set_parallel(true)` 的 Tween；每个补间保留自己的目标、时长、`.set_delay()`、`.set_trans()/.set_ease()`。之后在 Tween 回调里才发起的“下一拍”会因帧号/elapsed 条件拿到一条新 Tween，起始帧与旧实现相同。
- **语义保真：** 旧代码大量用 `tween_interval(d)` 后再 `set_parallel(true)` / `parallel()`。实测 Godot 会把 interval 与后续属性并入同一并行组，`delay` 不推迟属性起跑；因此转换时**不照字面加 delay**，而是把属性放在 0 起点、按旧并行组的**最大结束时间**写 `free`/下一拍回调（例如 `_overlay_tide` 水墙结束 = `max(.52, .34+.26)=.60s`，不是 .52；`skill` 三根光柱按旧 `chain()` 语义是 glow→beam→core 各 0.40s 接力，共 1.20s；`combo` 星环组末 = `max(.22, .56, .16+.36)=.56s`）。所有转换都附了“旧组时长/旧顺序”的注释，避免后续误读。
- **不新增 class_name，不改节点命名/类型/创建顺序/颜色/时长常量。** 所有 `_bar/_disc/_ring/_stroke/_poly/...` 仍创建同样节点同样名字；`emit_count` 语义未动。
- **风险与对策：** ①共享 Tween 任一子补间不能假设独占整条 Tween——我们只往里加同一帧的纯并行补间，顺序链一律用绝对 `delay`；②`_batch_tw` 可能在 `clear_all_fx()` 后失效——`is_valid()` 检查 + Godot 自动丢弃失效对象，测试/泄漏检查验证清场仍归零；③多帧回调时同一帧的多个回调顺序：按代码插入顺序执行，与旧“多个 Tween 同帧按创建顺序处理”一致（视觉轨迹 61fps 56/56 逐字节一致验证）；④浮点边界：绝对 `delay` 与旧逐步累加在 60fps 精确 tick 边界会有 1 tick 浮点差，见 §6.2；⑤总 Tween 对象少了，但 property 数不变，故 sync 创建收益 > 每帧 work 收益；没有“砍功能换数字”。

### 4.2 逐文件转换范围

- **`fx_base.gd`：** `_free_after`、`_fade_out`、`_float_text`、`_ring`、`_ring_slow`、`_ring_panel`、`_rays`、`_flash`（halo/f/hot 三条进度共用一条 batch，各自保留 delay/life/不同 ease）。`_ring_slow` 保留旧“life>delay 时 delay 不推迟属性、只影响 free 上界”的行为。
- **`fx_attack.gd`：** 全部 52 处逐节点/逐段 Tween 转为共享时间线（包括各 style 的轨迹、箭头/魔法/爪击命中回调、元素爆发、签名特效）；仅 `_sig_bomb` 的 holder 自身顺序链保留 `create_tween()`（它是单节点顺序动画，本来就 1 条）。
- **`fx_deploy.gd`：** 七国部署的环/弧/棱块/藤蔓/水波/火舌/冰晶等全部并入共享时间线；仅璃月方块 holder 的顺序链保留 `create_tween()`。所有旧 `interval+set_parallel` 组合按并行组原语义处理。
- **`fx_effects.gd`：** banner 及 sweep、stat_change、heal、shield/shield_break、attack after/hit、card_fly（含 ghost/落点）、card_drop、move_trail、reaction、death、attach、skill、combo、hq_hit、card_draw、element_burst、damage_preview；现文件 `create_tween` 0 处。
- **`fx_order.gd`：** `_overlay_*` 六种招牌（carpet_bomb 15 格、meteor、storm 46 雨丝、tide 水墙+9 浪花、quake 主裂/岩板/次级裂、blizzard 60 雪片）与七国大指令、`_bomb_impact`、`_meteor_impact`、`_order_storm/tide/quake/blizzard/generic_big` 全部转换；现文件 0 处。
- **清理说明：** 修改的 5 个 fx 文件共 +529 / -603 行（多出来的行主要是每个时间线旁保留“旧组末/旧链顺序”的注释，便于审查与防回归）。

### 4.3 边界保真微调（不新增/删除 Tween）

测试发现两处旧链式组恰好落在 60fps 整数帧边界（`card_fly` 的落点/释放 0.300s=18 帧；`skill` 最后一根光柱 1.20s=72 帧），共享 Tween 的精确 `.30/.1.20` 会比旧浮点累加早一 tick。对 `card_fly` 的两个回调、`skill` 最后一根光柱的**释放回调**加 `0.0005s` 的边界余量；`skill` 的**属性插值 delay 不加**（加了会让最后一根光柱晚 0.0005s、4 位小数出现 0.8px 滞后，已实测并改回）。这样 60/61fps 下两层收尾帧数均与基线一致（`card_fly` 64、`skill` 80）。61fps 全量轨迹 56/56 一致；60fps 边界差见 §6.2。

### 4.4 工具修改

- 新增 `tools/fx_perf_matrix.gd`（可复现每类节点/Tween/帧耗时/收尾帧；支持 `--fixed-fps 60`）。
- 新增 `tools/fx_trace_check.gd`（确定性视觉轨迹；可 `--fixed-fps 61` 做严格等价、`--detail --only=...` 取证）。
- `tools/fx_perf_probe.gd`：`EXPECTED_CHECKS` 10 → 12。该文件一直有 12 个 `_ok()`（[0]…[10] 加 [2b]），旧 `EXPECTED=10` 会在 `CHECKS=12` 时自相矛盾；未改任何阈值/断言/采集逻辑。
- `tools/perf_check.gd` 未改；`tools/fx_perf_probe.gd` 之外既有工具未动。

## 5. 改前/改后数字

### 5.1 总体（同机交错 A/B；`fx_perf_matrix.gd --fixed-fps 60`）

| 轮次 | 基线 sync_ms | 改后 sync_ms | sync Δ | 基线 work_ms | 改后 work_ms | work Δ |
|---|---:|---:|---:|---:|---:|---:|
| 1（base→after） | 93.020 | 84.309 | -9.4% | 675.550 | 599.258 | -11.3% |
| 2 | 129.587 | 114.049 | -12.0% | 888.291 | 832.276 | -6.3% |
| 3 | 254.428 | 197.803 | -22.3% | 1612.811 | 1522.135 | -5.6% |
| **3 轮中位** | **129.587** | **114.049** | **-12.0%** | **888.291** | **832.276** | **-6.3%** |
| **3 轮求和** | 477.035 | 396.161 | **-17.0%** | 3176.652 | 2953.669 | **-7.0%** |

- 独立初测（workspace 单次改前原始日志 vs 改后第 1 次）：sync **171.098 → 153.884 ms（-10.1%）**；work **1245.807 → 1108.209 ms（-11.0%）**；emit_total **2355→2355**；tweens_total **2433→179**。与交错 A/B 方向一致。
- 机器负载很重：同一份改后代码在后续单跑出现 283.148 / 1951.834 的总量（机器同时有别的智能体在跑测试/编译）。因此**只把交错 A/B 三轮作为主证据，绝对毫秒不与单跑混比**。
- 本表 A/B 三轮在最后 3 处“边界余量/星空环释放 .52→.56”微调之前采集；这些调整只改 3 个 delay 数值，不增删 Tween/节点。最终代码重跑矩阵结构性计数仍为 **emit_total=2355、tweens_total=179**。

### 5.2 按类（计数为确定性值；“耗时”为每类 3 轮合计的中位数）

| 类别 | 用例数 | 节点峰值合计 前→后 | Tween 总数 前→后 | Tween 并发峰合计 前→后 | 同步耗时 ms（中位）前→后（Δ） | frame work ms（中位）前→后（Δ） |
|---|---:|---:|---:|---:|---:|---:|
| damage | 1 | 20 → 20 | 14 → 1 | 14 → 1 | 10.57 → 7.53（-28.7%） | 4.5 → 8.2（+81.7%） |
| heal | 1 | 15 → 15 | 15 → 1 | 15 → 1 | 1.11 → 1.90（+71.5%） | 10.1 → 6.1（-40.0%） |
| shield | 1 | 15 → 15 | 11 → 1 | 11 → 1 | 1.03 → 1.16（+12.6%） | 9.9 → 6.8（-31.3%） |
| shield_break | 1 | 36 → 36 | 27 → 1 | 27 → 1 | 1.99 → 2.89（+45.3%） | 13.6 → 8.5（-37.3%） |
| attack | 1 | 49 → 49 | 40 → 2 | 40 → 2 | 1.61 → 0.62（-61.7%） | 11.0 → 9.3（-15.9%） |
| attack_signature | 5 | 154 → 154 | 110 → 10 | 108 → 8 | 7.41 → 4.21（-43.1%） | 42.7 → 31.8（-25.3%） |
| element_burst | 8 | 120 → 120 | 120 → 8 | 120 → 8 | 7.03 → 4.76（-32.2%） | 41.8 → 34.8（-16.6%） |
| deploy_nation | 8 | 335 → 335 | 255 → 28 | 242 → 28 | 19.41 → 16.97（-12.6%） | 71.7 → 61.4（-14.5%） |
| death | 1 | 32 → 32 | 24 → 1 | 24 → 1 | 2.25 → 1.51（-32.7%） | 8.2 → 11.1（+35.7%） |
| combo | 1 | 26 → 26 | 16 → 1 | 16 → 1 | 0.72 → 0.84（+16.5%） | 6.0 → 7.6（+25.1%） |
| hq_hit | 1 | 16 → 16 | 12 → 1 | 12 → 1 | 0.99 → 0.76（-22.6%） | 4.4 → 5.3（+18.6%） |
| card_draw | 1 | 15 → 15 | 20 → 2 | 16 → 2 | 0.70 → 0.82（+18.6%） | 8.4 → 7.4（-11.6%） |
| card_fly | 1 | 27 → 27 | 30 → 2 | 27 → 2 | 0.70 → 1.01（+43.8%） | 12.9 → 10.8（-16.7%） |
| card_drop | 1 | 11 → 11 | 8 → 2 | 8 → 2 | 0.38 → 0.63（+65.8%） | 8.2 → 5.3（-35.5%） |
| move_trail | 1 | 29 → 29 | 30 → 2 | 30 → 2 | 0.58 → 0.96（+66.8%） | 10.6 → 11.7（+10.3%） |
| reaction | 1 | 29 → 29 | 19 → 1 | 19 → 1 | 2.02 → 3.26（+61.7%） | 7.4 → 8.6（+15.0%） |
| attach | 1 | 16 → 16 | 14 → 1 | 14 → 1 | 1.22 → 0.82（-33.3%） | 5.9 → 15.0（+154.6%） |
| skill | 1 | 15 → 15 | 17 → 2 | 16 → 2 | 0.67 → 0.89（+32.3%） | 12.4 → 8.6（-30.7%） |
| special_damage | 1 | 40 → 40 | 22 → 1 | 22 → 1 | 2.04 → 2.19（+7.4%） | 13.2 → 11.5（-12.6%） |
| stat_change | 1 | 16 → 16 | 16 → 1 | 16 → 1 | 1.76 → 2.70（+53.8%） | 8.4 → 8.3（-0.5%） |
| banner | 1 | 12 → 12 | 8 → 2 | 8 → 2 | 2.44 → 0.46（-81.4%） | 2.4 → 1.1（-55.9%） |
| attack_style | 7 | 344 → 344 | 264 → 17 | 258 → 17 | 8.08 → 5.69（-29.5%） | 88.3 → 94.1（+6.6%） |
| attack_style_sig | 6 | 346 → 346 | 274 → 12 | 274 → 12 | 8.08 → 10.03（+24.1%） | 69.2 → 55.2（-20.3%） |
| order_fx | 11 | 1035 → 1031 | 1058 → 76 | 810 → 76 | 48.50 → 39.48（-18.6%） | 439.1 → 397.8（-9.4%） |
| damage_preview | 1 | 2 → 2 | 1 → 1 | 1 → 1 | 1.03 → 1.10（+7.5%） | 4.4 → 8.8（+102.9%） |
| banner_long | 1 | 12 → 12 | 8 → 2 | 8 → 2 | 0.55 → 1.31（+138.5%） | 3.5 → 4.5（+27.1%） |

说明：`n=1` 的类（damage/heal/.../banner_long）单次只有零点几到十几毫秒，墙钟波动常达 ±50% 以上（表中正负号翻转即噪声，不足以判优劣）；**整体、`attack_signature`、`element_burst`、`deploy_nation`、`order_fx` 以及 `tweens`/`tw_peak`/`emit` 的确定性计数才是可靠结论**。`attack_style` 的 work_ms 中位 +6.6% 与 `attack_style_sig` 的 -20.3% 是同一组噪声的两面：对照组中 attack_style 计时噪声大，不宣称“每一类都更快”，只宣称整体 3 轮一致下降 + Tween 对象数大幅下降。`order_fx`（最重的一族，11 用例）sync -18.6%、work -9.4%，是主要收益来源之一；`deploy_nation` sync -12.6%、work -14.5%；`element_burst` sync -32.2%、work -16.6%；`attack_signature` sync -43.1%、work -25.3%。

### 5.3 结构计数（确定性，65 例）

| 指标 | 改前 | 改后 | 变化 |
|---|---:|---:|---:|
| `tweens_total`（65 例 Tween 对象总数） | 2433 | 179 | **-92.6%** |
| `tw_peak` 合计（并发 Tween 峰值逐例求和） | 2156 | 177 | **-91.8%** |
| `emit_total`（`_host` 发射计数，65 例合计） | 2355 | 2355 | 0 |
| `nodes` 合计（节点峰值逐例求和） | 2767 | 2763 | -4（-0.14%） |
| `children` 合计 | 1926 | 1920 | -6 |

- 节点峰值仅 4 个用例差 ±：`order_fx/carpet_bomb` 97→98、`order_fx/tide` 62→57（children 57→52）、`order_fx/liyue:carpet_bomb` 146→145（children 78→77）、`order_fx/snezhnaya:carpet_bomb` 183→184。原因是旧实现多个独立 Tween 同帧回调/释放顺序与新共享 Tween 的 callback 顺序在同一帧内瞬时重叠不同（峰值按帧累计）；`fx_trace_check` 61fps 逐节点帧哈希证明实际节点集合/视觉属性逐帧完全一致。没有新增/删除任何演出节点类型或数量。
- 收尾帧数（`frames`）：64/65 例相同；`order_fx/blizzard` 在改后各次运行于 63/64 间跳（基线四次均为 64），属同一 tick 边界抖动；总时长没有系统变化（`skill` 80、`card_fly` 64 已对齐，见 §4.3）。

### 5.4 既有渲染探针 `fx_perf_probe.gd`（非 headless，真渲染）

| 运行 | 空场 idle 帧 ms | 冷 attack_style ms | 热 attack_style 中位 ms | 8 连打峰值节点 | 8 连打 p50 / p95 / max ms | 单次收尾帧 | 地毯爆炸同步 ms / 节点 | CHECKS / FAILS |
|---|---:|---:|---:|---:|---|---:|---:|---:|
| 基线（改前） | 23.88（FAIL [1] <20） | 4.42（首帧子节点 18） | 3.38 | 65 | 17.2 / 33.3 / 34.6 | 30 | 2.38 / 17 | 12 / 1（EXPECTED=10） |
| 改后 A（空闲窗口） | 19.80 | 3.31（27） | 3.70 | 69 | 17.1 / 33.4 / 39.7 | 34 | 2.10 / 17 | 12 / 0（EXPECTED=12） |
| 改后 B（最终代码，通过的一次） | 16.56 | 4.03（27） | 2.52 | 61 | 17.4 / 33.4 / 42.2 | 26 | 2.44 / 17 | 12 / 0 |
| 改后 C（同一最终代码，高负载窗口） | 23.17（FAIL [1]） | 2.72（27） | 2.11 | 51 | 32.0 / 34.1 / 34.6（FAIL [6] p50<20） | — | 1.72 / 17 | 12 / 2 |

结论：渲染探针的 idle/帧耗时/p50 在共享机器上**不稳定**（基线自己也 fail idle [1]；同样代码一轮 0 fail、一轮 2 fail），不能用来声称 fx 变快或变慢；可重复的只有“同步调用在几毫秒量级、节点归零、残留 0、地毯爆炸 ~17 节点”这些不变量。探针里的首帧子节点 18→27 是真实渲染首帧 delta 跨过不同延迟回调的采样差异（61fps 轨迹逐帧一致可证非节点变化）。硬性回归门禁见 §6.1，均通过。

### 5.5 `tools/perf_check.gd`（headless；6 项）

改前：`PERF frames=200 ai_steps=21 avg_ms=7.516 fps=133.1 refresh_per_frame=0.1200 refresh_per_step=1.19 snapshot_per_step=3.29 snapshot_us=4568.0 snapshot_objs=49`；`CHECKS=6 FAILS=0 EXPECTED=6` PASS。

改后：`PERF frames=200 ai_steps=21 avg_ms=7.445 fps=134.3 refresh_per_frame=0.1200 refresh_per_step=1.19 snapshot_per_step=3.29 snapshot_us=1477.0 snapshot_objs=49`；`CHECKS=6 FAILS=0 EXPECTED=6` PASS。

说明：`perf_check` 主要量战斗/AI 步进，不是纯 fx 探针；`refresh_per_frame/step`、`snapshot_per_step/objs` 未变。`snapshot_us` 4568→1477 的下降**不应归因于 fx 优化**（同窗口 `src/core` 等有别的智能体并发改动 / 快照测量本身波动）；fx 的独立证据是 §5.1–5.3 的矩阵与轨迹。`perf_check` 改前改后均 PASS。

## 6. 等价性与回归验证

### 6.1 硬性检查（最终代码）

| 检查 | 结果 |
|---|---|
| `tests/ui_fx_test.gd` | `CHECKS=12 FAILS=0 EXPECTED=12 PASS` |
| `tools/fx_smoke.gd` | `CHECKS=7 FAILS=0 EXPECTED=7 PASS` |
| `tools/fx_leak_check.gd` | `CHECKS=124 FAILS=0 EXPECTED=124 PASS` |
| `tools/fx_enhanced_check.gd` | `CHECKS=37 FAILS=0 EXPECTED=37 PASS`（该文件于本轮期间被 tools 清理并发删除；基线删前实跑 37/0，改后以 `git show HEAD:tools/fx_enhanced_check.gd` 生成临时副本 `tools/_fxperf_tmp_fx_enhanced_check.gd` 跑完即删） |
| `tests/*_test.gd` 全量 | **51 / 51 PASS**（最终一次全量；并发同事新增了 battle_view/draw_charge/kind_registry/payoff_txn 等，基线时工作区 48 份；全绿） |
| `perf_check.gd` | 6/0 PASS（见 §5.5） |

未运行 `run_tests.bat` / `preflight.ps1`（按任务约定）。其他智能体并发改了 `src/core`、`src/ui/battle_*.gd/hud_panels`、tools 清理等；它们不在我的改动范围内，全量测试在其最终状态下通过。

### 6.2 逐帧视觉轨迹（`fx_trace_check.gd`，56 用例）

- **`--fixed-fps 61`：56/56 完全一致。** 对每个用例比较 `frame_hashes` 数组逐元素字符串、`frames`、`emit`、`final_nodes`：0 差异。由于 1/61 不是大多数 0.05/0.10/0.30 时长的整数倍，采样点落在时间线内部而非精确 tick 边界，这证明连续时间线上每一层的起播时间、插值公式、透明度/缩放/旋转/位置、节点存活区间与颜色都未改变。**这是“视觉/时长等价”的主证据。**
- **`--fixed-fps 60`：** `frames`、`emit`、`final_nodes` 56/56 一致；但有 29/56 用例在部分快照不同：全部是旧 `tween_interval/chain` 逐步累加 vs 新绝对 `set_delay` 在精确 1/60 整数倍时间点上的浮点边界行为不同——新实现延迟回调早一 tick 触发（例如 `carpet_bomb` 的 pop 闪光、`tide` 的浪花回调、`fontaine` 的落点水花、`attack_style/blunt` 的命中环、`card_fly` 残影等）。逐例差异快照数：多数 2～8/全部，较多的是 `attack_style/blunt` 74/100、`fontaine` 28/94、`order_fx/tide` 78/136、`order_fx/carpet_bomb` 122/156（`blizzard` 系 4～6）。抽查这 4 个最重例的详细快照：首个差异快照均是“改后多出下一拍回调生成的节点”，例如 carpet_bomb snapshot 17 改后已有 8 个 pop 闪光 Panel 而基线暂无；fontaine 的落点水花同样晚一帧出现。**没有任何形状/尺寸/颜色/缓动曲线/总时长变化；只影响 60fps 固定步长下精确边界那一帧的起播快慢一 tick。**在真实可变帧率游戏中 delta 抖动本来就会让边界落在相邻帧；61fps 严格证明时间线等价。未为追 60fps 的浮点边界去改视觉。

## 7. 未做 / 后续建议

1. **StyleBoxFlat 复用缓存（未做）：** 已评估。直接 new 处仅 17 个且 StyleBox 是可变 Resource，跨 Panel 共享有被后续修改/测试读取依赖的隐患；它不减少节点/绘制调用，预期收益远小于 Tween 合并，且本机噪声下测不出可靠差值。若后续要做，应只读共享 + 有上限 LRU 缓存，并保证所有调用点之后不再 mutate。
2. **Node/Panel 合并或池化（未做）：** `_stroke` 的 core/glow/hot 三层线、`_flash` 的三层圆、`_rays` 的白芯等都有独立视觉/独立 Tween 参数；合并会改节点命名/数量/绘制顺序，违反“不改节点命名、不改视觉”。节点创建成本仍在，是下一步若允许改视觉时可挖的方向。
3. **剩余的 3 处 `create_tween()`：** `_batch()` 工厂本身、`fx_attack.gd::_sig_bomb` 的 holder 顺序链、`fx_deploy.gd` 璃月方块 holder 顺序链。三者都不是“每节点一条”，已非热点；强行并入共享时间线会让语义难懂且收益可忽略。
4. **功能未减：** 没有删粒子、减帧、降频、改颜色/时长/尺寸常量；所有原有节点仍创建（emit_total 完全一致）。

## 8. 附录：65 用例结构计数明细（确定性指标）

基线=改前 HEAD 的 `fx_perf_matrix` 日志；改后=最终代码的 `fx_perf_matrix --fixed-fps 60` 输出。`nodes`=子孙节点峰值；`tweens`=该次演出观察到的 Tween 对象总数；`tw_peak`=同时存活峰值；`frames`=从调用到清场并满足 6 帧零残留所需帧数。

| 用例（65 个） | 节点峰值 前→后 | Tween 总数 前→后 | Tween 并发峰 前→后 | 收尾帧数 前→后 |
|---|---:|---:|---:|---:|
| damage | 20 → 20 | 14 → 1 | 14 → 1 | 65 → 65 |
| heal | 15 → 15 | 15 → 1 | 15 → 1 | 65 → 65 |
| shield | 15 → 15 | 11 → 1 | 11 → 1 | 65 → 65 |
| shield_break | 36 → 36 | 27 → 1 | 27 → 1 | 65 → 65 |
| attack | 49 → 49 | 40 → 2 | 40 → 2 | 44 → 44 |
| attack_signature | 35 → 35 | 23 → 1 | 23 → 1 | 44 → 44 |
| element_burst | 15 → 15 | 15 → 1 | 15 → 1 | 44 → 44 |
| deploy_nation | 43 → 43 | 26 → 7 | 23 → 7 | 63 → 63 |
| death | 32 → 32 | 24 → 1 | 24 → 1 | 44 → 44 |
| combo | 26 → 26 | 16 → 1 | 16 → 1 | 44 → 44 |
| hq_hit | 16 → 16 | 12 → 1 | 12 → 1 | 65 → 65 |
| card_draw | 15 → 15 | 20 → 2 | 16 → 2 | 66 → 66 |
| card_fly | 27 → 27 | 30 → 2 | 27 → 2 | 63 → 63 |
| card_drop | 11 → 11 | 8 → 2 | 8 → 2 | 65 → 65 |
| move_trail | 29 → 29 | 30 → 2 | 30 → 2 | 52 → 52 |
| reaction | 29 → 29 | 19 → 1 | 19 → 1 | 56 → 56 |
| attach | 16 → 16 | 14 → 1 | 14 → 1 | 53 → 53 |
| skill | 15 → 15 | 17 → 2 | 16 → 2 | 79 → 79 |
| special_damage | 40 → 40 | 22 → 1 | 22 → 1 | 65 → 65 |
| stat_change | 16 → 16 | 16 → 1 | 16 → 1 | 65 → 65 |
| banner | 12 → 12 | 8 → 2 | 8 → 2 | 90 → 90 |
| attack_style/slash | 45 → 45 | 36 → 2 | 36 → 2 | 42 → 42 |
| attack_style/thrust | 41 → 41 | 32 → 2 | 32 → 2 | 43 → 43 |
| attack_style/blunt | 51 → 51 | 46 → 5 | 43 → 5 | 49 → 49 |
| attack_style/arrow | 49 → 49 | 38 → 2 | 38 → 2 | 52 → 52 |
| attack_style/magic | 76 → 76 | 54 → 2 | 51 → 2 | 60 → 60 |
| attack_style/claw | 45 → 45 | 30 → 2 | 30 → 2 | 50 → 50 |
| attack_style/fist | 37 → 37 | 28 → 2 | 28 → 2 | 42 → 42 |
| attack_style_sig/g027 | 54 → 54 | 45 → 2 | 45 → 2 | 60 → 60 |
| attack_style_sig/g039 | 67 → 67 | 46 → 2 | 46 → 2 | 60 → 60 |
| attack_style_sig/g026 | 54 → 54 | 45 → 2 | 45 → 2 | 60 → 60 |
| attack_style_sig/g005 | 63 → 63 | 48 → 2 | 48 → 2 | 60 → 60 |
| attack_style_sig/a051 | 54 → 54 | 45 → 2 | 45 → 2 | 60 → 60 |
| attack_style_sig/g024 | 54 → 54 | 45 → 2 | 45 → 2 | 60 → 60 |
| attack_signature/g027 | 16 → 16 | 10 → 1 | 10 → 1 | 75 → 75 |
| attack_signature/g039 | 35 → 35 | 23 → 1 | 23 → 1 | 44 → 44 |
| attack_signature/a051 | 12 → 12 | 12 → 1 | 12 → 1 | 51 → 51 |
| attack_signature/a011 | 56 → 56 | 42 → 6 | 40 → 4 | 75 → 75 |
| deploy_nation/mondstadt | 43 → 43 | 33 → 1 | 33 → 1 | 50 → 50 |
| deploy_nation/liyue | 43 → 43 | 26 → 7 | 23 → 7 | 63 → 63 |
| deploy_nation/inazuma | 58 → 58 | 51 → 2 | 51 → 2 | 44 → 44 |
| deploy_nation/sumeru | 57 → 57 | 41 → 1 | 41 → 1 | 50 → 50 |
| deploy_nation/fontaine | 27 → 27 | 32 → 8 | 25 → 8 | 46 → 46 |
| deploy_nation/natlan | 21 → 21 | 19 → 1 | 19 → 1 | 56 → 56 |
| deploy_nation/snezhnaya | 43 → 43 | 27 → 1 | 27 → 1 | 44 → 44 |
| element_burst/fire | 15 → 15 | 15 → 1 | 15 → 1 | 44 → 44 |
| element_burst/ice | 15 → 15 | 15 → 1 | 15 → 1 | 44 → 44 |
| element_burst/lightning | 15 → 15 | 15 → 1 | 15 → 1 | 44 → 44 |
| element_burst/water | 15 → 15 | 15 → 1 | 15 → 1 | 44 → 44 |
| element_burst/wind | 15 → 15 | 15 → 1 | 15 → 1 | 44 → 44 |
| element_burst/geo | 15 → 15 | 15 → 1 | 15 → 1 | 44 → 44 |
| element_burst/dendro | 15 → 15 | 15 → 1 | 15 → 1 | 44 → 44 |
| order_fx/carpet_bomb | 97 → 98 | 152 → 16 | 82 → 16 | 77 → 77 |
| order_fx/meteor | 44 → 44 | 31 → 2 | 31 → 2 | 71 → 71 |
| order_fx/storm | 61 → 61 | 61 → 1 | 61 → 1 | 50 → 50 |
| order_fx/tide | 62 → 57 | 92 → 10 | 59 → 10 | 67 → 67 |
| order_fx/quake | 52 → 52 | 36 → 2 | 36 → 2 | 78 → 78 |
| order_fx/blizzard | 72 → 72 | 72 → 1 | 72 → 1 | 64 → 63 |
| order_fx/unknown_kind | 34 → 34 | 22 → 1 | 22 → 1 | 44 → 44 |
| order_fx/liyue:carpet_bomb | 146 → 145 | 177 → 20 | 105 → 20 | 139 → 139 |
| order_fx/liyue:blizzard | 123 → 123 | 97 → 6 | 97 → 6 | 139 → 139 |
| order_fx/snezhnaya:carpet_bomb | 183 → 184 | 199 → 16 | 126 → 16 | 139 → 139 |
| order_fx/snezhnaya:blizzard | 161 → 161 | 119 → 1 | 119 → 1 | 139 → 139 |
| damage_preview | 2 → 2 | 1 → 1 | 1 → 1 | 360 → 360 |
| banner_long | 12 → 12 | 8 → 2 | 8 → 2 | 90 → 90 |

## 9. 改动文件

- 修改（未 commit）：`src/ui/fx_base.gd`、`src/ui/fx_attack.gd`、`src/ui/fx_deploy.gd`、`src/ui/fx_effects.gd`、`src/ui/fx_order.gd`、`tools/fx_perf_probe.gd`。
- 新增（未追踪/未 commit）：`tools/fx_perf_matrix.gd`、`tools/fx_trace_check.gd`、`docs/第二十七轮-fx性能.md`。
- 未改：`src/ui/fx_layer.gd`、其它 `src`、`data`、`tests`、其它 tools、其它 docs；未 commit/push。
- 临时取证日志/轨迹 JSON（`docs/_fxperf_*`）与临时基线副本已在交付前清理；本报告已固化全部数字。
