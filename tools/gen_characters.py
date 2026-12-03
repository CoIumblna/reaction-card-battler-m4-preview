# -*- coding: utf-8 -*-
"""角色表：七圣召唤角色 → KARDS 化单位。

每条 = (角色名, 兵科, 攻击, 防御, 关键词[], 技能, 技能说明, 卡面说明)

**技能栏是手写的，不是正则猜的**：每个角色都照着它原本的元素战技/元素爆发翻过来，
招式名保留（「兔兔伯爵」还是「兔兔伯爵」），机制换成 KARDS 的说法
（召唤物 → 衍生物进场；穿透伤害 → 对所有敌方单位；治疗 → 恢复；附魔 → 攻击力 +N）。

数值依据 tools/gen_cards.py 里的 KARDS 回归模型：
  cost = 0.72*atk + 0.41*def - 0.90 + Σ关键词溢价 + 0.45*技能数
所以这里只写「这角色该有多强」，费用由模型算出来，不手填。
"""


def S(name, trigger, scope, kind, value=0, desc='', **kw):
    """技能简写。trigger: deploy/attack/damaged/death/turn/passive"""
    t = {'deploy': 'on_deploy', 'attack': 'on_attack', 'damaged': 'on_damaged',
         'death': 'on_destroyed', 'turn': 'turn_start', 'passive': 'passive',
         'front': 'on_enter_front', 'order': 'on_enemy_order'}[trigger]
    d = {'name': name, 'trigger': t, 'scope': scope, 'kind': kind, 'desc': desc}
    if value or kind in ('stat_mod', 'damage', 'heal', 'shield', 'draw', 'ramp',
                         'mill', 'bounce', 'execute', 'suppress', 'reduce_damage',
                         'deny_draw'):
        d['value'] = value
    d.update(kw)
    return d


# 蒙德 ------------------------------------------------------------------
MONDE = [
    ('安柏', 'artillery', 3, 5, ['overwatch'],
     S('爆弹玩偶', 'deploy', 'self', 'summon', 1,
       '部署：召唤 1 个 1/2 的兔兔伯爵。',
       unit={'id': 'token_bunny', 'name': '兔兔伯爵', 'attack': 1, 'hp': 2})),
    ('凯亚', 'infantry', 3, 4, ['shock'],
     S('霜袭', 'deploy', 'enemy_unit', 'damage', 3, '部署：对 1 个敌方单位造成 3 点冰元素伤害。',
       element='ice')),
    ('丽莎', 'artillery', 3, 4, ['overwatch'],
     S('苍雷', 'deploy', 'enemy_unit', 'damage', 2, '部署：对 1 个敌方单位造成 2 点伤害并压制它。',
       element='lightning', extra='suppress')),
    ('芭芭拉', 'infantry', 1, 6, ['salvage'],
     S('闪耀奇迹', 'deploy', 'all_friendly', 'heal', 3, '部署：全体友军恢复 3 点生命。')),
    ('迪卢克', 'tank', 5, 5, ['heavy_armor:1'],
     S('黎明', 'attack', 'self', 'stat_mod', 2, '该单位攻击后，攻击力 +2（每场战斗一次）。',
       stat='attack', once=True)),
    ('雷泽', 'infantry', 5, 4, ['blitz'],
     S('雷牙', 'deploy', 'self', 'stat_mod', 1, '部署：该单位攻击力 +1。', stat='attack')),
    ('温迪', 'artillery', 3, 5, ['alpine'],
     S('风神之诗', 'deploy', 'all_enemy', 'damage', 1, '部署：对所有敌方单位造成 1 点穿透伤害。')),
    ('琴', 'infantry', 3, 5, ['salvage'],
     S('蒲公英之风', 'deploy', 'all_friendly', 'heal', 2, '部署：全体友军恢复 2 点生命。')),
    ('班尼特', 'infantry', 2, 5, ['bond'],
     S('美妙旅程', 'deploy', 'adjacent_friendly', 'stat_mod', 2, '部署：相邻友军攻击力 +2。',
       stat='attack')),
    ('诺艾尔', 'tank', 3, 6, ['guard'],
     S('大扫除', 'deploy', 'self', 'shield', 4, '部署：该单位获得 4 点护盾。')),
    ('菲谢尔', 'artillery', 4, 4, ['overwatch'],
     S('至夜幻现', 'deploy', 'all_enemy', 'damage', 2,
       '部署：对所有敌方单位造成 2 点穿透伤害。')),
    ('砂糖', 'infantry', 2, 4, [],
     S('风灵作成', 'deploy', 'all_friendly', 'stat_mod', 1, '部署：全体友军攻击力 +1。',
       stat='attack')),
    ('莫娜', 'artillery', 3, 4, ['covert'],
     S('星命定轨', 'deploy', 'enemy_unit', 'damage', 4, '部署：对 1 个敌方单位造成 4 点伤害。')),
    ('迪奥娜', 'infantry', 1, 6, ['guard'],
     S('猫爪', 'deploy', 'self', 'shield', 5, '部署：该单位获得 5 点护盾。')),
    ('阿贝多', 'infantry', 3, 5, [],
     S('阳华', 'deploy', 'all_friendly', 'shield', 2, '部署：全体友军获得 2 点护盾。')),
    ('罗莎莉亚', 'infantry', 4, 4, ['ambush'],
     S('噬罪的告解', 'attack', 'self', 'draw', 1, '该单位攻击后抽 1 张牌（每场战斗一次）。',
       once=True)),
    ('优菈', 'tank', 5, 5, ['heavy_armor:1'],
     S('凝浪之光剑', 'death', 'all_enemy', 'damage', 4,
       '该单位阵亡时，对所有敌方单位造成 4 点伤害。')),
    ('米卡', 'infantry', 2, 5, ['mobilize'],
     S('灵翼同行', 'deploy', 'adjacent_friendly', 'stat_mod', 1, '部署：相邻友军攻击力 +1。',
       stat='attack')),
]

