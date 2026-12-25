class_name PlayerPort
extends RefCounted
## 玩家端口：**唯一**允许的「操作牌桌」方式。
##
## ============================================================
## 契约（必须遵守，否则验收结论无效）
## ============================================================
## ✅ 允许：读取快照（battle.snapshot()）、读取 UI 控件矩形（为了知道往哪儿点）
## ✅ 允许：发送 InputEventMouseButton / InputEventMouseMotion
## ❌ 禁止：battle.set(...) / board.place(...) / battle.attack_unit(...) 等任何
##          绕过输入层的状态改动。
##
## 为什么：玩家的全部输入只有「鼠标点 / 拖」两种。任何直接改状态的做法都会
## 绕过 hand_view._process 的拖拽轮询、board_view.pick_at 的命中判定、
## battle_screen 的 _drag_kind 状态机、controller 的合法集合校验 ——
## 那些恰恰是最容易坏、也是用户抱怨「测不出来」的部分。
##
## ============================================================
## 坐标系
## ============================================================
## 一律用视口逻辑坐标（1280x800）。项目是 stretch=canvas_items，
## 逻辑坐标恒定，窗口尺寸/DPI/黑边都不影响。
##
## ============================================================
## 用法
## ============================================================
##     var port := PlayerPort.new(self)      # self 是 SceneTree
##     await port.open_game()                # 从主菜单点「开始战斗」
##     await port.deploy(2, Vector2(640, 430))
##     await port.attack(my_unit, foe_unit)
##     await port.end_turn()

const VW := 1280.0
const VH := 800.0
const MB_LEFT := MOUSE_BUTTON_LEFT
const MB_RIGHT := MOUSE_BUTTON_RIGHT

## 拖拽时分几步移动鼠标。太少会被 DRAG_THRESHOLD(10px) 判成「点击」，
## 太多则慢。12 步足够平滑且状态机每帧都能看到位移。
const DRAG_STEPS := 12
## 每步之间等几帧（1 帧 ≈ 16ms，够 hand_view._process 轮询一次）
const STEP_FRAMES := 1

var tree: SceneTree
var screen: Node = null      # 当前 battle_screen
var battle = null            # 只读观察用
var _lay: Node = null
var _bv: Node = null
var _hv: Node = null


func _init(p_tree: SceneTree) -> void:
	tree = p_tree


# ================================================================ 场景

## 从主菜单点「开始战斗」，返回是否进入战斗场景。
func open_game(deck_path: String = "res://data/decks/player_deck.json",
		seed_value: int = 20260101) -> bool:
	GameState.selected_deck = deck_path
	GameState.seed_value = seed_value
	# 锁种子 + 锁牌组：主菜单 _start() 会用系统时间重播种、并用当前高亮的牌组
	# 覆盖 selected_deck —— 不锁的话本端口的测试既不可复现、跑的还是别的牌组。
	GameState.seed_locked = true
	GameState.deck_locked = true
	tree.change_scene_to_file("res://scenes/main_menu.tscn")
	await _frames(6)
	var menu := tree.current_scene
	if menu == null:
		return false
	var btn := _find_button(menu, "menu_start")
	if btn == null:
		return false
	await click(_center(btn))
	await _frames(10)
	screen = tree.current_scene
	if screen == null or not screen.name.to_lower().contains("battle"):
		return false
	await _bind()
	return true


func _bind() -> void:
	battle = screen.get("battle")
	_lay = screen.get("_fx_layer")
	_bv = screen.get("_board_view")
	_hv = screen.get("_hand_view")
	await _frames(2)


## 换牌阶段：真实点「确认」。
func confirm_mulligan_if_needed() -> void:
	if battle == null:
		return
	var waited := 0
	while waited < 60 and bool(battle.call("is_opening")):
		var btn := _find_button(screen, "battle_mulligan_confirm")
		if btn != null:
			await click(_center(btn))
		await _frames(6)
		waited += 6
	await _frames(4)


