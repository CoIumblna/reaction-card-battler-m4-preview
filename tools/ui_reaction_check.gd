extends SceneTree
## 真人操作模拟：挂真实 battle.tscn，按「点手牌 → 点目标单位」输入路径，
## 验证「雷击打火附着敌人」是否真的结算超载额外 2 点伤害。
## 跑法（不要 --headless，要出图）：godot --path . --script res://tools/ui_reaction_check.gd


var _scene: Control = null
var _frames: int = 0
var _phase: int = 0
var _lost: int = -1


func _initialize() -> void:
	var ps: PackedScene = load("res://scenes/battle.tscn")
	_scene = ps.instantiate()
	root.add_child(_scene)


func _process(_delta: float) -> bool:
	_frames += 1
	if _phase == 0 and _frames >= 3:
		_phase = 1
		_click()
	elif _phase == 1 and _frames >= 6:
		_phase = 2
		_capture()
	return false


func _click() -> void:
	var battle = _scene.get("battle")
	_scene.call("_confirm_mulligan")

	var foe: Unit = null
	for line in Board.LINES:
		for u in battle.board.units_in(line):
			if u != null and u.owner == "enemy" and not u.is_hq:
				foe = u
				break
		if foe != null:
			break
	if foe == null:
		foe = Unit.from_dict({ "id": "dummy", "name": "木桩", "hp": 40, "attack": 2, "owner": "enemy" })
		battle.board.place(foe, "enemy_support", battle.board.first_empty_unit_slot("enemy_support"))
	foe.max_hp = 40
	foe.hp = 40
	foe.add_or_refresh_aura(Element.FIRE, 1.0, 2)
	var hp0: int = foe.hp

	var card := Card.from_dict({
		"id": "thunder_strike", "name": "雷击", "type": "order", "cost": 1,
		"element": Element.LIGHTNING, "kind": "damage", "power": 5, "target": "enemy",
	})
	battle.hand.append(card)
	battle.energy = 5
	_scene.call("_refresh")

	var idx: int = battle.hand.size() - 1
	print("[UI] 点手牌 #%d（%s）→ 点目标 %s（%d HP，火附着 1U）" % [idx, card.display_name, foe.display_name, hp0])
	_scene.call("_on_card_clicked", idx)
	_scene.call("_on_unit_clicked", foe)
	_scene.call("_refresh")
	_lost = hp0 - foe.hp


func _capture() -> void:
	var battle = _scene.get("battle")
	print("[UI] 实际掉血 %d（期望 7 = 雷击 5 + 超载 2）→ %s" % [_lost, "通过 ✔" if _lost == 7 else "不通过 ✘"])
	print("[UI] 战报末 3 行：")
	for i in range(max(0, battle.log_lines.size() - 3), battle.log_lines.size()):
		print("       " + str(battle.log_lines[i]))
	root.get_texture().get_image().save_png("res://logs/ui_reaction_check.png")
	print("[UI] 截图 -> logs/ui_reaction_check.png")
	quit(0 if _lost == 7 else 1)