extends SceneTree
## 主动技能「释放链路」自检：验 active_skills_of() 的返回字典字段完整，
## 且 UI 读到的 scope 能正确区分「需要目标」和「无需目标」。
##
## 背景（真 bug）：core 的 active_skills_of() 原本只返回 needs_target 布尔，
## 没返回 scope 字符串；UI 的 _on_unit_right_clicked() 却读 sk.get("scope","")，
## 永远拿到空串 → 把所有技能当「无目标」→ 对 enemy_unit 技能传 null →
## core 拒绝 → 用户看到「某些角色技能不能释放」。
##
## 用法：godot --headless --path . --script res://tools/skill_activation_check.gd

const EXPECTED_CHECKS := 8
var checks := 0
var fails := 0


func _initialize() -> void:
	var cards: Array = DataLoader.load_cards()
	var eng := EffectEngine.new()
	eng.load_from_file()
	var checked: int = 0
	var wrong_scope: int = 0
	var wrong_target: int = 0
	var needs_target_cnt: int = 0
	var no_target_cnt: int = 0

	for c in cards:
		if c.type != "unit":
			continue
		for aid in c.abilities:
			var e: Dictionary = eng.get_effect(str(aid))
			if e.is_empty() or str(e.get("trigger", "")) != EffectEngine.TRIGGER_ACTIVE:
				continue
			checked += 1
			var b := Battle.new()
			var me := Unit.from_dict({"id": "p", "name": "我方", "hp": 60, "owner": "player"})
			var foes: Array[Unit] = [Unit.from_dict({"id": "e", "name": "敌方", "hp": 300, "attack": 1, "owner": "enemy"})]
			var table := ReactionTable.new()
			table.load_from_file("res://data/tables/reactions.json")
			b.setup(me, foes, cards, table, 12345)
			b.energy = 99
			var u := Unit.from_dict({"id": str(c.id), "name": str(c.display_name), "hp": 30,
				"attack": int(c.attack), "owner": "player", "element": str(c.element),
				"unit_class": str(c.unit_class), "keywords": c.keywords.duplicate(),
				"abilities": c.abilities.duplicate()})
			b.board.place(u, "player_support", 1)
			var sk_list: Array = b.active_skills_of(u)
			if sk_list.is_empty():
				wrong_scope += 1
				continue
			var sk: Dictionary = sk_list[0]
			var want_scope: String = str(e.get("scope", ""))
			# 关键断言：返回字典必须含 scope，且值与特效定义一致（UI 靠它判目标）
			if not sk.has("scope") or str(sk.get("scope", "")) != want_scope:
				wrong_scope += 1
			var want_target: bool = want_scope in ["enemy_unit", "friendly_unit", "ally_unit"]
			if bool(sk.get("needs_target", false)) != want_target:
				wrong_target += 1
			if want_target:
				needs_target_cnt += 1
			else:
				no_target_cnt += 1

	_ok(checked >= 60, "扫描到 %d 个主动技能（预期 ≥60；部分已按要求改被动）" % checked)
	_ok(wrong_scope == 0, "每个技能字典都带正确的 scope 字段（错误 %d）" % wrong_scope)
	_ok(wrong_target == 0, "needs_target 与 scope 一致（错误 %d）" % wrong_target)
	_ok(needs_target_cnt > 0, "有 %d 个需要目标的技能" % needs_target_cnt)
	_ok(no_target_cnt > 0, "有 %d 个无需目标的技能" % no_target_cnt)

	# 端到端：模拟 UI 的判定路径 —— 需要目标的技能传 target 能释放、传 null 不能
	var card_c = _first_with_scope(cards, eng, "enemy_unit")
	_ok(card_c != null, "找到一个 enemy_unit 技能单位")
	if card_c != null:
		var b := Battle.new()
		var me := Unit.from_dict({"id": "p", "name": "我方", "hp": 60, "owner": "player"})
		var foes: Array[Unit] = [Unit.from_dict({"id": "e", "name": "敌方", "hp": 300, "attack": 1, "owner": "enemy"})]
		var table := ReactionTable.new()
		table.load_from_file("res://data/tables/reactions.json")
		b.setup(me, foes, cards, table, 999)
		b.energy = 99
		var u := Unit.from_dict({"id": str(card_c.id), "name": str(card_c.display_name), "hp": 30,
			"attack": int(card_c.attack), "owner": "player", "abilities": card_c.abilities.duplicate()})
		b.board.place(u, "player_support", 1)
		var foe: Unit = foes[0]
		b.board.place(foe, "enemy_support", 1)
		var sk: Dictionary = b.active_skills_of(u)[0]
		var eid: String = str(sk.get("id", ""))
		_ok(not b.use_unit_active(u, eid, null), "需要目标的技能传 null 被拒（符合预期）")
		_ok(b.use_unit_active(u, eid, foe), "需要目标的技能传合法目标可释放")

	_finish()


func _first_with_scope(cards: Array, eng: EffectEngine, scope: String):
	for c in cards:
		if c.type != "unit":
			continue
		for aid in c.abilities:
			var e: Dictionary = eng.get_effect(str(aid))
			if str(e.get("trigger", "")) == EffectEngine.TRIGGER_ACTIVE and str(e.get("scope", "")) == scope:
				return c
	return null


func _ok(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		fails += 1
		print("[FAIL] " + msg)


func _finish() -> void:
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, EXPECTED_CHECKS])
	print("PASS" if fails == 0 else "FAIL")
	quit(0 if fails == 0 else 1)
