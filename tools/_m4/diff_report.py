# -*- coding: utf-8 -*-
"""只读：按「改动类别」把当前工作区 vs git HEAD 的 cards/effects 差异归类，供交付报告引用。"""
import json
import os
import subprocess

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def head_json(path):
    out = subprocess.run(['git', 'show', 'HEAD:' + path], cwd=ROOT, capture_output=True)
    return json.loads(out.stdout.decode('utf-8'))


def cur_json(path):
    with open(os.path.join(ROOT, path), encoding='utf-8') as f:
        return json.load(f)


cur = {c['id']: c for c in cur_json('data/tables/cards.json')['cards']}
head = {c['id']: c for c in head_json('data/tables/cards.json')['cards']}
cur_e = {e['id']: e for e in cur_json('data/tables/effects.json')['effects']}
head_e = {e['id']: e for e in head_json('data/tables/effects.json')['effects']}

added = sorted(i for i in cur if i not in head)
mod = sorted(i for i in cur if i in head and json.dumps(cur[i], sort_keys=True, ensure_ascii=False)
             != json.dumps(head[i], sort_keys=True, ensure_ascii=False))

# P0 D 组 19 条
D = "g004 g010 g014 g015 g025 g033 g043 g045 g047 g053 g057 g059 g063 g069 g072 g074 g078 g081 g082".split()
E5 = "o046 o047 fire_bolt water_blade_o thunder_strike".split()
F5 = "g051 g079 a019 a045 ao037".split()
P1 = ['a053']
P2S = "g005 g032 a034 s002 s011".split()
F32 = ("s001 s003 s004 s005 s006 s007 s008 f01 f03 f04 f05 f07 f13 f15 f19 f22 f24 f25"
       " f26 f27 f28 f29 f30 f32 f33 f34 f36 f38 f39 f40 f41 f20").split()

print('HEAD cards=%d  now=%d  (+%d)' % (len(head), len(cur), len(added)))
print('新增 id: %s' % ' '.join(added))
print('修改 %d 张' % len(mod))

groups = {
    'P0-D 19 张单位卡补部署特效': D,
    'P0-E 5 张数字差 1': E5,
    'P0-F 5 张 mark 卡补真伤': F5,
    'P1 a053 元素/国家': P1,
    'P2 4.1 强度 + 4.2 卯师傅': P2S,
    'P2 4.3 场地国家 32 张': F32,
}
for k, v in groups.items():
    done = [i for i in v if i in cur and (i not in head or json.dumps(cur[i], sort_keys=True) != json.dumps(head[i], sort_keys=True))]
    print('  %-24s 应修 %2d  实际变动 %2d' % (k, len(v), len(done)))

# 全量 element / nation / power / desc 变动
def diff_field(f, pred=None):
    return [i for i in mod if not pred or pred(i)]

el = [i for i in mod if (cur[i].get('element') != head[i].get('element'))]
el_none = [i for i in el if head[i].get('element') == 'none']
el_real = [i for i in el if head[i].get('element') != 'none']
print('element 变动 %d（其中 none→X 补全 %d，真修正 %d）' % (len(el), len(el_none), len(el_real)))
print('  真修正: %s' % ' '.join('%s:%s->%s' % (i, head[i]['element'], cur[i]['element']) for i in el_real))

nat = [i for i in mod if cur[i].get('nation') != head[i].get('nation')]
print('nation 变动 %d' % len(nat))

pw = [i for i in mod if cur[i].get('power') != head[i].get('power')]
print('power 变动 %d' % len(pw))

dc = [i for i in mod if cur[i].get('desc') != head[i].get('desc')]
print('desc 变动 %d' % len(dc))

st = [i for i in mod if cur[i].get('story') != head[i].get('story')]
print('story 变动 %d' % len(st))

at = [i for i in mod if (cur[i].get('attack'), cur[i].get('defense'), cur[i].get('cost'))
      != (head[i].get('attack'), head[i].get('defense'), head[i].get('cost'))]
print('攻/防/费 变动 %d: %s' % (len(at), ' '.join(
    '%s(%s/%s/%s->%s/%s/%s)' % (i, head[i].get('cost'), head[i].get('attack'), head[i].get('defense'),
                                cur[i].get('cost'), cur[i].get('attack'), cur[i].get('defense')) for i in at)))

ab = [i for i in mod if json.dumps(cur[i].get('abilities'), sort_keys=True)
      != json.dumps(head[i].get('abilities'), sort_keys=True)]
print('abilities 变动 %d' % len(ab))

print('\n新增 effects: %d' % len([k for k in cur_e if k not in head_e]))
print('修改 effects: %d' % len([k for k in cur_e if k in head_e
                                and json.dumps(cur_e[k], sort_keys=True) != json.dumps(head_e[k], sort_keys=True)]))
print('删除 effects: %d %s' % (len([k for k in head_e if k not in cur_e]),
                               ' '.join(k for k in head_e if k not in cur_e)))
