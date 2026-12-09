# -*- coding: utf-8 -*-
"""只读核对：卡面 desc 里的数字 vs effects 里的实际 value（硬约束「逐字一致」）。

做法：把 desc 去掉「持续 N 回合」前缀，按标点切成小句；每个小句按关键词映射到
候选 kind，要求同一小句里的每个「N 点/张/层」都能在某条候选 kind 的 value 里找到。
命中不了的就是「卡面数字与结算不符」的可疑项，人工复核。不写任何文件。
"""
import json
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def load(p):
    with open(os.path.join(ROOT, p), encoding='utf-8') as f:
        return json.load(f)


CARDS = load('data/tables/cards.json')['cards']
EFFECTS = {e['id']: e for e in load('data/tables/effects.json')['effects']}

NUM = re.compile(r'(\d+)\s*(点|张|层)')
DUR = re.compile(r'^持续\s*\d+\s*回合[：:]\s*')

HINT = [
    ('少抽', ('deny_draw',)),
    ('弃掉对手牌库顶', ('mill',)),
    ('弃牌库顶', ('mill',)),
    ('指挥点', ('ramp', 'siphon')),
    ('攻击力', ('stat_mod',)),
    ('护盾', ('shield',)),
    ('恢复', ('heal',)),
    ('失去', ('blood_pact', 'damage', 'heal')),
    ('伤害', ('damage', 'splash', 'drain', 'chain', 'push_back', 'verdict')),
    ('抽', ('draw', 'tutor_type', 'tutor_high', 'insight', 'akasha', 'swap_hand')),
    ('压制', ('suppress',)),
    ('封印', ('seal',)),
    ('夜魂', ('nightsoul',)),
    ('重嶂', ('bulwark',)),
    ('辩护', ('advocate',)),
    ('立案', ('mark', 'verdict')),
    ('召唤', ('summon',)),
    ('烟幕', ('smoke',)),
    ('查看', ('intel_pick',)),
    ('检索', ('tutor_type', 'tutor_high')),
]

SKIP = ('无视护盾', '攻击力不高于', '消耗', '每回合可花', '费）', '费用')


def eff_of(card):
    ids = list(card.get('abilities') or [])
    if card.get('effect'):
        ids.append(str(card['effect']))
    out = []
    for eid in ids:
        e = EFFECTS.get(str(eid))
        if not e:
            continue
        out.append(e)
        also = e.get('also')
        if isinstance(also, dict):
            also = [also]
        for sub in (also or []):
            if isinstance(sub, dict):
                out.append(sub)
    return out


def main():
    suspects = []
    orphan_numeric = []
    for c in CARDS:
        effs = eff_of(c)
        if not effs:
            if NUM.search(c['desc']):
                orphan_numeric.append((c['id'], c['name'], c['desc']))
            continue
        desc = DUR.sub('', c['desc'])
        for clause in re.split(r'[，。；、]', desc):
            if any(s in clause for s in SKIP):
                continue
            kinds = set()
            for kw, ks in HINT:
                if kw in clause:
                    kinds.update(ks)
            if not kinds:
                continue
            bad = []
            for m in NUM.finditer(clause):
                n = int(m.group(1))
                ok = [e for e in effs
                      if str(e.get('kind', '')) in kinds
                      and int(e.get('value', 0)) == n]
                if not ok:
                    bad.append(n)
            if bad:
                suspects.append((c['id'], c['name'], clause.strip(),
                                 sorted({'%s:%s' % (e.get('kind', ''), e.get('value'))
                                         for e in effs})))
    print('## 卡面数字 vs 结算数值：可疑 %d 条' % len(suspects))
    for s in suspects:
        print('  %-12s %-14s %-30s %s' % s)
    print('\n## 无 effect 字段却有数字的老式卡（靠 card.power 结算）%d 张'
          % len(orphan_numeric))
    for s in orphan_numeric:
        print('  %-12s %-14s %s' % s)


if __name__ == '__main__':
    main()
