# -*- coding: utf-8 -*-
"""
【第三十八轮警示】本脚本是第 1~20 轮的老生成器，内嵌的 effects 定义里有 414 条已在
第三十八轮被当孤儿删掉（如 front_pressure / hq_barrage / greyhound / entrench …）。
现在重跑本脚本会把 cards.json / effects.json 用旧数据覆盖 —— 除非你是要重建老数据，
否则不要运行它。当前数据的手工来源见 docs/第三十八轮-孤儿effect清理.md。

卡池生成器：七圣召唤原始数据 → KARDS 化的本作卡表。

设计原则（用户要求）：
  1. **根据每个角色原有的技能**做 KARDS 化改造，不是随便填攻防。
     角色的元素战技 / 元素爆发决定它挂哪个特效、拿什么数值，招式名保留。
  2. 数值按 KARDS 官方 1662 张卡的回归模型定价。
  3. 每张卡都有一句 KARDS 语言风格的效果说明（`desc`），战斗里随时可查。

平衡模型（来自对 KARDS 官方卡的回归，详见 docs/BALANCE-MODEL.md）：
  白板单位  cost ≈ 0.72*atk + 0.41*def - 0.90        (R²=0.88, n=16)
  带特效单位 cost ≈ 0.58*atk + 0.38*def + 0.24*op - 0.10 (R²=0.71, n=593)
  → 防御 ≈ 攻击的 0.57 倍价值；关键词/特效按档位加溢价。
  指令卡实测锚点：
    通用单体 3 费 3 点（来自人民）
    指定兵种 3 费 6 点（铁锤）
    打总部   3 费 3 点（空中闪击）/ 10 费 8 点（俾斯麦号）
    抽牌     2 费 2 张（土地女孩）
  → 伤害 ≈ 1 + 0.7*power（非总部）；总部 ≈ 2 + 1.0*power；抽牌 1 费 ≈ 1 张。

用法：python tools/gen_cards.py
"""
import json
import io
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DATA = os.path.join(ROOT, 'data', 'tables')
GCG = os.path.join(ROOT, 'tools', '_gcg', 'cards_parsed.json')
GCG_FALLBACK = r'C:\Users\LD\AppData\Local\Temp\gcg\cards_parsed.json'

ELEMENT_MAP = {'火': 'fire', '水': 'water', '雷': 'lightning', '冰': 'ice',
               '风': 'wind', '岩': 'geo', '草': 'geo', '': 'none'}
WEAPON_CLASS = {
    '弓': 'artillery', '法器': 'artillery', '长柄武器': 'infantry',
    '单手剑': 'infantry', '双手剑': 'tank', '双手武器': 'tank', '其他武器': 'infantry',
}

EFFECTS = []
VALUE_REQUIRED = {
    'stat_mod', 'reduce_damage', 'deny_draw', 'damage', 'heal', 'draw',
    'shield', 'suppress', 'ramp', 'mill', 'bounce', 'execute',
}


def E(eid, name, desc, trigger, scope, kind, value=0, **kw):
    e = {'id': eid, 'name': name, 'desc': desc, 'trigger': trigger,
         'scope': scope, 'kind': kind, 'implemented': True}
    if value or kind in VALUE_REQUIRED:
        e['value'] = value
    e.update(kw)
    EFFECTS.append(e)
    return eid


# ============================================================ 共用特效
# 这些是多张卡共享的「标准件」，语义全部对齐 KARDS 原版。

E('front_pressure', '前线压制', '该单位移动进前线时，对手下回合少抽 1 张牌。',
  'on_enter_front', 'all_enemy', 'deny_draw', 1, src='KARDS 豹式坦克 A 型')
E('afrika_korps', '非洲军团', '该单位移动进前线时，对敌方总部造成 3 点伤害。',
  'on_enter_front', 'enemy_hq', 'damage', 3, src='KARDS 非洲军团')
E('engineer_battalion', '工兵营', '相邻的友军单位攻击力 +2。',
  'passive', 'adjacent_friendly', 'stat_mod', 2, stat='attack', src='KARDS 第 42 工兵营')
E('greyhound', '灰狗', '该单位在前线时，全体友军攻击力 +1。',
  'passive', 'all_friendly', 'stat_mod', 1, stat='attack', condition='self_in_front',
  src='KARDS 灰狗装甲车')
E('heavy_armor_1', '重甲 1', '受到的所有伤害减 1。', 'passive', 'self', 'reduce_damage', 1,
  src='KARDS Heavy Armor 1')
E('heavy_armor_2', '重甲 2', '受到的所有伤害减 2。', 'passive', 'self', 'reduce_damage', 2,
  src='KARDS Heavy Armor 2')
E('shock_first', '震慑突击', '该单位攻击时不触发反击，每场战斗一次。',
  'on_attack', 'self', 'no_counter', 0, once=True, src='KARDS Shock')
E('mobilize', '动员', '我方回合开始时，该单位攻击与防御各 +1。',
  'turn_start', 'self', 'stat_mod', 1, stat='attack', value_defense=1,
  src='KARDS Mobilize')
E('field_repair', '战地维修', '我方回合开始时，该单位回满血。',
  'turn_start', 'self', 'heal', 99, src='KARDS 第 42 步兵团')
E('vengeance', '复仇', '该单位受到伤害后，攻击力 +1。',
  'on_damaged', 'self', 'stat_mod', 1, stat='attack', src='KARDS Vengeance')
E('last_stand', '死战', '该单位阵亡时，全体友军各抽 1 张牌。',
  'on_destroyed', 'all_friendly', 'draw', 1, src='KARDS Last Stand')
E('counter_intel', '反情报', '对手使用指令卡时，对其总部造成 1 点伤害。',
  'on_enemy_order', 'enemy_hq', 'damage', 1, src='KARDS Counter Intel')
E('entrench', '掘壕固守', '受到的所有伤害减 2，但不能移动。',
  'passive', 'self', 'reduce_damage', 2, src='KARDS Entrench')
E('hq_fortify', '总部加固', '我方回合开始时，总部恢复 1 点防御。',
  'turn_start', 'friendly_hq', 'heal', 1, src='本项目（总部技能）')
E('hq_barrage', '炮火覆盖', '主动（2 点）：对 1 个敌方单位造成 4 点伤害。每回合一次。',
  'active', 'enemy_unit', 'damage', 4, cost=2, once_per_turn=True,
  src='本项目（总部主动技能）')
E('hq_conscription', '战时征召', '主动（3 点）：将 1 张步兵加入手牌。每回合一次。',
  'active', 'self', 'add_card', 1, card_id='footman', cost=3, once_per_turn=True,
  src='本项目（总部主动技能）')

# ---- 七国国家总部技能（data/tables/hqs.json 的 hq_nat_* 引用）----
E('hq_mondstadt', '自由之风', '主动（1 点，每回合一次）：一个友军单位攻击力 +2（本场永久）。',
  'active', 'friendly_unit', 'stat_mod', 2, stat='attack', cost=1, once_per_turn=True,
  src='本项目（蒙德总部）')
E('hq_liyue', '契约之利', '我方回合开始时，获得 1 点指挥点。',
  'turn_start', 'self', 'ramp', 1, src='本项目（璃月总部）')
E('hq_inazuma', '雷霆一击', '主动（2 点，每回合一次）：对 1 个敌方单位造成 4 点伤害。',
  'active', 'enemy_unit', 'damage', 4, cost=2, once_per_turn=True,
  src='本项目（稻妻总部）')
