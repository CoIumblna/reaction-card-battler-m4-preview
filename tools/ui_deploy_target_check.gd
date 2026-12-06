extends SceneTree
## 真实界面路径验证指向性部署：挂 battle.tscn → 塞一张指向部署卡 → 走 _play → 检查进入等待态 → 点目标结算。

const EXPECTED_CHECKS := 7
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

	# 放一个敌人上场做目标
	var foes: Array = _battle.get("enemies")
	var foe: Unit = foes[0] if foes.size() > 0 else null
	if foe != null:
		_battle.board.place(foe, "enemy_support", 1)

	# 走真实 _play 路径
	_scene.call("_play", pick, null)
	await process_frame
	_ok(bool(_scene.get("_deploy_pending")), "[4] 部署后 UI 进入「点目标」状态")
	_ok(bool(_battle.call("has_pending_deploy")), "[4b] core 有 pending")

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
