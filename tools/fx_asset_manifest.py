#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""特效贴图素材清单（assets/fx/manifest.json）的扫描 / 初始化 / 校验工具。

三个模式：

  python tools/fx_asset_manifest.py --scan    只报告，不写盘，永远 exit 0
      · 「manifest 里登记了但盘上没有的文件」（missing）
      · 「盘上有但 manifest 没登记的文件」（unregistered）

  python tools/fx_asset_manifest.py --init    把盘上未登记的文件补进 manifest
      · 保留已有条目原样不动，只追加新文件（默认按 texture 登记）
      · 幂等：跑两次第二次不会多任何条目

  python tools/fx_asset_manifest.py --check   一致性门禁，**不一致就 exit 1**
      · 缺文件 / 有文件没登记 / key 重复 / mode 非法 / frames 编号不连续 → 非 0

配套 GDScript 侧：src/fx/fx_asset_lib.gd（读同一份 manifest 提供 exists()/tex()/frames()）。
本工具只校验「清单 ↔ 磁盘」，不校验引擎能不能 load —— 那归 tools/fx_asset_check.gd。

设计约定（与 manifest.json 里的 conventions 一致）：
  · key    <类别>_<元素或国家>_<序号>，全小写
  · file   相对 assets/fx/ 的路径；序列帧用 %02d 占位，帧号从 01 起连续
  · mode   texture | frames
  · ignore 根级字段：扫描时跳过的路径前缀 / glob，用于放第三方素材（如 oga/）
"""

import argparse
import fnmatch
import json
import os
import re
import sys

# ---- 路径基准：本文件在 tools/ 下，工程根是上一级
HERE = os.path.dirname(os.path.abspath(__file__))
PROJECT = os.path.dirname(HERE)
FX_ROOT = os.path.join(PROJECT, "assets", "fx")
MANIFEST = os.path.join(FX_ROOT, "manifest.json")

# 认作「素材」的扩展名。.import / .xcf / .zip / .uid 一律不算。
IMAGE_EXTS = {".png", ".webp", ".jpg", ".jpeg", ".svg"}

VALID_MODES = {"texture", "frames"}
KEY_RE = re.compile(r"^[a-z0-9]+(_[a-z0-9]+)*$")

EXIT_OK = 0
EXIT_BAD = 1


# ============================================================ 读写

def read_manifest():
    """读 manifest；不存在返回空骨架（不报错，方便 --init 从零建）。"""
    if not os.path.isfile(MANIFEST):
        return {"version": 1, "root": "res://assets/fx/", "ignore": [], "entries": []}
    with open(MANIFEST, "r", encoding="utf-8") as f:
        data = json.load(f)
    data.setdefault("version", 1)
    data.setdefault("ignore", [])
    data.setdefault("entries", [])
    return data


def write_manifest(data):
    """写回。缩进 2 + ensure_ascii=False：中文 note 可读，diff 友好。"""
    tmp = MANIFEST + ".tmp"
    with open(tmp, "w", encoding="utf-8", newline="\n") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
        f.write("\n")
    os.replace(tmp, MANIFEST)


# ============================================================ 扫描

def scan_disk():
    """递归扫 assets/fx/，返回相对 ROOT 的正斜杠路径集合（只含图片）。"""
    found = set()
    for dirpath, dirnames, filenames in os.walk(FX_ROOT):
        # 引擎缓存目录不扫
        dirnames[:] = [d for d in dirnames if d not in (".godot", "__pycache__")]
        for fn in filenames:
            if os.path.splitext(fn)[1].lower() not in IMAGE_EXTS:
                continue
            abspath = os.path.join(dirpath, fn)
            rel = os.path.relpath(abspath, FX_ROOT).replace(os.sep, "/")
            found.add(rel)
    return found


def is_ignored(rel, ignore_patterns):
    """rel 是否命中 ignore 列表。支持前缀目录（"oga/"）和 glob（"*_tmp.png"）。"""
    for pat in ignore_patterns:
        pat = str(pat).strip()
        if not pat:
            continue
        if pat.endswith("/"):
            if rel.startswith(pat):
                return True
        elif fnmatch.fnmatch(rel, pat) or fnmatch.fnmatch(rel, pat + "/*"):
            return True
    return False


# ============================================================ 条目 → 文件

def _norm_file(entry):
    """条目里的 file 归一成相对 ROOT 的路径（去掉 res://assets/fx/ 前缀）。"""
    f = str(entry.get("file", "")).strip()
    if not f:
        return ""
    for pre in ("res://assets/fx/", "res:///assets/fx/"):
        if f.startswith(pre):
            return f[len(pre):]
    if f.startswith("res://"):
        return f
    return f.lstrip("/")


