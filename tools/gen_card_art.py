# -*- coding: utf-8 -*-
"""把七圣召唤立绘合成进 KARDS 官方卡框，生成「KARDS 风格成品卡面」。

为什么是合成：KARDS 的卡框（Cards_mold）是「挖好窗口」的透明 PNG ——
卡图窗、名称条、左上费用、左下攻、中下兵种标、右下防，位置天然正确。
把立绘塞进卡图窗、再用字体把数值画进对应窗口，就是 KARDS 的样子。

几何口径（实测自真卡 1000x1404，见 README「卡框量尺」）：
  cost  (26,28)-(178,180)      名称窗 (196,28)-(976,182)
  art   (26,200)-(974,1050)    攻 (190,952)-(330,1100)
  兵种  (430,960)-(572,1100)   防 (672,960)-(810,1110)
  指令提示牌 (452,908)-(544,998)   总部纹章 (358,710)-(648,1034)
  说明文字区 x 40..960，单位 y0≈1058，指令 y0≈990，总部 y0≈995

素材来源（demo 不商用，用户已确认）：
  卡框 / 兵种 / 稀有度  diytool.kardsdecker.com/diy-assets/vanilla/
  立绘                  wiki.biligame.com/ys  七圣召唤卡牌原图 420x720

输出 assets/cards_full/<card_id>.webp （400x600，2:3，铺满不裁）
用法
  python tools/gen_card_art.py            # 只补缺失
  python tools/gen_card_art.py --all      # 全部重做
"""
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
OUT_FULL_EN = os.path.join(ROOT, 'assets', 'cards_full_en')
EN = False
MOLD = os.path.join(ROOT, 'assets', 'ui', 'mold')
TYPE_DIR = os.path.join(ROOT, 'assets', 'ui', 'type')
RARITY_DIR = os.path.join(ROOT, 'assets', 'ui', 'rarity')
NATION_DIR = os.path.join(ROOT, 'assets', 'ui', 'nation')
BAND = os.path.join(ROOT, 'assets', 'cards')

CACHE = os.environ.get('TEMP', '/tmp')
if not os.path.isdir(CACHE):
    CACHE = '/tmp'
ART_CACHE = os.path.join(CACHE, 'whk_art_cache')

# 成品卡面是 400x600（2:3，和 card_view 的 200x300 同比例，铺满不裁）。
# 卡框原始 1000x1404（0.712），横向 0.4 倍、纵向 0.427 倍 —— 纵向多拉 6.8%，
# 纹理卡框看不出来，换来「铺满不裁」。
W, H = 400, 600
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

# 卡框窗口（1000x1404 口径，实测）。
MOLDS = {
    'unit': ('mold_unit.png', {
        'art': (26, 200, 974, 1050),
        'cost': (26, 28, 178, 180),
        'name': (196, 28, 976, 182),
        'atk': (190, 952, 330, 1100),
        'type': (430, 960, 572, 1100),
        'def': (672, 960, 810, 1110),
        # 【2026-12-10】底边 1372 → 1386：实测卡框米色区在 1000 口径下一直延伸到
        # y≈1394（unit/order 1394、hq 1402，见 mold 逐列采样），原来的 1372 白丢 22px，
        # 直接导致带「词条」的单位牌正文第 3 行被裁掉。1386 仍留 8px 安全边。
        'text': (40, 1108, 960, 1386),
        'title_center': 1,
    }),
    'order': ('mold_order.png', {
        'art': (26, 30, 974, 978),
        'cost': (26, 28, 178, 180),
        'mark': (452, 908, 544, 998),
        'text': (40, 990, 960, 1386),
        'title_center': 1,
    }),
    'hq': ('mold_hq.png', {
        'art': (24, 32, 976, 982),
        'crest': (358, 710, 648, 1034),
        'text': (40, 995, 960, 1386),
        'title_center': 1,
    }),
}

# 文字与配色，取自真卡（米色底上深灰字）
INK = (52, 46, 38)
INK_SOFT = (74, 66, 54)
BASE_BG = (29, 25, 21)

