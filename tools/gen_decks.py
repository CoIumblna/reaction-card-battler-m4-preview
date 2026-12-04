# -*- coding: utf-8 -*-
"""牌组生成器：从生成的卡池里组 39 张的牌组。

规则（与 core 一致）：
  * 正好 39 张（`CardLib.DECK_SIZE`），总部不计数；
  * 同一张卡不超过它自己的 `limit`；
  * 每套牌一个主题（按元素/兵科筛），保证打法有区分度。

用法：python tools/gen_decks.py   （必须在 gen_cards.py 之后跑）
"""
import io
import json
import os
import random

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DATA = os.path.join(ROOT, 'data', 'tables')
DECKS = os.path.join(ROOT, 'data', 'decks')
SIZE = 39

# (文件名, 牌组名, 总部, 主元素, 说明, 额外偏好兵科)
# 第二列的元素可以是一个字符串（单元素主题）或一个列表（双元素共鸣套牌）。
THEMES = [
    ('deck_01.json', '烈焰快攻', 'hq_levy', 'fire', '低费单位铺场 + 直伤收尾，抢在对手成型前打穿总部。', ['infantry']),
    ('deck_02.json', '深水控制', 'hq_bunker', 'water', '高防单位守线，靠治疗与护盾拖到后期。', ['tank']),
    ('deck_03.json', '雷霆节奏', 'hq_command', 'lightning', '中速铺场，靠元素反应与指令卡换血。', ['artillery']),
    ('deck_04.json', '磐岩铁壁', 'hq_fortress', 'geo', '重甲与护卫堆叠，前线几乎打不动。', ['tank']),
    ('deck_05.json', '疾风扩散', 'hq_command', 'wind', '机动单位轮转，靠扩散与警戒蹭伤害。', ['infantry']),
    ('deck_06.json', '万象中速', 'hq_default', 'none', '什么都有，按费用曲线平铺的万金油。', []),
    # ---- 以下为补全：冰系单主题 + 三套围绕元素反应的「共鸣」套牌 ----
    ('deck_07.json', '冰霜控制', 'hq_bunker', 'ice',
     '冰系守线，靠冻结与超导把对手的进攻节奏拆掉。', ['tank']),
    ('deck_08.json', '蒸发共鸣', 'hq_command', ['fire', 'water'],
     '火水双系，先用火附着再用高伤水牌打蒸发（+2 且无视附着顺序）。', ['infantry']),
    ('deck_09.json', '感电共鸣', 'hq_levy', ['lightning', 'water'],
     '雷水双系，反复触发感电（伤口 + 持续伤害），用数量磨死对手。', ['artillery']),
    ('deck_10.json', '超导共鸣', 'hq_fortress', ['ice', 'lightning'],
     '冰雷双系，超导对同线其它单位各 1 点，专治对面铺场。', ['tank']),
]

ENEMY_THEMES = [
    ('enemy_deck.json', '史莱姆的杂牌军', 'hq_default', 'none', '低费单位堆场面，靠数量压人。'),
    ('enemy_fire_deck.json', '火史莱姆的烈焰', 'hq_levy', 'fire', '火系快攻，直伤很多。'),
    ('enemy_geo_deck.json', '岩傀儡的壁垒', 'hq_fortress', 'geo', '高防高血，专治快攻。'),
]


def load_cards():
    with io.open(os.path.join(DATA, 'cards.json'), encoding='utf-8') as f:
        return json.load(f)['cards']


