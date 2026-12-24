#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""《共鸣卡牌战》3 分钟宣传片生成脚本（可重跑）。

做什么
------
1. 读取 data/tables/*.json 的实际数量与名称（827 卡 / 170 单位 / 1386 特效 / 46 kind / 7 国 / 9 章 / 5 AI 流派）。
2. 用 Pillow 以 1280x720@24fps 逐帧绘制：截图 Ken-Burns、图形化卖点卡、中文字幕条、章节标记、进度条。
3. 用 numpy 合成一条 180 秒的轻量氛围配乐（原创、无采样、无人声），写成 WAV。
4. 用 ffmpeg 管道编码 H.264 (yuv420p) + AAC，输出 store/promo_3min.mp4。
5. 另绘 store/promo_poster.png (1920x1080)。

用法
----
    python tools/gen_promo_video.py                 # 完整生成（视频 + 封面 + 配乐）
    python tools/gen_promo_video.py --poster-only   # 只生成封面
    python tools/gen_promo_video.py --preview 2,9,22,66,78,105,150,176
                                                     # 只抽若干秒的成片预览帧到 logs/promo_video/

依赖：Python 3.10+ / Pillow / numpy / ffmpeg（PATH）/ Windows 字体 msyh.ttc、msyhbd.ttc、simkai.ttf、bahnschrift.ttf。
只读取 src/data/assets/tools 之外的数据与素材；只写 store/、logs/promo_video/。
"""
from __future__ import annotations

import argparse
import json
import math
import os
import random
import subprocess
import sys
import time
import wave
from functools import lru_cache
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont


ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "logs" / "promo_video"
STORE = ROOT / "store"
W, H = 1280, 720
FPS = 24
DURATION = 180.0

F_BOLD = "C:/Windows/Fonts/msyhbd.ttc"
F_REG = "C:/Windows/Fonts/msyh.ttc"
F_LIGHT = "C:/Windows/Fonts/msyhl.ttc"
F_KAI = "C:/Windows/Fonts/simkai.ttf"
F_NUM = "C:/Windows/Fonts/bahnschrift.ttf"

WHITE = (246, 248, 252, 255)
MUTED = (166, 180, 200, 255)
GOLD = (238, 196, 116, 255)
GOLD_L = (255, 226, 168, 255)
CYAN = (100, 214, 255, 255)
RED = (255, 118, 98, 255)
GREEN = (142, 222, 102, 255)
PURPLE = (188, 162, 255, 255)

ELEM_COLOR = {
    "fire": (255, 112, 78),
    "water": (74, 168, 255),
    "lightning": (186, 130, 255),
    "ice": (146, 225, 255),
    "wind": (98, 222, 190),
    "geo": (255, 202, 92),
    "dendro": (142, 222, 102),
    "none": (170, 180, 190),
}
ELEM_CN = {"fire": "火", "water": "水", "lightning": "雷", "ice": "冰", "wind": "风", "geo": "岩", "dendro": "草"}
ELEM_ORDER = ["fire", "water", "lightning", "ice", "wind", "geo", "dendro"]

NATION_ORDER = ["mondstadt", "liyue", "inazuma", "sumeru", "fontaine", "natlan", "snezhnaya"]
NATION_COLOR = {
    "mondstadt": (98, 222, 190),
    "liyue": (255, 202, 92),
    "inazuma": (186, 130, 255),
    "sumeru": (142, 222, 102),
    "fontaine": (74, 168, 255),
    "natlan": (255, 112, 78),
    "snezhnaya": (146, 225, 255),
}
AI_CN = {
    "aggressive": ("快攻", (255, 118, 98)),
    "midrange": ("中速", (238, 196, 116)),
    "control": ("控制", (100, 170, 255)),
    "combo": ("连携", (188, 162, 255)),
    "reactive": ("反制", (100, 214, 255)),
}
BASE_ORDER = ["蒸发", "融化", "超载", "超导", "感电", "冻结", "扩散", "结晶", "燃烧", "绽放", "激化"]
BASE_ACCENT = {
    "蒸发": "fire", "融化": "fire", "超载": "fire", "超导": "ice", "感电": "lightning",
    "冻结": "ice", "扩散": "wind", "结晶": "geo", "燃烧": "dendro", "绽放": "dendro", "激化": "dendro",
}
TIER_ORDER = ["月感电", "月绽放", "月结晶", "星超导", "星扩散"]

A: dict = {}


# ----------------------------------------------------------------------------
# 基础工具
# ----------------------------------------------------------------------------
@lru_cache(maxsize=256)
def font(path: str, size: int):
    try:
        return ImageFont.truetype(path, size)
    except Exception:
        return ImageFont.load_default()


def fb(s):
    return font(F_BOLD, s)


def fr(s):
    return font(F_REG, s)


def fl(s):
    return font(F_LIGHT, s)


def fk(s):
    return font(F_KAI, s)


def fn(s):
    return font(F_NUM, s)


def clamp(x, a=0.0, b=1.0):
    return max(a, min(b, x))


def smooth(x):
    x = clamp(x)
    return x * x * (3 - 2 * x)


def ease_out(x):
    x = clamp(x)
    return 1 - (1 - x) ** 3


def lerp(a, b, t):
    return a + (b - a) * t


def rgba(c, a=255):
    return (int(c[0]), int(c[1]), int(c[2]), int(a))


def with_alpha(layer, a):
    if a >= 0.999:
        return layer
    if a <= 0.004:
        return None
    out = layer.copy()
    out.putalpha(layer.getchannel("A").point(lambda v: int(v * a)))
    return out


def comp(frame, layer, x=0, y=0, a=1.0):
    if layer is None or a <= 0.004:
        return
    lay = layer if a >= 0.999 else with_alpha(layer, a)
    if lay is not None:
        frame.alpha_composite(lay, (int(round(x)), int(round(y))))


def T(draw, xy, text, f, fill=WHITE, anchor="la", shadow=False, stroke=0, stroke_fill=None):
    if shadow:
        draw.text((xy[0], xy[1] + 3), text, font=f, fill=(0, 0, 0, 180), anchor=anchor,
                  stroke_width=stroke, stroke_fill=(0, 0, 0, 180))
    draw.text(xy, text, font=f, fill=fill, anchor=anchor, stroke_width=stroke, stroke_fill=stroke_fill)


def spaced_text(layer, center_x, y, text, f, fill=WHITE, tracking=0, shadow=False):
    d = ImageDraw.Draw(layer)
    widths = [d.textlength(ch, font=f) for ch in text]
    total = sum(widths) + tracking * (len(text) - 1)
    x = center_x - total / 2
    if shadow:
        xx = x
        for ch, w in zip(text, widths):
            d.text((xx, y + 3), ch, font=f, fill=(0, 0, 0, 170))
            xx += w + tracking
    for ch, w in zip(text, widths):
        d.text((x, y), ch, font=f, fill=fill)
        x += w + tracking
    return total


def radial_glow(w, h, cx, cy, radius, color, max_alpha=160):
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    dist = np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2)
    a = (np.clip(1 - dist / max(1.0, radius), 0, 1) ** 2 * max_alpha).astype(np.uint8)
    arr = np.zeros((h, w, 4), dtype=np.uint8)
    arr[..., 0], arr[..., 1], arr[..., 2] = color
    arr[..., 3] = a
    return Image.fromarray(arr, "RGBA")


def add_shadow(layer, box, radius, blur=16, dy=8, alpha=160):
    sh = Image.new("RGBA", layer.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(sh)
    x0, y0, x1, y1 = box
    d.rounded_rectangle([x0, y0 + dy, x1, y1 + dy], radius=radius, fill=(0, 0, 0, alpha))
    sh = sh.filter(ImageFilter.GaussianBlur(blur))
    layer.alpha_composite(sh)


def make_gradient(w, h, c_top, c_bot):
    arr = np.zeros((h, w, 4), dtype=np.uint8)
    for i in range(h):
        k = i / max(1, h - 1)
        arr[i, :, 0] = int(lerp(c_top[0], c_bot[0], k))
        arr[i, :, 1] = int(lerp(c_top[1], c_bot[1], k))
        arr[i, :, 2] = int(lerp(c_top[2], c_bot[2], k))
        arr[i, :, 3] = 255
    return Image.fromarray(arr, "RGBA")


def rounded_mask(w, h, radius):
    m = Image.new("L", (w, h), 0)
    ImageDraw.Draw(m).rounded_rectangle([0, 0, w - 1, h - 1], radius=radius, fill=255)
    return m


def panel_bg(w, h, radius=20, fill=(10, 17, 32, 226), outline=(238, 196, 116, 70), width=2):
    lay = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(lay)
    d.rounded_rectangle([0, 0, w - 1, h - 1], radius=radius, fill=fill, outline=outline, width=width)
    return lay


def chip_layer(text, size=18, fill=(10, 18, 34, 210), color=GOLD_L, outline=(238, 196, 116, 90),
               bold=True, padx=16, pady=8):
    f = fb(size) if bold else fr(size)
    tmp = ImageDraw.Draw(Image.new("RGBA", (10, 10)))
    tw = int(tmp.textlength(text, font=f))
    w, h = tw + padx * 2, size + pady * 2 + 4
    lay = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(lay)
    d.rounded_rectangle([0, 0, w - 1, h - 1], radius=h // 2, fill=fill, outline=outline, width=1)
    T(d, (w // 2, h // 2 - 1), text, f, color, anchor="mm")
    return lay


def make_caption_layer(main, sub):
    lh = 190
    layer = Image.new("RGBA", (W, lh), (0, 0, 0, 0))
    arr = np.zeros((lh, W, 4), dtype=np.uint8)
    arr[..., 0], arr[..., 1], arr[..., 2] = 4, 8, 16
    arr[..., 3] = (np.linspace(0, 1, lh) ** 1.15 * 232).astype(np.uint8)[:, None]
    layer.alpha_composite(Image.fromarray(arr, "RGBA"))
    d = ImageDraw.Draw(layer)
    d.rounded_rectangle([62, 52, W - 62, lh - 14], radius=24, fill=(7, 12, 24, 192),
                        outline=(238, 196, 116, 85), width=2)
    size = 32
    while d.textlength(main, font=fb(size)) > 1132 and size > 23:
        size -= 1
    T(d, (W // 2, 85), main, fb(size), WHITE, anchor="mm", shadow=True)
    ss = 19
    while d.textlength(sub, font=fr(ss)) > 1124 and ss > 14:
        ss -= 1
    T(d, (W // 2, 137), sub, fr(ss), (236, 204, 140, 255), anchor="mm")
    return layer


def make_chrome_layer(label):
    layer = Image.new("RGBA", (W, 84), (0, 0, 0, 0))
    arr = np.zeros((84, W, 4), dtype=np.uint8)
    arr[..., 0], arr[..., 1], arr[..., 2] = 4, 8, 16
    arr[..., 3] = (np.linspace(150, 0, 84)).astype(np.uint8)[:, None]
    layer.alpha_composite(Image.fromarray(arr, "RGBA"))
    d = ImageDraw.Draw(layer)
    d.polygon([(32, 29), (40, 21), (48, 29), (40, 37)], fill=GOLD)
    T(d, (58, 15), "共鸣卡牌战", fb(21), WHITE)
    d.line([(196, 30), (232, 30)], fill=(238, 196, 116, 170), width=2)
    T(d, (W - 38, 26), label, fb(18), (212, 222, 236, 255), anchor="rm")
    return layer


def make_card_piece(card_id, w, h, angle=0.0, shadow=True, english=False, radius=12, border=True):
    key = ("card", card_id, w, h, angle, shadow, english, radius, border)
    if key in A.setdefault("_card_cache", {}):
        return A["_card_cache"][key]
    folder = "cards_full_en" if english else "cards_full"
    p = ROOT / "assets" / folder / f"{card_id}.webp"
    if not p.exists():
        p = ROOT / "assets" / folder / f"{card_id}.png"
    src = Image.open(p).convert("RGB").resize((w, h), Image.LANCZOS).convert("RGBA")
    src.putalpha(rounded_mask(w, h, radius))
    if border:
        dd = ImageDraw.Draw(src)
        dd.rounded_rectangle([0, 0, w - 1, h - 1], radius=radius, outline=(238, 196, 116, 120), width=2)
    pad = 44
    base = Image.new("RGBA", (w + pad * 2, h + pad * 2), (0, 0, 0, 0))
    if shadow:
        sh = Image.new("RGBA", base.size, (0, 0, 0, 0))
        ImageDraw.Draw(sh).rounded_rectangle([pad + 6, pad + 12, pad + w + 6, pad + h + 12],
                                             radius=radius + 2, fill=(0, 0, 0, 180))
        base.alpha_composite(sh.filter(ImageFilter.GaussianBlur(11)))
    base.alpha_composite(src, (pad, pad))
    if abs(angle) > 0.01:
        base = base.rotate(angle, resample=Image.BICUBIC, expand=True)
    A["_card_cache"][key] = base
    return base


def place_center(frame, layer, cx, cy, a=1.0):
    comp(frame, layer, cx - layer.width / 2, cy - layer.height / 2, a)


def make_screenshot_panel(src_id, w, h, t, dur, zoom0=1.0, zoom1=1.06, pan=(0.0, 0.0), radius=16):
    src = A["shots"][src_id]
    sw, sh = src.size
    ta = w / h
    if sw / sh > ta:
        ch = sh
        cw = sh * ta
    else:
        cw = sw
        ch = sw / ta
    k = ease_out(clamp(t / max(0.01, dur)))
    z = lerp(zoom0, zoom1, k)
    cw2, ch2 = cw / z, ch / z
    cx = sw / 2 + pan[0] * (sw - cw2) / 2
    cy = sh / 2 + pan[1] * (sh - ch2) / 2
    im = src.resize((w, h), Image.BILINEAR, box=(cx - cw2 / 2, cy - ch2 / 2, cx + cw2 / 2, cy + ch2 / 2))
    im = im.convert("RGBA")
    im.putalpha(rounded_mask(w, h, radius))
    ImageDraw.Draw(im).rounded_rectangle([0, 0, w - 1, h - 1], radius=radius,
                                         outline=(238, 196, 116, 95), width=2)
    return im


# ----------------------------------------------------------------------------
# 数据（全部以仓库当前 JSON 为准）
# ----------------------------------------------------------------------------
def load_data():
    cards = json.loads((ROOT / "data/tables/cards.json").read_text(encoding="utf-8"))["cards"]
    effects = json.loads((ROOT / "data/tables/effects.json").read_text(encoding="utf-8"))["effects"]
    reactions = json.loads((ROOT / "data/tables/reactions.json").read_text(encoding="utf-8"))
    nations = json.loads((ROOT / "data/tables/nations.json").read_text(encoding="utf-8"))["nations"]
    aiw = json.loads((ROOT / "data/tables/ai_weights.json").read_text(encoding="utf-8"))
    story = json.loads((ROOT / "data/tables/story_chapters.json").read_text(encoding="utf-8"))
    by_id = {c["id"]: c for c in cards}
    d = {
        "cards": cards, "by_id": by_id, "effects": effects, "reactions": reactions,
        "nations": {n["id"]: n for n in nations}, "profiles": list(aiw["profiles"].keys()),
        "chapters": story["chapters"], "story": story,
        "n_cards": len(cards), "n_units": sum(1 for c in cards if c.get("type") == "unit"),
        "n_effects": len(effects), "n_kinds": len({e.get("kind") for e in effects}),
        # 主菜单 _list_deck_paths() 的规则：data/decks/deck_*.json 是玩家可选预设牌组；
        # enemy_*.json 与 player_deck.json 是敌方/兜底牌组，不计入预设套数。
        "n_nations": len(nations), "n_decks": len(list((ROOT / "data/decks").glob("deck_*.json"))),
        "n_chapters": len(story["chapters"]),
    }
    # 基础反应配对文案由 reactions.json 自动推导
    pairs = reactions["reactions"]
    def pair_text(name):
        ks = [k for k, v in pairs.items() if v.get("name") == name]
        if len(ks) == 1:
            a, b = ks[0].split("+")
            return f"{ELEM_CN[a]} + {ELEM_CN[b]}"
        # 多配对反应（扩散 / 结晶）：找出每条配对都包含的共同元素作为基底
        sets = [set(k.split("+")) for k in ks]
        common = set.intersection(*sets)
        union = set.union(*sets)
        if len(common) == 1:
            base = next(iter(common))
            others = [e for e in ELEM_ORDER if e in union and e != base]
            return f"{ELEM_CN[base]} + " + "/".join(ELEM_CN[e] for e in others)
        a, b = ks[0].split("+")
        return f"{ELEM_CN[a]} + {ELEM_CN[b]}"
    d["base_pair_text"] = {n: pair_text(n) for n in BASE_ORDER}
    tiered = reactions["tiered"]
    tiers = []
    by_name = {v.get("name"): v for v in tiered.values() if isinstance(v, dict)}
    for n in TIER_ORDER:
        v = by_name.get(n)
        if v is not None:
            a, b = v["base_key"].split("+")
            tiers.append({"name": n, "pair": f"{ELEM_CN[a]} + {ELEM_CN[b]}", "base": v.get("base_name", ""),
                          "tier": v.get("tier", "lunar")})
    d["tiers"] = tiers
    return d


def build_bg(w=W, h=H):
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    nx, ny = xx / max(1, w - 1), yy / max(1, h - 1)
    c1 = np.array([7, 12, 25], dtype=np.float32)
    c2 = np.array([19, 23, 45], dtype=np.float32)
    grad = c1[None, None, :] * (1 - ny[..., None]) + c2[None, None, :] * ny[..., None]
    sx, sy = w / 1280.0, h / 720.0
    for cx, cy, sig, col, amt in [
        (170 * sx, 90 * sy, 360 * sx, (30, 110, 150), 0.30),
        (1130 * sx, 650 * sy, 380 * sx, (150, 95, 40), 0.24),
        (980 * sx, 60 * sy, 300 * sx, (80, 60, 140), 0.20),
        (520 * sx, 420 * sy, 420 * sx, (24, 44, 82), 0.22),
    ]:
        g = np.exp(-(((xx - cx) ** 2 + (yy - cy) ** 2) / (2 * sig * sig)))[..., None]
        grad += g * np.array(col, dtype=np.float32) * amt
    tex_path = ROOT / "assets/ui/bg_menu.png"
    if tex_path.exists():
        tex = np.asarray(Image.open(tex_path).convert("RGB").resize((w, h), Image.LANCZOS), dtype=np.float32)
        lum = tex.mean(axis=2, keepdims=True)
        grad += (lum - 90) * 0.11
    vig = 1 - 0.55 * (((nx - 0.5) * 1.25) ** 2 + ((ny - 0.5) * 1.1) ** 2)
    grad *= np.clip(vig, 0.42, 1.0)[..., None]
    rng = np.random.default_rng(7)
    grad += rng.normal(0, 2.0, grad.shape)
    img = Image.fromarray(np.clip(grad, 0, 255).astype(np.uint8), "RGB").convert("RGBA")
    stars = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    sd = ImageDraw.Draw(stars)
    for _ in range(90):
        x, y = int(rng.integers(10, w - 10)), int(rng.integers(10, h - 10))
        r = int(rng.integers(1, 3))
        a = int(rng.integers(35, 110))
        sd.ellipse([x - r, y - r, x + r, y + r], fill=(255, 232, 190, a))
    img.alpha_composite(stars)
    return img


def build_particles():
    rng = random.Random(20261225)
    cols = [(255, 214, 150), (130, 220, 255), (255, 245, 230)]
    sizes = [5, 7, 10, 14]
    levels = [45, 85, 125, 165]
    sprites = {}
    for ci, col in enumerate(cols):
        for si, sz in enumerate(sizes):
            for ai, al in enumerate(levels):
                sp = radial_glow(sz, sz, sz / 2, sz / 2, sz / 2 + 1, col, al)
                sprites[(si, ai, ci)] = sp
    parts = []
    for i in range(26):
        parts.append({
            "x": rng.uniform(0, W), "y": rng.uniform(0, H),
            "vx": rng.uniform(-6, 9), "vy": rng.uniform(-18, -5),
            "si": rng.randrange(len(sizes)), "ci": rng.randrange(len(cols)),
            "ph": rng.uniform(0, 6.28), "w": rng.uniform(0.5, 1.6),
        })
    return parts, sprites


def bg_frame(t):
    f = A["bg"].copy()
    parts, sprites = A["particles"]
    for p in parts:
        x = (p["x"] + p["vx"] * t) % (W + 30) - 15
        y = (p["y"] + p["vy"] * t) % (H + 30) - 15
        ai = int(clamp(0.5 + 0.5 * math.sin(p["ph"] + t * p["w"]), 0, 0.999) * 4)
        comp(f, sprites[(p["si"], ai, p["ci"])], x, y)
    return f


# ----------------------------------------------------------------------------
# 各镜头静态素材（预渲染）
# ----------------------------------------------------------------------------
def prepare_common():
    A["D"] = load_data()
    A["bg"] = build_bg()
    A["particles"] = build_particles()
    A["black"] = [Image.new("RGBA", (W, H), (0, 0, 0, i)) for i in range(33)]
    A["masks"] = {}

    shots = {
        "battle_show": "logs/showcase_final.png",
        "battle_store": "store/screenshots/03_battle.png",
        "drag": "logs/arrow_valid_fresh.png",
        "reaction": "logs/dbg_reaction_name.png",
        "story": "logs/story_screen.png",
        "deckbuilder": "store/screenshots/02_deckbuilder.png",
        "workshop": "logs/qa_ui/workshop.png",
        "lab": "logs/qa_ui/mechanic_lab.png",
        "tutorial": "logs/tutorial_step2.png",
        "pvp": "logs/qa_ui/pvp.png",
        "menu": "logs/qa_ui/main_menu.png",
    }
    A["shots"] = {}
    for k, rel in shots.items():
        im = Image.open(ROOT / rel).convert("RGB")
        A["shots"][k] = im
    A["elem_icon"] = {}
    for e in ELEM_ORDER:
        p = ROOT / "assets/ui/elem" / f"{e}.png"
        if p.exists():
            ic = Image.open(p).convert("RGBA")
            A["elem_icon"][e] = ic.resize((36, 36), Image.LANCZOS)
    A["nation_icon"] = {}
    for n in NATION_ORDER:
        p = ROOT / "assets/ui/nation" / f"{n}.png"
        if p.exists():
            ic = Image.open(p).convert("RGBA")
            A["nation_icon"][n] = ic

    # 元素法球
    A["orbs"] = {}
    for e in ELEM_ORDER:
        col = ELEM_COLOR[e]
        sz = 84
        lay = Image.new("RGBA", (sz, sz), (0, 0, 0, 0))
        lay.alpha_composite(radial_glow(sz, sz, sz / 2, sz / 2, sz / 2, col, 150))
        d = ImageDraw.Draw(lay)
        d.ellipse([16, 16, sz - 16, sz - 16], fill=(8, 14, 28, 242), outline=rgba(col, 255), width=3)
        ic = A["elem_icon"].get(e)
        if ic is not None:
            ic2 = ic.resize((38, 38), Image.LANCZOS)
            lay.alpha_composite(ic2, ((sz - 38) // 2, (sz - 38) // 2))
        A["orbs"][e] = lay

    # 顶部章节条
    sections = [(0.0, "序章 · 共鸣"), (12.0, "01 / 04 · 核心玩法"), (50.0, "02 / 04 · 元素反应"),
                (84.0, "03 / 04 · 内容与系统"), (156.0, "04 / 04 · 加入战场")]
    A["sections"] = sections
    A["chrome"] = {label: make_chrome_layer(label) for _, label in sections}


def section_label_at(t):
    lab = A["sections"][0][1]
    for st, lb in A["sections"]:
        if t >= st:
            lab = lb
    return lab


def prepare_s01():
    # 标题层
    title = Image.new("RGBA", (W, 240), (0, 0, 0, 0))
    mask = Image.new("L", (W, 240), 0)
    md = ImageDraw.Draw(mask)
    f = fb(104)
    text = "共鸣卡牌战"
    widths = [md.textlength(ch, font=f) for ch in text]
    tr = 12
    total = sum(widths) + tr * (len(text) - 1)
    x = (W - total) / 2
    for ch, w in zip(text, widths):
        md.text((x, 46), ch, font=f, fill=255)
        x += w + tr
    glow = Image.new("RGBA", (W, 240), (0, 0, 0, 0))
    gm = mask.filter(ImageFilter.GaussianBlur(22))
    gold_glow = Image.new("RGBA", (W, 240), (255, 190, 90, 0))
    gold_glow.putalpha(gm.point(lambda v: int(v * 0.85)))
    title.alpha_composite(gold_glow)
    # 文字渐变填充（白 → 暖金）
    grad = Image.new("RGBA", (W, 240), (0, 0, 0, 0))
    arr = np.zeros((240, W, 4), dtype=np.uint8)
    yy = np.linspace(0, 1, 240)[:, None]
    arr[..., 0] = 255
    arr[..., 1] = (246 - 26 * yy).astype(np.uint8)
    arr[..., 2] = (232 - 90 * yy).astype(np.uint8)
    arr[..., 3] = 255
    grad = Image.fromarray(arr, "RGBA")
    # 阴影
    shadow = Image.new("RGBA", (W, 240), (0, 0, 0, 0))
    sh = Image.new("RGBA", (W, 240), (0, 0, 0, 0))
    sh.putalpha(mask.point(lambda v: int(v * 0.75)))
    shadow.alpha_composite(sh, (0, 5))
    title.alpha_composite(shadow)
    grad.putalpha(mask)
    title.alpha_composite(grad)
    A["s01_title"] = title

    small = Image.new("RGBA", (W, 200), (0, 0, 0, 0))
    spaced_text(small, W / 2, 8, "REACTION CARD BATTLER", fb(21), (186, 202, 224, 255), tracking=8)
    d = ImageDraw.Draw(small)
    d.line([(W // 2 - 120, 52), (W // 2 - 16, 52)], fill=(238, 196, 116, 150), width=2)
    d.line([(W // 2 + 16, 52), (W // 2 + 120, 52)], fill=(238, 196, 116, 150), width=2)
    d.polygon([(W // 2, 45), (W // 2 + 7, 52), (W // 2, 59), (W // 2 - 7, 52)], fill=GOLD)
    T(d, (W // 2, 78), "回合制 · 元素反应 · 卡牌战棋", fb(30), (238, 214, 168, 255), anchor="ma", shadow=True)
    A["s01_small"] = small

    # 轨道环
    ring = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    rd = ImageDraw.Draw(ring)
    rd.ellipse([640 - 355, 300 - 140, 640 + 355, 300 + 140], outline=(238, 196, 116, 55), width=2)
    rd.ellipse([640 - 250, 300 - 98, 640 + 250, 300 + 98], outline=(100, 214, 255, 35), width=1)
    A["s01_ring"] = ring
    A["s01_glow"] = radial_glow(W, H, 640, 300, 560, (160, 110, 45), 75)


def s01(t, dur):
    f = bg_frame(t)
    comp(f, A["s01_glow"], 0, 0, 0.75 + 0.15 * math.sin(t * 0.8))
    comp(f, A["s01_ring"], 0, 0, smooth(t / 1.2))
    # 元素法球轨道
    for i, e in enumerate(ELEM_ORDER):
        ang = -math.pi / 2 + i * 2 * math.pi / 7 + t * 0.11
        cx = 640 + 355 * math.cos(ang)
        cy = 300 + 140 * math.sin(ang)
        a = smooth((t - 0.35 - i * 0.09) / 0.45)
        place_center(f, A["orbs"][e], cx, cy, a)
    ta = smooth((t - 0.15) / 0.9)
    off = (1 - ease_out(clamp((t - 0.15) / 1.1))) * 18
    comp(f, A["s01_title"], 0, 140 + off, ta)
    comp(f, A["s01_small"], 0, 388, smooth((t - 0.9) / 0.8))
    return f


def prepare_s02():
    stage = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(stage)
    T(d, (64, 102), "回合制 · 元素反应 · 卡牌战棋", fb(22), GOLD)
    T(d, (60, 138), "共鸣卡牌战", fb(76), WHITE, shadow=True)
    T(d, (66, 238), "三条阵线，七种元素，八百余张卡牌。", fb(26), (214, 224, 238, 255))
    items = [
        ("回合制战棋", "三条阵线：部署、推进、攻击，直取敌方总部。", CYAN),
        ("元素反应", "七元素附着，11 类基础反应 + 5 种星 / 月升级。", GOLD),
        ("数据驱动", "Godot 4.7.2 · JSON 数据表 · 中 / 英双语。", GREEN),
    ]
    for i, (h1, desc, col) in enumerate(items):
        y = 316 + i * 76
        d.ellipse([68, y + 9, 84, y + 25], fill=rgba(col, 255))
        T(d, (98, y), h1, fb(27), WHITE)
        T(d, (98, y + 34), desc, fr(18), MUTED)
    # 底部小徽章
    x = 64
    for txt in ["Godot 4.7.2", "800+ 张卡", "数据驱动", "中 / 英双语"]:
        c = chip_layer(txt, 17)
        comp(stage, c, x, 528)
        x += c.width + 10
    A["s02_static"] = stage

    # 右侧扇形卡面（5 张）
    fan = [
        ("g085", 742, 350, -16, 0.00),
        ("g084", 818, 338, -8, 0.08),
        ("g080", 900, 322, 0, 0.16),
        ("g060", 982, 338, 8, 0.24),
        ("g066", 1058, 354, 16, 0.32),
    ]
    A["s02_cards"] = []
    for cid, cx, cy, ang, delay in fan:
        A["s02_cards"].append((make_card_piece(cid, 212, 318, ang), cx, cy, delay))
    A["s02_glow"] = radial_glow(W, H, 900, 330, 480, (140, 95, 40), 85)


def s02(t, dur):
    f = bg_frame(t)
    comp(f, A["s02_glow"], 0, 0, 0.8 + 0.1 * math.sin(t * 0.7))
    comp(f, A["s02_static"], 0, 0, smooth(t / 0.6))
    # 先画中间，再画两侧（扇形层次）
    order = [2, 1, 3, 0, 4]
    for i in order:
        layer, cx, cy, delay = A["s02_cards"][i]
        a = smooth((t - 0.2 - delay) / 0.7)
        off = (1 - ease_out(clamp((t - 0.2 - delay) / 0.8))) * 36
        place_center(f, layer, cx, cy + off + math.sin(t * 0.7 + i) * 3.0, a)
    return f


def prepare_s03():
    stage = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    # 底部/顶部压暗，让 chrome 与 caption 更清晰
    arr = np.zeros((H, W, 4), dtype=np.uint8)
    yy = np.arange(H)[:, None]
    arr[..., 3] = np.clip((yy - 380) / 340, 0, 1) * 190
    arr[..., 0:3] = (4, 8, 16)
    stage.alpha_composite(Image.fromarray(arr.astype(np.uint8), "RGBA"))
    d = ImageDraw.Draw(stage)
    tag = chip_layer("实战画面 · 三条阵线", 18)
    comp(stage, tag, 40, 92)
    T(d, (44, 136), "三条阵线，七种元素", fb(34), WHITE, shadow=True)
    T(d, (46, 180), "一场关于节奏与预判的博弈", fr(20), (232, 214, 176, 255), shadow=True)
    A["s03_stage"] = stage


def s03(t, dur):
    f = bg_frame(t)
    panel = make_screenshot_panel("battle_show", W, H, t, dur, 1.02, 1.09, pan=(0.25, 0.05), radius=0)
    f.alpha_composite(panel, (0, 0))
    comp(f, A["s03_stage"], 0, 0, smooth(t / 0.7))
    return f


def prepare_s04():
    stage = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    add_shadow(stage, (44, 88, 888, 566), 24, blur=18, dy=10, alpha=150)
    stage.alpha_composite(panel_bg(844, 478, 24, fill=(9, 16, 31, 224), outline=(238, 196, 116, 55)), (44, 88))
    d = ImageDraw.Draw(stage)
    # 三条阵线
    bands = [
        (116, 130, 850, 238, (255, 105, 85), "敌方支援线", "敌方部署与蓄势", (255, 105, 85, 26)),
        (116, 250, 850, 392, (238, 196, 116), "前线", "交战与推进的焦点", (238, 196, 116, 26)),
        (116, 404, 850, 532, (100, 190, 255), "我方支援线", "部署 · 蓄势 · 保护总部", (100, 190, 255, 24)),
    ]
    for x0, y0, x1, y1, col, name, sub, fillc in bands:
        d.rounded_rectangle([x0, y0, x1, y1], radius=18, fill=fillc, outline=rgba(col, 125), width=2)
        T(d, (x0 + 26, y0 + 16), name, fb(34 if name == "前线" else 27), rgba(col, 255), shadow=True)
        T(d, (x0 + 28, y0 + (74 if name == "前线" else 56)), sub, fr(18), (216, 224, 236, 255))
    # 总部徽章
    for y, label, col in [(162, "敌方总部", (255, 118, 98)), (438, "我方总部", (100, 214, 255))]:
        d.rounded_rectangle([682, y, 836, y + 48], radius=12, fill=(8, 14, 28, 235), outline=rgba(col, 170), width=2)
        T(d, (759, y + 23), label, fb(20), rgba(col, 255), anchor="mm")
    # 推进箭头（静态提示）
    T(d, (636, 398), "推进", fb(18), (238, 214, 168, 255), anchor="mm")
    d.polygon([(636, 414), (628, 404), (644, 404)], fill=GOLD)
    # 右列
    T(d, (930, 104), "核心玩法 01", fb(20), GOLD)
    T(d, (926, 134), "三条阵线", fb(46), WHITE, shadow=True)
    d.line([(930, 200), (1030, 200)], fill=GOLD, width=3)
    cols = [
        ("前线", "争夺交战权，推进攻势", GOLD),
        ("支援线", "部署单位，蓄势待发", CYAN),
        ("总部", "被击穿，即输掉对局", RED),
    ]
    for i, (h1, desc, col) in enumerate(cols):
        y = 248 + i * 98
        d.rounded_rectangle([930, y + 2, 936, y + 62], radius=3, fill=rgba(col, 255))
        T(d, (954, y - 2), h1, fb(29), rgba(col, 255))
        T(d, (954, y + 38), desc, fr(18), MUTED)
    A["s04_stage"] = stage
    A["chip_blue"] = chip_layer("我方单位", 17, fill=(12, 38, 58, 240), color=(160, 228, 255, 255),
                                outline=(100, 200, 255, 180), padx=14, pady=7)
    A["chip_red"] = chip_layer("敌方单位", 17, fill=(52, 20, 18, 240), color=(255, 190, 170, 255),
                               outline=(255, 118, 98, 180), padx=14, pady=7)


def s04(t, dur):
    f = bg_frame(t)
    comp(f, A["s04_stage"], 0, 0, smooth(t / 0.6))
    # 我方单位：从支援线推进到前线
    k1 = ease_out(clamp((t - 1.0) / 2.6))
    cy1 = lerp(472, 326, k1)
    place_center(f, A["chip_blue"], 400, cy1, smooth((t - 0.7) / 0.4))
    # 敌方单位：从敌方支援线压到前线
    k2 = ease_out(clamp((t - 4.4) / 2.4))
    cy2 = lerp(190, 340, k2)
    place_center(f, A["chip_red"], 590, cy2, smooth((t - 4.1) / 0.4))
    # 前线交汇闪光
    if 7.0 < t < 9.8:
        a = math.sin(clamp((t - 7.0) / 2.8) * math.pi)
        g = A["s04_flash"] if "s04_flash" in A else None
        if g is None:
            g = radial_glow(260, 160, 130, 80, 130, (255, 190, 110), 160)
            A["s04_flash"] = g
        comp(f, g, 495 - 130, 330 - 80, a)
    return f


def prepare_s05():
    stage = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    add_shadow(stage, (40, 96, 890, 574), 18, blur=16, dy=9, alpha=160)
    d = ImageDraw.Draw(stage)
    T(d, (920, 102), "核心玩法 02", fb(20), GOLD)
    T(d, (916, 130), "指挥点与行动", fb(40), WHITE, shadow=True)
    T(d, (920, 190), "每回合 +1 · 上限 12 · 回合开始回满", fr(18), (224, 210, 180, 255))
    steps = [
        ("01", "部署", "单位落到支援线"),
        ("02", "移动", "推进或调整站位"),
        ("03", "攻击", "选中单位与目标"),
        ("04", "结束回合", "把回合交给对手"),
    ]
    A["s05_step_pos"] = []
    for i, (num, h1, desc) in enumerate(steps):
        y = 240 + i * 78
        w = 318
        base = Image.new("RGBA", (w, 66), (0, 0, 0, 0))
        bd = ImageDraw.Draw(base)
        bd.rounded_rectangle([0, 0, w - 1, 65], radius=14, fill=(12, 20, 37, 228), outline=(238, 196, 116, 50), width=1)
        T(bd, (16, 33), num, fn(28), (238, 196, 116, 200), anchor="lm")
        T(bd, (64, 8), h1, fb(23), WHITE)
        T(bd, (64, 37), desc, fr(15), MUTED)
        act = Image.new("RGBA", (w, 66), (0, 0, 0, 0))
        ad = ImageDraw.Draw(act)
        ad.rounded_rectangle([0, 0, w - 1, 65], radius=14, fill=(38, 31, 20, 238), outline=GOLD, width=2)
        T(ad, (16, 33), num, fn(28), GOLD_L, anchor="lm")
        T(ad, (64, 8), h1, fb(23), GOLD_L)
        T(ad, (64, 37), desc, fr(15), (244, 228, 196, 255))
        A["s05_step_pos"].append((y, base, act))
    A["s05_stage"] = stage


def s05(t, dur):
    f = bg_frame(t)
    comp(f, A["s05_stage"], 0, 0, smooth(t / 0.5))
    panel = make_screenshot_panel("battle_store", 850, 478, t, dur, 1.0, 1.055, pan=(0.15, 0.1), radius=16)
    comp(f, panel, 40, 96, smooth(t / 0.5))
    # 截图之上压上标签
    tag = chip_layer("实战界面 · 回合 7", 17)
    comp(f, tag, 56, 110)
    active = int(t / 1.65) % 4
    for i, (y, base, act) in enumerate(A["s05_step_pos"]):
        comp(f, base, 920, y, smooth((t - 0.2 - i * 0.08) / 0.45))
        if i == active:
            comp(f, act, 920, y, smooth((t - 0.3) / 0.4))
    return f


def prepare_s06():
    stage = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    add_shadow(stage, (40, 96, 890, 574), 18, blur=16, dy=9, alpha=160)
    d = ImageDraw.Draw(stage)
    T(d, (920, 102), "核心玩法 03", fb(20), GOLD)
    T(d, (916, 130), "拖拽操作", fb(42), WHITE, shadow=True)
    T(d, (920, 190), "按住手牌，拖到目标格或目标单位", fr(18), (224, 210, 180, 255))
    rows = [
        ("拖拽出牌", "按住手牌拖到合法位置"),
        ("红色指向箭头", "指向性卡牌，目标一目了然"),
        ("右键 / Esc", "随时取消当前选择"),
    ]
    for i, (h1, desc) in enumerate(rows):
        y = 256 + i * 82
        d.ellipse([922, y + 10, 938, y + 26], fill=rgba(GOLD if i == 0 else (CYAN if i == 1 else RED), 255))
        T(d, (952, y), h1, fb(26), WHITE)
        T(d, (952, y + 36), desc, fr(17), MUTED)
    tip = chip_layer("悬停查看卡牌详情", 17, fill=(12, 22, 40, 230), color=(220, 232, 248, 255))
    comp(stage, tip, 920, 512)
    A["s06_stage"] = stage


def s06(t, dur):
    f = bg_frame(t)
    comp(f, A["s06_stage"], 0, 0, smooth(t / 0.5))
    panel = make_screenshot_panel("drag", 850, 478, t, dur, 1.06, 1.02, pan=(0.2, 0.1), radius=16)
    comp(f, panel, 40, 96, smooth(t / 0.5))
    tag = chip_layer("拖拽演示 · 红色指向箭头", 17)
    comp(f, tag, 56, 110)
    return f


def prepare_s07():
    stage = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(stage)
    T(d, (W // 2, 80), "02 · 元素反应", fb(20), GOLD, anchor="ma")
    T(d, (W // 2, 108), "元素附着", fb(50), WHITE, anchor="ma", shadow=True)
    T(d, (W // 2, 172), "先附着，再引爆", fb(23), (238, 214, 168, 255), anchor="ma")
    A["s07_stage"] = stage
    ring = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    rd = ImageDraw.Draw(ring)
    rd.ellipse([640 - 350, 340 - 135, 640 + 350, 340 + 135], outline=(238, 196, 116, 60), width=2)
    rd.ellipse([640 - 350, 340 - 135, 640 + 350, 340 + 135], outline=(100, 214, 255, 25), width=7)
    A["s07_ring"] = ring
    A["s07_glow"] = radial_glow(W, H, 640, 340, 360, (120, 95, 55), 95)
    A["s07_card"] = make_card_piece("g085", 204, 306, 0)


def s07(t, dur):
    f = bg_frame(t)
    comp(f, A["s07_glow"], 0, 0, 0.8 + 0.1 * math.sin(t * 0.8))
    comp(f, A["s07_ring"], 0, 0, smooth(t / 0.9))
    for i, e in enumerate(ELEM_ORDER):
        ang = -math.pi / 2 + i * 2 * math.pi / 7 + t * 0.16
        cx = 640 + 350 * math.cos(ang)
        cy = 340 + 135 * math.sin(ang)
        a = smooth((t - 0.15 - i * 0.11) / 0.4)
        place_center(f, A["orbs"][e], cx, cy, a)
    place_center(f, A["s07_card"], 640, 340 + math.sin(t * 0.8) * 4, smooth(t / 0.7))
    comp(f, A["s07_stage"], 0, 0, smooth(t / 0.6))
    return f


def prepare_s08():
    D = A["D"]
    # ---- Phase A ----
    a_stage = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    add_shadow(a_stage, (48, 104, 772, 536), 22, blur=16, dy=9, alpha=150)
    a_stage.alpha_composite(panel_bg(724, 432, 22, fill=(9, 16, 31, 228), outline=(238, 196, 116, 55)), (48, 104))
    d = ImageDraw.Draw(a_stage)
    T(d, (800, 112), "基础反应 · 示例", fb(20), GOLD)
    T(d, (796, 144), "蒸发", fb(82), WHITE, shadow=True)
    # 元素胶囊
    x = 802
    for e, label in [("fire", "火"), ("water", "水")]:
        col = ELEM_COLOR[e]
        d.rounded_rectangle([x, 258, x + 122, 316], radius=29, fill=(10, 18, 34, 235), outline=rgba(col, 255), width=2)
        ic = A["elem_icon"].get(e)
        if ic is not None:
            a_stage.alpha_composite(ic.resize((32, 32), Image.LANCZOS), (x + 18, 271))
        T(d, (x + 62, 286), label, fb(26), rgba(col, 255), anchor="mm")
        x += 140
    T(d, (1112, 286), "+", fb(34), MUTED, anchor="mm")
    T(d, (802, 344), "→  额外 +2 伤害", fb(38), GOLD_L, shadow=True)
    T(d, (802, 408), "固定增伤，简单直接；附着与引爆，就在一念之间。", fr(18), (214, 224, 238, 255))
    T(d, (802, 466), "19 条基础配对 · 11 类反应", fb(19), (238, 214, 168, 255))
    A["s08a_stage"] = a_stage
    A["s08a_tag"] = chip_layer("游戏内反应提示 · 蒸发", 17)

    # ---- Phase B ----
    b_stage = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(b_stage)
    T(d, (W // 2, 76), "基础元素反应 · 11 类", fb(44), WHITE, anchor="ma", shadow=True)
    T(d, (W // 2, 134), "19 条基础反应配对 · 元素相生，连锁破局", fb(20), (238, 214, 168, 255), anchor="ma")
    A["s08b_header"] = b_stage
    tiles = []
    for i, name in enumerate(BASE_ORDER):
        acc = ELEM_COLOR[BASE_ACCENT[name]]
        w, h = 382, 82
        lay = Image.new("RGBA", (w, h), (0, 0, 0, 0))
        td = ImageDraw.Draw(lay)
        td.rounded_rectangle([0, 0, w - 1, h - 1], radius=16, fill=(11, 19, 35, 232), outline=rgba(acc, 110), width=2)
        td.rounded_rectangle([0, 12, 6, h - 13], radius=3, fill=rgba(acc, 255))
        T(td, (24, 15), name, fb(30), WHITE)
        T(td, (w - 20, 42), D["base_pair_text"].get(name, ""), fr(15), (206, 218, 236, 255), anchor="rm")
        tiles.append(lay)
    # 第 12 格：信息卡
    lay = Image.new("RGBA", (382, 82), (0, 0, 0, 0))
    td = ImageDraw.Draw(lay)
    td.rounded_rectangle([0, 0, 381, 81], radius=16, fill=(20, 26, 42, 235), outline=(238, 196, 116, 110), width=2)
    T(td, (22, 13), "19 条配对 · 11 类反应", fb(24), GOLD_L)
    T(td, (22, 48), "七种元素附着 → 触发对应反应", fr(15), (206, 218, 236, 255))
    tiles.append(lay)
    A["s08_tiles"] = []
    for i, lay in enumerate(tiles):
        col, row = i % 3, i // 3
        A["s08_tiles"].append((lay, 50 + col * 396, 176 + row * 94))


def s08(t, dur):
    f = bg_frame(t)
    # Phase A: 0 ~ 3.8s
    if t < 4.1:
        a_out = 1 - smooth((t - 3.45) / 0.55)
        comp(f, A["s08a_stage"], 0, 0, smooth(t / 0.45) * a_out)
        im = make_screenshot_panel("reaction", 688, 344, t, dur, 1.02, 1.08, pan=(0.1, 0), radius=14)
        comp(f, im, 66, 168, smooth(t / 0.5) * a_out)
        comp(f, A["s08a_tag"], 66, 124, smooth(t / 0.5) * a_out)
    # Phase B: 3.7s ~
    if t > 3.55:
        a_in = smooth((t - 3.55) / 0.45)
        comp(f, A["s08b_header"], 0, 0, a_in)
        for i, (lay, x, y) in enumerate(A["s08_tiles"]):
            st = 3.95 + i * 0.13
            a = smooth((t - st) / 0.32) * a_in
            off = (1 - ease_out(clamp((t - st) / 0.4))) * 14
            comp(f, lay, x, y + off, a)
    return f


def prepare_s09():
    stage = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    # 宇宙光晕与星点
    stage.alpha_composite(radial_glow(W, H, 230, 300, 420, (95, 70, 190), 120))
    stage.alpha_composite(radial_glow(W, H, 980, 130, 420, (45, 125, 170), 90))
    rng = random.Random(909)
    for _ in range(80):
        x, y = rng.randint(20, W - 20), rng.randint(70, 560)
        r = rng.choice([1, 1, 2])
        a = rng.randint(40, 150)
        ImageDraw.Draw(stage).ellipse([x - r, y - r, x + r, y + r], fill=(220, 232, 255, a))
    # 月亮
    stage.alpha_composite(radial_glow(300, 300, 150, 150, 150, (210, 196, 255), 110), (30, 70))
    d = ImageDraw.Draw(stage)
    d.ellipse([100, 130, 224, 254], fill=(226, 222, 250, 235))
    d.ellipse([138, 114, 252, 228], fill=(14, 18, 42, 255))
    T(d, (486, 86), "升级反应 · 5 种", fb(20), GOLD)
    T(d, (482, 112), "星辉与月兆", fb(52), WHITE, shadow=True)
    T(d, (486, 176), "月兆祝福 · 星烁祝福", fb(22), (224, 208, 255, 255))
    T(d, (486, 558), "月兆：水元素反应月曜化 · 星烁：冰雷 / 冰风星辉化", fr(16), (190, 202, 224, 255))
    A["s09_stage"] = stage
    A["s09_glow"] = radial_glow(W, H, 270, 340, 380, (130, 95, 200), 100)
    A["s09_card"] = make_card_piece("g085", 250, 375, 0)
    rows = []
    for i, tr in enumerate(A["D"]["tiers"]):
        col = (190, 164, 255) if tr["tier"] == "lunar" else (130, 226, 255)
        w, h = 742, 60
        lay = Image.new("RGBA", (w, h), (0, 0, 0, 0))
        ld = ImageDraw.Draw(lay)
        ld.rounded_rectangle([0, 0, w - 1, h - 1], radius=16, fill=(11, 19, 38, 224), outline=rgba(col, 125), width=2)
        ld.ellipse([14, 12, 50, 48], fill=rgba(col, 36), outline=rgba(col, 255), width=2)
        T(ld, (32, 29), "月" if tr["tier"] == "lunar" else "星", fb(19), rgba(col, 255), anchor="mm")
        T(ld, (68, 12), tr["name"], fb(30), WHITE)
        T(ld, (w - 20, 31), f"由{tr['base']}升级 · {tr['pair']}", fr(17), (206, 218, 236, 255), anchor="rm")
        rows.append((lay, 482, 216 + i * 67))
    A["s09_rows"] = rows


def s09(t, dur):
    f = bg_frame(t)
    comp(f, A["s09_stage"], 0, 0, smooth(t / 0.7))
    comp(f, A["s09_glow"], 0, 0, 0.8 + 0.15 * math.sin(t * 0.9))
    place_center(f, A["s09_card"], 270, 338 + math.sin(t * 0.8) * 4, smooth(t / 0.8))
    for i, (lay, x, y) in enumerate(A["s09_rows"]):
        st = 0.55 + i * 0.22
        a = smooth((t - st) / 0.4)
        off = (1 - ease_out(clamp((t - st) / 0.45))) * 18
        comp(f, lay, x, y + off, a)
    return f


def prepare_s10():
    D = A["D"]
    stage = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(stage)
    T(d, (58, 84), "03 · 内容与系统", fb(20), GOLD)
    T(d, (54, 110), "海量内容，数据驱动", fb(46), WHITE, shadow=True)
    # 三个胶囊
    x = 58
    for txt in [f"{D['n_nations']} 国 + 中立", "7 种元素", f"{D['n_decks']} 套预设牌组"]:
        c = chip_layer(txt, 18)
        comp(stage, c, x, 178)
        x += c.width + 10
    # 统计标签
    A["s10_stats"] = [
        ("n_cards", "张卡牌", 58, 250, GOLD_L, ""),
        ("n_units", "单位卡", 344, 250, (150, 228, 255, 255), ""),
        ("n_effects", "条特效", 58, 412, (255, 210, 150, 255), "全部 implemented"),
        ("n_kinds", "种特效 kind", 344, 412, (168, 230, 160, 255), ""),
    ]
    for key, label, x, y, col, note in A["s10_stats"]:
        d.rounded_rectangle([x, y, x + 264, y + 144], radius=18, fill=(11, 19, 35, 224), outline=(238, 196, 116, 55), width=2)
        T(d, (x + 20, y + 96), label, fb(22), WHITE)
        if note:
            T(d, (x + 244, y + 102), note, fr(14), MUTED, anchor="ra")
    T(d, (58, 566), "卡牌、特效、元素反应与国情全部来自 JSON 数据表", fr(16), (160, 174, 196, 255))
    A["s10_stage"] = stage
    A["s10_glow"] = radial_glow(W, H, 940, 330, 420, (140, 95, 40), 95)
    fan = [("g080", 792, 372, -18), ("g066", 862, 350, -9), ("g085", 942, 332, 0),
           ("g084", 1022, 350, 9), ("g060", 1100, 372, 18)]
    A["s10_cards"] = []
    for i, (cid, cx, cy, ang) in enumerate(fan):
        A["s10_cards"].append((make_card_piece(cid, 176, 264, ang), cx, cy))


def s10(t, dur):
    f = bg_frame(t)
    comp(f, A["s10_glow"], 0, 0, 0.8 + 0.1 * math.sin(t * 0.7))
    comp(f, A["s10_stage"], 0, 0, smooth(t / 0.5))
    # 卡片扇形
    for i in [0, 4, 1, 3, 2]:
        layer, cx, cy = A["s10_cards"][i]
        st = 0.15 + abs(2 - i) * 0.09
        a = smooth((t - st) / 0.6)
        off = (1 - ease_out(clamp((t - st) / 0.7))) * 34
        place_center(f, layer, cx, cy + off + math.sin(t * 0.7 + i) * 3, a)
    # 数字滚动
    d = ImageDraw.Draw(f)
    D = A["D"]
    for key, label, x, y, col, note in A["s10_stats"]:
        target = D[key]
        k = ease_out(clamp(t / 1.6))
        val = int(round(target * k))
        T(d, (x + 20, y + 10), f"{val:,}", fn(66), col, shadow=True)
    return f


def prepare_s11():
    D = A["D"]
    stage = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(stage)
    T(d, (W // 2, 76), "七国国情", fb(48), WHITE, anchor="ma", shadow=True)
    T(d, (W // 2, 140), "攒满国情点，在 3 点 / 6 点档发动国情技", fb(22), (238, 214, 168, 255), anchor="ma")
    A["s11_stage"] = stage
    cards = []
    cw, ch = 162, 360
    for i, nid in enumerate(NATION_ORDER):
        n = D["nations"][nid]
        col = NATION_COLOR[nid]
        lay = Image.new("RGBA", (cw, ch), (0, 0, 0, 0))
        ld = ImageDraw.Draw(lay)
        ld.rounded_rectangle([0, 0, cw - 1, ch - 1], radius=20, fill=(11, 19, 36, 236), outline=rgba(col, 100), width=2)
        ld.rounded_rectangle([16, 0, cw - 17, 6], radius=3, fill=rgba(col, 255))
        lay.alpha_composite(radial_glow(cw, 150, cw // 2, 62, 110, col, 95), (0, 8))
        ic = A["nation_icon"].get(nid)
        if ic is not None:
            ic2 = ic.resize((70, 70), Image.LANCZOS)
            lay.alpha_composite(ic2, ((cw - 70) // 2, 36))
        T(ld, (cw // 2, 132), n["name"], fb(31), WHITE, anchor="ma")
        T(ld, (cw // 2, 180), f"「{n['charge_name']}」", fb(24), rgba(col, 255), anchor="ma")
        ld.line([(30, 228), (cw - 30, 228)], fill=rgba(col, 80), width=1)
        theme = " · ".join(n.get("theme", "").split("、")[:2])
        # 自动折行（约 8 个汉字一行）
        lines = [theme[j:j + 8] for j in range(0, len(theme), 8)][:3]
        for li, line in enumerate(lines):
            T(ld, (cw // 2, 244 + li * 24), line, fr(14), (196, 208, 226, 255), anchor="ma")
        ld.rounded_rectangle([28, 318, cw - 28, 346], radius=14, fill=rgba(col, 28), outline=rgba(col, 95), width=1)
        T(ld, (cw // 2, 331), "3 / 6 点档", fb(14), rgba(col, 255), anchor="mm")
        # 元素小图标
        e = n.get("element")
        if e in A["elem_icon"]:
            lay.alpha_composite(A["elem_icon"][e].resize((22, 22), Image.LANCZOS), (cw - 34, 20))
        cards.append((lay, 37 + i * 174, 188))
    A["s11_cards"] = cards
    # 高亮边框
    hi = Image.new("RGBA", (cw, ch), (0, 0, 0, 0))
    hd = ImageDraw.Draw(hi)
    hd.rounded_rectangle([0, 0, cw - 1, ch - 1], radius=20, outline=(255, 236, 196, 255), width=3)
    A["s11_hi"] = hi


def s11(t, dur):
    f = bg_frame(t)
    comp(f, A["s11_stage"], 0, 0, smooth(t / 0.5))
    active = int(t / 1.35) % 7
    for i, (lay, x, y) in enumerate(A["s11_cards"]):
        st = 0.12 + i * 0.1
        a = smooth((t - st) / 0.45)
        off = (1 - ease_out(clamp((t - st) / 0.5))) * 24
        comp(f, lay, x, y + off, a)
        if i == active and t > 1.2:
            comp(f, A["s11_hi"], x, y + off, 0.55 + 0.35 * math.sin(t * 3.2))
    return f


def prepare_s12():
    D = A["D"]
    stage = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(stage)
    T(d, (W // 2, 76), "研发链 · 强机制终极兵器", fb(44), WHITE, anchor="ma", shadow=True)
    T(d, (W // 2, 136), "七国各一张，把最复杂的机制打上牌桌", fb(21), (238, 214, 168, 255), anchor="ma")
    A["s12_stage"] = stage
    A["s12_glow"] = radial_glow(W, H, 640, 340, 520, (150, 100, 45), 105)
    ids = ["res_mondstadt_3b", "res_liyue_3b", "res_inazuma_3b", "res_sumeru_3b",
           "res_fontaine_3b", "res_natlan_3b", "res_snezhnaya_3b"]
    angles = [-9, -6, -3, 0, 3, 6, 9]
    ys = [345, 330, 318, 310, 318, 330, 345]
    A["s12_cards"] = []
    for i, cid in enumerate(ids):
        cx = 126 + i * 171
        lay = make_card_piece(cid, 158, 237, angles[i])
        name = D["by_id"].get(cid, {}).get("name", cid)
        A["s12_cards"].append({"layer": lay, "cx": cx, "cy": ys[i], "name": name, "i": i})
    # 名字标签层
    for c in A["s12_cards"]:
        lay = Image.new("RGBA", (220, 64), (0, 0, 0, 0))
        ld = ImageDraw.Draw(lay)
        T(ld, (110, 4), c["name"], fb(20), WHITE, anchor="ma", shadow=True)
        T(ld, (110, 32), "研发终极", fr(13), (236, 204, 140, 255), anchor="ma")
        c["label"] = lay


def s12(t, dur):
    f = bg_frame(t)
    comp(f, A["s12_glow"], 0, 0, 0.8 + 0.12 * math.sin(t * 0.8))
    comp(f, A["s12_stage"], 0, 0, smooth(t / 0.5))
    for c in [0, 6, 1, 5, 2, 4, 3]:
        item = A["s12_cards"][c]
        st = 0.15 + c * 0.1
        a = smooth((t - st) / 0.5)
        off = (1 - ease_out(clamp((t - st) / 0.55))) * 30
        bob = math.sin(t * 0.8 + c) * 2.5
        place_center(f, item["layer"], item["cx"], item["cy"] + off + bob, a)
        comp(f, item["label"], item["cx"] - 110, 494 + off, a)
    return f


def prepare_s13():
    stage = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    add_shadow(stage, (40, 100, 800, 556), 18, blur=16, dy=9, alpha=160)
    d = ImageDraw.Draw(stage)
    T(d, (832, 94), "剧情模式", fb(20), GOLD)
    T(d, (828, 120), "对抗圣土化", fb(48), WHITE, shadow=True)
    T(d, (832, 188), "9", fn(84), GOLD_L, shadow=True)
    T(d, (884, 214), "章主线", fb(26), WHITE)
    T(d, (884, 248), "天钉净化 · 七国试炼", fr(17), (214, 224, 238, 255))
    A["s13_stage"] = stage
    A["s13_tag"] = chip_layer("剧情模式 · 天钉净化 2 / 9", 17)


def s13(t, dur):
    f = bg_frame(t)
    comp(f, A["s13_stage"], 0, 0, smooth(t / 0.5))
    panel = make_screenshot_panel("story", 760, 456, t, dur, 1.0, 1.045, pan=(0.15, 0.0), radius=16)
    comp(f, panel, 40, 100, smooth(t / 0.5))
    comp(f, A["s13_tag"], 56, 114)
    # 章节列表（高亮滚动）
    d = ImageDraw.Draw(f)
    D = A["D"]
    hi = int(t / 1.05) % len(D["chapters"])
    for i, ch in enumerate(D["chapters"]):
        y = 302 + i * 28
        active = (i == hi)
        col = GOLD_L if active else (176, 190, 210, 255)
        r = 4 if active else 3
        d.ellipse([836 - r, y + 9 - r, 836 + r, y + 9 + r], fill=rgba(GOLD if active else (120, 134, 156), 255))
        T(d, (854, y), ch.get("title", ""), fb(18) if active else fr(18), col)
    return f


def prepare_s14():
    stage = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    add_shadow(stage, (40, 142, 632, 548), 16, blur=14, dy=8, alpha=150)
    add_shadow(stage, (652, 142, 1240, 548), 16, blur=14, dy=8, alpha=150)
    d = ImageDraw.Draw(stage)
    T(d, (40, 78), "牌组构筑", fb(32), WHITE, shadow=True)
    T(d, (42, 116), f"{A['D']['n_decks']} 套预设牌组 · 自由配卡", fb(18), (238, 214, 168, 255))
    T(d, (652, 78), "卡牌工坊", fb(32), WHITE, shadow=True)
    T(d, (654, 116), "卡牌制作 · 单位生成器", fb(18), (238, 214, 168, 255))
    T(d, (44, 500), "选卡、配比、调费用——把想法做成一套牌。", fr(18), (214, 224, 238, 255))
    T(d, (656, 500), "从模板到成品卡，亲手补完属于你的卡池。", fr(18), (214, 224, 238, 255))
    A["s14_stage"] = stage


def s14(t, dur):
    f = bg_frame(t)
    comp(f, A["s14_stage"], 0, 0, smooth(t / 0.5))
    a = smooth(t / 0.55)
    off1 = (1 - ease_out(clamp(t / 0.7))) * -28
    off2 = (1 - ease_out(clamp((t - 0.1) / 0.7))) * 28
    p1 = make_screenshot_panel("deckbuilder", 592, 334, t, dur, 1.04, 1.0, pan=(0.15, 0.1), radius=16)
    comp(f, p1, 40 + off1, 142, a)
    p2 = make_screenshot_panel("workshop", 588, 334, t, dur, 1.0, 1.05, pan=(-0.1, 0.1), radius=16)
    comp(f, p2, 652 + off2, 142, smooth((t - 0.1) / 0.55))
    return f


def prepare_s15():
    stage = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    add_shadow(stage, (40, 140, 752, 540), 16, blur=14, dy=8, alpha=150)
    add_shadow(stage, (778, 140, 1240, 540), 16, blur=14, dy=8, alpha=150)
    d = ImageDraw.Draw(stage)
    T(d, (40, 78), "机制试验场", fb(32), WHITE, shadow=True)
    T(d, (42, 116), "每种机制，一关可玩", fb(18), (238, 214, 168, 255))
    T(d, (778, 78), "新手教程", fb(32), WHITE, shadow=True)
    T(d, (780, 116), "三步引导，快速上手", fb(18), (238, 214, 168, 255))
    # 右侧教程说明
    y = 446
    for line in ["① 三条阵线怎么打", "② 单位如何部署与推进", "③ 直接开一局"]:
        T(d, (784, y), line, fb(19), (224, 232, 244, 255))
        y += 30
    A["s15_stage"] = stage


def s15(t, dur):
    f = bg_frame(t)
    comp(f, A["s15_stage"], 0, 0, smooth(t / 0.5))
    p1 = make_screenshot_panel("lab", 712, 400, t, dur, 1.02, 1.07, pan=(0.1, 0.1), radius=16)
    comp(f, p1, 40, 140, smooth(t / 0.5))
    tag1 = chip_layer("选择机制 · 直接开玩", 16)
    comp(f, tag1, 54, 152, smooth(t / 0.5))
    p2 = make_screenshot_panel("tutorial", 462, 286, t, dur, 1.05, 1.0, pan=(-0.1, 0.0), radius=16)
    comp(f, p2, 778, 140, smooth((t - 0.12) / 0.5))
    tag2 = chip_layer("教程 2 / 3", 16)
    comp(f, tag2, 792, 152, smooth((t - 0.12) / 0.5))
    return f


def prepare_s16():
    D = A["D"]
    stage = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(stage)
    T(d, (42, 78), "对局之外，还有更多", fb(38), WHITE, shadow=True)
    T(d, (44, 128), "不同对手 · 不同连接方式 · 不同语言", fb(19), (238, 214, 168, 255))
    A["s16_stage"] = stage
    panels = []
    xs = [40, 449, 858]
    pw, ph = 382, 384
    # Panel 1: AI
    lay = Image.new("RGBA", (pw, ph), (0, 0, 0, 0))
    ld = ImageDraw.Draw(lay)
    ld.rounded_rectangle([0, 0, pw - 1, ph - 1], radius=20, fill=(11, 19, 36, 234), outline=(238, 196, 116, 65), width=2)
    T(ld, (24, 18), "5 种 AI 流派", fb(27), WHITE)
    T(ld, (24, 54), "五种性格，五种打法", fr(16), MUTED)
    for i, pid in enumerate(["aggressive", "midrange", "control", "combo", "reactive"]):
        cn, col = AI_CN[pid]
        y = 98 + i * 50
        ld.rounded_rectangle([22, y, 360, y + 40], radius=12, fill=(16, 26, 46, 228), outline=rgba(col, 70), width=1)
        ld.ellipse([36, y + 14, 48, y + 26], fill=rgba(col, 255))
        T(ld, (60, y + 6), cn, fb(22), WHITE)
        T(ld, (344, y + 20), pid, fr(15), rgba(col, 255), anchor="rm")
    T(ld, (24, 350), "同一套规则，五种对局体验", fr(15), MUTED)
    panels.append(lay)
    # Panel 2: PvP
    lay = Image.new("RGBA", (pw, ph), (0, 0, 0, 0))
    ld = ImageDraw.Draw(lay)
    ld.rounded_rectangle([0, 0, pw - 1, ph - 1], radius=20, fill=(11, 19, 36, 234), outline=(238, 196, 116, 65), width=2)
    T(ld, (24, 18), "局域网 PvP", fb(27), WHITE)
    T(ld, (24, 54), "同网直连 · 无需外网", fr(16), MUTED)
    T(ld, (24, 306), "创建房间 / 输入房主 IP 加入", fb(19), (224, 232, 244, 255))
    T(ld, (24, 342), "不用大厅服务器，不依赖外网", fr(15), MUTED)
    panels.append(lay)
    # Panel 3: 双语
    lay = Image.new("RGBA", (pw, ph), (0, 0, 0, 0))
    ld = ImageDraw.Draw(lay)
    ld.rounded_rectangle([0, 0, pw - 1, ph - 1], radius=20, fill=(11, 19, 36, 234), outline=(238, 196, 116, 65), width=2)
    T(ld, (24, 18), "中 / 英双语", fb(27), WHITE)
    T(ld, (24, 54), "界面与九章剧情双语切换", fr(16), MUTED)
    T(ld, (24, 306), "简体中文 / English", fb(21), (224, 232, 244, 255))
    T(ld, (24, 342), "卡面、界面、剧情文本均已双语化", fr(15), MUTED)
    panels.append(lay)
    A["s16_panels"] = [(panels[i], xs[i], 166) for i in range(3)]
    A["s16_pvp_panel"] = None
    A["s16_card"] = make_card_piece("g080", 140, 210, 0, english=True)


def s16(t, dur):
    f = bg_frame(t)
    comp(f, A["s16_stage"], 0, 0, smooth(t / 0.5))
    for i, (lay, x, y) in enumerate(A["s16_panels"]):
        st = 0.12 + i * 0.12
        a = smooth((t - st) / 0.5)
        off = (1 - ease_out(clamp((t - st) / 0.55))) * 26
        comp(f, lay, x, y + off, a)
    # PvP 截图
    a2 = smooth((t - 0.35) / 0.55)
    pvp = make_screenshot_panel("pvp", 342, 204, t, dur, 1.02, 1.05, pan=(0, 0), radius=12)
    comp(f, pvp, 449 + 20, 166 + 86, a2)
    # 英文卡面
    a3 = smooth((t - 0.5) / 0.55)
    place_center(f, A["s16_card"], 858 + 191, 166 + 88 + 100 + math.sin(t * 0.8) * 3, a3)
    return f


def prepare_s17():
    stage = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    add_shadow(stage, (772, 116, 1228, 552), 22, blur=18, dy=10, alpha=160)
    d = ImageDraw.Draw(stage)
    T(d, (64, 92), "04 · 加入战场", fb(20), GOLD)
    T(d, (60, 118), "如何游玩", fb(54), WHITE, shadow=True)
    T(d, (66, 190), "三步进入战场", fb(22), (224, 212, 186, 255))
    steps = [
        ("01", "获取游戏", "仓库源码，或 itch.io 发布包"),
        ("02", "一键启动", "Windows 双击 play_game.bat"),
        ("03", "开始对战", "选牌组 → 选对手 → 开始战斗"),
    ]
    for i, (num, h1, desc) in enumerate(steps):
        y = 248 + i * 92
        T(d, (66, y - 4), num, fn(34), GOLD)
        T(d, (122, y - 6), h1, fb(27), WHITE)
        T(d, (122, y + 30), desc, fr(18), (206, 218, 236, 255))
        if i < 2:
            d.line([(122, y + 68), (690, y + 68)], fill=(255, 255, 255, 22), width=1)
    badge = chip_layer("Godot 4.7.2 · Windows / Web", 17)
    comp(stage, badge, 64, 534)
    # 右侧相框
    stage.alpha_composite(panel_bg(456, 436, 22, fill=(10, 17, 32, 236), outline=(238, 196, 116, 85)), (772, 116))
    T(d, (796, 134), "主菜单 · 选牌组与对手", fb(17), (224, 232, 244, 255))
    cmd = chip_layer("play_game.bat", 17, fill=(20, 30, 48, 240), color=(160, 228, 255, 255),
                     outline=(100, 200, 255, 110), bold=False)
    comp(stage, cmd, 1000, 512)
    A["s17_stage"] = stage


def s17(t, dur):
    f = bg_frame(t)
    comp(f, A["s17_stage"], 0, 0, smooth(t / 0.5))
    p = make_screenshot_panel("menu", 420, 263, t, dur, 1.02, 1.06, pan=(0, 0.05), radius=12)
    comp(f, p, 790, 176, smooth((t - 0.1) / 0.55))
    return f


def prepare_s18():
    stage = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    stage.alpha_composite(radial_glow(W, H, 640, 280, 560, (110, 82, 44), 80))
    d = ImageDraw.Draw(stage)
    T(d, (W // 2, 94), "致谢与声明", fb(22), GOLD, anchor="ma")
    T(d, (W // 2, 128), "非商业同人 · 学习作品", fb(46), WHITE, anchor="ma", shadow=True)
    d.line([(W // 2 - 110, 204), (W // 2 + 110, 204)], fill=GOLD, width=2)
    lines = [
        ("本作是非商业的同人 / 学习作品。", 26, (228, 234, 244, 255)),
        ("角色、地名与《原神》相关设定版权归米哈游（miHoYo）所有。", 25, (216, 226, 240, 255)),
        ("卡框与战线玩法受 KARDS 风格启发；部分素材来自公共网络与 Godot Demo（MIT）。", 23, (200, 212, 230, 255)),
        ("若有不妥，请联系删除。", 24, (236, 212, 168, 255)),
    ]
    y = 238
    for text, size, col in lines:
        T(d, (W // 2, y), text, fr(size), col, anchor="ma")
        y += 62
    T(d, (W // 2, 508), "感谢每一位提供灵感与素材的创作者", fr(18), (160, 174, 196, 255), anchor="ma")
    A["s18_stage"] = stage


def s18(t, dur):
    f = bg_frame(t)
    comp(f, A["s18_stage"], 0, 0, smooth(t / 0.8))
    return f


def prepare_s19():
    # 1280x720 结束卡（构图与海报同源）
    f = build_bg(W, H)
    f.alpha_composite(radial_glow(W, H, 980, 360, 460, (140, 95, 40), 110))
    f.alpha_composite(radial_glow(W, H, 160, 110, 380, (30, 110, 150), 80))
    d = ImageDraw.Draw(f)
    T(d, (68, 108), "回合制 · 元素反应 · 卡牌战棋", fb(22), GOLD)
    T(d, (64, 142), "共鸣卡牌战", fb(88), WHITE, shadow=True)
    spaced_text(f, 366, 254, "REACTION CARD BATTLER", fb(16), (178, 194, 218, 255), tracking=6)
    d.line([(68, 300), (548, 300)], fill=(238, 196, 116, 180), width=2)
    T(d, (68, 326), "三条阵线，七种元素，", fb(34), (240, 228, 206, 255), shadow=True)
    T(d, (68, 372), "让每一次出牌，都有回响。", fb(34), (240, 228, 206, 255), shadow=True)
    # 按钮
    d.rounded_rectangle([68, 444, 300, 502], radius=29, fill=GOLD)
    T(d, (184, 472), "现在开战", fb(27), (16, 20, 30, 255), anchor="mm")
    T(d, (322, 473), "Godot 4.7.2 · Windows / Web", fr(17), (190, 204, 224, 255), anchor="lm")
    # 右侧卡扇
    fan = [("g085", 800, 350, -18), ("g084", 868, 330, -9), ("g080", 940, 314, 0),
           ("g060", 1012, 330, 9), ("g066", 1080, 350, 18)]
    layers = [(make_card_piece(cid, 176, 264, ang), cx, cy) for cid, cx, cy, ang in fan]
    for i in [0, 4, 1, 3, 2]:
        lay, cx, cy = layers[i]
        place_center(f, lay, cx, cy)
    A["s19_base"] = f


def s19(t, dur):
    f = A["s19_base"].copy()
    # 覆盖动态粒子
    parts, sprites = A["particles"]
    for p in parts:
        x = (p["x"] + p["vx"] * (t + 30)) % (W + 30) - 15
        y = (p["y"] + p["vy"] * (t + 30)) % (H + 30) - 15
        ai = int(clamp(0.5 + 0.5 * math.sin(p["ph"] + t * p["w"]), 0, 0.999) * 4)
        comp(f, sprites[(p["si"], ai, p["ci"])], x, y)
    return f


# ----------------------------------------------------------------------------
# 时间线
# ----------------------------------------------------------------------------
def build_timeline():
    D = A["D"]
    n_cards, n_units, n_eff, n_kinds = D["n_cards"], D["n_units"], D["n_effects"], D["n_kinds"]
    n_decks, n_chapters = D["n_decks"], D["n_chapters"]
    specs = [
        (0.0, 6.0, s01, False,
         "七种元素，三条阵线——让每一次出牌，都有回响。",
         "《共鸣卡牌战》 · 回合制元素反应卡牌战棋"),
        (6.0, 6.0, s02, True,
         "《共鸣卡牌战》：回合制元素反应卡牌战棋。",
         "Godot 4.7.2 打造 · 数据驱动 · 800+ 张卡牌"),
        (12.0, 6.0, s03, True,
         "三条阵线，七种元素，一场关于节奏与预判的博弈。",
         "核心玩法 · 前线 / 支援线 / 总部"),
        (18.0, 11.0, s04, True,
         "三条阵线——前线、支援线与总部，决定攻防节奏。",
         "单位先落支援线，推进到前线才能攻击敌方总部"),
        (29.0, 11.0, s05, True,
         "指挥点每回合增长；部署、移动、攻击，都要精打细算。",
         "出牌 · 移动 · 攻击 · 结束回合"),
        (40.0, 10.0, s06, True,
         "拖拽出牌、指向目标，右键或 Esc 随时取消。",
         "悬停查看卡牌详情，操作直观顺手"),
        (50.0, 10.0, s07, True,
         "先附着，再引爆——七种元素，就是七种战术可能。",
         "火 · 水 · 雷 · 冰 · 风 · 岩 · 草"),
        (60.0, 12.0, s08, True,
         "蒸发、融化、超载、感电……11 类基础反应，环环相扣。",
         "19 条基础反应配对 · 元素相生，连锁破局"),
        (72.0, 12.0, s09, True,
         "星辉与月兆降临，五种基础反应升华为更强形态。",
         "月感电 · 月绽放 · 月结晶 · 星超导 · 星扩散"),
        (84.0, 12.0, s10, True,
         f"{n_cards} 张卡牌、{n_units} 个单位、{n_eff} 条特效，构筑你的战术。",
         f"{n_kinds} 种特效 kind · 7 国 + 中立 · 7 种元素 · {n_decks} 套预设牌组"),
        (96.0, 11.0, s11, True,
         "七国七种国情：攒满国情点，3 点 / 6 点档发动国情技。",
         "蒙德·自由 / 璃月·契约 / 稻妻·雷罚 / 须弥·知识 / 枫丹·审判 / 纳塔·魂火 / 至冬·军令"),
        (107.0, 11.0, s12, True,
         "沿研发链打造七国终极兵器，把强机制打上牌桌。",
         "守誓骑士 · 磐岳重卫 · 雷羽武士 · 虚识守卫 · 潮律骑士 · 炽魂战士 · 凛冬近卫"),
        (118.0, 10.0, s13, True,
         "剧情模式「对抗圣土化」：九章试炼，净化七国天钉。",
         "从序章·天钉苏醒，到终章·她所眷爱的世界"),
        (128.0, 9.0, s14, True,
         f"{n_decks} 套预设牌组自由构筑，卡牌工坊还能亲手做卡。",
         "从选卡、配比到单位生成，把想法做成一套牌"),
        (137.0, 9.0, s15, True,
         "机制试验场：每种机制都有一关；三步教程快速上手。",
         "边玩边学，再复杂的效果也能亲眼看见"),
        (146.0, 10.0, s16, True,
         "五种 AI 流派、局域网 PvP，还有中 / 英双语界面。",
         "快攻 · 中速 · 控制 · 连携 · 反制，各有打法"),
        (156.0, 8.0, s17, True,
         "Windows 双击 play_game.bat，或经 itch.io 获取发布包。",
         "选牌组 → 选对手 → 开始战斗"),
        (164.0, 8.0, s18, True,
         "感谢《原神》与 KARDS 的灵感；非商业同人学习作品。",
         "角色与设定版权归米哈游所有 · 如有不妥请联系删除"),
        (172.0, 8.0, s19, False,
         "共鸣卡牌战——让元素，回应你的每一步。",
         "现在开战 · Godot 4.7.2 · Windows / Web"),
    ]
    tl = []
    for i, (start, dur, fn_, chrome, cap, sub) in enumerate(specs):
        tl.append({"idx": i + 1, "start": start, "end": start + dur, "dur": dur, "fn": fn_,
                   "chrome": chrome, "caption": make_caption_layer(cap, sub), "cap_text": cap, "sub_text": sub})
    return tl


def shot_at(t):
    tl = A["timeline"]
    for s in tl:
        if s["start"] <= t < s["end"]:
            return s
    return tl[-1]


def render_frame(t):
    t = clamp(t, 0.0, DURATION - 1e-4)
    s = shot_at(t)
    tl = t - s["start"]
    f = s["fn"](tl, s["dur"])
    if f.mode != "RGBA":
        f = f.convert("RGBA")
    if s["chrome"]:
        comp(f, A["chrome"][section_label_at(t)], 0, 0)
    # 字幕条
    ca = smooth(tl / 0.32) * (1 - smooth((tl - (s["dur"] - 0.32)) / 0.32))
    comp(f, s["caption"], 0, H - 190, ca)
    # 进度条
    ov = Image.new("RGBA", (W, 14), (0, 0, 0, 0))
    od = ImageDraw.Draw(ov)
    od.rectangle([0, 7, W, 9], fill=(255, 255, 255, 32))
    od.rectangle([0, 6, int(W * t / DURATION), 10], fill=(238, 196, 116, 225))
    for st, _ in A["sections"]:
        x = int(W * st / DURATION)
        od.rectangle([x, 4, x + 1, 12], fill=(255, 255, 255, 120))
    f.alpha_composite(ov, (0, H - 14))
    # 镜头间压暗（快速 dip-to-black），首尾淡入淡出
    dmin = 99.0
    for sh in A["timeline"]:
        if sh["start"] > 0:
            dmin = min(dmin, abs(t - sh["start"]))
    da = 0.82 * (1 - clamp(dmin / 0.26)) ** 1.7 if dmin < 0.26 else 0.0
    if t < 0.9:
        da = max(da, 0.92 * (1 - smooth(t / 0.9)))
    if t > DURATION - 1.4:
        da = max(da, 0.96 * smooth((t - (DURATION - 1.4)) / 1.4))
    if da > 0.004:
        idx = int(clamp(da, 0, 1) * 32)
        f.alpha_composite(A["black"][idx])
    return f.convert("RGB")


# ----------------------------------------------------------------------------
# 海报（1920x1080）
# ----------------------------------------------------------------------------
def make_poster():
    PW, PH = 1920, 1080
    bg = build_bg(PW, PH)
    bg.alpha_composite(radial_glow(PW, PH, 1480, 540, 720, (145, 96, 42), 110))
    bg.alpha_composite(radial_glow(PW, PH, 240, 160, 620, (30, 110, 150), 90))
    bg.alpha_composite(radial_glow(PW, PH, 760, 520, 720, (24, 48, 92), 95))
    f = bg
    d = ImageDraw.Draw(f)
    # 左侧文案
    T(d, (108, 124), "回合制 · 元素反应 · 卡牌战棋", fb(34), GOLD)
    spaced_text(f, 340, 188, "REACTION CARD BATTLER", fb(24), (180, 196, 220, 255), tracking=9)
    T(d, (100, 224), "共鸣卡牌战", fb(152), WHITE, shadow=True)
    d.line([(110, 438), (720, 438)], fill=(238, 196, 116, 190), width=3)
    d.polygon([(748, 438), (760, 426), (772, 438), (760, 450)], fill=GOLD)
    T(d, (110, 474), "三条阵线，七种元素，827 张卡牌。", fb(44), (244, 232, 212, 255), shadow=True)
    T(d, (110, 544), "把元素反应搬进卡牌战场——部署、推进、引爆，击穿对手总部。", fr(28), (206, 218, 236, 255))
    # 特性胶囊
    x = 110
    for txt, col in [("827 张卡牌", GOLD_L), ("1386 条特效", (150, 228, 255, 255)), ("7 国国情", (168, 230, 160, 255)),
                     ("中 / 英双语", (224, 208, 255, 255))]:
        c = chip_layer(txt, 26, fill=(12, 20, 38, 230), color=col, outline=rgba(col, 130), padx=24, pady=12)
        comp(f, c, x, 612)
        x += c.width + 16
    # 大数字统计条
    stats = [("827", "张卡牌"), ("170", "单位卡"), ("1386", "条特效"), ("46", "种特效 kind")]
    sx = 110
    for i, (num, label) in enumerate(stats):
        T(d, (sx, 716), num, fn(82), (255, 224, 168, 255) if i % 2 == 0 else (150, 228, 255, 255), shadow=True)
        T(d, (sx + 2, 808), label, fb(24), (206, 218, 236, 255))
        if i < 3:
            d.line([(sx + 208, 730), (sx + 208, 830)], fill=(255, 255, 255, 32), width=2)
        sx += 242
    # 底部分隔与说明
    d.line([(110, 944), (1020, 944)], fill=(238, 196, 116, 90), width=2)
    T(d, (110, 974), "Godot 4.7.2 · 数据驱动 · Windows / Web", fb(26), (238, 214, 168, 255))
    T(d, (110, 1018), "11 类基础反应 + 5 种星 / 月升级 · 9 章剧情 · 5 种 AI 流派 · 局域网 PvP", fr(22), (180, 194, 216, 255))
    T(d, (1830, 1020), "非商业同人 · 学习作品", fr(21), (150, 164, 186, 255), anchor="ra")
    # 右侧卡扇（先外后内）
    fan = [("g085", 1238, 590, -18), ("g084", 1350, 552, -9), ("g080", 1462, 530, 0),
           ("g060", 1574, 552, 9), ("g066", 1686, 590, 18)]
    layers = []
    for cid, cx, cy, ang in fan:
        layers.append((make_card_piece(cid, 276, 414, ang), cx, cy))
    for i in [0, 4, 1, 3, 2]:
        lay, cx, cy = layers[i]
        place_center(f, lay, cx, cy)
    # 顶部和底部细线
    d.line([(110, 86), (1810, 86)], fill=(255, 255, 255, 28), width=2)
    d.line([(110, 1050), (1810, 1050)], fill=(255, 255, 255, 24), width=2)
    return f.convert("RGB")


# ----------------------------------------------------------------------------
# 原创合成配乐
# ----------------------------------------------------------------------------
def synth_music(path: Path, sr=44100):
    dur = DURATION
    n = int(dur * sr)
    L = np.zeros(n, dtype=np.float32)
    R = np.zeros(n, dtype=np.float32)
    bpm = 75.0
    beat = 60.0 / bpm
    bar = beat * 4
    rng = np.random.default_rng(42)
    chords = {
        "Dm": [50, 57, 62, 65, 69],
        "Bb": [46, 53, 58, 62, 65],
        "F": [41, 48, 53, 57, 60, 65],
        "C": [48, 55, 60, 64, 67],
        "Gm": [43, 50, 55, 58, 62],
        "Am": [45, 52, 57, 60, 64],
    }
    prog = (
        ["Dm", "Bb", "F", "C", "Dm", "Bb"]
        + ["Dm", "Bb", "F", "C", "Dm", "Bb", "F", "C", "Dm", "Bb"]
        + ["Bb", "F", "C", "Dm", "Bb", "F", "C", "Gm", "Am", "Dm", "Bb"]
        + ["Dm", "Bb", "F", "C", "Dm", "Bb", "F", "C", "Bb", "C", "Dm", "F",
           "Bb", "C", "Dm", "Dm", "Dm", "Bb", "F", "C", "Dm", "Bb"]
        + ["Dm", "Bb", "F", "C", "Dm", "Bb", "Dm", "Dm"]
    )
    def mtof(m):
        return 440.0 * (2.0 ** ((m - 69) / 12.0))
    def add(start_sec, sig, gain=1.0, pan=0.0):
        i0 = int(start_sec * sr)
        if i0 < 0:
            sig = sig[-i0:]
            i0 = 0
        if i0 >= n:
            return
        m = min(len(sig), n - i0)
        gl = gain * math.sqrt(0.5 * (1 - pan))
        gr = gain * math.sqrt(0.5 * (1 + pan))
        L[i0:i0 + m] += sig[:m] * gl
        R[i0:i0 + m] += sig[:m] * gr
    def energy(t):
        if t < 18: return 0.58
        if t < 50: return 0.82
        if t < 84: return 0.92
        if t < 156: return 1.0
        return 0.72
    # 反向缓慢起音
    for bi, cname in enumerate(prog):
        t0 = bi * bar
        if t0 >= dur:
            break
        e = energy(t0)
        notes = chords[cname]
        # Pad：逐音叠加，左右轻微失谐
        ln = int((bar + 1.1) * sr)
        tt = np.arange(ln, dtype=np.float32) / sr
        env = np.minimum(1.0, tt / 0.9) * np.minimum(1.0, np.maximum(0.0, (bar + 1.1 - tt) / 1.1))
        env = env * (0.9 + 0.1 * np.sin(2 * math.pi * 0.11 * tt + bi))
        padL = np.zeros(ln, dtype=np.float32)
        padR = np.zeros(ln, dtype=np.float32)
        for k, m in enumerate(notes):
            f0 = mtof(m)
            amp = 0.22 if k < 3 else 0.12
            ph = 0.15 * k
            padL += amp * (np.sin(2 * math.pi * f0 * tt + ph) + 0.18 * np.sin(2 * math.pi * 2 * f0 * tt + ph)
                           + 0.07 * np.sin(2 * math.pi * 3 * f0 * tt + ph))
            padR += amp * (np.sin(2 * math.pi * f0 * 1.0025 * tt + ph) + 0.18 * np.sin(2 * math.pi * 2 * f0 * 1.0025 * tt + ph)
                           + 0.07 * np.sin(2 * math.pi * 3 * f0 * tt + ph))
        add(t0, padL * env, 0.115 * e, -0.35)
        add(t0, padR * env, 0.115 * e, 0.35)
        # 低音
        root = mtof(notes[0] - 12)
        for b in range(4):
            if b not in (0, 2) and e < 0.7:
                continue
            bt = t0 + b * beat
            bl = int(beat * 0.95 * sr)
            tb = np.arange(bl, dtype=np.float32) / sr
            benv = (1 - np.exp(-tb * 90)) * np.exp(-tb * 2.8)
            bsig = np.sin(2 * math.pi * root * tb) + 0.25 * np.sin(2 * math.pi * root * 2 * tb)
            add(bt, bsig * benv, 0.15 * e, 0.0)
        # 拨弦琶音
        if bi >= 5:
            pattern = [2, 3, 4, 2, 3, 4, 1, 3, 2, 4, 3, 1, 2, 3, 4, 2]
            step = beat / 2
            for j in range(16):
                if j % 2 == 1 and bi < 12:
                    continue
                pt = t0 + j * step
                m = notes[pattern[(j + bi) % len(pattern)] % len(notes)] + 12
                f0 = mtof(m)
                pl = int(1.3 * sr)
                tp = np.arange(pl, dtype=np.float32) / sr
                penv = (1 - np.exp(-tp * 160)) * np.exp(-tp * 5.0)
                psig = (np.sin(2 * math.pi * f0 * tp) + 0.28 * np.sin(2 * math.pi * 2 * f0 * tp)
                        + 0.1 * np.sin(2 * math.pi * 3 * f0 * tp)) * penv
                pan = 0.42 if j % 2 == 0 else -0.42
                g = 0.065 * e
                add(pt, psig, g, pan)
                add(pt + 0.37, psig, g * 0.34, -pan)
                add(pt + 0.74, psig, g * 0.16, pan)
        # 轻鼓点
        if bi >= 5:
            for b in (0, 2):
                kt = t0 + b * beat
                kl = int(0.32 * sr)
                tk = np.arange(kl, dtype=np.float32) / sr
                fsw = 46 + 55 * np.exp(-tk * 28)
                phase = 2 * math.pi * np.cumsum(fsw) / sr
                ksig = np.sin(phase) * np.exp(-tk * 16)
                add(kt, ksig, 0.19 * e, 0.0)
            # 细碎沙锤
            if bi >= 12:
                for j in range(8):
                    st = t0 + j * beat / 2 + 0.02
                    nl = int(0.05 * sr)
                    tn = np.arange(nl, dtype=np.float32) / sr
                    ns = rng.normal(0, 1, nl).astype(np.float32) * np.exp(-tn * 90)
                    add(st, ns, 0.018 * e, 0.3 if j % 2 else -0.3)
    # 开场与转场的微光/上扬
    for at, gl in [(0.0, 0.05), (18.0, 0.04), (50.0, 0.045), (84.0, 0.05), (156.0, 0.04), (172.0, 0.035)]:
        nl = int(2.6 * sr)
        tn = np.arange(nl, dtype=np.float32) / sr
        env = (tn / 2.6) ** 2 * np.minimum(1, (2.6 - tn) / 0.6)
        ns = rng.normal(0, 1, nl).astype(np.float32)
        # 简单一阶低通，让噪声更柔
        ns = np.convolve(ns, np.ones(24, dtype=np.float32) / 24, mode="same")
        add(at - 1.4, ns * env, gl, -0.2)
        add(at - 1.4, np.sin(2 * math.pi * (180 + 160 * tn / 2.6) * tn) * env * 0.3, gl, 0.2)
    # 主输出
    mix = np.stack([L, R], axis=1)
    # 淡入淡出
    tt = np.arange(n, dtype=np.float32) / sr
    fade = np.minimum(1.0, tt / 1.8) * np.minimum(1.0, np.maximum(0.0, (dur - tt) / 3.6))
    mix *= fade[:, None]
    peak = float(np.max(np.abs(mix)))
    rms = float(np.sqrt(np.mean(mix ** 2)))
    target_rms = 0.085
    gain = min(0.86 / max(peak, 1e-6), target_rms / max(rms, 1e-6))
    mix = np.clip(mix * gain, -0.95, 0.95)
    pcm = (mix * 32767.0).astype(np.int16)
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(2)
        wf.setsampwidth(2)
        wf.setframerate(sr)
        wf.writeframes(pcm.tobytes())
    return {"peak": float(np.max(np.abs(mix))), "rms": float(np.sqrt(np.mean(mix ** 2))), "gain": gain}


# ----------------------------------------------------------------------------
# 渲染与编码
# ----------------------------------------------------------------------------
def prepare_all():
    t0 = time.time()
    OUT.mkdir(parents=True, exist_ok=True)
    STORE.mkdir(parents=True, exist_ok=True)
    prepare_common()
    for fn_ in [prepare_s01, prepare_s02, prepare_s03, prepare_s04, prepare_s05, prepare_s06, prepare_s07,
                prepare_s08, prepare_s09, prepare_s10, prepare_s11, prepare_s12, prepare_s13, prepare_s14,
                prepare_s15, prepare_s16, prepare_s17, prepare_s18, prepare_s19]:
        fn_()
    A["timeline"] = build_timeline()
    D = A["D"]
    print(f"[prep] {time.time() - t0:.1f}s · cards={D['n_cards']} units={D['n_units']} "
          f"effects={D['n_effects']} kinds={D['n_kinds']} decks={D['n_decks']} chapters={D['n_chapters']}")
    print("[prep] 基础反应:", "、".join(f"{k}({D['base_pair_text'][k]})" for k in BASE_ORDER))
    print("[prep] 升级反应:", "、".join(f"{x['name']}({x['pair']}←{x['base']})" for x in D["tiers"]))


def encode_video(out_mp4: Path, wav_path: Path | None = None):
    total = int(round(DURATION * FPS))
    cmd = [
        "ffmpeg", "-y", "-hide_banner", "-loglevel", "error",
        "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-",
    ]
    if wav_path is not None and wav_path.exists():
        cmd += ["-i", str(wav_path)]
    cmd += [
        "-c:v", "libx264", "-preset", "medium", "-crf", "19", "-pix_fmt", "yuv420p",
        "-profile:v", "high", "-level", "4.0", "-r", str(FPS), "-g", str(FPS * 2),
        "-movflags", "+faststart",
    ]
    if wav_path is not None and wav_path.exists():
        cmd += ["-c:a", "aac", "-b:a", "192k", "-ar", "44100", "-ac", "2", "-shortest"]
    cmd += [str(out_mp4)]
    proc = subprocess.Popen(cmd, stdin=subprocess.PIPE)
    t0 = time.time()
    last = 0
    try:
        for i in range(total):
            t = i / FPS
            frame = render_frame(t)
            proc.stdin.write(frame.tobytes())
            if i - last >= FPS * 20:
                last = i
                el = time.time() - t0
                print(f"[encode] {i}/{total} frames ({i / FPS:.0f}s) · {el:.0f}s elapsed · {i / max(el, 1):.1f} fps", flush=True)
        proc.stdin.close()
        rc = proc.wait()
        if rc != 0:
            raise RuntimeError(f"ffmpeg 返回 {rc}")
    except Exception:
        try:
            proc.kill()
        except Exception:
            pass
        raise
    print(f"[encode] done: {out_mp4} ({out_mp4.stat().st_size / 1048576:.1f} MB) in {time.time() - t0:.0f}s", flush=True)


def main():
    ap = argparse.ArgumentParser(description="生成《共鸣卡牌战》3 分钟宣传片")
    ap.add_argument("--poster-only", action="store_true", help="只生成封面 store/promo_poster.png")
    ap.add_argument("--preview", default="", help="逗号分隔的成片时间点（秒），只导出预览帧")
    ap.add_argument("--skip-video", action="store_true", help="生成封面与配乐，不渲染视频")
    ap.add_argument("--no-music", action="store_true", help="不合成配乐（复用/生成静音音轨）")
    ap.add_argument("--out", default=str(STORE / "promo_3min.mp4"), help="输出视频路径")
    args = ap.parse_args()

    prepare_all()
    OUT.mkdir(parents=True, exist_ok=True)
    STORE.mkdir(parents=True, exist_ok=True)

    if args.preview:
        for tok in [x.strip() for x in args.preview.split(",") if x.strip()]:
            t = float(tok)
            img = render_frame(t)
            p = OUT / f"preview_{t:06.2f}s.png"
            img.save(p)
            print(f"[preview] {p}")
        return

    poster = make_poster()
    poster_path = STORE / "promo_poster.png"
    poster.save(poster_path, optimize=True)
    print(f"[poster] {poster_path} ({poster.size[0]}x{poster.size[1]}, {poster_path.stat().st_size / 1024:.0f} KB)")
    if args.poster_only:
        return

    wav_path = OUT / "promo_music.wav"
    if args.no_music:
        wav_path = None
    else:
        stats = synth_music(wav_path)
        print(f"[music] {wav_path} · peak={stats['peak']:.3f} rms={stats['rms']:.3f} gain={stats['gain']:.2f}")
    if args.skip_video:
        return
    out_mp4 = Path(args.out)
    out_mp4.parent.mkdir(parents=True, exist_ok=True)
    encode_video(out_mp4, wav_path)


if __name__ == "__main__":
    main()
