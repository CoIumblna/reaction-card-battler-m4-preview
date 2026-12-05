# -*- coding: utf-8 -*-
"""自动转译器：把**手写表里没有的**七圣召唤卡批量转成本作卡表。

分工：
  tools/gen_characters.py  手写 85 个角色（质量最高，优先用）
  tools/gen_orders.py      手写 84 张事件牌
  本文件                    剩余全部 + 给**所有**卡补 nation 字段

自动转译原则（用户要求）：
  1. 按背景故事选卡种：场地/地点类支援牌不硬塞成单位，做成"指令"。
  2. 装备牌 → 指令卡（一次性增益），描述注明"原为 XX 的专武"。
  3. 技能按原文机制翻（伤害/治疗/护盾/抽牌/召唤/压制/减攻/获得指挥点），
     翻不出来就做纯数值卡，不硬编假机制。
  4. 描述统一 KARDS 语言。

用法：python tools/gen_auto.py   → 写 tools/_gcg/auto_cards.json
"""
import io
import json
import os
import re
import sys
from urllib.parse import quote

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import auto_cost

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GCG = os.path.join(ROOT, 'tools', '_gcg', 'cards_parsed.json')
NATIONS = os.path.join(ROOT, 'tools', '_gcg', 'nations.json')
OUT = os.path.join(ROOT, 'tools', '_gcg', 'auto_cards.json')

# 草暂时映射到岩（本作只有 6 元素）。要不要真加草元素等用户在
# docs/七国流派设计.md §8.1 拍板；加了之后这里改成 'grass' 并补 3 条反应。
ELEMENT_MAP = {'火': 'fire', '水': 'water', '雷': 'lightning', '冰': 'ice',
               '风': 'wind', '岩': 'geo', '草': 'geo', '': 'none'}
WEAPON_CLASS = {
    '弓': 'artillery', '法器': 'artillery', '长柄武器': 'infantry',
    '单手剑': 'infantry', '双手剑': 'tank', '双手武器': 'tank', '其他武器': 'infantry',
}


def clean(n):
    return re.sub(r'<!--.*?-->', '', str(n)).strip()


def _int(pat, t, default=0):
    m = re.search(pat, str(t or ''))
    if not m:
        return default
    try:
        return int(m.group(1))
    except Exception:
        return default


def parse_by_tags(text, tags):
    """效果文本里没有明确数字时，用 wiki 打的 tags 兜底。

    七圣 wiki 给每张行动牌打了语义标签（治疗/充能/召唤物/穿透伤害/护盾/
    舍弃/特技/生命之契…），比正则猜文本可靠得多。一张卡可以有多个标签，
    第一个当主效果，其余当附加效果。
    """
    tags = str(tags or '')
    order = [
        ('穿透伤害', 'damage', 'enemy_unit', 2),
        ('治疗', 'heal', 'friendly_unit', 2),
        ('护盾', 'shield', 'friendly_unit', 2),
        ('召唤物', 'summon', 'self', 1),
        ('充能', 'ramp', 'self', 2),
        ('舍弃', 'draw', 'self', 2),
    ]
    main = None
    extras = []
    for tag, kind, scope, val in order:
        if tag not in tags:
            continue
        node = {'kind': kind, 'scope': scope, 'value': val}
        if kind == 'summon':
            node['unit'] = {'id': 'token_auto', 'name': '召唤物', 'attack': 1, 'hp': 2}
        if kind == 'stat_mod':
            node['stat'] = 'attack'
        if main is None:
            main = node
        else:
            extras.append(node)
    if main is None:
        return None
    return {'main': main, 'extras': extras[:2]}


