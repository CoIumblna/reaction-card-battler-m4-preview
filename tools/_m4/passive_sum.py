# -*- coding: utf-8 -*-
"""只读核对：被动类特效「叠加后的实际值」vs 卡面 desc 写的数字。

场景：一个单位挂了 2 条 passive reduce_damage（1 + 2），实际减 3，
但卡面写「受到的伤害减 2」—— 这种「两条被动叠起来超了」的错，
desc 单条对比是看不出来的，必须求和。

同理检查 passive stat_mod（攻击力）求和 vs 卡面「攻击力 +N」。
"""
import json
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def load(p):
    with open(os.path.join(ROOT, p), encoding='utf-8') as f:
        return json.load(f)


CARDS = load('data/tables/cards.json')['cards']
E = {e['id']: e for e in load('data/tables/effects.json')['effects']}

NUM = re.compile(r'(\d+)')

rows = []
for c in CARDS:
    ids = list(c.get('abilities') or [])
    if c.get('effect'):
        ids.append(str(c['effect']))
    red = 0
    atk = 0
    red_n = 0
    atk_n = 0
    for eid in ids:
        e = E.get(str(eid))
        if not isinstance(e, dict):
            continue
        if str(e.get('trigger', '')) != 'passive':
            continue
        k = str(e.get('kind', ''))
        v = int(e.get('value', 0))
        if k == 'reduce_damage':
            red += v
            red_n += 1
        elif k == 'stat_mod' and str(e.get('stat', '')) == 'attack':
            atk += v
            atk_n += 1
    desc = str(c.get('desc', ''))
    if red and red_n >= 1:
        m = re.search(r'受到的伤害减\s*(\d+)', desc)
        if m and int(m.group(1)) != red:
            rows.append((c['id'], c['name'], 'reduce_damage 合计 %d（%d 条）' % (red, red_n),
                         'desc 写 %s' % m.group(1), desc))
        if red_n > 1:
            rows.append((c['id'], c['name'], 'reduce_damage 有 %d 条被动叠加' % red_n,
                         'desc 只写一条', desc))
    if atk and atk_n >= 1:
        m = re.search(r'攻击力\s*\+\s*(\d+)', desc)
        if m and int(m.group(1)) != atk:
            rows.append((c['id'], c['name'], '位置:stat_mod 合计 %d（%d 条）' % (atk, atk_n),
                         'desc 写 %s' % m.group(1), desc))

print('## 被动叠加 vs 卡面数字：%d 条' % len(rows))
for r in rows:
    print('  %-10s %-14s %-34s %s\n      desc: %s' % r)