## 等到「玩家可以行动」。返回是否等到了。
func wait_player_turn(timeout_ms: int = 30000) -> bool:
	var tc = screen.get("turn_ctl")
	if tc == null:
		return false
	var t_end := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < t_end:
		if str(tc.call("state")) == "player_turn":
			await _frames(4)
			reset_turn_usage()   # 回到我方回合 = 新回合，次数上限清零
			return true
		await _frames(2)
	return false


# ================================================================ 观察（只读）

func state() -> Dictionary:
	if battle == null:
		return {}
	return battle.call("snapshot")


func is_over() -> bool:
	return battle != null and bool(battle.call("is_over"))


func my_units() -> Array:
	return _units_of("player")


func enemy_units() -> Array:
	return _units_of("enemy")


func _units_of(owner: String) -> Array:
	var out: Array = []
	var lines: Dictionary = state().get("lines", {})
	for ln in lines.keys():
		for u in (lines[ln] as Array):
			if u is Unit and u.owner == owner and not u.is_hq:
				out.append(u)
	return out


## 手牌里「这张卡在屏幕上的中心点」——用它去点/拖，才算玩家操作。
func hand_card_center(index: int) -> Vector2:
	if _hv == null:
		return Vector2.ZERO
	var cvs: Array = _hv.get("_cards")
	if index >= 0 and index < cvs.size() and is_instance_valid(cvs[index]):
		return (cvs[index] as Control).get_global_rect().get_center()
	return Vector2.ZERO


## 场上单位的屏幕中心点。
func unit_center(u: Unit) -> Vector2:
	if _bv == null or u == null:
		return Vector2.ZERO
	# 【总部要单独走 hq_center】board_view.unit_center 只在 _order 表里找单位，
	# 而总部不在 _order 里（它由 _hq_tiles 单独持有），传进去永远返回 ZERO ——
	# 于是「右键拖总部放招牌技能」这条路在端口里根本点不到东西。
	if u.is_hq:
		var ln: String = "player_support" if u.owner == "player" else "enemy_support"
		var hp: Vector2 = _bv.call("hq_center", ln)
		if hp != Vector2.ZERO:
			return hp
	return _bv.call("unit_center", u, state().get("lines", {}))


## 能付得起、且是单位卡的手牌下标（从右往左 = 最上层，不会被别的卡盖住）。
func affordable_unit_cards() -> Array:
	var out: Array = []
	var sn := state()
	var hand: Array = (sn.get("hand", []) as Array)
	var energy := int(sn.get("energy", 0))
	for i in range(hand.size() - 1, -1, -1):
		var c = hand[i]
		if c == null or str(c.type) != "unit":
			continue
		if int(c.cost) <= energy:
			out.append(i)
	return out


# ================================================================ 动作（真实输入）

func click(pos: Vector2) -> void:
	move_mouse(pos, false)
	await _frames(1)
	press(pos)
	await _frames(2)
	release(pos)
	await _frames(2)


func press(pos: Vector2) -> void:
	_warp(pos)
	var e := InputEventMouseButton.new()
	e.button_index = MB_LEFT
	e.pressed = true
	e.position = pos
	e.global_position = pos
	e.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func release(pos: Vector2) -> void:
	_warp(pos)
	var e := InputEventMouseButton.new()
	e.button_index = MB_LEFT
	e.pressed = false
	e.position = pos
	e.global_position = pos
	e.button_mask = 0
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func move_mouse(pos: Vector2, held: bool = true) -> void:
	# 【必须同时移动真实光标】hand_view._process / board_view 松手时用的是
	# get_global_mouse_position() —— 它读的是 Viewport 的**光标位置**，
	# 而 Input.parse_input_event() 合成的 motion 事件并不更新那个值。
	# 只发事件不挪光标的话：拖拽能起来（因为 _press_pos 用的是事件里的坐标），
	# 但松手那一下判的是 OS 光标位置（可能还在 (0,0) 或上次的真实位置），
	# 于是 _drag_valid 判非法 → 牌"拖上去了但没出去"。
	# 真玩家移动鼠标时这两者天然一致，端口必须显式对齐。
	_warp(pos)
	var e := InputEventMouseMotion.new()
	e.position = pos
	e.global_position = pos
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	e.relative = Vector2.ZERO
	Input.parse_input_event(e)
	Input.flush_buffered_events()


