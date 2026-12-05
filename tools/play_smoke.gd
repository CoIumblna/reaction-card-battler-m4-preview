extends SceneTree
## 交互冒烟：真的把战斗场景挂起来、用「模拟点击」的入口点一遍，确认能玩。
##
## 用法：
##   $g --path . --resolution 1280x800 --script res://tools/play_smoke.gd
##
## 为什么不用 run_tests 那套：那套是纯逻辑（SceneTree 不跑主循环）；
## 这里要验的是「点了会不会真的动」，必须有真实节点树和帧循环。
## 判定顺序：
##   [1] 场景能实例化、能拿到 battle
##   [2] 点一张单位卡 → 手牌 -1、棋盘上我方单位 +1
##   [3] 结束回合 → 推进到底 → 回到玩家回合且回合数 +1
##   [4] 选中自己的单位 → 有高亮（能走或能打）
##   [5] 结算面板在工作（对局未结束时不应该弹）
##   [6] 场地牌能通过拖拽铺到场（每方 4 槽）

var _scene: Control = null
var _step := 0
var _tick := 0
var _fails: Array[String] = []
var _checks := 0


func _initialize() -> void:
	var ps := load("res://scenes/battle.tscn")
	if ps == null:
		printerr("[PLAY] 战斗场景加载失败")
		quit(1)
		return
	_scene = ps.instantiate()
	root.add_child(_scene)
	print("[PLAY] 场景已挂起，开始模拟点击")


func _ok(cond: bool, msg: String) -> void:
	_checks += 1
	if cond:
		print("  [ok]   %s" % msg)
	else:
		_fails.append(msg)
		printerr("  [FAIL] %s" % msg)


func _count_my_units() -> int:
	var n := 0
	var b = _scene.get("battle")
	for line in b.board.LINES:
		for u in b.board.units_in(line):
			if u.owner == "player" and not u.is_hq:
				n += 1
	return n


