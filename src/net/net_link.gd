class_name NetLink
extends RefCounted
## 局域网联机传输层（房主权威 / host-authoritative）。
##
## ## 这东西负责什么、不负责什么
##
## **负责**：把一条「动作意图」从客户端送到房主，把房主的「局面快照」广播回客户端；
## 管理 ENet 对等端（`ENetMultiplayerPeer`）的建立 / 轮询 / 断开。
##
## **不负责**：判断动作合不合法、改战斗状态。这个模块**不认识 Battle**
## —— 它只搬 `Dictionary`。合法性由房主侧的 `PlayerAgent.do_action()` 校验，
## 状态由房主侧的 `Battle` 持有。客户端永远只有一份「别人给我的快照」。
##
## 这条边界是故意的：把传输层做成纯搬运工，才能用单进程两个 peer 把它端到端测穿
## （见 tools/pvp_lan_check.gd），也能保证「客户端偷改本地状态」在架构上就写不出来
## —— 客户端压根没有 Battle 实例。
##
## ## 协议
##
## 一包 = 一个 UTF-8 JSON，外层信封固定：
##   {"v": 1, "t": "<类型>", "seq": <发送方自增>, "p": {<负载>}}
## 类型只有四种：
##   t="hello"     客户端连上后第一条（带 protocol version，房主用于版本把关）
##   t="intent"    客户端 → 房主：「我想执行这个动作」（`p` 是动作字典）
##   t="snapshot"  房主 → 客户端：「这是当前局面」（`p` 是快照字典）
##   t="bye"       任一方主动退出（对端据此立刻清 UI，不必等 ENet 超时）
##
## 用 JSON 而不是 `var_to_bytes`：① 便于抓包/日志排查（局域网联机最容易踩的是
## 端口/防火墙，能看到明文能省一半时间）；② 不会因为版本不同读出垃圾对象。
## 代价是体积，但一局卡牌游戏每回合几十条消息，完全不是瓶颈。
##
## **ENet 的可靠性**：`put_packet` 默认走 reliable 通道，所以「intent 丢了」不会发生
## （除非真的断线，那有 peer_left 信号兜）。不需要自己写重传。

const PROTOCOL_VERSION := 1
## project.godot 的 [pvp] default_port。读不到就用上面的常量兜底。
const CONFIG_PATH := "res://project.godot"
## 默认端口。选 8910 是因为它落在 IANA 的动态/私有端口段里，
## 不会和常见的 80/443/3306/8080 撞，也不太可能被当成蠕虫端口拦。
const DEFAULT_PORT := 8910
## 一局 PvP 只有两个玩家，多留两个位置方便调试时多开一个观察端。
const DEFAULT_MAX_CLIENTS := 3
## 单包上限。正常快照只有几 KB，设大一点是为了以后加观战/回放不至于踩线。
const MAX_PACKET_BYTES := 1 << 20

# ---------------------------------------------------------------- 对外信号

## 房主侧：收到某个客户端发来的动作意图（`from_peer` 是 ENet 的 peer id）。
signal intent_received(from_peer: int, payload: Dictionary)
## 客户端侧：收到房主广播的局面快照。
signal snapshot_received(payload: Dictionary)
## 连接/断开（房主侧带 peer id；客户端侧服务器 id 恒为 1）。
signal peer_joined(peer_id: int)
signal peer_left(peer_id: int)
## 建连失败 / 协议版本不符 / 包损坏。`reason` 是给 UI 直接显示的短码。
signal link_failed(reason: String)

## 与上面四个同义的别名。旧文档（docs/pvp-api.md 早期草稿）和外部调用方用的是这套名字，
## 保留是为了不把已经写出去的接口打断；新代码请用上面那组。
signal action_received(action: Dictionary)
signal state_received(snapshot: Dictionary)
signal peer_connected(id: int)
signal peer_disconnected(id: int)

# ---------------------------------------------------------------- 内部状态

var _peer: ENetMultiplayerPeer = null
var _is_host := false
var _peers: Array[int] = []
var _seq := 0
var _last_error := ""
var _max_clients := DEFAULT_MAX_CLIENTS
var _closed := false

