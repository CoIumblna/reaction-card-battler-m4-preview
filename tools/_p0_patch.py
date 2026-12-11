# -*- coding: utf-8 -*-
"""P0 数据修复补丁（一次性脚本，跑完可删）。
按 A1~A7 逐条改 data/tables/effects.json 与 cards.json，保持 indent=2 原格式。
"""
import json, io, sys

E_PATH = "data/tables/effects.json"
C_PATH = "data/tables/cards.json"


def load(p):
    with io.open(p, encoding="utf-8") as f:
        return json.load(f)


def dump(p, d):
    with io.open(p, "w", encoding="utf-8", newline="\n") as f:
        f.write(json.dumps(d, ensure_ascii=False, indent=2))
        f.write("\n")


effects = load(E_PATH)
cards = load(C_PATH)
by_e = {e["id"]: e for e in effects["effects"]}
by_c = {c["id"]: c for c in cards["cards"]}
log = []

# ---------------- A1：19 张召唤卡 unit.hp 3 -> 2（以卡面 desc 的 1/2 为准）
A1 = ("ao031 ao036 ao062 ao069 ao083 ao115 ao116 ao208 ao220 ao221 ao287 ao290 "
      "ao293 ao322 ao356 ao385 ao400 ao401 ao413").split()
for cid in A1:
    e = by_e["ord_" + cid]
    assert e["unit"]["hp"] == 3, e["id"]
    assert "1/2" in by_c[cid]["desc"], cid
    e["unit"]["hp"] = 2
log.append("A1: %d 张 summon.unit.hp 3->2" % len(A1))

# ---------------- A2：断抽方向（scope:"self" 会断自己，改成 all_enemy）
# 引擎 battle.gd `_apply_one_effect` 的 deny_draw 分支：
#   var blocked_side := src.owner if scope == "self" else foe
# 只要不是 "self"，就断对手；"enemy" 不是合法 scope，用 all_enemy（其它断抽卡也这么写）。
for cid, val in (("o043", 1), ("o044", 2)):
    e = by_e["ord_" + cid]
    assert e["kind"] == "deny_draw" and e["scope"] == "self"
    e["scope"] = "all_enemy"
    by_c[cid]["target"] = "enemy"
log.append("A2: o043/o044 scope self->all_enemy")

# ---------------- A3：穿透（damage 走 _absorb_by_shield + take_damage，护盾全吃）
# 引擎里没有「穿透 kind」，splash 只打同线**其它**单位（不含目标自己），
# 所以给 damage 加 pierce 标记，在 _effect_damage 里跳过护盾与减伤。
e = by_e["lk_g026_0"]
assert e["kind"] == "damage" and e["scope"] == "all_enemy"
e["pierce"] = True
log.append("A3: lk_g026_0 加 pierce=true")

# ---------------- A4：压制丢失
# g011 主动技 lk_g011_1 只立案不压制 -> 补 also suppress（also 在 _apply_effect_on_targets 里认）
e = by_e["lk_g011_1"]
assert e["kind"] == "mark"
e["also"] = [{"kind": "suppress", "value": 1, "scope": "enemy_unit"}]
# g069 sk_g069 用 extra:"suppress"，但 extra 只在 _play_order_effect（指令卡路径）里读，
# 单位 on_deploy 走 _dispatch_effects 不经过它 -> 改成 also
e = by_e["sk_g069"]
assert e.pop("extra", None) == "suppress"
e["also"] = [{"kind": "suppress", "value": 1, "scope": "enemy_unit"}]
log.append("A4: lk_g011_1 / sk_g069 加 also suppress")

# ---------------- A5：单体变全体（all_friendly -> friendly_unit）
for cid in ("ao155", "ao163", "ao311"):
    e = by_e["ord_" + cid]
    assert e["kind"] == "stat_mod" and e["scope"] == "all_friendly"
    e["scope"] = "friendly_unit"
log.append("A5: ao155/ao163/ao311 scope all_friendly->friendly_unit")

# ---------------- A6：隐藏效果（选 b：删掉卡面没写的那段能力，效果定义保留）
# sk_g060（部署打 3）与 sk_g038（攻击后相邻友军 +3）都不在卡面上。
for cid, drop in (("g060", "sk_g060"), ("g038", "sk_g038")):
    ab = by_c[cid]["abilities"]
    assert drop in ab, (cid, ab)
    ab.remove(drop)
log.append("A6: g060 去掉 sk_g060、g038 去掉 sk_g038")

dump(E_PATH, effects)
dump(C_PATH, cards)
for line in log:
    print(line)
