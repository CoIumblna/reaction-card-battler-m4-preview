# -*- coding: utf-8 -*-
"""把 assets/cards/*.png 统一裁成卡面展示用的「横向画带」。

为什么：原卡面是竖向全身立绘，卡牌 UI 里的画框是横向的，
`STRETCH_KEEP_ASPECT_COVERED` 会在上下各裁一刀 —— 正好把头裁掉（用户反馈）。
这里改成预先裁成画框的精确比例、从顶部开始取（头在上、留到胸口/腰），
UI 里再 KEEP_ASPECT_COVERED 就不会二次裁切。

用法：python tools/recrop_art.py
"""
import io
import os

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, 'assets', 'cards')

# 卡牌画框的比例：宽 184 x 高 150（见 src/ui/card_view.gd 的 frame 尺寸）
RATIO = 184.0 / 150.0
OUT_W = 368          # 2 倍，够 200px 宽的卡用
TOP_BIAS = 0.06      # 从顶部再往下让一点点，避免切到发梢


def recrop(path):
    im = Image.open(path).convert('RGB')
    w, h = im.size
    band_h = int(round(w / RATIO))
    if band_h >= h:
        # 图本来就不够高：按高度反算宽度，居中裁
        band_w = int(round(h * RATIO))
        x = (w - band_w) // 2
        im = im.crop((x, 0, x + band_w, h))
    else:
        y = int(round(h * TOP_BIAS))
        y = min(y, h - band_h)
        im = im.crop((0, y, w, y + band_h))
    out_h = int(round(OUT_W / RATIO))
    return im.resize((OUT_W, out_h), Image.LANCZOS)


def main():
    files = sorted(f for f in os.listdir(OUT) if f.endswith('.png'))
    n = 0
    for f in files:
        p = os.path.join(OUT, f)
        try:
            recrop(p).save(p, 'PNG', optimize=True)
            n += 1
        except Exception as e:
            print('  FAIL', f, e)
    print('重裁 %d 张（%dx%d）' % (n, OUT_W, int(round(OUT_W / RATIO))))


if __name__ == '__main__':
    main()
