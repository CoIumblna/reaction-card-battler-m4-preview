# -*- coding: utf-8 -*-
# ⚠ M4 整改的一次性数据脚本（已执行）：默认 dry-run；加 --write 会整体重写 data/decks/*.json。先读说明再决定，见 tools/_m4/README.md。
"""批次 7：14 套牌组主题化（用户要求 5 / 第十六轮任务表 B7）。

原则：
  · 每套一个明确 win condition，卡池只取本国 + 盟国
  · 只取**同流派干净卡**：不碰跨流派偏离卡（seal/mark/advocate/bulwark/nightsoul 错国）
  · 39 张 + 总部不变；单位种类 >= 8；每套至少 1 张场地 + 本国研发牌
  · 只写 data/decks/*.json，可重复执行（默认 dry-run，加 --write 落盘）
"""
import sys, os, io, json
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from datalib import load, cmap

cj, ej = load()
C = cmap(cj)
DECK_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..', 'data', 'decks'))

DECKS = {}


def D(fname, **kw):
    DECKS[fname] = kw


D('deck_01.json', name='西风闪击', nation='mondstadt', ally='', hq='hq_nat_mondstadt',
  win='风元素游击快攻：逼退/回手清空敌方前排，靠群体加攻一波推总部',
  cards=[('g007', 1), ('g012', 2), ('a039', 2), ('a032', 2), ('a062', 2), ('a011', 2), ('s002', 2), ('g008', 1),
         ('o008', 2), ('ao101', 2), ('o069', 2), ('ao045', 2), ('ao235', 2), ('ao089', 2), ('ao180', 2),
         ('nx01', 2), ('nx02', 2), ('ao329', 2), ('o076', 2), ('f17', 2), ('dev_mondstadt', 1)])

D('deck_02.json', name='玉京壁垒', nation='liyue', ally='', hq='hq_nat_liyue',
  win='岩盾龟缩反击：重嶂叠层扛住前两回合，用处决与群体岩伤反打',
  cards=[('a051', 2), ('g022', 1), ('ret', 1), ('a060', 2), ('g030', 2), ('a049', 2), ('g020', 2), ('g019', 2),
         ('a058', 2), ('ao011', 2), ('ao109', 2), ('ao388', 2), ('ao283', 2), ('ao165', 2), ('o062', 2),
         ('o017', 2), ('ao432', 2), ('ao239', 2), ('ao342', 2), ('f23', 2), ('dev_liyue', 1)])

D('deck_03.json', name='雷霆天守', nation='inazuma', ally='natlan', hq='hq_nat_inazuma',
  win='雷超载连锁：雷伤挂附着，超载祝佑连续压制，单位技能收尾',
  cards=[('a057', 2), ('a028', 2), ('a008', 2), ('g039', 1), ('g041', 1), ('g050', 1), ('a030', 2), ('a059', 2),
         ('a042', 2), ('ao228', 2), ('ao404', 2), ('ao353', 2), ('ao366', 2), ('ao149', 2),
         ('ao179', 2), ('o025', 1), ('a052', 2), ('fire_mage', 2), ('ao066', 2), ('ao012', 2),
         ('f13', 2), ('dev_inazuma', 1)])

D('deck_04.json', name='净善生长', nation='sumeru', ally='fontaine', hq='hq_nat_sumeru',
  win='草元素绽放滚雪球：召唤物铺场 + 虚空检索找核心，草伤清场后推进',
  cards=[('g056', 1), ('g052', 1), ('a009', 2), ('a043', 2), ('a055', 2), ('a047', 2), ('a014', 2), ('s010', 2),
         ('a017', 2), ('a048', 2), ('o001', 2), ('ao079', 2), ('ao009', 2), ('ao145', 2), ('ao004', 2),
         ('ao025', 2), ('ao034', 1), ('o022', 2), ('a027', 2), ('ao096', 1), ('f08', 2), ('dev_sumeru', 1)])

D('deck_05.json', name='沫芒审判', nation='fontaine', ally='snezhnaya', hq='hq_nat_fontaine',
  win='法庭控场：反制牌吃掉对手关键牌，立案+处决逐个点名，治疗续航到最后',
  cards=[('g066', 1), ('g068', 2), ('a031', 2), ('a027', 2), ('a013', 2), ('g074', 2), ('a037', 2), ('g064', 1),
         ('a026', 2), ('ct_dispute', 1), ('ct_recess', 1), ('ct_perjury', 2), ('ct_primordial', 1),
         ('ao372', 2), ('ao288', 2), ('ao096', 2), ('ao167', 2), ('ao398', 2), ('o071', 2), ('ao020', 2),
         ('o059', 1), ('f22', 2), ('dev_fontaine', 1)])

