extends "res://tests/lib/test_base.gd"
## 【第三十七轮】敌人元素盾（§42）真对局接线测试。
##
## 背景：`enemies.json` 里 `hydro_mage` 有 `auras: [water 12U innate]`，core 的
## `Unit.absorb_elemental_shield` / `tick_innate_shield` 也早就写好、有 tests/elemental_shield_test 覆盖，
## 但 **真对局从没接上**：`battle_screen._level_entry()` 不返回 auras、`Board._make_hq()` 也不读 auras，
## 于是四关里「带水盾的法师」这一关和普通关卡一模一样（水盾只在单元测试里存在）。
## 本轮把 auras 挂到敌方总部（UI 对局里真正被打的目标）并让总部也走盾的重生计时。
##
## 运行：godot --headless --path . --script res://tests/enemy_aura_test.gd

const EXPECTED_CHECKS := 21

var _screen: Control = null
var _battle = null


func _initialize() -> void:
	GameState.story_chapter = ""
	GameState.tutorial_deck = ""
	GameState.selected_deck = "res://data/decks/deck_01.json"
	GameState.selected_level = 3
	GameState.seed_value = 20261229
	GameState.seed_locked = true
	GameState.deck_locked = true

	# ---------- [1] 数据层：_level_entry 是否把 auras 带出来 ----------
	var scr = load("res://src/ui/battle_screen.gd").new()
	_check(scr != null, "[1] battle_screen.gd 可实例化")
	var lv3: Dictionary = scr.call("_level_entry", 3) if scr != null else {}
	_check(str(lv3.get("id", "")) == "hydro_mage",
		"[2] 第 4 关（下标 3）是水法师（%s）" % str(lv3.get("id", "")))
	var au = lv3.get("auras", null)
	_check(typeof(au) == TYPE_ARRAY and (au as Array).size() == 1,
		"[3] _level_entry(3) 返回 auras 数组（%s）" % str(au))
	var a0: Dictionary = (au as Array)[0] if (typeof(au) == TYPE_ARRAY and (au as Array).size() > 0) else {}
	_check(str(a0.get("element", "")) == "water" and bool(a0.get("innate", false)),
		"[4] auras[0] = water / innate=true（%s）" % str(a0))
	var lv0: Dictionary = scr.call("_level_entry", 0) if scr != null else {}
	var au0 = lv0.get("auras", null)
	_check(typeof(au0) == TYPE_ARRAY and (au0 as Array).is_empty(),
		"[5] 第 1 关（史莱姆）没有 auras")
	if scr != null:
		scr.free()

	# ---------- [2] 静态接线断言（防回潮） ----------
	var bsrc := FileAccess.get_file_as_string("res://src/ui/battle_screen.gd")
	_check(bsrc.contains("\"auras\": e.get(\"auras\", [])"),
		"[6] battle_screen 源码：_level_entry 映射 auras")
	_check(bsrc.contains("ehq[\"auras\"]"),
		"[7] battle_screen 源码：把 level.auras 并进 ehq")
	var bdsrc := FileAccess.get_file_as_string("res://src/core/board.gd")
	_check(bdsrc.contains("\"auras\": d.get(\"auras\", [])"),
		"[8] board.gd 源码：_make_hq 读 auras")

	# ---------- [3] 真场景：选第 4 关 → 敌方总部自带水盾 ----------
	var err: int = int(change_scene_to_file("res://scenes/battle.tscn"))
	_check(err == OK, "[9] change_scene_to_file(battle.tscn)（%d）" % err)
	await process_frame
	await process_frame
	await process_frame
	_screen = current_scene
	_check(_screen != null, "[10] current_scene 就绪")
	if _screen == null:
		_finish()
		return
	_battle = _screen.get("battle")
	_check(_battle != null, "[11] battle 就绪")
	if _battle == null:
		_finish()
		return
	if bool(_battle.call("is_opening")):
		_screen.call("_confirm_mulligan")
	await process_frame

	var ehq: Unit = _battle.get("board").ENEMY_HQ
	_check(ehq.has_innate_shield("water"), "[12] 水法师关的敌方总部带 innate 水盾")
	var sh: Dictionary = ehq.get_innate_shield("water")
	_check(is_equal_approx(float(sh.get("amount", 0.0)), 12.0),
		"[13] 盾量 = 12U（%.2f）" % float(sh.get("amount", 0.0)))
	_check(ehq.innate_template.size() == 1, "[14] innate_template 带上（盾破后按它重生）")

	# ---------- [4] 盾真的在伤害路径上生效 + 总部也会重生 ----------
	var r1: Dictionary = ehq.absorb_elemental_shield(5, "fire", "amplify")
	_check(int(r1.get("absorbed", 0)) == 5 and int(r1.get("hp_damage", 0)) == 0,
		"[15] 5 点伤害被盾全挡（absorbed=%d hp_damage=%d）" % [int(r1.get("absorbed", 0)), int(r1.get("hp_damage", 0))])
	_check(is_equal_approx(float(r1.get("shield_left", -1.0)), 4.5),
		"[16] 火+蒸发削盾 7.5U → 剩 4.5U（%.2f）" % float(r1.get("shield_left", -1.0)))
	var r2: Dictionary = ehq.absorb_elemental_shield(20, "fire", "amplify")
	_check(bool(r2.get("broken", false)) and not ehq.has_innate_shield("water"),
		"[17] 再打一下 → 盾破（broken=%s）" % str(r2.get("broken", false)))
	_battle.call("_settle_status", "enemy")
	_check(not ehq.has_innate_shield("water"), "[18] 破盾后第 1 次结算还没有回来")
	_battle.call("_settle_status", "enemy")
	_battle.call("_settle_status", "enemy")
	_check(ehq.has_innate_shield("water"), "[19] 破盾 3 回合后回补（HQ 也走重生计时）")

	# ---------- [5] 对照组：换回第 1 关就没有盾 ----------
	GameState.selected_level = 0
	_screen.call("_new_battle", 20261229)
	await process_frame
	_battle = _screen.get("battle")
	_check(_battle != null and not _battle.get("board").ENEMY_HQ.has_innate_shield("water"),
		"[20] 第 1 关（史莱姆）的敌方总部没有 innate 水盾")
	_check(_battle != null and _battle.get("board").ENEMY_HQ.innate_template.is_empty(),
		"[21] 第 1 关的敌方总部 innate_template 为空")

	_finish()
