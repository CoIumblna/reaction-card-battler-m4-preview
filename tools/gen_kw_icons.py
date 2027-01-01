# -*- coding: utf-8 -*-
"""生成词条 / 状态小图标（KARDS 那种单位侧面的小图形）。

KARDS 里「奋战」是侧面一个小闪电，激活时亮、未激活时暗。本作用同一套做法：
每个词条一张 20x20 的白色线稿 PNG，运行时用 modulate 调亮暗，
这样不用为「亮/暗」各存一份素材。

画法：全部用几何图形拼，不依赖任何外部素材，风格统一（圆角 + 2px 线）。
输出 assets/ui/kw/<id>.png 与 assets/ui/st/<id>.png。
"""
import math
import os

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
KW_DIR = os.path.join(ROOT, 'assets', 'ui', 'kw')
ST_DIR = os.path.join(ROOT, 'assets', 'ui', 'st')
S = 20          # 画布边长
C = S / 2.0     # 中心
W = 2           # 线宽


def new():
    im = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    return im, ImageDraw.Draw(im)


def save(im, folder, name):
    os.makedirs(folder, exist_ok=True)
    im.save(os.path.join(folder, name + '.png'), 'PNG', optimize=True)


def bolt(d, cx=C, cy=C, r=7):
    """闪电（闪击 / 奋战）。"""
    pts = [(cx + 1, cy - r), (cx - 4, cy + 1), (cx - 0.5, cy + 1),
           (cx - 1, cy + r), (cx + 4, cy - 1), (cx + 0.5, cy - 1)]
    d.polygon(pts, fill=(255, 255, 255, 235), outline=(255, 255, 255, 255))


def shield(d, cx=C, cy=C, r=6.5):
    """盾牌（护卫 / 固守 / 护盾）。上沿平、下沿收成尖，才一眼看得出是盾。"""
    pts = [(cx - r, cy - r * 0.78), (cx + r, cy - r * 0.78),
           (cx + r, cy + r * 0.10), (cx, cy + r),
           (cx - r, cy + r * 0.10)]
    d.polygon(pts, fill=(255, 255, 255, 190), outline=(255, 255, 255, 255))


def eye(d, cx=C, cy=C):
    """眼睛（情报 / 隐蔽）。"""
    d.arc([cx - 7, cy - 6, cx + 7, cy + 6], 200, 340, fill=(255, 255, 255, 255), width=W)
    d.arc([cx - 7, cy - 6, cx + 7, cy + 6], 20, 160, fill=(255, 255, 255, 255), width=W)
    d.ellipse([cx - 2, cy - 2, cx + 2, cy + 2], fill=(255, 255, 255, 255))


def pierce_smoke(d, cx=C, cy=C):
    """穿烟（云团 + 贯穿箭头）：一眼看出「打穿烟幕」。"""
    for ox, oy, r in [(-4.5, 2.5, 3.4), (0.5, -1.5, 4.0), (4.5, 2.5, 3.0)]:
        d.ellipse([cx + ox - r, cy + oy - r, cx + ox + r, cy + oy + r],
                  fill=(255, 255, 255, 105))
    # 贯穿的箭头（从左下穿到右上）
    d.line([(cx - 8, cy + 7), (cx + 6.5, cy - 6.5)], fill=(255, 255, 255, 255), width=W + 1)
    d.polygon([(cx + 8, cy - 8), (cx + 2.2, cy - 6.2), (cx + 5.8, cy - 2.6)],
              fill=(255, 255, 255, 255))


def smoke(d, cx=C, cy=C):
    """云团（烟幕）。"""
    for i, (ox, oy, r) in enumerate([(-4, 2, 4), (0, -2, 4.6), (4, 2, 4)]):
        d.ellipse([cx + ox - r, cy + oy - r, cx + ox + r, cy + oy + r],
                  fill=(255, 255, 255, 120 if i else 170))


def mountain(d, cx=C, cy=C):
    """山（山地）。"""
    d.polygon([(cx - 7, cy + 5), (cx - 1, cy - 5), (cx + 2, cy + 1),
               (cx + 3.5, cy - 1.5), (cx + 7, cy + 5)],
              outline=(255, 255, 255, 255), width=W)


def chains(d, cx=C, cy=C):
    """两个环（羁绊 / 钳击）。"""
    d.ellipse([cx - 8, cy - 4, cx - 0, cy + 4], outline=(255, 255, 255, 255), width=W)
    d.ellipse([cx + 0, cy - 4, cx + 8, cy + 4], outline=(255, 255, 255, 255), width=W)