D('deck_06.json', name='圣火燎原', nation='natlan', ally='mondstadt', hq='hq_nat_natlan',
  win='纳塔火群攻：夜魂/战意叠攻，群体火伤扫场后一波推平总部',
  cards=[('fire_mage', 2), ('a052', 2), ('a046', 2), ('a050', 2), ('g076', 1), ('g077', 1), ('a006', 2),
         ('a005', 2), ('o039', 2), ('o041', 2), ('ao052', 1), ('ao001', 2), ('ao012', 2), ('ao019', 2),
         ('ao066', 2), ('o036', 2), ('g009', 2), ('a011', 2), ('a029', 2),
         ('f02', 2), ('f11', 1), ('dev_natlan', 1)])

D('deck_07.json', name='冬宫压境', nation='snezhnaya', ally='inazuma', hq='hq_nat_snezhnaya',
  win='冰封控制：封印/压制锁住对手行动，制式装备叠光环，用弃牌库拖垮对手',
  cards=[('a026', 2), ('a001', 2), ('a004', 2), ('a021', 2), ('a025', 2), ('a033', 2), ('a007', 2), ('a012', 2),
         ('a023', 2), ('ao267', 2), ('o042', 2), ('o_snez_equip', 3), ('ao210', 2), ('ao127', 2), ('o071', 2),
         ('ao075', 1), ('a030', 2), ('dog', 2), ('f35', 2), ('dev_snezhnaya', 1)])

D('deck_08.json', name='风雷竞速', nation='mondstadt', ally='inazuma', hq='hq_nat_mondstadt',
  win='风雷感电速攻：低费铺场抢节奏，感电/超载连锁在第六回合前结束战斗',
  cards=[('g007', 1), ('g012', 2), ('a039', 2), ('a062', 2), ('a029', 2), ('s002', 2), ('g008', 1),
         ('a028', 2), ('a057', 2), ('a008', 2), ('dog', 2),
         ('o008', 2), ('ao101', 2), ('ao329', 2), ('o069', 2), ('ao235', 2), ('ao228', 2), ('ao045', 2),
         ('f39', 2), ('f36', 2), ('dev_mondstadt', 1)])

D('deck_09.json', name='岩水守望', nation='liyue', ally='fontaine', hq='hq_nat_liyue',
  win='岩水结晶守转攻：先靠护盾与减伤站住，再抽干敌方元素附着反打',
  cards=[('a051', 2), ('g022', 1), ('ret', 1), ('a060', 2), ('a049', 2), ('g030', 2),
         ('a027', 2), ('a031', 2), ('a041', 2),
         ('ao011', 2), ('ao109', 2), ('ao388', 2), ('ao283', 2), ('ao165', 2), ('o017', 2), ('o006', 2),
         ('ao204', 2), ('ao239', 2), ('ao342', 2), ('f23', 2), ('dev_liyue', 1)])

D('deck_10.json', name='草火生长', nation='sumeru', ally='natlan', hq='hq_nat_sumeru',
  win='草火燃烧：召唤物与草伤铺开，靠群体加攻与火伤一次燃烧清场',
  cards=[('g056', 1), ('g052', 1), ('a009', 2), ('a043', 2), ('a055', 2), ('a047', 2), ('s010', 2), ('a014', 2),
         ('a017', 2), ('o001', 2), ('ao079', 2), ('ao009', 2), ('ao145', 2), ('ao025', 2), ('o058', 2),
         ('a052', 2), ('fire_mage', 2), ('o039', 2), ('ao066', 2), ('f08', 2), ('dev_sumeru', 1)])

D('enemy_deck.json', name='史莱姆的杂牌军', nation='mondstadt', ally='', hq='hq_nat_mondstadt',
  win='新手教学向蒙德中低费铺场：靠护盾与群体加攻稳住场面，用风伤清场',
  cards=[('a002', 2), ('a018', 2), ('s002', 2), ('g012', 2), ('g009', 2), ('a011', 2), ('a039', 2),
         ('g010', 1), ('g015', 1), ('a032', 2), ('a062', 2),
         ('o076', 2), ('ao023', 2), ('ao116', 2), ('ao022', 2), ('o008', 2), ('ao101', 2), ('o009', 2),
         ('ao303', 1), ('f17', 2), ('f32', 2)])

