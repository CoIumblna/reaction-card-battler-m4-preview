# itch.io 商店页（草稿 · 未上传）

> 状态：**未上传**（itch.io 上传需要账号；本文件把要贴的文案、要传的文件都备齐了）。
> 上传材料：`store/screenshots/01..05_*.png`、`store/demo_60s.gif`、`build/web/`（Web 包）、`build/windows/`（Windows 包）。

## 0. 上传信息速查

| 字段 | 值 |
|---|---|
| 项目名 | 反应卡牌对决 |
| 英文名 | Reaction Card Battler |
| Kind | Game（可下载 / 可在线玩） |
| 分类 | Strategy；Card Game |
| 价格 | Free（或 Name your own price） |
| 平台 | HTML5（Web）+ Windows |
| 标签（最多 10 个） | card-game, deckbuilding, strategy, turn-based, elemental-reactions, godot, singleplayer, pve, anime, tcg |
| 语言 | 简体中文（English 未做） |
| 引擎 | Godot 4.7.2 |
| 版本 | v1.0（`project.godot` 的 `config/version="1.0"`） |

## 1. 一句话（Short description / 页面副标题）

> 七国元素 × 三阵线战棋：把元素反应搬进卡牌战场。827 张卡牌、1385 条特效、19 条元素反应，自己组卡，打穿 AI。

（190 字符以内，可整句粘贴。）

## 2. 正文（Description）

### 这是什么

**《反应卡牌对决》** 是一款单人卡牌战棋：在三条阵线上部署单位、打出指令、触发元素反应，把对手的总部打穿。
玩法骨架受 KARDS / 七圣召唤 启发，内容取材于《原神》的七国设定。

### 核心玩法

- **三条阵线**：敌方支援线 / 前线 / 我方支援线。单位先落在支援线，推进到前线后才能攻击敌方总部。
- **指挥点（Kredit）**：每回合上限 +1（封顶 12），回合开始回满。出牌、部分行动都要花点数。
- **元素反应**：火 / 水 / 雷 / 冰 / 风 / 岩 / 草 七种元素附着，19 条元素反应：蒸发、融化、超载、感电、冻结、超导、扩散、结晶、燃烧、绽放……
- **国家国情**：蒙德「自由」、璃月「契约」、稻妻「雷罚」、须弥「知识」、枫丹「审判」、纳塔「魂火」、至冬「军令」。攒国情点，在 3 点 / 6 点档发动国家特色的大招。
- **牌组构筑**：14 套预设主题牌组 + 自由构筑（卡池 827 张，可自选国家与盟国）。
- **机制试验场**：每种机制都有一关可点进去直接玩，方便上手。
- **对手**：3 种敌人（史莱姆 / 火史莱姆 / 岩盔王）+ 5 种 AI 流派（快攻 / 中速 / 控制……）。

### 内容量

| 卡牌 | 特效 | 元素反应 | 国家 | 牌组 | 总部 |
|---|---|---|---|---|---|
| 827 张 | 1385 条（46 种 kind） | 19 条（11 类） | 7 个 | 14 套 | 8 张 |

### 操作

- **出牌**：点手牌 →（若需要）点目标；或拖到目标
- **攻击 / 移动**：先点自己的单位，再点高亮的目标格 / 敌方单位
- **取消**：右键或 Esc
- **结束回合**：右下角按钮
- 单位悬停会显示详情；悬停手牌可看大图

### 其他

- 存档（可继续游戏）、设置（音量 / 特效开关）、卡牌工坊（制作 / 构筑）
- 纯离线；Windows 双击 exe 即玩，Web 版浏览器打开即玩（首次加载约 340 MB，请稍候）

### 致谢与声明

本作是非商业的同人 / 学习作品。角色、地名与《原神》相关的设定版权归 米哈游（miHoYo）所有；
部分美术素材来自公共网络与 Godot demo（MIT）。若有不妥请联系删除。

## 3. 媒体文件清单（`store/`）

| 文件 | 用途 | 内容 |
|---|---|---|
| `demo_60s.gif` | GIF / 视频位（960×600，约 1.7 MB，60 秒） | 6 帧带字幕的玩法巡览 |
| `screenshots/01_menu.png` | 截图 1 | 主菜单 + 牌组列表 |
| `screenshots/02_deckbuilder.png` | 截图 2 | 牌组构筑界面 |
| `screenshots/03_battle.png` | 截图 3 | 战斗界面 |
| `screenshots/04_showcase.png` | 截图 4 | 棋盘与卡牌展示 |
| `screenshots/05_lab.png` | 截图 5 | 机制试验场 |

（画布都是 1280×800；itch 会自动缩放。）

## 4. 上传步骤（给用户）

1. itch.io → Dashboard → **Create new project**
2. Title 填「反应卡牌对决」，Kind 选 **HTML**（这样既有网页版也可挂 Windows 下载）
3. 上传 Web 包 zip（内容 = `build/web/` 整个文件夹，建议先重命名成 `index.html` 的根目录）→ 勾选 *This file will be played in the browser*
4. Embed 尺寸 **1280 × 800**，勾 Fullscreen button（可选）
5. 同一页面 *Uploads* 再加 Windows 包 zip（`build/windows/` 两个文件）
6. 把 §1 的一句话和 §2 的正文粘进 Description；把 `store/screenshots/*.png` 与 `store/demo_60s.gif` 加到 Screenshots / Cover
7. 价格选 Free（或 Name your own price）；可见性按需 → 保存 / Publish
