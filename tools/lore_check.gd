extends SceneTree
## 卡牌设定核验：把 cards.json / effects.json 和「原神官方设定」对账。
##
## 设计原则（为什么是这 4 类检查）：
##   玩家按**卡面 desc** 决策，所以 desc 与 effect 不符 = 玩家会做出错误决策 = P0。
##   元素/国家/机制是「设定合理性」，玩家看到卡名有预期，不符 = P1/P2。
##   数值强度是同费横向比较，脱离同批次 = P2。
##
## 用法：
##   $g --path . --headless --script res://tools/lore_check.gd
##   $g --path . --headless --script res://tools/lore_check.gd -- --md logs/lore.md
##
## 输出：控制台问题清单 + 末尾 LORE 统计行。退出码 = 有 P0 就 1，否则 0。

const CARDS := "res://data/tables/cards.json"
const EFFECTS := "res://data/tables/effects.json"

# ── 原神官方设定：角色 → 神之眼元素 ────────────────────────────────
# 来源：米游社/HoYoWiki 角色图鉴 + 萌娘百科「原神角色属性与武器速查表」。
const CANON_ELEMENT := {
	"安柏": "fire", "凯亚": "ice", "丽莎": "lightning", "芭芭拉": "water",
	"迪卢克": "fire", "雷泽": "lightning", "温迪": "wind", "琴": "wind",
	"班尼特": "fire", "诺艾尔": "geo", "菲谢尔": "lightning", "砂糖": "wind",
	"莫娜": "water", "迪奥娜": "ice", "阿贝多": "geo", "罗莎莉亚": "ice",
	"可莉": "fire",
	"优菈": "ice", "米卡": "ice", "杜林": "fire", "法尔伽": "wind",
	"塔利雅": "water", "特瓦林": "wind", "黑蛇骑士·斩风之剑": "wind",
	"凯瑟琳": "wind", "卯师傅": "fire",
	"香菱": "fire", "行秋": "water", "北斗": "lightning", "凝光": "geo",
	"重云": "ice", "刻晴": "lightning", "七七": "ice", "甘雨": "ice",
	"胡桃": "fire", "烟绯": "fire", "申鹤": "ice", "云堇": "geo",
	"夜兰": "water", "瑶瑶": "dendro", "白术": "dendro", "嘉明": "fire",
	"闲云": "wind", "蓝砚": "wind", "钟离": "geo", "辛焱": "fire",
	"魈": "wind", "若陀龙王": "geo", "黄金王兽": "geo",
	"黑蛇骑士·摧岩之钺": "geo",
	"神里绫华": "ice", "宵宫": "fire", "雷电将军": "lightning",
	"珊瑚宫心海": "water", "八重神子": "lightning", "荒泷一斗": "geo",
	"枫原万叶": "wind", "神里绫人": "water", "久岐忍": "lightning",
	"鹿野院平藏": "wind", "早柚": "wind", "托马": "fire", "五郎": "geo",
	"九条裟罗": "lightning", "流浪者": "wind", "千织": "geo",
	"绮良良": "dendro", "梦见月瑞希": "wind", "雷音权现": "lightning",
	"魔偶剑鬼": "wind", "千年珍珠骏麟": "lightning", "忍犬": "lightning",
	"提纳里": "dendro", "柯莱": "dendro", "多莉": "lightning",
	"赛诺": "lightning", "妮露": "water", "纳西妲": "dendro",
	"莱依拉": "ice", "珐露珊": "wind", "坎蒂丝": "water",
	"迪希雅": "fire", "艾尔海森": "dendro", "卡维": "dendro",
	"赛索斯": "lightning", "翠翎恐蕈": "dendro",
	"镀金旅团·叶轮舞者": "dendro", "镀金旅团·炽沙叙事人": "fire",
	"阿佩普的绿洲守望者": "dendro", "贪食匿叶龙山王": "dendro",
	"圣骸毒蝎": "lightning", "圣骸牙兽": "geo", "圣骸角鳄": "water",
	"圣骸飞蛇": "wind", "奈芙尔": "geo", "参量质变仪": "dendro",
	"林尼": "fire", "琳妮特": "wind", "菲米尼": "ice", "那维莱特": "water",
	"莱欧斯利": "ice", "芙宁娜": "water", "夏洛蒂": "ice",
	"娜维娅": "geo", "夏沃蕾": "fire", "克洛琳德": "lightning",
	"希格雯": "water", "艾梅莉埃": "dendro", "爱可菲": "ice",
	"纯水精灵·洛蒂娅": "water", "无相之水": "water", "水形幻人": "water",
	"吞星之鲸": "water", "实验性场力发生装置": "geo",
	"玛拉妮": "water", "基尼奇": "dendro", "希诺宁": "geo",
	"恰斯卡": "wind", "玛薇卡": "fire", "茜特菈莉": "ice",
	"欧洛伦": "lightning", "伊安珊": "lightning", "伊法": "wind",
	"卡齐娜": "geo", "瓦雷莎": "lightning", "灵觉隐修的迷者": "ice",
	"金焰绒翼龙暴君": "fire", "铁甲熔火帝皇": "fire",
	"蚀灭的源焰之主": "fire", "火法师": "fire", "爆炎树": "fire",
	"达达利亚": "water", "阿蕾奇诺": "fire", "哥伦比娅": "water",
	"「女士」": "ice", "丝柯克": "ice", "伊涅芙": "lightning",
	"叶洛亚": "geo", "菈乌玛": "geo", "菲林斯": "lightning",
	"雅珂达": "wind", "爱诺": "water", "丘丘岩盔王": "geo",
	"丘丘水行游侠": "water", "无相之冰": "ice", "无相之雷": "lightning",
	"愚人众·冰萤术士": "ice", "愚人众·火之债务处理人": "fire",
	"愚人众·藏镜仕女": "water", "愚人众·雷萤术士": "lightning",
	"愚人众·霜役人": "ice", "深渊使徒·激流": "water",
	"深渊咏者·渊火": "fire", "深渊咏者·紫电": "lightning",
	"轰炸机": "ice", "战斗机": "lightning",
}

