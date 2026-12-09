extends Control
## 局域网 PvP 大厅 + 牌桌（最小可用）。
##
## ## 权威模型（这是整个功能的核心，务必别搞反）
##
##   · **房主**：唯一持有 `Battle` 的一方。它跑真实对局、校验每条动作、
##     把局面裁剪后广播出去。
##   · **客户端**：**没有** `Battle`，也不允许有。它只做三件事：
##       1. 把房主发来的快照画出来；
##       2. 把玩家点的那一项「动作」原样发回去（不判断合不合法）；
##       3. 断线时把界面切回大厅。
##
## 这条边界就是用户要的「AI 要像玩家一样操控，不许直改牌桌状态」的延伸：
## 客户端手里没有牌桌，想直改也改不了。
##
## ## 客户端为什么不需要知道规则
##
## 房主在每帧快照里附带一份 `actions`（`NetLink.actions_to_wire()` 编出来的
## **当前合法动作列表**）。客户端把每项渲染成一个按钮，点哪个就发哪个。
## 于是「什么动作合法」只有房主算一遍（单一真源），客户端连规则都不用实现，
## 也就不可能出现「客户端以为能打、房主一拒」的漂移——这正是 bug A 的教训。

const DEFAULT_PORT := NetLink.DEFAULT_PORT
## 房主对局步进的节流：每 0.12 秒检查一次「是否有需要广播的变化」。
## 卡牌游戏不是实时游戏，没必要每帧发包。
const BROADCAST_INTERVAL := 0.12

var _link: NetLink = null
var _is_host := false
## 仅房主持有。客户端永远是 null —— 见文件头。
var _battle = null
var _agent_local: PlayerAgent = null
var _agent_remote: PlayerAgent = null
## 最近一帧（房主用自己的 battle.snapshot()，客户端用收到的 wire 快照）。
var _sheet: Dictionary = {}
var _wire_actions: Array = []
var _status_key := "pvp_status_idle"
var _status_extra := ""
var _game_started := false
var _broadcast_timer := 0.0
var _needs_broadcast := false
var _last_turn_logged := -1

# ---- UI 引用
var _ip_edit: LineEdit
var _port_edit: LineEdit
var _host_btn: Button
var _join_btn: Button
var _back_btn: Button
var _status_label: Label
var _board_box: VBoxContainer
var _action_box: VBoxContainer
var _log_label: Label
var _hq_label: Label
var _energy_label: Label
var _hand_label: Label


func _ready() -> void:
	theme = UiTheme.make_theme()
	_build()


