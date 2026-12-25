extends "res://tests/lib/test_base.gd"
## 第三十二轮：规范自然语言 → 特效 编译器（EffectNL）验收测试
##
## 用户 m55763：「尝试构造一种方式，使得我能够在卡牌编辑界面用规范的自然语言描述技能效果，
## 并且自动我想要的效果应用到卡牌上」。
##
## 覆盖：触发时机 11 种 + 主动（含中文数字费用）/ 17 种效果句式（kind × 数值 × 元素 × 目标）/
## 目标写法 8 种 + 其他友军(skip_self) / 多句多行 + 注释 / 报错（未知句式、未知触发、未知目标、
## 主动没写费用）/ render↔parse 往返 / build_entry（id、自动名、desc、desc_en、implemented、
## CardLib.validate_effect 通过）。

const EXPECTED_CHECKS := 126


func _initialize() -> void:
	print("========== 自然语言特效编译器（第三十二轮） ==========")
	_test_triggers()
	_test_kinds()
	_test_scopes()
	_test_multi_and_errors()
	_test_render_roundtrip()
	_test_build_entry()
	_finish()


# ---------------------------------------------------------------- 夹具

## 解析一段文本；成功且只有一条时返回该 spec，否则 {}
func _p(text: String) -> Dictionary:
	var r := EffectNL.parse(text)
	if not bool(r.get("ok", false)):
		return {}
	var es: Array = r.get("effects", [])
	if es.size() != 1:
		return {}
	return es[0]


func _errs(text: String) -> Array:
	var r := EffectNL.parse(text)
	if bool(r.get("ok", false)):
		return []
	return r.get("errors", [])


func _has_err(text: String, needle: String) -> bool:
	for e in _errs(text):
		if str(e).find(needle) >= 0:
			return true
	return false


# ---------------------------------------------------------------- [1] 触发时机

func _test_triggers() -> void:
	print("[1] 触发时机：11 种写法 + 主动（含中文数字费用）")
	var cases := [
		["部署：抽 1 张牌", "on_deploy"],
		["被动：抽 1 张牌", "passive"],
		["抽 1 张牌", "passive"],
		["回合开始：抽 1 张牌", "turn_start"],
		["回合结束：抽 1 张牌", "turn_end"],
		["攻击后：抽 1 张牌", "on_attack"],
		["阵亡时：抽 1 张牌", "on_destroyed"],
		["受伤时：抽 1 张牌", "on_damaged"],
		["进入前线时：抽 1 张牌", "on_enter_front"],
		["敌方打出指令卡时：抽 1 张牌", "on_enemy_order"],
		["反制：抽 1 张牌", "counter"],
	]
	for c in cases:
		var s := _p(str(c[0]))
		_check_eq(str(s.get("trigger", "")), str(c[1]), "「%s」→ %s" % [str(c[0]), str(c[1])])
	var a := _p("主动（2 点）：抽 1 张牌")
	_check(bool(a.get("trigger", "") == "active" and int(a.get("cost", -1)) == 2 and bool(a.get("once_per_turn", false))),
		"主动（2 点）→ active + cost 2 + once_per_turn（实际 %s）" % str(a))
	var a2 := _p("主动（一点）：抽 1 张牌")
	_check_eq(int(a2.get("cost", -1)), 1, "中文数字费用「一点」= 1")
	var a3 := _p("主动（3费）：抽 1 张牌")
	_check_eq(int(a3.get("cost", -1)), 3, "「3费」也能识别 = 3")


# ---------------------------------------------------------------- [2] 17 种效果句式