def pincer(d, cx=C, cy=C):
    """两侧箭头往中间（钳击）。"""
    d.line([(cx - 8, cy - 5), (cx - 3, cy), (cx - 8, cy + 5)],
           fill=(255, 255, 255, 255), width=W)
    d.line([(cx + 8, cy - 5), (cx + 3, cy), (cx + 8, cy + 5)],
           fill=(255, 255, 255, 255), width=W)


def ambush(d, cx=C, cy=C):
    """斜刺（伏击）。"""
    d.line([(cx - 6, cy + 6), (cx + 6, cy - 6)], fill=(255, 255, 255, 255), width=W + 1)
    d.line([(cx + 2, cy - 6), (cx + 6, cy - 6), (cx + 6, cy - 2)],
           fill=(255, 255, 255, 255), width=W)


def armor(d, cx=C, cy=C, layers=1):
    """层叠甲片（重甲 N）。"""
    for i in range(layers):
        y = cy - 3 + i * 3
        d.line([(cx - 6, y + 2), (cx, y - 2), (cx + 6, y + 2)],
               fill=(255, 255, 255, 255), width=W)


def star(d, cx=C, cy=C, r=6.5, n=5):
    """星（老兵）。"""
    pts = []
    for i in range(n * 2):
        ang = -math.pi / 2 + i * math.pi / n
        rr = r if i % 2 == 0 else r * 0.45
        pts.append((cx + rr * math.cos(ang), cy + rr * math.sin(ang)))
    d.polygon(pts, fill=(255, 255, 255, 230))


def plus(d, cx=C, cy=C):
    """十字（治疗 / 恢复）。"""
    d.line([(cx - 6, cy), (cx + 6, cy)], fill=(255, 255, 255, 255), width=W + 1)
    d.line([(cx, cy - 6), (cx, cy + 6)], fill=(255, 255, 255, 255), width=W + 1)


def drop(d, cx=C, cy=C):
    """水滴（元素附着）。"""
    d.polygon([(cx, cy - 7), (cx + 5, cy + 2), (cx, cy + 7), (cx - 5, cy + 2)],
              outline=(255, 255, 255, 255), width=W)


def flame(d, cx=C, cy=C):
    """火苗（燃烧）。"""
    d.polygon([(cx, cy - 7.5), (cx + 4, cy - 1), (cx + 5, cy + 4),
               (cx, cy + 7.5), (cx - 5, cy + 4), (cx - 4, cy - 1)],
              fill=(255, 255, 255, 210))


def snow(d, cx=C, cy=C):
    """雪花（冻结）。"""
    for k in range(3):
        ang = k * math.pi / 3
        dx, dy = math.cos(ang) * 7, math.sin(ang) * 7
        d.line([(cx - dx, cy - dy), (cx + dx, cy + dy)],
               fill=(255, 255, 255, 255), width=W)


def arrow_down(d, cx=C, cy=C):
    """向下的箭头（减益）。"""
    d.line([(cx, cy - 7), (cx, cy + 5)], fill=(255, 255, 255, 255), width=W)
    d.polygon([(cx - 4, cy + 3), (cx + 4, cy + 3), (cx, cy + 8)],
              fill=(255, 255, 255, 255))


def arrow_right(d, cx=C, cy=C):
    """右箭头（动员 / 前进）。"""
    d.line([(cx - 7, cy), (cx + 4, cy)], fill=(255, 255, 255, 255), width=W)
    d.polygon([(cx + 2, cy - 4), (cx + 2, cy + 4), (cx + 8, cy)],
              fill=(255, 255, 255, 255))


def recycle(d, cx=C, cy=C):
    """环形箭头（回收）。"""
    d.arc([cx - 7, cy - 7, cx + 7, cy + 7], 40, 300, fill=(255, 255, 255, 255), width=W)
    d.polygon([(cx + 6, cy + 4), (cx + 8.5, cy - 1), (cx + 3, cy - 1)],
              fill=(255, 255, 255, 255))


def target(d, cx=C, cy=C):
    """准星（警戒 / 炮击）。"""
    d.ellipse([cx - 6, cy - 6, cx + 6, cy + 6], outline=(255, 255, 255, 255), width=W)
    d.line([(cx - 9, cy), (cx - 3, cy)], fill=(255, 255, 255, 255), width=W)
    d.line([(cx + 3, cy), (cx + 9, cy)], fill=(255, 255, 255, 255), width=W)
    d.line([(cx, cy - 9), (cx, cy - 3)], fill=(255, 255, 255, 255), width=W)
    d.line([(cx, cy + 3), (cx, cy + 9)], fill=(255, 255, 255, 255), width=W)


