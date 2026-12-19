extends SceneTree
## 「鼓舞」临时攻击力测试（2026-12-12）
##
## 运行：
##   ... --headless --path . --script res://tests/rally_test.gd
##
## 背景：七国 T3/T6 的 payoff 原先全是**永久** stat_mod（`t.attack += N`），
## 而 stat_of() 每次结算都重算，永久加攻等于滚雪球 —— 蒙德「动一步就加攻击力」
## 被顶到 88% 平均胜率，根因就在这里。现在的语义：
##   - stat_mod 写了 duration>0 → 挂 `rally` buff（每层 +1 攻，到期消失）
##   - 没写 duration → 保持原样（`t.attack += N` 永久），老卡行为一字不改
##
## 规格：docs/七国流派设计.md（国情值 payoff）+ data/tables/statuses.json 的 `rally`

var failures: int = 0
var checks: int = 0
var table: ReactionTable

## 2026-12-13 消耗式国情值：蒙德 T6 那段从「攒够自动结算」改成「显式花掉」，多 2 条断言（16 -> 18）。
const EXPECTED_CHECKS := 18


func _initialize() -> void:
	print("========== 鼓舞（临时攻击力）测试 ==========")
	table = ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")

	_test_status_registered()
	_test_temp_attack()
	_test_stack_cap()
	_test_expiry()
	_test_permanent_unchanged()
	_test_mondstadt_payoff()

	if checks != EXPECTED_CHECKS:
		printerr("  [FAIL] 覆盖不完整：本文件应执行 %d 项检查，实际 %d 项（有测试段被跳过 / 运行期脚本报错打断）" % [EXPECTED_CHECKS, checks])
		failures += 1

	print("---------------------------------------")
	print("共 %d 项检查，失败 %d 项" % [checks, failures])
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, failures, EXPECTED_CHECKS])
	if failures == 0:
		print("PASS")
		quit(0)
	else:
		print("FAIL")
		quit(1)


# ---------------------------------------------------------------- 夹具

func _new_battle() -> Battle:
	var b := Battle.new()
	var player := Unit.from_dict({ "id": "player", "name": "旅行者", "hp": 60 })
	var enemy := Unit.from_dict({ "id": "enemy", "name": "训练假人", "hp": 9999 })
	var enemies: Array[Unit] = [enemy]
	b.setup(player, enemies, [], table, 20261212)
	return b


func _place(b: Battle, line: String, index: int, hp: int, attack: int = 1) -> Unit:
	var u := Unit.from_dict({
		"id": "rally_u_%s_%d" % [line, index], "name": "受鼓舞的单位", "hp": hp,
		"attack": attack, "owner": "player", "element": Element.NONE,
	})
	b.board.place(u, line, index)
	return u


func _check(condition: bool, message: String) -> void:
	checks += 1
	if condition:
		print("  [ok]   %s" % message)
	else:
		failures += 1
		printerr("  [FAIL] %s" % message)


func _check_eq(actual, expected, message: String) -> void:
	_check(actual == expected, "%s（期望 %s，实际 %s）" % [message, str(expected), str(actual)])


## 给一个单位挂 N 点、duration 回合的鼓舞（直接走 core 的结算是为了测「真路径」）。
func _rally(b: Battle, u: Unit, value: int, duration: int) -> void:
	b._apply_one_effect(b._hq_of("player"), {
		"kind": "stat_mod", "stat": "attack", "value": value,
		"duration": duration, "scope": "friendly_unit", "name": "鼓舞",
	}, {"target": u}, "鼓舞")


func _find_buff(u: Unit, kind: String) -> Buff:
	for bf in u.buffs:
		if bf.kind == kind:
			return bf
	return null


# ---------------------------------------------------------------- 用例

func _test_status_registered() -> void:
	print("[1] 状态表里有 rally，且是 attack 的 passive stat_mod")
	var st := StatusTable.new()
	st.load_from_file("res://data/tables/statuses.json")
	_check(st.has_status("rally"), "statuses.json 注册了 rally")
	var d: Dictionary = st.get_status("rally")
	var effects: Array = d.get("effects", [])
	_check(not effects.is_empty()
		and str((effects[0] as Dictionary).get("kind", "")) == "stat_mod"
		and str((effects[0] as Dictionary).get("stat", "")) == "attack",
		"rally 的效果是 stat_mod/attack（否则 stat_of 读不到）")


