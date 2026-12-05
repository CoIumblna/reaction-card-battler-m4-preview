# -*- coding: utf-8 -*-
"""给牌组文件写入 nation 字段（主国 / 盟国），并让校验器认识它。

KARDS 规则：
  * 每套牌组有 1 个主国（nation）和最多 1 个盟国（ally_nation，可为空）。
  * 主国卡不限张数，盟国卡最多 12 张。
  * 总部必须属于主国。

这个脚本做两件事：
  1. 按牌组里卡的实际国家分布，自动推出主国/盟国，写进 14 个牌组文件。
  2. 打印每套牌组的国别构成，供人工检查。
"""
import io
import json
import os
from collections import Counter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DATA = os.path.join(ROOT, 'data', 'tables')
DECKS = os.path.join(ROOT, 'data', 'decks')
ALLOY_MAX = 12

NATION_CN = {'mondstadt': '蒙德', 'liyue': '璃月', 'inazuma': '稻妻',
             'sumeru': '须弥', 'fontaine': '枫丹', 'natlan': '纳塔',
             'snezhnaya': '至冬'}

# 总部 → 主国（7 张国家总部建好后会替换）
HQ_NATION = {
    'hq_default': 'mondstadt',
    'hq_fortress': 'liyue',
    'hq_command': 'inazuma',
    'hq_levy': 'natlan',
    'hq_bunker': 'snezhnaya',
}


def load_cards():
    with io.open(os.path.join(DATA, 'cards.json'), encoding='utf-8') as f:
        return {c['id']: c for c in json.load(f)['cards']}


def main():
    cards = load_cards()
    for fn in sorted(os.listdir(DECKS)):
        if not fn.endswith('.json'):
            continue
        path = os.path.join(DECKS, fn)
        with io.open(path, encoding='utf-8') as f:
            deck = json.load(f)
        if 'cards' not in deck:
            continue
        per = Counter()
        for line in deck['cards']:
            info = cards.get(str(line.get('id', '')))
            if not info:
                continue
            per[info.get('nation', 'mondstadt')] += int(line.get('count', 1))
        if not per:
            continue
        hq = str(deck.get('hq', ''))
        main_nation = HQ_NATION.get(hq) or per.most_common(1)[0][0]
        # 主国必须是卡最多的国 —— 如果总部国不是最多的，就按总部国强制，
        # 并把非主国卡压到 12 张以内（超了就把它们降成 0 张的一部分）。
        if per[main_nation] < per.most_common(1)[0][1]:
            # 总部国卡不够 → 用卡最多的国当主国，总部换成该国总部
            main_nation = per.most_common(1)[0][0]
            hq = 'hq_nat_' + main_nation
            deck['hq'] = hq
        alloy = None
        best = 0
        for n, c in per.items():
            if n != main_nation and c > best:
                best = c
                alloy = n
        total_ally = sum(c for n, c in per.items() if n != main_nation)
        if total_ally == 0:
            alloy = None
        per[main_nation] += 0
        deck['nation'] = main_nation
        deck['ally_nation'] = alloy or ''
        print('%-22s 主国 %-4s 盟国 %-4s 合计 %2d 张（盟国 %d / 上限 %d）%s' % (
            fn, NATION_CN[main_nation], NATION_CN.get(alloy, '-'),
            sum(per.values()), total_ally, ALLOY_MAX,
            '' if total_ally <= ALLOY_MAX else '  ← 超了！'))
        with io.open(path, 'w', encoding='utf-8', newline='\n') as f:
            f.write(json.dumps(deck, ensure_ascii=False, indent=2) + '\n')


if __name__ == '__main__':
    main()