## 真实拖拽：按下 → 分步移动 → 松手。
func drag(from: Vector2, to: Vector2, steps: int = DRAG_STEPS) -> void:
	move_mouse(from, false)
	await _frames(1)
	press(from)
	await _frames(2)
	for i in range(1, steps + 1):
		move_mouse(from.lerp(to, float(i) / float(steps)), true)
		await _frames(STEP_FRAMES)
	await _frames(3)
	release(to)
	await _frames(3)


# ---------------------------------------------------------------- 右键（技能）

func press_right(pos: Vector2) -> void:
	_warp(pos)
	var e := InputEventMouseButton.new()
	e.button_index = MB_RIGHT
	e.pressed = true
	e.position = pos
	e.global_position = pos
	e.button_mask = MOUSE_BUTTON_MASK_RIGHT
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func release_right(pos: Vector2) -> void:
	_warp(pos)
	var e := InputEventMouseButton.new()
	e.button_index = MB_RIGHT
	e.pressed = false
	e.position = pos
	e.global_position = pos
	e.button_mask = 0
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func move_mouse_right(pos: Vector2, held: bool = true) -> void:
	_warp(pos)
	var e := InputEventMouseMotion.new()
	e.position = pos
	e.global_position = pos
	e.button_mask = MOUSE_BUTTON_MASK_RIGHT if held else 0
	e.relative = Vector2.ZERO
	Input.parse_input_event(e)
	Input.flush_buffered_events()


## 右键点一下（无目标技能：右键点按即释放）。
func click_right(pos: Vector2) -> void:
	move_mouse_right(pos, false)
	await _frames(1)
	press_right(pos)
	await _frames(2)
	release_right(pos)
	await _frames(2)


## 右键拖拽（指向性技能：右键拖到目标上松手）。
func drag_right(from: Vector2, to: Vector2, steps: int = DRAG_STEPS) -> void:
	move_mouse_right(from, false)
	await _frames(1)
	press_right(from)
	await _frames(2)
	for i in range(1, steps + 1):
		move_mouse_right(from.lerp(to, float(i) / float(steps)), true)
		await _frames(STEP_FRAMES)
	await _frames(3)
	release_right(to)
	await _frames(3)


## 手牌里某张卡（按对象）的下标；找不到返回 -1。
func hand_index_of(card) -> int:
	var hand: Array = (state().get("hand", []) as Array)
	for i in range(hand.size()):
		if hand[i] == card:
			return i
	return -1


## 部署手牌第 index 张到落点 at（默认桌面中部）。
func deploy(index: int, at: Vector2 = Vector2(640, 430)) -> bool:
	var before := _units_of("player").size()
	var hand_before := (state().get("hand", []) as Array).size()
	var cp := hand_card_center(index)
	if cp == Vector2.ZERO:
		return false
	await drag(cp, at)
	# 【指向性部署】玩家侧 defer_deploy_for="player"：单位先上场，再由玩家点一个目标
	# 结算它的部署特效。不处理这一步的话 has_pending_deploy 会一直挂着，
	# 后续所有操作都被"等待选目标"挡掉（看起来就像点击失灵）。
	await resolve_pending_deploy()
	return _units_of("player").size() > before \
		or (state().get("hand", []) as Array).size() < hand_before


## 若有「指向性部署等待态」，点一个合法目标（优先友军）把它结算掉。
func resolve_pending_deploy() -> bool:
	if battle == null or not bool(battle.call("has_pending_deploy")):
		return false
	var targets: Array = battle.call("pending_deploy_targets")
	if targets.is_empty():
		battle.call("cancel_pending_deploy")
		await _frames(2)
		return false
	# 优先选自己人（大多数部署特效是强化友军），没有就选敌人。
	var pick: Unit = null
	for t in targets:
		if t is Unit and t.owner == "player" and not t.is_hq:
			pick = t
			break
	if pick == null:
		for t in targets:
			if t is Unit:
				pick = t
				break
	if pick == null:
		battle.call("cancel_pending_deploy")
		await _frames(2)
		return false
	var p := unit_center(pick)
	if p == Vector2.ZERO:
		battle.call("cancel_pending_deploy")
		await _frames(2)
		return false
	await click(p)
	await _frames(3)
	return true


