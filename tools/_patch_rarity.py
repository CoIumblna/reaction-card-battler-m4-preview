# -*- coding: utf-8 -*-
"""给卡池加 KARDS 稀有度（standard/limited/special/elite），并据此定同名卡上限。

KARDS 的规则是「同名卡能带几张」由稀有度决定：
  Standard（标准）4 张 / Limited（限定）3 张 / Special（特殊）2 张 / Elite（精英）1 张
用户 m13013 明确要求照这个来。

稀有度按「相对强度」排：费用 + 技能数 + 词条数 的加权分，取分位段。
基础卡（BASE_*）保持原本的语义化稀有度（火树/龙王精英、轰炸机/忍犬特殊、战斗机限定），
因为 deck_build_test 依赖「有 limit 1 的卡」「有 limit 2 的卡」这两类样本存在。

跑法：python tools/_patch_rarity.py   （一次性；直接改 gen_cards.py 的源码文本）
"""
import io
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GEN = os.path.join(ROOT, 'tools', 'gen_cards.py')

HEAD = '''# ============================================================ 稀有度
# KARDS 的「同名卡能带几张」由稀有度决定，用户要求照搬：
#   Standard 标准 4 张 / Limited 限定 3 张 / Special 特殊 2 张 / Elite 精英 1 张
RARITY_LIMIT = {'standard': 4, 'limited': 3, 'special': 2, 'elite': 1}
RARITY_NAME = {'standard': '标准', 'limited': '限定', 'special': '特殊', 'elite': '精英'}
RARITY_ORDER = ['standard', 'limited', 'special', 'elite']
# 基础卡按语义固定稀有度（不要让分位算法把它们挪走）
BASE_RARITY = {
    'fire_tree': 'elite', 'ret': 'elite',
    'bomber': 'special', 'dog': 'special',
    'fighter': 'limited',
}


def strength_of(c):
    """相对强度分：费用为主，技能与词条为辅。指令卡只看费用。"""
    s = float(c.get('cost', 1))
    if c.get('type') == 'unit':
        s += 0.55 * len(c.get('abilities', []))
        s += 0.30 * len(c.get('keywords', []))
        s += 0.15 * int(c.get('attack', 0))
    return s


def assign_rarity(cards):
    """按强度分位段给每张卡定稀有度，并回写 limit / count。"""
    ranked = sorted(cards, key=strength_of, reverse=True)
    n = len(ranked)
    n_elite = max(4, int(round(n * 0.09)))
    n_special = max(6, int(round(n * 0.17)))
    n_limited = max(8, int(round(n * 0.25)))
    for i, c in enumerate(ranked):
        if i < n_elite:
            r = 'elite'
        elif i < n_elite + n_special:
            r = 'special'
        elif i < n_elite + n_special + n_limited:
            r = 'limited'
        else:
            r = 'standard'
        c['rarity'] = BASE_RARITY.get(c['id'], r)
        c['limit'] = RARITY_LIMIT[c['rarity']]
        # 预置张数不能超过上限（gen_decks 会按 limit 再收一遍）
        c['count'] = min(int(c.get('count', 1)), c['limit'])
    return cards

'''

TAIL_MARK = '\ndef main():\n'


def main():
    with io.open(GEN, encoding='utf-8') as f:
        src = f.read()
    if 'RARITY_LIMIT' in src:
        print('已经打过补丁，跳过')
        return
    # 1) 在 def main 之前插入稀有度工具
    idx = src.index(TAIL_MARK)
    src = src[:idx] + '\n' + HEAD + src[idx:]
    # 2) main 里在 dump 之前调用 assign_rarity
    anchor = "    # 统一填单位的 desc\n"
    assert anchor in src, '找不到 desc 填写锚点'
    src = src.replace(anchor,
                      "    # 稀有度决定同名卡上限（KARDS 规则 4/3/2/1 张）\n"
                      "    assign_rarity(cards)\n\n" + anchor, 1)
    # 3) 旧的写死 limit 全部删掉（交给 assign_rarity）
    src = src.replace("            'limit': 2 if cost >= 6 else 3,\n", "")
    src = src.replace("            'limit': 4, 'effect': eid,\n", "            'effect': eid,\n")
    src = src.replace("            'limit': 3,\n", "")
    src = src.replace("        limit = BASE_LIMITS.get(cid, 4)\n",
                      "        limit = RARITY_LIMIT[BASE_RARITY.get(cid, 'standard')]\n")
    src = src.replace("        'count': 2, 'desc': desc, 'src': src,\n        'url': 'https://wiki.biligame.com/ys/' + _q('卡牌：' + gcg_name),\n        'limit': 4,\n",
                      "        'count': 2, 'desc': desc, 'src': src,\n        'url': 'https://wiki.biligame.com/ys/' + _q('卡牌：' + gcg_name),\n")
    # 4) 输出里报告稀有度分布
    src = src.replace("    print('费用分布:', dict(sorted(costs.items())))",
                      "    print('费用分布:', dict(sorted(costs.items())))\n"
                      "    rd = {}\n"
                      "    for c in cards:\n"
                      "        rd[c['rarity']] = rd.get(c['rarity'], 0) + 1\n"
                      "    print('稀有度分布:', {k: rd[k] for k in RARITY_ORDER if k in rd})")
    with io.open(GEN, 'w', encoding='utf-8', newline='\n') as f:
        f.write(src)
    print('gen_cards.py 已加稀有度支持')


if __name__ == '__main__':
    main()
