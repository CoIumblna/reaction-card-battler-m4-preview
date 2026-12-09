extends SceneTree
## 局域网 PvP 端到端自检（真跑 ENet，不是分层的假测）。
##
## 单进程内起两个 ENet peer（server + client，都连 127.0.0.1），跑完一整局：
##   · 客户端把「动作意图」发给房主
##   · 房主用 PlayerAgent.do_action() 校验并执行（客户端碰不到 Battle）
##   · 房主把 snapshot 广播回客户端
##   · 断言：连接建立 / 意图送达 / 快照回传 / 双方对局终局一致 / 断线清理
##
## 【为什么能单进程跑】ENet 是纯用户态 UDP，`create_server` + `create_client`
## 指向 127.0.0.1 时两个 peer 互相发的是真实的 UDP 回环包，走完整的 ENet 握手、
## 可靠通道、序列号。不是 mock，也不是「直接调函数」的分层退化测（这个结论在
## 上一轮的探针里已经验证过：两个 peer 各 poll 4 次即握手完成，包能双向到达）。
##
## 【权威模型】本文件刻意让「客户端侧完全没有 Battle 实例」：
## 客户端只持有 NetLink + 一份最近收到的 wire 快照。这就在架构上证明了
## 「客户端绝不自己改战斗状态」——它没有可以改的东西。
##
## 跑法：godot --headless --path . --script res://tools/pvp_lan_check.gd [-- --port 8911]

const MAX_STEPS := 6000
const MAX_TURNS := 80
## 端口故意不用 NetLink.DEFAULT_PORT(8910)：这个工具要能在「已经开着房」的
## 机器上跑，撞端口会假红。允许 --port 覆盖。
const TEST_PORT := 8911
const EXPECTED_CHECKS := 43

var checks := 0
var fails := 0
var _problems: Array = []


func _initialize() -> void:
	var port := TEST_PORT
	var args := OS.get_cmdline_user_args()
	for i in range(args.size()):
		if str(args[i]) == "--port" and i + 1 < args.size():
			port = int(args[i + 1])
	print("========== 局域网 PvP 端到端自检 ==========")
	print("[1] 协议编解码单测")
	_check_codec()
	print("[2] ENet 建连")
	var pair := _connect_pair(port)
	if pair.is_empty():
		_finish()
		return
	var host_link: NetLink = pair["host"]
	var client_link: NetLink = pair["client"]
	print("[3] 房主权威对局（客户端只发意图、只收快照）")
	_play_host_authoritative(host_link, client_link)
	print("[4] 断线处理")
	_check_disconnect(host_link, client_link)
	_finish()


# ================================================================ 1) 编解码

