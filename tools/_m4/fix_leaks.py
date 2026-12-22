# -*- coding: utf-8 -*-
# ⚠ 一次性迁移脚本（M4 数据整改已执行完毕）：重跑会重写 desc / effect，不要再运行；仅留档。见 tools/_m4/README.md。
"""补修 leak_check 抓到的 7 处「实装了但卡面没写 / 数值对不上」。

只动 desc 与两处 effect 结构，不动数值平衡（g065 把叠成 3 的减伤收敛成卡面写的 2）。
"""
import json
import os

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
CP = os.path.join(ROOT, 'data/tables/cards.json')
EP = os.path.join(ROOT, 'data/tables/effects.json')

cards_raw = json.load(open(CP, encoding='utf-8'))
effs_raw = json.load(open(EP, encoding='utf-8'))
C = {c['id']: c for c in cards_raw['cards']}
E = {e['id']: e for e in effs_raw['effects']}

CARD_DESC = {
    # o031 rc3 = ramp 1 + also{heal 2 friendly_hq}
    'o031': '本回合获得 1 点指挥点，我方总部恢复 2 点生命。',
    # o040 bc84 = stat_mod +4 + also{smoke 1}
    'o040': '使 1 个友军单位攻击力 +4，并使它进入烟幕（下一次攻击不触发反击）。',
    # o041 bc85 = stat_mod +4 + also{draw 1}
    'o041': '使 1 个友军单位攻击力 +4，并抽 1 张牌。',
    # o065 bc86 = stat_mod +4 + also{reset_action 1}
    'o065': '使 1 个友军单位攻击力 +4，并令该单位重新蓄势。',
    # g016 = 被动攻击力+2 / 部署召唤极寒的冰枪 / 攻击后抽 1（每场一次）
    'g016': '被动：本单位攻击力 +2。 部署：召唤 1 个 1/2 的极寒的冰枪。 攻击后：抽 1 张牌（每场战斗一次）。',
    # g065 = passive reduce_damage 2（收敛后）+ passive 攻击力 +1
    'g065': '被动：本单位受到的伤害减 2，攻击力 +1。',
    # g069 漏写 extra:suppress
    'g069': '部署：对1个敌方单位造成2点冰伤害并压制它 被动：使该单位攻击力 +1，并为全体友军恢复1点生命，并召唤1个1/2的临事场域。',
}

EFF_DESC = {
    'rc3': '本回合获得 1 点指挥点，我方总部恢复 2 点生命。',
    'bc84': '使 1 个友军单位攻击力 +4，并使它进入烟幕（下一次攻击不触发反击）。',
    'bc85': '使 1 个友军单位攻击力 +4，并抽 1 张牌。',
    'bc86': '使 1 个友军单位攻击力 +4，并令该单位重新蓄势。',
}

for cid, desc in CARD_DESC.items():
    C[cid]['desc'] = desc
for eid, desc in EFF_DESC.items():
    E[eid]['desc'] = desc

# g016 的两个技能 desc 也要跟卡面一致
E['sk_g016']['desc'] = '该单位攻击后抽 1 张牌（每场战斗一次）。'
E['sk_g016_a']['desc'] = '被动：本单位攻击力 +2，并召唤 1 个 1/2 的极寒的冰枪。'

# g065：两条 passive reduce_damage（1+2=3）叠成了卡面写的 2 → 收敛为一条 2，
# 第二条改回它 also 里本来就带的那点攻击力（原 desc 也是这么写的）。
E['sk_g065']['value'] = 2
E['sk_g065']['desc'] = '受到的所有伤害减 2。'
E['sk_g065_a']['kind'] = 'stat_mod'
E['sk_g065_a']['stat'] = 'attack'
E['sk_g065_a']['value'] = 1
E['sk_g065_a'].pop('also', None)
E['sk_g065_a']['desc'] = '被动：本单位攻击力 +1。'

# g069 的部署特效 desc 补上压制
E['sk_g069']['desc'] = '部署：对 1 个敌方单位造成 2 点伤害并压制它。'


def dump(path, obj):
    with open(path, 'w', encoding='utf-8', newline='\n') as f:
        f.write(json.dumps(obj, ensure_ascii=False, indent=2) + '\n')


dump(CP, cards_raw)
dump(EP, effs_raw)
print('patched %d cards, %d effects' % (len(CARD_DESC), len(EFF_DESC) + 3))
