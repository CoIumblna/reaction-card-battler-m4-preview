extends SceneTree
## 动画帧序列验收：走**真实 UI 回调**（`_attack` / `_move` / `_play`），
## 在动作触发后的多个时间点连续截图，证明「动画真的在动、并且会自己收尾」。
##
## 为什么不能只用 fx_shot.gd：
##   那个工具直接调 `fx_layer.attack(...)` 这类底层函数，绕过了 battle_screen
##   的 `_attack()` / `_move()` / `_play()`。而用户报的「动画有问题」恰恰出在
##   这几个中间层（例如 `_move()` 曾经用 `unit_center()` 取到**刷新前**的坐标，
##   from == to，move_trail 里 `if ln < 4.0: return` 直接早退 —— 底层函数没毛病，
##   是调用方喂了退化参数）。只测底层 = 自欺欺人。
##
## 每个动作做三件事：
##   [A] 触发后立刻数 fx_layer 子节点 —— 必须 > 0（有东西在播）
##   [B] 连拍 3 帧（第 2/8/20 帧）存 PNG，交 vision 复核「看得出运动」
##   [C] 等动画自然结束，再数子节点 —— 必须回到 0（没有残留）
##
## 用法（**不能带 --headless**，要真渲染）：
##   godot --path . --script res://tools/anim_capture.gd
## 末行 CHECKS=n FAILS=m EXPECTED=n

const EXPECTED_CHECKS := 15

var checks := 0
var fails := 0
var _scene = null
var _battle = null
var _bv = null
var _lay = null


func _initialize() -> void:
	print("========== 动画帧序列（真实 UI 回调） ==========")
	_scene = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_scene)
	await process_frame
	await process_frame

	_battle = _scene.get("battle")
	_bv = _scene.get("_board_view")
	_lay = _scene.get("_fx_layer")
	_ok(_battle != null and _bv != null and _lay != null, "[1] 场景/棋盘/特效层就绪")
	if _battle == null or _bv == null or _lay == null:
		_finish()
		return
	if bool(_battle.call("is_opening")):
		_battle.call("begin_first_turn")
	_battle.set("energy", 99)
	_battle.set("max_energy", 99)

	await _case_attack()
	await _case_move()
	await _case_deploy()
	await _case_order()
	_finish()


## 清空三条阵线上的所有非总部单位（每个用例都从同一初始态开始）。
func _clear_board() -> void:
	for line in ["front", "player_support", "enemy_support"]:
		var lst: Array = _battle.board.call("ordered_units_in", line)
		for u in lst:
			_battle.board.call("remove", u)


## 造一对攻守单位（都放在前线，保证 unit_center 能取到坐标）。
func _seed_pair() -> Array:
	var clear_ok := true
	_clear_board()
	_scene.call("_refresh")
	var a: Unit = Unit.from_dict({"id": "anim_atk", "name": "anim_atk",
		"hp": 30, "attack": 3, "owner": "player"})
	var d: Unit = Unit.from_dict({"id": "anim_def", "name": "anim_def",
		"hp": 30, "attack": 1, "owner": "enemy"})
	clear_ok = clear_ok and bool(_battle.board.call("place", a, "front", 1))
	clear_ok = clear_ok and bool(_battle.board.call("place", d, "front", 3))
	_battle.set("turn", 2)
	_battle.set("turn_owner", "player")
	_scene.call("_refresh")
	return [a, d, clear_ok]


func _kids() -> int:
	return _lay.get_child_count()


func _settle(max_frames: int = 90) -> void:
	for i in range(max_frames):
		await process_frame
		if _kids() <= 0:
			return


func _snap(path: String) -> void:
	var img := root.get_texture().get_image()
	img.save_png(path)


func _case_attack() -> void:
	print("---- 攻击 ----")
	var pair := _seed_pair()
	var a: Unit = pair[0]
	var d: Unit = pair[1]
	_ok(bool(pair[2]), "[2] 攻击用例摆位成功")
	var from: Vector2 = _bv.call("unit_center", a,
		(_battle.call("snapshot").get("lines", {}) as Dictionary))
	var to: Vector2 = _bv.call("unit_center", d,
		(_battle.call("snapshot").get("lines", {}) as Dictionary))
	_ok(from.distance_to(to) > 20.0, "[3] 攻守双方坐标不重合（%.0f px）" % from.distance_to(to))
	_scene.call("_attack", a, d)
	await process_frame
	var peak := _kids()
	_ok(peak > 0, "[4] 攻击瞬间有特效节点（%d）" % peak)
	await _wait(2)
	_snap("logs/anim_attack_f02.png")
	await _wait(6)
	_snap("logs/anim_attack_f08.png")
	await _settle(180)
	_ok(_kids() == 0, "[5] 攻击特效播完自动清空（残留 %d）" % _kids())


