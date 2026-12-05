# -*- coding: utf-8 -*-
"""把七圣召唤立绘合成进 KARDS 官方卡框，生成「KARDS 风格成品卡面」。

为什么要合成而不是直接画：
  用户要求「用模板和七圣召唤卡面融合」。KARDS 的卡框（Cards_mold）本身就是
  透明挖好窗口的 PNG —— 卡图窗、名称条、费用角、左下攻、右下防。
  把立绘塞进卡图窗，再用同样的字体把数值画进对应的窗口，就是 KARDS 的样子，
  而且换卡框（普通 / 金卡 / 指令 / 总部）不用改代码。

素材来源（demo 不商用，用户已确认）：
  卡框  diytool.kardsdecker.com/diy-assets/vanilla/*/Cards_mold/*.png
  立绘  wiki.biligame.com/ys  七圣召唤卡牌原图 420x720

输出：
  assets/cards_full/<card_id>.webp   手牌 / 详情 / 牌堆用的成品卡面（400x562）
  assets/cards/<card_id>.png         战场单位用的横条画带（368x300，另有脚本维护）

用法：
  python tools/gen_card_art.py            # 只补缺失
  python tools/gen_card_art.py --all      # 全部重做
"""
import io
import json
import os
import sys
import time
import urllib.parse
import urllib.request

from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CARDS = os.path.join(ROOT, 'data', 'tables', 'cards.json')
OUT_FULL = os.path.join(ROOT, 'assets', 'cards_full')
MOLD = os.path.join(ROOT, 'assets', 'ui', 'mold')
BAND = os.path.join(ROOT, 'assets', 'cards')
CACHE = os.environ.get('TEMP', '/tmp')
if not os.path.isdir(CACHE):
    CACHE = '/tmp'
ART_CACHE = os.path.join(CACHE, 'whk_art_cache')

W, H = 400, 600            # 成品卡面尺寸：2:3，与 card_view 的 200x300 同比例。
# 卡框原始是 1000x1404（0.712），这里横向 0.4 倍、纵向 0.427 倍，
# 相当于纵向多拉 6.8% —— 纹理卡框看不出来，但换来了「铺满不裁」。
SX, SY = W / 1000.0, H / 1404.0
UA = {'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)',
      'Referer': 'https://wiki.biligame.com/ys/'}
API = 'https://wiki.biligame.com/ys/api.php?'
KINDS = ['角色牌', '事件牌', '支援牌', '装备牌', '行动牌']

FONT_CN = None
for cand in ['C:/Windows/Fonts/msyhbd.ttc', 'C:/Windows/Fonts/msyh.ttc',
             'C:/Windows/Fonts/simhei.ttf']:
    if os.path.exists(cand):
        FONT_CN = cand
        break

# ---- 卡框里的窗口（按 1000x1404 量出来的，乘 0.4 得到成品坐标）
MOLDS = {
    'unit': ('mold_unit.png', {'text': (56, 1062, 944, 1352),
                               'art': (25, 199, 975, 949),
                               'cost': (25, 27, 195, 182),
                               'name': (200, 30, 972, 180),
                               'atk': (25, 952, 176, 1046),
                               'def': (823, 952, 974, 1046),
                               'slots': [(341, 946, 415, 1046), (584, 946, 658, 1046)]}),
    'order': ('mold_order.png', {'text': (56, 1000, 944, 1352),
                                 'art': (26, 210, 975, 948),
                                 'cost': (198, 30, 440, 205),
                                 'name': (443, 30, 972, 205),
                                 'atk': (26, 950, 447, 1040),
                                 'def': (554, 950, 974, 1040)}),
    'hq': ('mold_hq.png', {'text': (56, 1010, 944, 1352),
                           'art': (23, 60, 976, 700),
                           'cost': (0, 0, 0, 0),
                           'name': (23, 60, 976, 700),
                           'atk': (0, 0, 0, 0),
                           'def': (23, 900, 976, 1000)}),
}


def scale_box(b):
    return (int(round(b[0] * SX)), int(round(b[1] * SY)),
            int(round(b[2] * SX)), int(round(b[3] * SY)))


def api(params):
    url = API + urllib.parse.urlencode(params)
    for _ in range(3):
        try:
            raw = urllib.request.urlopen(
                urllib.request.Request(url, headers=UA), timeout=30).read()
            return json.loads(raw.decode('utf-8', 'ignore'))
        except Exception:
            time.sleep(0.8)
    return {}


