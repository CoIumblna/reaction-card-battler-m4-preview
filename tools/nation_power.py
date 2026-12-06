# -*- coding: utf-8 -*-
"""按国家给单位做「力量微调」：弱国 +1 属性、强国 -1 属性。

【一次性脚本，别在调平衡时反复跑】它直接改 cards.json 里 80 张 3~5 费单位的
attack/defense，跑两次就会叠两次。当前 DELTA 是按 2026-12-06 的七国矩阵
（蒙德 26% / 须弥 33% / 枫丹 39% vs 璃月 63% / 稻妻 66%）定的一次性补偿；
现在七国已经拉平到 44%~60%，再跑会把天平推翻。留在这里是为了让后人
知道「我当时是怎么按国家补的」，不是常规工具。

只动「常见牌」（limit >= 2）的 3~5 费单位，因为牌组主要靠这些填曲线；
低费/高费单位动一下影响太小或太随机。
"""
import io, json, os, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
P = os.path.join(ROOT, 'data', 'tables', 'cards.json')
DELTA = {
    'mondstadt': +1, 'sumeru': +1, 'fontaine': +1,
    'inazuma': -1, 'liyue': -1, 'snezhnaya': -1, 'natlan': 0,
}


def main():
    d = json.load(io.open(P, encoding='utf-8'))
    n = 0
    for c in d['cards']:
        if c['type'] != 'unit':
            continue
        nat = c.get('nation', '')
        dv = DELTA.get(nat, 0)
        if dv == 0 or int(c.get('limit', 4)) < 2:
            continue
        if not (3 <= int(c['cost']) <= 5):
            continue
        if dv > 0:
            c['defense'] = int(c['defense']) + 1
        else:
            # 削的时候优先削防御，防御到 1 才削攻击
            if int(c['defense']) > 1:
                c['defense'] = int(c['defense']) - 1
            elif int(c['attack']) > 1:
                c['attack'] = int(c['attack']) - 1
            else:
                continue
        n += 1
    io.open(P, 'w', encoding='utf-8', newline='\n').write(
        json.dumps(d, ensure_ascii=False, indent='\t') + '\n')
    print('adjusted %d units' % n)


if __name__ == '__main__':
    main()