KW_EN = {
    'blitz': 'Blitz', 'guard': 'Guard', 'smokescreen': 'Smokescreen', 'fury': 'Fury',
    'ambush': 'Ambush', 'heavy_armor': 'Heavy Armor', 'shock': 'Shock', 'bond': 'Bond',
    'alpine': 'Alpine', 'pincer': 'Pincer', 'intel': 'Intel', 'covert': 'Covert',
    'salvage': 'Salvage', 'mobilize': 'Mobilize', 'veteran': 'Veteran',
    'overwatch': 'Overwatch', 'entrench_kw': 'Entrench', 'pierce_smoke': 'Smoke Pierce',
    'trample': 'Trample', 'undying': 'Undying', 'zeal': 'Zeal', 'regen': 'Regen',
    'sunder': 'Sunder', 'ballad': 'Ballad', 'contract': 'Contract', 'static': 'Static',
    'erudition': 'Erudition', 'condemn': 'Condemn', 'bloodlust': 'Bloodlust',
    'frostbite': 'Frostbite',
'thorns': 'Thorns', 'lifesteal': 'Lifesteal', 'last_word': 'Last Word', 'sniper': 'Sniper',
'berserk': 'Berserk', 'tailwind': 'Tailwind', 'bounty': 'Bounty', 'iai': 'Iai',
'growth': 'Growth', 'detain': 'Detain', 'relentless': 'Relentless', 'winter_veil': 'Winter Veil',
}

