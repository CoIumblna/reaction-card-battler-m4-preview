# -*- coding: utf-8 -*-
"""场地牌生成：wiki 支援牌·类别=场地 的 42 张 → type="field"。

场地机制（用户 2026-12-05 拍板）：
  * 每方最多 4 个场地槽（src/core/battle.gd 的 fields）；
  * 每张场地牌带 duration（回合数），己方回合开始 tick-1，到 0 自动清除；
  * 场地存在期间，它的特效持续生效（trigger=passive 的 stat_mod / turn_start 的 heal/ramp/draw）。

产出 tools/_gcg/auto_fields.json，由 gen_cards.py 并进 cards.json。
"""
import json, io, os, re, sys
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, 'tools'))
import auto_cost
from gen_auto import parse_effect, make_effect, describe, ELEMENT_MAP, clean
from urllib.parse import quote

RAW = os.path.join(ROOT, 'tools', '_gcg', 'fields_raw.json')
OUT = os.path.join(ROOT, 'tools', '_gcg', 'auto_fields.json')

def strip_markup(t):
    t = re.sub(r'<[^>]+>', '', t or '')
    t = re.sub(r'\{\{[^}]*\}\}', '', t)
    return t.strip()


def _raw_desc(text):
    """解析不出结构化效果时，退回原文摘要 —— 别让卡面出现空描述「：。」。"""
    t = re.sub(r'\s+', '', text or '')
    return t[:46] + ('…' if len(t) > 46 else '')

def duration_of(parsed):
    """强成长型（ramp/stat_mod）留 3 回合，其余 2 回合。"""
    if parsed and parsed['main']['kind'] in ('ramp', 'stat_mod'):
        return 3
    return 2

def build(nations):
    rows = json.load(io.open(RAW, encoding='utf-8'))
    out = []
    n = 0
    for f in rows:
        name = clean(f['name'])
        if not name:
            continue
        n += 1
        cid = 'f%02d' % n
        text = strip_markup(f['effect'])
        parsed = parse_effect(text, '')
        if parsed is None:
            parsed = auto_cost.fallback_of('支援牌', name)
        p = dict(parsed['main'])
        # 场地特效改写成「持续生效」语义：
        #   stat_mod → passive/all_friendly（全体友军光环）
        #   heal     → turn_start/friendly_hq（每回合总部回血）
        #   ramp     → turn_start（每回合 +1 指挥点）
        #   draw     → turn_start/self（每回合抽 1）
        #   damage   → turn_start/enemy_hq（每回合轰敌方总部，最多 2）
        #   shield   → passive/all_friendly reduce_damage 1（全体友军减伤）
        #   其它     → on_deploy（打出时一次性生效）
        k = p['kind']
        if k == 'stat_mod':
            p.update(trigger='passive', scope='all_friendly')
        elif k == 'heal':
            p.update(trigger='turn_start', scope='friendly_hq')
        elif k == 'ramp':
            p.update(trigger='turn_start', scope='all_friendly')
        elif k == 'draw':
            p.update(trigger='turn_start', scope='self')
            p['value'] = min(int(p['value']), 1)
        elif k == 'damage':
            p.update(trigger='turn_start', scope='enemy_hq')
            p['value'] = min(int(p['value']), 2)
        elif k == 'shield':
            p.update(kind='reduce_damage', trigger='passive', scope='all_friendly', value=1)
        else:
            p.update(trigger='on_deploy', scope=p.get('scope', 'self'))
        parsed = {'main': p, 'extras': parsed['extras']}
        # 场地是持续收益：费用 = 一次性指令的 0.6 倍，再按 duration 微调
        cost_f = auto_cost.order_cost(p['kind'], p['value'], parsed['extras']) * 0.6
        dur = duration_of({'main': p})
        cost = max(1, min(5, int(round(cost_f + (dur - 2) * 0.5))))
        element = ELEMENT_MAP.get(str(f.get('attr', '')), 'none')
        eid = 'fld_%s' % cid
        eff = make_effect(eid, name, p, parsed['extras'], src='七圣召唤·场地牌')
        eff['trigger'] = p['trigger']
        eff['scope'] = p.get('scope', 'self')
        out.append({
            'id': cid, 'name': name, 'type': 'field', 'cost': cost,
            'element': element, 'duration': dur,
            'abilities': [eid], 'count': 2,
            'desc': ('持续 %d 回合：' % dur) + (describe(p, parsed['extras']) if describe(p, parsed['extras']).strip() else _raw_desc(text)) + '，到期自动清除。',
            'src': '七圣召唤·场地牌',
            'url': 'https://wiki.biligame.com/ys/%E5%8D%A1%E7%89%8C%EF%BC%9A' + quote(name),
            'nation': nations.get(name) or nations.get(f['name']) or 'mondstadt',
            '_effects': [eff],
        })
    return out

def main():
    nations = json.load(io.open(os.path.join(ROOT, 'tools', '_gcg', 'nations.json'), encoding='utf-8'))
    cards = build(nations)
    io.open(OUT, 'w', encoding='utf-8', newline='\n').write(
        json.dumps(cards, ensure_ascii=False, indent=1) + '\n')
    from collections import Counter
    print('场地牌：%d 张' % len(cards))
    print('费用:', Counter(c['cost'] for c in cards))
    print('效果:', Counter(c['_effects'][0]['trigger'] + '/' + c['_effects'][0]['kind'] for c in cards))

if __name__ == '__main__':
    main()
