# -*- coding: utf-8 -*-
"""指令卡统一定价（KARDS 思路 + 本作锚点）。

**为什么单独一个文件**：手写表（gen_orders.py）和自动转译（gen_auto.py）
原来各有一套费用，结果同一个「3 伤」在两处是 1 费和 2 费，整个卡池的费用
分布错位（372 张 2 费卡里大半是 1 伤废牌）。定价只能有一处。

锚点全部来自**手写基础卡**（对齐 KARDS、也跑过平衡）：
    火球 / 水刃 / 雷击   1 费 3 伤（单体）
    重击                 2 费 6 伤（单体）
    炎爆                 2 费 5 伤 + 2U 附着
    防御姿态             1 费 4 护盾
    疗愈                 2 费 6 生命
→ 单体伤害 value→cost 用 (v+1)/3.2，恰好让 3→1、4/5/6→2。

目标数量的溢价：
    all_enemy / all_enemy_units   ×2.5（平均 2~3 个目标）
    all_friendly                  ×1.6
    enemy_hq                      ×1.4（不可反击、无视护卫）
"""

# 各类效果的「价值点」换算：value → 等价单体伤害
VALUE_MULT = {
    'damage': 1.0,
    'heal': 1.0,        # 3 治疗 ≈ 3 伤害
    'shield': 0.75,     # 4 护盾 = 3 价值点
    'stat_mod': 0.75,   # +4 攻 ≈ 3 价值点
    'draw': 3.2,        # 抽 1 张 = 3.2 价值点（≈1 费）
    'ramp': 2.0,        # +1 指挥点
    'summon': 4.0,      # 召唤一个单位
    'suppress': 4.0,
    'bounce': 4.5,
    'deny_draw': 4.0,
    'mill': 2.0,
    'execute': 5.0,
    'reduce_damage': 2.0,
}

SCOPE_MULT = {
    'enemy_unit': 1.0,
    'friendly_unit': 1.0,
    'self': 1.0,
    'enemy_hq': 1.4,
    'all_enemy': 2.5,
    'all_friendly': 1.6,
    'adjacent_friendly': 1.4,
    'ally_unit': 1.0,
}

def cost_of(kind, scope, value, extras=()):
    """按价值点算一张指令卡的费用（1~9）。"""
    v = abs(int(value or 0))
    mult = VALUE_MULT.get(kind, 1.0) * SCOPE_MULT.get(scope, 1.0)
    pts = v * mult
    # (pts+1)/3.2：3 价值点 → 1 费；4~6 → 2 费；8 → 3 费
    c = (pts + 1.0) / 3.2
    # 每条附加效果（如「并压制」「并附着」）加 0.45 费
    c += 0.45 * len(list(extras))
    return max(1, min(9, int(round(c))))
