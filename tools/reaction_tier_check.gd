extends SceneTree
## 星烁 / 月耀反应档位自检（2026-12-10 用户需求）。
##
## 跑法（项目根目录）：
##   $g = "C:\...\Godot_v4.7.2-stable_win64_console.exe"
##   & $g --headless --path . --script res://tools/reaction_tier_check.gd
##
## 覆盖三件事：
##   ① 表结构：reactions 仍是 19 条基础反应（没被覆盖），tiered 5 条，键 = 基础反应的配对键；
##      get_reaction_tiered 在有/无档位时分别返回升级版 / 基础版。
##   ② Damage.compute：挂档位后反应名 / 追加值 / status / 护盾 / 治疗全对，且**主伤害不变**
##      （七圣召唤口径：反应不加倍率，只加固定整数）。
##   ③ Battle._apply_aura 的真实结算：挂档位走新反应（掉血 / 挂 buff / 加盾 / 回血都落到单位上），
##      不挂档位仍走老反应；祝福只影响自己那 2~3 对元素，别的配对不受影响。
##
## 注意：本工具**只读**，不改任何数据或存档。

var checks: int = 0
var fails: int = 0
const EXPECTED_CHECKS := 118

var table: ReactionTable


func _initialize() -> void:
	print("========== 星烁 / 月耀反应档位自检 ==========")
	table = ReactionTable.new()
	if not table.load_from_file("res://data/tables/reactions.json"):
		printerr("  [FAIL] reactions.json 加载失败")
		print("CHECKS=0 FAILS=1 EXPECTED=%d" % EXPECTED_CHECKS)
		print("FAIL")
		quit(1)
		return

	_t_table()
	_t_compute()
	_t_apply_aura()
	_t_status_table()
	_t_blessing_source()
	_t_tiered_only_pair()

	print("---------------------------------------")
	if checks != EXPECTED_CHECKS:
		printerr("  [FAIL] 覆盖不完整：应执行 %d 项检查，实际 %d 项（有段被跳过 / 脚本报错打断）"
			% [EXPECTED_CHECKS, checks])
		fails += 1
	print("共 %d 项检查，失败 %d 项" % [checks, fails])
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, EXPECTED_CHECKS])
	print("PASS" if fails == 0 else "FAIL")
	quit(0 if fails == 0 else 1)