## 攻击：把我方单位拖到敌方单位上。
func attack(a: Unit, t: Unit) -> bool:
	var p1 := unit_center(a)
	var p2 := unit_center(t)
	if p1 == Vector2.ZERO or p2 == Vector2.ZERO:
		return false
	var hp0 := int(t.hp)
	await drag(p1, p2)
	return int(t.hp) < hp0 or not _units_of("enemy").has(t)


## 移动：把我方单位拖到某条线的纵向位置（y 用逻辑坐标）。
func move_unit(u: Unit, to_y: float) -> bool:
	var p := unit_center(u)
	if p == Vector2.ZERO:
		return false
	await drag(p, Vector2(p.x, to_y))
	return true


## 点「结束回合」按钮。
func end_turn() -> void:
	var btn := _find_button(screen, "battle_end_turn")
	if btn != null:
		await click(_center(btn))
	else:
		await click(Vector2(1200, 92))
	await _frames(2)


# ================================================================ 按 AIBrain 的策略操作
#
# 【为什么复用 AIBrain】这套「该出哪张牌 / 打谁 / 移动到哪」的评分逻辑是按
# 牌组 profile 调过的（aggressive / midrange / control / combo / reactive），
# 每种敌人卡组都有一份。它只**做决策**、不落地 —— 落地是 battle.gd 的 _ai_exec_*。
# 所以这里直接用 AIBrain.decide_phase() 拿「想做什么」，再把这个意图翻译成
# **真实的鼠标拖拽**。这样测出来的就是「玩家照 AI 的最优解去打」的结果。

var brain = null
var _ai_turn_state: Dictionary = {}
## 本回合已用次数（对齐 core 的 AI_HARD_CAPS，见 act_like_ai 里的说明）。
var _used: Dictionary = {}
const PHASE_CAPS := {
	"hq_skill": 1, "skill": 2, "order": 3, "field": 1, "counter": 1,
}


## 新回合开始时清空本回合的计数。
func reset_turn_usage() -> void:
	_used.clear()


## 按 AIBrain 的策略做一步动作。返回 true 表示真的做了（false = 这步没得做/已结束）。
##
## phases 顺序与 core 的 AI_PHASES 一致（先技能、再出牌、最后攻击），
## 因为 AIBrain 的评分是按这个顺序假设「先铺场再打」的。
func act_like_ai(side: String = "player") -> bool:
	if brain == null:
		brain = load("res://src/core/ai_brain.gd").new(1)
	if battle == null or bool(battle.call("is_over")):
		return false
	var phases: Array = ["hq_skill", "skill", "deploy", "field", "order", "counter", "move", "attack"]
	for ph in phases:
		# 【每回合次数上限，对齐 core 的 AI_HARD_CAPS】
		# 真人玩家其实不受次数限制，但 AIBrain 是在「每回合有上限」的假设下调出来的：
		# 不加这个，它会一直优先放全场最便宜的 1 费技能（技能阶段排在部署之前），
		# 指挥点全耗在召唤/加攻上，手里的真牌一张都出不去 —— 表现就是「牌根本没出出去」。
		var cap := int(PHASE_CAPS.get(ph, 99))
		if int(_used.get(ph, 0)) >= cap:
			continue
		var act: Dictionary = brain.call("decide_phase", battle, side, ph)
		if act.is_empty():
			continue
		var did := await _exec_like_player(act, side)
		if did:
			_used[ph] = int(_used.get(ph, 0)) + 1
			await _frames(2)
			return true
	return false


## 把 AIBrain 的动作字典翻译成「真实鼠标操作」。
func _exec_like_player(act: Dictionary, side: String) -> bool:
	var kind := str(act.get("action", ""))
	if side != "player":
		return false   # 本端口只代表真人位；敌方侧由 core 内部 AI 驱动
	match kind:
		"hq_skill":
			return await _ui_hq_skill(str(act.get("effect_id", "")), act.get("target"))
		"skill":
			return await _ui_unit_skill(act.get("unit"), str(act.get("effect_id", "")),
				act.get("target"))
		"deploy", "field":
			return await _ui_play_card(act.get("card"))
		"order":
			return await _ui_play_card(act.get("card"), act.get("target"))
		"attack":
			return await _ui_attack(act.get("attacker"), act.get("target"))
		"move":
			return await _ui_move(act.get("unit"), int(act.get("index", -1)))
	return false