func _test_temp_attack() -> void:
	print("[2] 写 duration 的 stat_mod → 攻击力 +N 且挂 rally buff")
	var b := _new_battle()
	var u := _place(b, "player_support", 1, 6, 2)
	_check_eq(b.stat_of(u, "attack"), 2, "基线攻击力")
	_rally(b, u, 2, 2)
	_check_eq(b.stat_of(u, "attack"), 4, "鼓舞 +2 → 攻击 2→4")
	var bf := _find_buff(u, "rally")
	_check(bf != null and bf.stacks == 2 and bf.duration == 2,
		"rally buff = 2 层 / 剩 2 回合（实际 %s）" % ("null" if bf == null else bf.describe()))


func _test_stack_cap() -> void:
	print("[3] 重复鼓舞会叠层，但有 5 层上限（防单点滚成免疫级大哥）")
	var b := _new_battle()
	var u := _place(b, "player_support", 1, 30, 1)
	for i in range(4):
		_rally(b, u, 2, 2)
	var bf := _find_buff(u, "rally")
	_check_eq(-1 if bf == null else bf.stacks, 5, "4 次 +2 鼓舞被封顶在 5 层")


func _test_expiry() -> void:
	print("[4] 鼓舞到期自动消失（这是「临时」的全部意义）")
	var b := _new_battle()
	var u := _place(b, "player_support", 1, 6, 2)
	_rally(b, u, 3, 2)
	_check_eq(b.stat_of(u, "attack"), 5, "挂上后 2→5")
	u.tick_buffs()
	_check_eq(b.stat_of(u, "attack"), 5, "剩 1 回合时仍然生效")
	u.tick_buffs()
	_check_eq(b.stat_of(u, "attack"), 2, "回合数用完 → 回到原生攻击力 2")
	_check(_find_buff(u, "rally") == null, "rally buff 已被移除")


func _test_permanent_unchanged() -> void:
	print("[5] 不写 duration 的老路径必须一字不变（永久 t.attack += N）")
	var b := _new_battle()
	var u := _place(b, "player_support", 1, 6, 1)
	b._apply_one_effect(b._hq_of("player"), {
		"kind": "stat_mod", "stat": "attack", "value": 3,
		"scope": "friendly_unit", "name": "旧式永久强化",
	}, {"target": u}, "旧式")
	_check_eq(b.stat_of(u, "attack"), 4, "永久 +3（1→4）")
	_check(_find_buff(u, "rally") == null, "永久路径不产生 rally buff")
	u.tick_buffs()
	_check_eq(b.stat_of(u, "attack"), 4, "过了回合依然 +3（不衰减）")


func _test_mondstadt_payoff() -> void:
	print("[6] 蒙德 T6「自由之风」：抽 2 + 全体鼓舞 +1（不再是永久加攻）")
	var b := _new_battle()
	b.set_nation("player", "mondstadt")
	var u := _place(b, "player_support", 1, 6, 3)
	# 【2026-12-13 消耗式国情值】攒点不再自动结算，必须显式花掉。
	b.charge_event("player", "turn_start", 10)
	var claimed0: Array = b.nation_claimed.get("player", [])
	_check(not claimed0.has(6), "攒够 6 点但没花 → 不自动生效（消耗式）")
	_check(b.use_nation_payoff("player", 6), "6 点档「自由之风」能花掉")
	var claimed: Array = b.nation_claimed.get("player", [])
	_check(claimed.has(6), "6 点档「自由之风」已结算（实际已领 %s）" % str(claimed))
	_check_eq(b.stat_of(u, "attack"), 4, "全体得到 +1 鼓舞（3→4）")
	var bf := _find_buff(u, "rally")
	_check(bf != null and bf.duration > 0, "是**临时**鼓舞而不是永久加攻（否则一年后还在 +1）")
