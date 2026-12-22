# -*- coding: utf-8 -*-
# ⚠ 一次性迁移脚本（M4 数据整改已执行完毕）：重跑会对 data/ 叠加同一修改，不要再运行；仅留档。见 tools/_m4/README.md。
"""批次 6：三处收口修正。

1. `dev_snezhnaya` 研发牌原来用 `bulwark`（重嶂 = 璃月专属词条），跨流派，
   且这是至冬自己的研发牌 —— 改成「冰伤 + 断抽」的控制向，仍在 _field_fire 已实装分支上。
2. `g062 流浪者` nation inazuma → sumeru（lead 2026-12-10 明确要求：lore 上稻妻出身、
   须弥成神，牌组构筑按须弥算），story 补写清楚。
3. `a003 丘丘水行游侠` nation mondstadt → none：丘丘人是「任何阵营都会遇到」的野怪，
   不属于任何国家；同时把牌组里对它的引用换掉（none 卡进不了 decks，见 b3b_decks.py 的说明）。
"""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from datalib import load, save, cmap, emap, put_effect

cj, ej = load()
C, E = cmap(cj), emap(ej)
log = []

# ── 1. dev_snezhnaya：bulwark → damage + deny_draw ─────────────────────
c = C['dev_snezhnaya']
eid = c['abilities'][0]
old = E[eid]
new = {
    'id': eid,
    'name': old['name'],
    'trigger': 'turn_start',
    'scope': 'enemy_unit',
    'kind': 'damage',
    'value': 1,
    'element': 'ice',
    'also': [{'kind': 'deny_draw', 'scope': 'enemy', 'value': 1,
              'name': '代价·封锁补给线'}],
    'implemented': True,
    'src': '七国流派研发（KARDS R&D 参考）',
    'desc': '每回合开始：对1个敌方单位造成1点冰伤害，并使对手下回合少抽1张牌。',
}
put_effect(ej, new)
c['desc'] = '持续 4 回合：' + new['desc']
log.append('dev_snezhnaya: bulwark→damage(ice 1)+deny_draw(1)')

# ── 2. g062 流浪者 → sumeru ────────────────────────────────────────────
c = C['g062']
if c['nation'] != 'sumeru':
    c['nation'] = 'sumeru'
    c['story'] = ('流浪者（散兵）：稻妻雷电将军亲手造的人偶，五百年前被判「不需要的心」而放逐；'
                  '此后他毁掉雷电五传、加入愚人众成为第六席「散兵」，又在须弥成了「伪神」。'
                  '须弥一战后他留在教令院，以「流浪者」之名重新学做人 —— 稻妻是他的来处，须弥是他的栖身处。')
    log.append('g062 流浪者: nation inazuma→sumeru（story 重写）')

# ── 3. a003 丘丘水行游侠 → none ────────────────────────────────────────
c = C['a003']
if c['nation'] != 'none':
    c['nation'] = 'none'
    c['story'] = ('丘丘水行游侠：丘丘人部落里会把水元素涂在身上的游荡者。'
                  '丘丘人散落在提瓦特各处，不属于任何一个国家的编制 —— 任何阵营都会在野地里撞上它们。')
    log.append('a003 丘丘水行游侠: nation mondstadt→none（story 重写）')

save(cj, ej)
for l in log:
    print('  ' + l)
print('DONE, %d 项' % len(log))