# 璃月 ------------------------------------------------------------------
LIYUE = [
    ('香菱', 'infantry', 3, 4, [],
     S('锅巴出击', 'deploy', 'self', 'summon', 1, '部署：召唤 1 个 2/2 的锅巴。',
       unit={'id': 'token_guoba', 'name': '锅巴', 'attack': 2, 'hp': 2})),
    ('行秋', 'infantry', 3, 5, [],
     S('裁雨留虹', 'deploy', 'all_friendly', 'shield', 2, '部署：全体友军获得 2 点护盾。')),
    ('北斗', 'tank', 5, 5, ['ambush'],
     S('斫雷', 'deploy', 'self', 'shield', 3, '部署：该单位获得 3 点护盾。')),
    ('凝光', 'artillery', 4, 4, ['overwatch'],
     S('天权崩玉', 'deploy', 'enemy_unit', 'damage', 6, '部署：对 1 个敌方单位造成 6 点伤害。')),
    ('重云', 'infantry', 4, 4, [],
     S('云开星落', 'deploy', 'enemy_unit', 'damage', 5, '部署：对 1 个敌方单位造成 5 点伤害。')),
    ('刻晴', 'infantry', 4, 4, ['blitz'],
     S('天街巡游', 'deploy', 'all_enemy', 'damage', 2, '部署：对所有敌方单位造成 2 点伤害。')),
    ('七七', 'infantry', 2, 6, ['salvage'],
     S('仙法·寒病鬼差', 'turn', 'friendly_hq', 'heal', 2,
       '我方回合开始时，总部恢复 2 点防御。')),
    ('甘雨', 'artillery', 4, 5, ['overwatch'],
     S('降众天华', 'deploy', 'all_enemy', 'damage', 1, '部署：对所有敌方单位造成 1 点穿透伤害。')),
    ('胡桃', 'infantry', 4, 5, [],
     S('安神秘法', 'damaged', 'self', 'stat_mod', 2, '该单位受到伤害后，攻击力 +2。',
       stat='attack')),
    ('烟绯', 'artillery', 3, 4, ['overwatch'],
     S('丹书立约', 'deploy', 'enemy_unit', 'execute', 2,
       '部署：消灭 1 个攻击力不高于 2 的敌方单位。')),
    ('申鹤', 'infantry', 3, 5, ['alpine'],
     S('仰灵威召役', 'deploy', 'self', 'stat_mod', 2, '部署：该单位攻击力 +2。', stat='attack')),
    ('云堇', 'infantry', 2, 6, ['guard'],
     S('破嶂见旌仪', 'deploy', 'all_friendly', 'stat_mod', 1, '部署：全体友军攻击力 +1。',
       stat='attack')),
    ('夜兰', 'artillery', 4, 4, ['covert'],
     S('渊图玲珑骰', 'attack', 'self', 'draw', 1, '该单位攻击后抽 1 张牌。')),
    ('瑶瑶', 'infantry', 1, 5, ['salvage'],
     S('玉颗珊珊月中落', 'turn', 'all_friendly', 'heal', 1, '我方回合开始时，全体友军恢复 1 点生命。')),
    ('白术', 'infantry', 2, 6, ['salvage'],
     S('愈气全形论', 'deploy', 'all_friendly', 'heal', 3, '部署：全体友军恢复 3 点生命。')),
    ('嘉明', 'infantry', 4, 4, ['blitz'],
     S('瑞兽登高楼', 'deploy', 'enemy_unit', 'damage', 3, '部署：对 1 个敌方单位造成 3 点伤害。')),
    ('闲云', 'infantry', 2, 5, ['alpine'],
     S('朝起鹤云', 'deploy', 'all_friendly', 'stat_mod', 1, '部署：全体友军攻击力 +1。', stat='attack')),
    ('蓝砚', 'infantry', 2, 5, [],
     S('剪羽', 'deploy', 'enemy_unit', 'bounce', 1, '部署：将 1 个敌方单位退回其支援阵线。')),
]

