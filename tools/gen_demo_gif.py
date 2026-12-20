# -*- coding: utf-8 -*-
"""生成 60 秒演示 GIF（I3）。
用法：python tools/gen_demo_gif.py
输入：store/screenshots/*.png（由 logs/ 的最终截图复制而来）
输出：store/demo_60s.gif
"""
from PIL import Image, ImageDraw, ImageFont
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SS = os.path.join(ROOT, "store", "screenshots")
OUT = os.path.join(ROOT, "store", "demo_60s.gif")

FRAMES = [
    ("01_menu.png", "《反应卡牌对决》— 七国元素 · 卡牌战棋", 9),
    ("02_deckbuilder.png", "14 套主题牌组 · 自由构筑", 9),
    ("03_battle.png", "三阵线战场 · 部署 / 攻击 / 元素反应", 12),
    ("04_showcase.png", "800+ 张卡牌 · 41 种特效 · 12 种新机制", 10),
    ("05_lab.png", "机制试验场 · 每种机制点进去就能玩", 10),
    ("05_lab.png", "Godot 4 · 开源 · 数据驱动", 10),
]

W, H = 960, 600
BAR = 64
font = ImageFont.truetype(r"C:\Windows\Fonts\msyh.ttc", 28)
font_small = ImageFont.truetype(r"C:\Windows\Fonts\msyh.ttc", 18)

def make_frame(path, caption, idx, total):
    im = Image.open(os.path.join(SS, path)).convert("RGB").resize((W, H), Image.LANCZOS)
    d = ImageDraw.Draw(im, "RGBA")
    d.rectangle([0, H - BAR, W, H], fill=(12, 16, 24, 220))
    d.text((24, H - BAR + 16), caption, font=font, fill=(255, 236, 190))
    d.text((W - 96, H - BAR + 22), "%d / %d" % (idx + 1, total), font=font_small, fill=(170, 180, 200))
    return im

def main():
    frames = []
    for i, (p, c, s) in enumerate(FRAMES):
        frames.append(make_frame(p, c, i, len(FRAMES)))
    # 调色板量化：每帧单独自适应，避免颜色漂移
    q = [f.quantize(colors=128, method=Image.MEDIANCUT, dither=Image.FLOYDSTEINBERG) for f in frames]
    q[0].save(OUT, save_all=True, append_images=q[1:], duration=[s * 1000 for _, _, s in FRAMES], loop=0, optimize=True, disposal=2)
    print("wrote", OUT, os.path.getsize(OUT), "bytes")

if __name__ == "__main__":
    main()