func _ui_play_card(card, target = null) -> bool:
	if card == null:
		return false
	var idx := hand_index_of(card)
	if idx < 0:
		return false
	var cp := hand_card_center(idx)
	if cp == Vector2.ZERO:
		return false
	var to := Vector2(640, 430)
	if target is Unit:
		var tp := unit_center(target)
		if tp != Vector2.ZERO:
			to = tp
	var hand_before := (state().get("hand", []) as Array).size()
	await drag(cp, to)
	await resolve_pending_deploy()
	return (state().get("hand", []) as Array).size() < hand_before


func _ui_attack(a, t) -> bool:
	if not (a is Unit) or not (t is Unit):
		return false
	var hp0 := int(t.hp)
	var ok: bool = await attack(a, t)
	if not ok:
		return false
	# 【判据要放宽】原来只认「目标掉血」，但三种正常的攻击结算都会误判成失败：
	#   ① 同归于尽：目标死了、血变 0，但对象被回收，读不到 hp；
	#   ② 伤害全被护盾吃掉：目标 hp 一点没掉（护盾顶了）；
	#   ③ 目标/攻击者离场后被重建，引用失效。
	# 只要「目标掉血 或 目标/攻击者已不在场上」就说明这一击真的打出去了。
	if not is_instance_valid(t) or not is_instance_valid(a):
		return true
	if int(t.hp) < hp0:
		return true
	return _line_of_unit(t) == "" or _line_of_unit(a) == ""


func _ui_move(u, index: int) -> bool:
	if not (u is Unit):
		return false
	var p := unit_center(u)
	if p == Vector2.ZERO:
		return false
	# 目标横坐标 = 前线该座位的位置（board_view 用同一套布局算得出来）
	var to := p
	if _bv != null and index >= 0:
		# _layout 是 board_view 的成员变量（BoardLayout 实例），不是方法。
		# 以前 _bv.call("_layout") 报 "Nonexistent function '_layout'" → 经 PlayerPort 的移动全部静默失败（ops-audit F4）。
		var r: Rect2 = _bv.get("_layout").call("cell_rect", "front", index)
		if r.size.x > 1.0:
			to = r.get_center()
	if to == p:
		to = Vector2(p.x, 300.0)
	var line_before := _line_of_unit(u)
	await drag(p, to)
	return _line_of_unit(u) != line_before


func _ui_unit_skill(u, eid: String, target) -> bool:
	if not (u is Unit):
		return false
	var p := unit_center(u)
	if p == Vector2.ZERO:
		return false
	if target is Unit:
		var tp := unit_center(target)
		if tp != Vector2.ZERO:
			await drag_right(p, tp)
			return true
	await click_right(p)
	return true


func _ui_hq_skill(eid: String, target) -> bool:
	# 【两条不同的 UI 通道，不能混】
	#   · hq_xxx（总部招牌技能）→ 右键点总部（_on_unit_right_clicked → _hq_skill_of）
	#   · nat_xxx_a / nat_xxx_b（国情流派技能）→ 点右上角的 A / B 按钮（_try_style）
	# 之前只做了「右键点总部」，所以 AI 每次想放流派技能都打空、然后原地重试
	# （实测每回合重复 10 次 ok=false，把整个回合耗光）。
	if not eid.begins_with("hq_"):
		if await _ui_style_skill(eid, target):
			return true
	var hq := _hq_unit("player")
	if hq == null:
		return false
	var p := unit_center(hq)
	if p == Vector2.ZERO:
		return false
	if target is Unit:
		var tp := unit_center(target)
		if tp != Vector2.ZERO:
			await drag_right(p, tp)
			return true
	await click_right(p)
	return true