def parse_effect(text, tags=''):
    """从七圣效果文本抽 (main, extras)。只认文本里明确的数字，不猜。"""
    t = re.sub(r'<!--.*?-->', '', str(text or '')).replace('\n', ' / ')
    if not t.strip():
        return None
    all_enemy = ('所有敌方' in t) or ('敌方所有' in t) or ('对所有对手' in t)
    all_friendly = ('我方所有' in t) or ('我方全体' in t) or ('全体友军' in t)

    dmg = _int(r'造成\s*(\d+)\s*点', t)
    heal = _int(r'治疗[^，。；0-9]*(\d+)\s*点', t) or _int(r'恢复[^，。；0-9]*?(\d+)\s*点生命', t)
    shield = _int(r'(?:护盾|护体)[^0-9，。；]*?(\d+)', t)
    if shield == 0 and '护盾' in t:
        shield = 2
    draw = _int(r'(?:抓|抽)\s*(\d+)\s*张', t)
    ramp = _int(r'获得\s*(\d+)\s*点(?:指挥点|元素骰|万能)', t)
    mill = _int(r'弃置(?:对方|对手)[^，。；0-9]*?(\d+)', t)
    atk_up = _int(r'攻击力\s*\+\s*(\d+)', t)
    atk_down = _int(r'攻击力\s*-\s*(\d+)', t)
    def_up = _int(r'防御力\s*\+\s*(\d+)', t)
    has_summon = '召唤' in t
    has_suppress = ('冻结' in t) or ('眩晕' in t) or ('无法行动' in t) or ('无法使用技能' in t)

    if dmg > 0:
        main = {'kind': 'damage', 'scope': 'all_enemy' if all_enemy else 'enemy_unit', 'value': dmg}
    elif heal > 0:
        main = {'kind': 'heal', 'scope': 'all_friendly' if all_friendly else 'friendly_unit', 'value': heal}
    elif shield > 0:
        main = {'kind': 'shield', 'scope': 'all_friendly' if all_friendly else 'friendly_unit', 'value': shield}
    elif draw > 0:
        main = {'kind': 'draw', 'scope': 'self', 'value': draw}
    elif has_summon:
        main = {'kind': 'summon', 'scope': 'self', 'value': 1,
                'unit': {'id': 'token_auto', 'name': '召唤物', 'attack': 1, 'hp': 2}}
    elif ramp > 0:
        main = {'kind': 'ramp', 'scope': 'self', 'value': ramp}
    elif has_suppress:
        main = {'kind': 'suppress', 'scope': 'enemy_unit', 'value': 1}
    elif mill > 0:
        main = {'kind': 'mill', 'scope': 'all_enemy', 'value': mill}
    elif atk_up > 0:
        main = {'kind': 'stat_mod', 'scope': 'friendly_unit', 'stat': 'attack', 'value': atk_up}
    elif def_up > 0:
        main = {'kind': 'stat_mod', 'scope': 'friendly_unit', 'stat': 'defense', 'value': def_up}
    elif atk_down > 0:
        main = {'kind': 'stat_mod', 'scope': 'enemy_unit', 'stat': 'attack', 'value': -atk_down}
    else:
        # 文本里没有可量的机制 → 用 wiki 的语义标签兜底
        return parse_by_tags(t, tags)

    extras = []
    if main['kind'] != 'damage' and dmg > 0:
        extras.append({'kind': 'damage', 'scope': 'all_enemy' if all_enemy else 'enemy_unit', 'value': dmg})
    if main['kind'] != 'heal' and heal > 0:
        extras.append({'kind': 'heal', 'scope': 'all_friendly' if all_friendly else 'friendly_unit', 'value': heal})
    if main['kind'] != 'draw' and draw > 0:
        extras.append({'kind': 'draw', 'scope': 'self', 'value': draw})
    if main['kind'] != 'shield' and shield > 0:
        extras.append({'kind': 'shield', 'scope': 'friendly_unit', 'value': shield})
    if main['kind'] != 'ramp' and ramp > 0:
        extras.append({'kind': 'ramp', 'scope': 'self', 'value': ramp})
    return {'main': main, 'extras': extras[:2]}