# ── 原神官方设定：角色 → 出生国 ───────────────────────────────────
const CANON_NATION := {
	"安柏": "mondstadt", "凯亚": "mondstadt", "丽莎": "mondstadt",
	"芭芭拉": "mondstadt", "迪卢克": "mondstadt", "雷泽": "mondstadt",
	"温迪": "mondstadt", "琴": "mondstadt", "班尼特": "mondstadt",
	"诺艾尔": "mondstadt", "菲谢尔": "mondstadt", "砂糖": "mondstadt",
	"莫娜": "mondstadt", "迪奥娜": "mondstadt", "阿贝多": "mondstadt",
	"可莉": "mondstadt",
	"罗莎莉亚": "mondstadt", "优菈": "mondstadt", "米卡": "mondstadt",
	"法尔伽": "mondstadt", "塔利雅": "mondstadt", "特瓦林": "mondstadt",
	"杜林": "mondstadt", "凯瑟琳": "mondstadt",
	"香菱": "liyue", "行秋": "liyue", "北斗": "liyue", "凝光": "liyue",
	"重云": "liyue", "刻晴": "liyue", "七七": "liyue", "甘雨": "liyue",
	"胡桃": "liyue", "烟绯": "liyue", "申鹤": "liyue", "云堇": "liyue",
	"夜兰": "liyue", "瑶瑶": "liyue", "白术": "liyue", "嘉明": "liyue",
	"闲云": "liyue", "蓝砚": "liyue", "钟离": "liyue", "辛焱": "liyue",
	"魈": "liyue", "若陀龙王": "liyue", "黄金王兽": "liyue",
	"卯师傅": "liyue",
	"神里绫华": "inazuma", "宵宫": "inazuma", "雷电将军": "inazuma",
	"珊瑚宫心海": "inazuma", "八重神子": "inazuma", "荒泷一斗": "inazuma",
	"枫原万叶": "inazuma", "神里绫人": "inazuma", "久岐忍": "inazuma",
	"鹿野院平藏": "inazuma", "早柚": "inazuma", "托马": "inazuma",
	"五郎": "inazuma", "九条裟罗": "inazuma", "流浪者": "sumeru",
	"千织": "inazuma", "绮良良": "inazuma", "梦见月瑞希": "inazuma",
	"雷音权现": "inazuma", "魔偶剑鬼": "inazuma",
	"千年珍珠骏麟": "inazuma", "忍犬": "inazuma",
	"提纳里": "sumeru", "柯莱": "sumeru", "多莉": "sumeru",
	"赛诺": "sumeru", "妮露": "sumeru", "纳西妲": "sumeru",
	"莱依拉": "sumeru", "珐露珊": "sumeru", "坎蒂丝": "sumeru",
	"迪希雅": "sumeru", "艾尔海森": "sumeru", "卡维": "sumeru",
	"赛索斯": "sumeru", "翠翎恐蕈": "sumeru",
	"镀金旅团·叶轮舞者": "sumeru", "镀金旅团·炽沙叙事人": "sumeru",
	"阿佩普的绿洲守望者": "sumeru", "贪食匿叶龙山王": "sumeru",
	"圣骸毒蝎": "sumeru", "圣骸牙兽": "sumeru", "圣骸角鳄": "sumeru",
	"圣骸飞蛇": "sumeru", "参量质变仪": "sumeru",
	"林尼": "fontaine", "琳妮特": "fontaine", "菲米尼": "fontaine",
	"那维莱特": "fontaine", "莱欧斯利": "fontaine", "芙宁娜": "fontaine",
	"夏洛蒂": "fontaine", "娜维娅": "fontaine", "夏沃蕾": "fontaine",
	"克洛琳德": "fontaine", "希格雯": "fontaine", "艾梅莉埃": "fontaine",
	"爱可菲": "fontaine", "纯水精灵·洛蒂娅": "fontaine",
	"无相之水": "fontaine", "水形幻人": "fontaine", "吞星之鲸": "fontaine",
	"实验性场力发生装置": "fontaine",
	"玛拉妮": "natlan", "基尼奇": "natlan", "希诺宁": "natlan",
	"恰斯卡": "natlan", "玛薇卡": "natlan", "茜特菈莉": "natlan",
	"欧洛伦": "natlan", "伊安珊": "natlan", "伊法": "natlan",
	"卡齐娜": "natlan", "瓦雷莎": "natlan", "灵觉隐修的迷者": "natlan",
	"金焰绒翼龙暴君": "natlan", "铁甲熔火帝皇": "natlan",
	"蚀灭的源焰之主": "natlan", "火法师": "natlan", "爆炎树": "natlan",
	"达达利亚": "snezhnaya", "阿蕾奇诺": "snezhnaya",
	"哥伦比娅": "snezhnaya", "「女士」": "snezhnaya",
	"丝柯克": "snezhnaya", "伊涅芙": "snezhnaya", "叶洛亚": "snezhnaya",
	"菈乌玛": "snezhnaya", "菲林斯": "snezhnaya", "雅珂达": "snezhnaya",
	"爱诺": "snezhnaya", "无相之冰": "snezhnaya",
	"愚人众·冰萤术士": "snezhnaya", "愚人众·火之债务处理人": "snezhnaya",
	"愚人众·藏镜仕女": "snezhnaya", "愚人众·雷萤术士": "snezhnaya",
	"愚人众·霜役人": "snezhnaya", "深渊使徒·激流": "snezhnaya",
	"深渊咏者·渊火": "snezhnaya", "深渊咏者·紫电": "snezhnaya",
}