def portrait_of(name):
    """按名字取七圣卡面原图；缓存到本地，第二次不再联网。"""
    os.makedirs(ART_CACHE, exist_ok=True)
    safe = urllib.parse.quote(name, safe='')
    hit = os.path.join(ART_CACHE, safe + '.png')
    if os.path.exists(hit) and os.path.getsize(hit) > 4000:
        return Image.open(hit).convert('RGB')
    for kind in KINDS:
        d = api({'action': 'query', 'format': 'json',
                 'titles': 'File:卡牌-%s-%s.png' % (kind, name),
                 'prop': 'imageinfo', 'iiprop': 'url'})
        pages = d.get('query', {}).get('pages', {})
        for _pid, pg in pages.items():
            for ii in pg.get('imageinfo', []):
                u = ii.get('url')
                if not u:
                    continue
                try:
                    b = urllib.request.urlopen(
                        urllib.request.Request(u, headers=UA), timeout=40).read()
                    if len(b) < 4000:
                        continue
                    open(hit, 'wb').write(b)
                    return Image.open(io.BytesIO(b)).convert('RGB')
                except Exception:
                    continue
    return None


def crop_upper(im, ratio):
    """立绘 → 目标长宽比。竖图优先保头：从顶部往下裁，不居中裁。

    用户原话：「你的七圣召唤卡图截取的是中间部分，把角色头都截没了，
              你要么截取整张完整卡面，要么就截取上半身」
    所以这里**锚定顶部**，把头部和上半身保下来。
    """
    w, h = im.size
    want_h = int(round(w / ratio))
    if want_h <= h:
        top = int(h * 0.02)
        if top + want_h > h:
            top = h - want_h
        return im.crop((0, top, w, top + want_h))
    want_w = int(round(h * ratio))
    left = (w - want_w) // 2
    return im.crop((left, 0, left + want_w, h))


def font(size):
    if FONT_CN is None:
        return ImageFont.load_default()
    try:
        return ImageFont.truetype(FONT_CN, size)
    except Exception:
        return ImageFont.load_default()


def draw_center(d, box, text, size, fill, stroke=None, stroke_w=2):
    x0, y0, x1, y1 = box
    f = font(size)
    tw = d.textlength(text, font=f)
    bb = f.getbbox(text)
    th = bb[3] - bb[1]
    x = x0 + ((x1 - x0) - tw) * 0.5
    y = y0 + ((y1 - y0) - th) * 0.5 - bb[1]
    if stroke:
        d.text((x, y), text, font=f, fill=fill, stroke_width=stroke_w, stroke_fill=stroke)
    else:
        d.text((x, y), text, font=f, fill=fill)


def compose(card, art):
    kind = 'order' if str(card.get('type')) == 'order' else 'unit'
    if str(card.get('type')) == 'hq':
        kind = 'hq'
    mold_file, wins = MOLDS[kind]
    mold = Image.open(os.path.join(MOLD, mold_file)).convert('RGBA')
    mold = mold.resize((W, H), Image.LANCZOS)

    # 卡框是「挖好窗口的透明蒙版」，窗口底下垫什么颜色就是什么颜色。
    # 垫纯黑会让底部两个属性槽（KARDS 放词条图标的位置）看着像破洞，
    # 所以垫一层深棕皮革色，接近 KARDS 卡框自身的暗部。
    base = Image.new('RGBA', (W, H), (29, 25, 21, 255))
    ab = scale_box(wins['art'])
    aw, ah = ab[2] - ab[0], ab[3] - ab[1]
    if art is not None:
        pic = crop_upper(art, aw / float(ah)).resize((aw, ah), Image.LANCZOS)
    else:
        # 没立绘就画一块深色底 + 名字首字，别留黑洞
        pic = Image.new('RGB', (aw, ah), (34, 30, 26))
        d0 = ImageDraw.Draw(pic)
        draw_center(d0, (0, 0, aw, ah), str(card.get('name', '?'))[:1], 54,
                    (120, 108, 92))
    base.paste(pic, (ab[0], ab[1]))
    # 卡图下沿压一层深色渐变，让卡框压上来时过渡自然（KARDS 也这么做）
    grad = Image.new('L', (1, ah), 0)
    for i in range(ah):
        v = int(110 * max(0.0, (i / float(ah) - 0.72) / 0.28))
        grad.putpixel((0, i), min(255, v))
    shade = Image.new('RGBA', (aw, ah), (0, 0, 0, 0))
    shade.putalpha(grad.resize((aw, ah)))
    base.alpha_composite(shade, (ab[0], ab[1]))

    base.alpha_composite(mold, (0, 0))
    d = ImageDraw.Draw(base)

    # ---- 名称：卡框顶部那条深色横栏
    nb = scale_box(wins['name'])
    nm = str(card.get('name', ''))
    fs = 22 if len(nm) <= 6 else (19 if len(nm) <= 8 else 16)
    draw_center(d, nb, nm, fs, (236, 228, 210), (0, 0, 0), 3)

    # ---- 费用：左上角那块正方形
    cb = scale_box(wins['cost'])
    if cb[2] > cb[0]:
        draw_center(d, cb, str(int(card.get('cost', 0))), 30,
                    (255, 240, 200), (0, 0, 0), 3)

    # ---- 规则文字：卡框下半部那块米色区域就是 KARDS 写效果的地方
    tb = scale_box(wins.get('text', (0, 0, 0, 0)))
    desc = str(card.get('desc', '')).strip()
    if tb[2] > tb[0] and desc:
        kw = '、'.join(_kw_names(card.get('keywords', [])))
        lines = []
        if kw:
            lines.append('【%s】' % kw)
        lines.extend(_wrap(d, desc, font(13), tb[2] - tb[0]))
        y = tb[1]
        f13 = font(13)
        for ln in lines:
            if y + 18 > tb[3]:
                break
            d.text((tb[0], y), ln, font=f13, fill=(46, 38, 28))
            y += 18

    # ---- 词条图标：填进卡框底部那两个凹陷（KARDS 就是在这儿放属性图标）
    # 没词条时也不能留黑洞：垫一块和卡框暗部同色的皮革底，看着才像「空的槽」。
    kws2 = [str(k) for k in card.get('keywords', [])]
    for i, slot in enumerate(wins.get('slots', [])[:2]):
        sb = scale_box(slot)
        iw, ih = sb[2] - sb[0], sb[3] - sb[1]
        if iw <= 2 or ih <= 2:
            continue
        patch = Image.new('RGBA', (iw, ih), SLOT_FILL)
        if i < len(kws2):
            icon = _kw_png(kws2[i])
            if icon is not None:
                patch.alpha_composite(icon.resize((iw, ih), Image.LANCZOS), (0, 0))
        base.alpha_composite(patch, (sb[0], sb[1]))

    # ---- 攻 / 防
    if kind == 'unit':
        atb = scale_box(wins['atk'])
        dfb = scale_box(wins['def'])
        draw_center(d, atb, str(int(card.get('attack', 0))), 30,
                    (255, 226, 214), (0, 0, 0), 3)
        draw_center(d, dfb, str(int(card.get('defense', 0))), 30,
                    (216, 245, 216), (0, 0, 0), 3)

    return base.convert('RGB')


