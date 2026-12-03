# -*- coding: utf-8 -*-
"""按 KARDS 官方 1662 张卡的实测锚点重新定价指令卡。

数据来自 tools/_kards/official_cards.json（diytool.kardsdecker.com 的官方卡库）。
把所有「单体纯伤害指令」挑出来排序，得到的真实锚点：

  伤害 → 花费（无限定的通用卡）
   1 → 0~1      （爆破 0 / 嗡嗡炸弹 1）
   2 → 0~2      （惩戒 0·2 多版本 / 国土警卫队 1）
   3 → 3        （来自人民 3）
   4 → 4        （炮火支援 4）
   5 → 2~5      （为了国王 2 限制坦克 / 惩戒 5）
   6 → 3        （铁锤 3 限制陆军）
   8 → 4        （斯大林管风琴 4，随机分配）

  → 通用单体伤害：cost ≈ 0.62 * power（3 伤 2 费、5 伤 3 费、6 伤 4 费）
  → 限定兵种时可以便宜 1 费（为了国王 5 伤 2 费、铁锤 6 伤 3 费）

  打总部：空中闪击 3 伤 3 费、KM俾斯麦 8 伤 10 费、炮艇出击 1 伤 1 费
  → cost ≈ 1.25 * power（1→1、2→2、3→3、4→5、5→6、8→10）

  全体伤害：虎虎虎 1 伤 2 费、惩戒 2 伤 5 费、地毯式轰炸 3 伤 7 费、冬季攻势 4 伤 7 费
  → cost ≈ 2 + 1.3 * power

  治疗/护盾：甜甜花酿鸡这类 1 费 3 点在本作已经是「1 费 = 1 张牌 + 1 点效果」的节奏，
  与 KARDS 的 1 费 2~3 点治疗一致，不再改。

用法：python tools/reprice_orders.py   （会直接改 tools/gen_orders.py 里的 cost）
"""
import io
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, 'tools', 'gen_orders.py')


def unit_cost(power):
    # 通用单体：KARDS 里 1 伤 1 费、2 伤 2 费、3 伤 3 费、4 伤 4 费、5 伤 5 费（惩戒）
    return max(1, min(8, power))


def hq_cost(power):
    # 打总部：1 伤 1 费（炮艇）、3 伤 3 费（空中闪击）、4 伤 5 费、8 伤 10 费（俾斯麦）
    return max(1, min(10, int(round(power * 1.25))))


def aoe_cost(power):
    # 全体：1 伤 2 费、2 伤 5 费、3 伤 7 费、4 伤 7 费
    return max(2, min(9, int(round(2 + (power - 1) * 1.6))))


def main():
    s = io.open(SRC, encoding='utf-8').read()
    lines = s.split('\n')
    out = []
    i = 0
    changed = 0
    while i < len(lines):
        line = lines[i]
        # 匹配 O('名字', '元素', 'kind', 'scope', value, cost,  ...
        m = re.match(r"^(\s*)O\('([^']+)', '([^']+)', '([^']+)', '([^']+)', (-?\d+), (\d+),", line)
        if not m:
            out.append(line)
            i += 1
            continue
        indent, name, elem, kind, scope, value, old_cost = m.groups()
        value = int(value)
        old_cost = int(old_cost)
        new_cost = old_cost
        if kind == 'damage':
            if scope == 'enemy_hq':
                new_cost = hq_cost(value)
            elif scope == 'all_enemy':
                new_cost = aoe_cost(value)
            else:
                new_cost = unit_cost(value)
        elif kind in ('suppress', 'deny_draw', 'bounce', 'mill'):
            new_cost = max(1, min(6, value + 1))
        elif kind == 'execute':
            new_cost = max(2, value + 2)
        elif kind in ('draw',):
            new_cost = max(1, value)          # KARDS：2 费抽 2
        elif kind == 'heal':
            new_cost = max(1, int(round(value * 0.5)))
        elif kind == 'shield':
            new_cost = max(1, int(round(value * 0.55)))
        elif kind == 'stat_mod':
            new_cost = max(1, int(round(value * 0.55)))
        elif kind == 'ramp':
            new_cost = max(0, value - 1)
        elif kind == 'summon':
            new_cost = max(2, value + 1)
        if new_cost != old_cost:
            changed += 1
            # 用长度不变的定点替换：把「value, cost」这一段整体重写
            old_seg = '%s, %d, %d,' % (m.group(5), value, old_cost)
            # m.group(5) 是 scope 文本，重新按位置裁
            seg = line[m.end(5):]
            idx = seg.index(',')                 # value 起点
            head = line[:m.end(5) + idx]
            line = '%s, %d, %d,' % (head, value, new_cost)
        out.append(line)
        i += 1
    io.open(SRC, 'w', encoding='utf-8', newline='\n').write('\n'.join(out))
    print('重定价 %d 条指令卡' % changed)


if __name__ == '__main__':
    main()
