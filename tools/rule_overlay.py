# -*- coding: utf-8 -*-
"""在截图上叠标尺（每 20px 一条细线，每 100px 一条粗线 + 数字），交给 vision 读阵线带的上下边界。

用法：python tools/rule_overlay.py <in.png> <out.png>
"""
import sys
from PIL import Image, ImageDraw, ImageFont

IN = sys.argv[1] if len(sys.argv) > 1 else 'logs/align_check.png'
OUT = sys.argv[2] if len(sys.argv) > 2 else 'logs/align_ruler.png'

im = Image.open(IN).convert('RGB')
d = ImageDraw.Draw(im)
W, H = im.size
try:
    f = ImageFont.truetype('C:/Windows/Fonts/arialbd.ttf', 16)
except Exception:
    f = ImageFont.load_default()

for y in range(0, H, 20):
    major = (y % 100 == 0)
    col = (255, 60, 60) if major else (0, 220, 255)
    d.line([(0, y), (W - 1, y)], fill=col, width=2 if major else 1)
    if major:
        d.rectangle([0, y, 62, y + 18], fill=(0, 0, 0))
        d.text((4, y + 1), str(y), fill=(255, 255, 0), font=f)

# 右侧也标一份，避免玩家区被手牌遮住
for y in range(0, H, 100):
    d.rectangle([W - 62, y, W - 1, y + 18], fill=(0, 0, 0))
    d.text((W - 58, y + 1), str(y), fill=(255, 255, 0), font=f)

im.save(OUT)
print('saved', OUT, im.size)
