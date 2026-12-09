# -*- coding: utf-8 -*-
"""只读核对：特效里结算了、但卡面 desc 完全没提到的东西（「漏写特效」类）。

比 num_sync 更宽：不只看数字，而是把每条 effect / also 子效果的 kind 映射成卡面关键词，
如果卡面 desc 里一个关键词都没有，就报「卡面漏写」。

用法：python tools/_m4/leak_check.py [--ids a,b,c]
"""
import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

KW = {
    'damage': ('伤害',), 'splash': ('伤害', '溅射'), 'heal': ('恢复', '治疗', '回血', '回复'),
    'shield': ('护盾',), 'stat_mod': ('攻击力', '防御力', '生命上限', '+', '-'),
    'draw': ('抽',), 'ramp': ('指挥点', '能量'), 'mill': ('弃掉', '牌库顶', '弃牌'),
    'suppress': ('压制',), 'seal': ('封印',), 'bounce': ('逼退', '退回', '回手', '逼回'),
    'execute': ('消灭', '处决'), 'summon': ('召唤',), 'smoke': ('烟幕',),
    'deny_draw': ('少抽', '不抽', '不能抽'), 'reduce_damage': ('受伤', '减免', '伤害减', '受到的伤害'),
    'nightsoul': ('夜魂',), 'bulwark': ('重嶂',), 'advocate': ('辩护',),
    'mark': ('立案', '标记'), 'verdict': ('立案', '伤害', '定罪'),
    'sacrifice': ('献祭', '牺牲'), 'reset_action': ('蓄势', '行动'),
    'intel_pick': ('手牌', '观看'), 'swap_hand': ('弃', '换'), 'purge': ('净化', '移除'),
    'reflect': ('反弹', '镜反'), 'taunt': ('优先攻击', '守域'), 'chain': ('连锁', '同元素'),
    'drain': ('汲取', '回复自身'), 'steal_buff': ('偷',), 'siphon': ('指挥点',),
    'element_shift': ('元素', '染成'), 'aura_drain': ('元素附着', '抽走'),
    'push_back': ('逼退', '退回', '逼回'), 'blood_pact': ('失去', '生命'),
    'no_counter': ('反击', '取消', '失效'), 'mirror': ('镜像', '反弹'),
    'tutor_type': ('检索', '抽出'), 'tutor_high': ('检索', '抽出', '费用最高'), 'insight': ('观看', '顶', '虚空', '费用 -1', '费用-1'),
    'akasha': ('虚空', '抽'), 'mirror': ('复制',), 'recall': ('召回', '收回'), 'resurrect': ('归来', '复活'),
    'equip': ('装备',), 'ramp': ('指挥点',),
}


def load(p):
    with open(os.path.join(ROOT, p), encoding='utf-8') as f:
        return json.load(f)


CARDS = load('data/tables/cards.json')['cards']
E = {e['id']: e for e in load('data/tables/effects.json')['effects']}
only = None
if '--ids' in sys.argv:
    only = set(sys.argv[sys.argv.index('--ids') + 1].split(','))

rows = []
for c in CARDS:
    if only and c['id'] not in only:
        continue
    ids = list(c.get('abilities') or [])
    if c.get('effect'):
        ids.append(str(c['effect']))
    missing = []
    for eid in ids:
        e = E.get(str(eid))
        if not isinstance(e, dict):
            continue
        items = [e]
        sub = e.get('also')
        if isinstance(sub, dict):
            sub = [sub]
        items += [s for s in (sub or []) if isinstance(s, dict)]
        for it in items:
            k = str(it.get('kind', ''))
            if not k or k in ('stat_mod', 'reduce_damage') and str(it.get('trigger', '')) == 'passive':
                continue
            words = KW.get(k)
            if not words:
                continue
            if not any(w in c['desc'] for w in words):
                missing.append('%s(%s/%s)' % (k, it.get('value', ''), str(it.get('name', ''))[:8]))
        ex = str(e.get('extra', ''))
        if ex:
            words = {'shield1': ('护盾',), 'shield2': ('护盾',), 'buff_attack': ('攻击力',),
                     'draw': ('抽',), 'ramp1': ('指挥点',), 'mill': ('弃',),
                     'heal_all1': ('恢复',), 'suppress': ('压制',)}.get(ex, ())
            if words and not any(w in c['desc'] for w in words):
                missing.append('extra:%s' % ex)
    if missing:
        rows.append((c['id'], c['name'], c['desc'], sorted(set(missing))))

print('## 卡面 desc 漏写已实装特效：%d 张' % len(rows))
for r in rows:
    print('  %-12s %-16s %s\n      → %s' % (r[0], r[1], r[2], ', '.join(r[3])))
