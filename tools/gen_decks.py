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

    def add(c, want):
        nonlocal total, ally_total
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
        if is_ally:
            ally_total += n
        return n

    # 1) 先铺**盟国**的额度：盟国卡要真的进卡组，否则「主国+盟国」形同虚设。
    #    目标 10 张（上限 12），够 10 张就停，剩下的额度留给主国。
    if ally:
        ALLY_TARGET = 10
        for pool in (units, orders):
            for c in pool:
                if ally_total >= ALLY_TARGET or total >= SIZE:
                    break
                want = 2 if c['cost'] <= 3 else 1
                add(c, want)
    # 1.5) 先铺 1 张主国场地（新机制曝光位）
    if add_first is not None:
        add(add_first, 1)
    # 2) 主国铺单位（主力），再补指令（解场/增益）
    for c in units:
        if total >= SIZE:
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
    # 3) 还差就回头补（先主国后盟国）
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


def main():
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
