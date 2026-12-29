extends "res://tests/lib/test_base.gd"
## 第三十六轮·动画补齐 的回归检查。
##
## 用户原话（m58311）：「你的动画系统依然没有完善」。
## 本轮补的几处（此前只在 tools/mechanic_lab.gd 里被调过，真对局永远不出现）：
##   · 攻击者本体「冲前 → 弹回」           board_view.lunge()
##   · 受击者本体「左右抖」                 board_view.hit_shake()
##   · 致命一击的大号「暴击」演出            fx_layer.special_damage()（阵亡那一下）
##   · 总部挨打的 hq_hit 演出               fx_layer.hq_hit()
##   · 狂怒第二次攻击的连击星环               fx_layer.combo()
##   · 致死伤害的「伤害数字」（以前只有烟，没有数）
##
## 运行：godot --headless --path . --script res://tests/ui_anim_wire_test.gd

const EXPECTED_CHECKS := 18

var _scene: Control = null
var _battle = null
var _bv = null


func _initialize() -> void:
	GameState.story_chapter = ""
	GameState.tutorial_deck = ""
	GameState.selected_deck = "res://data/decks/deck_01.json"
	GameState.selected_level = 0
	GameState.seed_value = 20261228
	GameState.seed_locked = true
	GameState.deck_locked = true
	_scene = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_scene)
	await process_frame
	await process_frame
	_battle = _scene.get("battle")
	_check(_battle != null, "[1] battle.tscn 就绪")
	if _battle == null:
		_finish()
		return
	if bool(_battle.call("is_opening")):
		_scene.call("_confirm_mulligan")
	await process_frame
	_battle.set("energy", 99)
	_battle.set("max_energy", 99)
	_bv = _scene.get("_board_view")

	# ---- 静态接线：五个入口在真对局路径的源码里被调用 ----
	var anim_src: String = FileAccess.get_file_as_string("res://src/ui/battle_anim.gd")
	_check(anim_src.contains("call(\"hq_hit\", pos)"), "[2] _animate 对总部挨打调 hq_hit")
	_check(anim_src.contains("call(\"special_damage\", pos, dhp)"), "[3] 致命一击走 special_damage")
	_check(anim_src.contains("call(\"combo\""), "[4] 狂怒二连走 combo")
	_check(anim_src.contains("call(\"lunge\""), "[5] 攻击者冲前调 lunge")
	_check(anim_src.contains("call(\"hit_shake\""), "[6] 受击者抖动调 hit_shake")
	_check(anim_src.contains("call(\"special_damage\", p2, lethal)"), "[7] 阵亡分支按死前血量补 special_damage")
	var bv_src: String = FileAccess.get_file_as_string("res://src/ui/board_view.gd")
	_check(bv_src.contains("func lunge(") and bv_src.contains("func hit_shake("), "[8] board_view 有 lunge/hit_shake")
	_check(bv_src.contains("_motion.get(t, false)"), "[9] _slide_to 对正在做动作的牌让路")

	# ---- 运行时：真打一记普通攻击 ----
	var att := Unit.from_dict({"id": "t_anim_atk", "name": "攻击者", "hp": 30, "attack": 4,
		"owner": "player", "unit_class": "infantry", "element": "none"})
	_battle.get("board").call("place", att, "front", 1)
	var foe := Unit.from_dict({"id": "t_anim_foe", "name": "受击者", "hp": 40, "attack": 1,
		"owner": "enemy", "unit_class": "infantry", "element": "none"})
	_battle.get("board").call("place", foe, "enemy_support", 1)
	_scene.call("_refresh")
	await process_frame
	var legal: Array = _battle.call("legal_attacks", att)
	_check(legal.has(foe), "[10] 攻击者是合法可攻击的（setup 正确）")
	_scene.call("_attack", att, foe)
	await process_frame
	var motion: Dictionary = _bv.get("_motion")
	_check(motion.size() >= 2, "[11] 攻击后攻击者 + 受击者都进入 _motion（%d）" % motion.size())
	_check(int(foe.hp) == 36, "[12] 伤害正常结算（40 → 36，实际 %d）" % int(foe.hp))
	# 等动画跑完（lunge 0.24s / hit_shake 0.2s）→ _motion 清空、tile 回原位
	await create_timer(0.7).timeout
	_check(motion.is_empty(), "[13] 动作播完之后 _motion 清空（%d）" % motion.size())
	var tile: Control = _bv.call("_tile_of", att)
	_check(tile != null, "[14] 能取回攻击者 tile")
	# ---- 运行时：致死一击（10 攻打 4 血）----
	foe.set("hp", 4)
	att.set("attack_count", 0)
	att.set("has_attacked", false)
	_scene.call("_attack", att, foe)
	await process_frame
	_check(int(foe.hp) <= 0, "[15] 致死攻击把目标打到 0 血")
	_check(bool((_battle.get("board").call("position_of", foe) as Array).is_empty()),
		"[16] 阵亡单位从棋盘移除（走 death 分支）")
	await create_timer(0.7).timeout
	_check((_bv.get("_motion") as Dictionary).is_empty(), "[17] 致死演出结束后 _motion 也清空")
	# 狂怒：attack_count 由 core 自增；2 次出手时 combo 分支被走到（静态已查 [4]）
	_check(int(att.attack_count) >= 1, "[18] core 的 attack_count 在出手后自增（%d）" % int(att.attack_count))

	_finish()