E('hq_sumeru', '智慧之赐', '主动（2 点，每回合一次）：抽 1 张牌。',
  'active', 'self', 'draw', 1, cost=2, once_per_turn=True,
  src='本项目（须弥总部）')
E('hq_fontaine', '审判之愈', '主动（2 点，每回合一次）：恢复全体友军 2 点生命。',
  'active', 'all_friendly', 'heal', 2, cost=2, once_per_turn=True,
  src='本项目（枫丹总部）')
E('hq_natlan', '战意燎原', '我方回合开始时，一个友军单位攻击力 +1。',
  'turn_start', 'friendly_unit', 'stat_mod', 1, stat='attack',
  src='本项目（纳塔总部）')
E('hq_snezhnaya', '凛冬压制', '主动（2 点，每回合一次）：压制 1 个敌方单位 1 回合。',
  'active', 'enemy_unit', 'suppress', 1, cost=2, once_per_turn=True,
  src='本项目（至冬总部）')

E('deploy_strike', '突袭', '部署：对敌方总部造成 2 点伤害。',
  'on_deploy', 'enemy_hq', 'damage', 2, src='KARDS 部署伤害')
E('deploy_strike_big', '重炮掩护', '部署：对敌方总部造成 4 点伤害。',
  'on_deploy', 'enemy_hq', 'damage', 4, src='KARDS 重炮掩护')
E('deploy_barrier', '战地工事', '部署：该单位获得 3 点护盾。',
  'on_deploy', 'self', 'shield', 3, src='KARDS 护盾')
E('insight', '洞察', '部署：抽 1 张牌。', 'on_deploy', 'self', 'draw', 1, src='KARDS Intel')
E('regen_small', '伤员救护', '我方回合开始时，该单位恢复 1 点生命。',
  'turn_start', 'self', 'heal', 1, src='KARDS 医疗兵')
E('bulwark', '壁垒', '受到的所有伤害减 1。', 'passive', 'self', 'reduce_damage', 1,
  src='KARDS 防御工事')
E('fury_passive', '狂热', '该单位攻击力 +1。', 'passive', 'self', 'stat_mod', 1,
  stat='attack', src='KARDS Fury')
E('turn_draw', '作战地图', '我方回合开始时抽 1 张牌。', 'turn_start', 'self', 'draw', 1, src='本项目')
E('revenge_atk', '血债', '该单位受到伤害后，攻击力 +2。',
  'on_damaged', 'self', 'stat_mod', 2, stat='attack', src='本项目')
E('death_draw', '遗志', '该单位阵亡时，抽 1 张牌。', 'on_destroyed', 'self', 'draw', 1,
  src='KARDS Salvage')
E('order_damage', '警戒射击', '对手使用指令卡时，对其总部造成 2 点伤害。',
  'on_enemy_order', 'enemy_hq', 'damage', 2, src='本项目')
E('deploy_buff_aura', '并肩作战', '部署：相邻友军攻击力 +1。',
  'on_deploy', 'adjacent_friendly', 'stat_mod', 1, stat='attack', src='KARDS Mobilize')
E('deploy_heal_all', '战地医院', '部署：全体友军恢复 2 点生命。',
  'on_deploy', 'all_friendly', 'heal', 2, src='本项目')
E('deploy_deny', '心理战', '部署：对手下回合少抽 1 张牌。',
  'on_deploy', 'all_enemy', 'deny_draw', 1, src='KARDS 心理战')
E('on_attack_aura', '进攻号角', '该单位攻击时，全体友军攻击力 +1（每场战斗一次）。',
  'on_attack', 'all_friendly', 'stat_mod', 1, stat='attack', once=True, src='本项目')
E('turn_regen_aura', '战地维修', '我方回合开始时，相邻友军恢复 1 点生命。',
  'turn_start', 'adjacent_friendly', 'heal', 1, src='KARDS 第 42 步兵团')
E('suppress_hit', '火力压制', '该单位攻击后，目标被压制（下回合不能行动）。',
  'on_attack', 'enemy_unit', 'suppress', 1, src='KARDS Suppress')
E('deploy_suppress', '闪击震慑', '部署：压制 1 个敌方单位。',
  'on_deploy', 'enemy_unit', 'suppress', 1, src='KARDS 压制')
E('deploy_bounce', '强制撤退', '部署：将 1 个敌方单位退回其支援阵线。',
  'on_deploy', 'enemy_unit', 'bounce', 1, src='KARDS Retreat')
E('deploy_mill', '断补给', '部署：对手弃 2 张牌库顶的牌。',
  'on_deploy', 'all_enemy', 'mill', 2, src='KARDS 抵抗')
E('deploy_ramp', '战地补给', '部署：获得 2 点指挥点。',
  'on_deploy', 'self', 'ramp', 2, src='KARDS 补给营')
E('order_ramp', '指挥链', '对手使用指令卡时，获得 1 点指挥点。',
  'on_enemy_order', 'self', 'ramp', 1, src='本项目')
E('deploy_aoe', '炮火准备', '部署：对所有敌方单位造成 1 点伤害。',
  'on_deploy', 'all_enemy', 'damage', 1, src='KARDS 炮火准备')
E('deploy_execute', '定点清除', '部署：消灭 1 个攻击力不高于 2 的敌方单位。',
  'on_deploy', 'enemy_unit', 'execute', 2, src='KARDS 狙击')
E('death_aoe', '殉爆', '该单位阵亡时，对所有敌方单位造成 2 点伤害。',
  'on_destroyed', 'all_enemy', 'damage', 2, src='本项目')
E('damaged_draw', '临危不乱', '该单位受到伤害后抽 1 张牌。',
  'on_damaged', 'self', 'draw', 1, src='本项目')
E('attack_draw', '乘胜追击', '该单位攻击后抽 1 张牌（每场战斗一次）。',
  'on_attack', 'self', 'draw', 1, once=True, src='本项目')
E('aura_armor', '集团军旗', '全体友军受到的伤害减 1。',
  'passive', 'all_friendly', 'reduce_damage', 1, src='本项目（光环版重甲）')
E('aura_atk_small', '战地指挥', '全体友军攻击力 +1。',
  'passive', 'all_friendly', 'stat_mod', 1, stat='attack', src='KARDS 指挥光环')
E('aura_atk_big', '总攻令', '全体友军攻击力 +2。',
  'passive', 'all_friendly', 'stat_mod', 2, stat='attack', src='本项目')
E('turn_buff_all', '动员令', '我方回合开始时，全体友军攻击力 +1。',
  'turn_start', 'all_friendly', 'stat_mod', 1, stat='attack', src='本项目')
E('deploy_buff_def', '构筑工事', '部署：相邻友军防御力 +2。',
  'on_deploy', 'adjacent_friendly', 'stat_mod', 0, stat='attack', value_defense=2, src='本项目')
E('on_attack_heal', '战地救护', '该单位攻击时，相邻友军恢复 2 点生命。',
  'on_attack', 'adjacent_friendly', 'heal', 2, src='本项目')
E('turn_start_shield', '能量护罩', '我方回合开始时，该单位获得 2 点护盾。',
  'turn_start', 'self', 'shield', 2, src='本项目')
E('deploy_shield_all', '协同防御', '部署：全体友军获得 2 点护盾。',
  'on_deploy', 'all_friendly', 'shield', 2, src='本项目')
E('summon_token', '召唤援军', '部署：召唤 1 个 1/2 的援军到支援阵线。',
  'on_deploy', 'self', 'summon', 1,
  unit={'id': 'token_grunt', 'name': '援军', 'attack': 1, 'hp': 2}, src='本项目')
