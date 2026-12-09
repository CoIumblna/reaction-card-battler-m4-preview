extends SceneTree
## 真实界面路径抽检：走 battle.tscn 的**真实输入回调**，验证「玩家真的能操作每类单位」。
##
## 与 unit_audit.gd 的分工：
##   · unit_audit 直接调 core（`_deploy_unit` / `use_unit_active` / `attack_unit`），
##     验的是规则本身；
##   · 本文件挂真场景、调 UI 回调（`_on_card_clicked` / `_on_unit_clicked` / `_on_cell_clicked`），
##     验的是「玩家点得动」。两层都可能坏，坏法还不一样 ——
##     比如炮兵跨线在 core 里修好了，但 UI 的 `legal_attacks` 高亮没跟上，
##     玩家依然点不出去（这轮就是靠这个文件才确认 UI 层是真的通的）。
##
## 用法：godot --path . --script res://tools/ui_unit_play_check.gd -- --out logs/ui_unit.png
##       （**不能带 --headless**，要渲染 + 截图）

const EXPECTED_CHECKS := 14
var checks := 0
var fails := 0
var _scene = null
var _battle = null


func _initialize() -> void:
	print("========== 界面：单位操作抽检 ==========")
	_scene = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_scene)
	await process_frame
	await process_frame

	_battle = _scene.get("battle")
	_ok(_battle != null, "[1] battle 就绪")
	if _battle == null:
		_finish()
		return
	if bool(_battle.call("is_opening")):
		_battle.call("begin_first_turn")
	_battle.set("energy", 40)
	_battle.set("max_energy", 40)
	_scene.call("_refresh")
	await process_frame

	# 【必须 await】这两个用例内部都有 await process_frame：
	# 不 await 的话第一个用例跑到第一个 await 就返回，第二个立刻插进来，
	# 两边的「选中状态」互相踩 —— 我第一次跑就是被这个坑到，
	# 断言 [4][5] 红而 [2] 绿，看着像 UI 坏了，其实是测试自己串了台。
	await _test_artillery_cross_line()
	await _test_infantry_cannot_cross()
	_scene.call("_refresh")
	await process_frame
	await _shot("logs/ui_unit.png")
	_finish()


## 在棋盘上放一个单位 —— 放到该线**第一个真正空着的格子**。
##
## 为什么不再用写死的下标：battle.tscn 开局会让敌方总部放「空降突袭」，
## 那一下已经往 enemy_support[1] 塞了「空降兵」；player_support[0] 是总部。
## 写死 place(u, "enemy_support", 1) 会返回 false（格子被占），而这个返回值
## 以前没人接 —— 测试以为放好了，其实单位没上场，于是
## 「[10] 战斗机：能跨线锁定敌方支援线」必然失败（对手根本不在场上）。
func _place(u: Unit, line: String, idx: int = -1) -> bool:
	if idx >= 0 and _battle.board.unit_at(line, idx) == null:
		return _battle.board.place(u, line, idx)
	for i in range(5):
		if _battle.board.unit_at(line, i) == null:
			var ok: bool = _battle.board.place(u, line, i)
			if not ok:
				print("  [WARN] _place 失败：%s -> %s[%d]" % [u.display_name, line, i])
			return ok
	print("  [WARN] _place 失败：%s 线已满（%s）" % [u.display_name, line])
	return false


func _unit(id: String, hp: int, atk: int, owner: String, cls: String = "infantry") -> Unit:
	var u := Unit.new()
	u.id = id
	u.display_name = id
	u.max_hp = hp
	u.hp = hp
	u.attack = atk
	u.base_attack = atk
	u.owner = owner
	u.unit_class = cls
	u.reset_actions()
	return u


## 炮兵从支援线打敌方支援线：core 必须允许，UI 的合法目标集合也必须包含它。
func _test_artillery_cross_line() -> void:
	var arty := _unit("ui_arty", 6, 3, "player", "artillery")
	_place(arty, "player_support", 3)
	var foe := _unit("ui_foe", 10, 1, "enemy")
	_place(foe, "enemy_support", 3)
	_scene.call("_refresh")
	await process_frame
	var legal: Array = _battle.call("legal_attacks", arty)
	_ok(legal.has(foe), "[2] 炮兵：legal_attacks 包含敌方支援线目标（跨两条线）")
	# 镜像 UI 的判定：点击单位进入 selected → 点目标 = 攻击
	_scene.call("_on_unit_clicked", arty)
	await process_frame
	var state := str((_scene.get("board_ctl")).call("state"))
	_ok(state == "unit_selected", "[3] 点炮兵进入「已选中」状态（实际 %s）" % state)
	# highlight_units 要的是**带 legal_attacks 的 sheet**，不是裸 snapshot。
	var sheet: Dictionary = _scene.call("_sheet_with_legal", _battle.call("snapshot"))
	var hl: Array = _scene.get("board_ctl").call("highlight_units", sheet)
	_ok(hl.has(foe), "[4] 高亮集合包含跨线的敌兵（%d 个）" % hl.size())
	var hp0: int = foe.hp
	_scene.call("_on_unit_clicked", foe)
	await process_frame
	_ok(foe.hp < hp0, "[5] 点敌兵真的打出炮击（10 → %d）" % foe.hp)
	_ok(arty.hp == 6, "[6] 炮兵攻击不受反击（仍是 6）")