def entry_files(entry):
    """一个条目「声称覆盖」的磁盘文件列表。

    frames 模式支持两种写法：
      · file 带 %02d 占位 → 按 1..N 展开
      · file 指向目录 / 或写了 dir 字段 → 目录内图片排序取前 N 张
    返回 (expected_files, is_frames)。
    """
    rel = _norm_file(entry)
    mode = str(entry.get("mode", "texture")).strip().lower()
    n = int(entry.get("frames", 0) or 0)

    if mode == "frames" and n > 0:
        if "%" in rel:
            return [rel % i for i in range(1, n + 1)], True
        # 目录模式
        d = str(entry.get("dir", "")).strip()
        base = (d or rel).rstrip("/")
        absdir = os.path.join(FX_ROOT, base.replace("/", os.sep))
        if os.path.isdir(absdir):
            names = sorted(
                fn for fn in os.listdir(absdir)
                if os.path.splitext(fn)[1].lower() in IMAGE_EXTS
            )
            return [base + "/" + fn for fn in names[:n]], True
        return ([rel] if rel else []), True

    return ([rel] if rel else []), False


def build_index(entries):
    """key → entry；同时收集重复 key。"""
    index = {}
    dups = []
    for e in entries:
        k = str(e.get("key", "")).strip()
        if not k:
            continue
        if k in index:
            dups.append(k)
        index[k] = e
    return index, dups


# ============================================================ 校验

def collect_problems(data, disk):
    """把不一致项算出来。返回 (missing, unregistered, structural)。

    missing      : key → 缺失的文件相对路径列表
    unregistered : 盘上有、但没有任何条目覆盖、也没被 ignore 的路径
    structural   : 与磁盘无关的结构性问题（重复 key / 非法 mode / 命名不规范 …）
    """
    entries = data.get("entries", [])
    ignore = data.get("ignore", [])
    index, dups = build_index(entries)

    missing = {}
    covered = set()
    structural = []

    for k in dups:
        structural.append(("DUP_KEY", k, "manifest 里出现了不止一次"))
    for k, e in index.items():
        if not KEY_RE.match(k):
            structural.append(("BAD_KEY", k,
                               "key 不符合 <类别>_<元素或国家>_<序号> 小写下划线规范"))
        mode = str(e.get("mode", "texture")).strip().lower()
        if mode not in VALID_MODES:
            structural.append(("BAD_MODE", k, "mode=%r，只能是 texture 或 frames" % mode))
            continue
        files, is_frames = entry_files(e)
        if not files:
            structural.append(("EMPTY_FILE", k, "file 为空"))
            continue
        absent = [f for f in files if f not in disk]
        if absent:
            missing[k] = absent
        covered.update(files)
        if is_frames:
            n = int(e.get("frames", 0) or 0)
            if n <= 0:
                structural.append(("BAD_FRAMES", k, "frames 模式下 frames 必须 > 0"))
            if float(e.get("fps", 0) or 0) <= 0:
                structural.append(("BAD_FPS", k, "frames 模式下 fps 必须 > 0"))

    unregistered = sorted(
        f for f in disk
        if f not in covered and not is_ignored(f, ignore)
    )
    return missing, unregistered, structural


# ============================================================ 输出

