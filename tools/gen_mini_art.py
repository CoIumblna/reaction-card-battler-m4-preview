# -*- coding: utf-8 -*-
"""生成「战场版」单位卡面（assets/mini/<id>.webp）。

为什么单独一套：KARDS 的手牌卡和场上单位是**两种版式**。
  · 手牌卡：费用徽标 + 名字条 + 卡图 + 兵种 + 攻/防 + 文字区（信息全，给玩家读）
  · 场上单位：**只有卡图 + 底部一行「攻击 / 兵种 / 防御」三个块**。
    没有名字条、没有费用徽标、没有文字区 —— 战场上要一眼扫阵型，不是读卡。

原来 unit_tile 直接把 400x600 的手牌卡缩到 112x152 贴上去，
结果名字、费用、效果文字全糊成一团黑，攻/防数字还被裁掉一半。
这里按 KARDS 的战场比例重新排：接近方形、卡图占 2/3、底部三块。

用法：python tools/gen_mini_art.py [--all]
"""
import io
import json
import os
import sys

from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, 'tools'))
CARDS = os.path.join(ROOT, 'data', 'tables', 'cards.json')
OUT = os.path.join(ROOT, 'assets', 'mini')
TYPE_DIR = os.path.join(ROOT, 'assets', 'ui', 'type')
ART_DIR = os.path.join(ROOT, 'assets', 'cards')
CACHE = os.environ.get('TEMP', '/tmp')
if not os.path.isdir(CACHE):
    CACHE = '/tmp'
ART_CACHE = os.path.join(CACHE, 'whk_art_cache')

# 战场卡：112x152 的格子，出 2 倍图给 Retina
W, H = 224, 304
ART_H = 208          # 卡图区高度
BAR_H = H - ART_H    # 底部三块区
WARD = 3             # 边框粗细

# ---- 底部块布局（**两套**，unit_tile.gd 里的 R_* 常量必须与此同源）
# 普通单位：三块「攻击 / 兵种 / 防御」，各 56 宽。
PAD = 6
GAP = 5
SIDE_W = 56
# 总部：**只有两块**「国家徽记 / 防御」。
# 为什么不用「— 」占位：总部没有攻击力，画一根横线在视觉上就是一根突兀的白条，
# 玩家第一眼会以为是渲染错误（用户就是这么报的）。KARDS 的总部卡本来也
# 不摆攻击力那一格，而是整个左半区放国家/阵营徽记。
HQ_PAD = 6
HQ_GAP = 5
HQ_EMBLEM_W = 104
HQ_DEF_W = 103
# 换算成 0..1 的归一化矩形，给 unit_tile 用（见下面的打印/注释）
HQ_R_EMBLEM = (HQ_PAD, ART_H + 8, HQ_EMBLEM_W, 80)
HQ_R_DEF = (HQ_PAD + HQ_EMBLEM_W + HQ_GAP, ART_H + 8, HQ_DEF_W, 80)

# 与 ui_theme 同步的暗色金属配色（战场卡不跟国家配色走，统一深灰）
EDGE = (22, 19, 16, 255)
EDGE_LIGHT = (96, 84, 66, 255)
BAR_BG = (36, 31, 26, 255)
BLOCK = (16, 14, 12, 255)

FONT_CN = None
for cand in ['C:/Windows/Fonts/msyhbd.ttc', 'C:/Windows/Fonts/msyh.ttc',
             'C:/Windows/Fonts/simhei.ttf']:
    if os.path.exists(cand):
        FONT_CN = cand
        break


def font(size):
    if FONT_CN:
        return __import__('PIL.ImageFont', fromlist=['truetype']).truetype(FONT_CN, size)
    return None


_PORTRAIT = {}


def _art_of(cid, name):
    """取这张卡的立绘原图。

    **不要自己拼文件名**：立绘缓存的键是「卡名」的 URL 编码，不是卡 id，
    而且命中与否还依赖 wiki 上的 5 种文件名格式（卡牌-角色牌-名字.png 等）。
    这套逻辑在 gen_card_art.portrait_of 里已经跑过一遍（172 张卡全都有缓存），
    这里直接复用，避免自己再实现一份、漏掉「自创卡回落本地横条」那条路。
    """
    if name in _PORTRAIT:
        return _PORTRAIT[name]
    im = None
    try:
        import gen_card_art as G
        im = G.portrait_of(name, cid)
    except Exception as e:
        print('  [WARN] portrait_of 失败', cid, name, e)
    _PORTRAIT[name] = im
    return im