E('death_summon', '亡魂附体', '该单位阵亡时，召唤 1 个 2/2 的亡魂。',
  'on_destroyed', 'self', 'summon', 1,
  unit={'id': 'token_ghost', 'name': '亡魂', 'attack': 2, 'hp': 2}, src='本项目')
E('heal_hq_turn', '后勤补给', '我方回合开始时，总部恢复 2 点防御。',
  'turn_start', 'friendly_hq', 'heal', 2, src='本项目')
E('hq_strike_turn', '战略轰炸', '我方回合开始时，对敌方总部造成 1 点伤害。',
  'turn_start', 'enemy_hq', 'damage', 1, src='本项目')

# ---- 主动技能（每回合一次，消耗指挥点） --------------------------------
E('act_heal', '紧急治疗', '主动（1 点）：恢复 1 个友军单位 3 点生命。每回合一次。',
  'active', 'friendly_unit', 'heal', 3, cost=1, once_per_turn=True, src='本项目')
E('act_shield', '护盾发生器', '主动（1 点）：给 1 个友军单位 3 点护盾。每回合一次。',
  'active', 'friendly_unit', 'shield', 3, cost=1, once_per_turn=True, src='本项目')
E('act_ping', '精确射击', '主动（1 点）：对 1 个敌方单位造成 2 点伤害。每回合一次。',
  'active', 'enemy_unit', 'damage', 2, cost=1, once_per_turn=True, src='本项目')
E('act_draw', '战术推演', '主动（2 点）：抽 1 张牌。每回合一次。',
  'active', 'self', 'draw', 1, cost=2, once_per_turn=True, src='本项目')
E('act_buff', '战前动员', '主动（2 点）：1 个友军单位攻击力 +2。每回合一次。',
  'active', 'friendly_unit', 'stat_mod', 2, stat='attack', cost=2, once_per_turn=True, src='本项目')
E('act_suppress', '压制射击', '主动（2 点）：压制 1 个敌方单位。每回合一次。',
  'active', 'enemy_unit', 'suppress', 1, cost=2, once_per_turn=True, src='本项目')
E('act_ramp', '紧急征用', '主动（0 点）：获得 2 点指挥点。每回合一次。',
  'active', 'self', 'ramp', 2, cost=0, once_per_turn=True, src='本项目')
E('act_bounce', '驱逐', '主动（2 点）：将 1 个敌方单位退回支援阵线。每回合一次。',
  'active', 'enemy_unit', 'bounce', 1, cost=2, once_per_turn=True, src='本项目')
E('act_mill', '切断补给', '主动（2 点）：对手弃 2 张牌库顶的牌。每回合一次。',
  'active', 'all_enemy', 'mill', 2, cost=2, once_per_turn=True, src='本项目')
E('act_aoe_ping', '覆盖射击', '主动（3 点）：对所有敌方单位造成 1 点伤害。每回合一次。',
  'active', 'all_enemy', 'damage', 1, cost=3, once_per_turn=True, src='本项目')
E('act_execute', '斩首行动', '主动（3 点）：消灭 1 个攻击力不高于 3 的敌方单位。每回合一次。',
  'active', 'enemy_unit', 'execute', 3, cost=3, once_per_turn=True, src='本项目')
E('act_summon', '呼叫援军', '主动（3 点）：召唤 1 个 2/3 的援军。每回合一次。',
  'active', 'self', 'summon', 1, cost=3, once_per_turn=True,
  unit={'id': 'token_squad', 'name': '援军小队', 'attack': 2, 'hp': 3}, src='本项目')

# ============================================================ 价值模型

KW_PREMIUM = {'blitz': 0.7, 'guard': 0.5, 'smokescreen': 0.4, 'fury': 0.9,
              'ambush': 0.7, 'heavy_armor:1': 0.6, 'heavy_armor:2': 1.1,
              'shock': 0.5, 'bond': 0.3, 'alpine': 0.3, 'pincer': 0.3,
              'intel': 0.3, 'covert': 0.6, 'salvage': 0.4, 'mobilize': 0.4,
              'veteran': 0.5, 'overwatch': 0.6, 'entrench_kw': 0.4}
KW_DESC = {
    'blitz': '闪击：进场当回合即可行动。',
    'guard': '护卫：相邻友军受攻击时，攻击者必须先打它。',
    'smokescreen': '烟幕：进场后的第一个己方回合内不能被攻击。',
    'fury': '狂怒：每回合可以攻击两次。',
    'ambush': '伏击：被攻击时先造成一次反伤。',
    'heavy_armor': '重甲：受到的伤害减少。',
    'shock': '震慑：被它攻击的单位不会反击。',
    'bond': '羁绊：己方每有同兵科单位在场，攻击力 +1。',
    'alpine': '山地：身处前线时攻击力 +2。',
    'pincer': '钳击：同线两侧都有友军时攻击力 +2。',
    'intel': '情报：进场时查看对手牌库顶 2 张。',
    'covert': '隐蔽：不能被主动选为目标。',
    'salvage': '回收：阵亡时抽 1 张牌。',
    'mobilize': '动员：进场时相邻友军攻击力 +1。',
    'veteran': '老兵：首次造成伤害后攻防各 +1。',
    'overwatch': '警戒：敌方进入射程时对其造成 2 点伤害。',
    'entrench_kw': '固守：不能移动，防御力 +2。',
}


def unit_cost(atk, dfn, kws, n_ab):
    base = 0.72 * atk + 0.41 * dfn - 0.90
    for k in kws:
        base += KW_PREMIUM.get(k, 0.3)
    base += 0.45 * n_ab
    return max(1, min(9, int(round(base))))


def op_of(cost):
    return 2 if cost >= 6 else 1


def dmg_cost(power):
    """非总部单体伤害指令的费用。

    锚点全部来自**手写基础卡**（它们是对齐 KARDS 定过价、也跑过平衡的）：
      火球/水刃/雷击 = 1 费 3 伤   → 3 伤 = 1 费
      重击 = 2 费 6 伤            → 6 伤 = 2 费
      炎爆 = 2 费 5 伤 + 2U 附着
    旧公式 `1 + 0.7*power` 把 1 伤算成 2 费（1.7 四舍五入），
    导致 372 张 2 费里塞满 1~2 伤的垃圾牌 —— 「指令 1 费打 5 点过于超标」
    的真实问题不是单卡太强，而是**费用曲线整体错位**。
    """
    return max(1, min(9, int(round(power / 3.0))))


def hq_dmg_cost(power):
    """打总部（不能反击、无视护卫，所以比单体伤害贵一档）：4 伤 = 3 费。"""
    return max(1, min(10, int(round(power / 1.4))))


# ============================================================ 角色表
# 角色的「原有技能」是手写转译的，不走正则猜测：
#   tools/gen_characters.py 里逐条写了 85 个角色的元素战技/元素爆发/被动
#   怎么翻译成 KARDS 的说法，这里只负责把它们变成 cards.json / effects.json。
# 每个角色一条**专属特效**（unique=true），招式名保留 —— 不强行归并成几种通用模板。
import sys
sys.path.insert(0, os.path.join(ROOT, 'tools'))
import gen_characters as GC
import gen_auto
import gen_fields
import order_value as OV

# 七圣召唤里名字带杂质的几个（页面上是残缺模板）
NAME_ALIAS = {
    '七七': '七七<!--这里填写卡牌名称 -->',
    '艾梅莉埃': '艾梅莉埃<!--这里填写卡牌名称 -->',
}