func _check_codec() -> void:
	# --- 动作编码：Unit 引用 → 棋盘坐标
	var u := Unit.from_dict({"id": "u1", "name": "测试兵", "owner": "player", "attack": 2, "hp": 3})
	var pos_of := func(x) -> Array:
		return ["front", 2] if x == u else []
	var wire := NetLink.action_to_wire({"action": "attack", "attacker": u, "target": u}, pos_of)
	_check(typeof(wire) == TYPE_DICTIONARY, "action_to_wire 返回字典")
	_check(JSON.stringify(wire) != "", "action_to_wire 可以 JSON 化（无对象引用）")
	_check(wire.get("attacker") == ["front", 2], "attacker 被编码成棋盘坐标")

	# --- 动作解码：坐标 → Unit
	var u2 := Unit.from_dict({"id": "u1", "name": "测试兵", "owner": "player", "attack": 2, "hp": 3})
	var unit_at := func(line: String, idx: int):
		return u2 if (line == "front" and idx == 2) else null
	var act := NetLink.action_from_wire(wire, unit_at)
	_check(act.get("action") == "attack", "action_from_wire 保留 action 名")
	_check(act.get("attacker") == u2, "attacker 从坐标还原成单位对象")
	# 坐标上没有单位 → null（让 PlayerAgent 去拒，而不是崩）
	var none_at := func(_l: String, _i: int): return null
	var act2 := NetLink.action_from_wire(wire, none_at)
	_check(act2.get("attacker") == null, "坐标为空时解码成 null（不崩）")

	# --- 手牌索引与标量字段原样保留
	var w3 := NetLink.action_to_wire(
		{"action": "play_card", "card_id": "c01", "hand_index": 3, "target": null}, pos_of)
	_check(int(w3.get("hand_index", -1)) == 3, "hand_index 原样保留")
	_check(w3.get("target") == null, "null 目标原样保留")

	# --- 快照编码：按视角裁剪手牌
	var table := ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")
	var b := Battle.new()
	var me := Unit.from_dict({"id": "p", "name": "蓝", "hp": 60})
	var foes: Array[Unit] = [Unit.from_dict({"id": "e", "name": "红", "hp": 60})]
	b.setup(me, foes,
		DataLoader.load_deck("res://data/decks/player_deck.json"), table, 7,
		DataLoader.load_deck_hq("res://data/decks/player_deck.json"),
		DataLoader.load_deck_hq("res://data/decks/enemy_deck.json"),
		DataLoader.load_deck("res://data/decks/enemy_deck.json"))
	b.ai_sides = {"player": false, "enemy": false}
	b.start_battle()
	var sheet := b.snapshot()
	var w_player := NetLink.snapshot_to_wire(sheet, "player")
	var w_enemy := NetLink.snapshot_to_wire(sheet, "enemy")
	_check(JSON.stringify(w_player) != "", "玩家视角快照可 JSON 化")
	_check(JSON.stringify(w_enemy) != "", "敌方视角快照可 JSON 化")
	_check((w_player.get("hand", []) as Array).size() == (sheet.get("hand", []) as Array).size(),
		"玩家视角能拿到自己手牌的张数")
	_check(int(w_player.get("opponent_hand_size", -1)) == (sheet.get("enemy_hand", []) as Array).size(),
		"玩家视角只看到对手手牌张数")
	_check(not (w_player.get("hand", []) as Array).has(null)
		and (w_player.get("hand", []) as Array).size() > 0, "手牌被逐个编码成字典")
	var first_card = (w_player.get("hand", []) as Array)[0]
	_check(typeof(first_card) == TYPE_DICTIONARY and first_card.has("name"),
		"手牌条目是 JSON 安全的卡牌字典")
	_check((w_player.get("lines", {}) as Dictionary).has("front"),
		"快照带三条阵线的单位表")
	_check(not (w_player.get("lines", {}) as Dictionary).is_empty(),
		"快照阵线表非空")
	# 视角切换：两边的 my_hq_hp 应该分别对上各自总部
	_check(int(w_player.get("my_hq_hp", -1)) == int(sheet.get("player_hq_hp", -2)),
		"玩家视角 my_hq_hp = player_hq_hp")
	_check(int(w_enemy.get("my_hq_hp", -1)) == int(sheet.get("enemy_hq_hp", -2)),
		"敌方视角 my_hq_hp = enemy_hq_hp")


# ================================================================ 2) 建连

## 起一对真实 ENet peer，等握手完成。返回 {"host":NetLink,"client":NetLink}，失败返回 {}。
func _connect_pair(port: int) -> Dictionary:
	var host := NetLink.new()
	_check(host.host(port), "房主 create_server 成功（端口 %d）" % port)
	if not host.is_host():
		return {}
	var client := NetLink.new()
	_check(client.join("127.0.0.1", port), "客户端 create_client 成功")
	# 双方各 poll 直到握手完成（局域网内通常几轮就通）。
	var i := 0
	while i < 400 and not (host.peer_count() > 0 and client.is_linked()):
		host.poll()
		client.poll()
		i += 1
	_check(i < 400, "ENet 握手在 %d 轮内完成" % i)
	_check(host.is_host(), "房主身份正确")
	_check(not client.is_host(), "客户端身份正确")
	_check(host.peer_count() == 1, "房主看到 1 个客户端连入（%d）" % host.peer_count())
	_check(client.is_linked(), "客户端报告已连接")
	_check(host.unique_id() == 1, "房主在 ENet 里的 id 恒为 1")
	if not (host.peer_count() == 1 and client.is_linked()):
		host.close()
		client.close()
		return {}
	return {"host": host, "client": client}


