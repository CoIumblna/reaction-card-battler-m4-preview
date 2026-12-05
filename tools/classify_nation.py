# -*- coding: utf-8 -*-
"""国家（nation）分类器：给七圣召唤 659 张卡各定一个所属国。

七国：mondstadt 蒙德 / liyue 璃月 / inazuma 稻妻 / sumeru 须弥 /
      fontaine 枫丹 / natlan 纳塔 / snezhnaya 至冬

规则（按 docs/七国流派设计.md §8.2）：
  1. 角色牌：原 camp 直接映射（魔物按剧情归国）。**固定，不参与配额平衡。**
  2. 装备牌：文本里有「牌组中包含 XX」的，跟着 XX 的国走。**固定。**
  3. 其余（事件/支援/通用装备）：按效果文本语义算出**候选国列表**，
     再按配额贪心分配 —— 每张卡落到「当前最缺卡、且语义匹配」的国，
     保证七国卡量不会因为「造成伤害」这类高频词全堆到纳塔。

产出 tools/_gcg/nations.json：{ "卡名": "nation_id" }
"""
import io
import json
import os
import re
from collections import Counter, defaultdict

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GCG = os.path.join(ROOT, 'tools', '_gcg', 'cards_parsed.json')
OUT = os.path.join(ROOT, 'tools', '_gcg', 'nations.json')

NATIONS = ['mondstadt', 'liyue', 'inazuma', 'sumeru', 'fontaine', 'natlan', 'snezhnaya']
NATION_CN = {'mondstadt': '蒙德', 'liyue': '璃月', 'inazuma': '稻妻',
             'sumeru': '须弥', 'fontaine': '枫丹', 'natlan': '纳塔',
             'snezhnaya': '至冬'}

CAMP_MAP = {
    '蒙德': 'mondstadt', '璃月': 'liyue', '稻妻': 'inazuma', '须弥': 'sumeru',
    '枫丹': 'fontaine', '纳塔': 'natlan',
    '愚人众': 'snezhnaya', '挪德卡莱': 'snezhnaya',
    '镀金旅团': 'sumeru', '寰宇劫灭': 'snezhnaya',
}

# 魔物按剧情/出没地归国
MONSTER_NATION = {
    '丘丘岩盔王': 'mondstadt', '丘丘水行游侠': 'mondstadt',
    '千年珍珠骏麟': 'inazuma', '吞星之鲸': 'fontaine',
    '圣骸毒蝎': 'sumeru', '圣骸牙兽': 'sumeru', '圣骸角鳄': 'sumeru',
    '圣骸飞蛇': 'sumeru', '实验性场力发生装置': 'fontaine',
    '无相之冰': 'snezhnaya', '无相之水': 'fontaine', '无相之雷': 'inazuma',
    '水形幻人': 'fontaine', '深渊使徒·激流': 'snezhnaya',
    '深渊咏者·渊火': 'snezhnaya', '深渊咏者·紫电': 'snezhnaya',
    '灵觉隐修的迷者': 'natlan', '特瓦林': 'mondstadt',
    '纯水精灵·洛蒂娅': 'fontaine', '翠翎恐蕈': 'sumeru',
    '若陀龙王': 'liyue', '蚀灭的源焰之主': 'natlan',
    '贪食匿叶龙山王': 'sumeru', '金焰绒翼龙暴君': 'natlan',
    '铁甲熔火帝皇': 'natlan', '阿佩普的绿洲守望者': 'sumeru',
    '雷音权现': 'inazuma', '魔偶剑鬼': 'inazuma', '黄金王兽': 'liyue',
    '黑蛇骑士·摧岩之钺': 'liyue', '黑蛇骑士·斩风之剑': 'mondstadt',
    # camp 为空的角色
    '流浪者': 'inazuma',
}

# 语义规则：(正则, 国家)。命中即进入候选列表（一个卡可以有多个候选）。
# 优先级 = 列表顺序，配额分配时优先给排在前面的候选国的相对缺口。
SEMANTIC_RULES = [
    (r'造成\s*\d+\s*点伤害|穿透伤害|攻击力\s*\+\s*\d|伤害\s*\+\s*\d|消灭', 'natlan'),
    (r'治疗|恢复\s*\d+\s*点生命|护盾|生命之契|弃置(?:对方|对手)|牌库顶', 'fontaine'),
    (r'抓\s*\d+\s*张|抽\s*\d+\s*张|生成|召唤|获得「|冒险|挑选', 'sumeru'),
    (r'冻结|眩晕|无法(?:行动|移动|攻击)|压制|攻击力\s*-\s*\d|降低', 'snezhnaya'),
    (r'切换|移动到|闪击|快速行动|出战|换位', 'mondstadt'),
    (r'指挥点|费用|防御力\s*\+\s*\d|护甲|减伤', 'liyue'),
    (r'充能|额外行动|连击|立即行动|重置', 'inazuma'),
]

