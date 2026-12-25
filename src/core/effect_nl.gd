class_name EffectNL
extends RefCounted
## 【第三十二轮】规范自然语言 → effects.json 特效条目 的编译器。
##
## 用途：在「卡牌制作」界面（tools/unit_maker.gd）里，用一句（或几行）规范中文
## 直接描述一个技能效果，由本模块解析成 effects.json 需要的三维结构
## （trigger 触发时机 × scope 作用域 × kind 效果种类 + 数值/元素…），再由界面
## 自动写进特效表并把特效 id 挂到当前卡牌的 abilities 上。
##
## 语法（完整说明见 docs/自然语言特效规范.md；这里是给改代码的人看的速查）：
##
##     [触发时机：] 效果句 [；效果句 …]
##
##   · 每行一条；行内可用「；」分成多条（共用这一行的触发时机）。
##   · 触发时机省略 = passive（常驻）。写 `部署：` / `回合开始：` / `攻击后：` /
##     `阵亡时：` / `受伤时：` / `进入前线时：` / `回合结束：` / `敌方打出指令卡时：` /
##     `主动（2 点）：` / `反制：`。
##   · 效果句 = [目标] + 动作。目标省略 = 按 kind 的默认目标：
##       伤害/压制/封印/消灭/击退/禁止移动/净化 → enemy_unit
##       治疗/护盾/攻防/抽牌/指挥点/减伤/守域     → self
##       对手少抽、牌库顶弃牌                    → all_enemy
##   · 目标写法：自身 / 1 个敌方单位 / 所有敌方单位 / 敌方总部 / 己方总部 /
##     1 个友军单位 / 全体友军 / 相邻友军 / 其他友军(=全体友军+skip_self)。
##
## 例：
##     "部署：对 1 个敌方单位造成 2 点火元素伤害"
##     "被动：全体友军攻击力 +1"
##     "回合开始：抽 1 张牌；获得 1 点指挥点"
##     "主动（2 点）：恢复 1 个友军单位 3 点生命"
##     "攻击后：对敌方总部造成 2 点伤害"
##
## 两个方向：
##     EffectNL.parse(text) → {"ok", "effects": [spec…], "errors": [String…]}
##     EffectNL.render(spec) / render_en(spec) → 规范中文句 / 英文句（就是 desc / desc_en）
##     EffectNL.build_entry(card_id, index, spec, …) → 可直接写的 effects.json 条目
##
## 本模块**不做 I/O**（不读写文件、不碰 UI），所以既能被界面用，也能被测试直接调。
## 新的句式加在 `_one()` 的 match 分支 + 对应 `_match_xxx()`，加一种 kind 时记得
## 同时补 render / render_en 的 match 分支（否则 desc 会输出空串）。

## 元素词 → 元素 id（数字伤害的元素）
const ELEMENT_WORDS := {
	"火焰": "fire", "火": "fire",
	"水": "water",
	"雷电": "lightning", "雷": "lightning", "闪电": "lightning",
	"寒冰": "ice", "冰": "ice",
	"风": "wind",
	"岩": "geo",
	"草": "dendro",
}

const ELEMENT_CN := {
	"fire": "火", "water": "水", "lightning": "雷", "ice": "冰",
	"wind": "风", "geo": "岩", "dendro": "草",
}

const ELEMENT_EN := {
	"fire": "Fire", "water": "Water", "lightning": "Lightning", "ice": "Ice",
	"wind": "Wind", "geo": "Geo", "dendro": "Dendro",
}

