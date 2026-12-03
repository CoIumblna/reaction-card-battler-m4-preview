# -*- coding: utf-8 -*-
"""补齐缺失卡图：从七圣召唤 wiki 抓卡面，裁成「上半身」比例（不切头）。

用法：python tools/fetch_missing_art.py
输出：assets/cards/<card_id>.png（300x400，上半身构图）
"""
import io
import json
import os
import socket
import time
import urllib.parse
import urllib.request

from PIL import Image

socket.setdefaulttimeout(45)
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CARDS = os.path.join(ROOT, 'data', 'tables', 'cards.json')
OUT = os.path.join(ROOT, 'assets', 'cards')
UA = {'User-Agent': 'Mozilla/5.0 Chrome/120.0',
      'Referer': 'https://wiki.biligame.com/ys/'}
API = 'https://wiki.biligame.com/ys/api.php?'

KIND_OF_SRC = {'七圣召唤·角色牌': '角色牌', '七圣召唤·事件牌': '事件牌',
               '七圣召唤·支援牌': '支援牌', '七圣召唤·装备牌': '装备牌'}
# 事件牌/支援牌在 wiki 里的种类前缀可能是「事件牌」也可能是「行动牌」
KIND_FALLBACK = {'事件牌': ['事件牌', '行动牌'], '支援牌': ['支援牌', '行动牌'],
                 '装备牌': ['装备牌', '行动牌'], '角色牌': ['角色牌']}

TARGET_W, TARGET_H = 300, 400   # 3:4 上半身


def api(params):
    url = API + urllib.parse.urlencode(params)
    for _ in range(3):
        try:
            return json.load(urllib.request.urlopen(
                urllib.request.Request(url, headers=UA)))
        except Exception:
            time.sleep(1.5)
    return {}


def find_url(name, kinds):
    for kind in kinds:
        for cand in (name, name.split('·')[0]):
            d = api({'action': 'query', 'format': 'json',
                     'titles': 'File:卡牌-%s-%s.png' % (kind, cand),
                     'prop': 'imageinfo', 'iiprop': 'url'})
            for _, pg in d.get('query', {}).get('pages', {}).items():
                for ii in pg.get('imageinfo', []):
                    return ii.get('url')
    return None


def crop_upper(im):
    """整张卡面 → 上半身。原图是竖版立绘，取上方 3:4 并把头放在安全区。"""
    w, h = im.size
    want = TARGET_W / TARGET_H        # 0.75
    cur = w / h
    if cur > want:                     # 太宽：先按宽度裁
        nw = int(h * want)
        x = (w - nw) // 2
        im = im.crop((x, 0, x + nw, h))
    else:                              # 太窄：从顶部留一点，保留头
        nh = int(w / want)
        nh = min(nh, h)
        im = im.crop((0, 0, w, nh))
    return im.resize((TARGET_W, TARGET_H), Image.LANCZOS)


def main():
    with io.open(CARDS, encoding='utf-8') as f:
        cards = json.load(f)['cards']
    have = {f[:-4] for f in os.listdir(OUT) if f.endswith('.png')}
    todo = [c for c in cards if c['id'] not in have]
    print('缺图 %d 张' % len(todo))
    done, fail = 0, []
    for i, c in enumerate(todo):
        src = str(c.get('src', ''))
        base_kind = None
        for k, v in KIND_OF_SRC.items():
            if src.startswith(k):
                base_kind = v
                break
        kinds = KIND_FALLBACK.get(base_kind, ['角色牌']) if base_kind else []
        # 没有 src 分类的（基础卡）先按角色牌找，找不到再给张元素底图
        url = find_url(str(c['name']), kinds or ['角色牌', '事件牌', '支援牌'])
        if not url:
            fail.append((c['id'], c['name'], 'no-url'))
            continue
        ok = False
        for _ in range(3):
            try:
                b = urllib.request.urlopen(
                    urllib.request.Request(url, headers=UA)).read()
                if len(b) < 2000:
                    continue
                im = Image.open(io.BytesIO(b)).convert('RGB')
                crop_upper(im).save(os.path.join(OUT, c['id'] + '.png'),
                                    'PNG', optimize=True)
                ok = True
                break
            except Exception:
                time.sleep(1.0)
        if ok:
            done += 1
        else:
            fail.append((c['id'], c['name'], 'dl-fail'))
        if i % 10 == 0:
            print('  %d/%d ok=%d fail=%d' % (i, len(todo), done, len(fail)), flush=True)
    print('完成 %d 张；失败 %d 张' % (done, len(fail)))
    for f in fail[:40]:
        print('  FAIL', f)


if __name__ == '__main__':
    main()