# ── 原神官方设定：角色 → 「最该有的机制」一句话 ─────────────────────
const SIGNATURE := {
	"钟离": "护盾(玉璋护盾)+岩脊，是全队减伤核心",
	"甘雨": "嘲讽冰莲(山泽麟迹)+冰雨(降众天华)，蓄力霜华矢",
	"雷电将军": "全队充能+雷罚协同攻击，梦想一心",
	"纳西妲": "蕴种印连结(元素反应连锁)+摩耶之殿领域",
	"艾尔海森": "琢光镜层数→光幕追加伤害，层数越多越强",
	"提纳里": "识果种雷的嘲讽领域 + 4 枚追踪藏蕴花矢",
	"胡桃": "低血量变身高攻、安神秘法(伤害+回血)",
	"迪卢克": "逆焰之刃三段斩、攻击力随输出成长",
	"温迪": "聚怪(风神之诗)、扩散元素染色",
	"那维莱特": "衡平推裁持续水柱、吸收源水之滴回血",
	"刻晴": "位移星斗归位、雷元素高频输出",
	"凝光": "璇玑屏挡远程、天权崩玉(岩伤爆发)",
	"荒泷一斗": "怒气/乱神之怪力，攻击力越打越高",
	"芭芭拉": "演唱治疗(重击/元素爆发)，水环持续回血",
	"优菈": "凝浪之光剑累积光降之剑，最后一次性引爆",
	"宵宫": "焰硝庭火舞连射，火附魔持续输出",
	"八重神子": "杀生樱(野干役咒)雷狐自动攻击",
	"神里绫华": "神里流·冰华、霜灭(冰刃)位移",
	"枫原万叶": "聚怪(千早振)、元素染色+扩散增幅",
	"夜兰": "破局矢后台水伤、玄掷玲珑持续输出",
	"流浪者": "风刃倾落、浮空状态下持续输出",
	"妮露": "七域舞步强化绽放(丰穰之核)",
	"迪希雅": "净焰剑狱领域，为队友承伤+减伤",
	"赛诺": "圣仪·煟煌随狼行长期变身、雷伤爆发",
	"五郎": "岩系辅助，为队友加防御与岩伤",
	"九条裟罗": "天狗咒雷为全队加攻击力",
	"托马": "真红炽火之大铠(护盾)+燃烧连锁",
	"云堇": "破嶂见旌仪为普通攻击增伤",
	"可莉": "蹦蹦炸弹(爆裂击退)+轰轰火花(持续轰炸)",
	"白术": "草系治疗(愈气全形论)+护盾",
	"珊瑚宫心海": "海人化羽持续水伤+全队治疗",
	"七七": "寒病鬼差治疗、仙法·救苦度厄(复活)",
	"琴": "蒲公英之风(治疗+击退)、风压剑聚怪",
	"莫娜": "星命定轨(占星)+水中幻愿(复制/嘲讽)",
	"班尼特": "美妙旅程领域加攻击力+治疗",
	"菲谢尔": "奥兹(夜巡翎羽)雷协同攻击",
	"行秋": "雨帘剑减伤+古华剑·裁雨留虹",
	"北斗": "捉浪(弹反)、斫雷(雷伤)",
	"重云": "灵刃·重华叠霜(冰附魔)+压制",
	"香菱": "锅巴(旋火轮)+万民百味",
	"申鹤": "冰伤增幅(仰灵威召将役咒)",
	"莱依拉": "垂裳端凝之夜(护盾)+安眠帷幕",
	"坎蒂丝": "圣仪·苍鹭庇卫(护盾)、水附魔",
	"多莉": "回能(镇灵之灯)+治疗",
	"珐露珊": "风伤增幅(风压坍陷)",
	"琳妮特": "运变惊奇(压制)+风伤",
	"林尼": "隐具魔术箭(召唤)+火伤",
	"菲米尼": "冰伤+压力(减伤)",
	"莱欧斯利": "冰拳连击、冰伤",
	"芙宁娜": "万众狂欢(召唤)、抽牌",
	"娜维娅": "岩伤爆发(典仪式晶火)+护盾",
	"夏沃蕾": "净化(近迫式急促上膛)+封印",
	"克洛琳德": "残光将终连击+治疗",
	"希格雯": "治疗+减伤",
	"玛拉妮": "爆瀑飞弹(召唤)+水伤",
	"基尼奇": "悬木之契(血契)+雷/草连锁",
	"希诺宁": "护盾+减伤(岩系辅助)",
	"恰斯卡": "巡宇的调整(立案)+手牌调整",
	"玛薇卡": "焚曜之环(全体伤害)",
	"茜特菈莉": "护盾+减伤",
	"欧洛伦": "压制+攻击成长",
	"达达利亚": "断流(连锁)+魔王武装",
	"阿蕾奇诺": "厄月将升(受击回血)",
	"哥伦比娅": "汲取+治疗",
	"「女士」": "汲取+阵亡爆",
	"丝柯克": "处决+无反击",
	"伊涅芙": "护盾",
	"卡维": "护盾+抽牌",
	"卡齐娜": "辩护+回能",
	"叶洛亚": "净化+治疗",
	"塔利雅": "治疗+护盾",
	"奈芙尔": "情报+立案",
	"杜林": "阵亡爆+回能",
	"梦见月瑞希": "压制+抽牌",
	"爱可菲": "治疗+压制",
	"爱诺": "抽牌+造卡",
	"特瓦林": "全体护盾+全体伤害",
	"瓦雷莎": "攻击成长",
	"纯水精灵·洛蒂娅": "召唤",
	"绮良良": "护盾(猫箱急急如律令)",
	"翠翎恐蕈": "守域+阵亡治疗",
	"菈乌玛": "治疗+抽能",
	"菲林斯": "烟幕+立案",
	"蚀灭的源焰之主": "弃牌+夺取",
	"贪食匿叶龙山王": "汲取+夺取",
	"赛索斯": "抽能+抽牌",
	"辛焱": "护盾+击退",
	"金焰绒翼龙暴君": "攻击成长+阵亡爆",
	"铁甲熔火帝皇": "减伤+攻击成长",
	"魈": "血契(夜叉的代价)+击退",
	"魔偶剑鬼": "召唤",
	"黄金王兽": "击退+攻击成长",
	"黑蛇骑士·摧岩之钺": "处决+封印",
	"黑蛇骑士·斩风之剑": "连锁+无反击",
	"无相之冰": "全体伤害+减伤",
	"无相之水": "元素汲取+击退",
	"无相之雷": "连锁+抽能",
	"水形幻人": "元素汲取+回血",
	"吞星之鲸": "元素汲取+弃牌",
	"丘丘岩盔王": "守域+减伤",
	"丘丘水行游侠": "击退+回血",
	"愚人众·冰萤术士": "染色+压制",
	"愚人众·火之债务处理人": "汲取+立案",
	"愚人众·藏镜仕女": "镜像+镜反",
	"愚人众·雷萤术士": "召唤",
	"愚人众·霜役人": "压制+抽能",
	"深渊使徒·激流": "汲取+弃牌",
	"深渊咏者·渊火": "净化+全体伤害",
	"深渊咏者·紫电": "连锁+无反击",
	"雷音权现": "连锁+阵亡爆",
	"千年珍珠骏麟": "抽能+减伤",
	"实验性场力发生装置": "禁移+减伤",
	"灵觉隐修的迷者": "封印+洞察",
	"忍犬": "汲取+无反击",
	"火法师": "伤害",
	"爆炎树": "全体伤害",
	"轰炸机": "全体伤害",
	"战斗机": "处决",
	"若陀龙王": "守域+弃牌",
	"安柏": "兔兔伯爵(嘲讽+延时爆炸)+瞄准射击火附着",
	"凯亚": "霜袭冰锥+凛冽轮舞冰环，副C冰伤",
	"丽莎": "蔷薇的雷光(雷光召唤持续雷击)+引雷叠层",
	"雷泽": "利爪与苍雷(雷狼附身)+雷牙强化普攻",
	"诺艾尔": "护心铠(护盾+治疗)与大扫除岩伤，盾奶一体",
	"砂糖": "小型风灵聚怪+元素染色扩散，全队精通",
	"迪奥娜": "猫爪冻冻护盾+最烈特调治疗冰雨，盾奶一体",
	"阿贝多": "拟造阳华岩花领域，范围内周期性岩伤",
	"罗莎莉亚": "噬罪的告解背刺位移+终末的悲叹冰枪",
	"米卡": "灵翼全队攻速+星霜的祝福治疗",
	"烟绯": "丹书立约叠火印，凭此结契引爆",
	"瑶瑶": "玉颗珊珊月中落：月桂召唤物持续治疗与挂草",
	"嘉明": "瑞兽临门火兽协同攻击",
	"闲云": "朝起暮落风场聚怪+全队治疗",
	"神里绫人": "镜花水影+瞬水剑，水囿领域",
	"久岐忍": "越祓草轮草环持续挂草+治疗",
	"鹿野院平藏": "小漩涡聚怪+勠心拳蓄力",
	"早柚": "风隐急进滚动冲撞+治疗",
	"千织": "羽袖台风人偶协同攻击+岩造物",
	"柯莱": "拂花偈叶草回旋镖+猫猫秘宝草领域挂草",
	"镀金旅团·叶轮舞者": "召唤叶轮持续草伤，草元素群体消耗",
	"镀金旅团·炽沙叙事人": "召唤炽沙持续火伤，火元素群体消耗",
	"阿佩普的绿洲守望者": "绿洲领域持续挂草+草造物",
	"圣骸毒蝎": "草元素毒刺与潜地突袭",
	"圣骸牙兽": "草元素撕咬与冲锋",
	"圣骸角鳄": "草元素角撞与潜地",
	"圣骸飞蛇": "草元素俯冲与毒雾",
	"参量质变仪": "转化元素换取随机增益",
	"夏洛蒂": "瞬时剪影冰霜标记+记者宣言治疗冰伤",
	"艾梅莉埃": "柔灯挽歌燃灯者持续草伤，余薰给敌人挂燃烧",
	"伊安珊": "夜巡雷元素冲刺+治疗",
	"伊法": "风元素医疗支援",
	"雅珂达": "剧情角色（纳塔），无标志性战斗机制",
	"法尔伽": "剧情角色（西风大团长），无实装战斗机制",
	"凯瑟琳": "冒险家协会接待，无战斗能力",
	"卯师傅": "剧情NPC（万民堂主厨），无战斗能力",
	"蓝砚": "剧情角色，无标志性战斗机制",
}

