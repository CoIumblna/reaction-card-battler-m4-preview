# -*- coding: utf-8 -*-
"""交付报告用的只读统计：desc 与 effect 一致性、武器/食物分类、牌组主题、销项核对。

不写任何数据文件，只打印/汇总，供 docs/m4-数据整修交付报告.md 引用。
"""
import glob
import json
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def load(p):
    with open(os.path.join(ROOT, p), encoding='utf-8') as f:
        return json.load(f)


CARDS = {c['id']: c for c in load('data/tables/cards.json')['cards']}
EFFECTS = {e['id']: e for e in load('data/tables/effects.json')['effects']}

WEAPON = ('剑', '刀', '枪', '弓', '法器', '长柄', '书', '刃', '锤', '斧', '玉')
FOOD = ('料理', '烤', '汤', '饼', '肉', '酒', '茶', '饭', '面', '蛋', '鱼', '果',
        '茶点', '宴', '食', '酿', '糕', '糖', '奶茶', '仙跳墙')


def kinds_of(card):
    out = []
    eids = list(card.get('abilities') or [])
    if card.get('effect'):
        eids.append(str(card['effect']))
    for a in eids:
        e = EFFECTS.get(a)
        if not e:
            continue
        out.append(e.get('kind', ''))
        for sub in (e.get('also') or []) if isinstance(e.get('also'), list) else (
                [e.get('also')] if isinstance(e.get('also'), dict) else []):
            if isinstance(sub, dict):
                out.append('also:' + str(sub.get('kind', '')))
    return out


def main():
    print('=' * 60)
    print('规模：cards=%d effects=%d' % (len(CARDS), len(EFFECTS)))
    print('带 also（代价/复合）的卡：',
          sum(1 for c in CARDS.values() if c.get('abilities')
              and any((EFFECTS.get(a, {}).get('also')) for a in c['abilities'])))
    print('=' * 60)

    # --- 武器 / 食物 分类审计
    print('\n## 武器类（名字含 ' + '/'.join(WEAPON) + '）')
    w = [c for c in CARDS.values() if any(k in c['name'] for k in WEAPON)]
    for c in sorted(w, key=lambda x: x['id']):
        print('  %-10s %-14s %-6s kinds=%s | %s' % (
            c['id'], c['name'], c['type'], kinds_of(c), c['desc'][:40]))
    print('  小计 %d' % len(w))

    print('\n## 食物类（名字含 ' + '/'.join(FOOD) + '）')
    f = [c for c in CARDS.values() if any(k in c['name'] for k in FOOD)]
    for c in sorted(f, key=lambda x: x['id']):
        print('  %-10s %-14s %-6s kinds=%s | %s' % (
            c['id'], c['name'], c['type'], kinds_of(c), c['desc'][:40]))
    print('  小计 %d' % len(f))

    # --- 牌组主题
    print('\n## 牌组')
    for p in sorted(glob.glob(os.path.join(ROOT, 'data/decks/*.json'))):
        d = load(os.path.relpath(p, ROOT).replace('\\', '/'))
        n = sum(x['count'] if 'count' in x else 1 for x in d['cards'])
        devs = [x['id'] for x in d['cards'] if str(x['id']).startswith('dev_')]
        nxs = [x['id'] for x in d['cards'] if str(x['id']).startswith('nx')]
        print('  %-20s %-10s %-10s %2d 张 dev=%s nx=%d' % (
            os.path.basename(p), d['name'], d['nation'], n, devs or '-', len(nxs)))


if __name__ == '__main__':
    main()