# 技能强度 → 额外费用溢价（技能越强，卡越贵）
# 主动技能溢价：可重复使用、只花能量不耗行动，按「一次≈1.2 费」折进卡价。
ACTIVE_PREMIUM = 0.9

SKILL_PREMIUM = {
    'damage': 0.42, 'heal': 0.30, 'shield': 0.30, 'draw': 0.85,
    'summon': 0.75, 'stat_mod': 0.35, 'ramp': 0.80, 'mill': 0.55,
    'bounce': 0.60, 'execute': 0.95, 'suppress': 0.45,
    'reduce_damage': 0.55, 'deny_draw': 0.55,
}
SCOPE_FACTOR = {
    'self': 1.0, 'friendly_unit': 1.0, 'ally_unit': 1.0, 'adjacent_friendly': 1.25,
    'all_friendly': 1.65, 'all_enemy': 1.65, 'enemy_unit': 1.0,
    'enemy_hq': 1.1, 'friendly_hq': 1.0,
    'all_enemy_aura': 1.6,
}
TRIGGER_FACTOR = {
    'on_deploy': 1.0, 'on_attack': 0.9, 'on_damaged': 0.8,
    'on_destroyed': 0.55, 'turn_start': 1.2, 'passive': 1.3,
    'on_enter_front': 0.95, 'on_enemy_order': 0.7,
}


def _q(s):
    from urllib.parse import quote
    return quote(s)


def parse_damage(text):
    """从七圣技能文本里取「造成 N 点」里最大的那个 N。"""
    ds = [int(x) for x in re.findall(r'造成\s*(\d+)\s*点', text or '')]
    return max(ds) if ds else 0


def skill_cost(sk):
    """一条技能的等效费用。value 只算一次，靠 scope/trigger 系数放大。"""
    kind = sk['kind']
    val = abs(float(sk.get('value', 0) or 0))
    per = SKILL_PREMIUM.get(kind, 0.4)
    if kind in ('stat_mod', 'reduce_damage'):
        per = 0.55
    base = per * max(1.0, val)
    base *= SCOPE_FACTOR.get(sk['scope'], 1.0)
    base *= TRIGGER_FACTOR.get(sk['trigger'], 1.0)
    if sk.get('once'):
        base *= 0.75
    return base


def make_skill_effect(card_id, sk):
    """把一条手写技能变成 effects.json 里的一条专属特效。"""
    eid = 'sk_%s' % card_id
    e = {
        'id': eid,
        'name': sk['name'],
        'desc': sk['desc'],
        'trigger': sk['trigger'],
        'scope': sk['scope'],
        'kind': sk['kind'],
        'implemented': True,
        'unique': True,
        'owner': card_id,
        'src': '七圣召唤·原技能转译',
    }
    if 'value' in sk:
        e['value'] = sk['value']
    for k in ('stat', 'unit', 'element', 'extra', 'card_id', 'value_defense',
              'once', 'once_per_turn', 'cost', 'condition'):
        if k in sk:
            e[k] = sk[k]
    EFFECTS.append(e)
    return eid


## 【专属化】把一条共用特效克隆成「某张卡专属」的条目。
## 用户要求「技能每个单位不能重复」：即便是同一种机制（比如都得过 2 点伤害），
## id 与 owner 也必须各自独立，卡面上写出来的技能名也应该是这张卡自己的。
def clone_for(card_id, base_id, suffix="", owner_name=""):
    """把一条共用特效克隆成「这张卡专属」。

    用户要求「每个单位不能重复」，所以克隆出来的技能名也要带上归属，
    否则两张卡都叫「精确射击」，卡面上一眼看不出来是谁的技能。
    """
    base = next((e for e in EFFECTS if e['id'] == base_id), None)
    if base is None:
        return base_id
    eid = 'sk_%s%s' % (card_id, suffix)
    e = dict(base)
    e['id'] = eid
    e['unique'] = True
    e['owner'] = card_id
    e['src'] = '本项目'
    if owner_name:
        e['name'] = '%s·%s' % (str(base['name']), owner_name)
    EFFECTS.append(e)
    return eid


## 七圣的「元素爆发」原文 → 一条主动技能的 kind / scope / value。
## 只做「文本里明确出现的机制」，不猜；猜不出来就不给主动技能（宁可没有，也不要加错的）。
SUMMON_TOKENS = {
    '兔兔伯爵': ('token_bunny', '兔兔伯爵', 1, 2),
    '蔷薇雷光': ('token_thorn', '蔷薇雷光', 2, 2),
    '暴风之眼': ('token_eye', '暴风之眼', 1, 3),
    '蒲公英领域': ('token_dandelion', '蒲公英领域', 1, 3),
    '锅巴': ('token_guoba', '锅巴', 2, 2),
    '雷兽之盾': ('token_shield', '雷兽之盾', 1, 4),
    '奥兹': ('token_oz', '奥兹', 2, 2),
    '柯里安巴': ('token_curry', '柯里安巴', 2, 2),
    '冰灵珠': ('token_frost', '冰灵珠', 1, 3),
    '光降之剑': ('token_sword', '光降之剑', 3, 2),
    '寒冰之棱': ('token_spike', '寒冰之棱', 2, 2),
    '月之领域': ('token_moon', '月之领域', 1, 3),
    '普世欢腾': ('token_celebration', '普世欢腾', 1, 3),
}


def _first_int(pat, t, default=0):
    m = re.search(pat, t)
    if not m:
        return default
    try:
        return int(m.group(1))
    except Exception:
        return default


def burst_active_spec(text, element):
    """把元素爆发原文转成 {kind, scope, value, desc, also, cost}。认不出就不给（不猜）。"""
    t = str(text or '').replace('\n', ' ')
    if not t:
        return None

    dmg = _first_int(r'造成\s*(\d+)\s*点', t, 0)
    splash = _first_int(r'后台(?:角色|敌人)?造成\s*(\d+)\s*点穿透', t, 0)
    if splash == 0:
        splash = _first_int(r'穿透伤害', t.replace('点穿透伤害', '1点穿透伤害'), 0)
        if '穿透伤害' in t and splash == 0:
            splash = 1
    heal_self = _first_int(r'治疗(?:本角色|自身|此角色|自己)\s*(\d+)\s*点', t, 0)
    heal_all = _first_int(r'治疗我方(?:所有|全体)角色\s*(\d+)\s*点', t, 0)
    heal_one = _first_int(r'治疗我方受伤最多的角色\s*(\d+)\s*点', t, 0)
    draw = _first_int(r'(?:抓|抽)\s*(\d+)\s*张', t, 0)
    has_shield = ('护盾' in t) or ('护体' in t)
    summon_name = ''
    m = re.search(r'召唤(\S+?)[，。；]', t)
    if m:
        summon_name = m.group(1)
    else:
        for key in SUMMON_TOKENS:
            if ('召唤' + key) in t or ('生成' + key) in t:
                summon_name = key
                break
    has_attach = '附属' in t

    also = []
    if splash > 0:
        also.append({'kind': 'splash', 'value': splash, 'name': '穿透'})
    if heal_self > 0:
        also.append({'kind': 'heal', 'scope': 'self', 'value': heal_self, 'name': '治疗'})
    if heal_all > 0:
        also.append({'kind': 'heal', 'scope': 'all_friendly', 'value': heal_all, 'name': '治疗'})
    if heal_one > 0:
        also.append({'kind': 'heal', 'scope': 'friendly_unit', 'value': heal_one, 'name': '治疗'})
    if draw > 0:
        also.append({'kind': 'draw', 'scope': 'self', 'value': draw, 'name': '抽牌'})
    if has_shield:
        also.append({'kind': 'shield', 'scope': 'friendly_unit', 'value': 2, 'name': '护盾'})
    if summon_name:
        spec = SUMMON_TOKENS.get(summon_name)
        if spec is None:
            spec = ('token_summon', summon_name[:6], 1, 2)
        also.append({'kind': 'summon', 'scope': 'self', 'value': 1, 'name': summon_name,
                     'unit': {'id': spec[0], 'name': spec[1], 'attack': spec[2], 'hp': spec[3]}})
    elif '生成' in t and (not also) and dmg == 0:
        # 纯「生成 XXX」没有伤害 —— 当作召唤 1 个 1/2 衍生物
        also.append({'kind': 'summon', 'scope': 'self', 'value': 1, 'name': '衍生物',
                     'unit': {'id': 'token_gen', 'name': '衍生物', 'attack': 1, 'hp': 2}})
    if has_attach and dmg > 0:
        also.append({'kind': 'stat_mod', 'stat': 'attack', 'scope': 'self', 'value': 1, 'name': '强化'})

    if dmg <= 0:
        if also:
            # 纯辅助型爆发：把第一个追加项提为主效果，其余留在 also
            main = also.pop(0)
            main = dict(main)
            main['desc_extra'] = also
            return _pack(main, also, 2)
        return None

    cost = 2
    if dmg >= 6:
        cost = 3
    elif dmg >= 4 and also:
        cost = 3
    return _pack({'kind': 'damage', 'scope': 'enemy_unit', 'value': dmg}, also, cost)