# ── 元素反应规则（来源：data/tables/reactions.json + 原神官方反应表） ──
const REACTION_RULES := {
	"蒸发": "火+水，增幅；本作采用固定 +2 伤害（取消倍率）",
	"融化": "火+冰，增幅；本作固定 +2 伤害",
	"超载": "火+雷，剧变；本作固定 2 点伤害",
	"超导": "冰+雷，剧变；本作对同阵线其它单位 1 点穿透",
	"扩散": "风 + 火/水/雷/冰，剧变；本作对同阵线其它单位 1 点穿透",
	"结晶": "岩 + 火/水/雷/冰/草，剧变；本作 +1 护盾",
	"感电": "雷+水，共存型(consume 0)；对同阵线其它单位 1 点穿透 + 感电状态 2 回合",
	"冻结": "冰+水，共存型(consume 0)；挂「immobilized」1 回合",
	"燃烧": "火+草，剧变；挂「burn」状态 2 回合",
	"绽放": "水+草，剧变；1 点伤害",
	"超绽放/烈绽放": "原神里是绽放核被雷/火触发；本作由绽放 + 状态承载，未单列 id",
	"原激化": "雷+草（激化），剧变；本作 2 点伤害",
}

# ── 「value 会直接显示在卡面上」的 kind（用于数字对账，避免假阳性）──────
# 反例：deny_draw value=1 表示「1 回合不抽」，卡面不必写数字；
#        intel_pick value 根本没被 _apply_one_effect 读取（代码里硬编码看 2 张）。
const NUMERIC_KINDS := ["damage", "heal", "shield", "draw", "mill", "ramp",
	"stat_mod", "summon", "execute", "chain", "splash", "drain", "push_back",
	"bounce", "taunt", "advocate", "nightsoul", "bulwark", "reduce_damage"]

const KIND_SYNONYMS := {
	"damage": ["伤害", "点伤"],
	"heal": ["恢复", "治疗", "回复"],
	"shield": ["护盾"],
	"stat_mod": ["攻击力"],
	"draw": ["抽"],
	"ramp": ["指挥点"],
	"suppress": ["压制"],
	"seal": ["封印"],
	"taunt": ["优先攻击", "守域", "仇恨"],
	"drain": ["汲取", "按实际伤害回复", "回复自身", "按实际"],
	"bounce": ["退回"],
	"push_back": ["逼回", "逼退", "炸回"],
	"summon": ["召唤"],
	"mark": ["立案"],
	"execute": ["消灭", "处决"],
	"chain": ["连锁", "同元素的其它", "同元素"],
	"mill": ["弃掉", "牌库顶"],
	"purge": ["移除", "净化"],
	"siphon": ["失去", "指挥点"],
	"element_shift": ["改为", "染成"],
	"aura_drain": ["抽走"],
	"advocate": ["辩护"],
	"nightsoul": ["夜魂"],
	"bulwark": ["重嶂"],
	"smoke": ["烟幕"],
	"reset_action": ["重新蓄势", "恢复行动"],
	"mirror": ["复制"],
	"steal_buff": ["偷走", "夺取"],
	"reflect": ["反弹", "镜反"],
	"blood_pact": ["生命为代价", "失去"],
	"recall": ["收回", "回手"],
	"intel_pick": ["手牌"],
	"tutor_type": ["牌库", "检索"],
	"tutor_high": ["定向"],
	"akasha": ["虚空调取", "知识池"],
	"resurrect": ["复活", "归来"],
	"reduce_damage": ["受到的伤害减", "伤害减", "受伤 -", "减伤", "受伤-"],
	"forbid_move": ["不能移动"],
	"verdict": ["定罪"],
	"sacrifice": ["献祭"],
	"equip": ["装备"],
	"add_card": ["加入手牌", "获得 1 张卡"],
	"deny_draw": ["不抽牌", "不抽"],
	"no_counter": ["反击"],
	"insight": ["费用 -1", "指令 -1 费", "-1 费", "费用-1"],
	"swap_hand": ["置换", "弃掉 1 张手牌", "弃 1 张"],
	"splash": ["穿透"],
}

var _p0: Array = []
var _p1: Array = []
var _p2: Array = []
var _checked := 0
var _md_path := ""
## 已判定为「占位 stub」的卡 id —— 后面的检查要跳过，否则同一张卡会被报两三次。
var _stub_ids: Dictionary = {}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		if args[i] == "--md" and i + 1 < args.size():
			_md_path = args[i + 1]
			i += 1
		i += 1

	var cards_doc := DataLoader.load_json(CARDS)
	var cards: Array = cards_doc.get("cards", [])
	var effs_doc := DataLoader.load_json(EFFECTS)
	var effs: Dictionary = {}
	for e in effs_doc.get("effects", []):
		if typeof(e) == TYPE_DICTIONARY:
			effs[str(e.get("id", ""))] = e

	print("========== 卡牌设定核验（lore_check）==========")
	print("cards=%d  effects=%d" % [cards.size(), effs.size()])
	print("设定库：元素 %d 条、国家 %d 条、机制一句话 %d 条、反应规则 %d 条" % [
		CANON_ELEMENT.size(), CANON_NATION.size(), SIGNATURE.size(), REACTION_RULES.size()])
	print("")

	_scan_empty_and_dangling(cards, effs)
	_scan_stub_effects(cards, effs)       # 先标记 stub，后面的检查跳过这些卡
	_scan_unit_descriptions(cards, effs)
	_scan_nonunit_descriptions(cards, effs)
	_scan_desc_promises_damage(cards, effs)
	_scan_elements_and_nations(cards)
	_scan_power_vs_value(cards, effs)
	_scan_strength(cards, effs)

	print("")
	print("========== P0（会让玩家做出错误决策）==========")
	_dump(_p0)
	print("")
	print("========== P1（明显不符角色设定）==========")
	_dump(_p1)
	print("")
	print("========== P2（强度失衡或国家错）==========")
	_dump(_p2)

	print("")
	print("========== 统计 ==========")
	print("核验卡牌 %d 张 / 全库 %d 张" % [_checked, cards.size()])
	print("P0=%d  P1=%d  P2=%d  总计=%d" % [_p0.size(), _p1.size(), _p2.size(),
		_p0.size() + _p1.size() + _p2.size()])
	print("LORE=P0:%d P1:%d P2:%d CHECKED:%d" % [_p0.size(), _p1.size(),
		_p2.size(), _checked])

	if _md_path != "":
		_write_md(cards.size())

	quit(1 if _p0.size() > 0 else 0)


