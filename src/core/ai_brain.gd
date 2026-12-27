class_name AIBrain
extends RefCounted
## 流派适配 AI（第十六轮 C1 / C2）
##
## 【为什么单独一个类】battle.gd 已经 3800+ 行，AI 策略再往里塞会让「结算逻辑」和
## 「怎么打」混在同一份文件里 —— 以后调平衡（改 profile 权重）和查 bug（改伤害结算）
## 的人会互相踩。这里只做**决策**：给定 battle 状态和 owner，返回"下一步做什么"，
## 一个动作一行，全部由 battle 侧执行。AI 绝不直接改牌桌状态（C3 的 PvP 也要复用这条）。
##
## 【契约】battle.gd 侧只调这几个口子（其余全是内部实现）：
##   decide(battle, owner)                        → 全局优先级里最优的一个动作（_ai() 同步路径用）
##   decide_phase(battle, owner, phase)           → 只在该阶段里挑动作（ai_step() 分步状态机用）
##   pick_attack_target(battle, attacker, owner)  → 攻击目标（任务 3 的公开方法）
##   ordered_attack_candidates(battle, attacker, owner) → 同一套优先级的完整候选序列
##   rank_attack_targets(battle, owner)           → 无攻击者上下文的全量排序（_ai_attack_targets 用）
##   pick_order_target(battle, card, owner)       → 指令卡目标
##   infer_profile(battle, owner)                 → 卡组特征推断（公开：自检工具要逐条验证）
##
## 【五种 profile 的判定】
##   1. 显式指定（battle.ai_profiles[owner]，测试工具强推 / 未来 PvP 选流派）—— 最高优先
##   2. enemies.json 里该敌人的 ai_profile 字段（按 nation 匹配；三个关卡国家各不相同）
##   3. 卡组特征推断（平均费用 / 单位占比 / 场地占比 / 元素集中度）
##
## 【为什么 AI 要有泄漏】纯确定性 AI 在玩家眼里就是"背答案"。每个 profile 带一个很小的
## leak（故意漏动作）概率，只作用在"可选"阶段（部署/场地/指令/反制/移动），
## 技能与攻击永不漏 —— 那是 AI 的主体价值，漏了会变成"犯蠢"而不是"不完美"。

# ================================================================ 常量

## ai_step() 的阶段顺序（battle.gd 的 Battle.AI_PHASES 必须与这里逐字一致，
## tools/ai_profile_check.gd 会校验两边）。
## 技能排在部署/移动/攻击**之前**：技能不消耗行动、只花能量，早用早收益；
## 拖到最后用，能量常被指令卡花光，于是永远用不出来（用户点名的老问题）。
## 【为什么 attack 排在 move 前面】单位移动过就不能再攻击（Unit.can_attack：has_moved
## 即失攻击），攻击过也不能再移动（can_move：has_attacked 即失移动）—— 两者互斥。
## 若先移动后攻击，所有"能挪"的单位都会因为挪了一下而白丢一次攻击（实测敌方一整队
## 只打出一下）。现在先攻击：能打到的先打，打不到的（够不着 / 没目标）再往前压。
##
## 【为什么 attack/move 排在 order/field 前面】**Kredit 是双方共用的同一份预算**：
## 部署、指令、场地、技能、攻击、移动全从 _energy_of 里扣。把指令卡排在攻击之前，
## 就等于「先把打仗的钱花在锦囊上」—— 实测带真实总部/国情时 20 局只打出 18 次攻击
## （平均每局 0.9 次，而指令卡每局 19.5 张），整局伤害几乎全来自指令卡，单位站在
## 场上当观众。现在攻击/移动先花，剩下的钱才轮到指令与场地：
## 同样的 20 局，攻击升到每局 3.9 次、平均回合从 13.9 降到 12.4，且指令卡照样打得出。
## 反制排在最前（counter）：它是「留着等对手回合」的牌，不占当回合节奏，早埋早生效。
const ACTION_ORDER: Array[String] = [
	"hq_skill", "payoff", "skill", "counter", "attack", "move", "deploy", "order", "field",
]

## 会受 leak 影响的阶段（可选动作）。技能 / 攻击不在内。
const LEAK_PHASES: Array[String] = ["deploy", "field", "order", "counter", "move"]

const PROFILE_IDS: Array[String] = ["aggressive", "midrange", "control", "combo", "reactive"]
const DEFAULT_PROFILE := "midrange"

## 评分 / 权重 / 阈值的唯一外置数据表（第 26 轮 AI 权重数据化）。
## 表只写「可调数值」，不写机制条件（hp <= 0 / 空场判定 / match 分支等仍在代码里）。
## 表缺失、JSON 损坏、条目缺失或类型不对时逐项回落到 DEFAULT_WEIGHTS（= 原代码字面量）。
const WEIGHTS_TABLE_PATH := "res://data/tables/ai_weights.json"
const WEIGHTS_VERSION := 1

## 每个 profile 的文案（不参与打分；数值旋钮在 DEFAULT_WEIGHTS.profiles 里）。
const PROFILE_TEXT := {
	"aggressive": {
		"label": "快攻",
		"desc": "低费单位优先铺场、全力前压，优先抢总部血量，尽早收尾。",
	},
	"midrange": {
		"label": "中速",
		"desc": "按费用曲线部署，保持前线始终有单位，用指令清场换卡差。",
	},
	"control": {
		"label": "控制",
		"desc": "憋高费大牌、优先解场与治疗护盾，把对局拖到后期靠质量压死。",
	},
	"combo": {
		"label": "组合技",
		"desc": "凑同线多元素触发反应，优先增益叠加，保留关键卡等叠满再打。",
	},
	"reactive": {
		"label": "反击",
		"desc": "留反制牌、优先守护/嘲讽单位站场，等对手铺开再一次性解掉。",
	},
}