D('enemy_fire_deck.json', name='火史莱姆的烈焰', nation='natlan', ally='', hq='hq_nat_natlan',
  win='纯直伤砸总部：放弃场面交换，所有伤害直指总部',
  cards=[('fire_mage', 2), ('a052', 2), ('a046', 2), ('a050', 2), ('a006', 2), ('a005', 2), ('g080', 1),
         ('fire_tree', 1), ('ao012', 2), ('ao066', 2), ('o039', 2), ('o041', 2), ('ao019', 2), ('ao001', 2),
         ('o036', 2), ('o035', 1), ('ao052', 2), ('ao030', 2), ('f02', 2), ('f11', 1), ('f31', 2),
         ('dev_natlan', 1)])

D('enemy_geo_deck.json', name='岩傀儡的壁垒', nation='liyue', ally='', hq='hq_nat_liyue',
  win='高防反击：护盾与重嶂堆到打不动，靠处决和岩伤慢慢磨',
  cards=[('a051', 2), ('g022', 1), ('ret', 1), ('a060', 2), ('a049', 2), ('g030', 2), ('g020', 2), ('g019', 2),
         ('a058', 2), ('ao011', 2), ('ao109', 2), ('ao388', 2), ('ao283', 2), ('ao165', 2), ('o062', 2),
         ('o017', 2), ('ao432', 2), ('ao239', 2), ('ao163', 1), ('ao342', 1), ('f23', 2), ('dev_liyue', 1)])


# ── 负面条件卡（nx*）进牌组：让玩家真的能抽到「高收益 + 明确代价」那批卡 ──
NX = {
 'deck_01.json': [('nx01', 2), ('nx02', 2), ('nx03', 1)],
 'deck_02.json': [('nx06', 2), ('nx07', 2), ('nx08', 1)],
 'deck_03.json': [('nx11', 2), ('nx12', 1), ('nx13', 1), ('nx14', 1), ('nx15', 1)],
 'deck_04.json': [('nx16', 2), ('nx17', 1), ('nx18', 1)],
 'deck_05.json': [('nx21', 1), ('nx22', 1), ('nx23', 1), ('nx24', 1), ('nx25', 1)],
 'deck_06.json': [('nx26', 2), ('nx27', 1), ('nx28', 1), ('nx29', 1), ('nx30', 1)],
 'deck_07.json': [('nx31', 1), ('nx32', 1), ('nx33', 1), ('nx34', 1), ('nx35', 1)],
 'deck_08.json': [('nx04', 2), ('nx05', 2)],
 'deck_09.json': [('nx09', 2), ('nx10', 1)],
 'deck_10.json': [('nx19', 2), ('nx20', 1)],
 'enemy_fire_deck.json': [('nx28', 1)],
 'enemy_geo_deck.json': [('nx06', 1)],
}

# 不能作为「腾位置」被削的卡：单位 / 场地 / 研发 / 反制 / 装备
PROTECT_PREFIX = ('dev_', 'ct_', 'o_snez_equip', 'nx')


def _trim(cards, target):
    """从指令卡里腾出空间（优先削 2 张的复印件），直到总数 == target。"""
    cards = list(cards)
    guard = 0
    while sum(n for _, n in cards) > target and guard < 500:
        guard += 1
        done = False
        for i in range(len(cards) - 1, -1, -1):
            cid, n = cards[i]
            c = C[cid]
            if c['type'] != 'order' or n < 2:
                continue
            if cid.startswith(PROTECT_PREFIX) or cid.startswith('nx'):
                continue
            if n == 2:
                cards[i] = (cid, 1)
            else:
                cards[i] = (cid, n - 1)
            done = True
            break
        if not done:
            break
    return cards


for _f, _extra in NX.items():
    _spec = DECKS[_f]
    # 先剔掉基表里已有的 nx（避免与 NX 名单重复计入），再由 NX 统一注入
    _base = [(c, n) for c, n in _spec['cards'] if not c.startswith('nx')]
    _spec['cards'] = _base + list(_extra)
    _spec['cards'] = _trim(_spec['cards'], 39)
    _spec['nx'] = [c for c, _ in _extra]

