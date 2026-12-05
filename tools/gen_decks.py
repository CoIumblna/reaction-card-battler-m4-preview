# -*- coding: utf-8 -*-
"""牌组生成器：从卡池里组 39 张的牌组（KARDS 式国家限制）。

规则（与 core / tools/card_lib.gd 一致）：
  * 正好 39 张（`DECK_SIZE`），总部不计数、不进牌库；
  * 同一张卡不超过它自己的 `limit`（稀有度决定：4/3/2/1）；
  * **1 个主国 + 最多 1 个盟国；盟国卡最多 12 张**（KARDS 规则）；
  * 总部必须是**主国**的专属总部（hq_nat_<nation>）。

用法：python tools/gen_decks.py   （必须在 gen_cards.py 之后跑）
"""
import io
import json
import os
import random
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, 'tools'))
import gen_hqs

DATA = os.path.join(ROOT, 'data', 'tables')
DECKS = os.path.join(ROOT, 'data', 'decks')
SIZE = 39
ALLY_MAX = 12

NATION_CN = {'mondstadt': '蒙德', 'liyue': '璃月', 'inazuma': '稻妻',
             'sumeru': '须弥', 'fontaine': '枫丹', 'natlan': '纳塔',
             'snezhnaya': '至冬'}

# (文件名, 牌组名, 主国, 盟国(None=纯主国), 说明)
# 主国决定总部的选择；盟国提供 12 张的补充（对应主题的第二元素/第二打法）。
THEMES = [
    ('deck_01.json', '西风闪击', 'mondstadt', None,
     '蒙德快攻：闪击单位与移动连锁，靠出手快抢节奏。'),
    ('deck_02.json', '玉京壁垒', 'liyue', None,
     '璃月防守：重甲护卫守线，指挥点成长后大件压场。'),
    ('deck_03.json', '雷霆天守', 'inazuma', 'natlan',
     '稻妻爆发：鹰眼式单回合爆发，盟国火系补直伤。'),
    ('deck_04.json', '净善生长', 'sumeru', 'fontaine',
     '须弥成长：召唤与抽牌滚雪球，盟国水系补续航。'),
    ('deck_05.json', '沫芒审判', 'fontaine', 'snezhnaya',
     '枫丹消耗：治疗护盾磨到底，盟国冰系压制对手节奏。'),
    ('deck_06.json', '圣火燎原', 'natlan', None,
     '纳塔强攻：低费高攻铺场，阵亡收益越打越凶。'),
    ('deck_07.json', '冬宫压境', 'snezhnaya', 'inazuma',
     '至冬控制：压制与削攻冻结对手，盟国雷系补爆发。'),
    # ---- 两套非常规组合，给玩家看到「主国+盟国」的搭配空间 ----
    ('deck_08.json', '风雷竞速', 'mondstadt', 'inazuma',
     '蒙德+稻妻双快攻：全场最快的两套组合，靠闪击与爆发抢死。'),
    ('deck_09.json', '岩水守望', 'liyue', 'fontaine',
     '璃月+枫丹双防守：最厚的盾配最厚的奶，专治快攻。'),
    ('deck_10.json', '草火生长', 'sumeru', 'natlan',
     '须弥+纳塔：一边铺场一边强攻，适合喜欢滚雪球的玩家。'),
]

ENEMY_THEMES = [
    ('enemy_deck.json', '史莱姆的杂牌军', 'mondstadt', None, '低费单位堆场面，靠数量压人。'),
    ('enemy_fire_deck.json', '火史莱姆的烈焰', 'natlan', None, '火系快攻，直伤很多。'),
    ('enemy_geo_deck.json', '岩傀儡的壁垒', 'liyue', None, '高防高血，专治快攻。'),
]


## 每套牌组至少几张指令卡。低于这个数，牌组就只能拼数值，
## 打不了「解大件 / 补刀 / 抽牌」这些交互，遇到厚牌组会被压死。
MIN_ORDERS = 8


## effect id → kind（用来把「能解场」的指令挑到前面）。生成牌组时读一次。
EFFECT_KIND = {}


