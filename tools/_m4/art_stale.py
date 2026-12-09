# -*- coding: utf-8 -*-
"""统计「数据改了但卡面图没重生成」的卡数。

卡面图（assets/cards_full/*.webp）由 tools/gen_card_art.py 渲染，
真正画进图里的字段：name / cost / attack / defense / desc / keywords / unit_class
（nation / rarity 走图标）。这之外的字段（effect/element/power/nation/...）改了不影响图。

输出：新增卡（图不存在）、渲染字段变动卡（图过期）两类清单 + 合计。
"""
import json
import os
import subprocess

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def git_show(path):
    try:
        out = subprocess.run(['git', 'show', 'HEAD:' + path], cwd=ROOT,
                             capture_output=True, check=True)
        return json.loads(out.stdout.decode('utf-8'))
    except Exception:
        return None


RENDER = ('name', 'cost', 'attack', 'defense', 'desc', 'keywords', 'unit_class')

cur = {c['id']: c for c in json.load(open(os.path.join(ROOT, 'data/tables/cards.json'),
                                          encoding='utf-8'))['cards']}
old_raw = git_show('data/tables/cards.json')
old = {c['id']: c for c in (old_raw or {}).get('cards', [])}

new_ids, stale = [], []
for cid, c in cur.items():
    if cid not in old:
        new_ids.append(cid)
        continue
    o = old[cid]
    for k in RENDER:
        if c.get(k) != o.get(k):
            stale.append((cid, k))
            break

art_dir = os.path.join(ROOT, 'assets/cards_full')
missing_art = [cid for cid in cur if not os.path.exists(os.path.join(art_dir, cid + '.webp'))]

out = {
    'render_fields': list(RENDER),
    'new_cards': sorted(new_ids),
    'stale_cards': sorted({s[0] for s in stale}),
    'stale_detail': sorted(stale),
    'missing_art': sorted(missing_art),
}
out['total_need_regen'] = len(set(out['new_cards']) | set(out['stale_cards']) | set(out['missing_art']))
with open(os.path.join(ROOT, 'logs/m4/art_stale.json'), 'w', encoding='utf-8', newline='\n') as f:
    f.write(json.dumps(out, ensure_ascii=False, indent=2) + '\n')

print('渲染字段：', ', '.join(RENDER))
print('新增卡（无图）：%d' % len(out['new_cards']))
print('渲染字段变动（图过期）：%d' % len(out['stale_cards']))
print('图缺失：%d' % len(out['missing_art']))
print('需要重生成合计：%d' % out['total_need_regen'])