DECKS['player_deck.json'] = dict(DECKS['deck_06.json'])
DECKS['player_deck.json']['name'] = '圣火燎原（玩家位）'

OWN = {'seal': ['inazuma'], 'mark': ['fontaine'], 'advocate': ['fontaine'],
       'bulwark': ['liyue'], 'nightsoul': ['natlan'], 'smoke': ['inazuma', 'snezhnaya']}
E = {e['id']: e for e in ej['effects']}


def tags(c):
    ids = list(c.get('abilities') or [])
    if c.get('effect') and c['effect'] not in ids:
        ids.insert(0, c['effect'])
    ks = []
    for i in ids:
        e = E.get(i) or {}
        subs = e.get('also') or []
        if isinstance(subs, dict):
            subs = [subs]
        for k in [e.get('kind')] + [s.get('kind') for s in subs if isinstance(s, dict)]:
            if k and k not in ks:
                ks.append(k)
    return ks


def build(spec):
    nation, ally = spec['nation'], spec['ally']
    errs = []
    seen = {}
    for cid, cnt in spec['cards']:
        if cid not in C:
            errs.append('未知卡 %s' % cid)
            continue
        seen[cid] = seen.get(cid, 0) + cnt
    total = sum(seen.values())
    for cid, cnt in seen.items():
        lim = int(C[cid].get('limit', 4))
        if cnt > lim:
            errs.append('%s 超上限 %d>%d' % (cid, cnt, lim))
    if total != 39:
        errs.append('总数 %d != 39' % total)
    ally_total = 0
    for cid in seen:
        nat = C[cid]['nation']
        if nat == nation:
            continue
        if ally and nat == ally:
            ally_total += seen[cid]
        else:
            errs.append('%s(%s) 不在 %s/%s' % (cid, nat, nation, ally or '-'))
    if ally_total > 12:
        errs.append('盟国 %d > 12' % ally_total)
    offs = []
    for cid in seen:
        bad = [k for k, ns in OWN.items() if k in tags(C[cid]) and C[cid]['nation'] not in ns]
        if bad:
            offs.append((cid, bad))
    if offs:
        errs.append('跨流派卡 %s' % offs)
    units = [cid for cid in seen if C[cid]['type'] == 'unit']
    if len(units) < 8:
        errs.append('单位种类 %d < 8' % len(units))
    if not [cid for cid in seen if C[cid]['type'] == 'field']:
        errs.append('没有场地卡')
    return errs, total, len(units), ally_total


if __name__ == '__main__':
    dry = '--write' not in sys.argv
    allbad = 0
    for fname, spec in DECKS.items():
        errs, total, nu, ally_total = build(spec)
        cnt = sum(n for _, n in spec['cards'])
        avg = sum(C[c]['cost'] * n for c, n in spec['cards']) / max(1, cnt)
        print('%-20s %-10s %-9s+%-9s 张%d 单位%d 盟国%d 均费%.1f' % (
            fname, spec['name'], spec['nation'], spec['ally'] or '-', total, nu, ally_total, avg))
        print('    win: %s' % spec['win'])
        for e in errs:
            print('    [ERR] ' + e)
            allbad += 1
    print('TOTAL ERRORS:', allbad)
    if not dry and allbad == 0:
        for fname, spec in DECKS.items():
            n_units = len([c for c, _ in spec['cards'] if C[c]['type'] == 'unit'])
            n_ally = sum(n for c, n in spec['cards'] if spec['ally'] and C[c]['nation'] == spec['ally'])
            note = ('流派主题：%s。主国 %s / 盟国 %s。39 张，单位 %d 种，盟国卡 %d 张（上限 12）。'
                    % (spec['win'], spec['nation'], spec['ally'] or '无', n_units, n_ally))
            data = {'_note': note, 'name': spec['name'],
                    'nation': spec['nation'], 'ally_nation': spec['ally'], 'hq': spec['hq'],
                    'win_condition': spec['win'],
                    'cards': [{'id': c, 'count': n} for c, n in spec['cards']]}
            with io.open(os.path.join(DECK_DIR, fname), 'w', encoding='utf-8', newline='\n') as f:
                json.dump(data, f, ensure_ascii=False, indent=1)
                f.write('\n')
        print('WROTE %d deck files' % len(DECKS))
    elif dry:
        print('DRY RUN (add --write to apply)')
