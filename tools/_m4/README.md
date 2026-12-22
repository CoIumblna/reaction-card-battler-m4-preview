# tools/_m4/ —— M4 数据整改归档（⚠ 修复脚本不要重跑）

2026-12-10「M4 数据整改」批次的脚本原样留档；当时的完整记录见 `docs/M4数据整改交付报告.md`。
这里的脚本不是诊断垃圾，也**不是日常工具**——它们已经对当时的 `data/` 执行完毕，只用于溯源。

| 类别 | 文件 | 能不能再跑 |
|---|---|---|
| 只读扫描器 | `leak_check.py`、`promise_check.py`、`num_sync.py`、`desc_sync.py`、`passive_sum.py`、`art_stale.py`、`diff_report.py`、`report_scan.py`（共用 `datalib.py`） | 可复跑（只读，不改 `data/`） |
| 一次性修复（会改 `data/`） | `b6_fix.py`、`fix_leaks.py`、`fix_promise.py`、`sync_power.py`、`b7_decks.py` | **不要重跑**：同一修改会叠加或整段重写，结果不再等价于当前已验收的 `data/`。`b7_decks.py` 默认 dry-run，加 `--write` 会重写 `data/decks/*.json` |
| 门禁批跑 | `gates.sh` | 归档；硬编码了本机 `C:/Users/LD/.../M4-preview` 路径与 Godot exe 路径，换机器会失效 |

- 想了解当时改了什么：读脚本头部 docstring + `docs/M4数据整改交付报告.md`，**不要执行修复脚本**。
- 当前数据状态以 `tools/validate_data.gd` / `tools/preflight.ps1` 的实测为准，不以重跑这里的脚本为准。
- `__pycache__/` 是本目录脚本的本地缓存（被 `.gitignore` 忽略），不属于归档内容。