# ══════════════ 工具 ══════════════

func _add(arr: Array, sev: String, id: String, name: String, now: String,
		prob: String, fix: String, basis: String) -> void:
	arr.append({"id": id, "name": name, "now": now, "prob": prob,
		"fix": fix, "basis": basis, "sev": sev})


func _dump(arr: Array) -> void:
	if arr.is_empty():
		print("  （无）")
		return
	for r in arr:
		print("  [%s] %s 《%s》" % [r.sev, r.id, r.name])
		print("        现状：%s" % r.now)
		print("        问题：%s" % r.prob)
		print("        建议：%s" % r.fix)
		print("        依据：%s" % r.basis)


func _kinds_of(c: Dictionary) -> Array:
	var out: Array = []
	var ef = c.get("effect", "")
	if ef is String and ef != "":
		out.append(ef)
	var ab = c.get("abilities", [])
	if ab is Array:
		for a in ab:
			out.append(str(a))
	return out


func _all_effects(c: Dictionary, effs: Dictionary) -> Array:
	var out: Array = []
	for k in _kinds_of(c):
		var e = effs.get(str(k), {})
		if e is Dictionary and not e.is_empty():
			out.append(e)
	return out


func _primary_effect(c: Dictionary, effs: Dictionary) -> Dictionary:
	var ks := _kinds_of(c)
	if ks.is_empty():
		return {}
	var e = effs.get(str(ks[0]), {})
	return e if e is Dictionary else {}


func _numbers_in(s: String) -> Array:
	var out: Array = []
	var cur := ""
	for i in range(s.length()):
		var ch := s[i]
		if ch >= "0" and ch <= "9":
			cur += ch
		elif cur != "":
			out.append(int(cur))
			cur = ""
	if cur != "":
		out.append(int(cur))
	return out


func _is_cjk_frag(s: String) -> bool:
	if s.length() < 3:
		return false
	for i in range(s.length()):
		var ch := s[i]
		if ch < "一" or ch > "鿿":
			return false
	return true


## 取前 n 个字符（字符串切片在 GDScript 里要 substr，不能用 [:n]）。
func _head(s: String, n: int) -> String:
	if s.length() <= n:
		return s
	return s.substr(0, n) + "…"


func _desc_mentions_effect(desc: String, e: Dictionary) -> bool:
	var kind := str(e.get("kind", ""))
	var syns: Array = []
	if KIND_SYNONYMS.has(kind):
		syns = KIND_SYNONYMS[kind]
	for s in syns:
		if str(s) != "" and desc.find(str(s)) >= 0:
			return true
	if str(e.get("trigger", "")) == "active" and desc.find("主动") >= 0:
		return true
	# 兜底：effects.json 的 desc 里若有 ≥4 字全中文片段出现在卡面，也算写了
	var edesc := str(e.get("desc", ""))
	if edesc.length() >= 4:
		var top: int = mini(9, edesc.length())
		for n in range(4, top + 1):
			for i in range(0, edesc.length() - n + 1):
				var frag := edesc.substr(i, n)
				if _is_cjk_frag(frag) and desc.find(frag) >= 0:
					return true
	return false


func _effect_summary(es: Array) -> String:
	var parts: Array = []
	for e in es:
		var trg: String = str(e.get("trigger", ""))
		var trg_cn := ""
		match trg:
			"on_deploy": trg_cn = "部署："
			"on_attack": trg_cn = "攻击后："
			"turn_start": trg_cn = "回合开始："
			"on_damaged": trg_cn = "受击后："
			"on_destroyed": trg_cn = "阵亡时："
			"active": trg_cn = "主动："
			"passive": trg_cn = "被动："
			_: trg_cn = "%s：" % trg
		parts.append("%s%s %s" % [trg_cn, str(e.get("kind", "")),
			str(e.get("value", ""))])
	return "；".join(parts)


func _el_cn(e: String) -> String:
	match e:
		"fire": return "火"
		"water": return "水"
		"lightning": return "雷"
		"ice": return "冰"
		"wind": return "风"
		"geo": return "岩"
		"dendro": return "草"
		"none": return "无"
		_: return e


func _nat_cn(n: String) -> String:
	match n:
		"mondstadt": return "蒙德"
		"liyue": return "璃月"
		"inazuma": return "稻妻"
		"sumeru": return "须弥"
		"fontaine": return "枫丹"
		"natlan": return "纳塔"
		"snezhnaya": return "至冬"
		"none": return "无"
		_: return n


# ══════════════ 检查 1：desc 为空 / 引用断裂 ══════════════
func _scan_empty_and_dangling(cards: Array, effs: Dictionary) -> void:
	_checked = cards.size()
	for c in cards:
		var cid := str(c.get("id", ""))
		var cname := str(c.get("name", ""))
		var ctype := str(c.get("type", ""))
		var desc := str(c.get("desc", ""))
		var ks := _kinds_of(c)
		var es := _all_effects(c, effs)

		# 1a. desc 全空
		if desc.strip_edges() == "" and not es.is_empty():
			var detail: Array = []
			for e in es:
				detail.append("%s=%s" % [str(e.get("kind", "")),
					str(e.get("value", ""))])
			_add(_p0, "P0", cid, cname,
				"type=%s  desc=\"\"  effect=%s" % [ctype, ",".join(ks)],
				"卡面 desc 完全为空 —— 玩家打开卡面看不到任何效果，无法决策",
				"把 effects.json 里该条的 desc 抄进 cards.json 的 desc（实际效果：%s）" % ",".join(detail),
				"CardView 只渲染 card.desc；effects.json 的 desc 从不显示")

		# 1b. 引用断裂
		for k in ks:
			if str(k) == "":
				continue
			if not effs.has(str(k)):
				_add(_p0, "P0", cid, cname,
					"effect/abilities 指向不存在的 id: %s" % k,
					"数据引用断裂 —— 这张牌打出后什么都不会发生",
					"补 effects.json 里的 %s，或改成正确的 id" % k,
					"data/tables/effects.json 没有这个 id")

		# 1c. desc 说「没有特效」但实际有特效
		if desc.find("没有特效") >= 0 and not es.is_empty():
			var kinds: Array = []
			for e in es:
				kinds.append(str(e.get("kind", "")))
			_add(_p0, "P0", cid, cname,
				"desc=「%s」 实际 abilities=%s" % [desc, ",".join(kinds)],
				"卡面明说「没有特效」，实际有 %s —— 玩家会把它当白板兵用" % ",".join(kinds),
				"二选一：①删掉 abilities 里的特效，真做成白板；②desc 改成「被动：该单位在场时，敌方单位必须优先攻击它」",
				"desc 与 abilities 直接矛盾")


