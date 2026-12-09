# -*- coding: utf-8 -*-
"""只读核对：cards.json 的 desc 与 effects.json 的 desc 是否一致（硬约束「两处都要动」）。

场地卡的 card desc 前面多一段「持续 N 回合：」，视为一致。
其余差异逐条列出，人工复核。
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

DUR = re.compile(r'^持续\s*\d+\s*回合[：:]\s*')
PUNCT = str.maketrans({'，': ',', '。': '.', '；': ';', '：': ':', '（': '(', '）': ')',
                       '、': ',', '“': '"', '”': '"', ' ': '', '\u3000': ''})


def norm(s):
    s = DUR.sub('', str(s)).strip()
    s = s.translate(PUNCT)
    return s.rstrip('.')


bad = []
for c in CARDS:
    ids = list(c.get('abilities') or [])
    if c.get('effect'):
        ids.append(str(c['effect']))
    if not ids:
        continue
    eids = []
    for eid in ids:
        e = E.get(str(eid))
        if isinstance(e, dict):
            eids.append(e)
    if not eids:
        continue
    # 卡片 desc 可能拼接了多条 ability 的 desc，也可能只描述主效果
    card_desc = norm(c.get('desc', ''))
    eff_descs = [norm(e.get('desc', '')) for e in eids]
    if not any(d and (d == card_desc or d in card_desc or card_desc in d)
               for d in eff_descs):
        # 允许「多条特效的 desc 拼起来 == 卡面」的情况
        joined = ''
        for d in eff_descs:
            joined += d
        if joined and (joined == card_desc or joined in card_desc):
            continue
        bad.append((c['id'], c['name'], c['desc'], [e.get('desc', '') for e in eids]))

print('## cards.desc 与 effects.desc 不一致：%d 张' % len(bad))
for b in bad[:80]:
    print('  %-12s %s\n      card: %s\n      eff : %s' % (b[0], b[1], b[2], ' || '.join(b[3])))
