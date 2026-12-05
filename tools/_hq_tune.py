# -*- coding: utf-8 -*-
"""总部强度调参：改 effects.json 里某条 hq_* 的字段，跑 deck_01 vs hq_default 隔离对局。"""
import io, json, os, subprocess, sys
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
E_PATH = os.path.join(ROOT, 'data', 'tables', 'effects.json')
GODOT = os.environ.get('GODOT', r'C:\Users\LD\Desktop\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe')

def patch(eid, **kw):
    d = json.load(io.open(E_PATH, encoding='utf-8'))
    for e in d['effects']:
        if e['id'] == eid:
            for k, v in kw.items():
                if v is None:
                    e.pop(k, None)
                else:
                    e[k] = v
    io.open(E_PATH, 'w', encoding='utf-8', newline='\n').write(
        json.dumps(d, ensure_ascii=False, indent='\t') + '\n')

def run(deck_a, deck_b='_t_hq_default.json', games=40):
    out = subprocess.run([GODOT, '--headless', '--path', ROOT, '--script',
                          'res://tools/balance_sim.gd', '--', '--games', str(games),
                          '--deck-a', deck_a, '--deck-b', deck_b],
                         capture_output=True, text=True, timeout=600).stdout
    p = t = '?'
    for line in out.splitlines():
        if '玩家胜率' in line:
            p = line.split('玩家胜率 ')[1].split('%')[0]
        if '平均回合' in line:
            t = line.split('平均回合 ')[1].split('（')[0]
    return p, t

if __name__ == '__main__':
    spec = json.loads(sys.argv[1])
    for eid, kw in spec.items():
        patch(eid, **kw)
        print('%-16s %s -> %s' % (eid, kw, run('_t_hq_default.json', '_t_hq_default.json') if False else ''))
    for eid in spec:
        pass