# 稻妻 ------------------------------------------------------------------
INAZUMA = [
    ('神里绫华', 'infantry', 4, 4, ['blitz'],
     S('霜灭', 'deploy', 'enemy_unit', 'damage', 3, '部署：对 1 个敌方单位造成 3 点伤害并压制它。',
       element='ice', extra='suppress')),
    ('宵宫', 'artillery', 4, 4, ['overwatch'],
     S('琉金云间草', 'attack', 'adjacent_friendly', 'stat_mod', 3, '该单位攻击后，相邻友军攻击力 +3。',
       stat='attack')),
    ('雷电将军', 'infantry', 4, 5, [],
     S('奥义·梦想真说', 'turn', 'self', 'ramp', 1, '我方回合开始时，获得 1 点指挥点。')),
    ('珊瑚宫心海', 'artillery', 2, 6, ['salvage'],
     S('海人化羽', 'turn', 'all_friendly', 'heal', 1, '我方回合开始时，全体友军恢复 1 点生命。')),
    ('八重神子', 'artillery', 3, 5, ['overwatch'],
     S('大密法·天狐显真', 'deploy', 'all_enemy', 'damage', 2, '部署：对所有敌方单位造成 2 点伤害。')),
    ('荒泷一斗', 'tank', 6, 6, ['heavy_armor:1'],
     S('最恶鬼王', 'passive', 'self', 'stat_mod', 2, '该单位攻击力 +2。', stat='attack')),
    ('枫原万叶', 'infantry', 3, 4, ['alpine'],
     S('千早振', 'deploy', 'enemy_unit', 'bounce', 1, '部署：将 1 个敌方单位退回其支援阵线。')),
    ('神里绫人', 'infantry', 5, 4, ['blitz'],
     S('神里流·水囿', 'deploy', 'self', 'stat_mod', 1, '部署：该单位攻击力 +1。', stat='attack')),
    ('久岐忍', 'infantry', 2, 5, ['salvage'],
     S('越祓雷草之轮', 'turn', 'self', 'heal', 2, '我方回合开始时，该单位恢复 2 点生命。')),
    ('鹿野院平藏', 'infantry', 4, 4, ['blitz'],
     S('聚风蹴', 'attack', 'all_friendly', 'stat_mod', 1, '该单位攻击后，全体友军攻击力 +1。',
       stat='attack')),
    ('早柚', 'infantry', 3, 5, ['covert'],
     S('呜呼流·小貉退散', 'deploy', 'enemy_unit', 'suppress', 1, '部署：压制 1 个敌方单位。')),
    ('托马', 'infantry', 2, 6, ['guard'],
     S('烈烧佑命', 'deploy', 'adjacent_friendly', 'shield', 3, '部署：相邻友军获得 3 点护盾。')),
    ('五郎', 'infantry', 2, 5, ['guard'],
     S('犬坂吠吠方圆阵', 'deploy', 'all_friendly', 'shield', 2, '部署：全体友军获得 2 点护盾。')),
    ('九条裟罗', 'artillery', 3, 5, ['overwatch'],
     S('天狗咒雷', 'deploy', 'enemy_unit', 'damage', 3, '部署：对 1 个敌方单位造成 3 点伤害。')),
]