func _build() -> void:
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = UiTheme.BG
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	var title := UiTheme.label(UiText.t("pvp_title"), UiTheme.FONT_XXL, UiTheme.TEXT)
	title.position = Vector2(80, 44)
	add_child(title)

	var sub := UiTheme.label(UiText.t("pvp_subtitle"), UiTheme.FONT_MD, UiTheme.TEXT_DIM)
	sub.position = Vector2(82, 88)
	add_child(sub)

	# ---------------- 大厅面板
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = UiTheme.PANEL
	sb.set_corner_radius_all(10)
	sb.set_border_width_all(1)
	sb.border_color = UiTheme.LINE
	sb.set_content_margin_all(16)
	panel.add_theme_stylebox_override("panel", sb)
	panel.position = Vector2(80, 130)
	panel.size = Vector2(560, 250)
	add_child(panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	panel.add_child(col)

	var ip_row := HBoxContainer.new()
	ip_row.add_theme_constant_override("separation", 8)
	col.add_child(ip_row)
	var ip_tag := UiTheme.label(UiText.t("pvp_ip"), UiTheme.FONT_MD, UiTheme.TEXT_DIM)
	ip_tag.custom_minimum_size = Vector2(120, 0)
	ip_row.add_child(ip_tag)
	_ip_edit = LineEdit.new()
	_ip_edit.text = "127.0.0.1"
	_ip_edit.custom_minimum_size = Vector2(240, 36)
	ip_row.add_child(_ip_edit)

	var port_row := HBoxContainer.new()
	port_row.add_theme_constant_override("separation", 8)
	col.add_child(port_row)
	var port_tag := UiTheme.label(UiText.t("pvp_port"), UiTheme.FONT_MD, UiTheme.TEXT_DIM)
	port_tag.custom_minimum_size = Vector2(120, 0)
	port_row.add_child(port_tag)
	_port_edit = LineEdit.new()
	_port_edit.text = str(NetLink.configured_port())
	_port_edit.custom_minimum_size = Vector2(120, 36)
	port_row.add_child(_port_edit)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 10)
	col.add_child(btn_row)
	_host_btn = Button.new()
	_host_btn.text = UiText.t("pvp_button_host")
	_host_btn.custom_minimum_size = Vector2(160, 44)
	_host_btn.pressed.connect(_on_host_pressed)
	btn_row.add_child(_host_btn)
	_join_btn = Button.new()
	_join_btn.text = UiText.t("pvp_button_join")
	_join_btn.custom_minimum_size = Vector2(160, 44)
	_join_btn.pressed.connect(_on_join_pressed)
	btn_row.add_child(_join_btn)

	_status_label = UiTheme.label("", UiTheme.FONT_MD, UiTheme.WARN)
	col.add_child(_status_label)
	_refresh_status()

	_back_btn = Button.new()
	_back_btn.text = UiText.t("pvp_button_back")
	_back_btn.custom_minimum_size = Vector2(150, 44)
	_back_btn.position = Vector2(1090, 700)
	_back_btn.pressed.connect(_on_back_pressed)
	add_child(_back_btn)

	# ---------------- 牌桌区（连上之后才用）
	_board_box = VBoxContainer.new()
	_board_box.add_theme_constant_override("separation", 6)
	_board_box.position = Vector2(680, 130)
	_board_box.size = Vector2(500, 320)
	add_child(_board_box)

	_hq_label = UiTheme.label("", UiTheme.FONT_LG, UiTheme.TEXT)
	_hq_label.position = Vector2(680, 460)
	add_child(_hq_label)
	_energy_label = UiTheme.label("", UiTheme.FONT_MD, UiTheme.ACCENT)
	_energy_label.position = Vector2(680, 492)
	add_child(_energy_label)
	_hand_label = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	_hand_label.position = Vector2(680, 520)
	add_child(_hand_label)

	_action_box = VBoxContainer.new()
	_action_box.add_theme_constant_override("separation", 6)
	_action_box.position = Vector2(80, 400)
	_action_box.size = Vector2(560, 340)
	add_child(_action_box)

	_log_label = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	_log_label.position = Vector2(80, 750)
	_log_label.size = Vector2(1160, 40)
	add_child(_log_label)


# ================================================================ 大厅动作

func _port() -> int:
	var v := int(_port_edit.text.strip_edges())
	return v if v > 0 and v < 65536 else DEFAULT_PORT


func _on_host_pressed() -> void:
	_disconnect_all()
	_link = NetLink.new()
	_link.intent_received.connect(_on_intent_received)
	_link.peer_joined.connect(_on_peer_joined)
	_link.peer_left.connect(_on_peer_left)
	_link.link_failed.connect(_on_link_failed)
	if not _link.host(_port(), NetLink.configured_max_clients()):
		_status_key = "pvp_status_failed"
		_status_extra = _link.last_error()
		_refresh_status()
		return
	_is_host = true
	_status_key = "pvp_status_listening"
	_refresh_status()
	_setup_host_battle()


func _on_join_pressed() -> void:
	_disconnect_all()
	_link = NetLink.new()
	_link.snapshot_received.connect(_on_snapshot_received)
	_link.peer_joined.connect(_on_peer_joined)
	_link.peer_left.connect(_on_peer_left)
	_link.link_failed.connect(_on_link_failed)
	var ip := _ip_edit.text.strip_edges()
	if ip == "":
		ip = "127.0.0.1"
	if not _link.join(ip, _port()):
		_status_key = "pvp_status_failed"
		_status_extra = _link.last_error()
		_refresh_status()
		return
	_is_host = false
	_status_key = "pvp_status_connecting"
	_refresh_status()


func _on_back_pressed() -> void:
	_disconnect_all()
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")


func _disconnect_all() -> void:
	if _link != null:
		_link.close()
		_link = null
	_battle = null
	_agent_local = null
	_agent_remote = null
	_sheet = {}
	_wire_actions = []
	_game_started = false
	_is_host = false


# ================================================================ 房主：建局