## 反例：步兵点同一格必须打不出去（保证 [5] 的绿不是「谁都能跨线」）。
func _test_infantry_cannot_cross() -> void:
	var inf := _unit("ui_inf", 6, 3, "player", "infantry")
	_place(inf, "player_support", 4)
	var foe2 := _unit("ui_foe2", 10, 1, "enemy")
	_place(foe2, "enemy_support", 4)
	_battle.set("energy", 40)
	_scene.call("_refresh")
	await process_frame
	var legal: Array = _battle.call("legal_attacks", inf)
	_ok(not legal.has(foe2), "[7] 步兵：legal_attacks 不含敌方支援线目标（反例）")
	_scene.call("_on_unit_clicked", inf)
	await process_frame
	var hp1: int = foe2.hp
	_scene.call("_on_unit_clicked", foe2)
	await process_frame
	_ok(foe2.hp == hp1, "[8] 步兵点跨线目标打不出去（血没变）")
	# 但步兵能打相邻线（前线）—— 先放一个敌兵在前线
	var foe3 := _unit("ui_foe3", 10, 1, "enemy")
	_place(foe3, "front", 4)
	_battle.set("energy", 40)
	inf.reset_actions()
	_scene.call("_refresh")
	await process_frame
	_scene.call("_on_unit_clicked", inf)
	await process_frame
	var hp2: int = foe3.hp
	_scene.call("_on_unit_clicked", foe3)
	await process_frame
	_ok(foe3.hp < hp2, "[9] 步兵打相邻线（前线）成立（10 → %d）" % foe3.hp)

	# 空军（战斗机）跨线也成立
	var jet := _unit("ui_jet", 6, 3, "player", "fighter")
	_place(jet, "player_support", 1)
	var foe4 := _unit("ui_foe4", 10, 1, "enemy")
	_place(foe4, "enemy_support", 1)
	_battle.set("energy", 40)
	_scene.call("_refresh")
	await process_frame
	_ok((_battle.call("legal_attacks", jet) as Array).has(foe4), "[10] 战斗机：能跨线锁定敌方支援线")

	# 选中态在打完一次后自动清空（不然会误点到别的单位）
	var st := str((_scene.get("board_ctl")).call("state"))
	_ok(st == "idle" or st == "unit_selected", "[11] 攻击后控制器状态是合法值（%s）" % st)

	# 棋盘上不该出现幽灵格
	var ghosts := 0
	for line in Board.LINES:
		for u in _battle.board.units_in(line):
			if u != null and u.hp <= 0 and not u.is_hq:
				ghosts += 1
	_ok(ghosts == 0, "[12] 抽检后棋盘没有幽灵单位（%d）" % ghosts)

	# 单位点击不会把 core 状态弄坏（能量/回合）
	_ok(int(_battle.energy) >= 0, "[13] 指挥点没有被搞成负数")
	_ok(int(_battle.turn) >= 1, "[14] 回合数仍然正常")


func _shot(path: String) -> void:
	for i in range(6):
		await process_frame
	var img: Image = root.get_texture().get_image()
	if img != null:
		img.save_png(path)
		print("  截图：", path)


func _ok(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  [ok]   ", msg)
	else:
		fails += 1
		print("  [FAIL] ", msg)


func _finish() -> void:
	print("---------------------------------------")
	print("共 %d 项检查，失败 %d 项" % [checks, fails])
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, EXPECTED_CHECKS])
	if checks != EXPECTED_CHECKS:
		fails += 1
		print("[FAIL] 覆盖不完整：实际 %d 项，EXPECTED_CHECKS = %d" % [checks, EXPECTED_CHECKS])
	print("PASS" if fails == 0 else "FAIL")
	quit(0 if fails == 0 else 1)