def _crop_upper(im, ratio):
    """从原图裁出上半身（兜底路径；正常走的是 gen_card_art.crop_upper）。

    和 gen_card_art.crop_upper 保持一致：必须严格锚定顶部（top=0），
    绝不能从图片中间往下裁，否则会把贴着顶边的角色头部削掉
    （用户报过的 bug：「把角色头都截没了」）。
    """
    w, h = im.size
    if w / float(h) > ratio:
        nw = int(h * ratio)
        x0 = (w - nw) // 2
        box = (x0, 0, x0 + nw, h)
    else:
        nh = int(w / ratio)
        box = (0, 0, w, nh)
    return im.crop(box)


def _type_icon(cls):
    p = os.path.join(TYPE_DIR, '%s.png' % cls)
    if not os.path.exists(p):
        p = os.path.join(TYPE_DIR, 'infantry.png')
    if not os.path.exists(p):
        return None
    return Image.open(p).convert('RGBA')


def _paste_fit(base, ic, box, inset=0.12):
    x0, y0, x1, y1 = box
    bw, bh = x1 - x0, y1 - y0
    if ic is None or bw <= 2 or bh <= 2:
        return
    tw, th = int(bw * (1 - inset * 2)), int(bh * (1 - inset * 2))
    r = min(tw / float(ic.width), th / float(ic.height))
    nw, nh = max(1, int(ic.width * r)), max(1, int(ic.height * r))
    ic = ic.resize((nw, nh), Image.LANCZOS)
    base.alpha_composite(ic, (x0 + (bw - nw) // 2, y0 + (bh - nh) // 2))


def _block(d, box, fill=BLOCK, radius=7):
    d.rounded_rectangle(box, radius=radius, fill=fill,
                        outline=(70, 60, 48, 255), width=2)


def compose(card):
    base = Image.new('RGBA', (W, H), EDGE)
    # ---- 卡图
    pic = _art_of(str(card.get('id', '')), str(card.get('name', '')))
    if pic is not None:
        try:
            import gen_card_art as G
            pic = G.crop_upper(pic, W / float(ART_H))
        except Exception:
            pic = _crop_upper(pic, W / float(ART_H))
        pic = pic.resize((W, ART_H), Image.LANCZOS)
    else:
        pic = Image.new('RGB', (W, ART_H), (34, 30, 26))
    base.paste(pic, (0, 0))

    # 卡图顶部/底部各压一点暗，让边框和三块过渡自然
    shade = Image.new('L', (1, ART_H), 0)
    for i in range(ART_H):
        t = i / float(ART_H)
        v = int(150 * max(0.0, (t - 0.55) / 0.45))
        shade.putpixel((0, i), min(255, v))
    dark = Image.new('RGBA', (W, ART_H), (0, 0, 0, 0))
    dark.putalpha(shade.resize((W, ART_H)))
    base.alpha_composite(dark, (0, 0))

    d = ImageDraw.Draw(base)
    # ---- 底部三块区
    d.rectangle((0, ART_H, W, H), fill=BAR_BG)
    d.line((0, ART_H, W, ART_H), fill=EDGE_LIGHT, width=2)

    is_hq = str(card.get('type')) == 'hq'
    by0 = ART_H + 8
    by1 = H - 8
    bh = by1 - by0

    if is_hq:
        # ---- 总部：两块「国家徽记 / 防御」，没有攻击力那一格
        ex0 = HQ_R_EMBLEM[0]
        ex1 = ex0 + HQ_EMBLEM_W
        dx0 = HQ_R_DEF[0]
        dx1 = dx0 + HQ_DEF_W
        _block(d, (ex0, by0, ex1, by1))
        _block(d, (dx0, by0, dx1, by1))
        # 左块：国家徽记（没有就用「总」字兜底）
        emblem = None
        nat = str(card.get('nation', ''))
        if nat:
            np_ = os.path.join(ROOT, 'assets', 'ui', 'nation', nat + '.png')
            if os.path.exists(np_):
                emblem = Image.open(np_).convert('RGBA')
        if emblem is not None:
            _paste_fit(base, emblem, (ex0, by0, ex1, by1), inset=0.12)
        else:
            f2 = font(int(bh * 0.62))
            if f2:
                d.text((ex0 + (ex1 - ex0) // 2 - 12, by0 + bh // 2 - 18),
                       '总', font=f2, fill=(236, 214, 158, 255))
        # 右块：防御数字（总部唯一的数值）
        f = font(int(bh * 0.72))
        if f:
            txt = str(int(card.get('defense', 0)))
            cx = dx0 + HQ_DEF_W // 2
            bb = d.textbbox((0, 0), txt, font=f)
            tw, th = bb[2] - bb[0], bb[3] - bb[1]
            d.text((cx - tw // 2 - bb[0], by0 + (bh - th) // 2 - bb[1]),
                   txt, font=f, fill=(240, 232, 214, 255))
        # 顶部一条金边：总部是「据点」，和普通单位拉开档次
        d.rectangle((0, 0, W - 1, H - 1), outline=(168, 138, 78, 255), width=WARD + 1)
    else:
        pad = PAD
        gap = GAP
        usable = W - pad * 2 - gap * 2
        side_w = SIDE_W
        mid_w = usable - side_w * 2
        bx0 = pad

        # 攻（左）/ 防（右）：深色圆角块 + 大数字
        _block(d, (bx0, by0, bx0 + side_w, by1))
        _block(d, (bx0 + side_w + gap + mid_w + gap, by0, W - pad, by1))
        f = font(int(bh * 0.72))
        if f:
            for txt, cx in ((str(int(card.get('attack', 0))), bx0 + side_w // 2),
                            (str(int(card.get('defense', 0))),
                             bx0 + side_w + gap + mid_w + gap + side_w // 2)):
                bb = d.textbbox((0, 0), txt, font=f)
                tw, th = bb[2] - bb[0], bb[3] - bb[1]
                d.text((cx - tw // 2 - bb[0], by0 + (bh - th) // 2 - bb[1]),
                       txt, font=f, fill=(240, 232, 214, 255))

        # 兵种图标（中）
        mid_box = (bx0 + side_w + gap, by0, bx0 + side_w + gap + mid_w, by1)
        _block(d, mid_box)
        _paste_fit(base, _type_icon(str(card.get('unit_class', 'infantry'))),
                   mid_box, inset=0.16)

    # 外框：一圈 2px 亮边，让卡在深色桌面上"浮"起来（总部上面已画金边）
    if not is_hq:
        d.rectangle((0, 0, W - 1, H - 1), outline=(120, 104, 78, 255), width=WARD)

    # 轻微内阴影会让整体更厚，但 PIL 里代价高，这里用一条顶部高光代替
    d.line((0, 0, W, 0), fill=(150, 132, 100, 255), width=1)
    return base


def main():
    all_flag = '--all' in sys.argv
    with io.open(CARDS, encoding='utf-8') as fh:
        cards = json.load(fh).get('cards', [])
    # 总部不在 cards.json 里，单独读 hqs.json 并标成 type=hq
    HQ_FILE = os.path.join(ROOT, 'data', 'tables', 'hqs.json')
    if os.path.exists(HQ_FILE):
        with io.open(HQ_FILE, encoding='utf-8-sig') as fh:
            for h in json.load(fh).get('hqs', []):
                hh = dict(h)
                hh['type'] = 'hq'
                hh.setdefault('attack', 0)
                cards = cards + [hh]
    os.makedirs(OUT, exist_ok=True)
    done = skip = fail = 0
    for c in cards:
        if str(c.get('type')) not in ('unit', 'hq'):
            continue
        cid = str(c.get('id', ''))
        if not cid:
            continue
        out = os.path.join(OUT, cid + '.webp')
        if os.path.exists(out) and not all_flag:
            skip += 1
            continue
        try:
            compose(c).save(out, 'WEBP', quality=90, method=5)
            done += 1
        except Exception as e:
            fail += 1
            print('  [FAIL]', cid, c.get('name'), e)
    print('战场卡面：生成 %d、跳过 %d、失败 %d -> %s' % (done, skip, fail, OUT))


if __name__ == '__main__':
    main()
