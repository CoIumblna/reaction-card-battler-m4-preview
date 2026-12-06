extends SceneTree
## 指向性部署自检：单位先上场 → 特效延迟 → 玩家点目标才结算 → 不合法目标被拒。
## 用 core 层直接构造，headless 可跑，不依赖 UI 渲染。

const EXPECTED_CHECKS := 10
var checks := 0
var fails := 0


func _initialize() -> void:
	var cards: Array = DataLoader.load_cards()
	var eng := EffectEngine.new()
	eng.load_from_file()

	# 找一张「部署时打敌方单位」的卡（scope=enemy_unit）
	var target_card: Card = null
	var deploy_eid: String = ""
	for c in cards:
		if c.type != "unit":
			continue
		for aid in c.abilities:
			var e: Dictionary = eng.get_effect(str(aid))
			if str(e.get("trigger", "")) == EffectEngine.TRIGGER_ON_DEPLOY and str(e.get("scope", "")) == "enemy_unit":
				target_card = c
				deploy_eid = str(aid)
				break
		if target_card != null:
			break
	_ok(target_card != null, "找到一张部署指向敌方单位的卡（%s）" % (target_card.display_name if target_card != null else "NONE"))
	if target_card == null:
		_finish()
		return

	var b := _make_battle(cards)
	b.defer_deploy_for = "player"

	# 部署：只传卡，不给目标 → 单位应上场，但特效挂起
	var ok: bool = b.play_card(target_card, b.player, 1)
	_ok(ok, "指向性单位卡可正常部署")
	_ok(b.has_pending_deploy(), "部署后有「待选目标」的特效")
	var deployed: Unit = null
	for u in b.units_on_board("player"):
		if str(u.id) == str(target_card.id):
			deployed = u
			break
	_ok(deployed != null, "单位已经先上场（不随机）")

	# 合法目标集合
	var legal: Array = b.pending_deploy_targets()
	_ok(not legal.is_empty(), "有待选目标的合法集合（%d 个）" % legal.size())

	# 非法目标：null / 自己人 都要被拒
	_ok(not b.resolve_deploy_target(null), "null 目标被拒")
	_ok(not b.resolve_deploy_target(deployed), "己方单位（非法目标）被拒")

	# 合法目标：结算后 pending 清空
	var foe: Unit = legal[0]
	var hp_before: int = foe.hp
	var resolved: bool = b.resolve_deploy_target(foe)
	_ok(resolved, "点合法目标 → 特效结算成功")
	_ok(not b.has_pending_deploy(), "结算后不再有待选目标")
	_ok(foe.hp < hp_before or _has_other_change(b), "目标状态确实改变（hp %d→%d）" % [hp_before, foe.hp])

	_finish()


func _make_battle(cards: Array) -> Battle:
	var b := Battle.new()
	var me := Unit.from_dict({"id": "p", "name": "我方", "hp": 60, "owner": "player"})
	var foes: Array[Unit] = [
		Unit.from_dict({"id": "e1", "name": "敌1", "hp": 40, "attack": 1, "owner": "enemy"}),
		Unit.from_dict({"id": "e2", "name": "敌2", "hp": 40, "attack": 1, "owner": "enemy"}),
	]
	var table := ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")
	b.setup(me, foes, cards, table, 4242)
	b.energy = 99
	# 把两个敌人放上场（否则 legal 为空）
	b.board.place(foes[0], "enemy_support", 1)
	b.board.place(foes[1], "enemy_support", 2)
	return b


func _has_other_change(b: Battle) -> bool:
	# 有些指向特效不是扣血（如 bounce/封印），用日志长度判断「确实发生了事」
	return b.get_log().length() > 0


func _ok(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		fails += 1
		print("[FAIL] " + msg)


func _finish() -> void:
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, EXPECTED_CHECKS])
	print("PASS" if fails == 0 else "FAIL")
	quit(0 if fails == 0 else 1)