func _setup_host_battle() -> void:
	var table := ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")
	var deck_path := str(GameState.selected_deck)
	if deck_path == "" or not FileAccess.file_exists(deck_path):
		deck_path = "res://data/decks/player_deck.json"
	var foe_path := "res://data/decks/enemy_deck.json"

	var b := Battle.new()
	var me := Unit.from_dict({
		"id": "player", "name": UiText.t("battle_player_name"),
		"hp": 60, "attack": 0, "owner": "player",
	})
	var foe := Unit.from_dict({
		"id": "enemy", "name": UiText.t("battle_enemy_name"),
		"hp": 9999, "attack": 0, "owner": "enemy",
	})
	var foes: Array[Unit] = [foe]
	b.setup(me, foes, DataLoader.load_deck(deck_path), table,
		int(GameState.seed_value),
		DataLoader.load_deck_hq(deck_path),
		DataLoader.load_deck_hq(foe_path),
		DataLoader.load_deck(foe_path))
	b.set_nation("player", DataLoader.load_deck_nation(deck_path))
	b.set_nation("enemy", DataLoader.load_deck_nation(foe_path))
	# 双方都由「人对人」驱动：任何一侧都不许内置 AI 抢方向盘。
	b.ai_sides = {"player": false, "enemy": false}
	b.start_battle()
	_battle = b
	_agent_local = PlayerAgent.new(b, "player")
	_agent_remote = PlayerAgent.new(b, "enemy")
	# 先把换牌阶段推过去，让先手方进入正常回合。
	var begun: Dictionary = _agent_remote.begin_pvp()
	if not bool(begun.get("ok", false)):
		_status_key = "pvp_status_failed"
		_status_extra = str(begun.get("reason", ""))
		_refresh_status()
		return
	_game_started = true
	_pull_sheet()
	_needs_broadcast = true


## 房主从自己的 Battle 拍一帧。
func _pull_sheet() -> void:
	if _battle == null:
		return
	_sheet = _battle.snapshot()
	var mover: PlayerAgent = _agent_local if _agent_local.is_my_turn() else null
	_wire_actions = []
	if mover != null:
		_wire_actions = NetLink.actions_to_wire(mover.legal_actions(), func(u) -> Array:
			return _battle.board.position_of(u))
	_render()


# ================================================================ 房主：广播

func _broadcast() -> void:
	if _link == null or not _is_host or _battle == null:
		return
	var ids: Array[int] = _link.client_ids()
	if ids.is_empty():
		return
	var sheet: Dictionary = _battle.snapshot()
	for pid in ids:
		# 【逐人裁剪】每个客户端拿到的都是「以它自己为视角」的快照：
		# 自己的手牌 + 对手手牌张数。共用一份广播会把底牌漏给对面。
		var wire: Dictionary = NetLink.snapshot_to_wire(sheet, "enemy")
		var acts: Array = []
		if _agent_remote != null and _agent_remote.is_my_turn():
			acts = NetLink.actions_to_wire(_agent_remote.legal_actions(), func(u) -> Array:
				return _battle.board.position_of(u))
		wire["actions"] = acts
		_link.send_snapshot_to(pid, wire)
	_needs_broadcast = false


func _process(delta: float) -> void:
	if _link == null:
		return
	_link.poll()
	if not _is_host:
		return
	if not _game_started:
		return
	_broadcast_timer += delta
	if _broadcast_timer >= BROADCAST_INTERVAL:
		_broadcast_timer = 0.0
		if _needs_broadcast:
			_broadcast()


# ================================================================ 网络回调

func _on_peer_joined(id: int) -> void:
	if _is_host:
		_status_key = "pvp_status_connected"
		_refresh_status()
		_needs_broadcast = true
	else:
		_status_key = "pvp_status_connected"
		_refresh_status()


func _on_peer_left(id: int) -> void:
	_status_key = "pvp_status_peer_left"
	_refresh_status()
	if _is_host:
		_needs_broadcast = true


func _on_link_failed(reason: String) -> void:
	_status_key = "pvp_status_failed"
	_status_extra = reason
	_refresh_status()


## 房主侧：收到客户端的动作意图 → 用它自己的 PlayerAgent 校验执行。
## 【这是权威模型唯一允许改状态的地方】
func _on_intent_received(from_peer: int, wire: Dictionary) -> void:
	if not _is_host or _battle == null or _agent_remote == null:
		return
	var decoded: Dictionary = NetLink.action_from_wire(wire, func(line: String, idx: int):
		return _battle.board.unit_at(line, idx))
	# do_action() 内部会拿 legal_actions() 复核，不合法直接拒（客户端改不了结果）。
	var r: Dictionary = _agent_remote.do_action(decoded)
	if not bool(r.get("ok", false)):
		# 拒绝也要回一帧：客户端据最新快照重建按钮，避免它一直点一个失效动作。
		_broadcast()
		return
	_pull_sheet()
	_needs_broadcast = true
	_broadcast()