def print_problems(missing, unregistered, structural, verbose=True):
    total = len(missing) + len(unregistered) + len(structural)
    if verbose:
        print("=" * 62)
        print("特效素材清单体检：assets/fx/manifest.json")
        print("-" * 62)

    for code, k, msg in structural:
        print("  [结构性] %-12s %-28s %s" % (code, k, msg))

    if missing:
        print("  [登记了但文件缺失] %d 个 key" % len(missing))
        for k in sorted(missing):
            for f in missing[k]:
                print("      %-28s -> %s" % (k, f))

    if unregistered:
        print("  [文件存在但没登记] %d 个文件" % len(unregistered))
        for f in unregistered:
            print("      %s" % f)

    if verbose:
        print("-" * 62)
        if total == 0:
            print("  OK：清单与磁盘完全一致")
        else:
            print("  共 %d 处不一致" % total)
        print("=" * 62)
    return total


# ============================================================ 三个模式

def cmd_scan():
    data = read_manifest()
    disk = scan_disk()
    missing, unregistered, structural = collect_problems(data, disk)
    total = print_problems(missing, unregistered, structural)
    print("SCAN keys=%d files=%d problems=%d"
          % (len(data.get("entries", [])), len(disk), total))
    return EXIT_OK  # --scan 是报告，不是门禁


def _derive_key(rel):
    """文件名 → key：去扩展名、全小写、非字母数字转下划线。"""
    stem = os.path.splitext(os.path.basename(rel))[0].lower()
    key = re.sub(r"[^a-z0-9]+", "_", stem).strip("_")
    return key or "unnamed"


def cmd_init():
    data = read_manifest()
    disk = scan_disk()
    ignore = data.get("ignore", [])
    entries = data.get("entries", [])
    index, _ = build_index(entries)

    # 已被任何条目覆盖的文件（含 frames 展开）不再重复登记
    covered = set()
    for e in entries:
        files, _ = entry_files(e)
        covered.update(files)

    by_key = set(k for k in index.keys())
    added = []
    for rel in sorted(disk):
        if rel in covered or is_ignored(rel, ignore):
            continue
        key = _derive_key(rel)
        # key 撞了就在后面挂序号，避免静默覆盖别人的条目
        base, n = key, 2
        while key in by_key:
            key = "%s_%d" % (base, n)
            n += 1
        entry = {
            "key": key,
            "file": rel,
            "mode": "texture",
            "anchor": "center",
            "note": "auto: 由 --init 登记，待补 note",
        }
        entries.append(entry)
        by_key.add(key)
        added.append((key, rel))

    if not added:
        print("INIT nothing to add（清单已覆盖全部磁盘文件）")
        return EXIT_OK

    data["entries"] = entries
    write_manifest(data)
    print("INIT 新增 %d 条：" % len(added))
    for k, rel in added:
        print("      %-28s <- %s" % (k, rel))
    print("已写入 %s" % MANIFEST)
    return EXIT_OK


def cmd_check():
    data = read_manifest()
    disk = scan_disk()
    missing, unregistered, structural = collect_problems(data, disk)
    total = print_problems(missing, unregistered, structural)
    print("CHECK keys=%d files=%d problems=%d" % (len(data.get("entries", [])), len(disk), total))
    if total:
        print("FAIL")
        return EXIT_BAD
    print("PASS")
    return EXIT_OK


def main(argv):
    ap = argparse.ArgumentParser(
        description="特效贴图素材清单工具（assets/fx/manifest.json）",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog=__doc__,
    )
    g = ap.add_mutually_exclusive_group(required=True)
    g.add_argument("--scan", action="store_true", help="只报告不一致项，exit 0")
    g.add_argument("--init", action="store_true", help="把未登记文件补进 manifest")
    g.add_argument("--check", action="store_true", help="一致性门禁，不一致 exit 1")
    args = ap.parse_args(argv)

    if not os.path.isdir(FX_ROOT):
        print("找不到素材目录：%s" % FX_ROOT, file=sys.stderr)
        return EXIT_BAD

    if args.scan:
        return cmd_scan()
    if args.init:
        return cmd_init()
    return cmd_check()


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
