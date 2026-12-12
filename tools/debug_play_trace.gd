extends SceneTree
## 逐动作追踪：用 AIBrain 决策 + 真实鼠标执行，记录每一步到底发生了什么，
## 特别是「我部署出去的单位去哪了」。

var port = null
var log_lines: Array = []


func _initialize() -> void:
	port = load("res://tools/player_port.gd").new(self)
	var deck := "res://data/decks/deck_01.json"
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("--deck="):
			deck = str(a).substr(7)
	await port.open_game(deck, 20260101)
	await port.confirm_mulligan_if_needed()
	await port.wait_player_turn()
	port.brain = load("res://src/core/ai_brain.gd").new(1) as RefCounted
	var brain = port.brain

	for turn_i in range(8):
		if port.is_over():
			break
		var sn = port.state()
		print("\n===== 回合 %d  能量=%d  手牌=%d  我单位=%d  敌单位=%d  血=%d/%d =====" % [
			int(sn.get("turn", 0)), int(sn.get("energy", 0)),
			(sn.get("hand", []) as Array).size(),
			port.my_units().size(), port.enemy_units().size(),
			int(sn.get("player_hq_hp", 0)), int(sn.get("enemy_hq_hp", 0))])
		for u in port.my_units():
			print("   我方 %s atk=%d hp=%d/%d" % [u.display_name, int(u.attack), int(u.hp), int(u.max_hp)])
		for u in port.enemy_units():
			print("   敌方 %s atk=%d hp=%d/%d" % [u.display_name, int(u.attack), int(u.hp), int(u.max_hp)])

		var phases := ["hq_skill", "skill", "deploy", "field", "order", "counter", "move", "attack"]
		var steps := 0
		while steps < 5 and not port.is_over():
			var did := false
			for ph in phases:
				var act: Dictionary = brain.call("decide_phase", port.battle, "player", ph)
				if act.is_empty():
					continue
				var desc := _describe(act)
				var before_units = port.my_units().size()
				var before_hand = (port.state().get("hand", []) as Array).size()
				var before_hp = _enemy_total_hp()
				var before_my = _my_total_hp()
				var before_energy = int(port.state().get("energy", 0))
				print("      >>> 执行前 energy=%d" % before_energy)
				var ok = await port._exec_like_player(act, "player")
				print("      <<< 执行完 ok=%s" % str(ok))
				await port.settle()
				var after_units = port.my_units().size()
				var after_hand = (port.state().get("hand", []) as Array).size()
				var after_energy = int(port.state().get("energy", 0))
				print("  [%s] %s → ok=%s  能量 %d→%d 手牌 %d→%d 我单位 %d→%d 敌总血 %d→%d 我总血 %d→%d" % [
					ph, desc, str(ok), before_energy, after_energy,
					before_hand, after_hand, before_units, after_units,
					before_hp, _enemy_total_hp(), before_my, _my_total_hp()])
				did = true
				steps += 1
				break
			if not did:
				print("  （本回合无更多动作）")
				break
		if port.is_over():
			break
		# 结束回合，看 AI 干了什么
		var enemy_before = port.enemy_units().size()
		var my_before = _my_total_hp()
		var hq_before = int(port.state().get("player_hq_hp", 0))
		await port.end_turn()
		await port.wait_player_turn()
		var sn2 = port.state()
		print("  ── AI 回合结束：我方单位 %d→%d，我总血 %d→%d，HQ %d→%d" % [
			my_before, _my_total_hp(), my_before, _my_total_hp(),
			hq_before, int(sn2.get("player_hq_hp", 0))])
		for u in port.my_units():
			print("     残存我方 %s hp=%d/%d" % [u.display_name, int(u.hp), int(u.max_hp)])
	quit(0)


func _describe(a: Dictionary) -> String:
	var k := str(a.get("action", ""))
	match k:
		"deploy", "field", "order":
			var c = a.get("card")
			return "%s %s(%d费) target=%s" % [k, str(c.display_name) if c != null else "?",
				int(c.cost) if c != null else -1, str(a.get("target", "-"))]
		"attack":
			var at = a.get("attacker")
			var tg = a.get("target")
			return "attack %s→%s" % [str(at.display_name) if at != null else "?",
				str(tg.display_name) if tg != null else "?"]
		"move":
			var u = a.get("unit")
			return "move %s→index %d" % [str(u.display_name) if u != null else "?", int(a.get("index", -1))]
		"hq_skill", "skill":
			return "%s %s" % [k, str(a.get("effect_id", ""))]
	return k


func _enemy_total_hp() -> int:
	var t := int(port.state().get("enemy_hq_hp", 0))
	for u in port.enemy_units():
		t += int(u.hp)
	return t


func _my_total_hp() -> int:
	var t := 0
	for u in port.my_units():
		t += int(u.hp)
	return t