func _check(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  [ok]   %s" % msg)
	else:
		fails += 1
		printerr("  [FAIL] %s" % msg)


func _check_eq(actual, expected, msg: String) -> void:
	_check(actual == expected, "%s（期望 %s，实际 %s）" % [msg, str(expected), str(actual)])


func _has_buff(u: Unit, id: String) -> bool:
	for b in u.buffs:
		if str(b.kind) == id:
			return true
	return false


func _buff_of(u: Unit, id: String) -> Buff:
	for b in u.buffs:
		if str(b.kind) == id:
			return b
	return null


func _unit(id: String = "dummy", owner: String = "enemy", hp: int = 100) -> Unit:
	return Unit.from_dict({ "id": id, "name": id, "hp": hp, "owner": owner })


func _battle() -> Battle:
	var b := Battle.new()
	var me := _unit("p", "player", 100)
	var foes: Array[Unit] = []
	b.setup(me, foes, [], table, 20261210)
	b.ai_sides = {"player": false, "enemy": false}
	b.board.setup()
	b.board.place(me, "player_support", 2)
	return b


# ---------------------------------------------------------------- ① 表结构

func _t_table() -> void:
	print("[1] 表结构：基础段不被覆盖 + tiered 段可查")
	_check(true, "reactions.json 加载成功")
	_check_eq(table.reaction_count(), 19, "reactions 基础反应仍是 19 条（升级版没有覆盖老段）")
	_check_eq(table.tiered_count(), 5, "tiered 段有 5 条（月曜 3 + 星烁 2）")

	# 键 = 基础反应的配对键（Element.pair_key），且与 reactions 里的键一一对应
	var keys := ["lightning+water", "dendro+water", "geo+water", "ice+lightning", "ice+wind"]
	for k in keys:
		_check(table.tiered.has(k), "tiered 键 `%s` 存在（与 reactions 同键）" % k)
		# base_key 必须显式写成基础反应的键，且真的存在于 reactions 段 —— 这是「同键升级」的契约
		var entry: Dictionary = table.tiered[k]
		_check_eq(str(entry.get("base_key", "")), k, "tiered `%s` 的 base_key 指回基础反应" % k)
		_check(table.has_reaction(k.split("+")[0], k.split("+")[1]),
			"tiered `%s` 对应的基础反应在 reactions 段真实存在（否则不是升级而是凭空加反应）" % k)

	# 【历史 bug 回归】reactions.json 里曾有 6 个键按「自然语序」写成 water+geo / fire+dendro …
	# 而 Element.pair_key 用的是字典序，于是这些条目永远查不到（草、岩的一半反应是死数据）。
	# 现在键全部规范，这里钉死「按元素查得到」而不是「按字符串查得到」。
	for pair in [[Element.WATER, Element.GEO], [Element.DENDRO, Element.FIRE],
			[Element.DENDRO, Element.WATER], [Element.ICE, Element.GEO],
			[Element.DENDRO, Element.LIGHTNING], [Element.LIGHTNING, Element.GEO]]:
		_check(table.has_reaction(str(pair[0]), str(pair[1])),
			"reactions 按元素可查：%s + %s（键序已规范化）" % [str(pair[0]), str(pair[1])])

	# 月曜三条：有档位查升级版，无档位查基础版
	var lunar_ec := table.get_reaction_tiered(Element.LIGHTNING, Element.WATER, "lunar")
	_check_eq(str(lunar_ec.get("name", "")), "月感电", "雷+水 + 月兆 → 月感电")
	_check_eq(str(lunar_ec.get("tier", "")), "lunar", "月感电条目 tier = lunar")
	var base_ec := table.get_reaction_tiered(Element.LIGHTNING, Element.WATER, "")
	_check_eq(str(base_ec.get("name", "")), "感电", "无档位 → 仍是基础感电")
	_check_eq(str(base_ec.get("name", "")), str(table.get_reaction(Element.WATER, Element.LIGHTNING).get("name", "")),
		"无档位时 get_reaction_tiered 与 get_reaction 完全一致")

	# 档位错配必须回落：星烁祝福不该把雷+水变成月感电
	_check_eq(str(table.get_reaction_tiered(Element.LIGHTNING, Element.WATER, "stellar").get("name", "")),
		"感电", "星烁档位查 雷+水 → 回落基础感电（档位不匹配不生效）")

	var stellar_sc := table.get_reaction_tiered(Element.ICE, Element.LIGHTNING, "stellar")
	_check_eq(str(stellar_sc.get("name", "")), "星超导", "冰+雷 + 星烁 → 星超导")
	_check_eq(str(table.get_reaction_tiered(Element.ICE, Element.LIGHTNING, "lunar").get("name", "")),
		"超导", "月兆档位查 冰+雷 → 回落基础超导")

	var stellar_sr := table.get_reaction_tiered(Element.ICE, Element.WIND, "stellar")
	_check_eq(str(stellar_sr.get("name", "")), "星扩散", "风+冰 + 星烁 → 星扩散")

	_check(table.has_reaction_tiered(Element.GEO, Element.WATER, "lunar"), "has_reaction_tiered(水+岩, lunar) = true")
	_check(not table.has_reaction_tiered(Element.FIRE, Element.WATER, "lunar"),
		"has_reaction_tiered(火+水, lunar) = false（月兆不覆盖蒸发）")


# ---------------------------------------------------------------- ② 纯函数

func _t_compute() -> void:
	print("[2] Damage.compute：档位只换反应条目，主伤害与七圣召唤口径不变")

	# 月感电：共存型，+2 打目标 + 挂 thunder_cloud
	var t1 := _unit()
	t1.add_or_refresh_aura(Element.LIGHTNING, 1.0, 2)
	var r1 := Damage.compute(10, Element.WATER, t1, table, ["lunar"])
	_check_eq(str(r1.get("reaction", "")), "月感电", "月感电反应名")
	_check_eq(str(r1.get("tier", "")), "lunar", "结果里带 tier=lunar")
	_check_eq(int(r1.get("damage", 0)), 10, "月感电主伤害仍是基础值 10（无倍率）")
	_check_eq(float(r1.get("consume", -1.0)), 0.0, "月感电 consume = 0（共存型）")
	var f1: Array = r1.get("effects", [])
	var dmg1 := _effect(f1, "damage")
	_check_eq(int(round(float(dmg1.get("value", 0.0)))), 2, "月感电追加 2 点伤害")
	_check_eq(str(dmg1.get("scope", "")), "", "月感电的伤害打在目标自己身上（不是 standby）")
	var st1 := _effect(f1, "status")
	_check_eq(str(st1.get("id", "")), "thunder_cloud", "月感电挂雷暴云状态")

	# 老感电：无档位
	var t2 := _unit()
	t2.add_or_refresh_aura(Element.LIGHTNING, 1.0, 2)
	var r2 := Damage.compute(10, Element.WATER, t2, table)
	_check_eq(str(r2.get("reaction", "")), "感电", "无档位 → 基础感电")
	_check_eq(str(r2.get("tier", "")), "", "无档位时 tier 为空")
	var f2: Array = r2.get("effects", [])
	var dmg2 := _effect(f2, "damage")
	_check_eq(int(round(float(dmg2.get("value", 0.0)))), 1, "基础感电追加 1 点")
	_check_eq(str(dmg2.get("scope", "")), "standby", "基础感电打支援线（scope=standby）")
	_check_eq(str(_effect(f2, "status").get("id", "")), "shock", "基础感电挂 shock")

	# 星超导：+3 打目标 + starlight
	var t3 := _unit()
	t3.add_or_refresh_aura(Element.ICE, 1.0, 2)
	var r3 := Damage.compute(10, Element.LIGHTNING, t3, table, ["stellar"])
	_check_eq(str(r3.get("reaction", "")), "星超导", "星超导反应名")
	_check_eq(float(r3.get("consume", -1.0)), 1.0, "星超导 consume = 1（消耗型）")
	var f3: Array = r3.get("effects", [])
	_check_eq(int(round(float(_effect(f3, "damage").get("value", 0.0)))), 3, "星超导追加 3 点伤害")
	_check_eq(str(_effect(f3, "status").get("id", "")), "starlight", "星超导挂星辉状态")
	# 比基础超导强：3 > 1（基础是 standby 1）
	_check(3 > int(round(float(_effect(f2, "damage").get("value", 0.0)))),
		"星超导追加(3) 明显强于基础超导(1)")

	# 星扩散：standby +2 + 攻击方 +2 护盾
	var t4 := _unit()
	t4.add_or_refresh_aura(Element.ICE, 1.0, 2)
	var r4 := Damage.compute(10, Element.WIND, t4, table, ["stellar"])
	_check_eq(str(r4.get("reaction", "")), "星扩散", "星扩散反应名")
	var f4: Array = r4.get("effects", [])
	var dmg4 := _effect(f4, "damage")
	_check_eq(str(dmg4.get("scope", "")), "standby", "星扩散打目标同线其它单位")
	_check_eq(int(round(float(dmg4.get("value", 0.0)))), 2, "星扩散波及 2 点")
	_check_eq(int(round(float(_effect(f4, "shield").get("value", 0.0)))), 2, "星扩散给攻击方 2 点护盾")

	# 月绽放：+2 伤害 + 攻击方回复 2
	var t5 := _unit()
	t5.add_or_refresh_aura(Element.WATER, 1.0, 2)
	var r5 := Damage.compute(10, Element.DENDRO, t5, table, ["lunar"])
	_check_eq(str(r5.get("reaction", "")), "月绽放", "月绽放反应名")
	var f5: Array = r5.get("effects", [])
	_check_eq(int(round(float(_effect(f5, "damage").get("value", 0.0)))), 2, "月绽放追加 2 点伤害")
	_check_eq(int(round(float(_effect(f5, "heal").get("value", 0.0)))), 2, "月绽放为攻击方回复 2 点")

	# 月结晶：+2 护盾 + moon_lattice
	var t6 := _unit()
	t6.add_or_refresh_aura(Element.WATER, 1.0, 2)
	var r6 := Damage.compute(10, Element.GEO, t6, table, ["lunar"])
	_check_eq(str(r6.get("reaction", "")), "月结晶", "月结晶反应名")
	var f6: Array = r6.get("effects", [])
	_check_eq(int(round(float(_effect(f6, "shield").get("value", 0.0)))), 2, "月结晶给 2 点护盾（基础结晶是 1）")
	_check_eq(str(_effect(f6, "status").get("id", "")), "moon_lattice", "月结晶挂月笼状态")

	# 祝福不影响别的配对：火+水 仍是蒸发
	var t7 := _unit()
	t7.add_or_refresh_aura(Element.WATER, 1.0, 2)
	var r7 := Damage.compute(10, Element.FIRE, t7, table, ["lunar", "stellar"])
	_check_eq(str(r7.get("reaction", "")), "蒸发", "有祝福也不影响 火+水（仍是蒸发）")


func _effect(effects: Array, kind: String) -> Dictionary:
	for e in effects:
		if typeof(e) == TYPE_DICTIONARY and str(e.get("kind", "")) == kind:
			return e
	return {}


# ---------------------------------------------------------------- ③ 真实结算

func _t_apply_aura() -> void:
	print("[3] Battle._apply_aura：挂档位走新反应，不挂仍走老反应")

	# ---- 月感电：目标掉 2 血 + 雷暴云状态 + 两槽共存
	var b := _battle()
	var foe := _unit("foe", "enemy", 100)
	b.board.place(foe, "enemy_support", 1)
	foe.add_or_refresh_aura(Element.LIGHTNING, 1.0, 2)
	var src := _unit("src", "player", 100)
	src.reaction_tier = "lunar"
	b.board.place(src, "player_support", 1)
	var hp0 := foe.hp
	b._apply_aura(foe, Element.WATER, 1.0, src)
	_check_eq(foe.hp, hp0 - 2, "月感电：目标掉 2 血（基础感电只打 standby 1）")
	_check(_has_buff(foe, "thunder_cloud"), "月感电：目标挂上 thunder_cloud")
	_check(not _has_buff(foe, "shock"), "月感电：没有挂基础感电的 shock")
	_check_eq(foe.auras.size(), 2, "月感电共存型：雷、水两槽都在")

	# ---- 无档位：仍是基础感电（standby 1 打同线其它单位 + shock）
	var b2 := _battle()
	var foe2 := _unit("foe2", "enemy", 100)
	var buddy := _unit("buddy", "enemy", 100)
	b2.board.place(foe2, "enemy_support", 1)
	b2.board.place(buddy, "enemy_support", 2)
	foe2.add_or_refresh_aura(Element.LIGHTNING, 1.0, 2)
	var src2 := _unit("src2", "player", 100)
	b2.board.place(src2, "player_support", 1)
	var bhp0 := buddy.hp
	b2._apply_aura(foe2, Element.WATER, 1.0, src2)
	_check_eq(buddy.hp, bhp0 - 1, "无档位：基础感电对同线其它单位 1 点穿透")
	_check(_has_buff(foe2, "shock"), "无档位：基础感电挂 shock")
	_check(not _has_buff(foe2, "thunder_cloud"), "无档位：不会挂月感电的 thunder_cloud")

	# ---- 星超导：目标掉 3 血 + 星辉 + 冰附着被消耗
	var b3 := _battle()
	var foe3 := _unit("foe3", "enemy", 100)
	b3.board.place(foe3, "enemy_support", 1)
	foe3.add_or_refresh_aura(Element.ICE, 1.0, 2)
	var src3 := _unit("src3", "player", 100)
	src3.reaction_tier = "stellar"
	b3.board.place(src3, "player_support", 1)
	var hp3 := foe3.hp
	b3._apply_aura(foe3, Element.LIGHTNING, 1.0, src3)
	_check_eq(foe3.hp, hp3 - 3, "星超导：目标掉 3 血")
	_check(_has_buff(foe3, "starlight"), "星超导：目标挂上 starlight")
	_check_eq(int(foe3.get_aura(Element.ICE).size()), 0, "星超导消耗型：冰附着被吃掉")

	# ---- 星辉 dot 真的每回合掉血（status 只能用既有 dot 时机）
	var shp := foe3.hp
	b3._settle_status("enemy")
	_check_eq(foe3.hp, shp - 1, "星辉 dot：回合开始掉 1 血")
	b3._settle_status("enemy")
	_check(not _has_buff(foe3, "starlight"), "星辉 2 回合后自然到期")

	# ---- 星扩散：同线其它单位掉 2 + 攻击方得 2 护盾
	var b4 := _battle()
	var foe4 := _unit("foe4", "enemy", 100)
	var buddy4 := _unit("buddy4", "enemy", 100)
	b4.board.place(foe4, "enemy_support", 1)
	b4.board.place(buddy4, "enemy_support", 2)
	foe4.add_or_refresh_aura(Element.ICE, 1.0, 2)
	var src4 := _unit("src4", "player", 100)
	src4.reaction_tier = "stellar"
	b4.board.place(src4, "player_support", 1)
	var bhp4 := buddy4.hp
	var sh4 := src4.shield
	b4._apply_aura(foe4, Element.WIND, 1.0, src4)
	_check_eq(buddy4.hp, bhp4 - 2, "星扩散：同线其它单位掉 2 血")
	_check_eq(src4.shield, sh4 + 2, "星扩散：攻击方 +2 护盾")
	_check_eq(foe4.hp, 100, "星扩散不直接打被击中的目标")

	# ---- 月绽放：目标掉 2 + 攻击方回 2
	var b5 := _battle()
	var foe5 := _unit("foe5", "enemy", 100)
	b5.board.place(foe5, "enemy_support", 1)
	foe5.add_or_refresh_aura(Element.WATER, 1.0, 2)
	var src5 := _unit("src5", "player", 100)
	src5.hp = 50
	src5.max_hp = 100
	src5.reaction_tier = "lunar"
	b5.board.place(src5, "player_support", 1)
	var hp5 := foe5.hp
	b5._apply_aura(foe5, Element.DENDRO, 1.0, src5)
	_check_eq(foe5.hp, hp5 - 2, "月绽放：目标掉 2 血")
	_check_eq(src5.hp, 52, "月绽放：攻击方回复 2 点生命")

	# ---- 月结晶：攻击方 +2 护盾 + 目标挂月笼
	var b6 := _battle()
	var foe6 := _unit("foe6", "enemy", 100)
	b6.board.place(foe6, "enemy_support", 1)
	foe6.add_or_refresh_aura(Element.WATER, 1.0, 2)
	var src6 := _unit("src6", "player", 100)
	src6.reaction_tier = "lunar"
	b6.board.place(src6, "player_support", 1)
	b6._apply_aura(foe6, Element.GEO, 1.0, src6)
	_check_eq(src6.shield, 2, "月结晶：攻击方 +2 护盾")
	_check(_has_buff(foe6, "moon_lattice"), "月结晶：目标挂上月笼")

	# ---- 目标一侧的祝福同样生效（官方判据是「敌方受到…反应时」）
	var b7 := _battle()
	var foe7 := _unit("foe7", "enemy", 100)
	b7.board.place(foe7, "enemy_support", 1)
	foe7.add_or_refresh_aura(Element.LIGHTNING, 1.0, 2)
	foe7.reaction_tier = "lunar"
	var src7 := _unit("src7", "player", 100)
	b7.board.place(src7, "player_support", 1)
	var hp7 := foe7.hp
	b7._apply_aura(foe7, Element.WATER, 1.0, src7)
	_check_eq(foe7.hp, hp7 - 2, "只有目标带月兆也走月感电（官方判据：敌方受到反应时）")

	# ---- 无 source（特效/场地伤害）不崩，且回落到基础反应
	var b8 := _battle()
	var foe8 := _unit("foe8", "enemy", 100)
	b8.board.place(foe8, "enemy_support", 1)
	foe8.add_or_refresh_aura(Element.LIGHTNING, 1.0, 2)
	b8._apply_aura(foe8, Element.WATER, 1.0)
	_check(_has_buff(foe8, "shock"), "无 source 时回落基础感电（不崩、不误升级）")

	# ---- compute_damage 带 source：攻方带祝福时预览也对得上结算
	var b9 := _battle()
	var foe9 := _unit("foe9", "enemy", 100)
	b9.board.place(foe9, "enemy_support", 1)
	foe9.add_or_refresh_aura(Element.ICE, 1.0, 2)
	var src9 := _unit("src9", "player", 100)
	src9.reaction_tier = "stellar"
	b9.board.place(src9, "player_support", 1)
	var d9 := b9.compute_damage(10, Element.LIGHTNING, foe9, src9)
	_check_eq(str(d9.get("reaction", "")), "星超导", "compute_damage 带 source 能算出星超导（预览与结算一致）")
	var d9b := b9.compute_damage(10, Element.LIGHTNING, foe9)
	_check_eq(str(d9b.get("reaction", "")), "星超导",
		"compute_damage 不传 source 也能靠场上祝福算星超导（第三十一轮：祝福=全场队伍光环）")

	# ---- 第三十一轮：祝福改为全场队伍光环 —— 载体不必是这一击的攻方/守方本人
	var b10 := _battle()
	var foe10 := _unit("foe10", "enemy", 100)
	b10.board.place(foe10, "enemy_support", 1)
	foe10.add_or_refresh_aura(Element.LIGHTNING, 1.0, 2)
	var src10 := _unit("src10", "player", 100)
	b10.board.place(src10, "player_support", 2)
	var carrier10 := _unit("carrier10", "player", 100)
	carrier10.reaction_tier = "lunar"
	b10.board.place(carrier10, "player_support", 1)
	b10._apply_aura(foe10, Element.WATER, 1.0, src10)
	_check_eq(foe10.hp, 98, "月兆载体在场（非攻守方）→ 月感电打 2 点（全场光环）")
	_check(_has_buff(foe10, "thunder_cloud"), "月兆载体在场（非攻守方）→ 挂 thunder_cloud")

	var b11 := _battle()
	var foe11 := _unit("foe11", "enemy", 100)
	b11.board.place(foe11, "enemy_support", 1)
	foe11.add_or_refresh_aura(Element.LIGHTNING, 1.0, 2)
	var src11 := _unit("src11", "player", 100)
	b11.board.place(src11, "player_support", 2)
	b11._apply_aura(foe11, Element.WATER, 1.0, src11)
	_check_eq(foe11.hp, 100, "没有祝福者在场 → 仍是基础感电（不误升级）")
	_check(_has_buff(foe11, "shock"), "没有祝福者在场 → 挂基础 shock")


# ---------------------------------------------------------------- ④ 状态表

func _t_status_table() -> void:
	print("[4] statuses.json：三个新状态都存在，且只用既有 dot 时机")
	var st := StatusTable.new()
	_check(st.load_from_file("res://data/tables/statuses.json"), "statuses.json 加载成功")
	for id in ["starlight", "thunder_cloud", "moon_lattice"]:
		var s := st.get_status(id)
		_check(not s.is_empty(), "状态 `%s` 存在" % id)
		var fx: Array = s.get("effects", [])
		_check(fx.size() == 1 and str(fx[0].get("kind", "")) == "dot",
			"状态 `%s` 用的是既有 dot（没有新增 effect.kind）" % id)
		_check(str(fx[0].get("timing", "")) == "turn_start",
			"状态 `%s` 的 dot 时机是 turn_start" % id)


# ---------------------------------------------------------------- ⑤ 祝福载体

## 祝福不是硬编码在 core 里的：reactions.json 的 blessings 段声明「哪份祝福由哪些
## 词条/常态特效代表」。这里验证三条路径都能把祝福认出来，而且不会误认。
func _t_blessing_source() -> void:
	print("[5] 祝福载体：字段 / keywords / abilities 三条路径都能认出祝福")
	_check_eq(table.blessing_count(), 2, "blessings 段有 2 份祝福（lunar / stellar）")

	# ① 显式字段
	var u1 := _unit()
	u1.reaction_tier = "lunar"
	_check_eq(table.blessing_of(u1), "lunar", "显式 reaction_tier 字段被认出")

	# ② keywords
	var u2 := Unit.from_dict({"id": "k", "name": "k", "hp": 10, "owner": "player",
		"keywords": ["stellar"]})
	_check_eq(table.blessing_of(u2), "stellar", "词条 keywords 含 stellar → 认出星烁祝福")

	# ③ abilities（真卡：哥伦比娅的「月之领域」lk_g085_0）
	var u3 := Unit.from_dict({"id": "g085", "name": "哥伦比娅", "hp": 10, "owner": "player",
		"abilities": ["lk_g085_0", "lk_g085_1"]})
	_check_eq(table.blessing_of(u3), "lunar", "哥仑比娅的「月之领域」→ 认出月兆祝福")

	# ④ 真卡：丝柯克的「暗星的覆灭」lk_a004_0
	var u4 := Unit.from_dict({"id": "a004", "name": "丝柯克", "hp": 10, "owner": "player",
		"abilities": ["lk_a004_0", "lk_a004_1"]})
	_check_eq(table.blessing_of(u4), "stellar", "丝柯克的「暗星的覆灭」→ 认出星烁祝福")

	# ⑤ 普通单位不该被误认（既没词条也没对应特效）
	var u5 := Unit.from_dict({"id": "plain", "name": "普通兵", "hp": 10, "owner": "player",
		"keywords": ["blitz"], "abilities": []})
	_check_eq(table.blessing_of(u5), "", "普通单位没有祝福（不会全场加伤）")

	# ⑥ 带真卡上场的完整链路：部署哥伦比娅后，玩家打出的水元素反应升级
	#    （这条同时验证 blessings 段与 _deploy_unit 的 abilities 传递没断）
	_check(table.blessing_of(Unit.from_dict({"id": "x", "hp": 5, "owner": "player",
		"abilities": ["lk_g085_0"]})) == "lunar",
		"最小 dict 也能问出祝福（blessing_of 不依赖 Unit 类型）")

	# ⑦ 端到端：真卡带着常态特效上场（不写 reaction_tier 字段），打过 _apply_aura 也要升级
	var b := _battle()
	var foe := _unit("foe", "enemy", 100)
	b.board.place(foe, "enemy_support", 1)
	foe.add_or_refresh_aura(Element.ICE, 1.0, 2)
	var skirk := Unit.from_dict({"id": "a004", "name": "丝柯克", "hp": 20, "attack": 4,
		"element": "ice", "owner": "player", "keywords": [],
		"abilities": ["lk_a004_0", "lk_a004_1"]})
	b.board.place(skirk, "player_support", 1)
	var hp0 := foe.hp
	b._apply_aura(foe, Element.LIGHTNING, 1.0, skirk)
	_check_eq(str(_buff_of(foe, "starlight") != null), "true", "端到端：丝柯克（暗星的覆灭）打出冰+雷 → 星超导挂星辉")
	_check_eq(foe.hp, hp0 - 3, "端到端：星超导掉 3 血")

	var b2 := _battle()
	var foe2 := _unit("foe2", "enemy", 100)
	b2.board.place(foe2, "enemy_support", 1)
	foe2.add_or_refresh_aura(Element.LIGHTNING, 1.0, 2)
	var columbina := Unit.from_dict({"id": "g085", "name": "哥伦比娅", "hp": 20, "attack": 3,
		"element": "water", "owner": "player", "keywords": [],
		"abilities": ["lk_g085_0", "lk_g085_1"]})
	b2.board.place(columbina, "player_support", 1)
	b2._apply_aura(foe2, Element.WATER, 1.0, columbina)
	_check(_has_buff(foe2, "thunder_cloud"), "端到端：哥伦比娅（月之领域）打出雷+水 → 月感电挂雷暴云")

	# ⑧ 真正走上场链路：用**真实 Card** 走 battle._deploy_unit，确认 abilities 一路传到祝福判定。
	#    （上面两条是手搓 Unit，这条才是「卡牌从卡池 -> 部署 -> 反应升级」的完整链路）
	var cards := DataLoader.load_cards()
	var card_map := {}
	for c in cards:
		card_map[c.id] = c
	var b3 := _battle()
	b3.energy = 99
	var ok := b3._deploy_unit(card_map["a004"], "player")
	_check(ok, "端到端：丝柯克 a004 能从卡池部署上场")
	var deployed: Unit = null
	for u in b3.board.units_in("player_support"):
		if u.id == "a004":
			deployed = u
	_check(deployed != null, "端到端：部署后能在支援线找到丝柯克")
	if deployed != null:
		_check_eq(table.blessing_of(deployed), "stellar",
			"端到端：部署出来的丝柯克自动带星烁祝福（靠 abilities 而非卡 id 硬编码）")
		var foe3 := _unit("foe3", "enemy", 100)
		b3.board.place(foe3, "enemy_support", 1)
		foe3.add_or_refresh_aura(Element.ICE, 1.0, 2)
		b3._apply_aura(foe3, Element.LIGHTNING, 1.0, deployed)
		_check(_has_buff(foe3, "starlight"), "端到端：上场后的丝柯克真能打出星超导")



# ---------------------------------------------------------------- ⑥ 只有 tiered 段才有的配对

## 当前 5 条升级反应都「同键覆盖」已有基础反应，所以 find_reaction_slot 里
## 「tiered 段才有的配对」那条分支还没被真实数据走到。将来若给某个原本没有反应的
## 元素对加一条星烁/月耀专属反应（例如官方补了新配对），就必须靠这条分支才认得出来。
## 这里手工搭一张小表把它钉住，避免以后重构顺手删掉「看起来没用」的判断。
func _t_tiered_only_pair() -> void:
	print("[6] 只有 tiered 段才有的配对（防御性分支）")
	var t := ReactionTable.new()
	t.reactions = {"fire+water": {"name": "蒸发", "consume": 1.0,
		"effects": [{"kind": "damage", "value": 2.0}]}}
	t.tiered = {"fire+ice": {"name": "虚构升级", "tier": "stellar", "base_key": "",
		"consume": 1.0, "effects": [{"kind": "damage", "value": 4.0}]}}
	t.blessings = {}

	var u := _unit()
	u.add_or_refresh_aura(Element.FIRE, 1.0, 2)
	_check_eq(Damage.find_reaction_slot(Element.ICE, u, t), -1,
		"不带档位时，只有 tiered 的配对不算反应（老行为不变）")
	_check(Damage.find_reaction_slot(Element.ICE, u, t, ["stellar"]) == 0,
		"带档位时，只有 tiered 的配对能被认出来")
	var r := Damage.compute(10, Element.ICE, u, t, ["stellar"])
	_check_eq(str(r.get("reaction", "")), "虚构升级", "只有 tiered 的配对也会走升级版")
	_check_eq(int(round(float(_effect(r.get("effects", []), "damage").get("value", 0.0)))), 4,
		"只有 tiered 的配对，追加值取升级版（4）")
	var r2 := Damage.compute(10, Element.ICE, u, t)
	_check_eq(str(r2.get("reaction", "")), "", "不带档位查同一配对 → 无反应")
