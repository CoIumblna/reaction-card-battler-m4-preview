# -*- coding: utf-8 -*-
"""只读核对：**特效自己的 desc** 承诺的机制 vs 该特效实际会不会结算。

与 leak_check 互补：leak_check 看「卡面漏写」，这里看「特效文案吹了但代码不兑现」。
判据（只看单条 effect 的 desc 与其 kind/also 集合）：
  desc 提到「造成 N 点…伤害」→ 必须有 DAMAGE_KINDS
  desc 提到「恢复 N 点生命」  → 必须有 heal/drain
  desc 提到「攻击力 +N」      → 必须有 stat_mod(attack) 或 blood_pact
  desc 提到「N 点护盾」        → 必须有 shield/aura_drain
  desc 提到「抽 N 张」         → 必须有 draw/swap_hand/akasha/tutor_*
  desc 提到「压制/封印」       → 必须有 suppress/seal/smoke 或 extra
"""
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

DAMAGE = {'damage', 'splash', 'chain', 'drain', 'push_back', 'execute', 'verdict',
          'purge', 'blood_pact', 'mirror', 'reflect', 'aura_drain'}


def load(p):
    with open(os.path.join(ROOT, p), encoding='utf-8') as f:
        return json.load(f)


E = load('data/tables/effects.json')['effects']
CARDS = load('data/tables/cards.json')['cards']
OWNER = {}
for c in CARDS:
    for eid in (list(c.get('abilities') or []) + ([str(c['effect'])] if c.get('effect') else [])):
        OWNER.setdefault(str(eid), c['id'])

rows = []
for e in E:
    d = str(e.get('desc', ''))
    if not d:
        continue
    kinds = {str(e.get('kind', ''))}
    for sub in (e.get('also') or []) if isinstance(e.get('also'), list) else ([e['also']] if e.get('also') else []):
        if isinstance(sub, dict):
            kinds.add(str(sub.get('kind', '')))
    extra = str(e.get('extra', ''))
    miss = []
    if re.search(r'造成\s*\d+\s*点', d) and not (kinds & DAMAGE):
        miss.append('承诺伤害')
    if re.search(r'恢复\s*\d+\s*点(生命|血量)', d) and not (kinds & {'heal', 'drain', 'resurrect'}):
        miss.append('承诺治疗')
    if re.search(r'攻击力\s*\+', d) and not (kinds & {'stat_mod', 'blood_pact', 'steal_buff'}):
        if extra not in ('buff_attack',):
            miss.append('承诺加攻')
    if re.search(r'\d+\s*点护盾', d) and not (kinds & {'shield', 'aura_drain', 'bulwark'}):
        if extra not in ('shield1', 'shield2'):
            miss.append('承诺护盾')
    # 「少抽 N 张 / 不抽 / 不能抽」是 deny_draw 的代价句，不是承诺抽牌
    draw_promise = [m for m in re.finditer(r'抽\s*\d+\s*张', d)]
    if draw_promise:
        before = [d[max(0, m.start() - 3):m.start()] for m in draw_promise]
        if not any(('少' in b) or ('不' in b) for b in before):
            # sacrifice 在 battle.gd:3303 里自带 _draw_into(2)
            if not (kinds & {'draw', 'swap_hand', 'akasha', 'tutor_type', 'tutor_high', 'insight', 'sacrifice'}):
                if extra not in ('draw',):
                    miss.append('承诺抽牌')
    if re.search(r'(压制|封印)\s*\d*\s*回合?', d) and not (kinds & {'suppress', 'seal', 'smoke'}) and extra not in ('suppress',):
        miss.append('承诺压制/封印')
    if miss:
        rows.append((e['id'], OWNER.get(e['id'], '-'), e.get('name', ''), d, sorted(kinds), miss))

print('## 特效文案承诺但不会结算：%d 条' % len(rows))
for r in rows:
    print('  %-14s %-10s %-16s kinds=%s  → %s\n      desc: %s' % (r[0], r[1], r[2], ','.join(sorted(r[4])), ','.join(r[5]), r[3]))