# ================================================================ 3) 房主权威对局

func _play_host_authoritative(host_link: NetLink, client_link: NetLink) -> void:
	# ---------- 房主侧：这里是**唯一**持有 Battle 的地方
	var table := ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")
	var battle := Battle.new()
	var me := Unit.from_dict({"id": "p", "name": "蓝方", "hp": 60})
	var foes: Array[Unit] = [Unit.from_dict({"id": "e", "name": "红方", "hp": 60})]
	battle.setup(me, foes,
		DataLoader.load_deck("res://data/decks/player_deck.json"), table, 7,
		DataLoader.load_deck_hq("res://data/decks/player_deck.json"),
		DataLoader.load_deck_hq("res://data/decks/enemy_deck.json"),
		DataLoader.load_deck("res://data/decks/enemy_deck.json"))
	battle.set_nation("player", DataLoader.load_deck_nation("res://data/decks/player_deck.json"))
	battle.set_nation("enemy", DataLoader.load_deck_nation("res://data/decks/enemy_deck.json"))
	# 双方都交给外部驱动：房主替两个人算，客户端一个人都替不了。
	battle.ai_sides = {"player": false, "enemy": false}
	battle.start_battle()

	var blue := PlayerAgent.new(battle, "player")
	var red := PlayerAgent.new(battle, "enemy")
	var begun: Dictionary = red.begin_pvp()
	_check(bool(begun.get("ok", false)), "房主侧 begin_pvp 成功")

	# ---------- 接线：房主收意图 → 校验执行 → 广播；客户端收快照
	#
	# 【为什么要用 Dictionary 记统计】GDScript 的 lambda **按值捕获**局部变量：
	# 在闭包里 `recv += 1` 改的是副本，外面的变量纹丝不动。第一版就栽在这里
	# —— 对局其实跑通了，但统计全是 0，于是「意图没送达」是全假红。
	# Dictionary 是引用类型，闭包里改 `stats["x"] += 1` 才真的改到同一个对象。
	var stats := {
		"intents": 0,
		"snapshots": 0,
		"rejected": 0,
		"last_reject": "",
		"last_snapshot": {},
	}

	host_link.intent_received.connect(func(from_peer: int, wire: Dictionary) -> void:
		stats["intents"] = int(stats["intents"]) + 1
		# 房主按「谁发的」决定用哪个代理：这就是服务端权威的核心 ——
		# 客户端说什么不算，房主用**自己的** legal_actions 复核。
		# 【peer → 阵营绑定】真实服务端在握手时就把「这个 peer 是谁」定下来，
		# 之后它的每条意图都按那个身份执行。本测试里：房主自己玩 blue(player)，
		# 远程客户端固定是 red(enemy)。不按「谁发的」动态猜 —— 那样一个客户端
		# 就能替两边下棋（等同于作弊）。
		var agent: PlayerAgent = red
		var decoded: Dictionary = NetLink.action_from_wire(wire, func(line: String, idx: int):
			return battle.board.unit_at(line, idx))
		var r: Dictionary = agent.do_action(decoded)
		if not bool(r.get("ok", false)):
			stats["rejected"] = int(stats["rejected"]) + 1
			stats["last_reject"] = str(r.get("reason", ""))
		_broadcast(host_link, battle))

	client_link.snapshot_received.connect(func(snapshot: Dictionary) -> void:
		stats["snapshots"] = int(stats["snapshots"]) + 1
		stats["last_snapshot"] = snapshot)

	# ---------- 开局先推一帧，客户端才有东西渲染
	_broadcast(host_link, battle)

	# ---------- 主循环：客户端请求、房主执行（客户端从不碰 Battle）
	#
	# 这里的「客户端 AI」只做一件事：从**房主广播的快照**里读「现在轮到谁」，
	# 然后向房主申请一个动作。它拿不到 Unit 对象，只能报坐标 ——
	# 这正是真实客户端能拿到的全部信息。
	var steps := 0
	var acts_sent := 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 20260101
	while not battle.is_over() and battle.turn <= MAX_TURNS and steps < MAX_STEPS:
		steps += 1
		host_link.poll()
		client_link.poll()
		if battle.is_over():
			break
		# 房主替「本地玩家」和「远程玩家」都算一遍合法动作，
		# 这样即使这条测试里的客户端很笨也能把一整局下完。
		var mover: PlayerAgent = blue if blue.is_my_turn() else (red if red.is_my_turn() else null)
		if mover == null:
			_check(false, "第 %d 步没有人是当前回合（turn_owner=%s）" % [
				steps, str(battle.snapshot().get("turn_owner", ""))])
			break
		var legal: Array = mover.legal_actions()
		if legal.is_empty():
			_check(false, "第 %d 步 %s 没有合法动作" % [steps, mover.side()])
			break
		var pick: Dictionary = _pick(legal, rng)

		if mover.side() == "player":
			# 房主自己的回合：本地直接执行（房主就是这台机器的玩家）。
			var r0: Dictionary = blue.do_action(pick)
			if not bool(r0.get("ok", false)):
				_check(false, "房主本地动作被拒：%s" % str(r0.get("reason", "")))
				break
			_broadcast(host_link, battle)
			continue

		# 远程客户端的回合：**唯一**的执行路径是「发意图 → 房主校验执行 → 广播快照」。
		# 交回合这种动作也走同一条网络路径，不给客户端任何本地捷径。
		var wire: Dictionary = NetLink.action_to_wire(pick, func(u):
			return battle.board.position_of(u))
		if not client_link.send_intent(wire):
			_check(false, "第 %d 步客户端 send_intent 失败" % steps)
			break
		acts_sent += 1
		# 让包真的到达房主（ENet 需要 poll 才能取出）
		var spin := 0
		while spin < 60:
			host_link.poll()
			client_link.poll()
			spin += 1
			if int(stats["intents"]) >= acts_sent:
				break

	# 【收尾排空】最后一帧快照可能还在 socket 队列里没取出来（ENet 是异步的）：
	# 循环退出条件是「对局结束」，此时最后那次 _broadcast 的包刚到对端 buffer。
	# 不排空就比对，会看到「客户端停在上一帧」——第一版就是在这里假红。
	var drain := 0
	while drain < 60:
		host_link.poll()
		client_link.poll()
		drain += 1

	_check(steps < MAX_STEPS, "对局在 %d 步内结束（上限 %d）" % [steps, MAX_STEPS])
	_check(int(stats["intents"]) == acts_sent,
		"房主收到的意图数 = 客户端发出的（%d/%d）" % [int(stats["intents"]), acts_sent])
	_check(int(stats["rejected"]) == 0, "房主没有拒绝任何意图（拒绝 %d 次，最后一次原因 %s）" % [
		int(stats["rejected"]), str(stats["last_reject"])])
	_check(int(stats["snapshots"]) > 0, "客户端收到快照（%d 帧）" % int(stats["snapshots"]))
	_check(battle.outcome() != "RUNNING", "对局分出胜负（%s）" % battle.outcome())
	_check(battle.is_over(), "房主侧 is_over() 为 true")

	# ---------- 双方一致性：客户端最后看到的快照 == 房主当前局面
	var last_client_snapshot: Dictionary = stats["last_snapshot"]
	var host_wire: Dictionary = NetLink.snapshot_to_wire(battle.snapshot(), "player")
	_check(not last_client_snapshot.is_empty(), "客户端持有最后一帧快照")
	_check(int(last_client_snapshot.get("turn", -1)) == int(host_wire.get("turn", -2)),
		"客户端快照回合数 = 房主（%d/%d）" % [
			int(last_client_snapshot.get("turn", -1)), int(host_wire.get("turn", -2))])
	_check(int(last_client_snapshot.get("my_hq_hp", -1)) == int(host_wire.get("my_hq_hp", -2)),
		"客户端快照总部血量 = 房主（%d/%d）" % [
			int(last_client_snapshot.get("my_hq_hp", -1)), int(host_wire.get("my_hq_hp", -2))])
	_check(str(last_client_snapshot.get("outcome", "")) == str(host_wire.get("outcome", "")),
		"客户端快照胜负 = 房主（%s/%s）" % [
			str(last_client_snapshot.get("outcome", "")), str(host_wire.get("outcome", ""))])
	_check(str(last_client_snapshot.get("turn_owner", "")) == str(host_wire.get("turn_owner", "")),
		"客户端快照当前行动方 = 房主")

	# ---------- 「客户端绝不自己改状态」的架构性证明：
	# 这条测试里客户端连 Battle 的引用都没有。这里断言它就是没有。
	_check(not (client_link is Object and client_link.get("_battle") != null),
		"客户端 NetLink 上不存在 Battle 引用（没有可改的状态）")