KW_CN = {
    'blitz': '闪击', 'guard': '护卫', 'smokescreen': '烟幕', 'fury': '狂怒',
    'ambush': '伏击', 'heavy_armor': '重甲', 'shock': '震慑', 'bond': '羁绊',
    'alpine': '山地', 'pincer': '钳击', 'intel': '情报', 'covert': '隐蔽',
    'salvage': '回收', 'mobilize': '动员', 'veteran': '老兵',
    'overwatch': '警戒', 'entrench_kw': '固守', 'pierce_smoke': '穿烟',
    'trample': '踏碎', 'undying': '不屈', 'zeal': '狂热', 'regen': '再生',
    'sunder': '穿甲', 'ballad': '诗篇', 'contract': '契约', 'static': '静电',
    'erudition': '博识', 'condemn': '定罪', 'bloodlust': '嗜战', 'frostbite': '霜噬',
'thorns': '荆棘', 'lifesteal': '汲血', 'last_word': '遗言', 'sniper': '狙击',
'berserk': '狂血', 'tailwind': '顺风', 'bounty': '悬赏', 'iai': '居合',
'growth': '生长', 'detain': '关押', 'relentless': '战魂', 'winter_veil': '冬幕',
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


def portrait_of(name, cid=''):
    """按名字取七圣卡面原图；取不到时回落本地横条立绘 assets/cards/<id>.png。"""
    os.makedirs(ART_CACHE, exist_ok=True)
    safe = urllib.parse.quote(name, safe='')
    hit = os.path.join(ART_CACHE, safe + '.png')
    if os.path.exists(hit) and os.path.getsize(hit) > 4000:
        try:
            return Image.open(hit).convert('RGB')
        except Exception:
            pass
    for kind in KINDS:
        d = api({'action': 'query', 'format': 'json',
                 'titles': 'File:卡牌-%s-%s.png' % (kind, name),
                 'prop': 'imageinfo', 'iiprop': 'url'})
        pages = d.get('query', {}).get('pages', {})
        for _, pg in pages.items():
            info = pg.get('imageinfo')
            if not info:
                continue
            url = info[0].get('url')
            if not url:
                continue
            try:
                raw = urllib.request.urlopen(
                    urllib.request.Request(url, headers=UA), timeout=40).read()
            except Exception:
                continue
            if len(raw) < 4000:
                continue
            with open(hit, 'wb') as f:
                f.write(raw)
            return Image.open(hit).convert('RGB')
    # 自创卡（守卫 / 火法师 / 各类指令）在 wiki 上没有条目，用本地横条立绘
    band = os.path.join(BAND, str(cid) + '.png')
    if cid and os.path.exists(band):
        try:
            return Image.open(band).convert('RGB')
        except Exception:
            pass
    return None


def crop_upper(im, ratio):
    """裁「上半身」，严格锚定图片顶部 —— 角色头部必须完整保留。

    历史 bug（用户原话）：「你的七圣召唤卡图截取的是中间部分，把角色头都截没了，
    你要要么截取整张完整卡面，要么就截取上半身」。
    七圣召唤卡面原图 420x720，人物头部在上部，有的角色（如迪卢克）额头/头发
    几乎贴到 y=0。此前实现虽已改成锚顶，但仍从 h*0.02（14px）开始裁，
    对贴顶角色会削掉头发/额头 —— 属于旧 bug 回归。
    这里把 top 固定为 0：宁可多留一点头顶空白，也绝不切头。

    策略：
      · 竖图（want_h <= h）：从 y=0 往下裁 want_h 高，即完整上半身；
      · 横图（want_h > h）：按高度适配、左右居中，整张高度都保留，头不会丢。
    """
    w, h = im.size
    want_h = int(round(w / float(ratio)))
    if want_h <= h:
        # 关键：top 必须是 0。不能用 h*0.02 之类的偏移，
        # 否则贴着顶边的角色头部会被削掉（用户报的就是这个 bug）。
        return im.crop((0, 0, w, want_h))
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


def _wrap(d, text, f, max_w):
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


EFFECT_NAMES = {}


def _load_effect_names():
    """读 effects.json 的 id -> 中文技能名，卡面只显示名字。"""
    path = os.path.join(ROOT, 'data', 'tables', 'effects.json')
    if not os.path.exists(path):
        return
    try:
        with open(path, encoding='utf-8') as f:
            data = json.load(f)
        for e in data.get('effects', []):
            eid = str(e.get('id', ''))
            nm = str(e.get('name', ''))
            if EN and str(e.get('name_en', '')).strip():
                nm = str(e.get('name_en', ''))
            if eid and nm:
                EFFECT_NAMES[eid] = nm
    except Exception:
        pass


def _kw_names(kws):
    out = []
    for k in kws:
        base = str(k).split(':')[0]
        nm = (KW_EN if EN else KW_CN).get(base, base)
        parts = str(k).split(':')
        if len(parts) > 1:
            nm += ' ' + parts[1]
        out.append(nm)
    return out


def _icon(kind, cls):
    """兵种标（300x300 RGBA）；指令/总部没有兵种标。"""
    if kind != 'unit':
        return None
    path = os.path.join(TYPE_DIR, '%s.png' % cls)
    if not os.path.exists(path):
        path = os.path.join(TYPE_DIR, 'infantry.png')
    if not os.path.exists(path):
        return None
    return Image.open(path).convert('RGBA')


def _nation_icon(nation):
    """国家徽章（原神七国，64x64 PNG）。KARDS 把阵营标在卡牌右上角。"""
    if not nation:
        return None
    path = os.path.join(NATION_DIR, '%s.png' % nation)
    if not os.path.exists(path):
        return None
    return Image.open(path).convert('RGBA')


def _rarity_icon(rarity):
    path = os.path.join(RARITY_DIR, '%s.png' % rarity)
    if not os.path.exists(path):
        return None
    return Image.open(path).convert('RGBA')


def _paste_fit(base, ic, box, inset=0.06):
    """把图标等比塞进 box（保留边距），居中。"""
    x0, y0, x1, y1 = box
    bw, bh = x1 - x0, y1 - y0
    if bw <= 2 or bh <= 2 or ic is None:
        return
    tw = int(bw * (1.0 - inset * 2))
    th = int(bh * (1.0 - inset * 2))
    if tw <= 1 or th <= 1:
        return
    r = min(tw / float(ic.width), th / float(ic.height))
    nw, nh = max(1, int(ic.width * r)), max(1, int(ic.height * r))
    ic = ic.resize((nw, nh), Image.LANCZOS)
    base.alpha_composite(ic, (x0 + (bw - nw) // 2, y0 + (bh - nh) // 2))


def _card_face_text(card):
    """卡面简介只写「主要内容」：一句核心机制，字号大。

    用户原话（m29082）：「场上卡面不要偷懒用手牌展示卡面的微缩版」
    以及后续「卡面简介只写主要内容（词条，技能简述），点击查看的详细介绍」
    「现在简介偏长、字体偏小」。所以：
      · 只取第一小句（到逗号/句号/分号），不写整段；
      · 硬截断到 16 个汉字以内（400px 宽卡面放大字号后一行放得下）；
      · 韩文式「部署：」「主动：」这些前缀保留（KARDS 规范）。
    完整的技能链 / 背景故事去「点击看大图」的详情侧栏里看。
    """
    desc = str(card.get('desc', '')).strip()
    if not desc:
        return ''
    desc = ' '.join(desc.split())
    # 【2026-12-09 改：不再只留一句】
    # 用户 m34445：「现在手牌上的卡面简介只显示一行，并且简介里的内容与特效不符」。
    # 结论：截到 16 字只剩「部署：造成 2 点伤害，」这种半句，玩家读不到完整机制。
    # 现在**保留最多 3 句**（按 。；切），硬上限 46 字（400px 卡面 24 号字 ≈ 15 字/行 × 3 行），
    # 完整文案仍然在点开的详情侧栏里。
    parts = []
    rest = desc
    for _ in range(3):
        if not rest:
            break
        cut = len(rest)
        for sep in ('。', '；', '，', ',', ';'):
            k = rest.find(sep)
            if 0 < k < cut:
                cut = k + (1 if sep in ('。', '；') else 0)
        parts.append(rest[:cut])
        rest = rest[cut:]
    text = ''.join(parts).strip()
    if len(text) > 46:
        text = text[:45] + '…'
    return text


def _skill_names(card):
    """卡上 abilities 的技能中文名（只取名字，不带效果说明）。"""
    out = []
    for aid in card.get('abilities', []):
        nm = EFFECT_NAMES.get(str(aid))
        if nm and nm not in out:
            out.append(nm)
    return out


def _card_face_text_en(card):
    desc = str(card.get('desc_en', '')).strip()
    if not desc:
        desc = str(card.get('desc', '')).strip()
    if not desc:
        return ''
    desc = ' '.join(desc.split())
    parts = []
    rest = desc
    for _ in range(3):
        if not rest:
            break
        cut = len(rest)
        for sep in ('. ', '! ', '? '):
            k = rest.find(sep)
            if 0 <= k < cut:
                cut = k + 1
        parts.append(rest[:cut].strip() + ' ')
        rest = rest[cut:].strip()
    text = ''.join(parts).strip()
    if len(text) > 150:
        text = text[:148].rstrip() + '\u2026'
    return text


def compose(card, art):
    t = str(card.get('type'))
    # 场地牌（type=field）不是单位，用指令牌卡框（没有攻/御三个数字槽）
    kind = 'hq' if t == 'hq' else ('unit' if t == 'unit' else 'order')
    mold_file, wins = MOLDS[kind]
    mold = Image.open(os.path.join(MOLD, mold_file)).convert('RGBA').resize((W, H), Image.LANCZOS)

    base = Image.new('RGBA', (W, H), BASE_BG + (255,))
    ab = scale_box(wins['art'])
    aw, ah = ab[2] - ab[0], ab[3] - ab[1]

    if art is not None:
        pic = crop_upper(art, aw / float(ah)).resize((aw, ah), Image.LANCZOS)
    else:
        pic = Image.new('RGB', (aw, ah), (34, 30, 26))
        d0 = ImageDraw.Draw(pic)
        draw_center(d0, (0, 0, aw, ah), str(card.get('name', '?'))[:1], 60,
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

    # ---- 名称：单位在顶部深色横栏；指令/总部没有独立名称栏，写在米色区顶部
    nm = str(card.get('name_en', '')).strip() if EN else ''
    if not nm:
        nm = str(card.get('name', ''))
    nb = wins.get('name')
    fs = 22 if len(nm) <= 6 else (19 if len(nm) <= 8 else 16)
    if nb:
        nb = scale_box(nb)
        if EN:
            _mw = nb[2] - nb[0] - 10
            while fs > 9 and d.textlength(nm, font=font(fs)) > _mw:
                fs -= 1
        draw_center(d, nb, nm, fs, (236, 228, 210), (0, 0, 0), 3)

    # ---- 费用：左上角
    cb = wins.get('cost')
    if cb:
        cb = scale_box(cb)
        draw_center(d, cb, str(int(card.get('cost', 0))), 30,
                    (255, 240, 200), (0, 0, 0), 3)

    # ---- 兵种标：卡框正下方中间那块（KARDS 就是放兵种的地方）
    ty = wins.get('type')
    if ty:
        _paste_fit(base, _icon(kind, str(card.get('unit_class', 'infantry'))),
                   scale_box(ty), inset=0.10)

    # ---- 攻 / 防
    if kind == 'unit':
        draw_center(d, scale_box(wins['atk']), str(int(card.get('attack', 0))), 30,
                    (255, 226, 214), (0, 0, 0), 3)
        draw_center(d, scale_box(wins['def']), str(int(card.get('defense', 0))), 30,
                    (216, 245, 216), (0, 0, 0), 3)

    # ---- 指令卡的感叹号提示牌
    mk = wins.get('mark')
    if mk:
        draw_center(d, scale_box(mk), '!', 26, (232, 224, 206), (0, 0, 0), 2)

    # ---- 说明文字：**只写主要内容**（词条 + 技能名），完整规则去详情里看
    # 用户：「卡牌上的简介只写主要内容（词条，技能简述），点击查看的详细介绍」
    # 字号也放大两档 —— 之前 12px 在 400px 宽的卡上根本看不清。
    tb = scale_box(wins['text'])
    tx0, ty0, tx1, ty1 = tb
    # 【2026-12-10】总部牌：卡框中间那块「总部纹章」盾牌一直压到 y≈1034，
    # 文字窗顶端 995 会钻进盾牌里，卡名「玉京台」被盾牌盖掉一半（旧图就是这个样子）。
    # 总部没有名称条，卡名只能写在米色区，所以把文字窗顶端挪到纹章下方。
    if kind == 'hq' and wins.get('crest'):
        ty0 = max(ty0, scale_box(wins['crest'])[3] + 8)
    maxw = tx1 - tx0
    cury = ty0
    # 【字号】用户反馈「卡面简介字体太小看不清」。
    # 文字窗在 400px 宽的卡上约 113px 高；19/20 号字行高 25/26，能放 4 行，
    # 足够写完「词条 + 一句核心效果」。
    f_title = font(19)
    f_body = font(24)
    LINE_T = 25
    LINE_B = 30

    if not nb and nm:
        nlines = _wrap(d, nm, font(22), maxw)
        for ln in nlines:
            if cury + 28 > ty1:
                break
            tw = d.textlength(ln, font=font(22))
            d.text((tx0 + (maxw - tw) / 2.0, cury), ln, font=font(22), fill=INK)
            cury += 28
        cury += 4

    kws = _kw_names(card.get('keywords', []))
    if kws:
        line = '  '.join(kws)
        for ln in _wrap(d, line, f_title, maxw):
            if cury + LINE_T > ty1:
                break
            tw = d.textlength(ln, font=f_title)
            d.text((tx0 + (maxw - tw) / 2.0, cury), ln, font=f_title, fill=INK_SOFT)
            cury += LINE_T
        cury += 2

    # 【卡面只写核心效果】用户：「卡牌上的简介只写主要内容（词条，技能简述）」
    # 之前写的是「技能：重华叠霜、云开星落」—— 只有名字，玩家看不出这张牌强在哪。
    # 现在写 desc 的第一句（= 真正的机制），2~3 行就完，细节去点开的详情里看。
    body = _card_face_text_en(card) if EN else _card_face_text(card)
    if body:
        # 【2026-12-10】正文自动降档兜底。
        # 旧版是「放不下就 break」，静默丢掉最后一行 —— 81 张带词条的单位牌
        # 正文第 3 行被吃掉（用户看到的「和实际特效不符」有一半是这个）。
        # 现在先试 24 号，放不下依次降到 22/20/18；极端情况宁可贴到窗底也全画出来。
        avail = ty1 - cury
        fs, lb, lines = None, None, None
        for _fs, _lb in ((24, 30), (22, 27), (20, 25), (18, 22)):
            _lines = _wrap(d, body, font(_fs), maxw)
            if len(_lines) * _lb <= avail:
                fs, lb, lines = _fs, _lb, _lines
                break
        if lines is None:
            fs, lb = 18, 22
            lines = _wrap(d, body, font(fs), maxw)
            print('  [WARN] 正文超出文字窗，已按最小字号硬画:', card.get('id'), card.get('name'))
        for ln in lines:
            d.text((tx0, cury), ln, font=font(fs), fill=INK)
            cury += lb

    # ---- 国家徽章：右上角（KARDS 的阵营角标位置）。压在卡图上，带一圈暗底保证可读。
    nb_icon = _nation_icon(str(card.get('nation', '')))
    if nb_icon is not None:
        # 位置：卡图窗的右上角内侧（不是整卡右上角 —— 那里被名称条占着）
        z = int(44 * (W / 400.0))
        badge = nb_icon.resize((z, z), Image.LANCZOS)
        ab2 = scale_box(wins['art'])
        bx = ab2[2] - z - 10
        by = ab2[1] + 10
        # 半透明暗底（圆角），徽章在浅色原画上也看得清
        pad = 5
        disc = Image.new('RGBA', (z + pad * 2, z + pad * 2), (0, 0, 0, 0))
        dd = ImageDraw.Draw(disc)
        dd.ellipse((0, 0, z + pad * 2 - 1, z + pad * 2 - 1), fill=(18, 16, 13, 190))
        base.alpha_composite(disc, (bx - pad, by - pad))
        base.alpha_composite(badge, (bx, by))

    # ---- 稀有度：右下角（KARDS 的角标位置）
    rb = _rarity_icon(str(card.get('rarity', 'standard')))
    if rb is not None:
        z = int(30 * (W / 400.0))
        r = rb.resize((z, z), Image.LANCZOS)
        base.alpha_composite(r, (W - z - 8, H - z - 8))

    return base.convert('RGB')


def main():
    global EN, OUT_FULL
    if '--lang' in sys.argv:
        _i = sys.argv.index('--lang')
        if _i + 1 < len(sys.argv) and sys.argv[_i + 1] == 'en':
            EN = True
            OUT_FULL = OUT_FULL_EN
    _load_effect_names()
    all_flag = '--all' in sys.argv
    with open(CARDS, encoding='utf-8') as f:
        cards = json.load(f).get('cards', [])
    # 【2026-12-10】总部牌不在 cards.json 里，在 hqs.json。
    # card_view.gd 用 FULL_DIR + id + '.webp' 取图，所以 8 张 hq_* 同样需要成品卡面；
    # 以前 main() 只读 cards.json，这 8 张永远停在旧图（12-05），卡面文字与特效脱节。
    # 这里补读 hqs.json，标成 type=hq（compose 会走 mold_hq 卡框）。
    hq_file = os.path.join(ROOT, 'data', 'tables', 'hqs.json')
    if os.path.exists(hq_file):
        with open(hq_file, encoding='utf-8-sig') as f:
            for h in json.load(f).get('hqs', []):
                hh = dict(h)
                hh['type'] = 'hq'
                cards.append(hh)
    os.makedirs(OUT_FULL, exist_ok=True)

    done = skip = fail = 0
    for c in cards:
        cid = str(c.get('id', ''))
        if not cid:
            continue
        out = os.path.join(OUT_FULL, cid + '.webp')
        if os.path.exists(out) and not all_flag:
            skip += 1
            continue
        art = portrait_of(str(c.get('name', '')), cid)
        try:
            im = compose(c, art)
            im.save(out, 'WEBP', quality=88, method=5)
            done += 1
        except Exception as e:
            fail += 1
            print('  [FAIL]', cid, c.get('name'), e)
    print('生成 %d 张、跳过 %d 张、失败 %d 张 -> %s' % (done, skip, fail, OUT_FULL))


if __name__ == '__main__':
    main()
