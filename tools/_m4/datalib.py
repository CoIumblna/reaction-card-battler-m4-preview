import json, os, re, io, sys
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
CJ = os.path.join(ROOT, 'data', 'tables', 'cards.json')
EJ = os.path.join(ROOT, 'data', 'tables', 'effects.json')

def load():
    with io.open(CJ, encoding='utf-8') as f:
        cj = json.load(f)
    with io.open(EJ, encoding='utf-8') as f:
        ej = json.load(f)
    return cj, ej

def save(cj, ej):
    with io.open(CJ, 'w', encoding='utf-8', newline='\n') as f:
        json.dump(cj, f, ensure_ascii=False, indent=1)
        f.write('\n')
    with io.open(EJ, 'w', encoding='utf-8', newline='\n') as f:
        json.dump(ej, f, ensure_ascii=False, indent=1)
        f.write('\n')

def cmap(cj): return {c['id']: c for c in cj['cards']}
def emap(ej): return {e['id']: e for e in ej['effects']}

def put_effect(ej, e):
    """在 effects 列表里按 id 覆盖或追加（emap 只是索引，写回去必须走列表）。"""
    lst = ej['effects']
    for i, x in enumerate(lst):
        if x.get('id') == e['id']:
            lst[i] = e
            return
    lst.append(e)

def del_effect(ej, eid):
    ej['effects'] = [x for x in ej['effects'] if x.get('id') != eid]

def show(cj, ej, ids):
    C, E = cmap(cj), emap(ej)
    for i in ids:
        c = C.get(i)
        print('---', i, json.dumps(c, ensure_ascii=False) if c else 'NO CARD')
        for a in (c or {}).get('abilities', []) or []:
            print('    eff', a, json.dumps(E.get(a), ensure_ascii=False))
        if c and c.get('effect'):
            print('    eff', c['effect'], json.dumps(E.get(c['effect']), ensure_ascii=False))