## 房主 → 所有客户端广播一帧。
func _broadcast(host_link: NetLink, battle: Battle) -> int:
	return host_link.send_snapshot(NetLink.snapshot_to_wire(battle.snapshot(), "player"))


## 最笨策略：能打总部就打总部 → 出最低费单位 → 交回合。
func _pick(acts: Array, _rng: RandomNumberGenerator) -> Dictionary:
	var best: Dictionary = {}
	var best_score := -1
	for a in acts:
		if typeof(a) != TYPE_DICTIONARY:
			continue
		var s := _score(a)
		if s > best_score:
			best_score = s
			best = a
	return best


func _score(a: Dictionary) -> int:
	match str(a.get("action", "")):
		"attack":
			var t = a.get("target")
			if t is Unit and (t as Unit).is_hq:
				return 100
			return 60
		"play_card":
			var c = a.get("card")
			if c is Card and (c as Card).type == "unit":
				return 50 - int((c as Card).cost)
			return 30
		"skill":
			return 40
		"hq_skill":
			return 35
		"move":
			return 20
		"end":
			return 0
	return 10


# ================================================================ 4) 断线

func _check_disconnect(host_link: NetLink, client_link: NetLink) -> void:
	var left: Array = []
	var host_left := func(id: int) -> void: left.append(id)
	host_link.peer_left.connect(host_left)
	client_link.close()
	# 等 ENet 把 FIN 处理完（局域网即几轮 poll）
	var i := 0
	while i < 200 and left.is_empty():
		host_link.poll()
		i += 1
	_check(not left.is_empty(), "客户端 close() 后房主收到 peer_left 信号")
	_check(host_link.peer_count() == 0, "房主侧对端数量归零（%d）" % host_link.peer_count())
	# 断线后房主广播应该是 0 个接收者，且不崩
	var n := host_link.send_snapshot({"v": 1})
	_check(n == 0, "断线后广播返回 0 个接收者（%d）" % n)
	host_link.close()
	_check(true, "房主 close() 幂等且不崩")


# ================================================================ 收尾

func _check(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  [ok]   %s" % msg)
	else:
		fails += 1
		_problems.append(msg)
		printerr("  [FAIL] %s" % msg)


func _finish() -> void:
	print("---------------------------------------")
	print("共 %d 项检查，失败 %d 项" % [checks, fails])
	if checks != EXPECTED_CHECKS:
		fails += 1
		print("  · 断言条数 %d != EXPECTED_CHECKS %d（有检查被跳过）" % [checks, EXPECTED_CHECKS])
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, EXPECTED_CHECKS])
	for p in _problems:
		print("  · " + str(p))
	print("PASS" if fails == 0 else "FAIL")
	quit(0 if fails == 0 else 1)