def pick_pool(cards, element, prefer_classes):
    """按主题给卡打分，分高的优先。

    element 可以是字符串，也可以是元素列表（双元素共鸣套牌）：
    列表里每个元素都给同样的加分，这样两种元素都能被挑进来，
    天然形成「先附着 A、再用 B 打反应」的牌组结构。
    """
    wanted = [element] if isinstance(element, str) else list(element)
    scored = []
    for c in cards:
        s = 0.0
        el = c.get('element', 'none')
        if 'none' in wanted:
            s += 1.0
        elif el in wanted:
            # 双元素套牌：第一个元素略高一点，保证主元素占比更大
            s += 3.0 if el == wanted[0] else 2.7
        elif el == 'none':
            s += 1.2
        else:
            s += 0.2
        if prefer_classes and c.get('unit_class') in prefer_classes:
            s += 1.0
        if c['type'] == 'order' and c['cost'] <= 2:
            s += 0.4
        if c['type'] == 'unit':
            s += 0.3
        scored.append((s, c))
    return scored


def build(cards, element, prefer_classes, seed):
    rnd = random.Random(seed)
    scored = pick_pool(cards, element, prefer_classes)
    # 先保证单位与指令各占一半，再补到 39
    units = [c for s, c in sorted(scored, key=lambda x: -x[0]) if c['type'] == 'unit']
    orders = [c for s, c in sorted(scored, key=lambda x: -x[0]) if c['type'] == 'order']
    rnd.shuffle(units[:6])
    picked = {}          # id -> 张数
    total = 0

    def add(c, want):
        nonlocal total
        lim = int(c.get('limit', 4))
        cur = picked.get(c['id'], 0)
        n = min(want, lim - cur, SIZE - total)
        if n <= 0:
            return 0
        picked[c['id']] = cur + n
        total += n
        return n

    # 曲线：低费多铺几个种类，高费少量
    for c in units:
        if total >= SIZE:
            break
        want = 3 if c['cost'] <= 2 else (2 if c['cost'] <= 4 else 1)
        add(c, want)
    for c in orders:
        if total >= SIZE:
            break
        want = 3 if c['cost'] <= 1 else (2 if c['cost'] <= 3 else 1)
        add(c, want)
    # 还差就回头把任何没满的卡补满
    guard = 0
    while total < SIZE and guard < 50:
        guard += 1
        progressed = False
        for c in units + orders:
            if total >= SIZE:
                break
            if picked.get(c['id'], 0) < int(c.get('limit', 4)):
                if add(c, 1):
                    progressed = True
        if not progressed:
            break
    lines = [{'id': cid, 'count': n} for cid, n in picked.items()]
    lines.sort(key=lambda x: x['id'])
    return lines, total


def write_deck(path, name, hq, lines, note):
    obj = {
        '_note': note + '（由 tools/gen_decks.py 生成，1 张总部 + 39 张普通卡）',
        'name': name,
        'hq': hq,
        'cards': lines,
    }
    txt = json.dumps(obj, ensure_ascii=False, indent=1) + '\n'
    with io.open(path, 'w', encoding='utf-8', newline='\n') as f:
        f.write(txt)


def main():
    cards = load_cards()
    ok = True
    for i, (fn, name, hq, el, note, pref) in enumerate(THEMES):
        lines, total = build(cards, el, pref, 1000 + i)
        if total != SIZE:
            print('  [warn] %s 只组到 %d 张' % (name, total))
            ok = False
        write_deck(os.path.join(DECKS, fn), name, hq, lines, note)
        print('%-10s %2d 种 / %d 张' % (name, len(lines), total))
    # player_deck.json 是战斗场景的兜底牌组（GameState 没选牌组时用它），
    # 内容就取第一套「烈焰快攻」，保证它永远合法。
    lines, total = build(cards, 'fire', ['infantry'], 1000)
    write_deck(os.path.join(DECKS, 'player_deck.json'), '烈焰快攻', 'hq_levy', lines,
               '默认牌组（等同 deck_01）')
    for i, (fn, name, hq, el, note) in enumerate(ENEMY_THEMES):
        lines, total = build(cards, el, [], 2000 + i)
        write_deck(os.path.join(DECKS, fn), name, hq, lines, note)
        print('%-10s %2d 种 / %d 张（敌方）' % (name, len(lines), total))
    if not ok:
        raise SystemExit(1)


if __name__ == '__main__':
    main()