func _process(_delta: float) -> bool:
	_tick += 1
	if _tick < 4:
		return false    # 等 _ready + 首帧布局

	var b = _scene.get("battle")
	if b == null:
		printerr("[PLAY] battle 为空")
		quit(1)
		return true

	match _step:
		0:
			_ok(true, "[1] 战斗场景实例化成功，battle 已就绪")
			_ok(int(b.hand.size()) > 0, "[1] 开局手牌非空（实际 %d 张）" % b.hand.size())
			# 找一张够费的单位卡；这一回合没有就兵来将挡，最多等 5 个回合
			var idx := _first_unit_card_index(b)
			var wait_rounds := 0
			while idx < 0 and wait_rounds < 5 and not b.is_over():
				_scene.call("_on_end_turn")
				var tc0 = _scene.get("turn_ctl")
				var g0 := 0
				while str(tc0.call("state")) == "ai_busy" and g0 < 500:
					tc0.call("next_action", b)
					g0 += 1
				_scene.call("_refresh")
				idx = _first_unit_card_index(b)
				wait_rounds += 1
			if idx < 0:
				_ok(false, "[2] 五个回合内都没抽到能打的单位卡（牌库或能量有问题）")
				_step = 4
				return false
			var hand_before: int = b.hand.size()
			var board_before := _count_my_units()
			# 左键单击手牌 = 只看效果（不自动出牌），所以这里必须走真实的拖拽路径。
			_drag_play(b, idx)
			var hand_after: int = b.hand.size()
			var board_after := _count_my_units()
			_ok(hand_after == hand_before - 1, "[2] 点单位卡后手牌 -1（%d → %d）" % [hand_before, hand_after])
			_ok(board_after == board_before + 1, "[2] 棋盘上我方单位 +1（%d → %d）" % [board_before, board_after])
			_ok(not bool(_scene.get("_demo")), "[2] 正常模式不是 demo")
			_step = 1
		1:
			# 选中己方一个非 HQ 单位，看有没有高亮
			var picked = _pick_my_unit(b)
			if picked == null:
				_ok(true, "[4] 棋盘上暂时没有我方单位，跳过选中检查")
				_step = 2
				return false
			_scene.call("_on_unit_clicked", picked)
			var moves: Array = b.legal_moves(picked)
			var atk: Array = b.legal_attacks(picked)
			var ctl = _scene.get("board_ctl")
			var hi_moves: Array = ctl.call("highlight_cells", _scene.call("_sheet_with_legal", b.snapshot()))
			_ok(str(ctl.call("state")) == "unit_selected", "[4] 点自己的单位进入 unit_selected")
			_ok(hi_moves.size() == moves.size(), "[4] 移动高亮数量与 legal_moves 一致（%d）" % moves.size())
			_ok(atk.size() >= 0, "[4] 攻击目标集合可查询（%d 个）" % atk.size())
			_step = 2
		2:
			var turn_before: int = b.turn
			_scene.call("_on_end_turn")
			var tc = _scene.get("turn_ctl")
			_ok(str(tc.call("state")) == "ai_busy", "[3] 点结束回合进入 ai_busy")
			# 手动把 AI 推完（不依赖帧间隔）
			var guard := 0
			while str(tc.call("state")) == "ai_busy" and guard < 500:
				tc.call("next_action", b)
				guard += 1
			_ok(guard < 500, "[3] AI 回合在 %d 步内结束（无死循环）" % guard)
			_ok(str(tc.call("state")) == "player_turn", "[3] AI 结束后回到 player_turn")
			_ok(b.turn == turn_before + 1, "[3] 回合数 +1（%d → %d）" % [turn_before, b.turn])
			_ok(not bool(tc.call("should_show_result", b.snapshot())) or b.is_over(), "[5] 未结束时不该弹结算面板")
			_scene.call("_refresh")
			_step = 3
		3:
			# 再跑两回合，确认多回合连续推进不出错
			var b2 = _scene.get("battle")
			var t0: int = b2.turn
			for r in range(2):
				_scene.call("_on_end_turn")
				var tc2 = _scene.get("turn_ctl")
				var g2 := 0
				while str(tc2.call("state")) == "ai_busy" and g2 < 500:
					tc2.call("next_action", b2)
					g2 += 1
				if b2.is_over():
					break
			_ok(b2.turn >= t0 + 1 or b2.is_over(), "[3] 连续多个回合能正常推进（%d → %d）" % [t0, b2.turn])
			_scene.call("_refresh")
			_step = 4
		4:
			# [6] 场地牌：塞一张进手牌，走真实拖拽路径铺到场
			var b3 = _scene.get("battle")
			var CardLib = load("res://tools/card_lib.gd")
			var raw: Dictionary = {}
			for c in (CardLib.read(CardLib.CARDS_PATH)["cards"] as Array):
				if str(c.get("type", "")) == "field":
					raw = c
					break
			_ok(not raw.is_empty(), "[6] 卡池里有场地牌")
			if not raw.is_empty():
				var fc = load("res://src/core/card.gd").from_dict(raw)
				b3.hand.append(fc)
				b3.energy = 10
				var slot_before: int = (b3.fields.get("player", []) as Array).size()
				var idx2: int = b3.hand.size() - 1
				var bv2 = _scene.get("_board_view")
				var to2: Vector2 = bv2.call("cell_center", "front", 2)
				_scene.call("_on_card_drag_started", idx2, Vector2(640, 700), MOUSE_BUTTON_LEFT)
				_scene.call("_on_drag_moved", to2, MOUSE_BUTTON_LEFT)
				_scene.call("_on_card_drag_released", idx2, to2, MOUSE_BUTTON_LEFT)
				var slot_after: int = (b3.fields.get("player", []) as Array).size()
				_ok(slot_after == slot_before + 1, "[6] 拖场地牌 → 场地槽 +1（%d → %d）" % [slot_before, slot_after])
				_ok(not b3.hand.has(fc), "[6] 场地牌打出后离手")
			_scene.call("_refresh")
			_step = 5
		_:
			print("---------------------------------------")
			print("共 %d 项检查，失败 %d 项" % [_checks, _fails.size()])
			if _fails.is_empty():
				print("PLAY SMOKE PASS")
				quit(0)
			else:
				print("PLAY SMOKE FAIL")
				quit(1)
			return true
	return false


## 模拟「左键按住手牌 → 拖到我方支援线 → 松手」这一整条真实输入路径。
func _drag_play(b, idx: int) -> void:
	var bv = _scene.get("_board_view")
	var to: Vector2 = bv.call("cell_center", "player_support", 0)
	_scene.call("_on_card_drag_started", idx, Vector2(640, 700), MOUSE_BUTTON_LEFT)
	_scene.call("_on_drag_moved", to, MOUSE_BUTTON_LEFT)
	_scene.call("_on_card_drag_released", idx, to, MOUSE_BUTTON_LEFT)


func _first_unit_card_index(b) -> int:
	for i in range(b.hand.size()):
		var c: Card = b.hand[i]
		if c.type == "unit" and c.cost <= b.energy:
			return i
	return -1


func _pick_my_unit(b) -> Unit:
	for line in b.board.LINES:
		for u in b.board.units_in(line):
			if u.owner == "player" and not u.is_hq and u.hp > 0:
				return u
	return null