## [写法, scope, skip_self]
const SCOPE_ALIASES := [
	# —— 全体敌方 / 单个敌方
	["所有敌方单位", "all_enemy", false],
	["全体敌方单位", "all_enemy", false],
	["全部敌方单位", "all_enemy", false],
	["所有敌人", "all_enemy", false],
	["全体敌人", "all_enemy", false],
	["敌方全体单位", "all_enemy", false],
	["敌方全体", "all_enemy", false],
	["所有敌军", "all_enemy", false],
	["1个敌方单位", "enemy_unit", false],
	["一个敌方单位", "enemy_unit", false],
	["单个敌方单位", "enemy_unit", false],
	["任一敌方单位", "enemy_unit", false],
	["任意敌方单位", "enemy_unit", false],
	["敌方单位", "enemy_unit", false],
	["1个敌人", "enemy_unit", false],
	["一个敌人", "enemy_unit", false],
	["单个敌人", "enemy_unit", false],
	["敌人", "enemy_unit", false],
	# —— 总部
	["敌方总部", "enemy_hq", false],
	["敌人总部", "enemy_hq", false],
	["对方总部", "enemy_hq", false],
	["敌方大本营", "enemy_hq", false],
	["己方总部", "friendly_hq", false],
	["我方总部", "friendly_hq", false],
	["友方总部", "friendly_hq", false],
	["自己的总部", "friendly_hq", false],
	["己方大本营", "friendly_hq", false],
	# —— 友军单体
	["1个友军单位", "friendly_unit", false],
	["一个友军单位", "friendly_unit", false],
	["单个友军单位", "friendly_unit", false],
	["友军单位", "friendly_unit", false],
	["1个友方单位", "friendly_unit", false],
	["一个友方单位", "friendly_unit", false],
	["友方单位", "friendly_unit", false],
	["1个友方", "friendly_unit", false],
	["一个友方", "friendly_unit", false],
	["1个友军", "friendly_unit", false],
	["一个友军", "friendly_unit", false],
	["友军", "friendly_unit", false],
	["友方", "friendly_unit", false],
	["1个己方单位", "friendly_unit", false],
	["一个己方单位", "friendly_unit", false],
	["己方单位", "friendly_unit", false],
	["1个我方单位", "friendly_unit", false],
	["一个我方单位", "friendly_unit", false],
	["我方单位", "friendly_unit", false],
	# —— 友军全体
	["所有友军单位", "all_friendly", false],
	["全体友军单位", "all_friendly", false],
	["全体友军", "all_friendly", false],
	["所有友军", "all_friendly", false],
	["所有友方单位", "all_friendly", false],
	["全体友方单位", "all_friendly", false],
	["全体友方", "all_friendly", false],
	["我方全体单位", "all_friendly", false],
	["所有我方单位", "all_friendly", false],
	["我方全体", "all_friendly", false],
	["己方全体单位", "all_friendly", false],
	["己方全体", "all_friendly", false],
	["所有己方单位", "all_friendly", false],
	# —— 其他友军（全体友军 + 跳过自己）——给「攻击后：其他友军重新蓄势」这类用
	["其他友军单位", "all_friendly", true],
	["其他友军", "all_friendly", true],
	["其余友军", "all_friendly", true],
	["其他友方单位", "all_friendly", true],
	["其他友方", "all_friendly", true],
	# —— 相邻友军
	["相邻友军单位", "adjacent_friendly", false],
	["相邻友军", "adjacent_friendly", false],
	["相邻友方单位", "adjacent_friendly", false],
	["相邻单位", "adjacent_friendly", false],
	# —— 自身
	["自身", "self", false],
	["自己", "self", false],
	["该单位", "self", false],
	["本单位", "self", false],
	["这个单位", "self", false],
	["此单位", "self", false],
]

## 各 kind 省略目标时的默认作用域（见 `_one` 各分支）。
## 触发时机写法 → {"trigger": id, "cost": int}（cost 仅 active 用）
static func trigger_of(head: String) -> Dictionary:
	var h := head.strip_edges().replace(" ", "").replace("　", "")
	if h == "":
		return {}
	# 主动（N 点） / 主动 N 费 / 主动
	if h.begins_with("主动"):
		var rest := h.substr(2).strip_edges()
		if rest == "":
			return {"trigger": "active", "cost": -1}
		rest = rest.replace("（", "(").replace("）", ")")
		if rest.begins_with("(") and rest.ends_with(")"):
			rest = rest.substr(1, rest.length() - 2)
		rest = rest.replace("点", "").replace("费", "").strip_edges()
		var c := to_int(rest)
		if c < 0:
			return {}
		return {"trigger": "active", "cost": c}
	var direct := {
		"被动": "passive", "常驻": "passive", "常态": "passive", "被动效果": "passive",
		"部署": "on_deploy", "部署时": "on_deploy",
		"进入前线": "on_enter_front", "进入前线时": "on_enter_front",
		"移动进前线": "on_enter_front", "移动进前线时": "on_enter_front",
		"攻击时": "on_attack", "攻击后": "on_attack", "攻击时触发": "on_attack",
		"受伤时": "on_damaged", "受到伤害时": "on_damaged", "受击时": "on_damaged",
		"阵亡时": "on_destroyed", "死亡时": "on_destroyed", "退场时": "on_destroyed",
		"回合开始": "turn_start", "回合开始时": "turn_start",
		"回合结束": "turn_end", "回合结束时": "turn_end",
		"敌方打出指令卡时": "on_enemy_order", "敌方使用指令卡时": "on_enemy_order",
		"敌方打出指令时": "on_enemy_order",
		"反制": "counter", "反制时": "counter",
	}
	if direct.has(h):
		return {"trigger": str(direct[h]), "cost": -1}
	return {}


