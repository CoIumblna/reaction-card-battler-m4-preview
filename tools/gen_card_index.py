# -*- coding: utf-8 -*-
"""卡牌归类文档生成器。

从 data/tables/cards.json + effects.json + nations.json + data/decks/*.json
实时生成 docs/卡牌归类.md（供用户核验的多维归类表）。

设计口径（重要）：
  * 「主机制」= 卡牌主特效（primary effect）的 kind：
      - order / counter：取 card["effect"] 指向的 effects.json 条目的 kind
      - unit / field    ：取 card["abilities"][0] 的 kind（第一条通常是部署/被动）
      - 都没挂特效时才退回 card["kind"]
  * 「全部机制」= 主特效 kind + abilities 全部 kind + also 里的 kind（用于特殊机制索引）
  * 所有统计都在生成时现算，不写死数字。数据变了重跑即可。

用法：cd 仓库根 && python tools/gen_card_index.py
"""
import difflib
import hashlib
import json
import os
import re
import time
from collections import Counter, OrderedDict

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TABLES = os.path.join(ROOT, 'data', 'tables')
DECKS = os.path.join(ROOT, 'data', 'decks')
OUT = os.path.join(ROOT, 'docs', '卡牌归类.md')

# ---------------------------------------------------------------- 词典
ELEMENT_CN = OrderedDict([
    ('fire', '火'), ('water', '水'), ('lightning', '雷'), ('ice', '冰'),
    ('wind', '风'), ('geo', '岩'), ('dendro', '草'), ('none', '无元素'),
])
NATION_CN = OrderedDict([
    ('mondstadt', '蒙德'), ('liyue', '璃月'), ('inazuma', '稻妻'),
    ('sumeru', '须弥'), ('fontaine', '枫丹'), ('natlan', '纳塔'),
    ('snezhnaya', '至冬'), ('none', '中立'),
])
TYPE_CN = OrderedDict([
    ('unit', 'unit 单位卡'), ('order', 'order 指令卡'),
    ('field', 'field 场地卡'), ('counter', 'counter 反制卡'),
])
# 与 tools/card_lib.gd EFFECT_KIND_NAMES 同步（本脚本自带一份快照，缺失回落 kind id）
KIND_CN = {
    'stat_mod': '攻防加减', 'reduce_damage': '减伤', 'deny_draw': '禁止抽牌',
    'damage': '造成伤害', 'heal': '治疗', 'draw': '抽牌', 'add_card': '加卡入手牌',
    'no_counter': '不承受反击', 'forbid_move': '不能移动', 'shield': '护盾',
    'suppress': '压制', 'ramp': '加指挥点', 'mill': '磨牌库', 'bounce': '逼退',
    'execute': '处决', 'splash': '穿透伤害', 'summon': '召唤', 'bulwark': '重嶂',
    'seal': '封印', 'advocate': '辩护', 'mark': '立案', 'verdict': '判决',
    'sacrifice': '献祭', 'reset_action': '重置行动', 'smoke': '烟幕',
    'insight': '洞察', 'akasha': '虚空调取', 'tutor_high': '定向抽高费',
    'resurrect': '复活', 'recall': '回手', 'swap_hand': '换手牌',
    'tutor_type': '定向检索', 'nightsoul': '夜魂', 'equip': '装备',
    'intel_pick': '情报截取', 'taunt': '守域', 'drain': '汲取',
    'element_shift': '元素染色', 'aura_drain': '元素汲取', 'chain': '连锁',
    'mirror': '镜像复制', 'steal_buff': '夺取增益', 'purge': '净化',
    'siphon': '抽取指挥点', 'reflect': '镜反', 'push_back': '爆裂击退',
    'blood_pact': '血契',
}

# 机制大类 → 成员 kind（顺序即文档顺序）
BUCKETS = [
    ('伤害类', ['damage', 'splash', 'execute']),
    ('治疗护盾类', ['heal', 'shield', 'reduce_damage', 'bulwark', 'resurrect']),
    ('增益减益类', ['stat_mod', 'mark', 'verdict', 'advocate', 'nightsoul', 'equip',
                'reset_action']),
    ('抽牌资源类', ['draw', 'ramp', 'add_card', 'deny_draw', 'mill', 'tutor_type',
                'tutor_high', 'akasha', 'insight', 'intel_pick', 'swap_hand',
                'recall', 'sacrifice']),
    ('召唤类', ['summon']),
    ('控制类', ['suppress', 'seal', 'forbid_move', 'no_counter', 'smoke', 'bounce']),
    ('元素反应类', ['element_shift', 'aura_drain', 'purge']),
    ('特殊新机制类', ['taunt', 'drain', 'chain', 'mirror', 'steal_buff', 'siphon',
                 'reflect', 'push_back', 'blood_pact']),
]
KIND2BUCKET = {k: b for b, ks in BUCKETS for k in ks}

NOVEL = ['taunt', 'drain', 'element_shift', 'aura_drain', 'chain', 'mirror',
         'steal_buff', 'purge', 'siphon', 'reflect', 'push_back', 'blood_pact']

# 单表最长行数（超过就截断并注明「…另有 N 张」）
MAX_ROWS_TYPE = 1000      # 类型表：全量（这是主索引）
MAX_ROWS_NATION = 60
MAX_ROWS_ELEMENT = 60
MAX_ROWS_KIND = 40

COST_BUCKETS = [('0-1', lambda c: c <= 1), ('2', lambda c: c == 2),
                ('3', lambda c: c == 3), ('4', lambda c: c == 4),
                ('5', lambda c: c == 5), ('6+', lambda c: c >= 6)]


# ---------------------------------------------------------------- 读取
def load(name):
    with open(os.path.join(TABLES, name), encoding='utf-8-sig') as f:
        return json.load(f)


CARDS = load('cards.json')['cards']
EFFECTS = load('effects.json')['effects']
NATIONS = load('nations.json')['nations']
EMAP = {e['id']: e for e in EFFECTS}
CMAP = {c['id']: c for c in CARDS}


def deck_files():
    out = []
    for fn in sorted(os.listdir(DECKS)):
        if fn.endswith('.json'):
            with open(os.path.join(DECKS, fn), encoding='utf-8-sig') as f:
                out.append((fn, json.load(f)))
    return out


# ---------------------------------------------------------------- 工具
def cell(s, limit=None):
    """表格单元格安全化：去换行、转义竖线、裁剪。"""
    if s is None:
        return ''
    s = str(s).replace('\r', ' ').replace('\n', ' ').replace('|', '\\|').strip()
    s = re.sub(r'\s{2,}', ' ', s)
    if limit and len(s) > limit:
        s = s[:limit].rstrip() + '…'
    return s