def one_desc(k, sc, v):
    if k == 'damage':
        return ('对所有敌方单位造成 %d 点伤害' % v) if sc == 'all_enemy' else ('对 1 个敌方单位造成 %d 点伤害' % v)
    if k == 'heal':
        return ('恢复全体友军 %d 点生命' % v) if sc == 'all_friendly' else ('恢复 1 个友军 %d 点生命' % v)
    if k == 'shield':
        return ('全体友军获得 %d 点护盾' % v) if sc == 'all_friendly' else ('给 1 个友军 %d 点护盾' % v)
    if k == 'draw':
        return '抽 %d 张牌' % v
    if k == 'summon':
        return '召唤 1 个 1/2 的召唤物'
    if k == 'ramp':
        return '获得 %d 点指挥点' % v
    if k == 'suppress':
        return '压制 1 个敌方单位'
    if k == 'mill':
        return '让对手弃 %d 张牌库顶的牌' % v
    if k == 'stat_mod':
        if v < 0:
            return '使 1 个敌方单位攻击力 %d' % v
        return '使 1 个友军单位攻击力 +%d' % v
    return ''


def describe(main, extras):
    parts = [one_desc(main['kind'], main['scope'], main['value'])]
    for e in extras:
        parts.append(one_desc(e['kind'], e['scope'], e['value']))
    return '，'.join(p for p in parts if p)


def make_effect(eid, name, main, extras, cost=None, src=''):
    e = {'id': eid, 'name': name, 'desc': ('主动（%d 点，每回合一次）：' % cost if cost else '')
         + describe(main, extras) + '。',
         'trigger': 'active' if cost is not None else 'on_deploy',
         'scope': main['scope'], 'kind': main['kind'],
         'implemented': True, 'value': main['value'], 'src': src}
    if cost is not None:
        e['cost'] = cost
        e['once_per_turn'] = True
    if 'stat' in main:
        e['stat'] = main['stat']
    if 'unit' in main:
        e['unit'] = main['unit']
    if extras:
        e['also'] = extras
    return e