# 须弥 ------------------------------------------------------------------
SUMERU = [
    ('提纳里', 'artillery', 4, 4, ['overwatch'],
     S('造生缠藤箭', 'deploy', 'all_enemy', 'damage', 1, '部署：对所有敌方单位造成 1 点穿透伤害。')),
    ('柯莱', 'artillery', 3, 4, ['overwatch'],
     S('猫猫秘宝', 'deploy', 'self', 'summon', 1, '部署：召唤 1 个 2/3 的柯里安巴。',
       unit={'id': 'token_collei', 'name': '柯里安巴', 'attack': 2, 'hp': 3})),
    ('多莉', 'infantry', 2, 5, [],
     S('镇灵之灯', 'deploy', 'self', 'ramp', 2, '部署：获得 2 点指挥点。')),
    ('赛诺', 'infantry', 4, 4, ['blitz'],
     S('圣仪·煟煌随狼行', 'deploy', 'self', 'stat_mod', 2, '部署：该单位攻击力 +2。', stat='attack')),
    ('妮露', 'infantry', 3, 5, ['salvage'],
     S('浮莲舞步', 'turn', 'all_friendly', 'shield', 1, '我方回合开始时，全体友军获得 1 点护盾。')),
    ('纳西妲', 'artillery', 3, 5, ['overwatch'],
     S('所闻遍计', 'deploy', 'all_enemy', 'suppress', 1, '部署：压制所有敌方单位。')),
    ('莱依拉', 'infantry', 1, 6, ['guard'],
     S('垂裳端凝之夜', 'deploy', 'self', 'shield', 4, '部署：该单位获得 4 点护盾。')),
    ('珐露珊', 'artillery', 3, 5, ['alpine'],
     S('抟风秘道', 'deploy', 'all_friendly', 'stat_mod', 2, '部署：全体友军攻击力 +2。',
       stat='attack')),
    ('坎蒂丝', 'infantry', 2, 6, ['guard'],
     S('苍鹭之盾', 'deploy', 'self', 'shield', 3, '部署：该单位获得 3 点护盾。')),
    ('迪希雅', 'tank', 5, 6, ['heavy_armor:1'],
     S('炎啸狮子咬', 'deploy', 'enemy_unit', 'damage', 3, '部署：对 1 个敌方单位造成 3 点伤害。')),
    ('艾尔海森', 'infantry', 5, 4, ['blitz'],
     S('殊境·显象缚结', 'deploy', 'self', 'stat_mod', 1, '部署：该单位攻击力 +1。', stat='attack')),
    ('流浪者', 'artillery', 4, 4, ['alpine'],
     S('狂言·式乐五番', 'deploy', 'enemy_unit', 'damage', 5, '部署：对 1 个敌方单位造成 5 点伤害。')),
]

# 枫丹 ------------------------------------------------------------------
FONTAINE = [
    ('林尼', 'artillery', 4, 4, ['overwatch'],
     S('大魔术·灵迹巡游', 'deploy', 'self', 'summon', 1, '部署：召唤 1 个 2/2 的怪笑猫猫帽。',
       unit={'id': 'token_lyney', 'name': '怪笑猫猫帽', 'attack': 2, 'hp': 2})),
    ('琳妮特', 'infantry', 3, 4, ['covert'],
     S('谜影障身法', 'deploy', 'enemy_unit', 'suppress', 1, '部署：压制 1 个敌方单位。')),
    ('菲米尼', 'tank', 4, 6, ['heavy_armor:1'],
     S('浮冰增压', 'passive', 'self', 'reduce_damage', 1, '受到的所有伤害减 1。')),
    ('那维莱特', 'artillery', 5, 5, ['overwatch'],
     S('潮水啊，我已归来', 'deploy', 'all_enemy', 'damage', 1,
       '部署：对所有敌方单位造成 1 点穿透伤害。')),
    ('莱欧斯利', 'tank', 5, 6, [],
     S('黑金狼噬', 'passive', 'self', 'stat_mod', 2, '该单位攻击力 +2。', stat='attack')),
    ('芙宁娜', 'infantry', 2, 6, ['salvage'],
     S('万众狂欢', 'turn', 'self', 'draw', 1, '我方回合开始时抽 1 张牌。')),
    ('夏洛蒂', 'artillery', 3, 4, ['overwatch'],
     S('取景·逆光照相', 'deploy', 'enemy_unit', 'damage', 2, '部署：对 1 个敌方单位造成 2 点伤害并压制它。',
       extra='suppress')),
    ('娜维娅', 'tank', 5, 6, ['heavy_armor:1'],
     S('如霰澄天的鸣礼', 'deploy', 'all_enemy', 'damage', 1, '部署：对所有敌方单位造成 1 点伤害。')),
    ('夏沃蕾', 'artillery', 3, 5, ['overwatch'],
     S('圆阵掷弹爆轰术', 'deploy', 'enemy_unit', 'damage', 4, '部署：对 1 个敌方单位造成 4 点伤害。')),
    ('千织', 'infantry', 4, 4, ['blitz'],
     S('羽袖一触', 'deploy', 'self', 'summon', 1, '部署：召唤 1 个 2/2 的袖。',
       unit={'id': 'token_chiori', 'name': '袖', 'attack': 2, 'hp': 2})),
    ('克洛琳德', 'infantry', 5, 4, ['blitz'],
     S('残光将终', 'attack', 'self', 'heal', 2, '该单位攻击后恢复 2 点生命。')),
    ('希格雯', 'infantry', 1, 5, ['salvage'],
     S('弹跳水疗法', 'turn', 'all_friendly', 'heal', 1, '我方回合开始时，全体友军恢复 1 点生命。')),
    ('艾梅莉埃', 'artillery', 4, 4, ['overwatch'],
     S('柔灯之匣', 'deploy', 'enemy_unit', 'damage', 3, '部署：对 1 个敌方单位造成 3 点伤害。')),
]