def load_cards():
    with io.open(os.path.join(DATA, 'cards.json'), encoding='utf-8') as f:
        return json.load(f)['cards']


def hq_of(nation):
    """主国 → 该国专属总部 id（hqs.json 里的 hq_nat_<nation>）。"""
    return 'hq_nat_' + nation


def score(c, main, ally):
    """按国家归属给卡打分：主国高、盟国中、其它不要。"""
    nat = c.get('nation', '')
    if nat == main:
        s = 3.0
    elif ally and nat == ally:
        s = 2.0
    else:
        return -1.0        # 不属于这套牌组的国家 → 不选
    # 同国内按费用曲线偏好：低费略优先（牌组要能开局）
    s += 0.6 if c['cost'] <= 2 else (0.3 if c['cost'] <= 4 else 0.0)
    if c['type'] == 'unit':
        s += 0.25
    return s


def build(cards, main, ally, seed):
    rnd = random.Random(seed)
    scored = []
    for c in cards:
        s = score(c, main, ally)
        if s > 0:
            scored.append((s + rnd.random() * 0.15, c))
    scored.sort(key=lambda x: -x[0])
    units = [c for _, c in scored if c['type'] == 'unit']
    orders = [c for _, c in scored if c['type'] == 'order']
    fields = [c for _, c in scored if c['type'] == 'field']
    # 【指令要能解场】卡池里各国指令的价值分布很不均（枫丹 40 张治疗、须弥 34 张抽牌），
    # 按「分数 + 随机」挑会挑出一套纯回复/纯过牌，遇到厚单位牌组就是等死。
    # 所以把「能直接影响场面」的指令提到前面（同类内仍按国家/费用分排序）。
    REMOVAL = {'damage', 'execute', 'bounce', 'suppress', 'mill', 'deny_draw'}
    REMOVAL_RANK = {c['id']: i for i, c in enumerate(orders)}
    def _ord_key(c):
        eff = EFFECT_KIND.get(str(c.get('effect', '')), '')
        return (0 if eff in REMOVAL else 1,
                REMOVAL_RANK.get(c['id'], 999))
    orders.sort(key=_ord_key)
    # 场地：每套先塞 1 张主国场地（新机制要能被玩家见到），剩下的按普通补
    for f in fields:
        if f.get('nation') == main or not ally:
            add_first = f
            break
    else:
        add_first = None

    picked = {}
    total = 0
    ally_total = 0
    unit_total = 0     # 单位卡张数（不含指令/场地）。配额按这个算，不能按 total ——
                       # total 里已经含了盟国和场地，用 total 当配额会在单位阶段就把 39 张填满。

    def add(c, want):
        nonlocal total, ally_total, unit_total
        nat = c.get('nation', '')
        is_ally = bool(ally) and nat == ally
        lim = int(c.get('limit', 4))
        cur = picked.get(c['id'], 0)
        n = min(want, lim - cur, SIZE - total)
        if is_ally:
            n = min(n, ALLY_MAX - ally_total)
        if n <= 0:
            return 0
        picked[c['id']] = cur + n
        total += n
        if c.get('type') == 'unit':
            unit_total += n
        if is_ally:
            ally_total += n
        return n

    # 1) 先铺**盟国**的额度：盟国卡要真的进卡组，否则「主国+盟国」形同虚设。
    #    目标 10 张（上限 12），够 10 张就停，剩下的额度留给主国。
    if ally:
        ALLY_TARGET = 10
        # 【盟国要按 单位:指令 分流】上一版直接 (units, orders) 顺序铺，
        # 盟国单位一口气吃掉 10 个额度、单位数冲到 37，指令永远补不进来。
        # 现在盟国单位最多 4 张，其余额度必须给盟国指令 —— 这样「主国+盟国」
        # 才是两套牌路的混编，而不是单纯多几个大怪。
        ALLY_UNIT_TARGET = 4
        ally_units = 0
        # 【必须按盟国过滤】池子里主国卡的分更高，排在前面；
        # 不筛就变成「在盟国阶段添加主国卡」，ally_total 永远涨不起来，
        # 循环会把所有指令一路加进去（实测：35 张指令、4 张单位）。
        for c in units:
            if ally_total >= ALLY_TARGET or ally_units >= ALLY_UNIT_TARGET or total >= SIZE:
                break
            if c.get('nation') != ally:
                continue
            n = add(c, 2 if c['cost'] <= 3 else 1)
            ally_units += n
        for c in orders:
            if ally_total >= ALLY_TARGET or total >= SIZE:
                break
            if c.get('nation') != ally:
                continue
            add(c, 2 if c['cost'] <= 3 else 1)
    # 1.5) 先铺 1 张主国场地（新机制曝光位）
    if add_first is not None:
        add(add_first, 1)
    # 1.8) 先把单位的「费用带」补齐 —— 这是压平七国差距的关键一步。
    #   实测（60 局七国矩阵）发现胜率与「卡池强度」几乎无关，与**单位平均费**强相关：
    #   须弥单位平均 2.68 费却只有 18% 胜率，璃月 4.77 费却 62% ——
    #   本引擎没有 AOE、也没有「以多打少」的机制，小单位过一回合就是免费送死，
    #   大单位站住线就白吃伤害。所以每套牌组都强制凑齐同一条曲线，
    #   否则强的那国不是「打得好」而是「卡池里恰好有大件」。
    unit_quota = SIZE - MIN_ORDERS
    BANDS = [(1, 2, 10), (3, 4, 12), (5, 9, 9)]   # (最低费, 最高费, 张数)
    for (lo, hi, want) in BANDS:
        got = 0
        for c in units:
            if got >= want or total >= SIZE or unit_total >= unit_quota:
                break
            if c.get('nation') == ally:
                continue
            if c['cost'] < lo or c['cost'] > hi:
                continue
            got += add(c, 2 if c['cost'] <= 2 else 1)
        # 该费用带卡池太浅（部分国家只有 17 个单位）→ 用相邻带补，别硬凑空。
    # 1.9) 每套牌组保底 N 张「守卫」单位。
    #   本引擎的 Guard 是「同线左右相邻格挡刀」，对 AI 极其有效（AI 不会集火、不会先解守卫）。
    #   实测：枫丹 0 张守卫 → 对全国家平均 41.7%，璃月 7 张 → 62.9%，光这一项就差 20 个点。
    #   既然要量「国家机制的强弱」，就不能让「恰好抽到几个守卫」变成主因。
    GUARD_MIN = 4
    guard_have = 0
    for c in units:
        if guard_have >= GUARD_MIN or total >= SIZE or unit_total >= unit_quota:
            break
        if c.get('nation') == ally:
            continue
        if 'guard' not in (c.get('keywords') or []):
            continue
        guard_have += add(c, 2)
    # 2) 主国铺单位（主力）。
    #    【配额】必须给指令卡留位置：单位先塞满的话，牌组就是 39 张纯单位，
    #    遇到大件/护盾牌组完全无法互动（实测：纯单位的蒙德打璃月 0~15%）。
    #    所以单位只铺到 MIN_ORDERS 的额度为止，剩下的由指令补。
    unit_quota = SIZE - MIN_ORDERS
    for c in units:
        if unit_total >= unit_quota or total >= SIZE:
            break
        if c.get('nation') == ally:
            continue
        want = 3 if c['cost'] <= 2 else (2 if c['cost'] <= 4 else 1)
        add(c, want)
    for c in orders:
        if total >= SIZE:
            break
        if c.get('nation') == ally:
            continue
        want = 2 if c['cost'] <= 2 else 1
        add(c, want)
    # 2.5) 指令还是不够 MIN_ORDERS（某些国家的指令池太浅）→ 从单位池里换出来。
    if sum(picked.get(c['id'], 0) for c in orders) < MIN_ORDERS:
        for c in orders:
            if total >= SIZE:
                break
            if c.get('nation') == ally:
                continue
            while picked.get(c['id'], 0) < int(c.get('limit', 4)) and total < SIZE:
                if not add(c, 1):
                    break
    # 3) 还差就回头补。
    #    【顺序很关键】先补指令/场地，最后才补单位，且单位不得超过 unit_quota。
    #    上一版这里是 (units, orders, fields)，结果单位先填满 39 张，
    #    稻妻/须弥/枫丹的牌组变成 37~39 张纯单位、0~1 张指令 —— 打不了任何交互。
    for pool in (orders, fields):
        for c in pool:
            if total >= SIZE:
                break
            if c.get('nation') == ally:
                continue
            while total < SIZE and picked.get(c['id'], 0) < int(c.get('limit', 4)):
                if not add(c, 1):
                    break
    for c in units:
        if total >= SIZE or unit_total >= unit_quota:
            break
        if c.get('nation') == ally:
            continue
        while unit_total < unit_quota and total < SIZE and picked.get(c['id'], 0) < int(c.get('limit', 4)):
            if not add(c, 1):
                break
    # 4) 实在凑不满（指令池太浅）才允许单位超配额，否则 39 张填不满校验会红。
    for pool in (units, orders, fields):
        for c in pool:
            if total >= SIZE:
                break
            while total < SIZE and picked.get(c['id'], 0) < int(c.get('limit', 4)):
                if not add(c, 1):
                    break
    lines = [{'id': cid, 'count': n} for cid, n in picked.items()]
    lines.sort(key=lambda x: x['id'])
    return lines, total, ally_total