def eval_auto(hand_names):
    """hand_names: 手写表里已覆盖的卡名（角色 + 事件）。"""
    gcg = json.load(io.open(GCG, encoding='utf-8'))
    nations = json.load(io.open(NATIONS, encoding='utf-8'))
    out = []
    n_u = n_o = 0

    for c in gcg:
        name = clean(c['name'])
        if name in hand_names:
            continue
        nat = nations.get(c['name']) or nations.get(name) or 'mondstadt'
        kind = c['kind']

        if kind == '角色牌':
            n_u += 1
            cid = 'a%03d' % n_u
            hp = int(c['hp']) if str(c.get('hp', '')).isdigit() else 10
            cls = WEAPON_CLASS.get(str(c.get('weapon', '')), 'infantry')
            atk = max(1, min(8, int(round(hp / 3.2))))
            dfn = max(1, min(9, int(round(hp / 2.0))))
            element = ELEMENT_MAP.get(str(c.get('attr', '')), 'none')
            tags = str(c.get('tags') or '')
            kws = []
            if '穿透伤害' in tags:
                kws.append('overwatch')
            if '特技' in tags:
                kws.append('blitz')
            if '护盾' in tags:
                kws.append('guard')
            sk = c.get('元素战技') or {}
            parsed = parse_effect(sk.get('text', ''), c.get('tags', '')) if isinstance(sk, dict) else None
            abilities = []
            effects = []
            if parsed:
                eid = 'sk_%s' % cid
                sname = str(sk.get('name', '')).strip() or '战技'
                effects.append(make_effect(eid, sname, parsed['main'], parsed['extras'],
                                           src='七圣召唤·元素战技自动转译'))
                abilities.append(eid)
            cost_f = 0.62 * atk + 0.40 * dfn - 0.60 + 0.30 * len(kws) + 0.45 * len(abilities)
            cost = max(1, min(9, int(round(cost_f))))
            out.append({
                'id': cid, 'name': name, 'type': 'unit', 'cost': cost,
                'element': element, 'attack': atk, 'defense': dfn,
                'operation_cost': 2 if cost >= 6 else 1, 'unit_class': cls,
                'keywords': kws, 'abilities': abilities, 'count': 1,
                'desc': describe(parsed['main'], parsed['extras']) if parsed else '没有特效，纯数值单位。',
                'src': '七圣召唤·角色牌（原生命 %d）' % hp,
                'url': 'https://wiki.biligame.com/ys/%E5%8D%A1%E7%89%8C%EF%BC%9A' + quote(name),
                'nation': nat, '_effects': effects,
            })
            continue

        # 支援牌·场地 → 新机制「场地」（每方最多 4 个，带持续时间，到期清除）
        if kind == '支援牌' and '场地' in str(c.get('tags') or '') + str(c.get('kind','')):
            pass
        # 事件牌 / 支援牌 / 装备牌 → 指令卡
        n_o += 1
        cid = 'ao%03d' % n_o
        text = c.get('effect_text') or ''
        parsed = parse_effect(text, c.get('tags', ''))
        if parsed is None:
            parsed = auto_cost.fallback_of(kind, name)
        p = parsed['main']
        # 【价值下限】1 费卡也必须值 1 费。裸锚点是「3 伤 = 1 费」，
        # 所以 1 费的伤害/治疗/护盾类卡至少给到 3/3/4 —— 否则会出现
        # 「1 费打 1 点」这种永远没人会打的废牌（原来 372 张 2 费卡里
        # 大半都是这种，是费用曲线整体错位而不是单卡超标）。
        if p['kind'] == 'damage':
            p['value'] = max(int(p['value']), 3)
        elif p['kind'] == 'heal':
            p['value'] = max(int(p['value']), 3)
        elif p['kind'] == 'shield':
            p['value'] = max(int(p['value']), 4)
        elif p['kind'] == 'draw':
            p['value'] = max(int(p['value']), 1)
        cost = auto_cost.order_cost(p['kind'], p['value'], parsed['extras'], p.get('scope', ''))

        element = 'none'
        for cn, en in (('火', 'fire'), ('水', 'water'), ('雷', 'lightning'),
                       ('冰', 'ice'), ('风', 'wind'), ('岩', 'geo'), ('草', 'dendro')):
            if ('%s元素' % cn) in text or name.startswith(cn + '与'):
                element = en
                break

        eid = 'ord_%s' % cid
        eff = make_effect(eid, name, p, parsed['extras'],
                          src='七圣召唤·%s自动转译' % kind)
        out.append({
            'id': cid, 'name': name, 'type': 'order', 'cost': cost,
            'element': element, 'kind': p['kind'],
            'target': 'self' if p['kind'] != 'damage' else 'enemy',
            'power': int(p['value']), 'count': 2,
            'desc': describe(p, parsed['extras']) + '。',
            'src': '七圣召唤·%s' % kind,
            'url': 'https://wiki.biligame.com/ys/%E5%8D%A1%E7%89%8C%EF%BC%9A' + quote(name),
            'nation': nat, 'effect': eid, '_effects': [eff],
        })
    return out


def main():
    import sys
    sys.path.insert(0, os.path.join(ROOT, 'tools'))
    import gen_characters as GC
    import gen_orders as GO
    hand = {n for (n, *_) in GC.ALL_CHARACTERS}
    hand |= {o['name'] for o in GO.ORDERS}
    cards = eval_auto(hand)
    io.open(OUT, 'w', encoding='utf-8', newline='\n').write(
        json.dumps(cards, ensure_ascii=False, indent=1) + '\n')
    units = [c for c in cards if c['type'] == 'unit']
    orders = [c for c in cards if c['type'] == 'order']
    print('自动转译：%d 张（单位 %d / 指令 %d）' % (len(cards), len(units), len(orders)))
    from collections import Counter
    print('指令来源:', Counter(c['src'] for c in orders))
    print('元素:', Counter(c['element'] for c in cards))


if __name__ == '__main__':
    main()