# ══════════════ 检查 2：effect 是占位 stub（翻译未完成）══════════════
func _scan_stub_effects(cards: Array, effs: Dictionary) -> void:
	for c in cards:
		var cid := str(c.get("id", ""))
		var cname := str(c.get("name", ""))
		var es := _all_effects(c, effs)
		if es.is_empty():
			continue
		var stubs: Array = []
		var descs: Array = []
		for e in es:
			var ed := str(e.get("desc", "")).strip_edges()
			if ed == "" or ed == "。" or ed == ".":
				stubs.append("%s=%s" % [str(e.get("kind", "")),
					str(e.get("value", ""))])
				descs.append(ed)
		if stubs.is_empty():
			continue
		_stub_ids[cid] = true
		_add(_p0, "P0", cid, cname,
			"effect.desc=「%s」（占位）  实际 kind=%s  卡面 desc=「%s」" % [
				"、".join(descs), ",".join(stubs), _head(str(c.get("desc", "")), 60)],
			"这条特效是**占位 stub**：effects.json 里 desc 只写了一个句号、kind 是兜底的 reduce_damage 1，" +
			"而卡面写的是七圣召唤原卡文（还是被截断的）。玩家按卡面以为有 A 效果，实际结算的是「全体友军受到的伤害 -1」——" +
			"这是本项目最严重的一类「卡面与结算完全无关」",
			"三种处理：①按卡面原文实现真正的特效（最费工）；②把卡面 desc 改成实际生效的「全体友军受到的伤害 -1」；③把这张卡从卡池移除（limit=0）",
			"effects.json 的 desc 是「。」= 生成器占位；battle.gd 的 _field_fire 对 reduce_damage 是 pass（走光环），所以卡面承诺的效果根本不存在")


# ══════════════ 检查 3：单位卡 desc 漏写启动效果 ══════════════
func _scan_unit_descriptions(cards: Array, effs: Dictionary) -> void:
	for c in cards:
		if str(c.get("type", "")) != "unit":
			continue
		if _stub_ids.has(str(c.get("id", ""))):
			continue
		var desc := str(c.get("desc", ""))
		if desc.strip_edges() == "":
			continue
		var es := _all_effects(c, effs)
		if es.size() < 2:
			continue
		var missing: Array = []
		for e in es:
			if _desc_mentions_effect(desc, e):
				continue
			missing.append("%s/%s(%s)" % [str(e.get("trigger", "")),
				str(e.get("kind", "")), str(e.get("value", ""))])
		if missing.is_empty():
			continue
		_add(_p0, "P0", str(c.get("id", "")), str(c.get("name", "")),
			"desc=「%s」  实际特效=%s" % [desc, ", ".join(_kinds_of(c))],
			"卡面漏写了 %s —— 玩家不知道这张牌能主动做这些，会低估它" % ", ".join(missing),
			"在 desc 补一句：%s" % _effect_summary(es),
			"卡面必须完整列出该单位的全部特效（部署/攻击后/回合开始/主动/被动）")


# ══════════════ 检查 4：非单位卡 desc 与 effect 不符 ══════════════
func _scan_nonunit_descriptions(cards: Array, effs: Dictionary) -> void:
	for c in cards:
		var ctype := str(c.get("type", ""))
		if ctype == "unit":
			continue
		var cid := str(c.get("id", ""))
		var cname := str(c.get("name", ""))
		if _stub_ids.has(cid):
			continue          # stub 已在检查 2 报过，不重复
		var desc := str(c.get("desc", ""))
		if desc.strip_edges() == "":
			continue          # 空的已在检查 1 报过
		var es := _all_effects(c, effs)
		if es.is_empty():
			continue

		# 4a. 种类没写
		var missed: Array = []
		for e in es:
			if not _desc_mentions_effect(desc, e):
				missed.append("%s(%s)" % [str(e.get("kind", "")),
					str(e.get("value", ""))])
		if not missed.is_empty():
			_add(_p0, "P0", cid, cname,
				"desc=「%s」  effect 里有 %s" % [desc, ",".join(missed)],
				"卡面没写 %s —— 打出去会发生卡面没承诺的事" % ",".join(missed),
				"在 desc 补一句：%s" % _effect_summary(es),
				"desc 必须覆盖 effects.json 的主效果与 also[]")

		# 4b. 数字不符（只比「value 会显示在卡面上」的 kind）
		var e0 := _primary_effect(c, effs)
		if e0.is_empty() or e0.get("value") == null:
			continue
		var kind := str(e0.get("kind", ""))
		if NUMERIC_KINDS.find(kind) < 0:
			continue
		var v := int(e0.get("value", 0))
		if v == 0:
			continue
		var nums := _numbers_in(desc)
		# 注意：stat_mod 的 value 可以是负数（伪证 -2），卡面上印的是「-2」，
		# 而 _numbers_in 只抓正整数 → 会把「2 费 + -2 攻」当成两个都对不上，误报 P0。
		# 所以负数取绝对值再比。
		var av := absi(v)
		if nums.is_empty() or nums.has(v) or nums.has(av):
			continue
		# desc 里没有任何数字等于 effect.value，但卡面确实写了数字 → 数字对不上
		var pw := int(c.get("power", 0))
		var pw_note := ""
		if pw != 0 and pw != v:
			pw_note = "，power 也是 %d（同样错）" % pw
		_add(_p0, "P0", cid, cname,
			"desc=「%s」  实际 effect=%s/%d  power=%d%s" % [
				desc, kind, v, pw, pw_note],
			"卡面写的数字和实际结算不一致（卡面 %s，实际 %d）—— 玩家按卡面决策必然算错" % [
				str(nums), v],
			"把 desc 与 power 都改成 %d（以 effects.json 为准；运行时只读 effects.json 的 value）" % v,
			"_play_order_effect → _apply_one_effect 读的是 e.value；power 只给 CardView 显示")


# ══════════════ 检查 4c：desc 承诺「造成 N 点伤害」但 kind 根本不造成伤害 ══════════════
## 为什么单独一条：`_scan_nonunit_descriptions` 只比「数字是否等于 value」，
## 而这里的问题是**种类不符** —— desc 说打伤害，kind 却是 mark/bounce/push_back 之类
## 只在局部带伤害、或者压根不结算伤害的分支。实测 `mark` 分支（battle.gd:3034）
## 只做 `t.marked = value`，一个点血都不掉，但 6 条 mark 特效的 desc 都写着「造成 3 点伤害」。
## 玩家按卡面出牌 → 敌人没掉血 → 直接输掉这一手。
const DAMAGING_KINDS := ["damage", "splash", "chain", "drain", "push_back",
	"execute", "verdict", "purge", "blood_pact", "mirror", "reflect"]