def pickaxe(d, cx=C, cy=C):
    """十字镐（固守 / 工事）。"""
    d.line([(cx - 5, cy + 7), (cx + 3, cy - 5)], fill=(255, 255, 255, 255), width=W)
    d.arc([cx - 3, cy - 9, cx + 9, cy + 3], 100, 200,
          fill=(255, 255, 255, 255), width=W)


def gear(d, cx=C, cy=C):
    """齿轮（稀有度/机制通用）。"""
    d.ellipse([cx - 4.5, cy - 4.5, cx + 4.5, cy + 4.5],
              outline=(255, 255, 255, 255), width=W)
    d.ellipse([cx - 1.4, cy - 1.4, cx + 1.4, cy + 1.4],
              fill=(255, 255, 255, 255))


def spark(d, cx=C, cy=C):
    """技能星光（单位主动技能可用时亮起）。四角星 + 中心点。"""
    pts = [(cx, cy - 7), (cx + 2.2, cy - 2.2), (cx + 7, cy),
           (cx + 2.2, cy + 2.2), (cx, cy + 7), (cx - 2.2, cy + 2.2),
           (cx - 7, cy), (cx - 2.2, cy - 2.2)]
    d.polygon(pts, fill=(255, 255, 255, 225), outline=(255, 255, 255, 255))


# 词条 id -> 画法
KW = {
    'blitz': lambda d: bolt(d),
    'guard': lambda d: shield(d),
    'smokescreen': lambda d: smoke(d),
    'fury': lambda d: bolt(d, r=6),
    'ambush': lambda d: ambush(d),
    'heavy_armor': lambda d: armor(d, layers=2),
    'shock': lambda d: bolt(d, cx=C - 1),
    'bond': lambda d: chains(d),
    'alpine': lambda d: mountain(d),
    'pincer': lambda d: pincer(d),
    'intel': lambda d: eye(d),
    'covert': lambda d: eye(d),
    'salvage': lambda d: recycle(d),
    'mobilize': lambda d: arrow_right(d),
    'veteran': lambda d: star(d),
    'overwatch': lambda d: target(d),
    'entrench_kw': lambda d: pickaxe(d),
    'pierce_smoke': lambda d: pierce_smoke(d),
    # 第三十九轮 · 12 条新词条
    'trample': lambda d: arrow_right(d),
    'undying': lambda d: star(d, r=5),
    'zeal': lambda d: flame(d),
    'regen': lambda d: plus(d),
    'sunder': lambda d: pickaxe(d),
    'ballad': lambda d: spark(d),
    'contract': lambda d: chains(d),
    'static': lambda d: bolt(d, cx=C + 1),
    'erudition': lambda d: eye(d),
    'condemn': lambda d: target(d),
    'bloodlust': lambda d: flame(d, cx=C - 1),
    'frostbite': lambda d: snow(d),
    # 第四十一轮 · 12 条新词条
    'thorns': lambda d: pickaxe(d, cx=C - 1),
    'lifesteal': lambda d: drop(d),
    'last_word': lambda d: star(d, r=6),
    'sniper': lambda d: target(d),
    'berserk': lambda d: flame(d),
    'tailwind': lambda d: arrow_right(d),
    'bounty': lambda d: gear(d),
    'iai': lambda d: spark(d),
    'growth': lambda d: plus(d),
    'detain': lambda d: chains(d),
    'relentless': lambda d: flame(d, cx=C - 1),
    'winter_veil': lambda d: snow(d),
}

# 状态 / buff id -> 画法
ST = {
    'burn': lambda d: flame(d),
    'shock': lambda d: bolt(d),
    'immobilized': lambda d: snow(d),
    'defense_down': lambda d: arrow_down(d),
    'suppressed': lambda d: arrow_down(d),
    'shield': lambda d: shield(d),
    'attach': lambda d: drop(d),
    'heal': lambda d: plus(d),
    'death': lambda d: star(d, r=5),
    'skill': lambda d: spark(d),
    'rally': lambda d: arrow_right(d),
    'sealed': lambda d: chains(d),
}


def main():
    for name, fn in KW.items():
        im, d = new()
        fn(d)
        save(im, KW_DIR, name)
    for name, fn in ST.items():
        im, d = new()
        fn(d)
        save(im, ST_DIR, name)
    print('词条图标 %d 张 -> %s' % (len(KW), KW_DIR))
    print('状态图标 %d 张 -> %s' % (len(ST), ST_DIR))


if __name__ == '__main__':
    main()