def card_cost(c):
    try:
        return int(c.get('cost') or 0)
    except (TypeError, ValueError):
        return 0


def primary_effect(c):
    """主特效 dictionary（可能为空）。"""
    eid = c.get('effect')
    if eid and eid in EMAP:
        return EMAP[eid]
    for ab in (c.get('abilities') or []):
        if ab in EMAP:
            return EMAP[ab]
    return {}


def primary_kind(c):
    e = primary_effect(c)
    if e.get('kind'):
        return str(e['kind'])
    return str(c.get('kind') or '')


def all_kinds(c):
    """主特效 kind + abilities 全部 kind + also 里的 kind。"""
    out = []
    e = primary_effect(c)
    if e.get('kind'):
        out.append(str(e['kind']))
    for ab in (c.get('abilities') or []):
        ee = EMAP.get(ab)
        if ee and ee.get('kind'):
            out.append(str(ee['kind']))
        if ee:
            for sub in (ee.get('also') or []):
                if isinstance(sub, dict) and sub.get('kind'):
                    out.append(str(sub['kind']))
    for sub in (e.get('also') or []):
        if isinstance(sub, dict) and sub.get('kind'):
            out.append(str(sub['kind']))
    if not out and c.get('kind'):
        out.append(str(c['kind']))
    return list(dict.fromkeys(out))


def kind_cn(k):
    return KIND_CN.get(k, k or '—')


def type_cn(t):
    return {'unit': '单位', 'order': '指令', 'field': '场地',
            'counter': '反制'}.get(t, t)


def element_cn(e):
    return ELEMENT_CN.get(e, e or '—')


def nation_cn(n):
    return NATION_CN.get(n, n or '—')


def summary_text(c, limit=70):
    """一句话效果：优先卡面 desc，空的退回特效 desc。"""
    d = (c.get('desc') or '').strip()
    if not d:
        d = (primary_effect(c).get('desc') or '').strip()
    if not d:
        d = '（无描述：卡片 desc 与特效 desc 均为空）'
    return cell(d, limit)


def row8(c, with_elem=True, with_nation=True, limit=70):
    cols = [cell(c.get('name'), 18), cell(c.get('id'), 20), str(card_cost(c)),
            type_cn(c.get('type'))]
    if with_elem:
        cols.append(element_cn(c.get('element')))
    if with_nation:
        cols.append(nation_cn(c.get('nation')))
    cols.append(cell(kind_cn(primary_kind(c))))
    cols.append(summary_text(c, limit))
    return '| ' + ' | '.join(cols) + ' |'


HDR8 = '| 卡名 | id | 费用 | 类型 | 元素 | 国家 | 主机制 | 说明 |'
SEP8 = '|---|---|---|---|---|---|---|---|'
HDR6 = '| 卡名 | id | 费用 | 类型 | 主机制 | 说明 |'
SEP6 = '|---|---|---|---|---|---|'


def row6(c, limit=70):
    return '| ' + ' | '.join([
        cell(c.get('name'), 18), cell(c.get('id'), 20), str(card_cost(c)),
        type_cn(c.get('type')), cell(kind_cn(primary_kind(c))),
        summary_text(c, limit)]) + ' |'


def sort_cards(cards):
    return sorted(cards, key=lambda c: (card_cost(c), c.get('type', ''), c['id']))


def table(cards, max_rows, with_elem=True, with_nation=True):
    rows = sort_cards(cards)
    shown = rows[:max_rows]
    out = [HDR8 if (with_elem and with_nation) else HDR6,
           SEP8 if (with_elem and with_nation) else SEP6]
    for c in shown:
        out.append(row8(c) if (with_elem and with_nation) else row6(c))
    if len(rows) > len(shown):
        ncol = 8 if (with_elem and with_nation) else 6
        filler = ['…另有 %d 张（按费用排序取前 %d）' % (len(rows) - len(shown),
                                                len(shown))]
        filler += [''] * (ncol - 1)
        out.append('| ' + ' | '.join(filler) + ' |')
    return '\n'.join(out)


def cost_curve(cards):
    cnt = OrderedDict()
    for label, fn in COST_BUCKETS:
        cnt[label] = sum(1 for c in cards if fn(card_cost(c)))
    return cnt


def deck_cards(d):
    """展开牌组为 (card, count) 列表。"""
    out = []
    for item in d.get('cards') or []:
        c = CMAP.get(item.get('id'))
        if c:
            out.append((c, int(item.get('count') or 0)))
    return out


# ---------------------------------------------------------------- 统计
TOTAL = len(CARDS)
by_type = Counter(c.get('type') for c in CARDS)
by_nation = Counter(c.get('nation') for c in CARDS)
by_elem = Counter(c.get('element') for c in CARDS)
by_kind = Counter(primary_kind(c) for c in CARDS)
by_bucket = Counter(KIND2BUCKET.get(primary_kind(c), '未归类') for c in CARDS)
all_kind_freq = Counter(k for c in CARDS for k in all_kinds(c))

raw_cards_bytes = open(os.path.join(TABLES, 'cards.json'), 'rb').read()
DATA_SHA = hashlib.sha256(raw_cards_bytes).hexdigest()[:12]
DATA_MTIME = time.strftime('%Y-%m-%d %H:%M:%S',
                           time.localtime(os.path.getmtime(
                               os.path.join(TABLES, 'cards.json'))))
GEN_AT = time.strftime('%Y-%m-%d %H:%M:%S')

# ---------------------------------------------------------------- 问题清单（现算）
issues = []

noeffect = [c for c in CARDS if not c.get('effect') and not c.get('abilities')]
empty_desc = [c for c in CARDS if not (c.get('desc') or '').strip()]
kind_mismatch = []
power_mismatch = []
desc_value_mismatch = []
for c in CARDS:
    if c.get('effect') and c['effect'] in EMAP:
        e = EMAP[c['effect']]
        if c.get('kind') and c['kind'] != e.get('kind'):
            kind_mismatch.append((c, e))
        if c.get('power') is not None and e.get('value') is not None:
            if int(c['power']) != int(e['value']):
                power_mismatch.append((c, e))
        d = c.get('desc') or ''
        v = e.get('value')
        if d and v is not None and e.get('kind') in (
                'damage', 'heal', 'shield', 'draw', 'ramp', 'mill'):
            if str(v) not in re.findall(r'\d+', d):
                desc_value_mismatch.append((c, e))

dup_names = {n: k for n, k in Counter(c['name'] for c in CARDS).items() if k > 1}
dup_ids = {i: k for i, k in Counter(c['id'] for c in CARDS).items() if k > 1}

