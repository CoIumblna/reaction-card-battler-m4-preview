extends SceneTree
## 真实界面路径验证指向性部署：挂 battle.tscn → 塞一张指向部署卡 → 走 _play → 检查进入等待态 → 点目标结算。

const EXPECTED_CHECKS := 10
var checks := 0
var fails := 0
var _scene = null
var _battle = null

func _initialize() -> void:
	print("========== 界面：指向性部署 ==========")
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
	_battle.set("energy", 99)
	_ok(str(_battle.get("defer_deploy_for")) == "player", "[2] 玩家侧部署已开启延迟结算")

	# 找一张部署指向敌方单位的卡
	var cards: Array = DataLoader.load_cards()
	var eng := EffectEngine.new()
	eng.load_from_file()
	var pick: Card = null
	for c in cards:
		if c.type != "unit":
			continue
		for aid in c.abilities:
			var e: Dictionary = eng.get_effect(str(aid))
			if str(e.get("trigger", "")) == EffectEngine.TRIGGER_ON_DEPLOY and str(e.get("scope", "")) == "enemy_unit":
				pick = c
				break
		if pick != null:
			break
	_ok(pick != null, "[3] 找到指向部署卡：%s" % (pick.display_name if pick != null else "NONE"))
	if pick == null:
		_finish()
		return

	# 【必须先给敌方摆一个单位】否则「指向敌方单位」的部署特效没有合法目标
	# （只剩总部，而 scope=enemy_unit 的合法集合不含总部），core 会**自动结算**、
	# 直接清掉 pending —— 于是 [4]/[4b]/[4c]/[4d]/[4e] 全红，看起来像「指向性部署坏了」。
	# 实测就是这么发生的：凯亚的「霜袭」对西风大教堂造成 2 点伤害，pending 立刻被吃掉。
	var dummy := Unit.from_dict({"id": "t_ui_dummy", "name": "界面靶", "hp": 40,
		"attack": 1, "owner": "enemy", "unit_class": "infantry", "element": "none"})
	_battle.get("board").call("place", dummy, "enemy_support", 1)
	_battle.set("enemy_energy", 10)

	# 走真实 _play 路径
	_scene.call("_play", pick, null)
	await process_frame
	_ok(bool(_scene.get("_deploy_pending")), "[4] 部署后 UI 进入「点目标」状态")
	_ok(bool(_battle.call("has_pending_deploy")), "[4b] core 有 pending")

	# 【为什么不用 self.enemies[0]】enemies 里存的是「敌方化身」（不会被打死的那个壳），
	# 它**不在棋盘上**，不是合法目标 —— 真正的目标必须从 pending_deploy_targets() 取。
	# 旧版这里拿化身点，必然 resolve 失败，误报成「点目标后等待态没结束」。
	var targets: Array = _battle.call("pending_deploy_targets")
	_ok(not targets.is_empty(), "[4c] 有合法目标（%d 个）" % targets.size())
	var foe: Unit = targets[0] if not targets.is_empty() else null

	# 【A2 红线】箭头起点必须是**刚部署的那个单位**，不是总部、不是屏幕中央。
	var src_unit: Unit = (_battle.get("pending_deploy") as Dictionary).get("unit")
	var sheet: Dictionary = _battle.call("snapshot")
	var want: Vector2 = _scene.get("_board_view").call("unit_center", src_unit, sheet.get("lines", {}))
	var arrow = _scene.get("_drag_layer")
	var from: Vector2 = arrow.get("_from") if arrow != null else Vector2.ZERO
	_ok(want != Vector2.ZERO, "[4d] 新单位已排进棋盘（能取到坐标）")
	_ok(from.distance_to(want) < 1.0, "[4e] 红箭头从新单位引出（from=%s want=%s）" % [from, want])

	# 点目标（真实回调）
	if foe != null:
		_scene.call("_on_unit_clicked", foe)
		await process_frame
		_ok(not bool(_scene.get("_deploy_pending")), "[5] 点目标后等待态结束")
		_ok(not bool(_battle.call("has_pending_deploy")), "[5b] core pending 已清空")

	_finish()


func _ok(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		fails += 1
		print("[FAIL] " + msg)


func _finish() -> void:
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, EXPECTED_CHECKS])
	print("PASS" if fails == 0 else "FAIL")
	quit(0 if fails == 0 else 1)
