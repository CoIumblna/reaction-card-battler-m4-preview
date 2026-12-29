#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""fx 逐帧轨迹对比 —— tools/fx_trace_check.gd 的两份输出（before / after）。

用法：
    python tools/fx_trace_diff.py before.json after.json [--quiet] [--detail N]

fx_trace_check.gd 每个用例写一条：
    {"frames": 42, "final_nodes": 3, "emit": 9,
     "first_frame_hash": "...", "all_hash": "...", "frame_hashes": ["...", ...]}

本脚本逐用例比对 frames / final_nodes / emit / all_hash（all_hash 已经覆盖全部逐帧哈希），
发现差异时打印第一个不同的帧号与哈希前缀；默认再打印该 case 在两侧的前几帧哈希。
退出码：0 = 完全一致（或只有 after 新增而 before 没有的用例，会提示但不判红）；
        1 = 有差异 / 有消失的用例 / 文件读不了。
"""

import json
import sys


def load(path):
    with open(path, "r", encoding="utf-8-sig") as fh:
        data = json.load(fh)
    if not isinstance(data, dict):
        raise SystemExit("不是对象格式的轨迹文件: %s" % path)
    return data


def main(argv):
    args = [a for a in argv if not a.startswith("--")]
    quiet = "--quiet" in argv
    detail = 3
    if "--detail" in argv:
        try:
            detail = int(argv[argv.index("--detail") + 1])
        except (ValueError, IndexError):
            pass
    if len(args) < 2:
        print(__doc__ or "usage: python tools/fx_trace_diff.py before.json after.json")
        return 2
    before, after = load(args[0]), load(args[1])

    names = sorted(set(before) | set(after))
    same, diffs, missing, added = [], [], [], []
    for name in names:
        if name not in before:
            added.append(name)
            continue
        if name not in after:
            missing.append(name)
            continue
        b, a = before[name], after[name]
        keys = ["frames", "final_nodes", "emit", "all_hash"]
        bad = [k for k in keys if str(b.get(k)) != str(a.get(k))]
        # all_hash 已覆盖 frame_hashes；若旧文件没有 all_hash 再逐帧比
        if "all_hash" not in b or "all_hash" not in a:
            bh = b.get("frame_hashes") or []
            ah = a.get("frame_hashes") or []
            if bh != ah:
                bad.append("frame_hashes")
        if bad:
            diffs.append((name, bad, b, a))
        else:
            same.append(name)

    print("fx_trace_diff: before=%s after=%s" % (args[0], args[1]))
    print("  cases: %d same, %d different, %d only-before, %d only-after" % (
        len(same), len(diffs), len(missing), len(added)))
    for name, bad, b, a in diffs:
        print("  [DIFF] %s  fields=%s" % (name, ",".join(bad)))
        if not quiet:
            for k in ("frames", "final_nodes", "emit"):
                if str(b.get(k)) != str(a.get(k)):
                    print("      %s: before=%s after=%s" % (k, b.get(k), a.get(k)))
            bh = b.get("frame_hashes") or []
            ah = a.get("frame_hashes") or []
            first = -1
            for i in range(min(len(bh), len(ah))):
                if bh[i] != ah[i]:
                    first = i
                    break
            if first >= 0:
                print("      first differing frame: %d (before=%d frames, after=%d)" % (
                    first, len(bh), len(ah)))
                for i in range(max(0, first - 1), min(len(bh), first + detail)):
                    print("        f%-3d before=%s after=%s" % (
                        i, str(bh[i])[:16], str(ah[i] if i < len(ah) else "-")[:16]))
            elif bh != ah:
                print("      frame count differs: before=%d after=%d" % (len(bh), len(ah)))
    for name in missing:
        print("  [MISSING] %s  (before has it, after does not)" % name)
    for name in added:
        print("  [ADDED]   %s  (only in after)" % name)

    if diffs or missing:
        print("RESULT: DIFFERENT")
        return 1
    print("RESULT: IDENTICAL")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