OWNER_RE = re.compile(r'牌组中包含(.+?)[，,。）)]')


def fixed_nation(card, char_nation):
    """返回 (nation, how) 或 (None, None)。"""
    name = card['name']
    kind = card['kind']
    text = (card.get('effect_text') or '') + ' ' + (card.get('tags') or '')

    if kind == '角色牌':
        camp = (card.get('camp') or '').split(',')[0]
        if camp in CAMP_MAP:
            return CAMP_MAP[camp], 'camp'
        if name in MONSTER_NATION:
            return MONSTER_NATION[name], 'monster'
        return None, None

    if kind == '装备牌':
        m = OWNER_RE.search(text)
        if m:
            who = m.group(1).strip()
            for cand in (who, who.replace('·', '')):
                if cand in char_nation:
                    return char_nation[cand], 'owner'
    return None, None


def candidates_of(card):
    text = (card.get('effect_text') or '') + ' ' + (card.get('tags') or '')
    hits = []
    for pat, nat in SEMANTIC_RULES:
        if nat not in hits and re.search(pat, text):
            hits.append(nat)
    return hits


def main():
    cards = json.load(io.open(GCG, encoding='utf-8'))

    char_nation = {}
    for c in cards:
        if c['kind'] == '角色牌':
            nat, _ = fixed_nation(c, {})
            if nat:
                char_nation[c['name']] = nat

    result = {}
    how = Counter()
    counts = Counter()

    # 第 0 轮：**真实归属优先**（tools/_gcg/nations_real.json，由 raw.json 的
    # 阵营字段 / 场地地名表 / 「牌组中包含XX」的持有者 / 原生元素推出，
    # 见 classify_real.py）。用户要求：地区/武器也有真实国家，不再语义配额。
    real_path = os.path.join(ROOT, 'tools', '_gcg', 'nations_real.json')
    import os as _os
    if _os.path.exists(real_path):
        real = json.load(io.open(real_path, encoding='utf-8'))
        for c in cards:
            nm = c['name']
            if nm in real and nm not in result:
                result[nm] = real[nm]
                counts[real[nm]] += 1
                how['real'] += 1
        rest = [c for c in cards if c['name'] not in result]
        print('真实归属：%d 张' % how['real'])

    # 第 1 轮：固定的先落
    rest = []
    for c in cards:
        nat, src = fixed_nation(c, char_nation)
        if nat:
            result[c['name']] = nat
            how[src] += 1
            counts[nat] += 1
        else:
            rest.append(c)

    # 第 2 轮：配额贪心。目标 = 剩下的卡平均分给七国。
    target = len(rest) / float(len(NATIONS))
    for c in rest:
        cands = candidates_of(c)
        if not cands:
            cands = list(NATIONS)
            how['fallback'] += 1
        else:
            how['semantic'] += 1
        # 选「当前超出目标最少」的候选国（缺口最大者）
        best = cands[0]
        best_gap = -1e9
        for n in cands:
            gap = target - counts[n]
            if gap > best_gap + 1e-6:
                best_gap = gap
                best = n
        result[c['name']] = best
        counts[best] += 1

    io.open(OUT, 'w', encoding='utf-8', newline='\n').write(
        json.dumps(result, ensure_ascii=False, indent=1) + '\n')

    print('分类完成：%d 张' % len(result))
    print('来源：', dict(how))
    print()
    by_kind = defaultdict(Counter)
    for c in cards:
        by_kind[c['kind']][result[c['name']]] += 1
    kinds = ['角色牌', '事件牌', '支援牌', '装备牌']
    print('%-6s' % '国家', ''.join('%-8s' % k for k in ['角色', '事件', '支援', '装备', '合计']))
    for n in NATIONS:
        row = [by_kind[k][n] for k in kinds]
        print('%-6s' % NATION_CN[n], ''.join('%-8d' % v for v in row), sum(row))
    print('%-6s' % '合计', ''.join('%-8d' % len([c for c in cards if c['kind'] == k])
                                 for k in kinds), len(cards))


if __name__ == '__main__':
    main()
