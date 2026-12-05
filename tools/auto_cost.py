# -*- coding: utf-8 -*-
"""把 tools/gen_auto.py 的产物并入 gen_cards.py 的主流程之前，先在这里定好
「自动卡的费用模型」和「兜底效果表」，两边共用。
"""

# ---- 指令卡费用模型（KARDS 锚点：伤害 ≈ 1 + 0.7*power）----
def order_cost(kind, value, extras=()):
    v = abs(int(value or 0))
    if kind == 'damage':
        c = 1 + 0.7 * v
    elif kind == 'heal':
        c = 1 + 0.45 * v
    elif kind == 'shield':
        c = 1 + 0.40 * v
    elif kind == 'draw':
        c = 1 + 1.10 * v
    elif kind == 'ramp':
        c = 1 + 0.45 * v
    elif kind == 'summon':
        c = 2
    elif kind == 'suppress':
        c = 2
    elif kind == 'mill':
        c = 1 + 0.5 * v
    elif kind == 'stat_mod':
        c = 1 + 0.5 * v
    else:
        c = 2
    c += 0.35 * len(list(extras))
    return max(1, min(9, int(round(c))))


# ---- 兜底效果：文本与 tags 都认不出时，按「卡的类别」给一个合理且不重复的效果 ----
# 用卡名哈希在候选里挑，保证 200 多张兜底卡不会全是「+1 攻击」。
FALLBACK = {
    '装备牌': [
        {'kind': 'stat_mod', 'scope': 'friendly_unit', 'stat': 'attack', 'value': 2},
        {'kind': 'stat_mod', 'scope': 'friendly_unit', 'stat': 'defense', 'value': 3},
        {'kind': 'shield', 'scope': 'friendly_unit', 'value': 3},
        {'kind': 'heal', 'scope': 'friendly_unit', 'value': 3},
        {'kind': 'stat_mod', 'scope': 'all_friendly', 'stat': 'attack', 'value': 1},
    ],
    '支援牌': [
        {'kind': 'summon', 'scope': 'self', 'value': 1,
         'unit': {'id': 'token_auto', 'name': '据点', 'attack': 1, 'hp': 3}},
        {'kind': 'draw', 'scope': 'self', 'value': 2},
        {'kind': 'ramp', 'scope': 'self', 'value': 2},
        {'kind': 'shield', 'scope': 'friendly_unit', 'value': 4},
    ],
    '事件牌': [
        {'kind': 'draw', 'scope': 'self', 'value': 2},
        {'kind': 'heal', 'scope': 'friendly_unit', 'value': 4},
        {'kind': 'damage', 'scope': 'enemy_unit', 'value': 2},
        {'kind': 'ramp', 'scope': 'self', 'value': 2},
    ],
}


def fallback_of(origin_kind, name):
    pool = FALLBACK.get(origin_kind) or FALLBACK['事件牌']
    h = 0
    for ch in str(name):
        h = (h * 131 + ord(ch)) & 0x7FFFFFFF
    node = dict(pool[h % len(pool)])
    if 'unit' in node:
        node['unit'] = dict(node['unit'])
    return {'main': node, 'extras': []}