## 从 project.godot 的 [pvp] 段读默认端口（两端用同一个值）。
## 读不到 / 解析失败 → DEFAULT_PORT。**纯读**，不改任何配置。
static func configured_port() -> int:
	var cfg := ConfigFile.new()
	if cfg.load(CONFIG_PATH) != OK:
		return DEFAULT_PORT
	var v := int(cfg.get_value("pvp", "default_port", DEFAULT_PORT))
	return v if v > 0 and v < 65536 else DEFAULT_PORT


## 从 project.godot 的 [pvp] 段读房主最多接收几个客户端。
static func configured_max_clients() -> int:
	var cfg := ConfigFile.new()
	if cfg.load(CONFIG_PATH) != OK:
		return DEFAULT_MAX_CLIENTS
	var v := int(cfg.get_value("pvp", "max_clients", DEFAULT_MAX_CLIENTS))
	return v if v > 0 else DEFAULT_MAX_CLIENTS


# ---------------------------------------------------------------- 建连

## 开房。成功返回 true；端口占用 / 权限不足时返回 false 并把原因放进 `last_error()`。
##
## 注意：`create_server()` 的返回码 0 = OK（Godot 的惯例，非 0 才是错）。
func host(port: int = DEFAULT_PORT, max_clients: int = DEFAULT_MAX_CLIENTS) -> bool:
	close()
	_is_host = true
	_max_clients = maxi(1, max_clients)
	_peer = ENetMultiplayerPeer.new()
	var rc := _peer.create_server(port, _max_clients)
	if rc != OK:
		_last_error = "listen_failed_%d" % rc
		_peer = null
		_is_host = false
		emit_signal("link_failed", _last_error)
		return false
	_connect_signals()
	return true


## 加入房间。`ip` 是房主在局域网里的地址（房主自己 `ipconfig` 查 IPv4）。
##
## `create_client()` 是**异步**的：返回 true 只代表「开始连」，真正连上要等
## `peer_joined` 信号（或 `is_connected()` 变 true）。这是 ENet 的固有行为，
## 不是这里偷懒 —— 局域网里通常 10~100ms 就完成，跨网段 DPI 拦截时才会卡住。
func join(ip: String, port: int = DEFAULT_PORT) -> bool:
	close()
	_is_host = false
	_peer = ENetMultiplayerPeer.new()
	var rc := _peer.create_client(ip, port)
	if rc != OK:
		_last_error = "connect_failed_%d" % rc
		_peer = null
		emit_signal("link_failed", _last_error)
		return false
	_connect_signals()
	return true


func _connect_signals() -> void:
	if _peer == null:
		return
	_peer.peer_connected.connect(_on_peer_connected)
	_peer.peer_disconnected.connect(_on_peer_disconnected)


func _on_peer_connected(id: int) -> void:
	if not _peers.has(id):
		_peers.append(id)
	emit_signal("peer_joined", id)
	emit_signal("peer_connected", id)
	# 客户端一连上就先自报家门，房主据此拒绝版本不匹配的对端。
	if not _is_host:
		_send(id, "hello", {"v": PROTOCOL_VERSION})


func _on_peer_disconnected(id: int) -> void:
	_peers.erase(id)
	emit_signal("peer_left", id)
	emit_signal("peer_disconnected", id)


## 关掉连接（幂等）。断开后本对象可以重新 host()/join()。
func close() -> void:
	_closed = true
	if _peer != null:
		# 先广播 bye，让对端立刻更新 UI，而不是等 ENet 的超时把 socket 判死。
		if _is_host:
			for p in _peers:
				_send(p, "bye", {})
		elif _peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
			_send(1, "bye", {})
		_peer.close()
		_peer = null
	_peers.clear()
	_is_host = false


# ---------------------------------------------------------------- 状态查询

func is_host() -> bool:
	return _is_host


