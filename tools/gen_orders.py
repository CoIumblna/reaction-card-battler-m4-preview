# -*- coding: utf-8 -*-
"""指令卡（事件牌）表：七圣召唤事件牌 → KARDS 化指令。

和角色表同样的原则：**一条一条手写**，不靠正则猜。
每条 = (名字, 元素, 特效 spec, 备注)

特效 spec 的字段与 effects.json 一致（trigger 恒为 on_deploy，因为指令卡打出即结算）：
  kind:  damage / heal / shield / draw / stat_mod / suppress / bounce /
         execute / mill / ramp / summon / deny_draw / reduce_damage
  scope: enemy_unit / all_enemy / friendly_unit / all_friendly / self / enemy_hq
  value: 数值

费用按 KARDS 官方回归的定价锚点算（见 gen_cards.py 里的 dmg_cost / hq_dmg_cost），
再按目标数量与附加效果微调 —— 每张卡的 cost 在下面显式写死，可读可审。
"""


def O(name, element, kind, scope, value=0, cost=1, desc='', target='enemy', **kw):
    d = {'name': name, 'element': element, 'kind': kind, 'scope': scope,
         'value': value, 'cost': cost, 'desc': desc, 'target': target}
    d.update(kw)
    return d


ORDERS = [
    # ---- 直伤 ---------------------------------------------------------
    O('送你一程', 'none', 'damage', 'enemy_unit', 4, 4,
      '对一个敌方单位造成 4 点伤害。'),
    O('护法之誓', 'none', 'damage', 'all_enemy', 2, 4,
      '对所有敌方单位造成 2 点伤害。'),
    O('可控性去危害化式定向爆破', 'none', 'damage', 'all_enemy', 3, 5,
      '对所有敌方单位造成 3 点伤害。'),
    O('岩与契约', 'geo', 'damage', 'enemy_unit', 6, 6,
      '对一个敌方单位造成 6 点伤害。'),
    O('火与战争', 'fire', 'damage', 'enemy_unit', 5, 5,
      '对一个敌方单位造成 5 点火焰伤害。'),
    O('水与正义', 'water', 'damage', 'enemy_unit', 5, 5,
      '对一个敌方单位造成 5 点水系伤害。'),
    O('雷与永恒', 'lightning', 'damage', 'enemy_unit', 5, 5,
      '对一个敌方单位造成 5 点雷电伤害。'),
    O('风与自由', 'wind', 'damage', 'enemy_unit', 4, 4,
      '对一个敌方单位造成 4 点风系伤害。'),
    O('下落斩', 'none', 'damage', 'enemy_hq', 4, 5,
      '对敌方总部造成 4 点伤害。'),
    O('旧日鏖战', 'none', 'damage', 'enemy_hq', 6, 8,
      '对敌方总部造成 6 点伤害。'),
    O('愚人众的阴谋', 'none', 'damage', 'enemy_hq', 2, 2,
      '对敌方总部造成 2 点伤害，并压制一个敌方单位。',
      extra='suppress'),

    # ---- 治疗 / 护盾 ---------------------------------------------------
    O('甜甜花酿鸡', 'none', 'heal', 'friendly_unit', 3, 2,
      '恢复一个友军单位 3 点生命。', target='self'),
    O('蒙德土豆饼', 'none', 'heal', 'friendly_unit', 5, 2,
      '恢复一个友军单位 5 点生命。', target='self'),
    O('松茸酿肉卷', 'none', 'heal', 'all_friendly', 2, 1,
      '全体友军恢复 2 点生命。', target='self'),
    O('水仙十字大冒险', 'water', 'heal', 'friendly_unit', 4, 2,
      '恢复一个友军单位 4 点生命，并令其攻击力 +1。', target='self',
      extra='buff_attack'),
    O('莲花酥', 'none', 'shield', 'friendly_unit', 4, 2,
      '给一个友军单位 4 点护盾。', target='self'),
    O('黄油蟹蟹', 'none', 'shield', 'all_friendly', 2, 1,
      '全体友军获得 2 点护盾。', target='self'),
    O('抗争之日·碎梦之时', 'none', 'reduce_damage', 'friendly_unit', 2, 2,
      '一个友军单位本回合受到的伤害减 2。', target='self'),
    O('元素共鸣：坚定之岩', 'geo', 'shield', 'friendly_unit', 3, 2,
      '给一个友军单位 3 点护盾。', target='self'),
    O('元素共鸣：愈疗之水', 'water', 'heal', 'all_friendly', 2, 1,
      '全体友军恢复 2 点生命。', target='self'),

    # ---- 抽牌 / 资源 ---------------------------------------------------
    O('运筹帷幄', 'none', 'draw', 'self', 2, 2, '抽 2 张牌。', target='self'),
    O('草与智慧', 'geo', 'draw', 'self', 1, 1, '抽 1 张牌。', target='self'),
    O('最好的伙伴！', 'none', 'ramp', 'self', 2, 1, '本回合获得 2 点指挥点。', target='self'),
    O('星天之兆', 'none', 'ramp', 'self', 1, 0, '本回合获得 1 点指挥点。', target='self'),
    O('白垩之术', 'none', 'ramp', 'self', 2, 1, '获得 2 点指挥点。', target='self'),
    O('元素共鸣：交织之火', 'fire', 'ramp', 'self', 1, 0, '获得 1 点指挥点。', target='self'),
    O('元素共鸣：交织之冰', 'ice', 'ramp', 'self', 1, 0, '获得 1 点指挥点。', target='self'),
    O('元素共鸣：交织之雷', 'lightning', 'ramp', 'self', 1, 0, '获得 1 点指挥点。', target='self'),
    O('元素共鸣：交织之风', 'wind', 'ramp', 'self', 1, 0, '获得 1 点指挥点。', target='self'),
    O('元素共鸣：交织之水', 'water', 'ramp', 'self', 1, 0, '获得 1 点指挥点。', target='self'),
    O('元素共鸣：交织之草', 'geo', 'ramp', 'self', 1, 0, '获得 1 点指挥点。', target='self'),
    O('元素共鸣：交织之岩', 'geo', 'ramp', 'self', 1, 0, '获得 1 点指挥点。', target='self'),
    O('海中寻宝', 'none', 'draw', 'self', 3, 3, '抽 3 张牌。', target='self'),
    O('飞行队出击！', 'none', 'draw', 'self', 2, 2, '抽 2 张牌，并弃掉对手牌库顶 1 张。', target='self',
      extra='mill'),

    # ---- 强化 ---------------------------------------------------------
    O('重攻击', 'none', 'stat_mod', 'friendly_unit', 3, 2,
      '一个友军单位攻击力 +3。', target='self', stat='attack'),
    O('仙跳墙', 'fire', 'stat_mod', 'friendly_unit', 4, 2,
      '一个友军单位攻击力 +4。', target='self', stat='attack'),
    O('刺身拼盘', 'none', 'stat_mod', 'all_friendly', 1, 1,
      '全体友军攻击力 +1。', target='self', stat='attack'),
    O('唐杜尔烤鸡', 'fire', 'stat_mod', 'all_friendly', 2, 1,
      '全体友军攻击力 +2。', target='self', stat='attack'),
    O('浮槃之歌', 'none', 'stat_mod', 'all_friendly', 2, 1,
      '全体友军攻击力 +2，并抽 1 张牌。', target='self', stat='attack', extra='draw'),
    O('元素共鸣：粉碎之冰', 'ice', 'stat_mod', 'friendly_unit', 3, 2,
      '一个友军单位攻击力 +3。', target='self', stat='attack'),
    O('元素共鸣：热诚之火', 'fire', 'stat_mod', 'friendly_unit', 3, 2,
      '一个友军单位攻击力 +3。', target='self', stat='attack'),

    # ---- 干扰 ---------------------------------------------------------
    O('旧时庭园', 'none', 'suppress', 'enemy_unit', 1, 2,
      '压制一个敌方单位（下个回合它不能行动）。'),
    O('裁定之时', 'none', 'deny_draw', 'self', 1, 2,
      '对手下回合少抽 1 张牌。', target='self'),
    O('坍陷与契机', 'none', 'deny_draw', 'self', 2, 3,
      '对手下 2 个回合各少抽 1 张牌。', target='self'),
    O('救命稻草', 'none', 'bounce', 'enemy_unit', 1, 2,
      '将一个敌方单位退回它的支援阵线。'),
    O('清扫时间', 'none', 'mill', 'self', 3, 4,
      '对手弃掉牌库顶 2 张牌。', target='self'),
    O('切断补给', 'none', 'mill', 'self', 4, 5,
      '对手弃掉牌库顶 3 张牌。', target='self'),
    O('斩首行动', 'none', 'execute', 'enemy_unit', 2, 4,
      '消灭一个攻击力不高于 2 的敌方单位。'),
    O('旧日之影', 'none', 'execute', 'enemy_unit', 3, 5,
      '消灭一个攻击力不高于 3 的敌方单位。'),

    # ---- 召唤 ---------------------------------------------------------
    O('愚人众伏兵', 'none', 'summon', 'self', 1, 2,
      '召唤 1 个 2/2 的愚人众伏兵。', target='self',
      unit={'id': 'token_troop', 'name': '愚人众伏兵', 'attack': 2, 'hp': 2}),
    O('深渊的呼唤', 'none', 'summon', 'self', 1, 2,
      '召唤 1 个 3/3 的丘丘人。', target='self',
      unit={'id': 'token_hilichurl', 'name': '丘丘人', 'attack': 3, 'hp': 3}),
    O('旁白的注脚', 'none', 'summon', 'self', 1, 2,
      '召唤 2 个 1/2 的积木小人。', target='self', count=2,
      unit={'id': 'token_block', 'name': '积木小人', 'attack': 1, 'hp': 2}),
    O('邪龙的苏醒', 'none', 'summon', 'self', 1, 2,
      '召唤 1 个 4/4 的邪龙。', target='self',
      unit={'id': 'token_dragon', 'name': '邪龙', 'attack': 4, 'hp': 4}),

    # ---- 复合 ---------------------------------------------------------
    O('提瓦特煎蛋', 'none', 'heal', 'friendly_unit', 2, 1,
      '恢复一个友军单位 2 点生命，并给它 1 点护盾。', target='self', extra='shield1'),
    O('神宝迁宫祝词', 'none', 'stat_mod', 'friendly_unit', 2, 2,
      '一个友军单位攻击力 +2 且获得 2 点护盾。', target='self', stat='attack',
      extra='shield2'),
    O('镀金旅团的茶歇', 'none', 'draw', 'self', 1, 1,
      '抽 1 张牌，并使一个友军单位攻击力 +1。', target='self', extra='buff_attack'),
    O('月与故乡', 'none', 'draw', 'self', 1, 1,
      '抽 1 张牌，本回合获得 1 点指挥点。', target='self', extra='ramp1'),
    O('齐聚共饮', 'none', 'draw', 'self', 3, 3,
      '抽 3 张牌，并恢复全体友军 1 点生命。', target='self', extra='heal_all1'),
    O('水仙十字的馈赠', 'water', 'heal', 'all_friendly', 3, 2,
      '全体友军恢复 3 点生命，并获得 1 点护盾。', target='self', extra='shield1'),
    # ================================================================ 第二批
    # 用户：「你的指令过少，建议加入更多指令」。以下每条仍然逐张对齐七圣原文本，
    # 费用按 KARDS 锚点算（单体伤害 ≈ 1+0.7×p，全体 ≈ 2+(p-1)×1.6，打总部 ≈ 2+1×p）。
    # ---- 直伤：不同目标类型分开定价（KARDS 就是「限兵种更便宜」） -----
    O('兽肉薄荷卷', 'none', 'damage', 'enemy_unit', 5, 4,
      '对一个敌方单位造成 5 点伤害。'),
    O('北地烟熏鸡', 'none', 'damage', 'enemy_unit', 3, 2,
      '对一个敌方单位造成 3 点伤害。'),
    O('削月筑阳真君', 'geo', 'damage', 'all_enemy', 3, 6,
      '对所有敌方单位造成 3 点伤害。'),
    O('三月重临', 'ice', 'damage', 'enemy_hq', 5, 7,
      '对敌方总部造成 5 点伤害。'),
    O('归火圣夜巡礼', 'fire', 'damage', 'all_enemy', 2, 4,
      '对所有敌方单位造成 2 点伤害。'),

    # ---- 单体增益（KARDS 的 buff 指令一般 1~2 费） --------------------
    O('宝石闪闪', 'none', 'stat_mod', 'friendly_unit', 3, 2,
      '一个友军单位攻击力 +3。', target='self', stat='attack'),
    O('丰稔之赐', 'none', 'heal', 'friendly_unit', 5, 2,
      '恢复一个友军单位 5 点生命。', target='self'),
    O('快问快答', 'none', 'draw', 'self', 2, 2,
      '抽 2 张牌。'),

    # ---- 干扰：压制 / 逼退 / 弃牌 / 断抽 ------------------------------
    O('快快缝补术', 'none', 'suppress', 'enemy_unit', 1, 2,
      '压制一个敌方单位，它下个回合不能行动。'),
    O('交给我吧！', 'none', 'bounce', 'enemy_unit', 1, 3,
      '将一个敌方单位退回它的支援阵线（清除它的行动状态）。'),
    O('一掷乾坤', 'none', 'mill', 'enemy_unit', 3, 2,
      '对手弃掉牌库顶的 3 张牌。'),
    O('封锁令', 'none', 'deny_draw', 'all_enemy', 1, 3,
      '对手下个回合不能抽牌。'),

    # ---- 斩杀 / 处决（高费，有攻击力上限） ----------------------------
    O('护法之誓·斩', 'none', 'execute', 'enemy_unit', 4, 4,
      '消灭一个攻击力不高于 4 的敌方单位。'),

    # ---- 指挥点 --------------------------------------------------------
    O('大梦的曲调', 'none', 'ramp', 'self', 2, 1,
      '本回合获得 2 点指挥点。', target='self'),
    O('万家灶火', 'none', 'ramp', 'self', 3, 2,
      '本回合获得 3 点指挥点。', target='self'),

    # ---- 减伤护体 ------------------------------------------------------
    O('碎梦之盾', 'none', 'reduce_damage', 'friendly_unit', 3, 2,
      '一个友军单位本回合受到的伤害减 3。', target='self'),

    # ---- 召唤 ----------------------------------------------------------
    O('愉舞欢游', 'none', 'summon', 'self', 1, 3,
      '召唤 1 个 5/5 的幻影。', target='self',
      unit={'id': 'token_phantom', 'name': '幻影', 'attack': 5, 'hp': 5}),
    O('强劲冲浪拍档！', 'water', 'summon', 'self', 2, 3,
      '召唤 2 个 2/2 的浪花。', target='self', count=2,
      unit={'id': 'token_wave', 'name': '浪花', 'attack': 2, 'hp': 2}),
]