func _test_kinds() -> void:
	print("[2] 效果句式：17 种 kind × 数值 / 元素 / 目标")
	var cases := [
		["部署：对 1 个敌方单位造成 2 点火元素伤害", "damage", {"value": 2, "element": "fire", "scope": "enemy_unit"}],
		["部署：恢复 3 点生命", "heal", {"value": 3, "scope": "self"}],
		["部署：给 1 个友军单位 2 点护盾", "shield", {"value": 2, "scope": "friendly_unit"}],
		["部署：攻击力 +2", "stat_mod", {"value": 2, "stat": "attack", "scope": "self"}],
		["部署：防御力 +1", "stat_mod", {"value": 1, "stat": "defense"}],
		["部署：攻击力和防御力 +1", "stat_mod", {"value": 1, "value_defense": 1}],
		["部署：抽 2 张牌", "draw", {"value": 2}],
		["部署：对手下回合少抽 1 张牌", "deny_draw", {"value": 1, "scope": "all_enemy"}],
		["部署：受到的伤害减 1", "reduce_damage", {"value": 1, "scope": "self"}],
		["部署：压制 1 个敌方单位", "suppress", {"value": 1, "scope": "enemy_unit"}],
		["部署：封印 1 个敌方单位 1 回合", "seal", {"value": 1}],
		["部署：消灭 1 个攻击力不高于 3 的敌方单位", "execute", {"value": 3}],
		["部署：对手弃 2 张牌库顶的牌", "mill", {"value": 2, "scope": "all_enemy"}],
		["部署：获得 2 点指挥点", "ramp", {"value": 2, "scope": "self"}],
		["部署：将 1 个敌方单位退回支援阵线", "bounce", {"value": 1, "scope": "enemy_unit"}],
		["部署：使 1 个敌方单位本回合不能移动", "forbid_move", {"value": 1, "scope": "enemy_unit"}],
		["部署：移除 1 个敌方单位的全部增益与元素附着", "purge", {"value": 1, "scope": "enemy_unit"}],
		["被动：获得守域", "taunt", {"value": 1, "scope": "self"}],
		["部署：将 1 个友军单位的攻击元素改为冰元素", "element_shift", {"element": "ice", "scope": "friendly_unit"}],
	]
	for c in cases:
		var s := _p(str(c[0]))
		_check_eq(str(s.get("kind", "")), str(c[1]), "「%s」→ kind=%s" % [str(c[0]), str(c[1])])
		var want: Dictionary = c[2]
		var ok := true
		for k in want:
			if typeof(s.get(k)) != typeof(want[k]) and not (typeof(s.get(k)) in [TYPE_INT, TYPE_FLOAT] and typeof(want[k]) in [TYPE_INT, TYPE_FLOAT]):
				ok = false
			elif str(s.get(k)) != str(want[k]):
				ok = false
		_check(ok, "「%s」字段 %s（实际 %s）" % [str(c[0]), str(want), str(s)])


# ---------------------------------------------------------------- [3] 目标写法

func _test_scopes() -> void:
	print("[3] 目标写法：8 种 scope + 其他友军(skip_self)")
	var cases := [
		["对 1 个敌方单位造成 1 点伤害", "enemy_unit"],
		["对所有敌方单位造成 1 点伤害", "all_enemy"],
		["对敌方总部造成 1 点伤害", "enemy_hq"],
		["为己方总部恢复 1 点生命", "friendly_hq"],
		["为 1 个友军单位恢复 1 点生命", "friendly_unit"],
		["为全体友军恢复 1 点生命", "all_friendly"],
		["为相邻友军恢复 1 点生命", "adjacent_friendly"],
		["对自身造成 1 点伤害", "self"],
	]
	for c in cases:
		var s := _p(str(c[0]))
		_check_eq(str(s.get("scope", "")), str(c[1]), "「%s」→ scope %s" % [str(c[0]), str(c[1])])
	var sk := _p("攻击后：其他友军攻击力 +1")
	_check(str(sk.get("scope", "")) == "all_friendly" and bool(sk.get("skip_self", false)),
		"「其他友军」→ all_friendly + skip_self（实际 %s）" % str(sk))
	var def := _p("对 1 个敌方单位造成 1 点伤害")
	_check_eq(str(def.get("scope", "")), "enemy_unit", "省略前缀时默认 passive（目标按 kind 默认 enemy_unit）")


# ---------------------------------------------------------------- [4] 多句 / 多行 / 报错

func _test_multi_and_errors() -> void:
	print("[4] 多句（；）多行、注释、报错")
	var r := EffectNL.parse("回合开始：抽 1 张牌；获得 1 点指挥点")
	_check(bool(r.get("ok", false)) and (r.get("effects", []) as Array).size() == 2, "行内「；」拆成 2 条效果")
	if (r.get("effects", []) as Array).size() == 2:
		var e0: Dictionary = r["effects"][0]
		var e1: Dictionary = r["effects"][1]
		_check(str(e0.get("trigger", "")) == "turn_start" and str(e1.get("trigger", "")) == "turn_start", "同行的两条共用触发时机 turn_start")
	var r2 := EffectNL.parse("部署：抽 1 张牌\n\n# 这是一行注释\n攻击后：对敌方总部造成 2 点伤害")
	_check(bool(r2.get("ok", false)) and (r2.get("effects", []) as Array).size() == 2, "多行：空行/注释行被跳过，剩 2 条")
	_check((EffectNL.parse("").get("errors", []) as Array).size() > 0, "空文本 → 报错")
	_check(_has_err("瞎写一句", "无法识别"), "未知句式 → 报错里写「无法识别」")
	_check(_has_err("瞎写：抽 1 张牌", "看不懂的触发时机"), "未知触发时机 → 报错")
	_check(_has_err("对 1 个奇怪的东西造成 1 点伤害", "看不懂目标"), "未知目标 → 报错")
	_check(_has_err("主动：抽 1 张牌", "主动技能要写费用"), "主动没写费用 → 报错")


# ---------------------------------------------------------------- [5] render ↔ parse 往返