## 连接是否已经建立（ENet 握手完成）。
##
## 【为什么叫 is_linked 而不是 is_connected】`Object.is_connected(signal, callable)`
## 是引擎自带的原生方法，GDScript **不允许**用不同签名覆盖它（覆盖会直接编译报错：
## "The function signature doesn't match the parent"）。所以这一层只能用别的名字。
## 语义等价于「socket 已连通」，与 `Object.is_connected`（信号是否连着）无关。
func is_linked() -> bool:
	if _peer == null:
		return false
	return _peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


## 本端在 ENet 里的 id。房主恒为 1，客户端由引擎随机分配。
func unique_id() -> int:
	return _peer.get_unique_id() if _peer != null else 0


## 已连上的对端数量（房主侧是客户端数，客户端侧是「连上房主了就算 1」）。
func peer_count() -> int:
	if _is_host:
		return _peers.size()
	return 1 if is_linked() else 0


## 房主侧：当前所有客户端 id（广播用；只读副本）。
func client_ids() -> Array[int]:
	return _peers.duplicate()


func last_error() -> String:
	return _last_error


# ---------------------------------------------------------------- 轮询

## 必须每帧调一次（或至少每个逻辑步一次）。RefCounted 没有 `_process`，
## 所以由持有者驱动：UI 在 `_process()` 里调，headless 工具在循环里调。
##
## 返回本次处理的包数，方便测试断言「确实收到了东西」。
func poll() -> int:
	if _peer == null:
		return 0
	_peer.poll()
	var handled := 0
	var guard := 0
	while _peer.get_available_packet_count() > 0 and guard < 256:
		guard += 1
		var from_id := _peer.get_packet_peer()
		var raw := _peer.get_packet()
		handled += 1
		if raw.size() > MAX_PACKET_BYTES:
			continue
		_dispatch(from_id, raw)
	return handled


func _dispatch(from_id: int, raw: PackedByteArray) -> void:
	var text := raw.get_string_from_utf8()
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		emit_signal("link_failed", "bad_packet")
		return
	var msg: Dictionary = parsed
	if int(msg.get("v", 0)) != PROTOCOL_VERSION:
		emit_signal("link_failed", "protocol_mismatch")
		return
	var p = msg.get("p", {})
	var payload: Dictionary = p if typeof(p) == TYPE_DICTIONARY else {}
	match str(msg.get("t", "")):
		"hello":
			if _is_host and int(payload.get("v", 0)) != PROTOCOL_VERSION:
				# 版本不同的对端直接踢掉，避免用错格式互相喂垃圾。
				_peer_disconnect(from_id)
		"intent":
			if _is_host:
				emit_signal("intent_received", from_id, payload)
				emit_signal("action_received", payload)
		"snapshot":
			if not _is_host:
				emit_signal("snapshot_received", payload)
				emit_signal("state_received", payload)
		"bye":
			# 对端主动退出：立即当作断线处理，不等 ENet 超时。
			_on_peer_disconnected(from_id)
		_:
			emit_signal("link_failed", "unknown_type")


func _peer_disconnect(id: int) -> void:
	if _peer == null:
		return
	_peer.disconnect_peer(id)


# ---------------------------------------------------------------- 发送

## 客户端 → 房主：我要执行这个动作。`intent` 必须是 `action_to_wire()` 出来的
## **JSON 安全**字典（里面不能有 Unit / Card 对象）。
func send_intent(intent: Dictionary) -> bool:
	if _is_host or _peer == null:
		return false
	return _send(1, "intent", intent)


## 房主 → 所有客户端：广播局面。`snapshot` 必须是 JSON 安全字典。
func send_snapshot(snapshot: Dictionary) -> int:
	if not _is_host or _peer == null:
		return 0
	var n := 0
	for p in _peers:
		if _send(p, "snapshot", snapshot):
			n += 1
	return n


## 房主 → 指定客户端：发**逐人裁剪**过的局面。
##
## 【为什么需要逐人版本】快照里含手牌，而两端的阵营不同（房主是 player、
## 客户端是 enemy）。同一份 payload 广播给所有人必然把对手底牌漏出去。
## 所以真实实现对每个 peer 各调一次 `snapshot_to_wire(sheet, 该 peer 的阵营)`。
func send_snapshot_to(peer_id: int, snapshot: Dictionary) -> bool:
	if not _is_host or _peer == null:
		return false
	return _send(peer_id, "snapshot", snapshot)