## 内置默认权重（= 第 26 轮数据化之前散落在本文件里的字面量）。
## 结构即 schema：嵌套对象逐层合并；叶子只接受数字，int 默认值保持 int 类型。
const DEFAULT_WEIGHTS := {
	"profiles": {
		"aggressive": {
			"order_cap": 2, "skill_cap": 1, "field_min": 4, "counter_chance": 0.10,
			"leak": 0.05, "hq_ratio": 0.75, "move_front_max": 9, "move_min_units": 0,
		},
		"midrange": {
			"order_cap": 2, "skill_cap": 1, "field_min": 3, "counter_chance": 0.30,
			"leak": 0.04, "hq_ratio": 0.45, "move_front_max": 2, "move_min_units": 0,
		},
		"control": {
			"order_cap": 3, "skill_cap": 2, "field_min": 2, "counter_chance": 0.55,
			"leak": 0.03, "hq_ratio": 0.30, "move_front_max": 1, "move_min_units": 2,
		},
		"combo": {
			"order_cap": 3, "skill_cap": 2, "field_min": 2, "counter_chance": 0.20,
			"leak": 0.05, "hq_ratio": 0.40, "move_front_max": 2, "move_min_units": 1,
		},
		"reactive": {
			"order_cap": 1, "skill_cap": 1, "field_min": 2, "counter_chance": 1.00,
			"leak": 0.06, "hq_ratio": 0.25, "move_front_max": 1, "move_min_units": 2,
		},
	},
	"profile_fallbacks": {
		"skill_cap": 1, "field_min": 2, "counter_chance": 0.2,
		"order_cap": 2, "move_front_max": 2, "move_min_units": 0, "leak": 0.0,
	},
	"infer": {
		"counter_min_count": 2,
		"counter_min_ratio": 0.03,
		"control_min_avg_cost": 4.0,
		"control_min_unit_ratio": 0.6,
		"aggressive_max_avg_cost": 3.6,
		"aggressive_min_unit_ratio": 0.6,
		"reactive_min_field_ratio": 0.22,
		"combo_min_concentration": 0.40,
		"combo_min_order_ratio": 0.15,
		"control_alt_min_avg_def": 5.0,
		"control_alt_min_unit_ratio": 0.7,
		"control_alt_min_avg_cost": 3.6,
	},
	"limits": {
		"hq_skill_cap": 1,
		"field_cap": 1,
		"counter_cap": 1,
	},
	"payoff": {
		"min_ratio": 0.8,
	},
	"unit_skill": {
		"attack_bonus_scale": 0.1,
	},
	"effect_score": {
		"damage": {
			"base": 5.0,
			"lethal_bonus": 12.0,
			"profile_bonus": {
				"aggressive": 2.0, "midrange": 0.0, "control": 1.0, "combo": 0.0, "reactive": 1.0,
			},
		},
		"heal": {
			"base": 4.0,
			"profile_mult": {
				"aggressive": 1.0, "midrange": 1.0, "control": 1.6, "combo": 1.0, "reactive": 1.6,
			},
		},
		"shield": {
			"base": 4.0,
			"profile_mult": {
				"aggressive": 1.0, "midrange": 1.0, "control": 1.0, "combo": 1.0, "reactive": 1.7,
			},
		},
		"draw": {"value": 5.0, "hand_limit": 8},
		"ramp": {"value": 6.0},
		"stat_mod_buff": {
			"base": 4.0,
			"value_mult": 1.2,
			"profile_bonus": {
				"aggressive": 3.0, "midrange": 0.0, "control": 0.0, "combo": 3.0, "reactive": 0.0,
			},
		},
		"suppress_bounce_seal": {"value": 6.0},
		"execute": {"value": 9.0},
		"taunt_smoke_reduce_damage": {"value": 3.0},
		"sacrifice": {"value": 3.0, "hand_limit": 7, "min_friendly": 3},
		"blood_pact": {"value": 2.5, "min_friendly": 2},
		"recall_advocate_nightsoul": {"value": 3.0},
		"mark_siphon_purge": {"value": 4.0},
		"push_back": {"value": 3.5},
		"mill": {"value": 2.0},
		"draw_search": {"value": 4.0, "hand_limit": 8},
		"equip": {"value": 3.5},
		"reset_action": {"value": 7.0},
		"summon": {"value": 4.0},
		"default": {"value": 1.0},
	},
	"deploy": {
		"hold": {
			"min_energy": 3,
			"min_friendly": 2,
			"max_cost_over": 2,
			"min_defense_gain": 2,
		},
		"score": {
			"aggressive": {
				"base": 12.0, "cost_weight": -2.6, "attack_weight": 1.4,
				"defense_weight": 0.2, "blitz_bonus": 3.0,
			},
			"midrange": {
				"base": 5.0, "attack_weight": 1.0, "defense_weight": 1.0,
				"curve_weight": -1.2, "curve_cap": 4.0,
			},
			"control": {
				"defense_weight": 1.9, "attack_weight": 0.5, "cost_weight": 0.6,
				"guard_bonus": 2.0,
			},
			"combo": {
				"base": 4.0, "attack_weight": 0.8, "defense_weight": 0.8,
				"ability_bonus": 4.0, "nation_element_bonus": 2.5, "other_element_bonus": 1.0,
				"reaction_step": 3.5, "reaction_cap": 10.0,
			},
			"reactive": {
				"defense_weight": 1.7, "attack_weight": 0.4, "cost_weight": 0.5,
				"guard_bonus": 4.0,
			},
			"default": {
				"base": 5.0, "attack_weight": 1.0, "defense_weight": 1.0,
				"cost_weight": -1.0,
			},
		},
	},
	"field": {
		"aggressive_keep_energy": 2,
	},
	"reserve": {
		"max": 4,
		"min_per_unit": 1,
	},
	"counter": {
		"min_energy_after": 2,
	},
	"order": {
		"cost_penalty": 0.05,
		"score": {
			"damage": {
				"aoe": {"base": 9.0, "value_per_target": 0.6, "min_targets": 2},
				"enemy_hq": {"lethal": 40.0, "aggressive_ratio": 0.45, "aggressive_base": 8.0},
				"no_units": {"lethal": 40.0, "base": 6.0},
				"single": {
					"base": 6.0,
					"lethal_bonus": 12.0,
					"profile_bonus": {
						"aggressive": 0.0, "midrange": 2.0, "control": 2.0, "combo": 0.0, "reactive": 0.0,
					},
				},
			},
			"execute": {"value": 10.0},
			"suppress_bounce_seal": {
				"base": 5.0,
				"profile_bonus": {
					"aggressive": 0.0, "midrange": 0.0, "control": 0.0, "combo": 0.0, "reactive": 3.0,
				},
			},
			"heal": {
				"group": {"base": 4.0, "value_mult": 0.5, "safe_hq_ratio": 0.6},
				"single": {
					"base": 5.0,
					"value_mult": 0.6,
					"profile_bonus": {
						"aggressive": 0.0, "midrange": 0.0, "control": 3.0, "combo": 0.0, "reactive": 3.0,
					},
				},
			},
			"shield": {
				"base": 4.0,
				"value_mult": 0.6,
				"profile_bonus": {
					"aggressive": 0.0, "midrange": 0.0, "control": 0.0, "combo": 0.0, "reactive": 4.0,
				},
			},
			"draw": {"hand_max": 6, "low_hand": 3, "low_hand_base": 8.0, "normal": 3.0},
			"ramp": {"base": 5.0},
			"stat_mod_buff": {
				"attack_base": 4.0,
				"attack_value_mult": 1.4,
				"profile_bonus": {
					"aggressive": 3.0, "midrange": 0.0, "control": 0.0, "combo": 3.0, "reactive": 0.0,
				},
				"other_stat": 3.0,
			},
			"summon": {"value": 4.0},
			"reduce_damage_smoke_taunt": {
				"by_profile": {
					"aggressive": 2.0, "midrange": 2.0, "control": 2.0, "combo": 2.0, "reactive": 5.0,
				},
				"default": 2.0,
			},
			"default": {"value": 1.5},
		},
	},
	"move": {
		"score": {
			"aggressive": {"attack_weight": 2.0, "attack_stat_weight": 1.0},
			"midrange": {"attack_weight": 1.5, "hp_weight": 0.5},
			"control": {"hp_weight": 1.5, "attack_weight": 0.3},
			"combo": {
				"attack_weight": 1.0, "hp_weight": 0.4,
				"same_element_penalty": -4.0, "different_element_bonus": 5.0,
			},
			"reactive": {"hp_weight": 1.4, "guard_taunt_bonus": 6.0},
			"default": {"attack_weight": 1.0, "hp_weight": 0.5},
		},
	},
	"attack": {
		"value": {
			"base_damage_weight": 1.6,
			"lethal_hq": 1000.0,
			"hq_damage_weight": 1.2,
			"hq_damage_mult": {
				"aggressive": 1.15, "midrange": 1.0, "control": 1.0, "combo": 1.0, "reactive": 1.0,
			},
			"lethal_unit_bonus": 25.0,
			"risk": {
				"chip_threshold": 0.6,
				"lethal_risk": {
					"aggressive": 3.0, "midrange": 3.0, "control": 12.0, "combo": 3.0, "reactive": 12.0,
				},
				"chip_risk": {
					"aggressive": 1.0, "midrange": 1.0, "control": 4.0, "combo": 1.0, "reactive": 4.0,
				},
			},
			"hq_press_bonus": {
				"aggressive": 6.0, "midrange": 0.0, "control": 0.0, "combo": 0.0, "reactive": 0.0,
			},
		},
		"threat": {
			"attack_weight": 3.0,
			"hp_weight": 0.35,
			"high_attack_threshold": 4,
			"high_attack_bonus": 2.0,
			"ready_skill_bonus": 3.0,
			"guard_bonus": 1.0,
			"taunt_bonus": 1.5,
			"reactive_aura_bonus": 2.0,
		},
		"press_hq": {
			"low_hq_ratio": 0.25,
			"aggressive_hq_ratio": 0.45,
			"aggressive_max_enemy_units": 2,
		},
		"damage_target": {
			"hq_base": 2.0,
			"hq_lethal": 60.0,
			"hq_low_ratio": 0.35,
			"hq_low_score": 8.0,
			"unit_base": 6.0,
			"unit_lethal_bonus": 25.0,
			"unit_taunt_bonus": 6.0,
		},
	},
}

## 运行时缓存（进程内只读一次表）。PROFILE_META 是合并后的生效值：
## 仍是 { label, desc, order_cap, skill_cap, ... }，外部（battle.gd / tools）读取方式不变。
static var _weights_cache: Dictionary = {}
static var _weights_loaded: bool = false
static var PROFILE_META: Dictionary = {}


static func _static_init() -> void:
	_ensure_weights_loaded()


## 表路径（测试 / 工具可读）。
static func weights_table_path() -> String:
	return WEIGHTS_TABLE_PATH


## 代码内置默认值的一份深拷贝（调用方随便改，不会污染 DEFAULT_WEIGHTS）。
static func default_weights() -> Dictionary:
	return DEFAULT_WEIGHTS.duplicate(true)


## 在当前进程已加载的生效权重的一份深拷贝。
static func effective_weights() -> Dictionary:
	_ensure_weights_loaded()
	return _weights_cache.duplicate(true)


## 把原始字典（通常来自 JSON）按 DEFAULT_WEIGHTS 的 schema 合并：
##   · 缺失条目 / 类型不对（非数字、对象被写成标量或反之） → 逐项回落默认；
##   · 未知 key（任何层级） → 忽略，不报错；
##   · 数字叶子的类型跟随默认值（int 保持 int，float 保持 float）。
static func merge_weights(data: Dictionary) -> Dictionary:
	return _merge_weights(DEFAULT_WEIGHTS, data)


## 从指定路径读表并合并默认；文件不存在 / 空 / 非法 JSON → 整张默认表。
static func load_weights_from(path: String) -> Dictionary:
	var raw: Dictionary = {}
	if path != "" and FileAccess.file_exists(path):
		var f := FileAccess.open(path, FileAccess.READ)
		if f != null:
			var text := f.get_as_text()
			f.close()
			if text.strip_edges() != "":
				var json := JSON.new()
				if json.parse(text) == OK and typeof(json.data) == TYPE_DICTIONARY:
					raw = json.data
	return merge_weights(raw)


static func _merge_weights(schema: Dictionary, raw) -> Dictionary:
	var out: Dictionary = {}
	var raw_dict: Dictionary = raw if typeof(raw) == TYPE_DICTIONARY else {}
	for k in schema.keys():
		var dv = schema[k]
		var rv = raw_dict.get(k) if raw_dict.has(k) else null
		if typeof(dv) == TYPE_DICTIONARY:
			out[k] = _merge_weights(dv, rv)
		elif typeof(dv) == TYPE_INT:
			out[k] = int(rv) if _is_number(rv) else int(dv)
		elif typeof(dv) == TYPE_FLOAT:
			out[k] = float(rv) if _is_number(rv) else float(dv)
		else:
			out[k] = dv
	return out


static func _is_number(v) -> bool:
	var t := typeof(v)
	return t == TYPE_INT or t == TYPE_FLOAT


static func _ensure_weights_loaded() -> void:
	if _weights_loaded:
		return
	_weights_cache = load_weights_from(WEIGHTS_TABLE_PATH)
	PROFILE_META = _build_profile_meta(_weights_cache)
	_weights_loaded = true


static func _weights() -> Dictionary:
	_ensure_weights_loaded()
	return _weights_cache


