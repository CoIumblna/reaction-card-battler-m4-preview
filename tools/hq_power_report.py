#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""总部技能 / 流派技能 强度体检（每点指挥点换多少力量分）。

为什么单独一个脚本：`card_value.py` 只评卡牌，总部技能和流派技能在
effects.json 里是另一种条目（trigger=active / turn_start），从来没人量化过。
用户说「蒙德动一步就加攻击力太恐怖」「平衡一下总部技能强度」——
那就得先有一张表能横向比，而不是凭感觉改。

口径：
  力量分 = Σ EFFECT_BASE[kind] × value × 命中单位数
  · 单目标技能按 1 个单位算；all_friendly / all_enemy 按 2、3、4 个单位各算一档
  · stat_mod(attack) 按 0.8/点；一次 +1 攻「当场」只值 0.8，但**
    它是永久的**，实际每次攻击都多吃 1 点。所以另给一列「永久系数」：
    永久加攻折算 ×2.0（一个单位平均再打 2 次），临时/一次性效果 ×1.0。
  每点指挥点 = 力量分 / cost。健康带取 1.6 ~ 3.0。
  cost=0 → 只记「每回合固定收益」，不除零。

用法：python tools/hq_power_report.py [--json]
"""
import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
EFFECTS = os.path.join(ROOT, 'data', 'tables', 'hqs.json')

# 与 card_value.py 同源（那边是卡牌的估价表，这里复用同一套系数才可比）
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
AREA_SCOPE = {'all_friendly', 'all_enemy', 'all_unit', 'all_units'}
PERMANENT_KINDS = {'stat_mod'}
PERMANENT_MULT = 2.0


def load():
    with open(EFFECTS, encoding='utf-8') as f:
        return json.load(f)


def scope_count(scope, n):
    return n if scope in AREA_SCOPE else 1


def one_part(p, n):
    kind = str(p.get('kind', ''))
    val = float(p.get('value', 1) or 0)
    if kind == 'summon':
        val = float(p.get('value', 1) or 1)
    base = EFFECT_BASE.get(kind, 1.0)
    # 【临时 vs 永久】写 duration 的 stat_mod 是「鼓舞」：只在 N 回合内 +攻，
    # 不参与永久滚雪球，所以不给 ×2.0 的永久系数。七国 payoff 已全部改成这一种。
    temp = bool(p.get('duration'))
    mult = PERMANENT_MULT if (kind in PERMANENT_KINDS and not temp) else 1.0
    cnt = scope_count(str(p.get('scope', '')), n)
    return base * val * mult * cnt


def total(p, n):
    s = one_part(p, n)
    for sub in (p.get('also') or []):
        if isinstance(sub, dict):
            s += one_part(sub, n)
    return s


def main():
    as_json = '--json' in sys.argv
    d = load()
    rows = []
    for h in d.get('hqs', []):
        for ab in h.get('abilities', []):
            rows.append((h.get('nation', ''), h.get('id', ''), ab))
    # 直接扫 effects.json 里所有 active / turn_start 技能（总部与流派都在这儿）
    eff_path = os.path.join(ROOT, 'data', 'tables', 'effects.json')
    with open(eff_path, encoding='utf-8') as f:
        eff = json.load(f)
    by_id = {}
    for e in eff.get('effects', []):
        by_id[e.get('id', '')] = e
    out = []
    for nation, hq, ab in rows:
        e = by_id.get(ab)
        if not e:
            continue
        cost = e.get('cost', None)
        name = e.get('name', ab)
        for n in (2, 3, 4):
            p = total(e, n)
            per = (p / cost) if isinstance(cost, (int, float)) and cost > 0 else None
            out.append({
                'nation': nation, 'hq': hq, 'id': ab, 'name': name,
                'cost': cost, 'units': n, 'power': round(p, 2),
                'per_energy': (round(per, 2) if per is not None else None),
                'trigger': e.get('trigger', ''),
            })
    if as_json:
        print(json.dumps(out, ensure_ascii=False, indent=1))
        return
    # 按 3 单位档、每费降序
    print('%-11s %-20s %-14s %-5s %-6s %-7s %s' % ('nation', 'id', 'name', 'cost', 'units', 'power', 'per_energy'))
    base = [r for r in out if r['units'] == 3]
    for r in sorted(base, key=lambda x: (-(x['per_energy'] or 0))):
        pe = r['per_energy']
        flag = ''
        if pe is not None:
            if pe > 3.0:
                flag = '  <<< 偏强'
            elif pe < 1.2:
                flag = '  <<< 偏弱'
        print('%-11s %-20s %-14s %-5s %-6s %-7s %s%s' % (
            r['nation'], r['id'], r['name'], r['cost'], r['units'], r['power'],
            ('%.2f' % pe) if pe is not None else 'passive', flag))
    print()
    print('== 全域技能（all_friendly / all_enemy）随单位数缩放 ==')
    for rid in sorted({r['id'] for r in out}):
        rs = [r for r in out if r['id'] == rid]
        if len(rs) < 2:
            continue
        if rs[0]['power'] == rs[-1]['power']:
            continue
        print('  %-20s %-14s ' % (rid, rs[0]['name']), end='')
        for r in rs:
            pe = r['per_energy']
            print('n=%d:%s(%s) ' % (r['units'], r['power'], ('%.1f/费' % pe) if pe is not None else '被动'), end='')
        print()


if __name__ == '__main__':
    main()
