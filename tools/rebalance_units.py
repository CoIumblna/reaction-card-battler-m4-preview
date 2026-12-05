# -*- coding: utf-8 -*-
"""单位卡数值回归（把攻击/防御拉回价值曲线）。

【为什么要做】卡池是从七圣召唤的卡表批量转译的，攻防是照抄原作的，
和本作的费用曲线（价值 ≈ 3.18 + 0.78 × 费用）对不上：
    若陀龙王 8 费 7/9 重甲2 → 价值 14.2，曲线只值 9.4（超 +4.8）
    凝光     8 费 4/4       → 价值 7.2，曲线值 9.4（亏 -2.2）
超模卡一旦进了牌组，整套牌组的胜率就由它决定 —— 实测璃月（含若陀龙王/坦克）
对任何国家都是 85~100%，而须弥/枫丹对谁都是 15~45%。

【怎么修】保持费用不变，把攻防往曲线上拉（关键词溢价单独算，不参与拉平）：
    target_val = 3.18 + 0.78 * cost
    超出 target_val + tolerance → 削防（先）再削攻
    低于 target_val - tolerance → 补防（上限 8）再补攻
只在 |残差| > tolerance 时动，避免把本来有设计意图的卡也磨平。

用法：python tools/rebalance_units.py [--dry]
"""
import io
import json
import os
import sys

DATA = os.path.join(os.path.dirname(__file__), '..', 'data', 'tables')

A = 3.18
B = 0.78
TOL = 1.2
DEF_W = 0.8
MAX_DEF = 9
MIN_ATK = 0
MAX_ATK = 9

# 关键词溢价：这些词的强度已经体现在曲线残差里，拉平前先扣掉，
# 否则「带护卫的 2/7」会被当成单纯超模而削到 1/6，反而失去设计意图。
KW_PREMIUM = {
    'guard': 0.6,
    'blitz': 0.5,
    'heavy_armor': 0.6,
    'overwatch': 0.4,
    'covert': 0.6,
    'ambush': 0.5,
    'shock': 0.4,
    'alpine': 0.3,
    'pincer': 0.3,
    'bond': 0.3,
    'salvage': 0.3,
    'mobilize': 0.3,
    'veteran': 0.3,
    'fury': 0.5,
    'smokescreen': 0.2,
    'entrench_kw': 0.2,
    'pierce_smoke': 0.2,
}


def kw_premium(keywords):
    s = 0.0
    for kw in keywords:
        base = str(kw).split(':')[0]
        s += KW_PREMIUM.get(base, 0.0)
    return s


def fix_unit(c):
    cost = max(1, int(c['cost']))
    atk = int(c.get('attack', 0))
    dfn = int(c.get('defense', 0))
    target = A + B * cost - kw_premium(c.get('keywords', []))
    val = atk + DEF_W * dfn
    res = val - target
    if abs(res) <= TOL:
        return None
    new_atk, new_dfn = atk, dfn
    if res > 0:
        # 超模：先削防（1 防 = 0.8 价值），防削到 1 还超就削攻
        need = res - TOL
        cut = int(need / DEF_W)
        take = min(cut, max(0, dfn - 1))
        new_dfn = dfn - take
        need -= take * DEF_W
        if need > 0:
            new_atk = max(MIN_ATK, atk - int(round(need)))
    else:
        need = (-res) - TOL
        add = int(need / DEF_W)
        take = min(add, MAX_DEF - dfn)
        new_dfn = dfn + take
        need -= take * DEF_W
        if need > 0:
            new_atk = min(MAX_ATK, atk + int(round(need)))
    if new_atk == atk and new_dfn == dfn:
        return None
    return (new_atk, new_dfn, res, target)


def main():
    dry = '--dry' in sys.argv
    p = os.path.join(DATA, 'cards.json')
    with io.open(p, encoding='utf-8') as f:
        doc = json.load(f)
    changed = 0
    rows = []
    for c in doc['cards']:
        if c.get('type') != 'unit':
            continue
        # 总部卡不在卡池里，跳过（它们是 hqs.json）
        r = fix_unit(c)
        if r is None:
            continue
        na, nd, res, target = r
        rows.append((res, c['name'], c['cost'],
                     '%d/%d' % (c.get('attack', 0), c.get('defense', 0)),
                     '%d/%d' % (na, nd)))
        if not dry:
            c['attack'] = na
            c['defense'] = nd
        changed += 1
    rows.sort(key=lambda x: -x[0])
    for res, name, cost, old, new in rows:
        print('%+5.1f  %-16s c%-2d %-6s → %s' % (res, name, cost, old, new))
    print('共调整 %d 张（tolerance %.1f）%s' % (changed, TOL, '（dry-run，未写回）' if dry else ''))
    if not dry:
        with io.open(p, 'w', encoding='utf-8', newline='\n') as f:
            f.write(json.dumps(doc, ensure_ascii=False, indent=2) + '\n')


if __name__ == '__main__':
    main()