static func _build_profile_meta(weights: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var profs: Dictionary = weights.get("profiles", {})
	for pid in PROFILE_IDS:
		var meta: Dictionary = {}
		var text: Dictionary = PROFILE_TEXT.get(pid, {})
		meta["label"] = str(text.get("label", pid))
		meta["desc"] = str(text.get("desc", ""))
		var vals: Dictionary = profs.get(pid, {})
		for k in vals.keys():
			meta[k] = vals[k]
		out[pid] = meta
	return out

# ================================================================ 状态

var rng_seed: int = 0
var _rng := RandomNumberGenerator.new()
## owner → profile id。一旦定下就不再变（后半局牌库变薄不该让 AI 换人格）。
var _profile_cache: Dictionary = {}
## owner → Array[Card]：第一次决策时的整副牌快照（手牌 + 牌库 + 弃牌堆）。
var _snapshot: Dictionary = {}
## enemies.json 的 enemies 数组（懒加载一次）。
var _enemy_rows: Array = []
var _enemy_rows_loaded := false
## 本回合「试过但打不出去」的攻击手（instance_id → true），防止同一回合反复空转。
var _failed_attackers: Dictionary = {}
## 本回合已经试过、确定没用的技能（"owner|eid|unit_id"），防止无限重试。
var _attempted: Dictionary = {}


func _init(p_seed: int = 1) -> void:
	_ensure_weights_loaded()
	rng_seed = p_seed
	_rng = RandomNumberGenerator.new()
	_rng.seed = p_seed


## 新半回合复位「本回合已试过」的记录。由 battle._reset_ai_step() 调。
func reset_turn_state() -> void:
	_failed_attackers.clear()
	_attempted.clear()


## 攻击失败后记账：同一回合不再挑它。battle._ai_attack_with() 在全都打不出去时调。
func mark_attack_failed(attacker: Unit) -> void:
	if attacker != null:
		_failed_attackers[attacker.get_instance_id()] = true


# ================================================================ 公开决策口

## 全局优先级：按 ACTION_ORDER 依次问，返回第一个能做的动作；都没有 → {"action":"end"}。
func decide(battle, owner: String) -> Dictionary:
	for phase in ACTION_ORDER:
		var act := decide_phase(battle, owner, phase)
		if not act.is_empty():
			return act
	return {"action": "end"}


## 只在该阶段内挑动作。挑不到返回 {}（空字典），调用方据此推进到下一阶段。
func decide_phase(battle, owner: String, phase: String) -> Dictionary:
	if battle == null or battle.is_over():
		return {}
	var prof := resolve_profile(battle, owner)
	var usage: Dictionary = battle.ai_usage()
	if _leak(prof, phase):
		return {}
	match phase:
		"hq_skill":
			return _pick_hq_skill(battle, owner, prof, usage)
		"payoff":
			return _pick_payoff(battle, owner, prof, usage)
		"skill":
			return _pick_unit_skill(battle, owner, prof, usage)
		"deploy":
			return _pick_deploy(battle, owner, prof)
		"field":
			return _pick_field(battle, owner, prof, usage)
		"order":
			return _pick_order(battle, owner, prof, usage)
		"counter":
			return _pick_counter(battle, owner, prof, usage)
		"move":
			return _pick_move(battle, owner, prof)
		"attack":
			return _pick_attack(battle, owner, prof)
	return {}


# ================================================================ profile 判定

## 这个 owner 用什么 profile。优先级：显式指定 > enemies.json > 卡组特征推断。
func resolve_profile(battle, owner: String) -> String:
	if _profile_cache.has(owner):
		return str(_profile_cache[owner])
	var chosen := ""
	# 1) 显式指定（测试工具强推 / 未来的 PvP 选流派）
	if battle != null:
		var forced := ""
		var table = battle.ai_profiles
		if typeof(table) == TYPE_DICTIONARY:
			forced = str(table.get(owner, ""))
		if PROFILE_META.has(forced):
			chosen = forced
	# 2) enemies.json 的 ai_profile（只对敌方；按国家匹配）
	if chosen == "":
		chosen = _profile_from_enemy_table(battle, owner)
	# 3) 卡组特征推断
	if chosen == "":
		chosen = infer_profile(battle, owner)
	if chosen == "":
		chosen = DEFAULT_PROFILE
	_profile_cache[owner] = chosen
	return chosen


## 按卡组特征推断 profile：平均费用 / 元素集中度 / 单位-指令-场地-反制比例 / 平均防御。
## 特征取自「开战时的整副牌」快照，避免后半局牌库变薄导致判定漂移。
func infer_profile(battle, owner: String) -> String:
	var cards := _deck_cards(battle, owner)
	if cards.is_empty():
		return DEFAULT_PROFILE
	var total := 0
	var cost_sum := 0.0
	var units := 0
	var orders := 0
	var fields := 0
	var counters := 0
	var elem_count: Dictionary = {}
	var def_sum := 0.0
	for c in cards:
		var card = c
		if card == null:
			continue
		total += 1
		cost_sum += float(card.cost)
		match str(card.type):
			"unit":
				units += 1
				def_sum += float(card.defense)
				var el := str(card.element)
				if el != "" and el != Element.NONE:
					elem_count[el] = int(elem_count.get(el, 0)) + 1
			"order":
				orders += 1
			"field":
				fields += 1
			"counter":
				counters += 1
	if total <= 0:
		return DEFAULT_PROFILE
	var avg_cost := cost_sum / float(total)
	var unit_ratio := float(units) / float(total)
	var order_ratio := float(orders) / float(total)
	var field_ratio := float(fields) / float(total)
	var avg_def := 0.0
	if units > 0:
		avg_def = def_sum / float(units)
	var top_elems := 0
	for k in elem_count.keys():
		top_elems = maxi(top_elems, int(elem_count[k]))
	var concentration := 0.0
	if units > 0:
		concentration = float(top_elems) / float(units)

	# 判定顺序有意为之：先认「反制/场地体系」，再认「烧费」与「铺场」，最后才看元素集中度。
	# 反制牌在卡池里只有 5 张（枫丹专属），所以「有 2 张以上」就足以定成反击。
	# 反制牌在卡池里只有 5 张（枫丹专属）。用**比例**而不是张数：全卡池混堆时
	# 5 张只占 0.7%，按张数会把任何大牌库都误判成反击（实测 balance_sim 的全池
	# 牌库被判成 reactive，五国流派的差异全被吞掉）。
	var iw: Dictionary = _weights()["infer"]
	if counters >= int(iw["counter_min_count"]) and float(counters) / float(total) >= float(iw["counter_min_ratio"]):
		return "reactive"
	if avg_cost >= float(iw["control_min_avg_cost"]) and unit_ratio >= float(iw["control_min_unit_ratio"]):
		return "control"
	if avg_cost <= float(iw["aggressive_max_avg_cost"]) and unit_ratio >= float(iw["aggressive_min_unit_ratio"]):
		return "aggressive"
	if field_ratio >= float(iw["reactive_min_field_ratio"]):
		return "reactive"
	if concentration >= float(iw["combo_min_concentration"]) and order_ratio >= float(iw["combo_min_order_ratio"]):
		return "combo"
	if avg_def >= float(iw["control_alt_min_avg_def"]) and unit_ratio >= float(iw["control_alt_min_unit_ratio"]) \
			and avg_cost >= float(iw["control_alt_min_avg_cost"]):
		return "control"
	return DEFAULT_PROFILE


## 这个 profile 的中文说明（给工具 / 未来的 UI 用）。
func describe_profile(profile_id: String) -> Dictionary:
	var meta: Dictionary = PROFILE_META.get(profile_id, {})
	if meta.is_empty():
		return {}
	return {
		"id": profile_id,
		"label": str(meta.get("label", profile_id)),
		"desc": str(meta.get("desc", "")),
	}


func all_profiles() -> Array:
	var out: Array = []
	for p in PROFILE_IDS:
		out.append(describe_profile(p))
	return out


# ================================================================ 任务 3：攻击目标
#
# 5 条优先级（pick_attack_target 的返回值就是这条序列的第一个元素）：
#   ① 守域单位 —— 场上只要有 taunt，必须先打它，否则 attack_unit 会拒绝其它一切目标。
#   ② 能一击打死总部 —— 直接收尾。
#   ③ 能一击打死的单位 —— 赚卡差，优先其中威胁最大的。
#   ④ 总部压血 —— 对面单位少 / 总部残血 / 我方场面优势 / 本轮齐射够收尾。
#   ⑤ 威胁最大的单位 —— 攻击力高、有主动技能、身上附着能被我方元素引爆、带守护/守域。

## 公开方法：给 attacker 挑一个攻击目标（无合法目标返回 null）。
func pick_attack_target(battle, attacker: Unit, owner: String) -> Unit:
	var cands := ordered_attack_candidates(battle, attacker, owner)
	if cands.is_empty():
		return null
	return cands[0]


## 同一套优先级的完整候选序列。battle._ai_attack_with() 会依次试打，
## 所以"首选被 smoke / covert 拒绝"时能自动退到次选，而不是白扔一次攻击。
func ordered_attack_candidates(battle, attacker: Unit, owner: String) -> Array:
	var out: Array = []
	if battle == null or attacker == null:
		return out
	var cands: Array = battle.legal_attacks(attacker)
	if cands.is_empty():
		return out
	var prof := resolve_profile(battle, owner)
	var enemy_hq: Unit = battle._opposite_hq(owner)

	# ① 守域：唯一合法目标就是它（其它目标全会被 attack_unit 拒绝）
	var taunts: Array = []
	for c in cands:
		var u: Unit = c
		if u != null and u.has_taunt():
			taunts.append(u)
	if not taunts.is_empty():
		for u in _sort_by_threat(battle, taunts, owner):
			out.append(u)
		return out

	# ② 一击打死总部 = 直接赢
	if enemy_hq != null and cands.has(enemy_hq):
		if _est_damage(battle, attacker, enemy_hq) >= enemy_hq.hp:
			out.append(enemy_hq)
			_append_units(battle, out, cands, owner, true)
			return out

	# ③ 一击打死的单位（优先其中威胁最大的）
	var killable: Array = []
	for c in cands:
		var u: Unit = c
		if u == null or u.is_hq:
			continue
		if _est_damage(battle, attacker, u) >= u.hp:
			killable.append(u)
	for u in _sort_by_threat(battle, killable, owner):
		out.append(u)

	# ③.5 **打不出卡差就打脸**：这一击换不掉任何单位时，打在兵身上的伤害是「可被
	# 治疗抹平」的临时收益，打在总部身上是永久进度 —— 同样的伤害，后者一定更值。
	# 少了这条，两套纯单位牌组会互相蹭血到 17 回合疲劳判负（双方总部全程满血）。
	if killable.is_empty() and enemy_hq != null and cands.has(enemy_hq):
		out.append(enemy_hq)

	# ④ 总部压血（打不死就是白送一次攻击，还要被反击 —— 所以默认不打脸）
	if enemy_hq != null and cands.has(enemy_hq) and _should_press_hq(battle, owner, prof):
		if not out.has(enemy_hq):
			out.append(enemy_hq)

	# ⑤ 其余单位按威胁排序
	_append_units(battle, out, cands, owner, false)

	# 最后兜底：总部（对面场上被清空时只剩它）
	if enemy_hq != null and cands.has(enemy_hq) and not out.has(enemy_hq):
		out.append(enemy_hq)
	# 去重
	var uniq: Array = []
	for u in out:
		if u != null and not uniq.has(u):
			uniq.append(u)
	return uniq


func _append_units(battle, out: Array, cands: Array, owner: String, skip_hq: bool) -> void:
	var rest: Array = []
	for c in cands:
		var u: Unit = c
		if u == null:
			continue
		if skip_hq and u.is_hq:
			continue
		if out.has(u):
			continue
		rest.append(u)
	for u in _sort_by_threat(battle, rest, owner):
		out.append(u)


## 全量候选排序（battle._ai_attack_targets 用）。没有攻击者上下文，
## 所以只能按「守域 > 可打单位（按威胁） > 被守护的单位 > 总部」粗排。
func rank_attack_targets(battle, owner: String) -> Array:
	var out: Array = []
	if battle == null:
		return out
	var foe := str(battle._opposite(owner))
	var ehq: Unit = battle._opposite_hq(owner)
	var taunts: Array = []
	var plain: Array = []
	var guarded: Array = []
	for u in battle.units_on_board(foe):
		if u == null or u.hp <= 0 or u.is_hq:
			continue
		if u.has_taunt():
			taunts.append(u)
		elif battle._is_guarded(u):
			guarded.append(u)
		else:
			plain.append(u)
	for u in _sort_by_threat(battle, taunts, owner):
		out.append(u)
	for u in _sort_by_threat(battle, plain, owner):
		out.append(u)
	for u in _sort_by_threat(battle, guarded, owner):
		out.append(u)
	if ehq != null and ehq.hp > 0:
		# 总部放最前还是最后，与 ordered_attack_candidates 的 ④ 共用同一套判据。
		if _should_press_hq(battle, owner, resolve_profile(battle, owner)):
			out.push_front(ehq)
		else:
			out.append(ehq)
	return out


# ================================================================ 阶段选择：技能

## 总部主动技能（含七国流派 style_a / style_b —— 它们就挂在 hq.abilities 里）。
## 每回合最多 1 次：技能不消耗行动，但能量只有一份。
## 花国情值换 payoff（2026-12-13 消耗式）。
##
## 【为什么 AI 要单独一个阶段】旧版国情值是自动结算的进度条，AI 什么都不用做；
## 改成消耗式之后，「花不花、花哪一档」成了真实决策。不写这个分支 = AI 永远不花，
## 等于只有玩家单方面享受国家收益 —— 平衡矩阵会把这条直接量成偏差。
##
## 打分口径与 _effect_score 完全复用：payoff 的 effect 就是一条普通特效，
## 直接喂进去，能打几分就值几分。再按「这一档要花多少点」做性价比折算：
## 花 3 点拿到 8 分的效果 → 2.67 分/点。只花**当前攒得起的最高性价比那一档**。
##
## 一回合最多花 AI_HARD_CAPS["payoffs"] 次（battle 侧也会再拦一次）。
func _pick_payoff(battle, owner: String, prof: String, usage: Dictionary) -> Dictionary:
	if int(usage.get("payoffs", 0)) >= int(battle.AI_HARD_CAPS.get("payoffs", 2)):
		return {}
	if battle.has_method("payoff_options") == false:
		return {}
	var opts: Array = battle.payoff_options(owner)
	if opts.is_empty():
		return {}
	var best_th := 0
	var best_ratio := 0.0
	for o in opts:
		if typeof(o) != TYPE_DICTIONARY:
			continue
		if not bool(o.get("affordable", false)):
			continue
		var th := int(o.get("threshold", 0))
		if th <= 0:
			continue
		# 找到 nations.json 里这一档的原始 effect 字典来打分。
		var e := _payoff_effect(battle, owner, th)
		if e.is_empty():
			continue
		var sc := _effect_score(battle, owner, prof, e)
		if sc <= 0.0:
			continue
		var ratio := sc / float(th)
		if ratio > best_ratio:
			best_ratio = ratio
			best_th = th
	# 性价比太差的档位宁可留着点数（例如「全体治疗 2」在全员满血时是 0 分）。
	if best_th <= 0 or best_ratio < float(_weights()["payoff"]["min_ratio"]):
		return {}
	return {"action": "payoff", "threshold": best_th}


## 从 nations.json 取某一档 payoff 的主 effect 字典（供打分用）。
## 找不到返回 {}。只读，不改任何状态。
func _payoff_effect(battle, owner: String, threshold: int) -> Dictionary:
	var nid := str(battle.nation_id.get(owner, ""))
	if nid == "":
		return {}
	var n: Dictionary = battle.nation_table.get_nation(nid)
	if n.is_empty():
		return {}
	for p in n.get("payoffs", []):
		if typeof(p) == TYPE_DICTIONARY and int(p.get("threshold", 0)) == threshold:
			var e: Dictionary = p.get("effect", {})
			if e.is_empty():
				return {}
			var out: Dictionary = (e as Dictionary).duplicate()
			var also: Array = (p.get("also", []) as Array).duplicate()
			if not also.is_empty():
				out["also"] = also
			return out
	return {}


func _pick_hq_skill(battle, owner: String, prof: String, usage: Dictionary) -> Dictionary:
	if int(usage.get("hq_skills", 0)) >= int(_weights()["limits"]["hq_skill_cap"]):
		return {}
	var hq: Unit = battle._hq_of(owner)
	if hq == null or hq.hp <= 0:
		return {}
	var energy: int = battle._energy_of(owner)
	var used: Array = battle.active_used.get(owner, [])
	var best: Dictionary = {}
	var best_sc := 0.0
	for eid_v in hq.abilities:
		var eid := str(eid_v)
		if used.has(eid):
			continue
		if _attempted.has("%s|%s" % [owner, eid]):
			continue
		var e: Dictionary = battle.effect_engine.get_effect(eid)
		if e.is_empty():
			continue
		if str(e.get("trigger", "")) != EffectEngine.TRIGGER_ACTIVE:
			continue
		if int(e.get("cost", 0)) > energy:
			continue
		# 技能不占行动，但同样花 Kredit —— 不留出打仗的钱就会「技能放完站着不动」。
		if _spare_after(battle, owner, int(e.get("cost", 0))) < 0:
			continue
		var sc := _effect_score(battle, owner, prof, e)
		if sc <= 0.0:
			continue
		if sc > best_sc:
			best_sc = sc
			best = {"effect_id": eid, "effect": e}
	if best.is_empty():
		return {}
	var tgt: Unit = null
	var scope := str((best.get("effect") as Dictionary).get("scope", ""))
	if scope in ["enemy_unit", "friendly_unit", "ally_unit"]:
		tgt = _pick_effect_target(battle, owner, best.get("effect") as Dictionary)
		if tgt == null:
			_attempted["%s|%s" % [owner, str(best.get("effect_id", ""))]] = true
			return {}
	return {"action": "hq_skill", "effect_id": str(best.get("effect_id", "")), "target": tgt}


## 单位主动技能。每回合上限 = profile 的 skill_cap（快攻 1 次、控制/组合技 2 次）。
func _pick_unit_skill(battle, owner: String, prof: String, usage: Dictionary) -> Dictionary:
	var w: Dictionary = _weights()
	var cap := int(PROFILE_META.get(prof, {}).get("skill_cap", w["profile_fallbacks"]["skill_cap"]))
	if int(usage.get("skills", 0)) >= cap:
		return {}
	var energy: int = battle._energy_of(owner)
	var best: Dictionary = {}
	var best_sc := 0.0
	for u in battle.units_on_board(owner):
		if u == null or u.is_hq or u.hp <= 0:
			continue
		for sk in battle.active_skills_of(u):
			if not bool(sk.get("ready", false)):
				continue
			var eid := str(sk.get("id", ""))
			if eid == "":
				continue
			var sig := "%s|%s|%d" % [owner, eid, u.get_instance_id()]
			if _attempted.has(sig):
				continue
			var e: Dictionary = battle.effect_engine.get_effect(eid)
			if e.is_empty():
				continue
			if int(e.get("cost", 0)) > energy:
				continue
			if _spare_after(battle, owner, int(e.get("cost", 0))) < 0:
				continue
			var sc := _effect_score(battle, owner, prof, e)
			if sc <= 0.0:
				continue
			# 同一个技能挂在多个单位上时，优先给攻击力高的那个（伤害类基数更大）
			sc += float(battle.stat_of(u, "attack")) * float(w["unit_skill"]["attack_bonus_scale"])
			if sc > best_sc:
				best_sc = sc
				best = {"unit": u, "effect_id": eid, "effect": e, "sig": sig}
	if best.is_empty():
		return {}
	var tgt: Unit = null
	var scope := str((best.get("effect") as Dictionary).get("scope", ""))
	if scope in ["enemy_unit", "friendly_unit", "ally_unit"]:
		tgt = _pick_effect_target(battle, owner, best.get("effect") as Dictionary)
		if tgt == null:
			_attempted[str(best.get("sig", ""))] = true
			return {}
	return {"action": "skill", "unit": best.get("unit"),
		"effect_id": str(best.get("effect_id", "")), "target": tgt}


## 一条主动效果值不值得现在打。返回 <= 0 = 不打（时机不对，不是这张牌没用）。
func _effect_score(battle, owner: String, prof: String, e: Dictionary) -> float:
	var kind := str(e.get("kind", ""))
	var value := int(e.get("value", 0))
	var es: Dictionary = _weights()["effect_score"]
	match kind:
		"damage":
			var tgt := _pick_damage_target(battle, owner, value)
			if tgt == null:
				return 0.0
			var d: Dictionary = es["damage"]
			var s := float(d["base"]) + float(value)
			if not tgt.is_hq and tgt.hp <= value:
				s += float(d["lethal_bonus"])        # 能打死 = 赚卡差
			s += float((d["profile_bonus"] as Dictionary).get(prof, 0.0))
			return s
		"heal":
			if not _has_damaged_friendly(battle, owner):
				return 0.0
			var h: Dictionary = es["heal"]
			var hs := float(h["base"]) + float(value)
			hs *= float((h["profile_mult"] as Dictionary).get(prof, 1.0))
			return hs
		"shield":
			if _friendly_count(battle, owner) <= 0:
				return 0.0
			var sh: Dictionary = es["shield"]
			var ss := float(sh["base"]) + float(value)
			ss *= float((sh["profile_mult"] as Dictionary).get(prof, 1.0))
			return ss
		"draw":
			var dr: Dictionary = es["draw"]
			if battle._hand_of(owner).size() >= int(dr["hand_limit"]):
				return 0.0
			return float(dr["value"])
		"ramp":
			return float(es["ramp"]["value"])
		"stat_mod", "buff":
			if _friendly_count(battle, owner) <= 0:
				return 0.0
			var sm: Dictionary = es["stat_mod_buff"]
			var ms := float(sm["base"]) + float(value) * float(sm["value_mult"])
			ms += float((sm["profile_bonus"] as Dictionary).get(prof, 0.0))
			return ms
		"suppress", "bounce", "seal":
			if _enemy_unit_count(battle, owner) <= 0:
				return 0.0
			return float(es["suppress_bounce_seal"]["value"])
		"execute":
			if _pick_damage_target(battle, owner, value) == null:
				return 0.0
			return float(es["execute"]["value"])
		"taunt", "smoke", "reduce_damage":
			return float(es["taunt_smoke_reduce_damage"]["value"])
		# ---- 下面是「有代价 / 有条件」的主动效果。默认分 2.0 会害死人：
		# nat_natlan_a「献祭」= 消灭一个友军抽 2 张，落进默认分支后 AI 每回合杀自己一个兵，
		# 实测 6 局炸掉 439 点己方单位血量，整支队伍站着不打就是因为这个。----
		"sacrifice":
			# 只有「场上多余的杂兵」才值得献祭：先手铺满又抽不动时换 2 张牌才有意义。
			# 判定标准：己方单位 >= 3 且能献祭的那个是最弱的（不是主力）。
			var sa: Dictionary = es["sacrifice"]
			if _friendly_count(battle, owner) < int(sa["min_friendly"]):
				return 0.0
			if battle._hand_of(owner).size() >= int(sa["hand_limit"]):
				return 0.0
			return float(sa["value"])
		"blood_pact":
			# 血契：拿自己单位的血换收益 —— 己方单位太少时不划算
			var bp: Dictionary = es["blood_pact"]
			if _friendly_count(battle, owner) < int(bp["min_friendly"]):
				return 0.0
			return float(bp["value"])
		"recall", "advocate", "nightsoul":
			# 回手 / 护持 / 夜魂传递：都是「往一个大单位身上叠」的，得有单位
			if _friendly_count(battle, owner) <= 0:
				return 0.0
			return float(es["recall_advocate_nightsoul"]["value"])
		"mark", "siphon", "purge":
			# 标记 / 汲取 / 驱散：纯针对敌方单位的，没对方单位就是废牌
			if _enemy_unit_count(battle, owner) <= 0:
				return 0.0
			return float(es["mark_siphon_purge"]["value"])
		"push_back":
			if _enemy_unit_count(battle, owner) <= 0:
				return 0.0
			return float(es["push_back"]["value"])
		"mill":
			# 磨牌：对手牌库还有牌才有意义（没有 deck 信息就保守给低分）
			return float(es["mill"]["value"])
		"add_card", "tutor_high", "intel_pick", "swap_hand", "akasha":
			# 抽/找牌类：手牌不挤才值
			var ds: Dictionary = es["draw_search"]
			if battle._hand_of(owner).size() >= int(ds["hand_limit"]):
				return 0.0
			return float(ds["value"])
		"equip":
			if _friendly_count(battle, owner) <= 0:
				return 0.0
			# 装备槽满了就别再挑装备牌 → core 的 add_equip 会拒（返回 false），
			# 被拒一次就被计进 ai_rejected、这一段 order 阶段也白过。
			if (battle.equips.get(owner, []) as Array).size() >= int(battle.EQUIP_SLOTS):
				return 0.0
			return float(es["equip"]["value"])
		"reset_action":
			# 重置行动 = 让一个已出手的单位再打一次，价值极高
			if _friendly_count(battle, owner) <= 0:
				return 0.0
			return float(es["reset_action"]["value"])
		"summon":
			if battle.board.first_empty_unit_slot(str(battle._line_of(owner))) == -1:
				return 0.0
			return float(es["summon"]["value"])
		_:
			return float(es["default"]["value"])


## 给"一条特效"挑目标（技能 / 指令卡共用）。
func _pick_effect_target(battle, owner: String, e: Dictionary) -> Unit:
	if str(e.get("scope", "")) == "enemy_unit":
		return _pick_damage_target(battle, owner, int(e.get("value", 0)))
	return _pick_friendly_target(battle, owner)


# ================================================================ 阶段选择：部署

func _pick_deploy(battle, owner: String, prof: String) -> Dictionary:
	var line := str(battle._line_of(owner))
	if battle.board.first_empty_unit_slot(line) == -1:
		return {}
	var energy: int = battle._energy_of(owner)
	# 部署也要给「场上已经能动的那几个」留出攻击/移动的钱，否则就是
	# 「铺场铺到满、全员站着看」—— 新兵进门当回合本来就不能动（block_actions），
	# 拿它的成本去换老兵的出手权永远是亏的。场上没人能动时 reserve = 0，不影响出兵。
	var reserve := _reserve_for_combat(battle, owner)
	var best: Card = null
	var best_sc := -1e9
	for c in battle._hand_of(owner):
		var card: Card = c
		if card == null or str(card.type) != "unit":
			continue
		if int(card.cost) > energy:
			continue
		if int(card.cost) > energy - reserve:
			continue
		var sc := _deploy_score(battle, owner, card, prof)
		if sc > best_sc:
			best_sc = sc
			best = card
	if best == null:
		return {}
	# 控制的「憋牌」：手上还有只贵 1~2 费、且更厚的大件 → 这回合先忍一手。
	# 这是控制与中速最直观的区别（前 20 步序列立刻不同）。
	if prof == "control" and _should_hold_deploy(battle, owner, best, energy):
		return {}
	return {"action": "deploy", "card": best}


## 控制的「憋牌」——**这是最容易写出 bug 的一段**，三条硬约束缺一不可：
##
##   ① 场上必须有 2 个以上单位才允许憋。空场还憋牌 = 白送回合，实测把控制侧
##      打成「整局只上一个兵」（手牌攒到上限、每回合摸到的牌全被丢弃）。
##   ② 要等的那张必须是**真升级**（防御至少 +2）。原版只判「费用在 +1~+2 之内」，
##      于是手里两张大牌互相「等对方」，谁都不上场。
##   ③ 手牌摸到上限（9 张）时**禁止**憋牌。手牌一满就开始丢牌，越憋越亏 ——
##      这条是 40 局平衡里「敌方整局不出兵」的直接原因。
func _should_hold_deploy(battle, owner: String, chosen: Card, energy: int) -> bool:
	var hw: Dictionary = _weights()["deploy"]["hold"]
	if int(chosen.cost) >= energy:
		return false
	if energy < int(hw["min_energy"]):
		return false
	if _friendly_count(battle, owner) < int(hw["min_friendly"]):
		return false
	if battle._hand_of(owner).size() >= Battle.MAX_HAND - 1:
		return false
	for c in battle._hand_of(owner):
		var card: Card = c
		if card == null or str(card.type) != "unit":
			continue
		if int(card.cost) <= energy:
			continue
		if int(card.cost) > energy + int(hw["max_cost_over"]):
			continue
		if int(card.defense) < int(chosen.defense) + int(hw["min_defense_gain"]):
			continue
		return true
	return false


func _deploy_score(battle, owner: String, card: Card, prof: String) -> float:
	var cost := float(card.cost)
	var atk := float(card.attack)
	var def := float(card.defense)
	var s := 0.0
	var ds: Dictionary = _weights()["deploy"]["score"]
	match prof:
		"aggressive":
			# 快攻：越便宜越好，攻击力权重最高（铺得开才压得住）
			var ag: Dictionary = ds["aggressive"]
			s = float(ag["base"]) + cost * float(ag["cost_weight"]) + atk * float(ag["attack_weight"]) + def * float(ag["defense_weight"])
			if card.keywords.has("blitz"):
				s += float(ag["blitz_bonus"])
		"midrange":
			# 中速：贴曲线（贴近本回合能量的前 4 点），攻防均衡
			var mi: Dictionary = ds["midrange"]
			var curve := minf(float(mi["curve_cap"]), float(battle._energy_of(owner)))
			s = float(mi["base"]) + atk * float(mi["attack_weight"]) + def * float(mi["defense_weight"]) \
				+ absf(cost - curve) * float(mi["curve_weight"])
		"control":
			# 控制：厚（防御）> 贵，守护额外加分
			var co: Dictionary = ds["control"]
			s = def * float(co["defense_weight"]) + atk * float(co["attack_weight"]) + cost * float(co["cost_weight"])
			if card.keywords.has("guard"):
				s += float(co["guard_bonus"])
		"combo":
			# 组合技：带特效的单位优先（能力 = 反应/增益的载体），本国元素加分
			var cb: Dictionary = ds["combo"]
			s = float(cb["base"]) + atk * float(cb["attack_weight"]) + def * float(cb["defense_weight"])
			if card.abilities.size() > 0:
				s += float(cb["ability_bonus"])
			var el := str(card.element)
			if el != "" and el == _nation_element(battle, owner):
				s += float(cb["nation_element_bonus"])
			elif el != "" and el != Element.NONE:
				s += float(cb["other_element_bonus"])
			# 【组合技的独占判据：能凑反应的元素】2026-12-13 加。
			# 为什么必须加：中速与组合技的评分函数在真实牌组上会**完全同序**，
			# 于是前 20 个动作一模一样，`tools/ai_profile_check.gd` 的
			# 「5 个 profile 两两不同」直接红（实测 midrange == combo）。
			# 真正的流派差异不该靠调权重凑 —— 组合技的定义就是「凑同线多元素打反应」，
			# 所以给它一条别人没有的判据：这张卡的元素能否和「手牌里的其他卡」或
			# 「场上友军 / 敌方附着」触发一条真实反应（查 ReactionTable，不写死元素表）。
			# 手牌那一半是关键：开局场上没人，只查棋盘的话五个 profile 前几步仍然同序。
			if el != "" and el != Element.NONE and battle.reaction_table != null:
				var react_targets := 0
				# (a) 手牌里能和它配对打反应的其它卡（含指令卡的元素）
				for c2 in battle._hand_of(owner):
					var card2: Card = c2
					if card2 == null or card2 == card:
						continue
					var el2 := str(card2.element)
					if el2 != "" and el2 != Element.NONE and el2 != el \
							and battle.reaction_table.has_reaction(el, el2):
						react_targets += 1
				# (b) 场上友军的元素
				for u in battle.units_on_board(owner):
					if u == null or u.hp <= 0 or u.is_hq:
						continue
					var uel := str(u.element)
					if uel != "" and uel != Element.NONE and uel != el \
							and battle.reaction_table.has_reaction(el, uel):
						react_targets += 1
				# (c) 敌方身上的元素附着（附着才是真正能引爆的那一半）
				for line in Board.LINES:
					for t in battle.board.units_in(str(line)):
						if t == null or t.owner == owner:
							continue
						for a in t.auras:
							var ael := str(a.get("element", ""))
							if ael != "" and ael != Element.NONE \
									and battle.reaction_table.has_reaction(el, ael):
								react_targets += 1
				s += minf(float(cb["reaction_cap"]), float(react_targets) * float(cb["reaction_step"]))
		"reactive":
			# 反击：护住场面第一位，守护/高防单位优先
			var re: Dictionary = ds["reactive"]
			s = def * float(re["defense_weight"]) + atk * float(re["attack_weight"]) + cost * float(re["cost_weight"])
			if card.keywords.has("guard"):
				s += float(re["guard_bonus"])
		_:
			var df: Dictionary = ds["default"]
			s = float(df["base"]) + atk * float(df["attack_weight"]) + def * float(df["defense_weight"]) + cost * float(df["cost_weight"])
	return s


# ================================================================ 阶段选择：场地 / 反制

## 场地：每回合至少尝试 1 张（槽满 / 没钱 / 快攻要留钱铺兵 除外）。
func _pick_field(battle, owner: String, prof: String, usage: Dictionary) -> Dictionary:
	var w: Dictionary = _weights()
	if int(usage.get("fields", 0)) >= int(w["limits"]["field_cap"]):
		return {}
	var side: Array = battle.fields.get(owner, [])
	if side.size() >= int(battle.FIELD_SLOTS):
		return {}
	var meta: Dictionary = PROFILE_META.get(prof, {})
	var min_energy := int(meta.get("field_min", w["profile_fallbacks"]["field_min"]))
	var energy: int = battle._energy_of(owner)
	if energy < min_energy:
		return {}
	var best: Card = null
	for c in battle._hand_of(owner):
		var card: Card = c
		if card == null or str(card.type) != "field":
			continue
		if int(card.cost) > energy:
			continue
		# 场地要留够打仗的钱（场地是「长期收益」，不能抢当回合的攻击）
		if _spare_after(battle, owner, int(card.cost)) < 0:
			continue
		# 快攻只铺「不亏节奏」的场地：付完还得剩至少 2 费去铺兵
		if prof == "aggressive" and energy - int(card.cost) < int(w["field"]["aggressive_keep_energy"]):
			continue
		if best == null or int(card.cost) < int(best.cost):
			best = card
	if best == null:
		return {}
	return {"action": "field", "card": best}


## 本半回合还要留给「攻击 / 移动」的能量。
##
## 【为什么必须有这道闸】Kredit 是双方共用的同一份预算：部署、指令、场地、技能、
## 攻击、移动全都从 _energy_of 里扣。ACTION_ORDER 把攻击/移动排在最后，于是
## 「先把手牌打光」就等于「把打仗的钱花光」—— 实测带真实总部/国情时，
## 10 局里全队只打出 3 次攻击（无总部时是 67 次），整局伤害全来自指令卡，
## 单位站在场上当观众。这不是强度问题，是**顺序**问题。
##
## 预留量的算法：数一遍「这一回合还有单位能动」并按其 operation_cost 累加，
## 上限 4 点（再多就过度保守，等于不让人打牌）。只在「确实有能动的单位」时才留，
## 空场或单位都已动过 → 返回 0，牌该打就打。
func _reserve_for_combat(battle, owner: String) -> int:
	var rw: Dictionary = _weights()["reserve"]
	var cap := int(rw["max"])
	var min_per_unit := int(rw["min_per_unit"])
	var need := 0
	for u in battle.units_on_board(owner):
		if u == null or u.is_hq or u.hp <= 0:
			continue
		if not (u.can_attack() or u.can_move()):
			continue
		if battle.legal_attacks(u).is_empty() and battle.legal_moves(u).is_empty():
			continue
		need += maxi(min_per_unit, int(u.operation_cost))
		if need >= cap:
			return cap
	return mini(need, cap)


## 付掉 pay 之后还剩多少「能打仗」的钱。return <= 0 表示这一笔会挤掉战斗 → 别打。
func _spare_after(battle, owner: String, pay: int) -> int:
	return int(battle._energy_of(owner)) - pay - _reserve_for_combat(battle, owner)


## 反制牌：reactive 必埋（chance = 1.0），别的 profile 按概率埋。
## 只在「能量明显富余」时埋 —— 避免把出兵的钱压在赌注上。
func _pick_counter(battle, owner: String, prof: String, usage: Dictionary) -> Dictionary:
	var w: Dictionary = _weights()
	if int(usage.get("counters", 0)) >= int(w["limits"]["counter_cap"]):
		return {}
	var side: Array = battle.counters.get(owner, [])
	if side.size() >= int(battle.COUNTER_SLOTS):
		return {}
	var meta: Dictionary = PROFILE_META.get(prof, {})
	var chance := float(meta.get("counter_chance", w["profile_fallbacks"]["counter_chance"]))
	if _rng.randf() > chance:
		return {}
	for c in battle._hand_of(owner):
		var card: Card = c
		if card == null or str(card.type) != "counter":
			continue
		var pay := int(battle.cost_of_order(card, owner))
		if battle._energy_of(owner) - pay < int(w["counter"]["min_energy_after"]):
			continue
		if _spare_after(battle, owner, pay) < 0:
			continue
		return {"action": "counter", "card": card}
	return {}


# ================================================================ 阶段选择：指令

func _pick_order(battle, owner: String, prof: String, usage: Dictionary) -> Dictionary:
	var w: Dictionary = _weights()
	var meta: Dictionary = PROFILE_META.get(prof, {})
	if int(usage.get("orders", 0)) >= int(meta.get("order_cap", w["profile_fallbacks"]["order_cap"])):
		return {}
	var energy: int = battle._energy_of(owner)
	var best: Card = null
	var best_sc := 0.0
	for c in battle._hand_of(owner):
		var card: Card = c
		if card == null or str(card.type) != "order":
			continue
		var pay := int(battle.cost_of_order(card, owner))
		if pay > energy:
			continue
		# 打的这张不能把「这回合还得打仗」的钱挤掉（见 _reserve_for_combat）。
		if _spare_after(battle, owner, pay) < 0:
			continue
		var sc := _order_score(battle, owner, prof, card)
		if sc <= 0.0:
			continue
		# 同分时便宜的优先（省下来的钱还能再打一张）
		sc -= float(pay) * float(w["order"]["cost_penalty"])
		if sc > best_sc:
			best_sc = sc
			best = card
	if best == null:
		return {}
	var tgt: Unit = null
	if bool(battle._order_needs_target(best)):
		tgt = pick_order_target(battle, best, owner)
		if tgt == null:
			return {}
	return {"action": "order", "card": best, "target": tgt}


## 给一张指令卡挑目标（battle 的 AI 指令路径最终也走这里）。
func pick_order_target(battle, card: Card, owner: String) -> Unit:
	if card == null or battle == null:
		return null
	var e: Dictionary = battle.effect_engine.get_effect(str(card.effect))
	if not e.is_empty():
		var scope := str(e.get("scope", ""))
		if scope == "enemy_unit":
			return _pick_damage_target(battle, owner, int(e.get("value", card.power)))
		if scope in ["friendly_unit", "ally_unit"]:
			return _pick_friendly_target(battle, owner)
	# 老式卡（没有 effect 字段）：按 kind / target 判
	match str(card.kind):
		"damage", "suppress", "bounce", "execute":
			return _pick_damage_target(battle, owner, int(card.power))
		"heal", "shield", "stat_mod", "buff":
			if str(card.target) == "enemy":
				return _pick_damage_target(battle, owner, int(card.power))
			return _pick_friendly_target(battle, owner)
	return null


## 指令卡值不值。返回 <= 0 = 现在不打。
func _order_score(battle, owner: String, prof: String, card: Card) -> float:
	var e: Dictionary = battle.effect_engine.get_effect(str(card.effect))
	var kind := str(card.kind)
	var scope := ""
	var value := int(card.power)
	var stat := ""
	if not e.is_empty():
		kind = str(e.get("kind", kind))
		scope = str(e.get("scope", ""))
		value = int(e.get("value", value))
		stat = str(e.get("stat", ""))
	var enemy_units := _enemy_unit_count(battle, owner)
	var friendly_units := _friendly_count(battle, owner)
	var hand_size: int = battle._hand_of(owner).size()
	var ehq: Unit = battle._opposite_hq(owner)
	var ehq_ratio := 1.0
	if ehq != null and ehq.max_hp > 0:
		ehq_ratio = float(ehq.hp) / float(ehq.max_hp)

	var os: Dictionary = _weights()["order"]["score"]
	match kind:
		"damage":
			var dmg: Dictionary = os["damage"]
			if scope == "all_enemy":
				# 清场牌：对面至少 2 个单位才值
				var aoe: Dictionary = dmg["aoe"]
				if enemy_units < int(aoe["min_targets"]):
					return 0.0
				return float(aoe["base"]) + float(value) * float(enemy_units) * float(aoe["value_per_target"])
			if scope == "enemy_hq":
				# 打脸牌：只在「能收尾」或「快攻且总部已残」时用（理由见 _should_press_hq）
				if ehq == null:
					return 0.0
				var hqd: Dictionary = dmg["enemy_hq"]
				if ehq.hp <= value:
					return float(hqd["lethal"])
				if prof == "aggressive" and ehq_ratio <= float(hqd["aggressive_ratio"]):
					return float(hqd["aggressive_base"]) + float(value)
				return 0.0
			# 【§43.A.1 规则 3】场上一个可打单位都没有时，打敌方总部 ——
			# 否则 AI 手里永远有火球打不出去（tests/ai_order_test.gd [1] 就是测这个）。
			if enemy_units <= 0:
				var hq0: Unit = battle._opposite_hq(owner)
				if hq0 == null or hq0.hp <= 0:
					return 0.0
				var nu: Dictionary = dmg["no_units"]
				if hq0.hp <= value:
					return float(nu["lethal"])
				return float(nu["base"]) + float(value)
			var tgt := _pick_damage_target(battle, owner, value)
			if tgt == null:
				return 0.0
			var one: Dictionary = dmg["single"]
			var s := float(one["base"]) + float(value)
			if not tgt.is_hq and tgt.hp <= value:
				s += float(one["lethal_bonus"])
			s += float((one["profile_bonus"] as Dictionary).get(prof, 0.0))
			return s
		"execute":
			if _pick_damage_target(battle, owner, value) == null:
				return 0.0
			return float(os["execute"]["value"])
		"suppress", "bounce", "seal":
			if enemy_units <= 0:
				return 0.0
			var sup: Dictionary = os["suppress_bounce_seal"]
			var ss := float(sup["base"])
			ss += float((sup["profile_bonus"] as Dictionary).get(prof, 0.0))
			return ss
		"heal":
			var heal: Dictionary = os["heal"]
			if scope == "all_friendly" or scope == "friendly_hq":
				var hg: Dictionary = heal["group"]
				var lost := _friendly_lost_hp(battle, owner)
				if lost <= 0 and ehq_ratio > float(hg["safe_hq_ratio"]):
					return 0.0
				return float(hg["base"]) + float(value) * float(hg["value_mult"])
			if not _has_damaged_friendly(battle, owner):
				return 0.0
			var hsg: Dictionary = heal["single"]
			var hs := float(hsg["base"]) + float(value) * float(hsg["value_mult"])
			hs += float((hsg["profile_bonus"] as Dictionary).get(prof, 0.0))
			return hs
		"shield":
			if friendly_units <= 0:
				return 0.0
			var shd: Dictionary = os["shield"]
			var shs := float(shd["base"]) + float(value) * float(shd["value_mult"])
			shs += float((shd["profile_bonus"] as Dictionary).get(prof, 0.0))
			return shs
		"draw":
			# 任务 4：手牌少于 3 张才优先抽牌
			var dr: Dictionary = os["draw"]
			if hand_size >= int(dr["hand_max"]):
				return 0.0
			if hand_size < int(dr["low_hand"]):
				return float(dr["low_hand_base"]) + float(value)
			return float(dr["normal"])
		"ramp":
			return float(os["ramp"]["base"]) + float(value)
		"stat_mod", "buff":
			if friendly_units <= 0:
				return 0.0
			var sm: Dictionary = os["stat_mod_buff"]
			if stat == "attack" or stat == "":
				var ms := float(sm["attack_base"]) + float(value) * float(sm["attack_value_mult"])
				ms += float((sm["profile_bonus"] as Dictionary).get(prof, 0.0))
				return ms
			return float(sm["other_stat"])
		"summon":
			return float(os["summon"]["value"])
		"reduce_damage", "smoke", "taunt":
			var rd: Dictionary = os["reduce_damage_smoke_taunt"]
			return float((rd["by_profile"] as Dictionary).get(prof, float(rd["default"])))
		_:
			return float(os["default"]["value"])


# ================================================================ 阶段选择：移动 / 攻击

## 前压：支援线 → 前线（只有这一种移动，且敌方占着前线时不能动）。
func _pick_move(battle, owner: String, prof: String) -> Dictionary:
	if battle.board.has_unit_of("front") == str(battle._opposite(owner)):
		return {}
	var w: Dictionary = _weights()
	var meta: Dictionary = PROFILE_META.get(prof, {})
	var front_max := int(meta.get("move_front_max", w["profile_fallbacks"]["move_front_max"]))
	var own_front := 0
	for u in battle.board.units_in("front"):
		if u != null and u.owner == owner and not u.is_hq:
			own_front += 1
	if own_front >= front_max:
		return {}
	if _friendly_count(battle, owner) < int(meta.get("move_min_units", w["profile_fallbacks"]["move_min_units"])):
		return {}
	var energy: int = battle._energy_of(owner)
	var best: Unit = null
	var best_sc := -1e9
	for u in battle.board.ordered_units_in(str(battle._support_of(owner))):
		if u == null or u.is_hq or u.hp <= 0:
			continue
		if not u.can_move():
			continue
		if int(u.operation_cost) > energy:
			continue
		var moves: Array = battle.legal_moves(u)
		if moves.is_empty():
			continue
		var sc := _move_score(battle, owner, u, prof)
		if sc > best_sc:
			best_sc = sc
			best = u
	if best == null:
		return {}
	var mvs: Array = battle.legal_moves(best)
	if mvs.is_empty():
		return {}
	return {"action": "move", "unit": best, "index": int((mvs[0] as Array)[1])}


func _move_score(battle, owner: String, u: Unit, prof: String) -> float:
	var atk := float(battle.stat_of(u, "attack"))
	var def := float(u.hp)
	var ms: Dictionary = _weights()["move"]["score"]
	match prof:
		"aggressive":
			var ag: Dictionary = ms["aggressive"]
			return atk * float(ag["attack_weight"]) + float(battle.stat_of(u, "attack")) * float(ag["attack_stat_weight"])
		"midrange":
			var mi: Dictionary = ms["midrange"]
			return atk * float(mi["attack_weight"]) + def * float(mi["hp_weight"])
		"control":
			# 控制：让最厚的先上去顶，脆的输出留在后面
			var co: Dictionary = ms["control"]
			return def * float(co["hp_weight"]) + atk * float(co["attack_weight"])
		"combo":
			# 组合技：优先把「和现有前线元素不同」的单位推上去，凑同线多元素
			var cb: Dictionary = ms["combo"]
			var s := atk * float(cb["attack_weight"]) + def * float(cb["hp_weight"])
			var my_el := str(u.element)
			if my_el != "" and my_el != Element.NONE:
				for f in battle.board.units_in("front"):
					var fu: Unit = f
					if fu != null and fu.owner == owner and not fu.is_hq:
						if str(fu.element) == my_el:
							s += float(cb["same_element_penalty"])
						else:
							s += float(cb["different_element_bonus"])
			return s
		"reactive":
			var re: Dictionary = ms["reactive"]
			var rs := def * float(re["hp_weight"])
			if u.is_guard() or u.has_taunt():
				rs += float(re["guard_taunt_bonus"])
			return rs
		_:
			var df: Dictionary = ms["default"]
			return atk * float(df["attack_weight"]) + def * float(df["hp_weight"])


func _pick_attack(battle, owner: String, prof: String) -> Dictionary:
	var best: Dictionary = {}
	var best_sc := -1e9
	for u in battle.units_on_board(owner):
		if u == null or u.is_hq or u.hp <= 0:
			continue
		if _failed_attackers.has(u.get_instance_id()):
			continue
		var cands := ordered_attack_candidates(battle, u, owner)
		if cands.is_empty():
			continue
		var tgt: Unit = cands[0]
		var sc := _attack_value(battle, owner, prof, u, tgt)
		if sc > best_sc:
			best_sc = sc
			best = {"action": "attack", "attacker": u, "target": tgt}
	return best


func _attack_value(battle, owner: String, prof: String, attacker: Unit, target: Unit) -> float:
	var w: Dictionary = _weights()["attack"]["value"]
	var dmg := _est_damage(battle, attacker, target)
	var s := float(dmg) * float(w["base_damage_weight"])
	if target.is_hq:
		if dmg >= target.hp:
			return float(w["lethal_hq"])
		# 打不死总部的攻击**不加成**：它不换掉任何单位，还要吃反击。
		# 只有当 _should_press_hq 判定该打脸时（④），候选序列里才会有总部排第一。
		s = float(dmg) * float(w["hq_damage_weight"])
		s *= float((w["hq_damage_mult"] as Dictionary).get(prof, 1.0))
	elif dmg >= target.hp:
		s += float(w["lethal_unit_bonus"])
	# 反击风险：control / reactive 不愿意用残血单位去换
	var risk := 0.0
	if not target.is_hq and not battle.no_counter(attacker, target):
		var rw: Dictionary = w["risk"]
		var back: int = battle.stat_of(target, "attack")
		if back >= attacker.hp:
			risk = float((rw["lethal_risk"] as Dictionary).get(prof, 0.0))
		elif float(back) >= float(attacker.hp) * float(rw["chip_threshold"]):
			risk = float((rw["chip_risk"] as Dictionary).get(prof, 0.0))
	s -= risk
	# 快攻：能打总部就优先打总部
	if target.is_hq:
		s += float((w["hq_press_bonus"] as Dictionary).get(prof, 0.0))
	return s


# ================================================================ 目标评估

func _est_damage(battle, attacker: Unit, target: Unit) -> int:
	if battle == null or attacker == null or target == null:
		return 0
	var d: Dictionary = battle.compute_damage(
		battle.stat_of(attacker, "attack"), str(attacker.element), target)
	if bool(d.get("immune", false)):
		return 0
	var red: int = int(battle.effect_engine.damage_reduction(target)) \
		+ int(battle._keyword_damage_reduction(target)) \
		+ int(battle._field_damage_reduction(str(target.owner)))
	return maxi(0, int(d.get("damage", 0)) - red)


## 威胁分：攻击力高、有主动技能、身上附着能被我们引爆、带守护/守域。
func _threat(battle, u: Unit, owner: String, attacker: Unit) -> float:
	var atk := int(battle.stat_of(u, "attack"))
	var tw: Dictionary = _weights()["attack"]["threat"]
	var s := float(atk) * float(tw["attack_weight"]) + float(u.hp) * float(tw["hp_weight"])
	if atk >= int(tw["high_attack_threshold"]):
		s += float(tw["high_attack_bonus"])
	for sk in battle.active_skills_of(u):
		if bool(sk.get("ready", false)):
			s += float(tw["ready_skill_bonus"])
			break
	if u.is_guard():
		s += float(tw["guard_bonus"])
	if u.has_taunt():
		s += float(tw["taunt_bonus"])
	if attacker != null and battle.reaction_table != null:
		var my_el := str(attacker.element)
		for a in u.auras:
			if typeof(a) != TYPE_DICTIONARY:
				continue
			var ae := str(a.get("element", ""))
			if ae == "" or ae == Element.NONE:
				continue
			if battle.reaction_table.has_reaction(ae, my_el):
				s += float(tw["reactive_aura_bonus"])
				break
	return s


func _sort_by_threat(battle, arr: Array, owner: String) -> Array:
	var rest := arr.duplicate()
	var out: Array = []
	while not rest.is_empty():
		var best: Unit = null
		var best_sc := -1e9
		var best_i := 0
		for i in range(rest.size()):
			var u: Unit = rest[i]
			if u == null:
				continue
			var sc := _threat(battle, u, owner, null)
			if sc > best_sc:
				best_sc = sc
				best = u
				best_i = i
		if best == null:
			break
		out.append(best)
		rest.remove_at(best_i)
	return out


## 该不该打脸（ordered_attack_candidates 的 ④ 与 rank_attack_targets 共用同一套判据）。
##
## 【为什么这里必须收得很紧】前线是**双方共用**的一条线（Board.LINES = 
## ["enemy_support", "front", "player_support"]），谁先站上去谁就把它锁住：
## 站住前线的一方可以直接打到对面总部，被挡在支援线的一方只能回头啃前线的兵。
## 而每个「回合」里玩家总是先动（_begin_turn 把 turn_owner 交回 player），
## 于是玩家天然更容易抢到前线 —— 实测半回合采样：玩家占前线 52 次 / 敌方 21 次。
## 结论：「一有机会就冲脸」这条策略在结构上对玩家侧更有利，AI 越爱打脸，
## 玩家胜率越高（实测从 47.5% 一路顶到 72.5%）。
## 所以这里只留「确定性收益」的四种情形，其余一律先处理场上单位。
func _should_press_hq(battle, owner: String, prof: String) -> bool:
	var ehq: Unit = battle._opposite_hq(owner)
	if ehq == null or ehq.hp <= 0:
		return false
	var pw: Dictionary = _weights()["attack"]["press_hq"]
	var foe_n := _enemy_unit_count(battle, owner)
	# ① 对面场上已经没人了 —— 只能打脸
	if foe_n <= 0:
		return true
	# ② 本轮齐射就能收尾（数所有还能出手的单位，不只是这一个）
	var reach := 0
	for u in battle.units_on_board(owner):
		if u == null or u.is_hq or u.hp <= 0:
			continue
		if not battle.legal_attacks(u).has(ehq):
			continue
		reach += _est_damage(battle, u, ehq)
	if reach >= ehq.hp:
		return true
	var ratio := 1.0
	if ehq.max_hp > 0:
		ratio = float(ehq.hp) / float(ehq.max_hp)
	# ③ 总部已经很残（≤ 1/4）—— 收了
	if ratio <= float(pw["low_hq_ratio"]):
		return true
	# ④ 快攻：总部残到 45% 以下就压（快攻的意义就是不拖后期）
	if prof == "aggressive" and ratio <= float(pw["aggressive_hq_ratio"]) \
			and foe_n <= int(pw["aggressive_max_enemy_units"]):
		return true
	# ⑤ **僵局破解**：我方独占前线，但对面没有任何一个单位是这回合能打死的。
	# 这时打兵只是互相蹭血，谁都不掉总部 —— 实测纯单位牌组两方就这样耗到 17 回合
	# 疲劳判负（双方总部全程 20/20 满血）。这种情况必须压脸，否则对局没有胜负手。
	# 判据收得很死：必须「独占前线」（不是共有）且「打不出卡差」，不满足就不压。
	if _holds_front_alone(battle, owner) and not _can_kill_any_unit(battle, owner):
		return true
	# ⑥ **断抽就只能抢**：牌库已经抽空 = 以后每回合净吃疲劳伤害，场面优势不再复利。
	# 这时候还跟对面换兵就是慢性自杀，唯一的赢法是把总部打穿 —— 必须抢脸。
	if battle._deck_of(owner).is_empty():
		return true
	return false


## 前线是不是我方独占（有我的单位、且没有任何敌方单位）。
func _holds_front_alone(battle, owner: String) -> bool:
	var mine := 0
	for u in battle.board.units_in("front"):
		if u == null:
			continue
		if u.owner != owner:
			return false
		mine += 1
	return mine > 0


## 这一回合我方有没有可能打死对面任何一个单位（含技能/指令已经用完的情况也照算 —— 
## 这里只回答「场上单位直接攻击能不能换掉一个」）。
func _can_kill_any_unit(battle, owner: String) -> bool:
	for u in battle.units_on_board(owner):
		if u == null or u.is_hq or u.hp <= 0 or not u.can_attack():
			continue
		for t in battle.legal_attacks(u):
			if t == null or t.is_hq or t.hp <= 0:
				continue
			if _est_damage(battle, u, t) >= t.hp:
				return true
	return false


# ================================================================ 小工具

func _leak(prof: String, phase: String) -> bool:
	if not LEAK_PHASES.has(phase):
		return false
	var meta: Dictionary = PROFILE_META.get(prof, {})
	var p := float(meta.get("leak", _weights()["profile_fallbacks"]["leak"]))
	if p <= 0.0:
		return false
	return _rng.randf() < p


func _pick_damage_target(battle, owner: String, value: int) -> Unit:
	var foe := str(battle._opposite(owner))
	var best: Unit = null
	var best_sc := -1e9
	var dw: Dictionary = _weights()["attack"]["damage_target"]
	for u in battle.units_on_board(foe):
		if u == null or u.hp <= 0:
			continue
		var sc := 0.0
		if u.is_hq:
			sc = float(dw["hq_base"])
			if u.hp <= value:
				sc = float(dw["hq_lethal"])        # 技能/指令能直接收掉总部
			elif float(u.hp) / float(maxi(1, u.max_hp)) <= float(dw["hq_low_ratio"]):
				sc = float(dw["hq_low_score"])
		else:
			sc = float(dw["unit_base"]) + _threat(battle, u, owner, null)
			if u.hp <= value:
				sc += float(dw["unit_lethal_bonus"])       # 能打死 = 赚卡差
			if u.has_taunt():
				sc += float(dw["unit_taunt_bonus"])
		if sc > best_sc:
			best_sc = sc
			best = u
	return best


func _pick_friendly_target(battle, owner: String) -> Unit:
	var best: Unit = null
	var best_gap := -1
	for u in battle.units_on_board(owner):
		if u == null or u.hp <= 0 or u.is_hq:
			continue
		var gap := int(u.max_hp) - int(u.hp)
		if gap > best_gap:
			best_gap = gap
			best = u
	if best != null:
		return best
	for u in battle.units_on_board(owner):
		if u != null and u.hp > 0 and not u.is_hq:
			return u
	return null


func _has_damaged_friendly(battle, owner: String) -> bool:
	for u in battle.units_on_board(owner):
		if u == null or u.hp <= 0 or u.is_hq:
			continue
		if int(u.hp) < int(u.max_hp):
			return true
	return false


func _friendly_lost_hp(battle, owner: String) -> int:
	var lost := 0
	for u in battle.units_on_board(owner):
		if u == null or u.hp <= 0 or u.is_hq:
			continue
		lost += maxi(0, int(u.max_hp) - int(u.hp))
	return lost


func _friendly_count(battle, owner: String) -> int:
	var n := 0
	for u in battle.units_on_board(owner):
		if u != null and u.hp > 0 and not u.is_hq:
			n += 1
	return n


func _enemy_unit_count(battle, owner: String) -> int:
	var n := 0
	for u in battle.units_on_board(str(battle._opposite(owner))):
		if u != null and u.hp > 0 and not u.is_hq:
			n += 1
	return n


func _nation_element(battle, owner: String) -> String:
	if battle == null or battle.nation_table == null:
		return ""
	var nid := str(battle.nation_id.get(owner, ""))
	if nid == "":
		return ""
	var n: Dictionary = battle.nation_table.get_nation(nid)
	if n.is_empty():
		return ""
	return str(n.get("element", ""))


## 开战时的整副牌快照：手牌 + 牌库 + 弃牌堆（第一次决策时抓一次）。
## 用快照而不是现查：牌库越打越薄，特征会漂 —— profile 中途换人格是最糟的体验。
func _deck_cards(battle, owner: String) -> Array:
	if _snapshot.has(owner):
		return _snapshot[owner]
	var out: Array = []
	if battle == null:
		return out
	for src in [battle._hand_of(owner), battle._deck_of(owner), battle._discard_of(owner)]:
		for c in src:
			out.append(c)
	_snapshot[owner] = out
	return out


## enemies.json 里该敌人的 ai_profile（按 nation 匹配；三关国家互不相同）。
func _profile_from_enemy_table(battle, owner: String) -> String:
	if owner != "enemy" or battle == null:
		return ""
	var nation := str(battle.nation_id.get("enemy", ""))
	if nation == "":
		return ""
	if not _enemy_rows_loaded:
		_enemy_rows_loaded = true
		var data: Dictionary = DataLoader.load_json("res://data/tables/enemies.json")
		var rows = data.get("enemies", [])
		if typeof(rows) == TYPE_ARRAY:
			_enemy_rows = rows
	for r in _enemy_rows:
		if typeof(r) != TYPE_DICTIONARY:
			continue
		if str(r.get("nation", "")) != nation:
			continue
		var p := str(r.get("ai_profile", ""))
		if p != "" and PROFILE_META.has(p):
			return p
	return ""
