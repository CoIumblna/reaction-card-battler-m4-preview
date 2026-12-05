# -*- coding: utf-8 -*-
"""把 tools/gen_auto.py 的产物并入 gen_cards.py 的主流程之前，先在这里定好
「自动卡的费用模型」和「兜底效果表」，两边共用。
"""

# ---- 指令卡费用模型 ----
# 锚点来自**手写基础卡**（它们是对齐 KARDS 定过价的）：
#   火球/水刃/雷击 = 1 费 3 伤   → 伤害 1 费 ≈ 3 点
#   重击 = 2 费 6 伤、炎爆 = 2 费 5 伤 + 2U 附着
#   防御姿态 = 1 费 4 盾、疗愈 = 2 费 6 血
# 旧公式 `1 + 0.7*v` 把「1 伤」算成 2 费（1.7 四舍五入），
# 结果 372 张 2 费卡里有大量 1~2 伤的垃圾牌 —— 这才是「费用和价值不匹配」的根源。
def order_cost(kind, value, extras=(), scope=''):
    """自动转译卡的定价：统一走 tools/order_value.py（与手写表同一套锚点）。"""
    import order_value as OV
    return OV.cost_of(kind, scope or 'enemy_unit', value, extras)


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