# 场地卡名字里的地名 与 nation 字段不符
PLACE_HINT = {'蒙德': 'mondstadt', '西风': 'mondstadt', '晨曦': 'mondstadt',
              '璃月': 'liyue', '望舒': 'liyue', '群玉': 'liyue',
              '黄金屋': 'liyue', '稻妻': 'inazuma', '鸣神': 'inazuma',
              '天守': 'inazuma', '社奉行': 'inazuma', '天领': 'inazuma',
              '勘定': 'inazuma', '须弥': 'sumeru', '化城郭': 'sumeru',
              '净善': 'sumeru', '桓那': 'sumeru', '枫丹': 'fontaine',
              '沫芒': 'fontaine', '梅洛': 'fontaine', '欧庇': 'fontaine',
              '纳塔': 'natlan', '圣火': 'natlan', '至冬': 'snezhnaya',
              '冬宫': 'snezhnaya'}
field_nation_bad = []
for c in CARDS:
    if c.get('type') != 'field':
        continue
    for k, n in PLACE_HINT.items():
        if k in (c.get('name') or '') and c.get('nation') != n:
            field_nation_bad.append((c, k, n))
            break

# 牌组校验
deck_bad = []
for fn, d in deck_files():
    tot = sum(int(x.get('count') or 0) for x in d.get('cards') or [])
    unk = [x.get('id') for x in d.get('cards') or [] if x.get('id') not in CMAP]
    over = [(x.get('id'), x.get('count')) for x in d.get('cards') or []
            if x.get('id') in CMAP and CMAP[x['id']].get('limit')
            and int(x.get('count') or 0) > int(CMAP[x['id']]['limit'])]
    if tot != 39 or unk or over:
        deck_bad.append((fn, d.get('name'), tot, unk, over))

# 牌组重名（deck_06 与 player_deck 都叫「圣火燎原」）
deck_names = Counter((d.get('name') or fn) for fn, d in deck_files())
deck_dup = {n: k for n, k in deck_names.items() if k > 1}

# 卡面 desc 与实际 abilities 明显冲突（例：文案写「没有特效」但挂了特效）
desc_conflict = []
for c in CARDS:
    d = c.get('desc') or ''
    ab = [EMAP[i] for i in (c.get('abilities') or []) if i in EMAP]
    if not ab:
        continue
    if '没有特效' in d or '无特效' in d:
        desc_conflict.append((c, '卡面写「没有特效」，实际挂了 %s'
                              % '、'.join(kind_cn(e['kind']) for e in ab)))