func _case_move() -> void:
	print("---- 移动 ----")
	# 【为什么要单独摆这一组】core 有「前线有敌对单位就不能推进」的规则
	# （battle.gd 的 move_unit）。攻击用例把敌人放在前线，直接拿来测移动会
	# 得到 0 个合法候选（第一版就是这么红的，不是 UI 坏）。移动必须用
	# 「我方支援线一支部队 + 敌方前线空着」这一组。
	_clear_board()
	var a: Unit = Unit.from_dict({"id": "anim_mover", "name": "anim_mover",
		"hp": 30, "attack": 3, "owner": "player"})
	var placed: bool = bool(_battle.board.call("place", a, "player_support", 1))
	_battle.set("turn", 2)
	_battle.set("turn_owner", "player")
	_scene.call("_refresh")
	_ok(placed, "[6] 移动用例摆位成功")
	var sheet: Dictionary = _battle.call("snapshot")
	var from: Vector2 = _bv.call("unit_center", a, sheet.get("lines", {}))
	var moves: Array = _battle.call("legal_moves", a)
	var did := false
	var to: Vector2 = Vector2.ZERO
	for m in moves:
		if typeof(m) == TYPE_ARRAY and m.size() == 2 and str(m[0]) == "front":
			_scene.call("_move", a, "front", int(m[1]))
			did = true
			break
	_ok(did, "[7] 找到一条「支援线→前线」的合法移动（%d 个候选）" % moves.size())
	await process_frame
	# 【这是用户报「移动没有动画」的直接断言】起终点必须不同，
	# 否则 move_trail 内部 `if ln < 4.0: return` 会静默早退，单位看起来是瞬移。
	to = _bv.call("unit_center_sheet", _battle.call("snapshot"), a)
	_ok(from.distance_to(to) > 20.0,
		"[8] 移动起终点真的不同（%.0f px）" % from.distance_to(to))
	var peak := _kids()
	_ok(peak > 0, "[9] 移动瞬间有拖尾节点（%d）" % peak)
	await _wait(2)
	_snap("logs/anim_move_f02.png")
	await _wait(6)
	_snap("logs/anim_move_f08.png")
	await _settle(180)
	_ok(_kids() == 0, "[10] 移动拖尾播完自动清空（残留 %d）" % _kids())


func _case_deploy() -> void:
	print("---- 部署 ----")
	var pair := _seed_pair()
	_ok(bool(pair[2]), "[11] 部署用例摆位成功")
	var card: Card = null
	for c in DataLoader.load_cards():
		if c.type == "unit" and c.cost <= 3:
			card = c
			break
	if card == null:
		_ok(false, "[12] 找不到可部署单位卡")
		return
	_scene.call("_play", card, null)
	# 【P2-4】`_play()` 内部只在「指向性部署 pending」分支里调 `_refresh()`，
	# 而真实玩家路径是 `_on_drag_released` → `_play()` → **函数末尾再 `_refresh()`**。
	# 少了这一下，用例截到的还是「卡牌还没出现在阵线上」的旧画面，
	# 于是「部署动画看起来什么都没发生」。补上，与实际路径对齐。
	_scene.call("_refresh")
	await process_frame
	var peak := _kids()
	_ok(peak > 0, "[12] 部署瞬间有落地/国家特效节点（%d）" % peak)
	await _wait(8)
	_snap("logs/anim_deploy_f08.png")
	await _wait(30)
	_snap("logs/anim_deploy_f38.png")
	await _settle(240)
	_ok(_kids() == 0, "[13] 部署特效播完自动清空（残留 %d）" % _kids())


func _case_order() -> void:
	print("---- 指令 ----")
	var pair := _seed_pair()
	var d: Unit = pair[1]
	var card: Card = null
	var eng := EffectEngine.new()
	eng.load_from_file()
	for c in DataLoader.load_cards():
		if c.type != "order":
			continue
		var e: Dictionary = eng.get_effect(str(c.effect))
		if not e.is_empty() and str(e.get("scope", "")) in ["enemy_unit", "all_enemy"]:
			card = c
			break
	if card == null:
		_ok(false, "[13] 找不到可对敌的指令卡")
		return
	_scene.call("_play", card, d)
	await process_frame
	var peak := _kids()
	_ok(peak > 0, "[14] 指令瞬间有战场级特效节点（%d）" % peak)
	await _wait(6)
	_snap("logs/anim_order_f06.png")
	await _wait(20)
	_snap("logs/anim_order_f26.png")
	await _settle(240)
	_ok(_kids() == 0, "[15] 指令特效播完自动清空（残留 %d）" % _kids())


func _wait(n: int) -> void:
	for i in range(n):
		await process_frame


func _ok(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		fails += 1
		print("  FAIL  ", msg)
	else:
		print("  PASS  ", msg)


func _finish() -> void:
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, EXPECTED_CHECKS])
	print("PASS" if fails == 0 else "FAIL")
	await _teardown()
	quit(0 if fails == 0 else 1)


## 【P2-7】quit 前彻底释放。分两步，缺一不可：
##   ① 根场景 `queue_free()` 只是**登记**删除、要到帧末才真落地，所以必须再空转
##      两帧，让「场景树里的东西」真的析构完；
##   ② 光 ① 还不够 —— 场景里有节点**从一开始就没挂进树**（`new()` 之后忘了
##      `add_child()`），它们既不在 root 下，`queue_free()` 也就登记不到。
##      这类节点只能靠 `Node.get_orphan_node_ids()` 揪出来逐个 `free()`。
## 不做 ② 的话，引擎退出时会打印
##   `WARNING: 13 RIDs of type "CanvasItem" were leaked at exit` /
##   `WARNING: 30 ObjectDB instances were leaked at exit`
## —— 那是「脚本收尾没做」的噪声，会把真实泄漏掩盖掉。
##
## 【为什么是「收孤儿」而不是去改源头】这些孤儿 Label 的造主在 `src/ui/` 里
## （本轮 P2-7 的范围只到 tools/ 下的门禁脚本，`src/ui/` 由别人在改），
## 所以这里只在**退出前**把已经产生的孤儿释放掉，不动源头。
## 源头修好后 ② 会自然变成空操作，本函数不需要再改。
func _teardown() -> void:
	for c in root.get_children():
		c.queue_free()
	await process_frame
	await process_frame
	for id in Node.get_orphan_node_ids():
		var n = instance_from_id(id)
		if n is Node and not (n as Node).is_inside_tree():
			n.free()
	await process_frame
	await process_frame
