# 任务卡：docs/implementation-tasks.md 第 3 节（要写什么 / 用什么手段 / 怎么验收）
class_name Card
extends RefCounted
## 【你的任务】把一条 JSON 变成 Card 对象
##
## 卡牌 = 四种互相独立的属性：
##   element      元素（决定打谁触发什么反应）
##   unit_class   兵种（M2：步兵/坦克/炮兵/战斗机/轰炸机；M1 不用）
##   keywords     词条（M2：blitz/guard…；M1 不用）
##   abilities    可释放技能（M2；M1 不用）
## 外加卡牌自身属性：type（unit/order）、cost、attack/defense（单位）、power（指令效果值）

## 同一套牌组里每张卡的默认上限（张数）。老规则是「所有卡统一 4 张」，
## 现在改成每张卡各自的上限：cards.json 里写 "limit": N 就按 N 算，不写按这个默认值。
const DEFAULT_LIMIT := 4

var id: String = ""
var display_name: String = ""
var type: String = "order"        # unit / order（M1 的卡都是 order，M2 才有 unit）
var cost: int = 1
var operation_cost: int = 1      # M2：移动/攻击的额外花费
var element: String = Element.NONE
var unit_class: String = ""      # M2
var keywords: Array[String] = [] # M2
var abilities: Array[String] = []# M2
var attack: int = 0              # M2（单位）
var defense: int = 0             # M2（单位）
var kind: String = "damage"      # M1：damage / shield / heal
var power: int = 0
var aura_amount: float = 1.0     # 本次攻击的附着量（1U 普通 / 2U 强附着）
var target: String = "enemy"     # enemy / self
# 指令卡的效果 id：指向 effects.json 里的一条特效（新卡池统一走特效引擎）。
# 老卡只写 kind/power，effect 为空时仍走 play_card 里的老分支。
var effect: String = ""
## 场地牌（type == "field"）专属：持续几回合，己方回合开始 tick-1，到 0 自动清除。
var duration: int = 0
# 卡面规则说明（KARDS 语言风格，cards.json 的 desc 字段）。界面直接显示这一行。
var desc: String = ""
## 【抉择】打出这张卡后不立刻生效，而是让玩家从若干选项里选一个。
## 每项 {"label": String, "desc": String, "add_card": String} 或 {"label","desc","effect": String}。
## 目前只支持这两种选项 —— 三阶研发链需要的正好就是它们（前两阶加牌、终极给兵器卡），
## 所以不做通用的「选项 = 任意任意效果」，避免这一层变成第二个特效引擎。
## 空数组 = 普通卡，走原来的一次性结算路径。
var choice: Array = []
# 同一套牌组里这张卡最多能带几张。缺省 4（= 老规则 MAX_SAME_CARD）；
# 想限制某张（例如 key 卡只许 1 张）就在 cards.json 里给它写 "limit": 1。
var limit: int = DEFAULT_LIMIT
## 稀有度（KARDS 规则）：standard 4 张 / limited 3 张 / special 2 张 / elite 1 张。
## 卡表里写的是英文 id，界面用 UiText 的 rarity_* 渲染成中文。
var rarity: String = "standard"
## 所属国（KARDS 式国家限制）：mondstadt/liyue/inazuma/sumeru/fontaine/natlan/snezhnaya。
## 组卡时主国不限张数、盟国最多 12 张；总部必须是主国专属总部。
var nation: String = "mondstadt"


static func from_dict(d: Dictionary) -> Card:
	var c := Card.new()
	c.id = str(d.get("id",""))
	c.display_name = str(d.get("name",""))
	if DataLoader.language == "en":
		var ne := str(d.get("name_en", ""))
		if ne != "":
			c.display_name = ne
	c.cost = int(d.get("cost",1))
	c.element = str(d.get("element",Element.NONE))
	c.kind = str(d.get("kind","damage"))
	c.power = int(d.get("power",0))
	
	c.type = str(d.get("type", "order"))
	c.operation_cost = int(d.get("operation_cost", 1))
	c.unit_class = str(d.get("unit_class", ""))
	c.attack = int(d.get("attack", 0))
	c.defense = int(d.get("defense", 0))
	c.aura_amount = float(d.get("aura_amount", 1.0))
	c.limit = int(d.get("limit", DEFAULT_LIMIT))
	c.rarity = str(d.get("rarity", "standard"))
	c.nation = str(d.get("nation", "mondstadt"))
	c.effect = str(d.get("effect", ""))
	c.duration = int(d.get("duration", 0))
	c.desc = str(d.get("desc", ""))
	if DataLoader.language == "en":
		var de := str(d.get("desc_en", ""))
		if de != "":
			c.desc = de
	c.choice = (d.get("choice", []) as Array).duplicate(true)
	if DataLoader.language == "en":
		for i in range(c.choice.size()):
			var ch = c.choice[i]
			if typeof(ch) == TYPE_DICTIONARY:
				if str(ch.get("label_en", "")) != "":
					ch["label"] = ch["label_en"]
				if str(ch.get("desc_en", "")) != "":
					ch["desc"] = ch["desc_en"]
	var default_target := "enemy" if c.kind == "damage" else "self"
	c.target = str(d.get("target", default_target))
	for x in d.get("keywords",[]):
		c.keywords.append(str(x))
	for x in d.get("abilities",[]):
		c.abilities.append(str(x))
	return c


func describe() -> String:
	return "%s(%s | %dK | %s %d)" % [
		display_name,
		Element.display_name(element),
		cost,
		kind,
		power
	]
