# 特效素材接口（未来替换 AI 绘图素材的说明书）

> 面向用户。读完这一份就够了：现在是什么样、将来怎么换、AI 图怎么生成、什么图能用。
> 配套文件：`src/fx/fx_asset_lib.gd`（查询接口）、`assets/fx/manifest.json`（素材清单）、
> `tools/fx_asset_manifest.py`（清单工具）、`tools/fx_asset_check.gd`（接口自检）。

---

## 目录

1. [现状：程序化绘制，零贴图依赖](#1-现状程序化绘制零贴图依赖)
2. [将来怎么换：四步](#2-将来怎么换四步)
3. [AI 绘图提示词模板（5 个具体例子）](#3-ai-绘图提示词模板5-个具体例子)
4. [验收标准：什么样的图能用](#4-验收标准什么样的图能用)
5. [零成本验证路径](#5-零成本验证路径拿到图之前就能验)
6. [附录：key 命名与 manifest 字段](#6-附录key-命名与-manifest-字段)

---

## 1. 现状：程序化绘制，零贴图依赖

战斗里的所有特效**都是在 `src/ui/fx_layer.gd` 里用 GDScript 现画的**：

| 画法 | 用在哪 | 依赖 |
|---|---|---|
| `Polygon2D` / `Line2D` | 斩击线、剑气、国家底形、六角冰晶 | 无 |
| `CPUParticles2D` | 命中爆散、阵亡烟尘 | 3 张既有粒子图 |
| `Tween` + `ColorRect` | 冲击环、飘字、横幅、闪光 | 无 |
| `GradientTexture2D` | 光晕、拖尾 | 无 |

`assets/fx/` 下目前**只有 3 张粒子贴图**是外部素材（取自 Godot 官方 demo，MIT 许可）：

```
assets/fx/
├── spark_particle2.png    16×16   火花
├── fire_particle.png      64×64   火
├── smoke_particle.png     64×64   烟
├── mask.png              256×256  软遮罩（暂未使用）
├── oga/                  第三方特效包（已 ignore，不进清单）
└── placeholder/          ← 本轮新增的占位图（见第 5 节）
```

**结论：换素材是完全可选的美化，不做也能玩。** 这也是本接口的设计前提——
新增这一层**不改变任何现有行为**：没有登记任何新素材时，`FxAssetLib.exists()` 全返回
`false`，所有演出照旧走程序化绘制。

---

## 2. 将来怎么换：四步

整体思路是「**按 key 逐个替换**」，不是「一次性全换」。每一个对外演出函数
（`damage` / `heal` / `combo` / `deploy_nation` …）都可以独立决定用不用贴图。

```
① AI 生成图  →  ② 按规范命名放进 assets/fx/  →  ③ manifest 登记  →  ④ 代码侧改成「播贴图」
```

### ① 用 AI 生成

按第 3 节的提示词模板生成，导出 **PNG + 透明背景**。原始大图（2048）先缩到 512 或 1024。

### ② 按规范命名放进 `assets/fx/`

```
assets/fx/
├── burst/
│   ├── burst_fire_01.png
│   └── burst_fire_02.png
├── slash/
│   └── slash_wei_02.png
├── deploy/
│   └── deploy_mondstadt.png
└── seq/
    └── heal_glow_%02d.png        ← 8 帧序列用 %02d，从 01 开始
```

命名规范：**`<类别>_<元素或国家>_<序号>`**，全小写 + 下划线。
- `<类别>`：`burst` 爆散 / `slash` 斩击 / `heal` 治疗 / `shield` 护盾 / `deploy` 部署 /
  `element` 元素反应 / `skull` 图标类
- `<元素或国家>`：`fire` `water` `wind` `lightning` `dendro` `geo` `ice` `none`；
  或 `mondstadt` `liyue` `inazuma` `sumeru` `fontaine` `natlan` `snezhnaya`；通用留 `any`
- `<序号>`：`01` `02` …（**零填充两位**，否则目录排序会错）

### ③ 在 manifest 登记

```bash
# 只看差异，不写盘
python tools/fx_asset_manifest.py --scan

# 把新丢进目录的文件自动补进清单（老条目原样不动，幂等）
python tools/fx_asset_manifest.py --init

# 门禁：清单和磁盘不一致就 exit 1
python tools/fx_asset_manifest.py --check
```

`--init` 会自动生成 `{key, file, mode: "texture", anchor: "center"}` 这样的条目，
`note` 写「待补」。**序列帧要手工改成 `"mode": "frames", "frames": 8, "fps": 16`**，
`--init` 猜不出这是序列还是单图。条目字段完整说明见[第 6 节](#6-附录key-命名与-manifest-字段)。

### ④ 代码侧：把「画」改成「播贴图」

这一步**由 lead 来做**，只改 `src/ui/fx_layer.gd`，模式统一是「有图就用图，没图退回原画法」：

```gdscript
# 例：改 damage()。原来是无条件 _burst(...)，改成：
func damage(pos: Vector2, amount: int, color: Color = Color(1, 0.42, 0.34)) -> void:
    if not _enabled:
        return
    if FxAssetLib.exists("burst_fire_01"):
        _play_sprite(pos, FxAssetLib.tex("burst_fire_01"), color)   # 新增的小工具
    else:
        _ring(pos, color)                                            # 原来那套
        _burst(pos, color, ART_SPARK, 20, 190.0, 16.0)
    _float_text(pos - Vector2(0, 46), "-%d" % amount, color)          # 飘字照旧
```

关键点：**`exists()` 判空是唯一需要的接线动作**，原来那套程序化代码一行都不用删，
它自然变成「素材缺失时的兜底」。于是渐进式替换完全安全——改一个函数、跑一次自检，绿的再改下一个。

---

## 3. AI 绘图提示词模板（5 个具体例子）

通用要求，五个例子都适用：

- **尺寸**：单图 `1024×1024` 生成 → 缩到 `512×512`；序列帧每帧 `512×512`
- **格式**：PNG，**透明背景**（alpha 通道）——这是硬要求，见第 4 节
- **主体位置**：图形**居中**，四周留 5~8% 空白，别顶到边缘（缩小时会被切）
- **颜色**：**纯白 / 单色发光**最通用。运行时 `modulate` 染成任意元素色，
  一张图当八张用；只有「火焰必须是橙」「毒必须是绿」这类才做彩色。

---

### 例 1：火焰爆炸（hurt / damage 命中）

| 项 | 值 |
|---|---|
| 尺寸 | 1024×1024 → 缩 512×512 |
| 张数 | 单图（爆散用 1 张；想更炫做 8 帧序列） |
| 命名 | `burst_fire_01.png`（序列：`burst_fire_%02d.png`） |

**中文提示词（可直接粘贴）：**

```
游戏特效贴图，俯视 2D 卡牌游戏用的火焰爆炸，圆形爆散，中心明亮白黄、
向外过渡到橙红，边缘呈不规则火舌，卡通手绘风格但带发光质感，
纯黑背景，居中构图，四周留白，无文字无水印，正方形
```

**English prompt:**

```
Game VFX sprite, top-down 2D card game fire explosion, radial burst,
bright white-yellow core fading to orange-red, irregular flame tongues at the edge,
stylized hand-painted with glow, pure black background, centered composition,
generous margin, no text no watermark, square
```

> 生成后把黑色背景去掉（AI 工具一般有「移除背景」，或导出透明 PNG）。
> 若只能出黑底：用 `python` + PIL 把纯黑设成 alpha=0，**不要**用「滤色」混合模式硬糊。

---

### 例 2：剑气斩击（attack_style = "slash"）

| 项 | 值 |
|---|---|
| 尺寸 | 1024×1024 → 缩 512×512 |
| 张数 | 单图（横向拉伸使用，所以画成**横向**弧线） |
| 命名 | `slash_any_01.png` / `slash_wei_02.png`（魏国风格） |

**中文提示词：**

```
游戏特效贴图，2D 卡牌游戏的剑气斩击，一道横向的新月形弧光，
白色核心加淡青色外发光，边缘锐利、尾端带细碎粒子，
斜向 30 度，纯黑背景，居中，无文字无水印，正方形
```

**English prompt:**

```
Game VFX sprite, 2D card game sword slash, a horizontal crescent arc of light,
white core with pale cyan outer glow, sharp edges, fine particle trail at the tail,
tilted 30 degrees, pure black background, centered, no text no watermark, square
```

> 斩击是**从 from 拉伸到 to** 的，所以图里弧线的**长边要贴齐画布左右**，不要留太多空白，
> 否则拉伸后主体变细。

---

### 例 3：治疗光效（heal）

| 项 | 值 |
|---|---|
| 尺寸 | 512×512 / 帧 |
| 张数 | **8 帧序列**（从下往上飘的光点 + 渐隐） |
| 命名 | `seq/heal_glow_%02d.png`（01…08） |

**中文提示词（生成第 1 帧即可，其余帧用工具补间或分别生成）：**

```
游戏特效贴图序列的第 1 帧，2D 卡牌游戏的治疗光效，一束从下往上飘的
淡绿色光点与小十字，中心柔和发光，透明/纯黑背景，居中偏下，
卡通手绘，无文字无水印，正方形
```

**English prompt:**

```
Frame 1 of a game VFX sprite sequence, 2D card game healing effect,
a column of pale green light motes and small crosses drifting upward,
soft glowing core, transparent or pure black background, centered low,
stylized, no text no watermark, square
```

> 序列帧最省事的做法：让 AI 出一张静态图，然后用
> `python` + PIL 做「位移 + 逐帧降 alpha」的补间（占位图 `placeholder/seq_ring/` 就是这么来的，
> 生成脚本思路见 `docs` 本文件第 5 节）。8 帧足够，12 帧更顺。

---

### 例 4：护盾碎裂（shield_break）

| 项 | 值 |
|---|---|
| 尺寸 | 1024×1024 → 缩 512×512 |
| 张数 | 单图（六边形玻璃状，碎裂用代码拆成碎片更自然） |
| 命名 | `shield_hex_01.png` |

**中文提示词：**

```
游戏特效贴图，2D 卡牌游戏的护盾，一个半透明的六边形能量护盾面片，
冰蓝色，边缘有发光描线，表面有细微裂纹但未碎，正面略微倾斜的透视，
纯黑背景，居中，无文字无水印，正方形
```

**English prompt:**

```
Game VFX sprite, 2D card game shield, a translucent hexagonal energy shield plane,
icy blue, glowing edge outline, faint cracks on the surface but still intact,
slight frontal perspective tilt, pure black background, centered,
no text no watermark, square
```

> 碎裂动画建议：**不要**指望 AI 出「碎成 6 块」的序列，帧间不一致会很脏。
> 用这张完整图，代码里按六边形切成 6 片各飞一块（`Polygon2D` 的 `polygon` 改顶点即可）。

---

### 例 5：元素反应（element_burst / reaction）

| 项 | 值 |
|---|---|
| 尺寸 | 512×512 |
| 张数 | 单图 × 2（每种元素反应一对：主色 + 副色），或做成序列 |
| 命名 | `element_fire_01.png` / `element_water_01.png` … |

**中文提示词（以「蒸发」为例）：**

```
游戏特效贴图，2D 卡牌游戏的元素反应爆发，水与火相撞产生的蒸汽漩涡，
中心亮白色，向外旋转过渡到橙色与水蓝色，云絮状不规则边缘，
俯视居中，纯黑背景，卡通发光风格，无文字无水印，正方形
```

**English prompt:**

```
Game VFX sprite, 2D card game elemental reaction burst, a steam vortex from water
meeting fire, bright white center spiraling out into orange and aqua-blue,
wispy irregular cloud edges, top-down centered, pure black background,
stylized glow, no text no watermark, square
```

> 元素反应是最适合**一张白色通用图 + modulate 染色**的场景：
> 出 `element_burst_white_01.png` 一张，代码里按反应类型染成橙/青/紫，
> 比每种反应都让 AI 画一张省 90% 的成本。

---

## 4. 验收标准：什么样的图能用

生成的图**必须**全部满足，否则请不要登记进 manifest：

| # | 标准 | 怎么快速查 |
|---|---|---|
| 1 | **透明背景**（PNG 带 alpha），不是白底/黑底 | 用看图软件看背景格子；或 `python -c "from PIL import Image;print(Image.open('x.png').mode)"` 必须是 `RGBA` |
| 2 | **边缘不发黑**（无黑边、无硬切边） | 缩到 128 看看边缘；有黑边说明去背景时没处理 premultiply |
| 3 | **无文字、无水印、无 logo** | 肉眼过一遍，尤其四角 |
| 4 | **尺寸是 2 的幂**：512 / 1024 / 2048 | `Image.open(f).size` |
| 5 | 主体**居中、四周留白**，不顶边 | 肉眼 |
| 6 | 主体本身的 alpha 不是「整张不透明」 | 全不透明说明没抠图，和背景糊成方块 |

**为什么非要 2 的幂**：Godot 的 `gl_compatibility` 渲染器对非 2 次幂贴图会退化成
「不生成 mipmap + 不能 repeat」，虽然没有硬性报错，但在粒子系统里缩放会明显发虚。
这是引擎约束，不是审美偏好。

**边缘发黑的成因**（最常踩的坑）：AI 出的图是「黑底 + 亮主体」，
直接 `alpha = 亮度` 去背景会保留边缘一圈被黑污染的半透明像素。
正确做法是对 RGB 做**反预乘**（un-premultiply）：

```python
# a = alpha (0..1)，rgb 是已预乘的暗边像素
rgb = rgb / max(a, 1e-6)     # 反预乘，把边缘亮度还原
```

或者干脆在 AI 工具里直接导出透明 PNG（多数工具支持），省掉这一步。

---

## 5. 零成本验证路径：拿到图之前就能验

**不需要任何美术资源，现在就能确认「接口是通的」。** 本轮已经放进 3 张极简占位图 +
1 段 8 帧序列，专门用来跑通链路：

```
assets/fx/placeholder/
├── ring_any_01.png          512×512  纯白圆环
├── star_any_01.png          512×512  纯白五角星
├── hex_any_01.png           512×512  纯白六边形描边
└── seq_ring/
    ├── pulse_any_01.png …   512×512  8 帧扩散圆环序列
    └── pulse_any_08.png
```

三条命令，全绿即代表**接口可用**：

```bash
export GODOT='C:\Users\LD\Desktop\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe'

# ① 语法自检：库本身能不能被引擎解析
"$GODOT" --path . --headless --check-only -s res://src/fx/fx_asset_lib.gd

# ② 接口契约自检：24 项断言（清单可读 / 每个 key 能加载 / 不存在的 key 不崩 / reload 清缓存）
"$GODOT" --path . --headless --script res://tools/fx_asset_check.gd

# ③ 清单与磁盘一致性门禁
python tools/fx_asset_manifest.py --check
```

②的输出末尾应当是：

```
CHECKS=24 FAILS=0 EXPECTED=24
PASS
```

**这三条也是「换素材时的回归测试」**：你每加一批 AI 图、跑 `--init` 登记，
就跑一遍 ②③。② 红 = 有 key 登记了但图加载不出来；③ 红 = 目录和清单对不上。

> 想更直观地看占位图长什么样，直接双击 PNG，或者用 `read_image` / `vision` 工具看。

---

## 6. 附录：key 命名与 manifest 字段

### key 命名

```
<类别>_<元素或国家>_<序号>
```

- 全小写、下划线分隔；正则 `^[a-z0-9]+(_[a-z0-9]+)*$`（`--check` 会拦不合规的）
- 序号两位零填充：`_01` `_02`（**目录排序靠这个**，`_1` 会排到 `_10` 后面）
- 通用素材用 `any`：`burst_any_01` / `ring_any_01`
- 实例：`burst_fire_01` / `slash_wei_02` / `deploy_mondstadt` / `skull_icon`

### manifest 每条字段

| 字段 | 必填 | 说明 |
|---|---|---|
| `key` | ✅ | 素材唯一名，见上 |
| `file` | ✅ | 相对 `assets/fx/` 的路径，或 `res://` 全路径；序列帧用 `%02d` 占位 |
| `mode` | ✅ | `texture`（单图）或 `frames`（序列帧） |
| `frames` | frames 必填 | 帧数，从 `01` 起连续 |
| `fps` | frames 必填 | 播放帧率，建议 12~24 |
| `anchor` | | `center`（默认）/ `bottom`（底边贴地）/ `top` |
| `note` | | 人读备注，可空 |

根级字段 `ignore` 是**扫描时跳过的路径**（前缀目录或 glob），用来放第三方素材包
（现在的 `oga/` 就靠它跳过，不进清单、不参与一致性校验）。

### GDScript 接口速查（`src/fx/fx_asset_lib.gd`）

```gdscript
class_name FxAssetLib extends RefCounted

const ROOT := "res://assets/fx/"
const MANIFEST_PATH := ROOT + "manifest.json"

static func exists(key: String) -> bool            # 有没有素材（唯一判空入口）
static func tex(key: String) -> Texture2D          # 单图；frames 模式给首帧；无则 null
static func frames(key: String) -> Array           # 帧序列；非 frames 模式给 []
static func mode_of(key: String) -> String         # "texture" / "frames" / "none"
static func fps_of(key: String) -> float           # 序列帧率；其它 0.0
static func anchor_of(key: String) -> String       # "center" / "bottom" / "top"
static func path_of(key: String) -> String         # 实际路径；无则 ""
static func keys() -> Array                        # 清单里全部 key（升序）
static func info(key: String) -> Dictionary        # 调试用元信息打包
static func cache_size() -> int                    # 缓存条目数（自检用）
static func reload() -> void                       # 清缓存 + 重读清单（热替换）
```

**契约铁律**：`tex()` 查不到返回 `null`、`frames()` 返回 `[]`、`mode_of()` 返回 `"none"`，
**一律不报错、不 push_error、不崩**。素材是「后补」的，绝大多数 key 在拿到 AI 图之前不存在，
所以判空只有 `exists()` 这一条路。