def _pack(main, also, cost):
    """把主效果 + 追加效果拼成一条特效 dict，并写一句 KARDS 风格的说明。"""
    parts = []
    kind = main['kind']
    v = int(main.get('value', 0))
    if kind == 'damage':
        parts.append('对 1 个敌方单位造成 %d 点伤害' % v)
    elif kind == 'heal':
        if main.get('scope') == 'all_friendly':
            parts.append('恢复全体友军 %d 点生命' % v)
        else:
            parts.append('恢复 1 个友军 %d 点生命' % v)
    elif kind == 'shield':
        parts.append('给 1 个友军 %d 点护盾' % v)
    elif kind == 'draw':
        parts.append('抽 %d 张牌' % v)
    elif kind == 'summon':
        un = main.get('unit', {})
        parts.append('召唤 %d 个 %s（%d/%d）' % (v, un.get('name', '衍生物'),
                                               int(un.get('attack', 1)), int(un.get('hp', 1))))
    elif kind == 'bounce':
        parts.append('逼退 1 个敌方单位')
    elif kind == 'suppress':
        parts.append('压制 1 个敌方单位')
    elif kind == 'ramp':
        parts.append('获得 %d 点指挥点' % v)
    for a in also:
        ak = a.get('kind')
        av = int(a.get('value', 0))
        if ak == 'splash':
            parts.append('并对同阵线的其它敌方单位造成 %d 点穿透伤害' % av)
        elif ak == 'heal':
            if a.get('scope') == 'all_friendly':
                parts.append('并恢复全体友军 %d 点生命' % av)
            elif a.get('scope') == 'self':
                parts.append('并恢复自身 %d 点生命' % av)
            else:
                parts.append('并恢复 1 个友军 %d 点生命' % av)
        elif ak == 'draw':
            parts.append('并抽 %d 张牌' % av)
        elif ak == 'shield':
            parts.append('并获得 %d 点护盾' % av)
        elif ak == 'summon':
            un = a.get('unit', {})
            parts.append('并召唤 %s（%d/%d）' % (un.get('name', '衍生物'),
                                               int(un.get('attack', 1)), int(un.get('hp', 1))))
        elif ak == 'stat_mod':
            parts.append('并使自身攻击力 +%d' % av)
    desc = '主动（%d 点，每回合一次）：%s。' % (cost, '，'.join(parts))
    out = dict(main)
    out['cost'] = cost
    out['desc'] = desc
    if also:
        out['also'] = also
    return out


def build_units(gcg):
    by_name = {}
    for c in gcg:
        if c['kind'] == '角色牌':
            by_name.setdefault(c['name'], c)
    cards = []
    idx = 0
    skipped = []
    for (name, cls, atk, dfn, kws, sk) in GC.ALL_CHARACTERS:
        src = by_name.get(name) or by_name.get(NAME_ALIAS.get(name, name))
        if src is None:
            skipped.append(name)
            continue
        idx += 1
        cid = 'g%03d' % idx
        active_desc = ''
        element = ELEMENT_MAP.get(src['attr'], 'none')
        ab = [make_skill_effect(cid, sk)]
        cost_f = 0.72 * atk + 0.41 * dfn - 0.90
        for k in kws:
            cost_f += KW_PREMIUM.get(k.split(':')[0], 0.3)
        cost_f += skill_cost(sk)

        # 第二条：主动技能。名字用这个角色自己的元素爆发名（真实且唯一），
        # 机制按爆发原文转译。原文没写清楚就不给（不猜）。
        burst = src.get('元素爆发') or {}
        if isinstance(burst, dict) and burst.get('name'):
            spec = burst_active_spec(burst.get('text', ''), element)
            if spec is not None:
                eid = 'sk_%s_a' % cid
                # 有一批角色我给主技能起名时用了爆发的名字（雷泽「雷牙」、诺艾尔「大扫除」…），
                # 这样两条技能会同名。撞名时优先把**常驻那条**改回它真正的元素战技名，
                # 因为「战技 = 常驻效果 / 爆发 = 主动技能」才是七圣原本的逻辑。
                bname = str(burst['name'])
                if bname == str(sk.get('name', '')):
                    eskill = src.get('元素战技') or {}
                    ename = str(eskill.get('name', '')) if isinstance(eskill, dict) else ''
                    renamed = False
                    if ename != '' and ename != bname:
                        for _e in EFFECTS:
                            if _e.get('id') == 'sk_%s' % cid:
                                _e['name'] = ename
                                renamed = True
                                break
                    if not renamed:
                        bname = bname + '·爆发'
                e = {
                    'id': eid, 'name': bname, 'desc': spec['desc'],
                    'trigger': 'active', 'scope': spec['scope'], 'kind': spec['kind'],
                    'value': spec['value'], 'cost': int(spec.get('cost', 2)),
                    'once_per_turn': True,
                    'implemented': True, 'unique': True, 'owner': cid,
                    'src': '七圣召唤·元素爆发转译',
                }
                if 'unit' in spec:
                    e['unit'] = spec['unit']
                if spec.get('also'):
                    e['also'] = spec['also']
                EFFECTS.append(e)
                ab.append(eid)
                cost_f += ACTIVE_PREMIUM
                active_desc = '%s：%s' % (bname, str(e['desc']))
        cost = max(1, min(9, int(round(cost_f))))
        hp = int(src['hp']) if str(src['hp']).isdigit() else 10
        cards.append({
            'id': cid, 'name': name, 'type': 'unit', 'cost': cost,
            'element': element, 'attack': atk, 'defense': dfn,
            'operation_cost': op_of(cost), 'unit_class': cls,
            'keywords': kws, 'abilities': ab, 'count': 1,
            # KARDS 风格的卡面说明：常驻/触发技能 + 主动技能都写进去，
            # 玩家只看卡面就能知道这张卡能干什么（不用逐个点技能）
            'desc': (str(sk['desc']) + (('  ' + active_desc) if active_desc else '')),
            'src': '七圣召唤·角色牌（原生命 %d / 技能：%s）' % (hp, sk['name']),
            'url': 'https://wiki.biligame.com/ys/' + _q('卡牌：' + name),
        })
    if skipped:
        print('  [warn] 七圣数据里找不到的角色（已跳过）：%s' % '、'.join(skipped))
    return cards


