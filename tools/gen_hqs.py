# -*- coding: utf-8 -*-
"""生成 7 张国家专属总部，写进 data/tables/hqs.json。

规则（用户要求）：
  * 每个国家 1 张，总部必须属于主国；
  * 总部要有该国特色（对应 docs/七国流派设计.md §1–§7）；
  * **7 张国家总部防御统一 20**：防御 18~24 等于开局就决定了胜负
    （60 局矩阵实测：24 防的璃月平均 60%+、18 防的稻妻 45%），
    国家的强弱应该来自机制，不该来自开局血量；
  * abilities = 招牌技能 + 流派 A + 流派 B（UI 顶栏的两个按键读 style_a/style_b）；
  * 老总部 hq_default 保留（给「无国籍」的测试/兜底用）。

用法：python tools/gen_hqs.py
"""
import io
import json
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DATA = os.path.join(ROOT, 'data', 'tables')

# (id, 名字, 国家, 元素, 防御, 技能 id 列表, 说明)
HQS = [
    ('hq_nat_mondstadt', '西风大教堂', 'mondstadt', 'wind', 20, ['hq_mondstadt', 'nat_mondstadt_a', 'nat_mondstadt_b'],
     '20 点防御。招牌技能（1 点，每回合一次）：一个友军单位攻击力 +2（本场永久）。'),
    ('hq_nat_liyue', '玉京台', 'liyue', 'geo', 20, ['hq_liyue', 'nat_liyue_a', 'nat_liyue_b'],
     '20 点防御。被动：我方每 2 个回合开始时获得 1 点指挥点。'),
    ('hq_nat_inazuma', '天守阁', 'inazuma', 'lightning', 20, ['hq_inazuma', 'nat_inazuma_a', 'nat_inazuma_b'],
     '20 点防御。招牌技能（2 点，每回合一次）：对 1 个敌方单位造成 3 点伤害。'),
    ('hq_nat_sumeru', '净善宫', 'sumeru', 'geo', 20, ['hq_sumeru', 'nat_sumeru_a', 'nat_sumeru_b'],
     '20 点防御。招牌技能（0 点，每回合一次）：抽 1 张牌。'),
    ('hq_nat_fontaine', '沫芒宫', 'fontaine', 'water', 20, ['hq_fontaine', 'nat_fontaine_a', 'nat_fontaine_b'],
     '20 点防御。招牌技能（1 点，每回合一次）：恢复全体友军 1 点生命。'),
    ('hq_nat_natlan', '圣火竞技场', 'natlan', 'fire', 20, ['hq_natlan', 'nat_natlan_a', 'nat_natlan_b'],
     '20 点防御。被动：我方每 2 个回合开始时，一个友军单位攻击力 +1。'),
    ('hq_nat_snezhnaya', '冬宫', 'snezhnaya', 'ice', 20, ['hq_snezhnaya', 'nat_snezhnaya_a', 'nat_snezhnaya_b'],
     '20 点防御。招牌技能（1 点，每回合一次）：压制 1 个敌方单位 1 回合。'),
    # 老总部保留：给 M1/M2 的测试与「不选国家」的兜底用
    ('hq_default', '联合指挥部', 'mondstadt', 'none', 20, [],
     '最朴素的总部：20 点防御，没有任何特效。测试与兜底用。'),
]

# 总部技能（写进 effects.json 由 gen_cards.py 负责；这里只声明数据侧引用）
OUT = {
    'schema_version': 2,
    '_note': '总部卡（HQ）。每套牌组必须且只能带 1 张，不进牌库、不抽上手，开局自动部署到己方支援线 0 号格。'
             '开场显示在支援线最左侧，被打掉就输。nation = 所属国，组卡时总部必须属于主国。'
             'hq_default 是 M1/M2 测试与兜底用的无特效总部。',
    'hqs': [],
}

for (hid, name, nation, element, dfn, abilities, desc) in HQS:
    OUT['hqs'].append({
        'id': hid, 'name': name, 'type': 'hq', 'nation': nation,
        'element': element, 'defense': dfn, 'abilities': abilities, 'desc': desc,
    })

path = os.path.join(DATA, 'hqs.json')
with io.open(path, 'w', encoding='utf-8', newline='\n') as f:
    f.write(json.dumps(OUT, ensure_ascii=False, indent='\t') + '\n')
print('hqs.json: %d 张总部' % len(OUT['hqs']))
for h in OUT['hqs']:
    print('  %-22s %-6s %-10s %d 防 %s' % (h['id'], h['nation'], h['name'], h['defense'],
                                          ','.join(h['abilities']) or '-'))
