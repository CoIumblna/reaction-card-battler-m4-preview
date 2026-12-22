extends "res://tests/lib/test_base.gd"
## R3：特效数据契约（kind / trigger / scope）+ 指令卡 kind 的「单一来源」契约测试。
##
## 背景：这三张表以前在 tools/card_lib.gd 和 tools/validate_data.gd 里各抄一份，
## battle.gd 的 match 再实现一份。2026-12-21 起唯一出处是 src/core/effect_kinds.gd（EffectKinds）。
## 本测试锁住三件事：
##   · CardLib.* / validate_data.* 与 EffectKinds 是**同一份内容**（谁再抄一份字面量就会红）；
##   · data/tables/effects.json 里的 kind/trigger/scope 全在清单内；
##   · KINDS 里的每种 kind 在 battle.gd 源码里有 `"kind":` 分支（加了名字忘了实现 → 红）。

const EffectKindsScript := preload("res://src/core/effect_kinds.gd")
const ValidateScript := preload("res://tools/validate_data.gd")

const EXPECTED_CHECKS := 15


func _initialize() -> void:
	print("========== effect kinds 单一来源（R3）测试 ==========")

	# ---- [1] 清单自身
	var K: Array = EffectKindsScript.KINDS
	var T: Array = EffectKindsScript.TRIGGERS
	var S: Array = EffectKindsScript.SCOPES
	var C: Array = EffectKindsScript.CARD_KINDS
	_check_eq(K.size(), 48, "[1] EffectKinds.KINDS 有 48 种（第二十七轮补上 attach）")
	_check_eq(C.size(), 16, "[1] EffectKinds.CARD_KINDS 有 16 种")
	_check(_no_dup(K) and _no_dup(T) and _no_dup(S) and _no_dup(C), "[1] 四张清单无重复项")
	_check(EffectKindsScript.has_kind("blood_pact") and EffectKindsScript.has_kind("damage") and not EffectKindsScript.has_kind("nope"),
		"[1] EffectKinds.has_kind() 工作正常")
	_check(EffectKindsScript.has_trigger("on_deploy") and EffectKindsScript.has_scope("enemy_hq"),
		"[1] EffectKinds.has_trigger()/has_scope() 工作正常")

	# ---- [2] CardLib 与 EffectKinds 同源
	_check(CardLib.EFFECT_KINDS == K and CardLib.EFFECT_TRIGGERS == T and CardLib.EFFECT_SCOPES == S,
		"[2] CardLib.EFFECT_KINDS / TRIGGERS / SCOPES 与 EffectKinds 完全一致")
	_check(CardLib.CARD_KINDS == C, "[2] CardLib.CARD_KINDS 与 EffectKinds.CARD_KINDS 完全一致（16 项，不再是旧的 6 项）")
	_check(CardLib.EFFECT_KINDS.has("taunt") and CardLib.CARD_KINDS.has("stat_mod") and CardLib.CARD_KINDS.has("ramp"),
		"[2] CardLib 复制的别名能看到后加的 kind（taunt / stat_mod / ramp）")

	# ---- [3] validate_data 与 EffectKinds 同源
	_check(ValidateScript.EFFECT_KINDS == K and ValidateScript.EFFECT_TRIGGERS == T and ValidateScript.EFFECT_SCOPES == S,
		"[3] validate_data.EFFECT_KINDS / TRIGGERS / SCOPES 与 EffectKinds 完全一致")
	_check(ValidateScript.KNOWN_CARD_KINDS == C, "[3] validate_data.KNOWN_CARD_KINDS 与 EffectKinds.CARD_KINDS 完全一致")

	# ---- [4] 数据里的取值全在清单内
	var ed: Dictionary = DataLoader.load_json("res://data/tables/effects.json")
	var es: Array = ed.get("effects", [])
	var bad_k: Array = []
	var bad_t: Array = []
	var bad_s: Array = []
	for e in es:
		if typeof(e) != TYPE_DICTIONARY:
			continue
		if not K.has(str(e.get("kind", ""))):
			bad_k.append(str(e.get("id", "")) + ":" + str(e.get("kind", "")))
		if not T.has(str(e.get("trigger", ""))):
			bad_t.append(str(e.get("id", "")) + ":" + str(e.get("trigger", "")))
		if not S.has(str(e.get("scope", ""))):
			bad_s.append(str(e.get("id", "")) + ":" + str(e.get("scope", "")))
	_check(bad_k.is_empty(), "[4] effects.json 的全部 %d 条 kind 在 KINDS 内（越界 %d）" % [es.size(), bad_k.size()])
	_check(bad_t.is_empty(), "[4] effects.json 的 trigger 全在 TRIGGERS 内（越界 %d）" % bad_t.size())
	_check(bad_s.is_empty(), "[4] effects.json 的 scope 全在 SCOPES 内（越界 %d）" % bad_s.size())

	# ---- [5] 指令卡 kind 的数据取值也全在清单内
	var cd: Dictionary = DataLoader.load_json("res://data/tables/cards.json")
	var bad_c: Array = []
	for c in (cd.get("cards", []) as Array):
		if str(c.get("type", "")) == "order":
			if not C.has(str(c.get("kind", ""))):
				bad_c.append(str(c.get("id", "")) + ":" + str(c.get("kind", "")))
	_check(bad_c.is_empty(), "[5] 指令卡 kind 全在 CARD_KINDS 内（越界 %d：%s）" % [bad_c.size(), str(bad_c.slice(0, 3))])

	# ---- [6] 每种 kind 都有 match 分支（源文本出现 "kind":）。第二十六轮起结算逻辑拆到 helper，
	# 所以扫描 battle.gd + src/core/*_rules.gd 全部 core 源文件。
	var src := ""
	for f in ["res://src/core/battle.gd", "res://src/core/effect_rules.gd", "res://src/core/stat_rules.gd",
			"res://src/core/ai_rules.gd", "res://src/core/query_rules.gd", "res://src/core/nation_rules.gd",
			"res://src/core/field_rules.gd", "res://src/core/pincer_rules.gd"]:
		src += FileAccess.get_file_as_string(f) + "\n"
	var no_branch: Array = []
	for k in K:
		if src.find('"%s":' % str(k)) < 0:
			no_branch.append(str(k))
	_check(no_branch.is_empty(), "[6] KINDS 里每种 kind 在 core 源码（battle.gd + *_rules.gd）都有 `\"kind\":` 分支（缺 %d：%s）" % [no_branch.size(), str(no_branch)])

	_finish()


func _no_dup(a: Array) -> bool:
	var seen := {}
	for x in a:
		if seen.has(x):
			return false
		seen[x] = true
	return true