func _test_render_roundtrip() -> void:
	print("[5] render 往返：parse(render(spec)) == spec；render_en 非空")
	var samples := [
		"部署：对 1 个敌方单位造成 2 点火元素伤害",
		"被动：全体友军攻击力 +1",
		"回合开始：抽 1 张牌；获得 1 点指挥点",
		"主动（2 点）：恢复 1 个友军单位 3 点生命",
		"部署：攻击力和防御力 +1",
		"部署：防御力 +2",
		"部署：受到的伤害减 1",
		"部署：封印 1 个敌方单位 1 回合",
		"部署：消灭 1 个攻击力不高于 3 的敌方单位",
		"部署：对手弃 2 张牌库顶的牌",
		"部署：将 1 个敌方单位退回支援阵线",
		"部署：使 1 个敌方单位本回合不能移动",
		"部署：移除 1 个敌方单位的全部增益与元素附着",
		"被动：获得守域",
		"部署：将 1 个友军单位的攻击元素改为冰元素",
		"攻击后：其他友军攻击力 +1",
		"部署：使 1 个友军单位获得 3 点护盾",
		"部署：压制 1 个敌方单位",
		"部署：对手下回合少抽 1 张牌",
	]
	for t in samples:
		var r := EffectNL.parse(str(t))
		if not bool(r.get("ok", false)):
			_check(false, "样例解析失败：%s → %s" % [str(t), str(r)])
			continue
		for spec in r["effects"]:
			var rd := EffectNL.render(spec)
			var r2 := EffectNL.parse(rd)
			var same := bool(r2.get("ok", false)) and (r2.get("effects", []) as Array).size() == 1 and str(r2["effects"][0]) == str(spec)
			_check(same, "往返一致：%s ⇄ %s" % [rd, str(spec)])
			var en := EffectNL.render_en(spec)
			_check(en != "" and en.find("_") < 0, "英文句非空：%s" % en)


# ---------------------------------------------------------------- [6] build_entry

func _test_build_entry() -> void:
	print("[6] build_entry：id / 自动名 / desc / desc_en / implemented / 校验")
	var spec := _p("对 1 个敌方单位造成 2 点伤害")
	var taken := ["nl_zz_card_1"]
	var e := EffectNL.build_entry("zz_card", 1, spec, "", taken)
	_check_eq(str(e.get("id", "")), "nl_zz_card_2", "id 跳过已占用的 nl_zz_card_1 → nl_zz_card_2")
	_check_eq(str(e.get("name", "")), "被动·伤害", "没给名字 → auto_name = 被动·伤害")
	_check_eq(str(e.get("desc", "")), EffectNL.render(spec), "desc == render(spec)")
	_check(str(e.get("desc_en", "")) != "" and str(e.get("desc_en", "")).find("Deal 2 damage") >= 0, "desc_en 自动生成（%s）" % str(e.get("desc_en", "")))
	_check(str(e.get("name_en", "")) != "", "name_en 非空（i18n 检查要求）")
	_check(bool(e.get("implemented", false)) == true, "implemented = true")
	_check_eq(str(e.get("trigger", "")), "passive", "trigger 落进条目")
	_check_eq(int(e.get("value", -1)), 2, "value 落进条目")
	var e2 := EffectNL.build_entry("zz_card", 1, spec, "测试技能", [])
	_check_eq(str(e2.get("name", "")), "测试技能", "给了技能名就用技能名")
	var errs := CardLib.validate_effect(e, [])
	_check(errs.is_empty(), "CardLib.validate_effect 通过（实际 %s）" % str(errs))
	var bad := EffectNL.validate_spec({"trigger": "passive", "scope": "self", "kind": "stat_mod", "value": 1})
	_check(bad.size() > 0, "validate_spec 抓得到 stat_mod 缺 stat")
	var good := EffectNL.validate_spec(spec)
	_check(good.is_empty(), "validate_spec(parsed) 为空（实际 %s）" % str(good))
	# 每种解析结果都应通过 validate_spec
	var all_ok := true
	for t in ["部署：对 1 个敌方单位造成 2 点火元素伤害", "主动（2 点）：恢复 1 个友军单位 3 点生命", "被动：获得守域", "部署：攻击力和防御力 +1"]:
		var rr := EffectNL.parse(t)
		for s2 in rr["effects"]:
			if not EffectNL.validate_spec(s2).is_empty():
				all_ok = false
	_check(all_ok, "4 个抽样 spec 全部通过 validate_spec")
	# 自动中文费用 / 数字
	_check_eq(EffectNL.to_int("十二"), 12, "to_int 中文数字：十二 = 12")
	_check_eq(EffectNL.to_int("7"), 7, "to_int 阿拉伯数字：7 = 7")
	_check_eq(EffectNL.next_id("", 1, []), "nl_card_1", "空 card id → nl_card_1")
