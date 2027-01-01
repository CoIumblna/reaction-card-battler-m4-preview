class_name EffectKinds
extends RefCounted
## 特效数据契约的**唯一权威清单**：kind（效果种类）/ trigger（触发时机）/ scope（作用域）。
##
## 【为什么要有这个文件】这三张表以前在 tools/card_lib.gd（制作工具的库）和
## tools/validate_data.gd（数据校验器）里各抄一份，battle.gd 的 match 再实现一份。
## 抄 N 份的坏处：加一种 kind 要改好几处，漏一处就是「数据能过检、引擎不认」或
## 「引擎认、校验器报错」的静默漂移。
## 现在清单只在这里写一份：CardLib.EFFECT_* / validate_data.EFFECT_* 都是 const 引用它。
##
## 改这里的规矩（加/删一种 kind）：
##   1. 本文件 KINDS 加名字（排序随意，但别删旧名字 —— 旧数据会引用它）；
##   2. src/core/effect_rules.gd 的注册表（KIND_GLOBAL_HANDLERS / KIND_TARGET_HANDLERS）
##      加一条 kind → `_apply_kind_<kind>` handler（真实现）；第二十七轮起 `_apply_one_effect`
##      不再是一个大 match，只做查表分派；
##      触发派发处（on_enter_front 等）若该 kind 有特殊时机也要同步；
##   3. docs/新特效设计.md 记一笔；
##   4. tests/effect_kinds_test.gd / kind_registry_test.gd 会检查「KINDS 里每个 kind 在 core 源文本里有分支、注册表覆盖它」。
##
## 注意：validate_data.gd 里的 `STATUS_EFFECT_KINDS`（statuses.json 的 effects[].kind：
## dot / disable / status / aura ...）是**状态效果**的种类，和这里的 effect kind 是两套东西。

const KINDS: Array[String] = [
	"stat_mod", "reduce_damage", "deny_draw", "damage", "heal",
	"draw", "add_card", "no_counter", "forbid_move", "shield",
	"suppress", "ramp", "mill", "bounce", "execute",
	"splash", "summon", "bulwark", "seal", "advocate",
	"mark", "verdict", "sacrifice", "reset_action", "smoke",
	"insight", "akasha", "tutor_high", "resurrect", "recall",
	"swap_hand", "tutor_type", "nightsoul", "equip", "intel_pick",
	"taunt", "drain", "element_shift", "aura_drain", "chain",
	"mirror", "steal_buff", "purge", "siphon", "reflect",
	"push_back", "blood_pact", "attach",
	"grant_keyword", "set_stat", "discard_random", "credit_freeze",
	"clone_unit", "amplify",
	# 【第四十一轮】6 种新机制
	"pull", "silence", "copy_card", "steal_card", "swap_attack", "swap_hp",
]

const TRIGGERS: Array[String] = [
	"passive", "on_deploy", "on_enter_front", "on_attack", "on_damaged",
	"on_destroyed", "on_enemy_order", "turn_start", "turn_end", "active",
	"counter",
]

const SCOPES: Array[String] = [
	"self", "adjacent_friendly", "all_friendly", "all_enemy", "enemy_unit",
	"enemy_hq", "friendly_hq", "friendly_unit", "ally_unit",
]


## 指令卡（type=order）的 kind 清单（card.kind 的取值）。
## 以前：tools/card_lib.gd 的 CARD_KINDS 只有 6 个（damage/shield/heal/draw/buff/energy），
## 而 data 里实际用到 14 种、validate_data 认 16 种 —— 制作工具的下拉框和校验器各说各话。
## 现在统一到这一份（= validate_data 原来的 KNOWN_CARD_KINDS 的 16 项）。
const CARD_KINDS: Array[String] = [
	"damage", "shield", "heal", "draw", "buff", "energy",
	"stat_mod", "suppress", "bounce", "mill", "execute", "splash",
	"summon", "ramp", "deny_draw", "reduce_damage",
]

static func has_kind(k: String) -> bool:
	return KINDS.has(k)


static func has_trigger(t: String) -> bool:
	return TRIGGERS.has(t)


static func has_scope(s: String) -> bool:
	return SCOPES.has(s)