func _scan_desc_promises_damage(cards: Array, effs: Dictionary) -> void:
	for c in cards:
		var cid := str(c.get("id", ""))
		if _stub_ids.has(cid):
			continue
		var desc := str(c.get("desc", ""))
		if desc.strip_edges() == "":
			continue
		# 卡面 desc 有没有承诺伤害
		var re := RegEx.new()
		re.compile("造成\\s*\\d+\\s*点")
		if re.search(desc) == null:
			continue
		var es := _all_effects(c, effs)
		if es.is_empty():
			continue
		# 这张卡「真正会造成伤害」的特效有几条？一条都没有 → 卡面在说谎
		var has_dmg := false
		var kinds: Array = []
		for e in es:
			var k := str(e.get("kind", ""))
			kinds.append(k)
			if DAMAGING_KINDS.has(k):
				has_dmg = true
			# also[] 子效果也要看
			var also: Array = e.get("also", []) if e.get("also") is Array else []
			for a in also:
				if typeof(a) == TYPE_DICTIONARY and DAMAGING_KINDS.has(str(a.get("kind", ""))):
					has_dmg = true
		if has_dmg:
			continue
		var e0 := _primary_effect(c, effs)
		_add(_p0, "P0", cid, str(c.get("name", "")),
			"desc=「%s」  实际 kind=%s，**不结算任何伤害**" % [desc, ", ".join(kinds)],
			"卡面承诺「造成 N 点伤害」，但 %s 分支只做状态标记/位移，一个点血都不掉 —— 玩家按卡面出牌会白打一张" % ", ".join(kinds),
			"二选一：①把 desc 改成只写实际效果（如「立案 1 个敌方单位」）；②在该特效里补一条 also[] 的 damage 子效果，让承诺的伤害真的结算",
			"battle.gd `_apply_one_effect` 的 %s 分支没有 _effect_damage 调用" % ", ".join(kinds))


# ══════════════ 检查 5：元素 / 国家 ══════════════
func _scan_elements_and_nations(cards: Array) -> void:
	var el_cnt := {}
	var nat_bad := 0
	var nat_examples: Array = []
	for c in cards:
		if str(c.get("type", "")) != "unit":
			continue
		var cid := str(c.get("id", ""))
		var nm := str(c.get("name", ""))
		var el := str(c.get("element", ""))
		var nat := str(c.get("nation", ""))
		var e := str(el)
		el_cnt[e] = int(el_cnt.get(e, 0)) + 1

		# 5a. 元素不符
		if CANON_ELEMENT.has(nm):
			var want := str(CANON_ELEMENT[nm])
			if el != want:
				var sig := ""
				if SIGNATURE.has(nm):
					sig = "；该角色最该有的机制：%s" % str(SIGNATURE[nm])
				_add(_p1, "P1", cid, nm,
					"element=%s  nation=%s%s" % [el, nat, sig],
					"元素错：原神里《%s》是%s元素，数据写成 %s —— 影响元素反应（%s角色打不出%s相关反应）与卡组归属" % [
						nm, _el_cn(want), _el_cn(el), _el_cn(want), _el_cn(want)],
					"element 改成 \"%s\"" % want,
					"原神官方神之眼：%s = %s（HoYoWiki 角色图鉴）" % [nm, _el_cn(want)])

		# 5b. 国家不符
		if CANON_NATION.has(nm):
			var wn := str(CANON_NATION[nm])
			if nat != wn:
				nat_bad += 1
				if nat_examples.size() < 8:
					nat_examples.append("%s(%s→%s)" % [nm, nat, wn])
				_add(_p2, "P2", cid, nm,
					"nation=%s（应为 %s）" % [nat, wn],
					"国家错：《%s》是%s出身，数据写成 %s —— 影响国情值与套牌归属" % [
						nm, _nat_cn(wn), _nat_cn(nat)],
					"nation 改成 \"%s\"" % wn,
					"原神角色出身国（官方角色图鉴）")

	# 5c. 全局：草元素被硬映射成岩
	var dendro := int(el_cnt.get("dendro", 0))
	var geo := int(el_cnt.get("geo", 0))
	if dendro <= 3:
		_add(_p1, "P1", "（全局）", "草元素单位卡总数",
			"unit 卡里 dendro=%d 张，geo=%d 张" % [dendro, geo],
			"草元素几乎全被标成岩元素 —— 须弥/纳塔的草系角色打不出绽放/原激化/燃烧，半套元素系统空转；" +
			"而 reactions.json 里 dendro 的三个反应是完整实现的",
			"把草系角色 element 批量改成 \"dendro\"：瑶瑶 g032、白术 g033、提纳里 g051、柯莱 g052、" +
			"纳西妲 g056、艾尔海森 g061、卡维 a009、翠翎恐蕈 a043、艾梅莉埃 g075、基尼奇 g077、" +
			"阿佩普的绿洲守望者 a055、镀金旅团·叶轮舞者 a053、贪食匿叶龙山王 a047、绮良良 a042",
			"根因：tools/gen_cards.py:33 的 ELEMENT_MAP 把 '草' 映射成 'geo'（写死的历史遗留），不是逐卡手工错的")

	if nat_bad > 0:
		print("  · 国家错 %d 张（已逐条计入 P2）：%s" % [nat_bad, "、".join(nat_examples)])


# ══════════════ 检查 6：power vs effect.value 全量统计 ══════════════
func _scan_power_vs_value(cards: Array, effs: Dictionary) -> void:
	var total := 0
	var desc_ok := 0
	var desc_bad := 0
	var ambiguous := 0
	var bad_ids: Array = []
	var amb_examples: Array = []
	for c in cards:
		if not c.has("power"):
			continue
		var e0 := _primary_effect(c, effs)
		if e0.is_empty() or e0.get("value") == null:
			continue
		var pw := int(c.get("power", 0))
		var v := int(e0.get("value", 0))
		if pw == v:
			continue
		total += 1
		var nums := _numbers_in(str(c.get("desc", "")))
		if nums.has(v) and not nums.has(pw):
			desc_ok += 1
		elif nums.has(pw) and not nums.has(v):
			desc_bad += 1
			bad_ids.append(str(c.get("id", "")))
		else:
			ambiguous += 1
			if amb_examples.size() < 6:
				amb_examples.append("%s(power=%d,effect=%d)" % [
					str(c.get("id", "")), pw, v])
	print("")
	print("── power 字段 vs effect.value ──")
	print("  不一致 %d 张" % total)
	print("    ① desc 数字 = effect.value（卡面文字对，只是 power 字段错）：%d 张" % desc_ok)
	print("    ② desc 数字 = power（卡面文字与结算都不符，已列入 P0）：%d 张 %s" % [
		desc_bad, str(bad_ids)])
	print("    ③ desc 无数字或都对不上（需人工看，多为 also[] 的第二个数字）：%d 张 %s" % [
		ambiguous, "、".join(amb_examples)])
	print("  结论：运行时只结算 effects.json 的 value，power 仅用于 CardView 显示 →")
	print("       ①的 %d 张只是「卡面右边的数字」错（P2），②的 %d 张是「卡面文字」也错（P0）" % [
		desc_ok, desc_bad])