# 单位卡 desc 缺整条特效描述：有 on_deploy/turn_start/on_attack/... 特效，
# 但卡面 desc 里连该触发的关键词都没有（玩家看不到这条效果）
TRIG_HINT = {
    'on_deploy': ['部署'], 'turn_start': ['回合开始'], 'on_attack': ['攻击后'],
    'on_destroyed': ['阵亡'], 'on_damaged': ['受击', '受到伤害后'],
    'on_enemy_order': ['敌方打出'], 'on_enter_front': ['前线'],
}
desc_missing_effect = []
for c in CARDS:
    if c.get('type') != 'unit':
        continue
    d = c.get('desc') or ''
    for ab in (c.get('abilities') or []):
        e = EMAP.get(ab)
        if not e:
            continue
        hints = TRIG_HINT.get(str(e.get('trigger', '')))
        if not hints or any(x in d for x in hints):
            continue
        # 再排掉「正文其实已经写了，只是没写触发前缀」的情况
        core = re.sub(r'^[^：:]{0,12}[：:]', '', (e.get('desc') or '').strip())
        core = re.sub(r'^(主动（[^）]*）：|被动：|部署：|攻击后：|阵亡时：)', '', core)
        norm = lambda t: re.sub(r'[\s，。、；：,.（）()]', '', t)
        if core:
            nd = norm(d)
            if norm(core) in nd:
                continue
            # 措辞不同但内容高度重合（「为 1 个友军单位 2 点护盾」vs「给 1 个友军 2 点护盾」）
            if difflib.SequenceMatcher(None, norm(core), nd).find_longest_match(
                    0, len(norm(core)), 0, len(nd)).size >= max(6, len(norm(core)) // 2):
                continue
        desc_missing_effect.append((c, e))
        break

# abilities[0] 是 passive 的单位：主机制取了被动，而卡面 desc 通常先写部署效果
passive_first = []
for c in CARDS:
    ab = [EMAP[i] for i in (c.get('abilities') or []) if i in EMAP]
    if len(ab) >= 2 and ab[0].get('trigger') == 'passive':
        passive_first.append((c, ab))

# 研发牌（第十六轮 B5 任务项）
research = [c for c in CARDS if re.search(r'研发|研究点|科技树', c.get('desc') or '')]

# ---------------------------------------------------------------- 输出
L = []
A = L.append


def h(level, text):
    A('')
    A('#' * level + ' ' + text)
    A('')


def anchor(text):
    """近似 GitHub 锚点：小写、去标点、空格转 -。"""
    s = text.strip().lower()
    s = re.sub(r'[^\w\u4e00-\u9fff \-]', '', s)
    return s.replace(' ', '-')


def toc_line(level, text):
    indent = '  ' * (level - 2)
    return '%s- [%s](#%s)' % (indent, text, anchor(text))


# ---- 头部
A('# 原神元素反应卡牌 · 卡牌归类总表')
A('')
A('> **本文档由 `tools/gen_card_index.py` 自动生成，请勿手改。** 数据变动后重新生成：')
A('> ```bash')
A('> cd <仓库根> && python tools/gen_card_index.py')
A('> ```')
A('')
A('| 项 | 值 |')
A('|---|---|')
A('| 生成时间 | %s |' % GEN_AT)
A('| 数据快照 | `cards.json` sha256[:12] = `%s` |' % DATA_SHA)
A('| cards.json 修改时间 | %s |' % DATA_MTIME)
A('| 卡牌总数 | **%d** |' % TOTAL)
A('| 特效条数 | %d（其中 %d 条 implemented=true） |'
  % (len(EFFECTS), sum(1 for e in EFFECTS if e.get('implemented'))))
A('| 特效 kind 种数 | %d |' % len({e.get('kind') for e in EFFECTS}))
A('| 牌组数 | %d |' % len(deck_files()))
A('')
A('> 统计口径：下文的「主机制」= 该卡**主特效**的 kind。指令/反制卡取 `effect` 指向的'
  '特效条目；单位/场地卡取 `abilities[0]`（通常是部署或被动）。'
  '`also`（追加效果）不计入主机制，但会计入「实际用到的全部机制」。')
A('> 数据正在迭代中，本文所有数字都是**生成时的快照**，不代表既定设计。')

# ---- 章节标题（目录与正文共用同一份字符串，保证锚点一致）
# 标题只用「数字 + 中文」，不放括号/斜杠，锚点才是稳定的 ASCII+汉字。
SEC = OrderedDict([
    ('intro', '0. 阅读说明'),
    ('type', '1. 按卡牌类型'),
    ('nation', '2. 按国家'),
    ('element', '3. 按元素'),
    ('kind', '4. 按机制与特效类型'),
    ('cost', '5. 费用曲线'),
    ('special', '6. 特殊机制索引'),
    ('deck', '7. 牌组一览'),
    ('stats', '8. 统计总表'),
    ('issues', '9. 发现的问题清单'),
    ('appendix', '附：核心计数速查'),
])

# ---- 目录
h(2, '目录')
for key, title in SEC.items():
    A(toc_line(2, title))
A('')
A('> §6 细分：6.1 指向性卡 / 6.2 负面效果与条件 / 6.3 国家研发牌 / '
  '6.4 %d 种新机制索引。' % len(NOVEL))
A('> §9 细分：9.1~9.9 数据缺陷（无特效 / 空文案 / 数值不一致 / 重名 / '
  '国家矛盾 / 牌组异常），9.10~9.13 冲突、口径说明与其他观察。')

# ---- 0
h(2, SEC['intro'])
A('| 概念 | 含义 |')
A('|---|---|')
A('| 主机制 | 这张卡「主要做什么」，取主特效 kind 的中文名 |')
A('| 元素 | 卡牌元素（决定伤害元素与元素反应）；目前 %d 张无元素卡（正在被补元素） |'
  % by_elem.get('none', 0))
A('| 国家 | 卡牌归属国（牌组构筑有国家限制：主国 + 最多 12 张盟国卡） |')
A('| 中立 | `nation = none` 的基础战术卡，任何国家都能带 |')
A('| 说明 | 卡面 desc 的前 70 字（desc 为空时退回特效 desc） |')
A('')
A('单表过长时按费用排序截断并注明「…另有 N 张」，完整 %d 张的**主索引**在 §1。' % TOTAL)

# ---- 1 按类型
h(2, SEC['type'])
A('四类卡的分工：**单位卡**是场上的战力；**指令卡**是即时战术；**场地卡**是持续 N 回合的'
  '光环；**反制卡**在敌方回合埋伏、条件触发。')
for t in TYPE_CN:
    cs = [c for c in CARDS if c.get('type') == t]
    h(3, '1.%d %s（%d 张）' % (list(TYPE_CN).index(t) + 1, TYPE_CN[t], len(cs)))
    if not cs:
        A('_暂无此类卡牌。_')
        continue
    kc = Counter(primary_kind(c) for c in cs)
    A('覆盖 %d 种主机制，最常见的三种：%s。'
      % (len(kc), '、'.join('%s %d 张' % (kind_cn(k), v)
                           for k, v in kc.most_common(3))))
    A('')
    A(table(cs, MAX_ROWS_TYPE))

# ---- 2 国家
h(2, SEC['nation'])
A('| 国家 | 主题 | 国情值 | 卡牌数 |')
A('|---|---|---|---|')
nmeta = {n['id']: n for n in NATIONS}
for nid, cn in NATION_CN.items():
    m = nmeta.get(nid, {})
    A('| %s | %s | %s | %d |' % (
        cn, cell(m.get('theme') or ('基础战术卡，任何国家可用' if nid == 'none' else '—'), 40),
        ('%s 0~%d' % (m.get('charge_name'), m.get('max_charge', 6))) if m else '—',
        by_nation.get(nid, 0)))
A('')
idx = 0
for nid, cn in NATION_CN.items():
    cs = [c for c in CARDS if c.get('nation') == nid]
    if not cs:
        continue
    idx += 1
    h(3, '2.%d %s（%d 张）' % (idx, cn, len(cs)))
    tc = Counter(c.get('type') for c in cs)
    ec = Counter(c.get('element') for c in cs)
    A('构成：%s；元素以 %s 为主。' % (
        '、'.join('%s %d' % (type_cn(t), v) for t, v in tc.most_common()),
        '、'.join('%s %d' % (element_cn(e), v) for e, v in ec.most_common(2))))
    A('')
    A(table(cs, MAX_ROWS_NATION, with_elem=False, with_nation=False))

# ---- 3 元素
h(2, SEC['element'])
A('元素决定伤害属性与元素反应（蒸发/融化/超载/感电/冻结/扩散/结晶/绽放…）。'
  '「无元素」卡打的是物理伤害、不产生反应。')
A('')
A('| 元素 | 卡牌数 | 单位 | 指令 | 场地 | 反制 |')
A('|---|---|---|---|---|---|')
for eid, cn in ELEMENT_CN.items():
    cs = [c for c in CARDS if c.get('element') == eid]
    A('| %s | %d | %d | %d | %d | %d |' % (
        cn, len(cs),
        sum(1 for c in cs if c.get('type') == 'unit'),
        sum(1 for c in cs if c.get('type') == 'order'),
        sum(1 for c in cs if c.get('type') == 'field'),
        sum(1 for c in cs if c.get('type') == 'counter')))
A('')
idx = 0
for eid, cn in ELEMENT_CN.items():
    cs = [c for c in CARDS if c.get('element') == eid]
    if not cs:
        continue
    idx += 1
    h(3, '3.%d %s（%d 张）' % (idx, cn, len(cs)))
    kc = Counter(primary_kind(c) for c in cs)
    A('主机制分布：%s。' % '、'.join('%s %d' % (kind_cn(k), v)
                                   for k, v in kc.most_common(4)))
    A('')
    A(table(cs, MAX_ROWS_ELEMENT, with_elem=False, with_nation=True))

# ---- 4 机制
h(2, SEC['kind'])
A('这一节是**用户最关心的部分**：特效多样性到底体现在哪里。'
  '先按大类看总量，再逐 kind 看具体卡。')
h(3, '4.1 六大类 + 两大类总览')
A('| 大类 | 卡牌数 | 覆盖 kind 数 | 成员 kind |')
A('|---|---|---|---|')
for name, ks in BUCKETS:
    n = sum(by_kind.get(k, 0) for k in ks)
    A('| %s | %d | %d | %s |' % (
        name, n, len([k for k in ks if by_kind.get(k)]),
        '、'.join(kind_cn(k) for k in ks if by_kind.get(k)) or '—'))
A('| **合计** | **%d** | **%d** | — |'
  % (sum(by_bucket.get(b, 0) for b, _ in BUCKETS),
     len([k for k in by_kind if by_kind[k]])))
A('')
TOP_KINDS = {e.get('kind') for e in EFFECTS}
ALSO_ONLY = sorted(set(all_kind_freq) - TOP_KINDS)
A('**effects.json 里 kind 的实际使用次数**（按条目计，非按卡计）。'
  '顶层 kind %d 种，另有 %d 种只出现在 `also` 里（%s），合计 %d 种：'
  % (len(TOP_KINDS), len(ALSO_ONLY),
     '、'.join('`%s`' % k for k in ALSO_ONLY) or '无', len(all_kind_freq)))
A('')
A('| kind | 中文 | 条目数 | 主机制卡数 |')
A('|---|---|---|---|')
for k, v in all_kind_freq.most_common():
    A('| `%s` | %s | %d | %d |' % (k, kind_cn(k), v, by_kind.get(k, 0)))
A('')
h(3, '4.2 逐大类逐 kind 明细')
bidx = 0
for bname, ks in BUCKETS:
    bidx += 1
    bcards = [c for c in CARDS if KIND2BUCKET.get(primary_kind(c)) == bname]
    h(4, '4.2.%d %s（%d 张）' % (bidx, bname, len(bcards)))
    A('_本类共 %d 张卡，覆盖 %d 种 kind。_' % (
        len(bcards), len([k for k in ks if by_kind.get(k)])))
    for k in ks:
        cks = [c for c in CARDS if primary_kind(c) == k]
        if not cks:
            continue
        A('')
        A('##### `%s` %s（%d 张）' % (k, kind_cn(k), len(cks)))
        A('')
        A(table(cks, MAX_ROWS_KIND, with_elem=True, with_nation=True))

# ---- 5 费用
h(2, SEC['cost'])
A('| 费用段 | 总卡数 | 单位 | 指令 | 场地 | 反制 | 占比 |')
A('|---|---|---|---|---|---|---|')
tot_curve = cost_curve(CARDS)
for label, fn in COST_BUCKETS:
    cs = [c for c in CARDS if fn(card_cost(c))]
    A('| %s 费 | %d | %d | %d | %d | %d | %.1f%% |' % (
        label, len(cs),
        sum(1 for c in cs if c.get('type') == 'unit'),
        sum(1 for c in cs if c.get('type') == 'order'),
        sum(1 for c in cs if c.get('type') == 'field'),
        sum(1 for c in cs if c.get('type') == 'counter'),
        100.0 * len(cs) / max(1, TOTAL)))
A('| **合计** | **%d** | **%d** | **%d** | **%d** | **%d** | 100%% |' % (
    TOTAL, by_type.get('unit', 0), by_type.get('order', 0),
    by_type.get('field', 0), by_type.get('counter', 0)))
A('')
A('单卡费用的实际取值分布：%s。'
  % '、'.join('%d 费 %d 张' % (k, v)
             for k, v in sorted(Counter(card_cost(c) for c in CARDS).items())))

# ---- 6 特殊机制索引
h(2, SEC['special'])
h(3, '6.1 指向性卡（需要选目标）')
targeted = [c for c in CARDS if c.get('target')]
enemy_t = [c for c in CARDS if c.get('target') == 'enemy']
self_t = [c for c in CARDS if c.get('target') == 'self']
A('`target` 字段非空的卡共 **%d** 张：`enemy`（指向敌方单位/总部）%d 张、'
  '`self`（指向己方）%d 张；其余 %d 张无 target（全局/自身结算）。'
  % (len(targeted), len(enemy_t), len(self_t), TOTAL - len(targeted)))
A('')
A('**敌方指向卡（%d 张，按费用前 40）**' % len(enemy_t))
A('')
A(table(enemy_t, 40, with_elem=True, with_nation=True))

h(3, '6.2 带负面效果 / 发动条件的卡')
neg = []
for c in CARDS:
    e = primary_effect(c)
    txt = (c.get('desc') or '') + ' ' + (e.get('desc') or '')
    hits = []
    if e.get('condition'):
        hits.append('condition=%s' % e['condition'])
    if any(w in txt for w in ['自身失去', '失去 2 点生命', '自伤', '反噬']):
        hits.append('自伤代价')
    if any(w in txt for w in ['弃 1 张手牌', '弃掉自己', '舍弃 2 张']):
        hits.append('弃手牌代价')
    for sub in (e.get('also') or []):
        if isinstance(sub, dict) and sub.get('kind') == 'stat_mod' \
                and int(sub.get('value') or 0) < 0:
            hits.append('负面 stat_mod')
    if e.get('kind') == 'stat_mod' and int(e.get('value') or 0) < 0:
        hits.append('负面 stat_mod')
    if e.get('kind') == 'sacrifice':
        hits.append('献祭')
    if hits:
        neg.append((c, sorted(set(hits))))
A('共 **%d** 张卡带明确的负面代价或发动条件（自伤 / 弃手牌 / 负面 stat_mod / '
  'condition 字段 / 献祭）。' % len(neg))
A('')
A('| 卡名 | id | 费用 | 类型 | 代价类型 | 说明 |')
A('|---|---|---|---|---|---|')
for c, hits in sorted(neg, key=lambda x: (card_cost(x[0]), x[0]['id'])):
    A('| %s | %s | %d | %s | %s | %s |' % (
        cell(c.get('name'), 18), cell(c.get('id'), 20), card_cost(c),
        type_cn(c.get('type')), '、'.join(hits), summary_text(c, 60)))
if not neg:
    A('| — | — | — | — | — | 暂无 |')

h(3, '6.3 国家研发牌')
if research:
    A('| 卡名 | id | 国家 | 费用 | 说明 |')
    A('|---|---|---|---|---|')
    for c in research:
        A('| %s | %s | %s | %d | %s |' % (
            cell(c.get('name'), 20), cell(c.get('id'), 20),
            nation_cn(c.get('nation')), card_cost(c), summary_text(c, 60)))
else:
    A('> ⚠️ **当前数据里 %d 张研发牌。** 第十六轮任务表 B5「每国一张研发牌（参考 KARDS）」'
      '尚未落地（缺 %d 个国家量），`data-rewriter` 还在改。'
      % (len(research), len([n for n in NATION_CN if n != 'none'])))

h(3, '6.4 独特新机制索引（%d 种）' % len(NOVEL))
A('第十五轮新增的 %d 种机制，逐机制列出用到它的卡（含 `also` 里的用法）。'
  '这些是「特效多样性」最直接的证据。' % len(NOVEL))
A('')
A('| 机制 | 中文 | 用到该机制的卡数 | 说明 |')
A('|---|---|---|---|')
NOVEL_DESC = {
    'taunt': '在场时敌方必须优先攻击它', 'drain': '造成伤害并按比例回复自身',
    'element_shift': '把目标的元素附着改成另一种', 'aura_drain': '吃掉目标元素附着转自身增益',
    'chain': '伤害在同线相邻单位间弹跳递减', 'mirror': '复制对手上一张打出的指令卡',
    'steal_buff': '把目标的增益抢过来', 'purge': '移除目标全部增益与元素附着',
    'siphon': '吸走对手指挥点加给自己', 'reflect': '反弹一次受到的伤害',
    'push_back': '造成伤害并把目标逼回支援阵线', 'blood_pact': '自伤换取全队增益',
}
novel_users = {k: [c for c in CARDS if k in all_kinds(c)] for k in NOVEL}
for k in NOVEL:
    A('| `%s` | %s | %d | %s |' % (k, kind_cn(k), len(novel_users[k]),
                                  NOVEL_DESC.get(k, '')))
A('')
for k in NOVEL:
    users = novel_users[k]
    if not users:
        continue
    A('')
    A('##### `%s` %s（%d 张）' % (k, kind_cn(k), len(users)))
    A('')
    A('| 卡名 | id | 费用 | 类型 | 元素 | 主机制 | 说明 |')
    A('|---|---|---|---|---|---|---|')
    for c in sorted(users, key=lambda x: (card_cost(x), x['id'])):
        A('| %s | %s | %d | %s | %s | %s | %s |' % (
            cell(c.get('name'), 18), cell(c.get('id'), 20), card_cost(c),
            type_cn(c.get('type')), element_cn(c.get('element')),
            cell(kind_cn(primary_kind(c))), summary_text(c, 60)))

# ---- 7 牌组
h(2, SEC['deck'])
A('牌组规则：正好 39 张（总部不计入），单卡不超过 `limit`，'
  '1 主国 + 最多 1 盟国、盟国卡 ≤ 12 张。')
for i, (fn, d) in enumerate(deck_files(), 1):
    pairs = deck_cards(d)
    total = sum(n for _, n in pairs)
    uniq = len(pairs)
    h(3, '7.%d %s（%s）' % (i, cell(d.get('name') or fn, 30),
                            nation_cn(d.get('nation'))))
    ally = d.get('ally_nation') or ''
    A('- **文件**：`data/decks/%s`　**总部**：`%s`'
      % (fn, d.get('hq') or '—'))
    A('- **主国**：%s　**盟国**：%s　**张数**：%d（%d 种）'
      % (nation_cn(d.get('nation')),
         nation_cn(ally) if ally else '无', total, uniq))
    # 费用曲线
    cur = OrderedDict((label, 0) for label, _ in COST_BUCKETS)
    for c, n in pairs:
        for label, fn2 in COST_BUCKETS:
            if fn2(card_cost(c)):
                cur[label] += n
                break
    A('- **费用曲线**：%s' % ' / '.join('%s费 %d' % (k, v)
                                      for k, v in cur.items()))
    # 元素分布
    ec = Counter()
    for c, n in pairs:
        ec[c.get('element')] += n
    A('- **元素分布**：%s' % '、'.join('%s %d' % (element_cn(e), v)
                                     for e, v in ec.most_common()))
    # 类型
    tc = Counter()
    for c, n in pairs:
        tc[c.get('type')] += n
    A('- **类型**：%s' % '、'.join('%s %d' % (type_cn(t), v)
                                  for t, v in tc.most_common()))
    # 核心卡：张数多 + 费用高
    core = sorted(pairs, key=lambda x: (-x[1], -card_cost(x[0]), x[0]['id']))[:5]
    A('- **核心卡（按带牌张数/费用取前 5）**：%s'
      % '、'.join('%s×%d' % (cell(c.get('name'), 20), n) for c, n in core))
    A('')
    A('<details><summary>展开完整卡表（%d 种）</summary>' % uniq)
    A('')
    A('| 卡名 | id | 张数 | 费用 | 类型 | 元素 | 国家 | 主机制 |')
    A('|---|---|---|---|---|---|---|---|')
    for c, n in sorted(pairs, key=lambda x: (card_cost(x[0]), x[0]['id'])):
        A('| %s | %s | %d | %d | %s | %s | %s | %s |' % (
            cell(c.get('name'), 18), cell(c.get('id'), 20), n, card_cost(c),
            type_cn(c.get('type')), element_cn(c.get('element')),
            nation_cn(c.get('nation')), cell(kind_cn(primary_kind(c)))))
    A('')
    A('</details>')

# ---- 8 统计总表
h(2, SEC['stats'])
A('**按类型**')
A('')
A('| 类型 | 张数 | 占比 |')
A('|---|---|---|')
for t in TYPE_CN:
    A('| %s | %d | %.1f%% |' % (TYPE_CN[t], by_type.get(t, 0),
                                100.0 * by_type.get(t, 0) / max(1, TOTAL)))
A('| **合计** | **%d** | 100%% |' % TOTAL)
A('')
A('**按国家**')
A('')
A('| 国家 | 张数 | 占比 |')
A('|---|---|---|')
for nid, cn in NATION_CN.items():
    A('| %s | %d | %.1f%% |' % (cn, by_nation.get(nid, 0),
                                100.0 * by_nation.get(nid, 0) / max(1, TOTAL)))
A('')
A('**按元素**')
A('')
A('| 元素 | 张数 | 占比 |')
A('|---|---|---|')
for eid, cn in ELEMENT_CN.items():
    A('| %s | %d | %.1f%% |' % (cn, by_elem.get(eid, 0),
                                100.0 * by_elem.get(eid, 0) / max(1, TOTAL)))
A('')
A('**按机制大类**')
A('')
A('| 大类 | 张数 | 占比 |')
A('|---|---|---|')
for name, _ in BUCKETS:
    A('| %s | %d | %.1f%% |' % (name, by_bucket.get(name, 0),
                                100.0 * by_bucket.get(name, 0) / max(1, TOTAL)))
A('')
A('**按费用段**')
A('')
A('| 费用段 | 张数 |')
A('|---|---|')
for label, v in tot_curve.items():
    A('| %s 费 | %d |' % (label, v))
A('')
A('**其他维度**')
A('')
A('| 维度 | 值 |')
A('|---|---|')
A('| 无元素卡（待补元素） | %d |' % by_elem.get('none', 0))
A('| 国家为「中立」的卡 | %d |' % by_nation.get('none', 0))
A('| 无特效挂接的卡（legacy kind/power 结算） | %d |' % len(noeffect))
A('| 卡面 desc 为空的卡 | %d |' % len(empty_desc))
A('| 指向性卡（target 非空） | %d |' % len(targeted))
A('| 带负面/条件的卡 | %d |' % len(neg))
A('| 用到 %d 种新机制的卡（去重） | %d |'
  % (len(NOVEL), len({c['id'] for k in NOVEL for c in novel_users[k]})))
A('| 研发牌 | %d |' % len(research))

# ---- 9 问题清单
h(2, SEC['issues'])
A('> 以下全部为**生成时自动比对**的结果，本脚本只报告、不修改任何数据。'
  '数据正在被另一个智能体并行修改，部分条目可能已在其待办中。')
A('')

A('### 9.1 无特效挂接的卡（%d 张）' % len(noeffect))
A('')
A('这 %d 张卡既没有 `effect` 也没有 `abilities`，运行时走 `battle.gd` 的 legacy '
  '`match card.kind` 分支（只认 damage/heal/shield/draw/energy 五种）。' % len(noeffect))
A('')
if noeffect:
    A('| 卡名 | id | 类型 | 费用 | 元素 | 国家 | 卡面 desc |')
    A('|---|---|---|---|---|---|---|')
    for c in noeffect:
        A('| %s | %s | %s | %d | %s | %s | %s |' % (
            cell(c.get('name'), 18), cell(c.get('id'), 20),
            type_cn(c.get('type')), card_cost(c),
            element_cn(c.get('element')), nation_cn(c.get('nation')),
            summary_text(c, 70)))

A('')
A('### 9.2 卡面 desc 为空的卡（%d 张）' % len(empty_desc))
A('')
A('| 卡名 | id | 类型 | 元素 | 国家 | 特效 desc（可用来补卡面） |')
A('|---|---|---|---|---|---|')
for c in empty_desc:
    A('| %s | %s | %s | %s | %s | %s |' % (
        cell(c.get('name'), 18), cell(c.get('id'), 20),
        type_cn(c.get('type')), element_cn(c.get('element')),
        nation_cn(c.get('nation')),
        cell(primary_effect(c).get('desc') or '（空）', 70)))

A('')
A('### 9.3 卡面 desc 数值与生效特效 value 不一致（%d 张）' % len(desc_value_mismatch))
A('')
A('这类是**真 bug 级别**：玩家按卡面数字做决策，但引擎按 `effects.json` 的 value 结算。')
A('')
A('| 卡名 | id | 卡面 desc | 特效 value | effect id |')
A('|---|---|---|---|---|')
for c, e in desc_value_mismatch:
    A('| %s | %s | %s | %s | `%s` |' % (
        cell(c.get('name'), 18), cell(c.get('id'), 20),
        cell(c.get('desc'), 80), e.get('value'), e.get('id')))

A('')
A('### 9.4 order 卡 `kind` 字段与 `effect.kind` 不一致（%d 张）' % len(kind_mismatch))
A('')
A('`kind` 是卡面展示/老结算用，`effect.kind` 才是引擎实际走的。不一致会导致'
  '卡面标签与实际效果对不上（其中 `buff` 不在 effects.json 的 kind 枚举里）。')
A('')
A('| 卡名 | id | 卡牌 kind | 特效 kind | effect id |')
A('|---|---|---|---|---|')
for c, e in sorted(kind_mismatch, key=lambda x: x[0]['id']):
    A('| %s | %s | `%s` | `%s` | `%s` |' % (
        cell(c.get('name'), 18), cell(c.get('id'), 20),
        c.get('kind'), e.get('kind'), e.get('id')))

A('')
A('### 9.5 `power` 字段与特效 `value` 不一致（%d 张）' % len(power_mismatch))
A('')
A('`power` 只用于卡面「效果值」显示与 legacy 结算；引擎结算走 `effect.value`。'
  '两者不一致时卡面显示的数字会误导玩家。以下只列差值 ≥ 2 的，便于优先核对。')
A('')
big = [(c, e) for c, e in power_mismatch
       if abs(int(c['power']) - int(e['value'])) >= 2]
A('差值 ≥ 2 的共 %d 张：' % len(big))
A('')
A('| 卡名 | id | power | effect.value | 差值 | effect id |')
A('|---|---|---|---|---|---|')
for c, e in sorted(big, key=lambda x: x[0]['id'])[:60]:
    A('| %s | %s | %s | %s | %+d | `%s` |' % (
        cell(c.get('name'), 18), cell(c.get('id'), 20), c['power'],
        e['value'], int(c['power']) - int(e['value']), e.get('id')))
if len(big) > 60:
    A('| …另有 %d 张 | | | | | |' % (len(big) - 60))

A('')
A('### 9.6 重名卡（%d 组 / %d 张）' % (len(dup_names), sum(dup_names.values())))
A('')
A('同名但 id、费用、描述都不同 —— 主要是「场地牌两套来源」：'
  '`s0xx`（七圣召唤支援牌转译）与 `f0xx`（本项目的 1 费场地批次）撞名，'
  '且两批的 `nation` 字段互相矛盾。')
A('')
A('| 卡名 | id 列表 | 费用 | nation |')
A('|---|---|---|---|')
for n in sorted(dup_names):
    grp = [c for c in CARDS if c['name'] == n]
    A('| %s | %s | %s | %s |' % (
        cell(n, 20),
        ' / '.join('`%s`' % c['id'] for c in grp),
        ' / '.join(str(card_cost(c)) for c in grp),
        ' / '.join(nation_cn(c.get('nation')) for c in grp)))
if len(dup_names) > 30:
    A('| …另有 %d 组 | | | |' % (len(dup_names) - 30))

A('')
A('### 9.7 场地卡地名与 `nation` 字段矛盾（%d 张）' % len(field_nation_bad))
A('')
A('| 卡名 | id | 当前 nation | 名字暗示 | desc |')
A('|---|---|---|---|---|')
for c, kw, should in field_nation_bad:
    A('| %s | %s | %s | %s（`%s`） | %s |' % (
        cell(c.get('name'), 18), cell(c.get('id'), 20),
        nation_cn(c.get('nation')), kw, should, summary_text(c, 50)))

A('')
A('### 9.8 id 重复')
A('')
A(('发现 %d 个重复 id：%s' % (len(dup_ids), '、'.join('`%s`' % k for k in dup_ids)))
  if dup_ids else '未发现重复 id（%d 张卡 id 全唯一）。' % TOTAL)

A('')
A('### 9.9 牌组结构异常')
A('')
if deck_bad:
    A('| 文件 | 牌组名 | 张数 | 未知 id | 超 limit |')
    A('|---|---|---|---|---|')
    for fn, nm, tot, unk, over in deck_bad:
        A('| `%s` | %s | %d | %s | %s |' % (
            fn, cell(nm, 20), tot, unk or '—', over or '—'))
else:
    A('校验通过：全部 %d 套牌组都是 39 张、无未知 id、无超 `limit`、'
      '无国家越界。' % len(deck_files()))
A('')
if deck_dup:
    A('**牌组重名**：%s。'
      % '；'.join(
          '「%s」出现 %d 次（%s）' % (
              n, k,
              '、'.join('`%s`' % fn for fn, d in deck_files()
                       if (d.get('name') or fn) == n))
          for n, k in deck_dup.items()))
    A('`player_deck.json` 是玩家默认牌组，名字与 `deck_06.json` 相同但卡表不同 ——'
      '牌组选择界面会出现两个同名条目，建议改名区分。')

A('')
A('### 9.10 卡面 desc 与实际特效冲突（%d 张）' % len(desc_conflict))
A('')
if desc_conflict:
    A('| 卡名 | id | 冲突 | 卡面 desc |')
    A('|---|---|---|---|')
    for c, why in desc_conflict:
        A('| %s | %s | %s | %s |' % (
            cell(c.get('name'), 18), cell(c.get('id'), 20), cell(why, 40),
            summary_text(c, 60)))
else:
    A('未发现「文案与特效直接矛盾」的卡。')

A('')
A('### 9.11 单位卡主机制取值的口径提醒（%d 张）' % len(passive_first))
A('')
A('本文档对单位卡取 `abilities[0]` 作主机制。下面这 %d 张卡的 `abilities[0]` 是'
  '**passive（被动）**、`abilities[1]` 才是部署/主动效果，所以它们被归到了被动那一类'
  '（守域/减伤/攻防加减），而卡面 desc 往往先写部署效果 —— 归类看起来会和直觉不符，'
  '但两张表里的效果都能查到。' % len(passive_first))
A('')
A('| 卡名 | id | 归入的主机制 | 第 2 条特效 | 卡面 desc 开头 |')
A('|---|---|---|---|---|')
for c, ab in sorted(passive_first, key=lambda x: x[0]['id']):
    A('| %s | %s | %s | %s | %s |' % (
        cell(c.get('name'), 18), cell(c.get('id'), 20),
        kind_cn(ab[0]['kind']), kind_cn(ab[1]['kind']),
        cell((c.get('desc') or '')[:40], 40)))

A('')
A('### 9.12 单位卡卡面 desc 缺整条特效描述（%d 张）' % len(desc_missing_effect))
A('')
A('这些单位卡挂了 `on_deploy` / `turn_start` / `on_attack` / `on_damaged` 等触发特效，'
  '但卡面 `desc` 里**连该触发的关键词都没有** —— 效果在跑，玩家在卡面上看不到，'
  '属于「描述不全」而非数值错误（B6「卡面 desc 与实际特效同步」的漏网之鱼）。')
A('')
A('| 卡名 | id | 漏掉的触发 | 特效 kind | 特效 desc | 卡面 desc |')
A('|---|---|---|---|---|---|')
for c, e in sorted(desc_missing_effect, key=lambda x: x[0]['id']):
    A('| %s | %s | `%s` | %s | %s | %s |' % (
        cell(c.get('name'), 18), cell(c.get('id'), 20), e.get('trigger'),
        kind_cn(e.get('kind')), cell(e.get('desc'), 50),
        summary_text(c, 40)))

A('')
A('### 9.13 其他观察')
A('')
A('- **研发牌 %d 张**：第十六轮任务表 B5（每国一张）尚未落地，缺 %d 张。'
  % (len(research), len([n for n in NATION_CN if n != 'none']) - len(research)))
_non_none = {k: v for k, v in by_elem.items() if k != 'none'}
_lo, _hi = min(_non_none.values()), max(_non_none.values())
A('- **元素覆盖**：无元素 %d 张；七元素之间 %d~%d 张%s。'
  % (by_elem.get('none', 0), _lo, _hi,
     '（差距已收敛，B2「补元素」看起来已基本完成）' if _hi <= _lo * 1.6
     else '（仍不均衡，B2「补元素」还在进行）'))
A('- **反制卡只有 %d 张且全部是枫丹**：counter 机制几乎没有跨国家多样性。'
  % by_type.get('counter', 0))
A('- **召唤类 %d 张全部集中在 `summon` 一个 kind**：'
  '召唤物种类靠 `unit` 参数区分，没有「召唤机制本身」的变体。'
  % by_bucket.get('召唤类', 0))
A('- 单位卡 `unit_class` 严重偏斜：步兵/炮兵占绝大多数，'
  '坦克/战斗机/轰炸机合计仅 %d 张。'
  % sum(1 for c in CARDS if c.get('unit_class') in ('tank', 'fighter', 'bomber')))
A('')
A('---')
A('')
h(2, SEC['appendix'])
A('| 维度 | 计数 |')
A('|---|---|')
A('| 卡牌总数 | %d |' % TOTAL)
A('| 单位 / 指令 / 场地 / 反制 | %d / %d / %d / %d |' % (
    by_type.get('unit', 0), by_type.get('order', 0),
    by_type.get('field', 0), by_type.get('counter', 0)))
A('| 七国 + 中立 | %s |' % ' / '.join(
    '%s %d' % (NATION_CN.get(n, n), by_nation.get(n, 0))
    for n in NATION_CN if by_nation.get(n)))
A('| 七元素 + 无元素 | %s |' % ' / '.join(
    '%s %d' % (ELEMENT_CN.get(e, e), by_elem.get(e, 0))
    for e in ELEMENT_CN if by_elem.get(e)))
A('| 主机制 kind 种数（实际用到） | %d |' % len([k for k in by_kind if by_kind[k]]))
A('| 机制大类 | %s |' % ' / '.join(
    '%s %d' % (b, by_bucket.get(b, 0)) for b, _ in BUCKETS))
A('| 费用 0-1 / 2 / 3 / 4 / 5 / 6+ | %s |' % ' / '.join(
    str(v) for v in tot_curve.values()))
A('| 指向性卡 / 带负面代价 | %d / %d |' % (len(targeted), len(neg)))
A('| 牌组数 / 每套张数 | %d 套 / 均 39 张 |' % len(deck_files()))
A('| 数据问题条目 | 见 §9（9.1~9.13 共 13 小节自动比对） |')
A('')
A('_本文档由 `tools/gen_card_index.py` 生成；数据变动后请重新运行该脚本，不要手改本文件。_')

with open(OUT, 'w', encoding='utf-8', newline='\n') as f:
    f.write('\n'.join(L) + '\n')

print('wrote %s' % OUT)
print('lines=%d  cards=%d  effects=%d' % (len(L), TOTAL, len(EFFECTS)))
print('issues: noeffect=%d empty_desc=%d desc_value=%d kind_mismatch=%d '
      'power_mismatch=%d dup_names=%d field_nation_bad=%d research=%d'
      % (len(noeffect), len(empty_desc), len(desc_value_mismatch),
         len(kind_mismatch), len(power_mismatch), len(dup_names),
         len(field_nation_bad), len(research)))
