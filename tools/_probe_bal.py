# -*- coding: utf-8 -*-
"""平衡探针：临时改一处源码 → 跑指定对局 → 还原本。用于定位「哪个机制在拉开七国差距」。"""
import io, os, subprocess, sys
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GODOT = r'C:\Users\LD\Desktop\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe'

def run(a, b, games=40):
    out = subprocess.run([GODOT, '--headless', '--path', ROOT, '--script',
                          'res://tools/balance_sim.gd', '--', '--games', str(games),
                          '--deck-a', a, '--deck-b', b],
                         capture_output=True, text=True, timeout=900).stdout
    for l in out.splitlines():
        if '玩家胜率' in l:
            return float(l.split('玩家胜率 ')[1].split('%')[0])
    return -1.0

def swap(path, old, new):
    p = os.path.join(ROOT, path)
    s = io.open(p, encoding='utf-8').read()
    assert old in s, old[:60]
    io.open(p, 'w', encoding='utf-8', newline='\n').write(s.replace(old, new, 1))

def restore(path, old, new):
    p = os.path.join(ROOT, path)
    s = io.open(p, encoding='utf-8').read()
    io.open(p, 'w', encoding='utf-8', newline='\n').write(s.replace(new, old, 1))

CASES = [('_n_02.json', '_n_01.json'), ('_n_02.json', '_n_04.json'), ('_n_02.json', '_n_05.json')]
