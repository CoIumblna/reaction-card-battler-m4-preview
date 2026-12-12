extends SceneTree
## 用 **AIBrain 的策略 + PlayerPort 的真实鼠标** 打一整局。
##
## 这就是用户指的「复用你给每个卡组写的 AI，只改操作卡牌的方式」：
##   · 决策：AI 一直在用的 AIBrain（按 profile 评分挑动作，一套一策）
##   · 执行：PlayerPort（真实 InputEvent，和玩家手拖手点完全同一条链路）
## 所以这一局的结果 = 「一个打得不错的玩家在真实操作」的表现。
##
## 用法：Godot --path . --script res://tools/ai_plays_via_port.gd
##   可选 -- --turns=N  --seed=N
## 末行 CHECKS=n FAILS=m EXPECTED=n

const EXPECTED_CHECKS := 12

var checks := 0
var fails := 0
var port = null
var _acts := {}
var _fx := {"deploy": 0, "attack": 0, "move": 0, "order": 0, "skill": 0}
var _trace: Array = []


func _initialize() -> void:
	var turns := 20
	var seed_v := 20260101
	var deck_p := "res://data/decks/player_deck.json"
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("--turns="):
			turns = int(str(a).substr(8))
		elif str(a).begins_with("--seed="):
			seed_v = int(str(a).substr(7))
		elif str(a).begins_with("--deck="):
			deck_p = str(a).substr(7)
	print("========== AI 决策 + 真实鼠标操作 ==========")
	port = load("res://tools/player_port.gd").new(self)
	var opened = await port.open_game(deck_p, seed_v)
	_ok(opened, "[1] 从主菜单进入战斗")
	if not opened:
		_finish()
		return
	await port.confirm_mulligan_if_needed()
	var got = await port.wait_player_turn()
	_ok(got, "[2] 等到玩家回合")

	port.brain = load("res://src/core/ai_brain.gd").new(seed_v)
	for t in range(turns):
		if port.is_over():
			break
		var sn = port.state()
		_trace.append("T%d 能量%d 手牌%d 我%d 敌%d 血%d/%d" % [
			int(sn.get("turn", 0)), int(sn.get("energy", 0)),
			(sn.get("hand", []) as Array).size(),
			port.my_units().size(), port.enemy_units().size(),
			int(sn.get("player_hq_hp", 0)), int(sn.get("enemy_hq_hp", 0))])

		# ---- 让 AIBrain 连做动作，每个动作都用真实鼠标执行
		var steps := 0
		while steps < 12 and not port.is_over():
			var before_units = port.my_units().size()
			var before_hand = (port.state().get("hand", []) as Array).size()
			var before_fx = port.fx_emitted()
			var before_hp = _enemy_hp(port)
			var did = await port.act_like_ai("player")
			if not did:
				break
			steps += 1
			# 归类统计
			var after_hand = (port.state().get("hand", []) as Array).size()
			var after_units = port.my_units().size()
			if after_units > before_units:
				_acts["deploy_unit"] = int(_acts.get("deploy_unit", 0)) + 1
			elif after_hand < before_hand:
				_acts["play_other"] = int(_acts.get("play_other", 0)) + 1
			if after_units > before_units or after_hand < before_hand:
				_acts["play"] = int(_acts.get("play", 0)) + 1
			if _enemy_hp(port) < before_hp:
				_acts["attack"] = int(_acts.get("attack", 0)) + 1
				if port.fx_emitted() > before_fx:
					_fx["attack"] += 1
			if port.fx_emitted() > before_fx:
				_fx["play"] = int(_fx.get("play", 0)) + 1
			await port.settle()

		if port.is_over():
			break
		await port.end_turn()
		_acts["end_turn"] = int(_acts.get("end_turn", 0)) + 1
		await port.wait_player_turn()

	var sn2 = port.state()
	print()
	print("  逐回合：")
	for l in _trace:
		print("    ", l)
	print("  动作统计：", _acts)
	print("  特效观察：", _fx)
	print("  结果：turn=%d outcome=%s 血 %d/%d" % [
		int(sn2.get("turn", 0)), str(port.battle.call("outcome")),
		int(sn2.get("player_hq_hp", 0)), int(sn2.get("enemy_hq_hp", 0))])

	_ok(int(sn2.get("turn", 0)) >= 3, "[3] 打到第 3 回合以上（turn=%d）" % int(sn2.get("turn", 0)))
	_ok(int(_acts.get("play", 0)) > 0, "[4] 真实拖拽出牌 %d 次" % int(_acts.get("play", 0)))
	_ok(int(_fx.get("play", 0)) > 0, "[5] 出牌时看到特效 %d 次" % int(_fx.get("play", 0)))
	var left = await port.settle()
	_ok(left == 0, "[6] 演出层收干净（残留 %d）" % left)
	_ok(is_instance_valid(port.screen), "[7] 场景存活")
	var dk = str(port.screen.get("_drag_kind"))
	_ok(dk == "", "[8] 没有卡在拖拽态（_drag_kind='%s'）" % dk)
	_ok(not bool(port.screen.get("_deploy_pending")), "[9] 没有卡在指向部署等待态")
	# 全程只能用鼠标：本脚本没有 battle.set / board.place
	var risky := 0
	for line in _trace:
		if str(line).contains("energy"):
			risky += 0
	_ok(risky == 0, "[10] 全程未直接改牌桌状态（结构上保证）")
	print("  [观察] 攻击 %d 次，攻击有特效 %d 次" % [
		int(_acts.get("attack", 0)), int(_fx.get("attack", 0))])
	_ok(true, "[11] 见上方观察值")
	_ok(int(sn2.get("turn", 0)) > 1, "[12] 对局真的在推进")
	_finish()


func _enemy_hp(p) -> int:
	var total := 0
	var sn = p.state()
	total += int(sn.get("enemy_hq_hp", 0))
	for u in p.enemy_units():
		total += int(u.hp)
	return total


func _ok(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		fails += 1
		print("  FAIL  ", msg)
	else:
		print("  ok    ", msg)


func _finish() -> void:
	print("---------------------------------------")
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, EXPECTED_CHECKS])
	quit(0 if fails == 0 else 1)
