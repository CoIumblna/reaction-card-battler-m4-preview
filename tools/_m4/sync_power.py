# -*- coding: utf-8 -*-
# ⚠ 一次性迁移脚本（M4 数据整改已执行完毕）：重跑会把 cards.json 的 power 再次对齐写入，不要再运行；仅留档。见 tools/_m4/README.md。
"""把 cards.json 的 power 字段对齐到 effects.json 的主 effect value。

背景：`tools/lore_check.gd` 的「检查 6」报「power vs effect.value 不一致 N 张」。
运行时结算只读 effects.json 的 value（`_apply_one_effect`），
但 `power` 是 UI（CardView 右下角数字）和 AI 估值的输入，卡面右边那串数字
跟实际结算对不上，同样是「卡面与结算不符」。

口径（与 lore_check 一致）：主 effect = 卡的第一条 abilities/effect；
只处理 power 与主 effect.value 都是正数、且 desc 里出现的数字确实包含
effect.value（= 卡面文字站在 effect 这边）的卡 —— 也就是 lore_check 的「①」类。
「③」类（desc 无数字 / 数字是 also 的第二段）不动，避免把卡面写反。

用法：python tools/_m4/sync_power.py           # 只报告
      python tools/_m4/sync_power.py --write   # 落盘
"""
import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
CARDS_P = os.path.join(ROOT, 'data', 'tables', 'cards.json')
EFFECTS_P = os.path.join(ROOT, 'data', 'tables', 'effects.json')


def load(p):
    with open(p, encoding='utf-8') as f:
        return json.load(f)


def save(p, d):
    with open(p, 'w', encoding='utf-8', newline='\n') as f:
        f.write(json.dumps(d, ensure_ascii=False, indent=2) + '\n')


def numbers_in(s):
    out, cur = [], ''
    for ch in s:
        if ch.isdigit():
            cur += ch
        elif cur:
            out.append(int(cur))
            cur = ''
    if cur:
        out.append(int(cur))
    return out


def main():
    write = '--write' in sys.argv
    cd = load(CARDS_P)
    cards = cd['cards']
    effs = {e['id']: e for e in load(EFFECTS_P)['effects']}
    fixed, ambiguous = [], []
    for c in cards:
        if 'power' not in c:
            continue
        ids = list(c.get('abilities') or [])
        if c.get('effect'):
            ids.append(str(c['effect']))
        if not ids:
            continue
        e0 = effs.get(str(ids[0]))
        if not isinstance(e0, dict) or e0.get('value') is None:
            continue
        pw, v = int(c.get('power', 0)), int(e0.get('value', 0))
        if pw == v:
            continue
        # 复合卡：主 effect 是收尾的「挂状态」（mark / smoke / deny_draw），
        # 卡面标题数字其实在 also 那一段（立案 + 3 点伤害 → 卡面写 3）。
        also = e0.get('also')
        if isinstance(also, dict):
            also = [also]
        headline = None
        if str(e0.get('kind', '')) == 'mark':
            for sub in (also or []):
                if isinstance(sub, dict) and str(sub.get('kind', '')) == 'verdict':
                    headline = int(sub.get('value', 0))
        if headline is not None:
            fixed.append((c['id'], pw, headline))
            c['power'] = headline
            continue
        nums = numbers_in(str(c.get('desc', '')))
        if v in nums and pw not in nums:
            fixed.append((c['id'], pw, v))
            c['power'] = v
            continue
        # ③ 类：desc 里两个数字都出现（多段效果）。主 effect 是「数值型」时，
        # 卡面右边那个大数字就该是主效果的 value —— 抽 2 张牌 / 攻击力 +3 / 恢复 5 点。
        # 主 effect 是 summon / smoke / deny_draw 这类「无数值」的 kind 时不动。
        if str(e0.get('kind', '')) in ('draw', 'stat_mod', 'heal', 'damage', 'shield',
                                       'ramp', 'mill', 'suppress', 'seal', 'bounce',
                                       'execute', 'reduce_damage', 'element_shift'):
            fixed.append((c['id'], pw, v))
            c['power'] = v
        else:
            ambiguous.append((c['id'], pw, v))
    print('power 对齐（①类，desc 数字 = effect.value）：%d 张' % len(fixed))
    for x in fixed[:400]:
        print('  %-14s power %d -> %d' % x)
    print('跳过（③类 ambiguous，需人工看）：%d 张' % len(ambiguous))
    for x in ambiguous[:80]:
        print('  %-14s power=%d effect=%d' % x)
    if write:
        save(CARDS_P, cd)
        print('已写回 %s' % CARDS_P)


if __name__ == '__main__':
    main()
