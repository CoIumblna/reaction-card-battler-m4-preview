# -*- coding: utf-8 -*-
# ⚠ 一次性迁移脚本（M4 数据整改已执行完毕）：重跑会重写 desc / effect，不要再运行；仅留档。见 tools/_m4/README.md。
"""修 promise_check 抓到的 2 条「文案承诺加攻、实际只重新蓄势」。

a053 同时按 P1 报告补足「草元素/叶轮」的机制辨识度：
  · 部署那条把 desc 里承诺的「攻击力 +1」真加上（also stat_mod）
  · 攻击后那条补 1 点草元素伤害（叶轮舞者的草刃），与 suppress 并存
"""
import json
import os

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
CP = os.path.join(ROOT, 'data/tables/cards.json')
EP = os.path.join(ROOT, 'data/tables/effects.json')
cj = json.load(open(CP, encoding='utf-8'))
ej = json.load(open(EP, encoding='utf-8'))
C = {c['id']: c for c in cj['cards']}
E = {e['id']: e for e in ej['effects']}

# ── a053 部署：重新蓄势 + 攻击力 +1（把文案承诺补实装） ──────────────
E['lk_a053_0']['also'] = [{'kind': 'stat_mod', 'stat': 'attack', 'scope': 'friendly_unit',
                           'value': 1, 'name': '舞步锋芒'}]
E['lk_a053_0']['desc'] = '部署：使 1 个友军单位重新蓄势，攻击力 +1。'

# ── a053 攻击后：压制 + 1 点草伤（叶轮舞者的草刃） ──────────────────
E['lk_a053_1']['also'] = [{'kind': 'damage', 'scope': 'enemy_unit', 'value': 1,
                           'element': 'dendro', 'name': '叶轮草刃'}]
E['lk_a053_1']['desc'] = '攻击后，被攻击的敌方单位被压制 1 回合，并受到 1 点草元素伤害。'

C['a053']['desc'] = ('部署：令1个友军单位重新蓄势，攻击力 +1 攻击后：压制1个敌方单位，'
                     '并造成1点草元素伤害。 前线：该单位移动进前线时，对敌方总部造成3点伤害。')

# ── g024 天街巡游：重新蓄势 + 攻击力 +1 ───────────────────────────────
E['lk_g024_1']['also'] = [{'kind': 'stat_mod', 'stat': 'attack', 'scope': 'friendly_unit',
                           'value': 1, 'name': '霆霓快雨'}]
E['lk_g024_1']['desc'] = '主动（2 费，每回合一次）：使 1 个友军单位重新蓄势（恢复行动次数），攻击力 +1。'


def dump(p, o):
    with open(p, 'w', encoding='utf-8', newline='\n') as f:
        f.write(json.dumps(o, ensure_ascii=False, indent=2) + '\n')


dump(CP, cj)
dump(EP, ej)
print('patched lk_a053_0 / lk_a053_1 / a053.desc / lk_g024_1')