# 纳塔 / 其他 ------------------------------------------------------------
NATLAN = [
    ('玛拉妮', 'infantry', 4, 4, ['blitz'],
     S('爆瀑飞弹', 'deploy', 'self', 'summon', 1, '部署：召唤 1 个 3/2 的鲨鲨飞弹。',
       unit={'id': 'token_mualani', 'name': '鲨鲨飞弹', 'attack': 3, 'hp': 2})),
    ('基尼奇', 'infantry', 5, 4, ['covert'],
     S('向伟大圣龙致意', 'deploy', 'enemy_unit', 'damage', 4, '部署：对 1 个敌方单位造成 4 点伤害。')),
    ('希诺宁', 'infantry', 2, 6, ['guard'],
     S('音火锻淬', 'deploy', 'adjacent_friendly', 'shield', 3, '部署：相邻友军获得 3 点护盾。')),
    ('恰斯卡', 'artillery', 4, 4, ['overwatch'],
     S('煻风追影', 'deploy', 'all_enemy', 'damage', 1, '部署：对所有敌方单位造成 1 点伤害。')),
    ('玛薇卡', 'tank', 7, 6, ['heavy_armor:1'],
     S('燔天之时', 'attack', 'enemy_unit', 'damage', 3, '该单位攻击后，对一个敌方单位造成 3 点伤害。')),
    ('茜特菈莉', 'infantry', 3, 5, ['salvage'],
     S('诸曜饬令', 'turn', 'self', 'shield', 2, '我方回合开始时，该单位获得 2 点护盾。')),
    ('欧洛伦', 'infantry', 3, 4, ['covert'],
     S('暝色诱捕', 'deploy', 'enemy_unit', 'suppress', 1, '部署：压制 1 个敌方单位。')),
    ('达达利亚', 'infantry', 5, 4, ['blitz'],
     S('极恶技·尽灭闪', 'deploy', 'enemy_unit', 'damage', 5, '部署：对 1 个敌方单位造成 5 点伤害。')),
    ('阿蕾奇诺', 'tank', 6, 5, ['heavy_armor:1'],
     S('厄月将升', 'damaged', 'self', 'heal', 2, '该单位受到伤害后恢复 2 点生命。')),
    ('哥伦比娅', 'artillery', 3, 5, ['overwatch'],
     S('夜与晨曦的叙事诗', 'deploy', 'all_enemy', 'damage', 2, '部署：对所有敌方单位造成 2 点伤害。')),
]

# 三个原本出现在旧卡池、七圣里没有的角色（扩展位）
EXTRA = [
    ('迪卢克·逆焰', 'tank', 6, 5, ['heavy_armor:1'],
     S('逆焰之刃', 'attack', 'self', 'stat_mod', 3, '该单位攻击后，攻击力 +3（每场战斗一次）。',
       stat='attack', once=True)),
]

ALL_CHARACTERS = MONDE + LIYUE + INAZUMA + SUMERU + FONTAINE + NATLAN