# ============================================================ 指令卡（事件牌）
# 指令卡也是手写的：tools/gen_orders.py 里逐张写了七圣召唤事件牌怎么转译成
# KARDS 风格的指令（伤害 / 治疗 / 护盾 / 抽牌 / 强化 / 干扰 / 召唤 / 复合八类），
# 费用按 KARDS 官方锚点写死（指令伤害 ≈ 1+0.7*power，打总部 ≈ 2+1.0*power）。
import gen_orders as GO


def make_order_effect(card_id, spec):
    """把一张手写指令变成 effects.json 里的一条特效（给 cards.json 引用）。"""
    eid = 'ord_%s' % card_id
    e = {
        'id': eid,
        'name': spec['name'],
        'desc': spec['desc'],
        'trigger': 'on_deploy',
        'scope': spec['scope'],
        'kind': spec['kind'],
        'implemented': True,
        'order': True,
        'src': '七圣召唤·事件牌转译',
    }
    if spec.get('value'):
        e['value'] = spec['value']
    for k in ('stat', 'unit', 'extra', 'count'):
        if k in spec:
            e[k] = spec[k]
    EFFECTS.append(e)
    return eid


def build_orders():
    out = []
    for i, spec in enumerate(GO.ORDERS, start=1):
        cid = 'o%03d' % i
        eid = make_order_effect(cid, spec)
        # 【统一定价】不再用手写表里写死的 cost —— 手写表和自动转译两套价格
        # 会让同一个「3 伤」在不同卡上差一倍。定价只在 tools/order_value.py。
        cost = OV.cost_of(spec['kind'], spec['scope'], spec.get('value', 0))
        out.append({
            'id': cid, 'name': spec['name'], 'type': 'order',
            'cost': cost, 'element': spec['element'],
            'kind': spec['kind'], 'target': spec['target'],
            'power': spec.get('value', 0), 'count': 2,
            'desc': spec['desc'], 'src': '七圣召唤·事件牌',
            'url': 'https://wiki.biligame.com/ys/' + _q('卡牌：' + spec['name']),
            'effect': eid,
        })
    return out



# ============================================================ 支援牌（驻地）
# 支援牌在七圣里是「留在场上持续生效」的卡 → 这里翻译成低攻高防、带常驻特效的驻地单位。
SUPPORTS = [
    ('冒险家协会', 'none', 1, 4, [], 'act_draw', '每回合可花 2 点抽 1 张牌。'),
    ('凯瑟琳', 'none', 0, 4, ['guard'], 'act_bounce', '护卫。每回合可花 2 点逼退一个敌方单位。'),
    ('璃月港口', 'geo', 1, 5, [], 'act_draw', '每回合可花 2 点抽 1 张牌。'),
    ('西风大教堂', 'wind', 0, 5, [], 'act_heal', '每回合可花 1 点恢复友军 3 点生命。'),
    ('望舒客栈', 'geo', 1, 4, [], 'act_heal', '每回合可花 1 点恢复友军 3 点生命。'),
    ('骑士团图书馆', 'wind', 0, 5, ['overwatch'], 'act_draw', '警戒。每回合可花 2 点抽 1 张牌。'),
    ('群玉阁', 'geo', 2, 5, ['overwatch'], 'act_ping', '警戒。每回合可花 1 点造成 2 点伤害。'),
    ('鸣神大社', 'lightning', 1, 5, [], 'act_ramp', '每回合可花 0 点获得 2 点指挥点。'),
    ('化城郭', 'geo', 0, 5, ['guard'], 'act_shield', '护卫。每回合可花 1 点给友军 3 点护盾。'),
    ('参量质变仪', 'none', 0, 4, [], 'act_ramp', '每回合可花 0 点获得 2 点指挥点。'),
    ('卯师傅', 'fire', 1, 4, [], 'act_buff', '每回合可花 2 点让友军攻击力 +2。'),
    ('千柱之殿', 'geo', 1, 5, ['guard'], 'act_shield', '护卫。每回合可花 1 点给友军 3 点护盾。'),
]


def build_supports(gcg):
    out = []
    idx = 0
    for (name, element, atk, dfn, kws, act, note) in SUPPORTS:
        idx += 1
        cid = 's%03d' % idx
        cost_f = 0.72 * atk + 0.41 * dfn - 0.90 + 0.45
        for k in kws:
            cost_f += KW_PREMIUM.get(k.split(':')[0], 0.3)
        cost = max(1, min(7, int(round(cost_f))))
        a_eid = clone_for('s%03d' % idx, act, owner_name=name)
        a_def = next((e for e in EFFECTS if e.get('id') == a_eid), {})
        a_text = ''
        if a_def:
            a_text = '  %s：%s' % (str(a_def.get('name', '')), str(a_def.get('desc', '')))
        out.append({
            'id': cid, 'name': name, 'type': 'unit', 'cost': cost,
            'element': element, 'attack': atk, 'defense': dfn,
            'operation_cost': op_of(cost), 'unit_class': 'infantry',
            'keywords': kws, 'abilities': [a_eid],
            'count': 2, 'desc': (note + a_text),
            'src': '七圣召唤·支援牌转译',
            'url': 'https://wiki.biligame.com/ys/' + _q('卡牌：' + name),
        })
    return out