def write_deck(path, name, main, ally, lines, note, ally_total):
    obj = {
        '_note': note + '（由 tools/gen_decks.py 生成；1 张主国总部 + 39 张普通卡，'
                        '主国 %s / 盟国 %s，盟国卡 %d 张上限 %d）' % (
                    NATION_CN.get(main, main), NATION_CN.get(ally, ally or '无'),
                    ally_total, ALLY_MAX),
        'name': name,
        'nation': main,
        'ally_nation': ally or '',
        'hq': hq_of(main),
        'cards': lines,
    }
    txt = json.dumps(obj, ensure_ascii=False, indent=1) + '\n'
    with io.open(path, 'w', encoding='utf-8', newline='\n') as f:
        f.write(txt)


def _load_effect_kinds():
    with io.open(os.path.join(DATA, 'effects.json'), encoding='utf-8') as f:
        for e in json.load(f)['effects']:
            EFFECT_KIND[str(e['id'])] = str(e.get('kind', ''))


def main():
    _load_effect_kinds()
    cards = load_cards()
    ok = True
    for i, (fn, name, main, ally, note) in enumerate(THEMES):
        lines, total, ally_total = build(cards, main, ally, 1000 + i)
        if total != SIZE:
            print('  [warn] %s 只组到 %d 张' % (name, total))
            ok = False
        write_deck(os.path.join(DECKS, fn), name, main, ally, lines, note, ally_total)
        print('%-10s 主国 %-4s 盟国 %-4s %2d 种 / %d 张（盟国 %d/%d）' % (
            name, NATION_CN.get(main, main), NATION_CN.get(ally, ally or '无'),
            len(lines), total, ally_total, ALLY_MAX))
    # player_deck.json = 战斗场景的兜底牌组（GameState 没选牌组时用它）
    lines, total, ally_total = build(cards, 'natlan', None, 1000)
    write_deck(os.path.join(DECKS, 'player_deck.json'), '圣火燎原', 'natlan', None,
               lines, '默认牌组（等同 deck_06）', ally_total)
    for i, (fn, name, main, ally, note) in enumerate(ENEMY_THEMES):
        lines, total, ally_total = build(cards, main, ally, 2000 + i)
        write_deck(os.path.join(DECKS, fn), name, main, ally, lines, note, ally_total)
        print('%-10s 主国 %-4s %2d 种 / %d 张（敌方）' % (
            name, NATION_CN.get(main, main), len(lines), total))
    if not ok:
        raise SystemExit(1)


if __name__ == '__main__':
    main()
