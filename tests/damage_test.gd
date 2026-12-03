extends SceneTree
## 伤害结算测试（纯函数）
##
## 运行：
##   ... --headless --path . --script res://tests/damage_test.gd
##
## 规格见 docs/element-reactions.md（v4 = 七圣召唤反应表）：
##   主伤害**永远等于 base_power**（没有任何倍率），反应只往 effects 里塞固定追加值；
##   蒸发/融化/超载 +2，超导/扩散 +1（打支援线），结晶 +1 护盾；免疫优先。

var failures: int = 0
var checks: int = 0

## 全绿时应执行的检查项数。对不上 = 有测试段被静默跳过（或 SCRIPT ERROR 打断），
## 只看"共 N 项检查、失败 0 项"会假绿，所以这里硬校验。
const EXPECTED_CHECKS := 35
var table: ReactionTable


func _initialize() -> void:
	print("========== 伤害结算测试 ==========")
	table = ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")

	_test_no_aura()
	_test_vaporize_fire_on_water()
	_test_vaporize_water_on_fire()
	_test_melt()
	_test_immune()
	_test_effects()
	_test_standby_scope()
	_test_wind_geo_no_aura()
	_test_null_table()

	if checks != EXPECTED_CHECKS:
		printerr("  [FAIL] 覆盖不完整：本文件应执行 %d 项检查，实际 %d 项（有测试段被跳过 / 运行期脚本报错打断）" % [EXPECTED_CHECKS, checks])
		failures += 1

	print("---------------------------------------")
	print("共 %d 项检查，失败 %d 项" % [checks, failures])
	if failures == 0:
		print("PASS")
		quit(0)
	else:
		print("FAIL")
		quit(1)


func _check(condition: bool, message: String) -> void:
	checks += 1
	if condition:
		print("  [ok]   %s" % message)
	else:
		failures += 1
		printerr("  [FAIL] %s" % message)


func _check_eq(actual, expected, message: String) -> void:
	_check(actual == expected, "%s（期望 %s，实际 %s）" % [message, str(expected), str(actual)])


func _target(aura: String = Element.NONE, amount: float = 0.0, immunities: Array[String] = []) -> Unit:
	var u := Unit.from_dict({ "id": "dummy", "name": "木桩", "hp": 100 })
	if aura != Element.NONE and amount > 0.0:
		u.add_or_refresh_aura(aura, amount, Element.aura_duration(aura, amount))
	u.immunities = immunities
	return u


# ---------------------------------------------------------------- 用例

func _test_no_aura() -> void:
	print("[D1] 目标没有附着")
	var r := Damage.compute(10, Element.FIRE, _target(), table)
	_check_eq(int(r["damage"]), 10, "伤害 = 基础值")
	_check_eq(str(r["reaction"]), "", "没有反应名")
	_check_eq(float(r["multiplier"]), 1.0, "倍率 1.0")
	_check_eq(float(r["consume"]), 0.0, "不消耗附着")


func _test_vaporize_fire_on_water() -> void:
	print("[D2] 蒸发：火打水（固定 +2，无倍率）")
	var r := Damage.compute(10, Element.FIRE, _target(Element.WATER, 1.0), table)
	_check_eq(int(r["damage"]), 10, "主伤害 = 基础值 10（v4 没有倍率，不再是 15）")
	_check_eq(str(r["reaction"]), "蒸发", "反应名")
	_check_eq(float(r["consume"]), 1.0, "消耗 1U")
	var fx: Array = r["effects"]
	_check_eq(fx.size(), 1, "蒸发带 1 条 effects")
	if fx.size() == 1:
		_check_eq(str(fx[0].get("kind", "")), "damage", "蒸发效果是追加伤害")
		_check_eq(int(round(float(fx[0].get("value", 0.0)))), 2, "蒸发追加 2 点")