## 数字可能是阿拉伯数字，也可能写成中文数字（一~九十九，够用了）。
static func to_int(s: String) -> int:
	var t := s.strip_edges()
	if t == "":
		return -1
	if t.is_valid_int():
		return int(t)
	var digits := {"零": 0, "一": 1, "二": 2, "两": 2, "三": 3, "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9}
	if t == "十":
		return 10
	var ten := t.find("十")
	if ten >= 0:
		var hi := 1
		if ten > 0:
			hi = int(digits.get(t.substr(0, ten), -999))
		var lo := 0
		if ten + 1 < t.length():
			lo = int(digits.get(t.substr(ten + 1, 1), -999))
		if hi < 0 or lo < 0:
			return -1
		return hi * 10 + lo
	if t.length() == 1 and digits.has(t):
		return int(digits[t])
	return -1


## 把一句规范中文解析成 spec 列表。
## 返回 {"ok": bool, "effects": Array[Dictionary], "errors": Array[String]}
## spec = {trigger, scope, kind, value?, stat?, value_defense?, element?, cost?,
##         once_per_turn?, skip_self?}
static func parse(text: String, default_trigger: String = "passive") -> Dictionary:
	var res := {"ok": false, "effects": [], "errors": []}
	var lines := text.split("\n")
	for i in lines.size():
		var raw := str(lines[i]).strip_edges()
		if raw == "" or raw.begins_with("#") or raw.begins_with("//"):
			continue
		var ln := _norm(raw)
		var trig := default_trigger
		var cost := -1
		var body := ln
		var cpos := ln.find(":")
		if cpos >= 0:
			var head := ln.substr(0, cpos)
			var tr := trigger_of(head)
			if tr.is_empty():
				res["errors"].append("第 %d 行：看不懂的触发时机「%s」（可写：部署 / 被动 / 回合开始 / 攻击后 / 阵亡时 / 主动（N 点）…）" % [i + 1, head])
				continue
			trig = str(tr["trigger"])
			cost = int(tr.get("cost", -1))
			body = ln.substr(cpos + 1)
		var clauses := body.split(";")
		var any := false
		for cl in clauses:
			var c := str(cl).strip_edges()
			if c == "":
				continue
			any = true
			var one := _one(c, trig, cost)
			if one.has("error"):
				res["errors"].append("第 %d 行：「%s」——%s" % [i + 1, c, str(one["error"])])
			else:
				res["effects"].append(one["spec"])
		if not any and trig == default_trigger:
			res["errors"].append("第 %d 行：没有效果内容" % (i + 1))
	if res["errors"].is_empty() and res["effects"].is_empty():
		res["errors"].append("没有可解析的效果（每行一条；写法见 docs/自然语言特效规范.md）")
	if res["errors"].is_empty():
		res["ok"] = true
	return res


# ================================================================ 单个效果句

## 一句效果 → {"spec": {...}} 或 {"error": "…"}
static func _one(b: String, trig: String, cost: int) -> Dictionary:
	var s := _match_damage(b)
	if s.is_empty():
		s = _match_heal(b)
	if s.is_empty():
		s = _match_shield(b)
	if s.is_empty():
		s = _match_stat_mod(b)
	if s.is_empty():
		s = _match_draw(b)
	if s.is_empty():
		s = _match_deny_draw(b)
	if s.is_empty():
		s = _match_reduce_damage(b)
	if s.is_empty():
		s = _match_suppress(b)
	if s.is_empty():
		s = _match_seal(b)
	if s.is_empty():
		s = _match_execute(b)
	if s.is_empty():
		s = _match_mill(b)
	if s.is_empty():
		s = _match_ramp(b)
	if s.is_empty():
		s = _match_bounce(b)
	if s.is_empty():
		s = _match_forbid_move(b)
	if s.is_empty():
		s = _match_purge(b)
	if s.is_empty():
		s = _match_taunt(b)
	if s.is_empty():
		s = _match_element_shift(b)
	if s.is_empty():
		return {"error": "无法识别的效果句式（支持：伤害 / 治疗 / 护盾 / 攻防 / 抽牌 / 少抽 / 减伤 / 压制 / 封印 / 消灭 / 弃牌 / 指挥点 / 击退 / 禁移 / 净化 / 守域 / 元素染色）"}
	if s.has("error"):
		return s
	# 触发时机 / 主动费用
	s["trigger"] = trig
	if trig == "active":
		if cost < 0:
			return {"error": "主动技能要写费用，例如「主动（2 点）：…」"}
		s["cost"] = cost
		s["once_per_turn"] = true
	return {"spec": s}


## 组装：scope 解析失败时把错误原样带出来。
static func _spec(kind: String, tgt: String, dflt_scope: String, extra: Dictionary) -> Dictionary:
	var sr := scope_of(tgt, dflt_scope)
	if not bool(sr.get("ok", false)):
		return {"error": str(sr.get("error", "看不懂目标"))}
	var s := {"kind": kind, "scope": str(sr["scope"])}
	if bool(sr.get("skip_self", false)):
		s["skip_self"] = true
	for k in extra:
		s[k] = extra[k]
	return s


# ---------------------------------------------------------------- 伤害 / 治疗 / 护盾

static func _match_damage(b: String) -> Dictionary:
	var m := _re("^(?:对|向)?(?<tgt>.*?)?(?:造成|受到|承受)(?<v>\\d+)点(?<el>火焰|寒冰|雷电|闪电|火|水|雷|冰|风|岩|草)?(?:元素)?伤害$", b)
	if m.is_empty():
		return {}
	var v := int(m.get("v", "0"))
	if v < 0 or v > 99:
		return {"error": "伤害点数要在 0~99"}
	var extra := {"value": v}
	var el := str(ELEMENT_WORDS.get(str(m.get("el", "")), ""))
	if el != "":
		extra["element"] = el
	return _spec("damage", str(m.get("tgt", "")), "enemy_unit", extra)


static func _match_heal(b: String) -> Dictionary:
	var m := _re("^(?:为|给|对|使|让)?(?<tgt>.*?)?(?:恢复|回复|治疗)(?<v>\\d+)点(?:生命值|生命|血量|HP)$", b)
	if not m.is_empty():
		return _spec("heal", str(m.get("tgt", "")), "self", {"value": int(m.get("v", "0"))})
	# 「恢复 1 个友军单位 3 点生命」：动词在目标前面
	m = _re("^(?:恢复|回复|治疗)(?<tgt>.+?)(?<v>\\d+)点(?:生命值|生命|血量|HP)$", b)
	if not m.is_empty():
		return _spec("heal", str(m.get("tgt", "")), "self", {"value": int(m.get("v", "0"))})
	return {}


static func _match_shield(b: String) -> Dictionary:
	# ① 「获得 N 点护盾」/「全体友军获得 N 点护盾」
	var m := _re("^(?<tgt>.*?)获得(?<v>\\d+)点(?:护盾|盾)$", b)
	if not m.is_empty():
		return _spec("shield", str(m.get("tgt", "")), "self", {"value": int(m.get("v", "0"))})
	# ② 「获得 N 点护盾」的「获得」被省掉：「给 1 个友军单位 N 点护盾」
	m = _re("^(?:为|给|对|使|让)?(?<tgt>.*?)(?<v>\\d+)点(?:护盾|盾)$", b)
	if not m.is_empty():
		return _spec("shield", str(m.get("tgt", "")), "self", {"value": int(m.get("v", "0"))})
	return {}


# ---------------------------------------------------------------- 攻防

static func _match_stat_mod(b: String) -> Dictionary:
	# 攻击力和防御力一起 +N（写成一个 stat_mod：value=攻击，value_defense=防御）
	var m := _re("^(?<tgt>.*?)(?:的)?(?:攻击力|攻击)(?:和|与|及|、)(?:防御力|防御)(?<sgn>[+\\-])(?<v>\\d+)$", b)
	if not m.is_empty():
		var n := int(m.get("v", "0")) * (-1 if str(m.get("sgn", "+")) == "-" else 1)
		return _spec("stat_mod", str(m.get("tgt", "")), "self", {"stat": "attack", "value": n, "value_defense": n})
	# 「攻击力 +N、防御力 +M」：两个数值可以不同
	m = _re("^(?<tgt>.*?)(?:的)?(?:攻击力|攻击)(?<s1>[+\\-])(?<v1>\\d+)(?:、|,|和|与|及)(?:防御力|防御)(?<s2>[+\\-])(?<v2>\\d+)$", b)
	if not m.is_empty():
		var a1 := int(m.get("v1", "0")) * (-1 if str(m.get("s1", "+")) == "-" else 1)
		var a2 := int(m.get("v2", "0")) * (-1 if str(m.get("s2", "+")) == "-" else 1)
		return _spec("stat_mod", str(m.get("tgt", "")), "self", {"stat": "attack", "value": a1, "value_defense": a2})
	m = _re("^(?<tgt>.*?)(?:的)?(?:攻击力|攻击)(?<sgn>[+\\-])(?<v>\\d+)$", b)
	if not m.is_empty():
		var n2 := int(m.get("v", "0")) * (-1 if str(m.get("sgn", "+")) == "-" else 1)
		return _spec("stat_mod", str(m.get("tgt", "")), "self", {"stat": "attack", "value": n2})
	m = _re("^(?<tgt>.*?)(?:的)?(?:防御力|防御)(?<sgn>[+\\-])(?<v>\\d+)$", b)
	if not m.is_empty():
		var n3 := int(m.get("v", "0")) * (-1 if str(m.get("sgn", "+")) == "-" else 1)
		return _spec("stat_mod", str(m.get("tgt", "")), "self", {"stat": "defense", "value": n3})
	return {}


# ---------------------------------------------------------------- 抽牌 / 少抽 / 减伤

static func _match_draw(b: String) -> Dictionary:
	var m := _re("^(?:抽|摸)(?<v>\\d+)张(?:牌|卡牌|卡)$", b)
	if m.is_empty():
		return {}
	return {"kind": "draw", "scope": "self", "value": int(m.get("v", "0"))}


static func _match_deny_draw(b: String) -> Dictionary:
	var m := _re("^(?:使|让)?(?:对手|敌方)下回合少抽(?<v>\\d+)张(?:牌|卡)$", b)
	if m.is_empty():
		return {}
	return {"kind": "deny_draw", "scope": "all_enemy", "value": int(m.get("v", "0"))}


static func _match_reduce_damage(b: String) -> Dictionary:
	var m := _re("^(?<tgt>.*?)?受到(?:的)?伤害(?:减少|减)(?<v>\\d+)$", b)
	if m.is_empty():
		return {}
	return _spec("reduce_damage", str(m.get("tgt", "")), "self", {"value": int(m.get("v", "0"))})


# ---------------------------------------------------------------- 压制 / 封印 / 消灭 / 弃牌 / 指挥点

static func _match_suppress(b: String) -> Dictionary:
	var m := _re("^(?:压制)(?<tgt>.+)$", b)
	if m.is_empty():
		return {}
	return _spec("suppress", str(m.get("tgt", "")), "enemy_unit", {"value": 1})


static func _match_seal(b: String) -> Dictionary:
	var m := _re("^(?:封印|封禁)(?<tgt>.+?)(?<v>\\d+)(?:回合|轮)$", b)
	if m.is_empty():
		return {}
	return _spec("seal", str(m.get("tgt", "")), "enemy_unit", {"value": int(m.get("v", "0"))})


static func _match_execute(b: String) -> Dictionary:
	var m := _re("^(?:消灭|清除|摧毁)(?:1个|一个)?攻击力?(?:不高于|不超过|不大于|<=|≤)(?<v>\\d+)的?(?:敌方单位|敌人)$", b)
	if m.is_empty():
		return {}
	return {"kind": "execute", "scope": "enemy_unit", "value": int(m.get("v", "0"))}


static func _match_mill(b: String) -> Dictionary:
	var m := _re("^(?:(?:对手|敌方)(?:弃|丢弃|弃掉))?(?<v>\\d+)张牌库顶的牌$", b)
	if m.is_empty():
		return {}
	return {"kind": "mill", "scope": "all_enemy", "value": int(m.get("v", "0"))}


static func _match_ramp(b: String) -> Dictionary:
	var m := _re("^(?:获得|得到)(?<v>\\d+)点指挥点$", b)
	if m.is_empty():
		return {}
	return {"kind": "ramp", "scope": "self", "value": int(m.get("v", "0"))}


# ---------------------------------------------------------------- 击退 / 禁移 / 净化 / 守域 / 元素染色

static func _match_bounce(b: String) -> Dictionary:
	var m := _re("^(?:将)?(?<tgt>1个敌方单位|一个敌方单位|敌方单位|所有敌方单位|敌方全体)退回(?:其|它的)?(?:支援阵线|支援线)$", b)
	if m.is_empty():
		return {}
	return _spec("bounce", str(m.get("tgt", "")), "enemy_unit", {"value": 1})


static func _match_forbid_move(b: String) -> Dictionary:
	var m := _re("^(?:使|让)?(?<tgt>1个敌方单位|一个敌方单位|敌方单位|所有敌方单位|敌方全体)本回合不能移动$", b)
	if m.is_empty():
		return {}
	return _spec("forbid_move", str(m.get("tgt", "")), "enemy_unit", {"value": 1})


static func _match_purge(b: String) -> Dictionary:
	var m := _re("^(?:移除|驱散|净化)(?<tgt>.+?)的?(?:全部)?(?:增益(?:与元素附着|和元素附着|与附着|和附着)?|元素附着)$", b)
	if m.is_empty():
		return {}
	return _spec("purge", str(m.get("tgt", "")), "enemy_unit", {"value": 1})


static func _match_taunt(b: String) -> Dictionary:
	# 注意：这个正则没有命名组 → 不能用 _re()（_re 用「结果字典为空」判断没命中，
	# 没有命名组会连命中都返回 {}）；直接 search。
	if _rx("^(?:获得|具有|拥有)?守域$").search(b) == null:
		return {}
	return {"kind": "taunt", "scope": "self", "value": 1}


static func _match_element_shift(b: String) -> Dictionary:
	var m := _re("^(?:将)?(?<tgt>.+?)的?(?:攻击)?元素改为(?<el>火焰|寒冰|雷电|闪电|火|水|雷|冰|风|岩|草)元素$", b)
	if m.is_empty():
		return {}
	var el := str(ELEMENT_WORDS.get(str(m.get("el", "")), ""))
	if el == "":
		return {"error": "元素染色要写元素（火/水/雷/冰/风/岩/草）"}
	return _spec("element_shift", str(m.get("tgt", "")), "friendly_unit", {"value": 1, "element": el})


# ================================================================ 输出（desc / desc_en / 条目）

const KIND_CN := {
	"damage": "伤害", "heal": "治疗", "shield": "护盾", "stat_mod": "属性",
	"draw": "抽牌", "deny_draw": "断抽", "reduce_damage": "减伤", "suppress": "压制",
	"seal": "封印", "execute": "消灭", "mill": "弃牌", "ramp": "指挥点",
	"bounce": "击退", "forbid_move": "禁移", "purge": "净化", "taunt": "守域",
	"element_shift": "染色",
}

const TRIGGER_CN := {
	"on_deploy": "部署", "on_enter_front": "进入前线", "on_attack": "攻击",
	"on_damaged": "受击", "on_destroyed": "阵亡", "turn_start": "回合开始",
	"turn_end": "回合结束", "on_enemy_order": "敌方指令", "active": "主动",
	"counter": "反制", "passive": "被动",
}

const TRIGGER_EN := {
	"on_deploy": "Deploy: ", "on_enter_front": "When this unit enters the front line: ",
	"on_attack": "After attacking: ", "on_damaged": "When damaged: ",
	"on_destroyed": "On death: ", "turn_start": "At turn start: ",
	"turn_end": "At turn end: ", "on_enemy_order": "When the enemy plays an Order card: ",
	"active": "Active (%d Cost): ", "counter": "Counter: ", "passive": "",
}

const SCOPE_CN := {
	"self": "自身", "enemy_unit": "1 个敌方单位", "all_enemy": "所有敌方单位",
	"enemy_hq": "敌方总部", "friendly_hq": "己方总部",
	"friendly_unit": "1 个友军单位", "all_friendly": "全体友军",
	"adjacent_friendly": "相邻友军",
}

const SCOPE_EN := {
	"self": "this unit", "enemy_unit": "1 enemy unit", "all_enemy": "all enemy units",
	"enemy_hq": "the enemy HQ", "friendly_hq": "your HQ",
	"friendly_unit": "1 allied unit", "all_friendly": "all allied units",
	"adjacent_friendly": "adjacent allied units",
}


## 去掉「使 / 让」之类引导词（渲染「使 1 个友军单位…」时用不到；解析时由 scope_of 处理）。
static func _scope_cn(scope: String) -> String:
	return str(SCOPE_CN.get(scope, scope))


static func _scope_en(scope: String) -> String:
	return str(SCOPE_EN.get(scope, scope))


## 规范中文句（= 新特效的 desc）。与 parse 尽量成对：parse(render(spec)) 仍是同一 spec。
static func render(e: Dictionary) -> String:
	var trig := str(e.get("trigger", "passive"))
	var kind := str(e.get("kind", ""))
	var scope := str(e.get("scope", "self"))
	var v := int(e.get("value", 0))
	var el_cn := str(ELEMENT_CN.get(str(e.get("element", "")), ""))
	var sc := _scope_cn(scope)
	if bool(e.get("skip_self", false)):
		sc = "其他友军"
	var body := ""
	match kind:
		"damage":
			body = "对%s造成 %d 点%s伤害" % [sc, v, el_cn]
		"heal":
			body = ("恢复 %d 点生命" % v) if scope == "self" else ("为%s恢复 %d 点生命" % [sc, v])
		"shield":
			body = ("获得 %d 点护盾" % v) if scope == "self" else ("使%s获得 %d 点护盾" % [sc, v])
		"stat_mod":
			var stat := str(e.get("stat", "attack"))
			var sname := "攻击力" if stat == "attack" else "防御力"
			var core := ""
			if e.has("value_defense") and stat == "attack":
				var vd := int(e.get("value_defense", v))
				if vd == v:
					core = "攻击力和防御力 %+d" % v
				else:
					core = "攻击力 %+d、防御力 %+d" % [v, vd]
			else:
				core = "%s %+d" % [sname, v]
			body = core if scope == "self" else ("使%s%s" % [sc, core])
		"draw":
			body = "抽 %d 张牌" % v
		"deny_draw":
			body = "对手下回合少抽 %d 张牌" % v
		"reduce_damage":
			body = ("受到的伤害减 %d" % v) if scope == "self" else ("使%s受到的伤害减 %d" % [sc, v])
		"suppress":
			body = "压制 %s" % sc
		"seal":
			body = "封印 %s %d 回合" % [sc, v]
		"execute":
			body = "消灭 1 个攻击力不高于 %d 的敌方单位" % v
		"mill":
			body = "对手弃 %d 张牌库顶的牌" % v
		"ramp":
			body = "获得 %d 点指挥点" % v
		"bounce":
			body = "将 %s 退回支援阵线" % sc
		"forbid_move":
			body = "使 %s 本回合不能移动" % sc
		"purge":
			body = "移除 %s 的全部增益与元素附着" % sc
		"taunt":
			body = "获得守域"
		"element_shift":
			body = "将 %s 的攻击元素改为%s元素" % [sc, el_cn]
		_:
			body = ""
	var pre := ""
	match trig:
		"on_deploy": pre = "部署："
		"on_enter_front": pre = "进入前线时："
		"on_attack": pre = "攻击后："
		"on_damaged": pre = "受到伤害时："
		"on_destroyed": pre = "阵亡时："
		"turn_start": pre = "回合开始："
		"turn_end": pre = "回合结束："
		"on_enemy_order": pre = "敌方打出指令卡时："
		"active": pre = "主动（%d 点）：" % int(e.get("cost", 0))
		"counter": pre = "反制："
		_: pre = ""
	var tail := "每回合一次。" if trig == "active" else ""
	return pre + body + "。" + tail


## English sentence (desc_en). 自动生成的英文也走同一套词表，不追求文采，只求能读懂 + i18n 检查过。
static func render_en(e: Dictionary) -> String:
	var trig := str(e.get("trigger", "passive"))
	var kind := str(e.get("kind", ""))
	var scope := str(e.get("scope", "self"))
	var v := int(e.get("value", 0))
	var el := str(ELEMENT_EN.get(str(e.get("element", "")), ""))
	var sc := _scope_en(scope)
	var body := ""
	match kind:
		"damage":
			body = ("Deal %d %sdamage to %s" % [v, (el + " ") if el != "" else "", sc])
		"heal":
			body = "Restore %d Health to %s" % [v, sc]
		"shield":
			body = "Give %s %d Shield" % [sc, v]
		"stat_mod":
			var stat := str(e.get("stat", "attack"))
			body = "Give %s %+d %s" % [sc, v, "Attack" if stat == "attack" else "Defense"]
			if e.has("value_defense") and stat == "attack":
				body += " and %+d Defense" % int(e.get("value_defense", 0))
		"draw":
			body = "Draw %d card%s" % [v, "" if v == 1 else "s"]
		"deny_draw":
			body = "Your opponent draws %d fewer card%s next turn" % [v, "" if v == 1 else "s"]
		"reduce_damage":
			body = "This unit takes %d less damage" % v if scope == "self" else "%s take %d less damage" % [sc, v]
		"suppress":
			body = "Suppress %s" % sc
		"seal":
			body = "Seal %s for %d turn%s" % [sc, v, "" if v == 1 else "s"]
		"execute":
			body = "Destroy an enemy unit with %d or less Attack" % v
		"mill":
			body = "Your opponent discards the top %d card%s of their deck" % [v, "" if v == 1 else "s"]
		"ramp":
			body = "Gain %d Kredit" % v
		"bounce":
			body = "Return %s to its support line" % sc
		"forbid_move":
			body = "%s cannot move this turn" % sc
		"purge":
			body = "Remove all buffs and elemental attachments from %s" % sc
		"taunt":
			body = "Enemy units must attack this unit first"
		"element_shift":
			body = "Change %s's attack element to %s" % [sc, el]
		_:
			body = ""
	var pre := ""
	match trig:
		"active": pre = "Active (%d Cost): " % int(e.get("cost", 0))
		_:
			pre = str(TRIGGER_EN.get(trig, ""))
	var tail := " Once per turn." if trig == "active" else ""
	return (pre + body + "." + tail).strip_edges()


## 自动起名（界面没填「技能名」时用）：部署·伤害 / 被动·强化 / 主动·治疗 …
static func auto_name(e: Dictionary) -> String:
	var trig := str(e.get("trigger", "passive"))
	var kind := str(e.get("kind", ""))
	var k := str(KIND_CN.get(kind, kind))
	if trig == "passive":
		return "被动·%s" % k
	return "%s·%s" % [str(TRIGGER_CN.get(trig, trig)), k]


## 生成一个不撞车的特效 id：nl_<卡id>_<n>
static func next_id(card_id: String, start: int = 1, taken: Array = []) -> String:
	var base := "nl_%s_" % (card_id if card_id != "" else "card")
	var i := maxi(1, start)
	while taken.has(base + str(i)):
		i += 1
	return base + str(i)


## 检查一条 spec 是否完整合法（与 validate_data / CardLib.validate_effect 同口径的
## kind 必填参数那部分）。返回错误列表（空 = 合法）。
static func validate_spec(spec: Dictionary) -> Array[String]:
	var errs: Array[String] = []
	var trig := str(spec.get("trigger", ""))
	if not EffectKinds.has_trigger(trig):
		errs.append("trigger 不合法：%s" % trig)
	var scope := str(spec.get("scope", ""))
	if not EffectKinds.has_scope(scope):
		errs.append("scope 不合法：%s" % scope)
	var kind := str(spec.get("kind", ""))
	if not EffectKinds.has_kind(kind):
		errs.append("kind 不合法：%s" % kind)
	match kind:
		"stat_mod":
			if str(spec.get("stat", "")) != "attack" and str(spec.get("stat", "")) != "defense":
				errs.append("stat_mod 需要 stat = attack / defense")
			if typeof(spec.get("value")) != TYPE_INT and typeof(spec.get("value")) != TYPE_FLOAT:
				errs.append("stat_mod 需要数字 value")
		"reduce_damage", "deny_draw", "damage", "heal", "draw", "shield", \
		"suppress", "ramp", "mill", "bounce", "execute", "seal", "forbid_move", "purge", "taunt", "element_shift":
			if typeof(spec.get("value")) != TYPE_INT and typeof(spec.get("value")) != TYPE_FLOAT:
				errs.append("%s 需要数字 value" % kind)
	if trig == "active":
		if typeof(spec.get("cost")) != TYPE_INT and typeof(spec.get("cost")) != TYPE_FLOAT:
			errs.append("active 需要数字 cost")
		if not bool(spec.get("once_per_turn", false)):
			errs.append("active 需要 once_per_turn = true")
	if kind == "element_shift" and str(spec.get("element", "")) == "":
		errs.append("element_shift 需要 element")
	return errs


## 一条 spec → 可直接写进 effects.json 的完整条目（含 id / name / desc / desc_en /
## name_en / implemented / src）。
##
## display_name 留空 → auto_name()。taken 里已有的 id 会被跳过（next_id 从 index 起找）。
## 返回条目（未落盘；落盘由调用方走 CardLib.save_entry，保持「唯一格式入口」）。
static func build_entry(card_id: String, index: int, spec: Dictionary, display_name: String = "", taken: Array = []) -> Dictionary:
	var kind := str(spec.get("kind", ""))
	var trig := str(spec.get("trigger", "passive"))
	var e := {}
	e["id"] = next_id(card_id, index, taken)
	var nm := display_name.strip_edges()
	if nm == "":
		nm = auto_name(spec)
	e["name"] = nm
	e["desc"] = render(spec)
	e["trigger"] = trig
	e["scope"] = str(spec.get("scope", "self"))
	e["kind"] = kind
	for k in ["stat", "value", "value_defense", "element", "cost", "skip_self", "once"]:
		if spec.has(k):
			e[k] = spec[k]
	if trig == "active":
		e["once_per_turn"] = true
	e["implemented"] = true
	e["src"] = "自然语言（卡牌制作工具）"
	e["name_en"] = nm
	e["desc_en"] = render_en(spec)
	return e


# ================================================================ 内部工具

static var _rx_cache: Dictionary = {}

static func _rx(pattern: String) -> RegEx:
	if _rx_cache.has(pattern):
		return _rx_cache[pattern]
	var r := RegEx.new()
	r.compile(pattern)
	_rx_cache[pattern] = r
	return r


## 匹配成功返回 {组名: 文本}（没命名的数字组忽略）；失败返回 {}。
static func _re(pattern: String, s: String) -> Dictionary:
	var r := _rx(pattern)
	var m := r.search(s)
	if m == null:
		return {}
	var d := {}
	for name in r.get_names():
		if str(name).is_valid_int():
			continue
		d[str(name)] = m.get_string(name)
	return d


## 归一化：全角标点 → 半角、去空白。解析用的都是这一份。
static func _norm(s: String) -> String:
	var t := s
	t = t.replace("：", ":").replace("；", ";").replace("，", ",")
	t = t.replace("（", "(").replace("）", ")")
	t = t.replace("＋", "+").replace("－", "-").replace("−", "-").replace("–", "-")
	t = t.replace("　", " ").replace("\t", " ")
	t = t.replace(" ", "")
	# 句末的「。」/「.」与 active 的「每回合一次。」尾缀是 render() 生成的，
	# 解析时把它们剥掉 → parse(render(spec)) 能回到同一个 spec。
	var changed := true
	while changed:
		changed = false
		for w in ["每回合一次", "每回合限一次"]:
			if t.ends_with(w):
				t = t.substr(0, t.length() - w.length())
				changed = true
		if t.ends_with("。") or t.ends_with("."):
			t = t.substr(0, t.length() - 1)
			changed = true
	return t.strip_edges()


## 目标短语 → {ok, scope, skip_self}。省略（空串）→ 用默认作用域。
static func scope_of(tgt: String, dflt: String = "self") -> Dictionary:
	var t := tgt.strip_edges().replace(" ", "")
	for pre in ["对", "向", "给", "为", "使", "让", "令", "将", "把", "于", "选择", "指定"]:
		if t.begins_with(pre):
			t = t.substr(pre.length())
			break
	while t.ends_with("的"):
		t = t.substr(0, t.length() - 1)
	if t == "":
		return {"ok": true, "scope": dflt, "skip_self": false}
	for row in SCOPE_ALIASES:
		if t == str(row[0]):
			return {"ok": true, "scope": str(row[1]), "skip_self": bool(row[2])}
	return {"ok": false, "error": "看不懂目标「%s」（可用：自身 / 1 个敌方单位 / 所有敌方单位 / 敌方总部 / 己方总部 / 1 个友军单位 / 全体友军 / 相邻友军 / 其他友军）" % tgt}
