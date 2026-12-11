# assets/fx/ — 特效用贴图

这个目录放**战斗特效的贴图素材**。规则与流程见 `docs/fx-assets.md`。

## 目录约定

```
assets/fx/
├── manifest.json          ← 素材清单（唯一真相，别手工乱改，用 tools 工具）
├── spark_particle2.png    ← 既有：Godot 官方 demo 粒子（MIT）
├── fire_particle.png      ← 既有：同上
├── smoke_particle.png     ← 既有：同上
├── mask.png               ← 既有：软遮罩（暂未使用）
├── placeholder/           ← 占位图，只用于验证接口通路，不是正式美术
│   ├── ring_any_01.png
│   ├── star_any_01.png
│   ├── hex_any_01.png
│   └── seq_ring/pulse_any_01..08.png
└── oga/                   ← 第三方特效包（manifest 里已 ignore，不参与校验）
```

新素材建议按类别建子目录：`burst/` `slash/` `heal/` `shield/` `deploy/` `seq/`。

## 三条命令

```bash
python tools/fx_asset_manifest.py --scan     # 看差异
python tools/fx_asset_manifest.py --init     # 新文件补进清单
python tools/fx_asset_manifest.py --check    # 门禁（不一致 exit 1）
```

## 硬要求

- **PNG + 透明背景**；尺寸 512 / 1024 / 2048（2 的幂）
- 无文字 / 水印；主体居中、四周留白
- 命名 `<类别>_<元素或国家>_<序号>`，序号两位零填充（`_01`）

## 别做的事

- 不要改 `src/ui/fx_layer.gd` 来「先试一下」——接线是单独的步骤，见 docs 第 2 节 ④
- 不要把 `oga/` 里的东西登记进 manifest（那是参考素材包，不参与运行时）
- 不要手工删 `*.import` 文件（删了引擎会重新 import，但期间贴图会短暂加载失败）