## 客户端侧：收到房主快照 → 只渲染，不计算。
func _on_snapshot_received(snapshot: Dictionary) -> void:
	if _is_host or _link == null:
		return
	_sheet = snapshot
	var acts = snapshot.get("actions", [])
	_wire_actions = acts if typeof(acts) == TYPE_ARRAY else []
	_status_key = "pvp_status_connected"
	_render()


# ================================================================ 交互

## 客户端：把一个从快照里拿到的动作原样发回房主。
func _send_action_wire(wire: Dictionary) -> void:
	if _link == null:
		return
	if not _link.send_intent(wire):
		_status_key = "pvp_status_failed"
		_status_extra = "send_failed"
		_refresh_status()


## 房主：执行自己的动作（本地直接走 PlayerAgent，不绕网络）。
func _do_local_action(action: Dictionary) -> void:
	if _agent_local == null:
		return
	if not _agent_local.is_my_turn():
		return
	var r: Dictionary = _agent_local.do_action(action)
	if not bool(r.get("ok", false)):
		return
	_pull_sheet()
	_needs_broadcast = true
	_broadcast()


# ================================================================ 渲染

func _refresh_status() -> void:
	if _status_label == null:
		return
	var txt := UiText.t(_status_key)
	if _status_extra != "":
		txt = "%s (%s)" % [txt, _status_extra]
	_status_label.text = txt


func _render() -> void:
	if _sheet.is_empty():
		return
	# ---- 己方视角的数值：房主用 player，客户端用快照里的 side
	var side := "player" if _is_host else str(_sheet.get("side", "enemy"))
	var my_hp := int(_sheet.get("player_hq_hp", 0)) if _is_host else int(_sheet.get("my_hq_hp", 0))
	var my_max := int(_sheet.get("player_hq_max", 0)) if _is_host else int(_sheet.get("my_hq_max", 0))
	var foe_hp := int(_sheet.get("enemy_hq_hp", 0)) if _is_host else int(_sheet.get("foe_hq_hp", 0))
	var foe_max := int(_sheet.get("enemy_hq_max", 0)) if _is_host else int(_sheet.get("foe_hq_max", 0))
	var energy := int(_sheet.get("energy", 0)) if _is_host else int(_sheet.get("energy", 0))

	_hq_label.text = "%s %d/%d    %s %d/%d" % [
		UiText.t("pvp_my_hq"), my_hp, my_max,
		UiText.t("pvp_foe_hq"), foe_hp, foe_max]
	_energy_label.text = "%s %d" % [UiText.t("pvp_energy"), energy]

	# ---- 手牌张数（客户端的快照里 hand 是字典数组；房主的是 Card 对象）
	var hand_n := 0
	var hand_txt := ""
	if _is_host:
		var hand: Array = _sheet.get("hand", [])
		hand_n = hand.size()
		var names: Array = []
		for c in hand:
			if c != null:
				names.append(str(c.display_name))
		hand_txt = ", ".join(names)
	else:
		var wh: Array = _sheet.get("hand", [])
		hand_n = wh.size()
		var names2: Array = []
		for c in wh:
			if typeof(c) == TYPE_DICTIONARY:
				names2.append(str(c.get("name", "")))
		hand_txt = ", ".join(names2)
	_hand_label.text = "%s %d  %s" % [UiText.t("pvp_hand"), hand_n, hand_txt]

	# ---- 三条阵线的单位
	for ch in _board_box.get_children():
		ch.queue_free()
	var lines: Dictionary = _sheet.get("lines", {})
	for line in ["enemy_support", "front", "player_support"]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		_board_box.add_child(row)
		var tag := UiTheme.label(_line_name(str(line)), UiTheme.FONT_SM, UiTheme.TEXT_DIM)
		tag.custom_minimum_size = Vector2(96, 0)
		row.add_child(tag)
		for u in (lines.get(line, []) as Array):
			var lbl: Label
			if _is_host:
				if u == null:
					continue
				lbl = UiTheme.label("%s %d/%d" % [str(u.display_name), int(u.hp), int(u.max_hp)],
					UiTheme.FONT_SM, UiTheme.TEXT)
			else:
				if typeof(u) != TYPE_DICTIONARY or (u as Dictionary).is_empty():
					continue
				lbl = UiTheme.label("%s %d/%d" % [str(u.get("name", "")), int(u.get("hp", 0)),
					int(u.get("max_hp", 0))], UiTheme.FONT_SM, UiTheme.TEXT)
			row.add_child(lbl)

	# ---- 日志尾巴
	var tail: Array = _sheet.get("log_lines", [])
	var last := ""
	if not tail.is_empty():
		last = str(tail[tail.size() - 1])
	_log_label.text = last

	# ---- 动作按钮
	for ch in _action_box.get_children():
		ch.queue_free()

	if bool(_sheet.get("is_over", false)):
		var over := UiTheme.label("%s %s" % [UiText.t("pvp_game_over"),
			str(_sheet.get("outcome", ""))], UiTheme.FONT_LG, UiTheme.OK)
		_action_box.add_child(over)
		return

	var title := UiTheme.label(UiText.t("pvp_actions"), UiTheme.FONT_LG, UiTheme.ACCENT)
	_action_box.add_child(title)

	if _is_host:
		# 房主：从自己的 PlayerAgent 现算动作，直接本地执行。
		if _agent_local == null or not _agent_local.is_my_turn():
			_action_box.add_child(UiTheme.label(UiText.t("pvp_waiting_peer"),
				UiTheme.FONT_MD, UiTheme.TEXT_DIM))
			return
		for a in _agent_local.legal_actions():
			if typeof(a) != TYPE_DICTIONARY:
				continue
			var btn := Button.new()
			btn.text = _describe_action(a)
			btn.custom_minimum_size = Vector2(540, 34)
			btn.pressed.connect(_do_local_action.bind(a))
			_action_box.add_child(btn)
	else:
		# 客户端：只用房主发来的动作列表，一项一个按钮，点了原样发回去。
		if _wire_actions.is_empty():
			_action_box.add_child(UiTheme.label(UiText.t("pvp_waiting_host"),
				UiTheme.FONT_MD, UiTheme.TEXT_DIM))
			return
		for w in _wire_actions:
			if typeof(w) != TYPE_DICTIONARY:
				continue
			var btn2 := Button.new()
			btn2.text = _describe_wire(w)
			btn2.custom_minimum_size = Vector2(540, 34)
			btn2.pressed.connect(_send_action_wire.bind(w))
			_action_box.add_child(btn2)