# ============================================================ 基础卡
BASE_CARDS = [
    ('footman', '步兵', 'unit', 1, 'none',
     {'attack': 1, 'defense': 3, 'unit_class': 'infantry'},
     '最基础的步兵。没有特效，便宜好用。', [], []),
    ('archer', '弓手', 'unit', 2, 'none',
     {'attack': 2, 'defense': 3, 'unit_class': 'artillery'},
     '警戒：敌方单位进入它的射程时，立刻对其造成 2 点伤害。', ['overwatch'], []),
    ('fire_mage', '火法师', 'unit', 3, 'fire',
     {'attack': 2, 'defense': 4, 'unit_class': 'infantry'},
     '主动（1 点）：对 1 个敌方单位造成 2 点伤害。每回合一次。', [], ['act_ping']),
    ('tank', '坦克', 'unit', 4, 'none',
     {'attack': 4, 'defense': 6, 'unit_class': 'tank'},
     '重甲 1：受到的伤害减 1。坦克移动后仍可攻击。', ['heavy_armor:1'], []),
    ('bomber', '轰炸机', 'unit', 7, 'ice',
     {'attack': 6, 'defense': 5, 'unit_class': 'bomber'},
     '空军：无视护卫与射程，不受反击，会被战斗机拦截。部署：对所有敌方单位造成 1 点伤害。',
     [], ['deploy_aoe']),
    ('fighter', '战斗机', 'unit', 3, 'lightning',
     {'attack': 3, 'defense': 3, 'unit_class': 'fighter'},
     '闪击：进场当回合即可行动。可拦截敌方轰炸机。', ['blitz'], []),
    ('artillery', '炮兵', 'unit', 2, 'geo',
     {'attack': 1, 'defense': 3, 'unit_class': 'artillery'},
     '炮兵：无视护卫，攻击时不受反击。', [], []),
    ('guarder', '守卫', 'unit', 3, 'none',
     {'attack': 2, 'defense': 7, 'unit_class': 'infantry'},
     '护卫：相邻友军受攻击时，攻击者必须先打它。', ['guard'], []),
    ('wind_mage', '风法师', 'unit', 3, 'wind',
     {'attack': 2, 'defense': 5, 'unit_class': 'infantry'},
     '山地：身处前线时攻击力 +2。', ['alpine'], []),
    ('water_blade', '水之幻形', 'unit', 1, 'water',
     {'attack': 1, 'defense': 2, 'unit_class': 'infantry'},
     '闪击：进场当回合即可行动。', ['blitz'], []),
    ('fire_tree', '爆炎树', 'unit', 8, 'fire',
     {'attack': 6, 'defense': 8, 'unit_class': 'artillery'},
     '部署：对所有敌方单位造成 1 点伤害。', [], ['deploy_aoe']),
    ('ret', '若陀龙王', 'unit', 8, 'geo',
     {'attack': 7, 'defense': 9, 'unit_class': 'tank'},
     '重甲 2：受到的伤害减 2。坦克移动后仍可攻击。', ['heavy_armor:2'], []),
    ('dog', '忍犬', 'unit', 4, 'lightning',
     {'attack': 5, 'defense': 2, 'unit_class': 'infantry'},
     '闪击：进场当回合即可行动。', ['blitz'], []),
    ('fire_bolt', '火球', 'order', 1, 'fire',
     {'kind': 'damage', 'target': 'enemy', 'power': 3},
     '造成 3 点火元素伤害。', [], []),
    ('water_blade_o', '水刃', 'order', 1, 'water',
     {'kind': 'damage', 'target': 'enemy', 'power': 3},
     '造成 3 点水元素伤害。', [], []),
    ('thunder_strike', '雷击', 'order', 1, 'lightning',
     {'kind': 'damage', 'target': 'enemy', 'power': 3},
     '造成 3 点雷元素伤害。', [], []),
    ('heavy_strike', '重击', 'order', 2, 'none',
     {'kind': 'damage', 'target': 'enemy', 'power': 6},
     '造成 6 点伤害。', [], []),
    ('guard_order', '防御姿态', 'order', 1, 'none',
     {'kind': 'shield', 'target': 'self', 'power': 4},
     '获得 4 点护盾。', [], []),
    ('mend', '疗愈', 'order', 2, 'none',
     {'kind': 'heal', 'target': 'self', 'power': 6},
     '恢复 6 点生命。', [], []),
    ('fire_burst', '炎爆', 'order', 2, 'fire',
     {'kind': 'damage', 'target': 'enemy', 'power': 5},
     '造成 5 点火元素伤害，并使目标附着 2U 火元素。', [], []),
]


# 基础卡的逐卡上限（老规则是全局 4，M3.5 起改成写在 cards.json 的 limit 字段）。
# deck_build_test 用 fire_tree(limit 1) 来验证「超过这张卡自己的上限会被拦」，
# 所以这几张的限制必须真的落到 cards.json 里，不能被生成器丢掉。
BASE_LIMITS = {
    'fire_tree': 1, 'ret': 1, 'bomber': 2, 'fighter': 3, 'dog': 2,
}


def build_base():
    out = []
    for (cid, name, ctype, cost, element, stats, desc, kws, ab) in BASE_CARDS:
        limit = RARITY_LIMIT[BASE_RARITY.get(cid, 'standard')]
        # 基础卡的技能也专属化（用户要求「每个单位不能重复」）
        ab = [clone_for(cid, a, owner_name=name) for a in ab] if ctype == 'unit' else list(ab)
        if ctype == 'unit':
            out.append({
                'id': cid, 'name': name, 'type': 'unit', 'cost': cost,
                'element': element, 'attack': stats['attack'], 'defense': stats['defense'],
                'operation_cost': op_of(cost), 'unit_class': stats['unit_class'],
                'keywords': kws, 'abilities': ab, 'count': min(2, limit), 'desc': desc,
                'src': '基础卡池', 'url': '', 'limit': limit,
            })
        else:
            d = {'id': cid, 'name': name, 'type': 'order', 'cost': cost,
                 'element': element, 'kind': stats['kind'], 'target': stats['target'],
                 'power': stats['power'], 'count': min(2, limit), 'desc': desc,
                 'src': '基础卡池', 'url': '', 'limit': limit}
            if cid == 'fire_burst':
                d['aura_amount'] = 2
            out.append(d)
    return out


def _order(cid, name, cost, element, kind, target, power, desc, src, gcg_name):
    return {
        'id': cid, 'name': name, 'type': 'order', 'cost': cost,
        'element': element, 'kind': kind, 'target': target, 'power': power,
        'count': 2, 'desc': desc, 'src': src,
        'url': 'https://wiki.biligame.com/ys/' + _q('卡牌：' + gcg_name),
    }


def dump_json(path, obj, bom=False):
    txt = json.dumps(obj, ensure_ascii=False, indent=1) + '\n'
    enc = 'utf-8-sig' if bom else 'utf-8'
    with io.open(path, 'w', encoding=enc, newline='\n') as f:
        f.write(txt)


# ============================================================ 稀有度
# KARDS 的「同名卡能带几张」由稀有度决定，用户要求照搬：
#   Standard 标准 4 张 / Limited 限定 3 张 / Special 特殊 2 张 / Elite 精英 1 张
RARITY_LIMIT = {'standard': 4, 'limited': 3, 'special': 2, 'elite': 1}
RARITY_NAME = {'standard': '标准', 'limited': '限定', 'special': '特殊', 'elite': '精英'}
RARITY_ORDER = ['standard', 'limited', 'special', 'elite']
# 基础卡按语义固定稀有度（不要让分位算法把它们挪走）
BASE_RARITY = {
    'fire_tree': 'elite', 'ret': 'elite',
    'bomber': 'special', 'dog': 'special',
    'fighter': 'limited',
}


def strength_of(c):
    """相对强度分：费用为主，技能与词条为辅。指令卡只看费用。"""
    s = float(c.get('cost', 1))
    if c.get('type') == 'unit':
        s += 0.55 * len(c.get('abilities', []))
        s += 0.30 * len(c.get('keywords', []))
        s += 0.15 * int(c.get('attack', 0))
    return s


def assign_rarity(cards):
    """按强度分位段给每张卡定稀有度，并回写 limit / count。"""
    ranked = sorted(cards, key=strength_of, reverse=True)
    n = len(ranked)
    n_elite = max(4, int(round(n * 0.09)))
    n_special = max(6, int(round(n * 0.17)))
    n_limited = max(8, int(round(n * 0.25)))
    for i, c in enumerate(ranked):
        if i < n_elite:
            r = 'elite'
        elif i < n_elite + n_special:
            r = 'special'
        elif i < n_elite + n_special + n_limited:
            r = 'limited'
        else:
            r = 'standard'
        c['rarity'] = BASE_RARITY.get(c['id'], r)
        c['limit'] = RARITY_LIMIT[c['rarity']]
        # 预置张数不能超过上限（gen_decks 会按 limit 再收一遍）
        c['count'] = min(int(c.get('count', 1)), c['limit'])
    return cards


