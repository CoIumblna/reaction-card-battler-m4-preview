# 技术博客 2 · 数据驱动：从 JSON 到卡面，全链路自动化

> 827 张卡、1385 条特效、14 套牌组、7 国 / 7 元素 / 19 条元素反应。
> 这些内容没几个人是手写的：生成器、校验器、索引器、平衡模拟器都在 `tools/` 里。

## 1. 数据长什么样

| 文件 | 内容 | 规模 |
|---|---|---|
| `data/tables/cards.json` | 卡牌 | 827（单位 170 / 指令 597 / 场地 55 / 反制 5） |
| `data/tables/effects.json` | 特效 | 1385 条 / 46 种 kind |
| `data/tables/reactions.json` | 元素反应 | 19 条（11 类：蒸发、融化、超载、感电、冻结、超导、扩散、结晶、燃烧、绽放、激化） |
| `data/tables/nations.json` | 七国 + 国情规则 | 7 |
| `data/tables/elements.json` / `statuses.json` / `hqs.json` / `enemies.json` | 杂项 | 7 / 10 / 8 / 4 |
| `data/decks/*.json` | 牌组 | 14 套（每套 39 张 + 总部） |

## 2. 生成器 / 校验器（tools/）

- 118 个 `.gd` + 28 个 `.py`：`gen_cards.py`（批量生成卡）、`gen_card_art.py`（合卡面）、`gen_card_index.py`（生成 `docs/卡牌归类.md`）、`gen_sfx.py`（合成音效）、`balance_sim.gd`（平衡模拟）、`validate_data.gd`（数据校验）…
- 测试：`tests/*_test.gd` 43 个文件，`run_tests.bat` 一键全跑；`preflight.ps1` 31 项环境检查。

## 3. 卡面美术也是流水线

- `assets/cards/<id>.png`（立绘）→ `tools/gen_card_art.py` 按卡框模板合成 → `assets/cards_full/<id>.png`（400×600 成品卡面）→ `--import` 让 Godot 导入。
- 立绘来源：wiki 抓取缓存 + 本地；缺图时退回占位 → 后来用生图模型把 53 张占位补齐（`docs/第二十三轮-补图提示词.md`）。
- 生成 49 张研发牌插画时踩的坑：「国家特色」不能只看色系 —— 要在提示词里写**国家视觉锚点**（蒙德的西风大教堂/风车、璃月的飞檐斗拱、稻妻的鸟居/太刀、须弥的巨树树屋、枫丹的歌剧院/齿轮、纳塔的图腾/彩绘、至冬的洋葱顶教堂）。见 `docs/第二十二轮-研发牌插画提示词.md`。

## 4. 三个数据坑（都真实发生过）

1. **导出漏数据**：Windows/Web 导出时 `DataLoader` 用 `FileAccess` 读 `res://data/tables/*.json`，这些文件不在 `all_resources` 里 → `export_presets.cfg` 必须写 `include_filter="*.json"`，否则导出包里没数据。
2. **BOM**：部分 JSON 带 UTF-8 BOM，`json.load()` 直接 `Unexpected UTF-8 BOM` —— 统一无 BOM、LF。
3. **卡面文字 ≠ 结算值**：`cards.json` 的 `desc`（卡面）和 `effects.json` 的 `value` 是两处；改了一边别忘另一边。`power` 与 `value` 的 220 张不一致就是这么来的。

## 5. 质量门禁

```
run_tests.bat        → 43 个测试文件 + pending 报告
tools/validate_data  → 0 错 0 警
tools/preflight.ps1  → 31 项
.github/workflows/ci.yml → battle-tests + export-windows + export-web
```

导出也进 CI（M5）：`--export-release "Windows Desktop"` / `"Web"` 后断言 exe/pck/wasm 非空，「我们觉得能导」不算数。

## 小结

数据驱动的收益不是「改数值不用写代码」，而是**全链路可重跑**：
生成卡表 → 校验 → 测试 → 索引 → 模拟 → 给美术提示词 → 合卡面 → 再校验。任何一步都能用一条命令复现。
