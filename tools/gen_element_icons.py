# -*- coding: utf-8 -*-
"""生成七元素图标（原神游戏内官方 UI 图标，64x64 RGBA PNG）。

【为什么不再手绘】
之前这版是自己用 PIL 几何图形拼的「仿原神」剪影 —— 形状对，但不是原神的图标。
用户否了：「我的意思是原神本来不是就有7种图标么，你搬过来用」。
所以现在改成**直接搬官方素材**：源图放在 tools/elem_src/，
就是游戏内 UI 用的那七张 UI_Buff_Element_*.png（64x64，带透明通道），
这里只做「调色板 → RGBA」的规范化与重新导出，不改任何像素形状。

【源图怎么来的】
gi.yatta.moe 的 UI 资源（社区镜像，非官方分发渠道）：
  UI_Buff_Element_Fire       -> pyro.png      火
  UI_Buff_Element_Water      -> hydro.png     水
  UI_Buff_Element_Wind       -> anemo.png     风
  UI_Buff_Element_Rock       -> geo.png       岩
  UI_Buff_Element_Electric   -> electro.png   雷
  UI_Buff_Element_Ice        -> cryo.png      冰
  UI_Buff_Element_Grass      -> dendro.png    草
原始文件是 P 模式（调色板 + tRNS 透明），体积 2~3KB。
搬进仓库后生成器不再需要联网，可重复运行（幂等）。

【为什么 64x64】
恰好就是游戏内图标的原始尺寸（不是我选的），卡面下沿显示 18px，
64px 源图缩下去仍然清楚。

输出：
  assets/ui/elem/<id>.png        七张元素图标
  logs/elem_icons_sheet.png      2x4 对照图（深色底，供视觉核验）
"""
import os
import sys

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC_DIR = os.path.join(ROOT, 'tools', 'elem_src')
OUT_DIR = os.path.join(ROOT, 'assets', 'ui', 'elem')
LOG_DIR = os.path.join(ROOT, 'logs')

SIZE = 64
BG = (0x1a, 0x1c, 0x21, 255)

# 本作元素 id -> (中文名, 官方源文件名)
ELEMENTS = [
    ('fire', '\u706b', 'pyro.png'),
    ('water', '\u6c34', 'hydro.png'),
    ('lightning', '\u96f7', 'electro.png'),
    ('ice', '\u51b0', 'cryo.png'),
    ('wind', '\u98ce', 'anemo.png'),
    ('geo', '\u5ca9', 'geo.png'),
    ('dendro', '\u8349', 'dendro.png'),
]


def load_rgba(path):
    """P 模式调色板图 → RGBA，保留原本的透明通道。

    convert('RGBA') 会把 tRNS 展开成 alpha；不能先 convert('RGB')，
    否则透明底会变成白底，缩到 18px 后边缘一圈白毛。
    """
    im = Image.open(path)
    if im.mode != 'RGBA':
        im = im.convert('RGBA')
    return im


def normalize(im):
    """统一到 SIZE×SIZE。源图本来就是 64x64，这里只是兜底。"""
    if im.size != (SIZE, SIZE):
        im = im.resize((SIZE, SIZE), Image.LANCZOS)
    return im


def stats(im):
    """(尺寸, 透明像素占比, 主色 RGB)。

    主色只统计 alpha > 200 的像素，避免半透明的抗锯齿边把颜色拉淡。
    """
    px = list(im.getdata())
    total = len(px)
    clear = sum(1 for p in px if p[3] == 0)
    hist = {}
    for r, g, b, a in px:
        if a > 200:
            hist[(r, g, b)] = hist.get((r, g, b), 0) + 1
    main = max(hist.items(), key=lambda kv: kv[1])[0] if hist else (0, 0, 0)
    return 100.0 * clear / total, main


def build_sheet(paths):
    """2 行 4 列，每格 128x128（64px 图标居中 + 32px 边距），深色底模拟卡面。"""
    cell = 128
    cols, rows = 4, 2
    sheet = Image.new('RGBA', (cell * cols, cell * rows), BG)
    for i, path in enumerate(paths):
        im = Image.open(path).convert('RGBA')
        left = (i % cols) * cell + (cell - im.width) // 2
        top = (i // cols) * cell + (cell - im.height) // 2
        sheet.alpha_composite(im, (left, top))
    os.makedirs(LOG_DIR, exist_ok=True)
    out = os.path.join(LOG_DIR, 'elem_icons_sheet.png')
    sheet.save(out, 'PNG', optimize=True)
    return out


def main():
    if not os.path.isdir(SRC_DIR):
        print('[ERR] \u6e90\u56fe\u76ee\u5f55\u4e0d\u5b58\u5728\uff1a%s' % SRC_DIR)
        return 1

    os.makedirs(OUT_DIR, exist_ok=True)
    paths = []
    for eid, cn, src_name in ELEMENTS:
        src = os.path.join(SRC_DIR, src_name)
        if not os.path.isfile(src):
            print('[ERR] \u7f3a\u6e90\u56fe %s' % src)
            return 1
        im = normalize(load_rgba(src))
        out = os.path.join(OUT_DIR, eid + '.png')
        im.save(out, 'PNG', optimize=True)
        paths.append(out)
        pct, main_rgb = stats(im)
        print('%-12s %dx%d  \u900f\u660e %2d%%  \u4e3b\u8272 (%d,%d,%d)'
              % (eid + '.png', im.width, im.height, round(pct),
                 main_rgb[0], main_rgb[1], main_rgb[2]))

    sheet = build_sheet(paths)
    print('\n\u5bf9\u7167\u56fe -> %s' % sheet)
    print('\u5171 %d \u5f20\u56fe\u6807 -> %s' % (len(paths), OUT_DIR))
    return 0


if __name__ == '__main__':
    sys.exit(main())