NATIONS_PATH = os.path.join(ROOT, 'tools', '_gcg', 'nations.json')
# 基础卡（本项目自创的 20 张）不属于任何七圣卡，按主题手动归国
BASE_NATION = {
    'footman': 'mondstadt', 'archer': 'mondstadt', 'fire_mage': 'natlan',
    'tank': 'liyue', 'bomber': 'snezhnaya', 'fighter': 'mondstadt',
    'artillery': 'liyue', 'guarder': 'liyue', 'wind_mage': 'mondstadt',
    'water_blade': 'fontaine', 'fire_tree': 'natlan', 'ret': 'liyue',
    'dog': 'inazuma',
    'fire_bolt': 'natlan', 'water_blade_o': 'fontaine', 'thunder_strike': 'inazuma',
    'heavy_strike': 'liyue', 'guard_order': 'liyue', 'mend': 'fontaine',
    'fire_burst': 'natlan',
}

# 名字带 wiki 占位注释 / 本项目自创的手写卡，按语义手动归国
NATION_FIX = {
    '七七': 'liyue', '艾梅莉埃': 'fontaine',
    '救命稻草': 'fontaine',      # 逼退 = 控制
    '切断补给': 'snezhnaya',     # 削牌 = 压制
    '斩首行动': 'natlan',        # 斩杀
    '旧日之影': 'natlan',
    '愚人众伏兵': 'snezhnaya',
    '邪龙的苏醒': 'natlan',      # 召唤进攻单位
    '水仙十字的馈赠': 'fontaine',  # 治疗+护盾
    '削月筑阳真君': 'liyue',      # 璃月仙兽，群伤
    '快问快答': 'sumeru',        # 抽牌
    '封锁令': 'snezhnaya',       # 禁止抽牌
    '护法之誓·斩': 'liyue',
    '碎梦之盾': 'fontaine',      # 减伤/护盾
}


def assign_nation(cards):
    """给每张卡写 nation 字段。已经有的（自动转译带过来的）不动。"""
    by_name = {}
    if os.path.exists(NATIONS_PATH):
        with io.open(NATIONS_PATH, encoding='utf-8') as f:
            by_name = json.load(f)
    miss = []
    for c in cards:
        if c.get('nation'):
            continue
        nat = (BASE_NATION.get(c['id']) or NATION_FIX.get(c['name'])
               or by_name.get(c['name']))
        if not nat:
            # 手写指令卡里有几张是本项目自创的（切断补给等），按语义兜底
            nat = 'liyue'
            miss.append(c['name'])
        c['nation'] = nat
    if miss:
        print('  [info] 以下卡没有七圣对照，按兜底归国：%s' % '、'.join(miss))



def nations_for_fields():
    """gen_fields.build 需要国家表（场地牌也按真实归属）。"""
    p = os.path.join(ROOT, 'tools', '_gcg', 'nations.json')
    with io.open(p, encoding='utf-8') as f:
        return json.load(f)

def main():
    path = GCG if os.path.exists(GCG) else GCG_FALLBACK
    with io.open(path, encoding='utf-8') as f:
        gcg = json.load(f)

    units = build_units(gcg)
    base = build_base()
    n_units = len(units) + sum(1 for c in base if c['type'] == 'unit')
    supports = build_supports(gcg)
    units.extend([c for c in base if c['type'] == 'unit'])
    units.extend(supports)
    orders = build_orders()
    orders.extend([c for c in base if c['type'] == 'order'])

    # ---- 自动转译：手写表外的剩余 509 张卡 ----
    hand_names = {n for (n, *_) in GC.ALL_CHARACTERS}
    hand_names |= {o['name'] for o in GO.ORDERS}
    hand_names |= {n for (n, *_rest) in SUPPORTS}
    hand_names |= {n for (_, n, *_rest) in BASE_CARDS}   # 基础卡占用的名字（如「若陀龙王」）
    auto = gen_auto.eval_auto(hand_names)
    for c in auto:
        effs = c.pop('_effects', [])
        EFFECTS.extend(effs)
        (units if c['type'] == 'unit' else orders).append(c)

    # ---- 场地牌：支援牌·类别=场地（42 张，新机制，见 tools/gen_fields.py）----
    fields = gen_fields.build(nations_for_fields())
    for c in fields:
        effs = c.pop('_effects', [])
        EFFECTS.extend(effs)
    cards = units + orders + fields

    # ---- 国家（nation）：每张卡归属七国之一 ----
    # 角色牌按原 camp、装备牌跟专武主人、其余按效果语义 —— 全部在
    # tools/classify_nation.py 里算好，这里按卡名回填。
    assign_nation(cards)

    # 稀有度决定同名卡上限（KARDS 规则 4/3/2/1 张）
    assign_rarity(cards)

    # 统一填单位的 desc
    eff = {e['id']: e for e in EFFECTS}
    for c in units:
        if c['type'] != 'unit' or c.get('desc'):
            continue
        parts = []
        for eid in c.get('abilities', []):
            if eid in eff:
                parts.append(eff[eid].get('desc', ''))
        for kw in c.get('keywords', []):
            parts.append(KW_DESC.get(kw.split(':')[0], ''))
        c['desc'] = ' '.join(p for p in parts if p).strip()

    dump_json(os.path.join(DATA, 'effects.json'), {
        'schema_version': 5,
        '_note': '常态特效 / 技能表。trigger × scope × kind 三维修法：什么时候触发、作用到谁、做什么。'
                 '由 tools/gen_cards.py 生成，改数值请改脚本重跑。unique=true 的是某个单位的专属技能。',
        '_field_help': {
            'trigger': 'passive / on_deploy / on_enter_front / on_attack / on_damaged / on_destroyed / on_enemy_order / turn_start / turn_end / active',
            'scope': 'self / adjacent_friendly / all_friendly / ally_unit / all_enemy / enemy_unit / enemy_hq / friendly_hq / friendly_unit',
            'kind': 'stat_mod / reduce_damage / deny_draw / damage / heal / shield / draw / add_card / no_counter / forbid_move / suppress / ramp / mill / bounce / execute / summon',
            'value': '伤害 / 治疗 / 护盾 / 抽牌 / 属性变化量',
            'once': '一生一次（用掉后不再触发）',
            'once_per_turn': '每回合一次（主动技能必须为 true）',
            'cost': '主动技能的指挥点消耗',
        },
        'effects': EFFECTS,
    })
    dump_json(os.path.join(DATA, 'cards.json'), {
        '_note': '卡牌表。type=unit 是单位卡（有攻/防/行动花费），type=order 是指令卡（有 kind/power/target）。'
                 '每张卡的 desc 是 KARDS 语言风格的效果说明，战斗里可随时查看。src/url 是素材溯源。'
                 '由 tools/gen_cards.py 生成。',
        'cards': cards,
    })

    n_u = sum(1 for c in cards if c['type'] == 'unit')
    n_o = sum(1 for c in cards if c['type'] == 'order')
    print('cards: %d（单位 %d / 指令 %d）' % (len(cards), n_u, n_o))
    print('effects: %d（专属技能 %d）' % (
        len(EFFECTS), sum(1 for e in EFFECTS if e.get('unique'))))
    costs = {}
    for c in cards:
        costs[c['cost']] = costs.get(c['cost'], 0) + 1
    print('费用分布:', dict(sorted(costs.items())))
    rd = {}
    for c in cards:
        rd[c['rarity']] = rd.get(c['rarity'], 0) + 1
    print('稀有度分布:', {k: rd[k] for k in RARITY_ORDER if k in rd})


if __name__ == '__main__':
    main()
