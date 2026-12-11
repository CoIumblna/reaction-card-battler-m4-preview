#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""卡牌价值模型（KARDS 口径）—— 给每张卡估一个「力量分」，和它的费用对比。

为什么需要这个：手调数值必然出现「同费用差距 4 倍」这类问题，
而且改了一张会漏掉同类。把估价写成脚本，就能一次列出全部离谱的卡。

## 模型（不追求精确，只求排序合理）

**1 点指挥点 ≈ 2.0 力量分**（用 46 张单目标伤害指令卡反推：
cost2 平均 4.07 伤、cost4 平均 9.0 伤，斜率 ≈ 2.46 伤害/费，
伤害与力量的换算系数取 0.8 → 约 2.0 力量分/费）。

单位卡：`力量 = 攻×1.0 + 防×0.8 + 关键词 + 技能`
- 关键词：guard +1.5 / blitz +2.0 / heavy_armor:N +0.8N / overwatch +1.0
  salvage +0.8 / alpine +0.6 / covert +1.2 / veteran +0.8 / intel +0.8
  shock +0.6 / ambush +0.8 / pierce_smoke +0.6
- 技能（abilities 里每条）：damage/heal/shield +0.8×value；stat_mod +0.6×value；
  draw +2.0×value；其余按 EFFECT_BASE 表。

**期望值 = 2.2 + 1.5 × 费用**（KARDS 常识：大单位每点多一点收益，
因为「所有鸡蛋一个篮子」有被解掉的风险，必须给补偿）。
→ 便宜的卡如果力量分极高（如 1 费 1/4）、贵的卡如果很低（如 7 费 4/4），
   都是「性价比曲线倒挂」。

指令卡：`力量 = 效果分`，期望 = 2.0 × 费用。
`效果分` 按 kind 查 EFFECT_BASE；有 also 的加权累加。