func _line_name(line: String) -> String:
	match line:
		"enemy_support":
			return UiText.t("pvp_line_enemy_support")
		"front":
			return UiText.t("pvp_line_front")
		"player_support":
			return UiText.t("pvp_line_player_support")
	return line


## 房主侧：把一个动作字典描述成按钮文案（动作名从文案表取）。
func _describe_action(a: Dictionary) -> String:
	var act := str(a.get("action", ""))
	var named := ""
	var target := ""
	if a.get("card") is Card:
		named = str((a.get("card") as Card).display_name)
	elif a.get("unit") is Unit:
		named = str((a.get("unit") as Unit).display_name)
	elif a.get("attacker") is Unit:
		named = str((a.get("attacker") as Unit).display_name)
	if a.get("target") is Unit:
		target = str((a.get("target") as Unit).display_name)
	var key := "pvp_action_%s" % act
	var label := UiText.t(key)
	if label == "?":
		label = act
	if target != "":
		return "%s : %s -> %s" % [label, named, target]
	if named != "":
		return "%s : %s" % [label, named]
	return label


## 客户端侧：wire 动作里的名字已经编码成坐标，只能显示动作类型。
func _describe_wire(w: Dictionary) -> String:
	var act := str(w.get("action", ""))
	var key := "pvp_action_%s" % act
	var label := UiText.t(key)
	if label == "?":
		label = act
	var parts: Array = [label]
	for k in ["card_id", "skill_id"]:
		if w.has(k) and str(w.get(k, "")) != "":
			parts.append(str(w.get(k, "")))
	for k in ["attacker", "target", "unit"]:
		var p = w.get(k)
		if typeof(p) == TYPE_ARRAY and (p as Array).size() == 2:
			parts.append("%s#%d" % [str(p[0]), int(p[1])])
	return " ".join(parts)