def _wrap(d, text, f, max_w):
    """按像素宽度折行（中文没有空格，必须按字累加）。"""
    out = []
    cur = ''
    for ch in str(text):
        if ch == '\n':
            out.append(cur)
            cur = ''
            continue
        if d.textlength(cur + ch, font=f) > max_w and cur:
            out.append(cur)
            cur = ch
        else:
            cur += ch
    if cur:
        out.append(cur)
    return out


KW_CN = {
    'blitz': '闪击', 'guard': '护卫', 'smokescreen': '烟幕', 'fury': '狂怒',
    'ambush': '伏击', 'heavy_armor': '重甲', 'shock': '震慑', 'bond': '羁绊',
    'alpine': '山地', 'pincer': '钳击', 'intel': '情报', 'covert': '隐蔽',
    'salvage': '回收', 'mobilize': '动员', 'veteran': '老兵',
    'overwatch': '警戒', 'entrench_kw': '固守',
}


def _kw_names(kws):
    out = []
    for k in kws:
        base = str(k).split(':')[0]
        nm = KW_CN.get(base, base)
        parts = str(k).split(':')
        if len(parts) > 1:
            nm += ' ' + parts[1]
        out.append(nm)
    return out


KW_DIR = os.path.join(ROOT, 'assets', 'ui', 'kw')


## 空词条槽的底色：卡框暗部那块皮革棕，比纯黑自然得多
SLOT_FILL = (62, 54, 44, 235)


def _kw_png(kw_id):
    """取词条图标（PIL 画的白色线稿），按重甲档位剥后缀再找。"""
    base = str(kw_id).split(':')[0]
    p = os.path.join(KW_DIR, base + '.png')
    if not os.path.exists(p):
        return None
    im = Image.open(p).convert('RGBA')
    return im.resize((96, 96), Image.LANCZOS)


def main():
    only_missing = '--all' not in sys.argv
    os.makedirs(OUT_FULL, exist_ok=True)
    with io.open(CARDS, encoding='utf-8-sig') as f:
        cards = json.load(f)['cards']
    todo = []
    for c in cards:
        p = os.path.join(OUT_FULL, str(c['id']) + '.webp')
        if only_missing and os.path.exists(p):
            continue
        todo.append(c)
    print('待合成 %d 张' % len(todo))
    ok = 0
    fail = 0
    for i, c in enumerate(todo):
        art = None
        if str(c.get('url', '')).startswith('https://wiki.biligame.com'):
            art = portrait_of(str(c.get('name', '')))
        elif os.path.exists(os.path.join(BAND, str(c['id']) + '.png')):
            art = Image.open(os.path.join(BAND, str(c['id']) + '.png')).convert('RGB')
        try:
            img = compose(c, art)
            img.save(os.path.join(OUT_FULL, str(c['id']) + '.webp'), 'WEBP',
                     quality=84, method=4)
            ok += 1
        except Exception as e:
            fail += 1
            print('  [FAIL] %s %s: %s' % (c.get('id'), c.get('name'), e))
        if i % 20 == 0:
            print('  %d/%d ok=%d fail=%d' % (i, len(todo), ok, fail), flush=True)
    print('完成 %d 张，失败 %d 张' % (ok, fail))


if __name__ == '__main__':
    main()
