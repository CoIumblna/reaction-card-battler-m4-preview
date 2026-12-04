# -*- coding: utf-8 -*-
"""按「卡名 → 七圣召唤 wiki 卡面」重新抓一遍卡图，写到 **该卡自己的 id** 上。

为什么重写：上一版是靠「遍历顺序」跟生成器对齐的，一旦生成器的角色顺序变了，
图就整体错位（安柏的卡面被贴到了柯莱身上之类）。这里改成**按名字查图**，
id 与图之间不再依赖任何顺序假设。

用法：python tools/fetch_art_by_name.py [--only-missing]
输出：assets/cards/<card_id>.png（368x300 横向画带，构图上偏，保证头在画面里）
"""
import io
import json
import os
import socket
import sys
import time
import urllib.parse
import urllib.request

from PIL import Image

socket.setdefaulttimeout(40)
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CARDS = os.path.join(ROOT, 'data', 'tables', 'cards.json')
OUT = os.path.join(ROOT, 'assets', 'cards')
UA = {'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/120.0',
      'Referer': 'https://wiki.biligame.com/ys/'}
API = 'https://wiki.biligame.com/ys/api.php?'

# 卡面上可能是「角色牌 / 事件牌 / 支援牌 / 装备牌」四种之一；
# 七圣里事件牌与支援牌早期都叫「行动牌」，所以每个都试一遍。
KINDS = ['角色牌', '事件牌', '支援牌', '装备牌', '行动牌']

RATIO = 184.0 / 150.0      # 与旧画框一致，UI 里再裁也不会二次切头
OUT_W = 368
TOP_BIAS = 0.03


def api(params):
    url = API + urllib.parse.urlencode(params)
    for _ in range(3):
        try:
            raw = urllib.request.urlopen(urllib.request.Request(url, headers=UA)).read()
            return json.loads(raw.decode('utf-8', 'ignore'))
        except Exception:
            time.sleep(1.2)
    return {}


def image_url(name):
    """按名字找卡面原图 URL（420x720 那张）。"""
    for kind in KINDS:
        for cand in (name, name.replace('·', '')):
            d = api({'action': 'query', 'format': 'json',
                     'titles': 'File:卡牌-%s-%s.png' % (kind, cand),
                     'prop': 'imageinfo', 'iiprop': 'url'})
            pages = d.get('query', {}).get('pages', {})
            for _pid, pg in pages.items():
                for ii in pg.get('imageinfo', []):
                    u = ii.get('url')
                    if u:
                        return u
    return None


def crop_band(im):
    """整张立绘 → 横向画带。上偏一点，保证脸在画面里。"""
    w, h = im.size
    band_h = int(round(w / RATIO))
    if band_h >= h:
        band_w = int(round(h * RATIO))
        x = (w - band_w) // 2
        im = im.crop((x, 0, x + band_w, h))
    else:
        y = min(int(round(h * TOP_BIAS)), h - band_h)
        im = im.crop((0, y, w, y + band_h))
    out_h = int(round(OUT_W / RATIO))
    return im.resize((OUT_W, out_h), Image.LANCZOS)


def main():
    only_missing = '--only-missing' in sys.argv
    with io.open(CARDS, encoding='utf-8') as f:
        cards = json.load(f)['cards']
    todo = []
    for c in cards:
        name = str(c.get('name', '')).strip()
        if not name:
            continue
        # 自创卡没有七圣出处，保留现有图
        if not str(c.get('url', '')).startswith('https://wiki.biligame.com'):
            continue
        if only_missing and os.path.exists(os.path.join(OUT, c['id'] + '.png')):
            continue
        todo.append(c)
    print('待抓 %d 张' % len(todo))
    ok = 0
    fail = []
    for i, c in enumerate(todo):
        url = image_url(str(c['name']))
        if not url:
            fail.append((c['id'], c['name'], 'no-url'))
            continue
        got = False
        for _ in range(3):
            try:
                b = urllib.request.urlopen(
                    urllib.request.Request(url, headers=UA)).read()
                if len(b) < 2000:
                    continue
                crop_band(Image.open(io.BytesIO(b)).convert('RGB')).save(
                    os.path.join(OUT, c['id'] + '.png'), 'PNG', optimize=True)
                got = True
                break
            except Exception:
                time.sleep(0.8)
        if got:
            ok += 1
        else:
            fail.append((c['id'], c['name'], 'dl-fail'))
        if i % 20 == 0:
            print('  %d/%d ok=%d fail=%d' % (i, len(todo), ok, len(fail)), flush=True)
    print('完成 %d 张，失败 %d 张' % (ok, len(fail)))
    for f in fail[:30]:
        print('  FAIL', f)


if __name__ == '__main__':
    main()