## 兼容别名：老接口名（docs/pvp-api.md 早期版本 / 外部调用方）。
func send_action(action: Dictionary) -> bool:
	return send_intent(action)


func _send(to_id: int, kind: String, payload: Dictionary) -> bool:
	if _peer == null:
		return false
	_seq += 1
	var envelope := {"v": PROTOCOL_VERSION, "t": kind, "seq": _seq, "p": payload}
	_peer.set_target_peer(to_id)
	var rc := _peer.put_packet(JSON.stringify(envelope).to_utf8_buffer())
	return rc == OK


# ================================================================ 编解码
#
# 动作字典里带着 Unit / Card **对象引用**，没法直接 JSON 化。而对象在两端是
# 完全不同的一批实例，`get_instance_id()` 跨进程毫无意义。
#
# 所以用**棋盘坐标**当跨端引用：`["enemy_support", 2]`。它对两端含义一致
# （客户端渲染的就是房主发来的坐标快照），而且不需要给 core 加任何 id 概念。
# 手牌里的卡用 `hand_index`（快照里手牌顺序就是权威顺序）。
#
# 这两个函数是纯 static、不依赖任何引擎状态，所以能脱离网络单测。

## 动作 → JSON 安全字典。`pos_of(unit) -> [line, int]` 由调用方提供
## （它知道 Battle / Board；NetLink 不知道）。
static func action_to_wire(action: Dictionary, pos_of: Callable) -> Dictionary:
	var out := {"action": str(action.get("action", ""))}
	for key in ["card_id", "skill_id", "to_line", "label"]:
		if action.has(key):
			out[key] = action.get(key)
	for key in ["hand_index", "to_index", "at_pos", "threshold", "index"]:
		if action.has(key):
			out[key] = int(action.get(key))
	for key in ["unit", "attacker", "target"]:
		if not action.has(key):
			continue
		var u = action.get(key)
		if u == null:
			out[key] = null
			continue
		if u is Unit:
			out[key] = pos_of.call(u)
	return out


## JSON 安全字典 → 动作字典。`unit_at(pos) -> Unit|null` 由调用方提供。
## 解码失败（坐标上没有单位）时对应字段给 null，让 PlayerAgent 或 core 去拒。
static func action_from_wire(wire: Dictionary, unit_at: Callable) -> Dictionary:
	var out := {"action": str(wire.get("action", ""))}
	for key in ["card_id", "skill_id", "to_line", "label"]:
		if wire.has(key):
			out[key] = wire.get(key)
	for key in ["hand_index", "to_index", "at_pos", "threshold", "index"]:
		if wire.has(key):
			out[key] = int(wire.get(key))
	for key in ["unit", "attacker", "target"]:
		if not wire.has(key):
			continue
		var p = wire.get(key)
		if typeof(p) != TYPE_ARRAY or (p as Array).size() != 2:
			out[key] = null
			continue
		out[key] = unit_at.call(str(p[0]), int(p[1]))
	return out


## 一整批动作 → JSON 安全数组。
##
## 【为什么快照里要带这个】客户端没有 Battle，算不出「哪些动作合法」。
## 让房主把「你现在能做的事」一起发过来，客户端就只需要「选一个、发回去」——
## 于是合法性判定只存在于房主一处（单一真源），客户端连规则都不用实现。
## 顺带解决了「目标怎么选」：目标已经编码成棋盘坐标，客户端点哪个就发哪个。
static func actions_to_wire(actions: Array, pos_of: Callable) -> Array:
	var out: Array = []
	for a in actions:
		if typeof(a) != TYPE_DICTIONARY:
			continue
		out.append(action_to_wire(a, pos_of))
	return out