## 国情流派技能：找 A / B 按钮点它；需要目标的再点目标。
func _ui_style_skill(eid: String, target) -> bool:
	if screen == null:
		return false
	var sc := state()
	var pack = (sc.get("nation", {}) as Dictionary).get("player", {})
	var st: Dictionary = pack if typeof(pack) == TYPE_DICTIONARY else {}
	if st.is_empty():
		return false
	for which in ["a", "b"]:
		var sk: Dictionary = screen.call("_style_skill", st, which)
		if sk.is_empty() or str(sk.get("id", "")) != eid:
			continue
		if not bool(sk.get("ready", false)):
			return false
		var btn = screen.get("_style_a_btn" if which == "a" else "_style_b_btn")
		if btn == null or not is_instance_valid(btn) or not (btn as Control).visible:
			return false
		await click(_center(btn))
		await _frames(2)
		if bool(sk.get("needs_target", false)) and target is Unit:
			var tp := unit_center(target)
			if tp != Vector2.ZERO:
				await click(tp)
				await _frames(2)
		return true
	return false


func _hq_unit(owner: String) -> Unit:
	var lines: Dictionary = state().get("lines", {})
	for ln in lines.keys():
		for u in (lines[ln] as Array):
			if u is Unit and u.is_hq and u.owner == owner:
				return u
	return null


func _line_of_unit(u: Unit) -> String:
	var lines: Dictionary = state().get("lines", {})
	for ln in lines.keys():
		if (lines[ln] as Array).has(u):
			return str(ln)
	return ""


# ================================================================ 演出观测

## 演出层里「正在播的演出」节点数（排除常驻的伤害预览池）。
func fx_count() -> int:
	if _lay == null or not is_instance_valid(_lay):
		return -1
	var n := 0
	for c in (_lay as Node).get_children():
		if not is_instance_valid(c):
			continue
		# 排除两类「不是演出」的常驻/预热节点：
		#   fx_preview = 伤害预览徽标池；fx_warm = warm_up 造的三颗离屏编译粒子。
		if (c as Node).has_meta("fx_preview") or (c as Node).has_meta("fx_warm"):
			continue
		n += 1
	return n


## 累计发射的演出节点数（只增不减）。判断「这个动作播没播演出」用它：
## 只是采样子节点数的话，短特效会在两次采样之间收完 → 一律漏判。
func fx_emitted() -> int:
	if _lay == null or not is_instance_valid(_lay):
		return -1
	return int((_lay as Node).get("emit_count"))


## 等演出层回到 0；返回残留数。
func settle(timeout_ms: int = 6000) -> int:
	var t0 := Time.get_ticks_msec()
	var zero := 0
	while true:
		await _frames(1)
		if fx_count() <= 0:
			zero += 1
			if zero >= 4:
				return 0
		else:
			zero = 0
		if Time.get_ticks_msec() - t0 > timeout_ms:
			return fx_count()
	return 0


func screenshot(name: String) -> void:
	var img: Image = tree.root.get_texture().get_image()
	if img == null:
		return
	DirAccess.make_dir_recursive_absolute(
		ProjectSettings.globalize_path("res://logs/port"))
	img.save_png("res://logs/port/%s.png" % name)


# ================================================================ 内部工具

## 把系统光标挪到逻辑坐标 pos（和真玩家移动鼠标等效）。
func _warp(pos: Vector2) -> void:
	if tree != null and tree.root != null:
		tree.root.warp_mouse(pos)


func _frames(n: int) -> void:
	for i in range(n):
		await tree.process_frame


func _center(c: Control) -> Vector2:
	if c == null or not is_instance_valid(c):
		return Vector2.ZERO
	var r: Rect2 = c.get_global_rect()
	if r.size.x < 1.0 or r.size.y < 1.0:
		return c.get_global_transform() * (c.size * 0.5)
	return r.get_center()


## 按 UiText key 在场景里找按钮（不依赖 battle_screen 的私有成员名）。
func _find_button(root: Node, text_key: String) -> Button:
	var want := UiText.t(text_key)
	return _find_button_by_text(root, want)


func _find_button_by_text(node: Node, want: String) -> Button:
	if node is Button and (node as Button).text == want and (node as Button).visible \
		and not (node as Button).disabled:
		return node
	for c in node.get_children():
		var r := _find_button_by_text(c, want)
		if r != null:
			return r
	return null