输出：
- 全卡按 `力量/期望` 排序
- 分档统计（每费用档的平均 ratio）
- `--json` 输出机器可读结果，供其它脚本用
- 退出码：始终 0（这是诊断工具，不是门禁）
"""
import json
import os
import statistics
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CARDS = os.path.join(ROOT, 'data', 'tables', 'cards.json')
EFFECTS = os.path.join(ROOT, 'data', 'tables', 'effects.json')

# 每种特效 kind 的「每 1 点 value 值多少力量分」
EFFECT_BASE = {
    'damage': 1.0, 'special_damage': 0.9, 'drain': 1.0, 'chain': 0.9,
    'heal': 0.7, 'shield': 0.9, 'reduce_damage': 1.2, 'bulwark': 1.0,
    'stat_mod': 0.8, 'suppress': 2.0, 'seal': 2.2, 'bounce': 2.2,
    'execute': 1.2, 'mark': 1.5, 'purge': 1.5, 'steal_buff': 1.8,
    'mill': 0.5, 'deny_draw': 1.6, 'draw': 1.0, 'ramp': 1.2,
    'summon': 3.0, 'advocate': 1.5, 'taunt': 2.0, 'no_counter': 2.0,
    'forbid_move': 1.6, 'reset_action': 1.8, 'smoke': 1.6, 'refuse': 1.5,
    'siphon': 2.0, 'element_shift': 1.6, 'aura_drain': 1.6,
    'reflect': 1.4, 'push_back': 1.4, 'blood_pact': 1.6, 'nightsoul': 1.4,
    'insight': 2.0, 'swap_hand': 1.0, 'add_card': 1.6, 'resurrect': 3.5,
    'akasha': 1.8, 'tutor_high': 2.2, 'tutor_type': 2.0, 'intel_pick': 2.2,
    'mirror': 2.5, 'recall': 1.8, 'sacrifice': 2.0, 'verdict': 1.8,
    'equip': 1.5, 'field': 1.5,
}
KEYWORD_VALUE = {
    'guard': 1.5, 'blitz': 2.0, 'overwatch': 1.0, 'salvage': 0.8,
    'alpine': 0.6, 'covert': 1.2, 'veteran': 0.8, 'intel': 0.8,
    'shock': 0.6, 'ambush': 0.8, 'pierce_smoke': 0.6,
    'heavy_armor': 0.8,     # heavy_armor:N → 0.8*N
}
UNIT_ATK_W = 1.0
UNIT_DEF_W = 0.8
# 【系数是用数据自身标定出来的，不是我拍的】
# 对每费用档取「平均力量值」，再线性拟合：
#   单位卡：值 ≈ 1.20 × cost + 5.26   （1 费 5.90 / 4 费 11.39 / 8 费 14.99）
#   指令卡：值 ≈ 1.41 × cost + 0.22   （2 费 3.73 / 4 费 6.42）
# 好处：这套「期望」就是**整个卡池自己的平均线**，ratio 读到的是
# 「这张卡相对同类有多离谱」，而不是相对我拍的某个公式。
UNIT_BASE = 5.26
UNIT_PER_COST = 1.20
ORDER_BASE = 0.22
ORDER_PER_COST = 1.41


def load(path, key):
    raw = open(path, 'rb').read()
    return json.loads(raw.decode('utf-8-sig'))[key]


def effect_score(e, depth=0):
    """一条特效值多少力量分。depth 防 also 套 also。"""
    if not e:
        return 0.0
    kind = str(e.get('kind', ''))
    val = e.get('value', 1)
    if kind == 'summon':
        base = EFFECT_BASE['summon']
    elif kind in ('akasha', 'tutor_high', 'tutor_type', 'intel_pick', 'resurrect',
                  'mirror', 'recall', 'purge', 'steal_buff', 'advocate', 'taunt',
                  'no_counter', 'forbid_move', 'reset_action', 'smoke'):
        base = EFFECT_BASE.get(kind, 1.5)
    else:
        try:
            base = EFFECT_BASE.get(kind, 1.0) * float(val if isinstance(val, (int, float)) else 1)
        except (TypeError, ValueError):
            base = EFFECT_BASE.get(kind, 1.0)
    if depth < 1:
        for sub in (e.get('also') or []):
            if not isinstance(sub, dict):
                continue
            # 【代价要扣分】also 里 scope 打自己（friendly_hq / self）的伤害、
            # 断抽、弃牌等，是**成本**不是收益。原来一律 +0.85 让它看起来像白送。
            sscope = str(sub.get('scope', ''))
            skind = str(sub.get('kind', ''))
            sv = sub.get('value', 1)
            sv = float(sv) if isinstance(sv, (int, float)) else 1.0
            # 代价按 0.35 折价：损失 3 点总部血换 6 点攻击是**赚**的（血是资源、
            # 攻击是节奏），但也不能当白送，所以不做 1:1 抵扣。
            if sscope in ('friendly_hq', 'self') or skind in ('deny_draw', 'mill', 'sacrifice'):
                penalty = EFFECT_BASE.get(skind, 1.0) * sv * 0.35
                base -= penalty
            else:
                base += effect_score(sub, depth + 1) * 0.85
    return base


def keyword_score(kws):
    s = 0.0
    for k in (kws or []):
        k = str(k)
        if k.startswith('heavy_armor:'):
            try:
                s += KEYWORD_VALUE['heavy_armor'] * int(k.split(':')[1])
            except (IndexError, ValueError):
                s += KEYWORD_VALUE['heavy_armor']
        else:
            s += KEYWORD_VALUE.get(k, 0.4)
    return s


def abilities_score(ab_ids, emap):
    """单位卡 abilities 里的每条特效。on_deploy/passive 都能吃到，按 trigger 打个折。"""
    s = 0.0
    for aid in (ab_ids or []):
        e = emap.get(str(aid))
        if not e:
            continue
        v = effect_score(e)
        trig = str(e.get('trigger', ''))
        # 主动技能要花指挥点，价值打折；被动/部署是白送的
        if trig == 'active':
            v *= 0.75
        s += v
    return s


def unit_value(c, emap):
    return (c.get('attack', 0) * UNIT_ATK_W
            + c.get('defense', 0) * UNIT_DEF_W
            + keyword_score(c.get('keywords'))
            + abilities_score(c.get('abilities'), emap))


def order_value(c, emap):
    e = emap.get(str(c.get('effect', '')))
    if e:
        return effect_score(e)
    # 老式 kind/power 卡
    k = str(c.get('kind', 'damage'))
    return EFFECT_BASE.get(k, 1.0) * float(c.get('power', 0) or 0)


def field_value(c, emap):
    """场地卡：abilities 里的 turn_start 特效，按持续回合数折算。

    `duration` 是「持续几回合」，但每次回合开始都会触发一次 → 总收益 ≈ 单次 × 回合数。
    打折 0.85/回合（越晚越不值钱：对手可能先解掉，而且 1 点费用在第 1 回合比第 4 回合值钱）。
    """
    dur = max(1, int(c.get('duration', 1) or 1))
    per = 0.0
    for aid in (c.get('abilities') or []):
        e = emap.get(str(aid))
        if e:
            per += effect_score(e)
    if per <= 0:
        return 0.0
    total = 0.0
    for i in range(dur):
        total += per * (0.85 ** i)
    return total


def value_of(c, emap):
    t = c.get('type')
    if t == 'unit':
        return unit_value(c, emap)
    if t == 'field':
        return field_value(c, emap)
    return order_value(c, emap)


def expected_of(c):
    cost = max(1, int(c.get('cost', 1) or 1))
    if c.get('type') == 'unit':
        return UNIT_BASE + UNIT_PER_COST * cost
    if c.get('type') == 'field':
        # 场地卡的数据样本太少（62 张、4 个费用档），沿用指令卡的斜率，
        # 但起点抬高一点（它有「每回合都触发」的复利）。
        return ORDER_BASE + ORDER_PER_COST * cost + 1.0
    return ORDER_BASE + ORDER_PER_COST * cost


def main():
    cards = load(CARDS, 'cards')
    effects = load(EFFECTS, 'effects')
    emap = {e['id']: e for e in effects}

    rows = []
    for c in cards:
        v = value_of(c, emap)
        ex = expected_of(c)
        rows.append({
            'id': c['id'], 'name': c.get('name', ''), 'type': c.get('type', ''),
            'cost': c.get('cost', 0), 'value': round(v, 2),
            'expected': round(ex, 2),
            'ratio': round(v / ex, 2) if ex else 0.0,
            'nation': c.get('nation', ''), 'element': c.get('element', ''),
        })

    if '--json' in sys.argv:
        print(json.dumps(rows, ensure_ascii=False, indent=1))
        return 0

    # 分档
    print('=' * 78)
    print('每费用档的平均 ratio（1.00 = 完全符合期望；>1.3 偏强，<0.7 偏弱）')
    print('=' * 78)
    for t in ('unit', 'order', 'field', 'counter'):
        sub = [r for r in rows if r['type'] == t and r['cost']]
        if not sub:
            continue
        print(f'\n--- {t} ---')
        bycost = {}
        for r in sub:
            bycost.setdefault(r['cost'], []).append(r)
        for cost in sorted(bycost):
            v = bycost[cost]
            rs = [x['ratio'] for x in v]
            print(f'  cost={cost}: n={len(v):3}  平均 ratio={statistics.mean(rs):5.2f}  '
                  f'范围 {min(rs):.2f}..{max(rs):.2f}')

    # 最离谱的
    print('\n' + '=' * 78)
    print('最离谱的 20 张（偏强）')
    print('=' * 78)
    for r in sorted(rows, key=lambda x: -x['ratio'])[:20]:
        print(f"  {r['ratio']:5.2f}  {r['id']:9} {r['name'][:16]:18} "
              f"{r['type']:7} cost={r['cost']} 值={r['value']:5.1f} 期望={r['expected']:5.1f}")

    print('\n' + '=' * 78)
    print('最离谱的 20 张（偏弱）')
    print('=' * 78)
    for r in sorted(rows, key=lambda x: x['ratio'])[:20]:
        print(f"  {r['ratio']:5.2f}  {r['id']:9} {r['name'][:16]:18} "
              f"{r['type']:7} cost={r['cost']} 值={r['value']:5.1f} 期望={r['expected']:5.1f}")

    # 汇总
    good = sum(1 for r in rows if 0.7 <= r['ratio'] <= 1.3)
    print(f'\n共 {len(rows)} 张卡：落在合理区间(0.7~1.3) {good} 张 '
          f'({good / len(rows) * 100:.1f}%)；偏强 {sum(1 for r in rows if r["ratio"] > 1.3)} 张；'
          f'偏弱 {sum(1 for r in rows if r["ratio"] < 0.7)} 张')
    return 0


if __name__ == '__main__':
    sys.exit(main())