# ================================================================ 快照编码
#
# `Battle.snapshot()` 里有 Unit / Card 对象，同样不能直接发。这里把它压成
# 「客户端渲染所需的最小集」：只保留原始值。
#
# 为什么不直接发 Battle.snapshot()：那会让协议和 core 内部结构永久绑死，
# 以后 core 改一个字段名就全网断。这里显式挑字段 = 协议是独立的契约。

## 单位 → JSON 安全字典。
static func unit_to_wire(u: Unit) -> Dictionary:
	if u == null:
		return {}
	return {
		"name": u.display_name,
		"hp": u.hp,
		"max_hp": u.max_hp,
		"attack": u.attack,
		"is_hq": u.is_hq,
		"owner": u.owner,
		"taunt": u.taunt,
		"smoke": u.smoke,
		"keywords": u.keywords.duplicate(),
	}


## 卡牌 → JSON 安全字典（手牌展示用；不泄露对手手牌）。
static func card_to_wire(c: Card) -> Dictionary:
	if c == null:
		return {}
	return {
		"id": c.id,
		"name": c.display_name,
		"type": c.type,
		"cost": c.cost,
		"effect": c.effect,
		"desc": c.desc,
	}


## 整张局面 → 客户端可渲染的 JSON 安全字典。
##
## 【视角】`side` 是**接收方**的阵营。手牌只给对方自己那份，对手手牌只给张数
## —— 和 PlayerAgent.view() 的保密口径一致（不该因为走网络就把底牌漏出去）。
static func snapshot_to_wire(sheet: Dictionary, side: String) -> Dictionary:
	var mine := "hand" if side == "player" else "enemy_hand"
	var theirs := "enemy_hand" if side == "player" else "hand"
	var my_hand: Array = []
	for c in (sheet.get(mine, []) as Array):
		my_hand.append(card_to_wire(c))

	var lines_out: Dictionary = {}
	var order_out: Dictionary = {}
	var lines: Dictionary = sheet.get("lines", {})
	var order: Dictionary = sheet.get("order", {})
	for line in Board.LINES:
		var arr: Array = []
		for i in range((lines.get(line, []) as Array).size()):
			arr.append(unit_to_wire((lines[line] as Array)[i]))
		lines_out[line] = arr
		var oarr: Array = []
		for u in (order.get(line, []) as Array):
			oarr.append(unit_to_wire(u))
		order_out[line] = oarr

	var hq_hp_key := "player_hq_hp" if side == "player" else "enemy_hq_hp"
	var foe_hq_key := "enemy_hq_hp" if side == "player" else "player_hq_hp"
	var hq_max_key := "player_hq_max" if side == "player" else "enemy_hq_max"
	var foe_hq_max_key := "enemy_hq_max" if side == "player" else "player_hq_max"
	var energy_key := "energy" if side == "player" else "enemy_energy"

	return {
		"v": PROTOCOL_VERSION,
		"side": side,
		"turn": int(sheet.get("turn", 0)),
		"turn_owner": str(sheet.get("turn_owner", "")),
		"is_over": bool(sheet.get("is_over", false)),
		"outcome": str(sheet.get("outcome", "")),
		"opening_phase": bool(sheet.get("opening_phase", false)),
		"my_hq_hp": int(sheet.get(hq_hp_key, 0)),
		"my_hq_max": int(sheet.get(hq_max_key, 0)),
		"foe_hq_hp": int(sheet.get(foe_hq_key, 0)),
		"foe_hq_max": int(sheet.get(foe_hq_max_key, 0)),
		"energy": int(sheet.get(energy_key, 0)),
		"max_energy": int(sheet.get("max_energy", 0)),
		"hand": my_hand,
		"opponent_hand_size": (sheet.get(theirs, []) as Array).size(),
		"lines": lines_out,
		"order": order_out,
		"log_tail": _tail(sheet.get("log_lines", []), 5),
	}


static func _tail(arr, n: int) -> Array:
	var out: Array = []
	var a: Array = arr if typeof(arr) == TYPE_ARRAY else []
	var start := maxi(0, a.size() - n)
	for i in range(start, a.size()):
		out.append(str(a[i]))
	return out