# ══════════════ 检查 7：数值强度 vs 同费同兵科中位数（P2）══════════════
## 强度权重：把「1 点血/攻」与「1 点特效价值」换算到同一把尺子上。
## 这些系数不是精确平衡值，只用来找**离群**（同费用同兵科里差 50% 以上）。
const STAT_W := {
	"damage": 1.0, "heal": 1.0, "shield": 0.9, "stat_mod": 1.5, "draw": 1.2,
	"ramp": 1.0, "summon": 1.5, "execute": 1.2, "chain": 1.2,
	"reduce_damage": 2.0, "drain": 1.5, "push_back": 0.8, "bounce": 0.8,
	"suppress": 2.0, "seal": 1.5, "siphon": 1.5, "mark": 1.0, "taunt": 2.0,
	"purge": 1.0, "mill": 1.0, "aura_drain": 1.0, "advocate": 1.5,
	"nightsoul": 1.0, "bulwark": 2.0, "smoke": 1.0, "reset_action": 1.5,
	"mirror": 1.0, "steal_buff": 1.5, "reflect": 1.5, "blood_pact": 1.5,
	"recall": 1.0, "intel_pick": 1.0, "tutor_type": 1.2, "tutor_high": 1.2,
	"akasha": 1.2, "resurrect": 2.0, "forbid_move": 1.0, "insight": 1.5,
	"swap_hand": 1.0, "add_card": 1.2, "deny_draw": 1.5, "no_counter": 1.5,
	"sacrifice": 0.5, "element_shift": 1.0,
}


func _unit_score(c: Dictionary, effs: Dictionary) -> float:
	var s: float = float(int(c.get("defense", 0))) + 2.0 * float(int(c.get("attack", 0)))
	var ab = c.get("abilities", [])
	if ab is Array:
		for k in ab:
			var e = effs.get(str(k), {})
			if not (e is Dictionary) or e.is_empty():
				continue
			var v: int = int(e.get("value", 0))
			var w: float = float(STAT_W.get(str(e.get("kind", "")), 0.0))
			s += w * float(v)
	return s


## 研发三阶「终极单位」(res_*_3b) 是 6 费精英大件：设计白值本来就高于同费同兵科中位
## （第二十二轮用户要求「终极兵器要有强度」、research_choice_test 断言攻击 ≥ 10），
## 而且只能经三阶研发链获得、不进牌组 → 不参与「同费同兵科横向比较」的强度 P2 判定。
## 其余检查（文案/数值一致、国家、机制）照常对它们跑。
func _is_research_ultimate(c: Dictionary) -> bool:
	var cid := str(c.get("id", ""))
	return cid.begins_with("res_") and cid.ends_with("_3b")


func _scan_strength(cards: Array, effs: Dictionary) -> void:
	# 按 (兵科, 费用) 分组，比同组中位数
	var groups: Dictionary = {}
	for c in cards:
		if str(c.get("type", "")) != "unit":
			continue
		var cls := str(c.get("unit_class", ""))
		if cls == "":
			cls = "none"
		var key := "%s|%d" % [cls, int(c.get("cost", 0))]
		if not groups.has(key):
			groups[key] = []
		(groups[key] as Array).append(c)

	var all_rows: Array = []
	for key in groups:
		var lst: Array = groups[key]
		if lst.size() < 5:
			continue          # 样本太小，中位数没意义
		var scores: Array = []
		for c in lst:
			if _is_research_ultimate(c):
				continue
			scores.append(_unit_score(c, effs))
		scores.sort()
		var med: float = float(scores[scores.size() / 2])
		if med <= 0.0:
			continue
		for c in lst:
			if _is_research_ultimate(c):
				continue
			var s := _unit_score(c, effs)
			var ratio := s / med
			all_rows.append({"c": c, "key": key, "score": s, "med": med,
				"ratio": ratio, "cls": str(c.get("unit_class", "")),
				"cost": int(c.get("cost", 0))})

	# 过强 / 过弱：偏离中位数 50% 以上
	for r in all_rows:
		var c: Dictionary = r.c
		var ratio: float = r.ratio
		if ratio >= 1.30:
			_add(_p2, "P2", str(c.get("id", "")), str(c.get("name", "")),
				"%s %d 费：hp%d/atk%d 特效%s，强度分 %.0f（同组中位 %.0f，%.2f 倍）" % [
					"岩" if false else (r.cls if r.cls != "" else "无兵科"), int(r.cost),
					int(c.get("defense", 0)), int(c.get("attack", 0)),
					str(c.get("abilities", [])), r.score, r.med, ratio],
				"明显过强：同费用同兵科里强度高出 %.0f%%" % ((ratio - 1.0) * 100.0),
				"降 1 点攻击力或砍掉一条特效，把强度分拉回 %.0f 附近" % r.med,
				"同费同兵科 %d 张的中位数 = %.0f" % [
					(groups[str(r.key)] as Array).size(), r.med])
		elif ratio <= 0.75:
			_add(_p2, "P2", str(c.get("id", "")), str(c.get("name", "")),
				"%s %d 费：hp%d/atk%d 特效%s，强度分 %.0f（同组中位 %.0f，%.2f 倍）" % [
					r.cls if r.cls != "" else "无兵科", int(r.cost),
					int(c.get("defense", 0)), int(c.get("attack", 0)),
					str(c.get("abilities", [])), r.score, r.med, ratio],
				"明显过弱：同费用同兵科里强度只有 %.0f%%，玩家没有理由选它" % (ratio * 100.0),
				"加 1 点血/攻，或补一条特效把强度分拉回 %.0f 附近" % r.med,
				"同费同兵科 %d 张的中位数 = %.0f" % [
					(groups[str(r.key)] as Array).size(), r.med])

	print("")
	print("── 数值强度（同费用同兵科中位数对比）──")
	print("  参与比较的分组：%d 个（每组 ≥5 张），共 %d 张单位卡" % [
		_count_big_groups(groups), all_rows.size()])


func _count_big_groups(groups: Dictionary) -> int:
	var n := 0
	for k in groups:
		if (groups[k] as Array).size() >= 5:
			n += 1
	return n


# ══════════════ MD 输出 ══════════════
func _write_md(total_cards: int) -> void:
	var f := FileAccess.open(_md_path, FileAccess.WRITE)
	if f == null:
		printerr("[MD] 打不开 %s" % _md_path)
		return
	f.store_line("# lore_check 自动核验结果")
	f.store_line("")
	f.store_line("由 `tools/lore_check.gd` 生成。核验 %d / %d 张。" % [_checked, total_cards])
	f.store_line("")
	f.store_line("| 级别 | 条数 |")
	f.store_line("| --- | --- |")
	f.store_line("| P0 | %d |" % _p0.size())
	f.store_line("| P1 | %d |" % _p1.size())
	f.store_line("| P2 | %d |" % _p2.size())
	f.store_line("")
	for pair in [["P0", _p0], ["P1", _p1], ["P2", _p2]]:
		f.store_line("## %s" % pair[0])
		f.store_line("")
		if (pair[1] as Array).is_empty():
			f.store_line("（无）")
			f.store_line("")
			continue
		f.store_line("| id | 卡名 | 现状 | 问题 | 建议 | 依据 |")
		f.store_line("| --- | --- | --- | --- | --- | --- |")
		for r in pair[1]:
			f.store_line("| %s | %s | %s | %s | %s | %s |" % [
				r.id, r.name, _md_esc(r.now), _md_esc(r.prob),
				_md_esc(r.fix), _md_esc(r.basis)])
		f.store_line("")
	f.close()


func _md_esc(s: String) -> String:
	return s.replace("|", "\\|").replace("\n", " ")