func _test_vaporize_water_on_fire() -> void:
	print("[D3] 蒸发：水打火 —— 顺序无关，同样 +2")
	var r := Damage.compute(10, Element.WATER, _target(Element.FIRE, 1.0), table)
	_check_eq(int(r["damage"]), 10, "主伤害仍是 10（v4 无方向性，不再是 20）")
	_check_eq(str(r["reaction"]), "蒸发", "对称键查到同一条反应")
	var fx: Array = r["effects"]
	if fx.size() == 1:
		_check_eq(int(round(float(fx[0].get("value", 0.0)))), 2, "水打火也是 +2（顺序不影响）")


func _test_melt() -> void:
	print("[D4] 融化：火打冰 / 冰打火 —— 都是 +2")
	var a := Damage.compute(10, Element.FIRE, _target(Element.ICE, 1.0), table)
	var b := Damage.compute(10, Element.ICE, _target(Element.FIRE, 1.0), table)
	_check_eq(str(a["reaction"]), "融化", "火打冰 = 融化")
	_check_eq(int(a["damage"]), 10, "火打冰主伤害 10")
	_check_eq(str(b["reaction"]), "融化", "冰打火 = 融化")
	_check_eq(int(b["damage"]), 10, "冰打火主伤害 10（无 1.5 档）")


func _test_immune() -> void:
	print("[D5] 元素免疫")
	var fire_slime := _target(Element.WATER, 1.0, [Element.FIRE])
	var r := Damage.compute(10, Element.FIRE, fire_slime, table)
	_check_eq(int(r["damage"]), 0, "免疫时伤害为 0")
	_check(bool(r["immune"]), "immune 标记为真")
	_check_eq(str(r["reaction"]), "", "免疫不触发反应")
	_check_eq(float(r["consume"]), 0.0, "免疫不消耗附着")


func _test_effects() -> void:
	print("[D6] 剧变反应的额外效果")
	var r := Damage.compute(5, Element.FIRE, _target(Element.LIGHTNING, 1.0), table)
	_check_eq(str(r["reaction"]), "超载", "反应名")
	_check_eq(int(r["damage"]), 5, "v4 超载不乘倍率，主伤害 = 基础 5")
	var effects: Array = r["effects"]
	_check(effects.size() > 0, "有 effects 列表")
	if effects.size() > 0:
		_check_eq(str(effects[0].get("kind", "")), "damage", "超载的第一个效果是额外伤害")
		_check_eq(int(round(float(effects[0].get("value", 0.0)))), 2, "超载追加 2 点")


func _test_standby_scope() -> void:
	print("[D6b] 扩散/超导的 scope = standby（打支援线的其它单位）")
	var wind_hits := Damage.compute(5, Element.WIND, _target(Element.FIRE, 1.0), table)
	var fx: Array = wind_hits["effects"]
	_check_eq(str(fx[0].get("scope", "")), "standby", "扩散的伤害带 standby scope")
	var sup := Damage.compute(5, Element.ICE, _target(Element.LIGHTNING, 1.0), table)
	var sfx: Array = sup["effects"]
	_check_eq(str(sfx[0].get("scope", "")), "standby", "超导的伤害带 standby scope")


func _test_wind_geo_no_aura() -> void:
	print("[D7] 风/岩不附着（反应无方向性）")
	var wind_hits := Damage.compute(5, Element.WIND, _target(Element.FIRE, 1.0), table)
	_check_eq(str(wind_hits["reaction"]), "扩散", "风打火附着力 → 扩散")
	_check_eq(int(wind_hits["damage"]), 5, "扩散是剧变，主伤害 = 基础值")

	var geo_hits := Damage.compute(5, Element.GEO, _target(Element.FIRE, 1.0), table)
	_check_eq(str(geo_hits["reaction"]), "结晶", "岩打火附着力 → 结晶")
	var gfx: Array = geo_hits["effects"]
	_check_eq(str(gfx[0].get("kind", "")), "shield", "结晶效果是护盾")
	_check_eq(int(round(float(gfx[0].get("value", 0.0)))), 1, "结晶给 1 点护盾（七圣召唤值）")


func _test_null_table() -> void:
	print("[D8] 反应表为 null（防御性）")
	var r := Damage.compute(10, Element.FIRE, _target(Element.WATER, 1.0), null)
	_check_eq(int(r["damage"]), 10, "没有反应表也不该崩")
	_check_eq(str(r["reaction"]), "", "无反应")
