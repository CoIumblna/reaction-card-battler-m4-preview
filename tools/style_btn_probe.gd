extends SceneTree
## 流派按键 / 总部技能可达性探针（headless，端到端，走真实玩家手势）。
##
## 用户报：「枫丹的审判我开不出来，你是不是没有放按键，同时检查一下别的国家的」
##
## 覆盖七个国家，每个国家 8 项：
##   [A] 两个流派按键存在、visible、有文本
##   [B] 几何命中 —— 按键中心点做同规则命中测试，命中的必须是该 Button
##   [C] 点 A 键 → （需要目标则再点合法单位）→ core 真的结算
##   [D] 总部招牌技能走**右键拖拽**（有目标）或**右键点按**（无目标）→ core 真的结算
##   [E] 等点目标时点空地能取消（回归：以前没有取消路径，点歪一次就永久卡死）
##
## 用法：godot --headless --path . --script res://tools/style_btn_probe.gd
## 末行输出 CHECKS=n FAILS=m EXPECTED=n

const DECKS := {
	"mondstadt": "res://data/decks/deck_01.json",
	"liyue": "res://data/decks/deck_02.json",
	"inazuma": "res://data/decks/deck_03.json",
	"sumeru": "res://data/decks/deck_04.json",
	"fontaine": "res://data/decks/deck_05.json",
	"natlan": "res://data/decks/deck_06.json",
	"snezhnaya": "res://data/decks/deck_07.json",
}

var _checks: int = 0
var _fails: int = 0
## 每国 5 项（A/B/E/C/D）+ 1 项加载检查
const EXPECTED_CHECKS := 7 * 5 + 1


func _initialize() -> void:
	_run()


func _ok(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_fails += 1
		print("  FAIL  ", msg)
	else:
		print("  PASS  ", msg)


## 复现 Godot 的鼠标命中顺序：后绘制（子节点靠后）的控件先收到输入。
func _hit_at(root: Node, p: Vector2) -> Control:
	for i in range(root.get_child_count() - 1, -1, -1):
		var c: Node = root.get_child(i)
		if c is Control:
			var ctl: Control = c
			if not ctl.is_visible_in_tree():
				continue
			if ctl.mouse_filter != Control.MOUSE_FILTER_IGNORE and ctl.get_global_rect().has_point(p):
				var inner := _hit_at(ctl, p)
				return inner if inner != null else ctl
			var deep := _hit_at(ctl, p)
			if deep != null:
				return deep
		elif c is Node2D:
			var deep2 := _hit_at(c, p)
			if deep2 != null:
				return deep2
	return null


## 造靶子：敌方前线 1 个、我方支援线 1 个，让需要指向的技能有合法目标。
func _seed_targets(battle) -> void:
	var e1: Unit = Unit.from_dict({"id": "probe_enemy", "name": "probe_enemy",
		"hp": 9, "attack": 1, "owner": "enemy"})
	battle.board.place(e1, "front", 1)
	var f1: Unit = Unit.from_dict({"id": "probe_friend", "name": "probe_friend",
		"hp": 9, "attack": 1, "owner": "player"})
	battle.board.place(f1, "player_support", 1)


func _pick_target(battle, scope: String):
	var side := "enemy" if scope == "enemy_unit" else "player"
	for u in battle.units_on_board(side):
		if not u.is_hq and u.hp > 0:
			return u
	return null


## 某单位在**真实屏幕坐标**上的中心点。
## 不能拿 _unit_fx_pos：它返回的是特效层局部坐标（_to_fx 会减掉 fx_layer 的
## global_position），而 board_view.pick_at() 吃的是真·全局坐标，两者差一个偏移，
## 直接用手势会因为「落点偏了十几像素」而判定无效 —— 这正是本探针第一版
## 在 mondstadt/natlan 上假红的原因。
## 正确做法：直接在 board_view 的 tile 池里找这个单位，取 tile 的 global_rect 中心。
func _unit_global(root, battle, u) -> Vector2:
	var bv = root.get("_board_view")
	if bv == null:
		return Vector2.ZERO
	var tiles: Dictionary = bv.get("_tiles")
	for line in tiles.keys():
		for t in tiles[line]:
			if t.get("unit") == u and t.visible:
				return (t as Control).get_global_rect().get_center()
	return Vector2.ZERO


func _run() -> void:
	var scene: PackedScene = load("res://scenes/battle.tscn")
	_ok(scene != null, "[0] battle.tscn 能加载")
	if scene == null:
		_finish()
		return

	for nid in DECKS.keys():
		GameState.selected_deck = str(DECKS[nid])
		GameState.seed_value = 20261212
		var root: Node = scene.instantiate()
		get_root().add_child(root)
		for i in 6:
			await process_frame
		var battle = root.get("battle")
		if battle == null:
			_ok(false, "[%s] 场景里有 battle" % nid)
			root.queue_free()
			await process_frame
			continue
		battle.energy = 12
		battle.max_energy = 12
		battle.enemy_energy = 12
		_seed_targets(battle)
		root.call("_refresh")
		for i in 2:
			await process_frame

		var a: Button = root.get("_style_a_btn")
		var b: Button = root.get("_style_b_btn")

		# ---- [A]
		var has_a: bool = a != null and a.visible and a.text.strip_edges() != ""
		var has_b: bool = b != null and b.visible and b.text.strip_edges() != ""
		_ok(has_a and has_b, "[%s A] 流派按键可见且有文本（A=%s / B=%s）" % [
			nid, a.text if a != null else "<null>", b.text if b != null else "<null>"])

		# ---- [B]
		var hit_a: Control = null
		var hit_b: Control = null
		if has_a:
			hit_a = _hit_at(root, a.get_global_rect().get_center())
		if has_b:
			hit_b = _hit_at(root, b.get_global_rect().get_center())
		_ok(hit_a == a and hit_b == b, "[%s B] 按键中心点命中按键本身（A→%s B→%s）" % [
			nid, hit_a.name if hit_a != null else "<null>",
			hit_b.name if hit_b != null else "<null>"])

		# ---- [E] 先验「点空地能取消等待态」（必须在 C 之前，因为 C 会真的施放）
		root.call("_on_style_a")
		var entered: bool = str(root.get("_await_style")) != ""
		root.call("_on_blank_clicked")
		var cancelled: bool = str(root.get("_await_style")) == ""
		_ok((not entered) or cancelled, "[%s E] 等点目标时点空地可取消（进入=%s 取消后=%s）" % [
			nid, entered, cancelled])
		root.call("_refresh")

		# ---- [C] A 键端到端
		# 【必须先把「本回合已用」清掉】[E] 那一步为了测「点空地能取消」会真的点一次 A 键。
		# 对**需要目标**的流派技能（liyue/inazuma/fontaine/natlan）它停在等待态、被取消，无害；
		# 但对**无目标**的流派技能（mondstadt 召唤 / sumeru 调取 / snezhanya 全体加攻），
		# 那一下是**立刻结算**的 —— 于是轮到 [C] 时 `ready` 已是 false，用例直接被跳过，
		# settled 保持 false 被判 FAIL。这三条假红就是这么来的（产品路径本身是好的：
		# 无目标技能点一下就发，正是期望行为）。
		# 所以这里显式把本回合的 used 记录抹掉，让 [C] 从「还没用过」的状态开始。
		var used_arr: Array = battle.active_used.get("player", [])
		used_arr.erase(str((battle.snapshot().get("nation", {}) as Dictionary)
			.get("player", {}).get("style_a", {}).get("id", "")))
		root.call("_refresh")
		await process_frame
		var pack: Dictionary = (battle.snapshot().get("nation", {}) as Dictionary).get("player", {})
		var ska: Dictionary = pack.get("style_a", {})
		var aid := str(ska.get("id", ""))
		var settled := false
		if bool(ska.get("ready", false)):
			root.call("_on_style_a")
			if str(root.get("_await_style")) != "":
				var tg = _pick_target(battle, str(ska.get("scope", "")))
				if tg != null:
					root.call("_on_unit_clicked", tg)
			var used: Array = (battle.snapshot().get("active_used", {}) as Dictionary).get("player", [])
			settled = used.has(aid)
		_ok(settled, "[%s C] A 键端到端结算成功（%s）" % [nid, aid])

		# ---- [D] 总部招牌技能：右键点按（无目标）或右键拖到目标（有目标）
		root.call("_refresh")
		await process_frame
		var hq = null
		for u in battle.units_on_board("player"):
			if u.is_hq:
				hq = u
		var hq_cast := false
		if hq != null:
			var sk: Dictionary = root.call("_hq_skill_of", hq)
			# 总部招牌是**被动**的国家（璃月 ramp / 纳塔 turn_start）没有主动技能：
			# 这种情况 _hq_skill_of 返回空是正确答案，不算失败 —— 但必须真的「没有」，
			# 不能是「把流派 A 技能错当成总部技能」那种假有。
			if sk.is_empty():
				var abilities: Array = (battle.snapshot().get("player_hq_abilities", []) as Array)
				var has_active_hq := false
				for aid2 in abilities:
					if str(aid2).begins_with("hq_"):
						var e2 = battle.effect_engine.get_effect(str(aid2))
						if str(e2.get("trigger", "")) == "active":
							has_active_hq = true
				hq_cast = not has_active_hq
			if not sk.is_empty():
				var eid := str(sk.get("id", ""))
				var scope := str(sk.get("scope", ""))
				# 清掉 C 可能留下的 used 记录干扰：直接换成「本回合还没用」的状态
				var au: Array = (battle.active_used.get("player", []) as Array).duplicate()
				au.erase(eid)
				battle.active_used["player"] = au
				var hq_pos: Vector2 = _unit_global(root, battle, hq)
				root.call("_on_drag_started", hq, hq_pos, MOUSE_BUTTON_RIGHT)
				if scope in ["enemy_unit", "friendly_unit", "ally_unit"]:
					var tg2 = _pick_target(battle, scope)
					if tg2 != null:
						var tp: Vector2 = _unit_global(root, battle, tg2)
						root.call("_on_drag_moved", tp, MOUSE_BUTTON_RIGHT)
						root.call("_on_drag_released", tp, MOUSE_BUTTON_RIGHT)
				else:
					# 无目标技能：右键原地松手
					root.call("_on_drag_released", hq_pos, MOUSE_BUTTON_RIGHT)
				var used2: Array = (battle.snapshot().get("active_used", {}) as Dictionary).get("player", [])
				hq_cast = used2.has(eid)
		_ok(hq_cast, "[%s D] 总部招牌技能经右键手势结算成功" % nid)

		root.queue_free()
		await process_frame
	_finish()


func _finish() -> void:
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [_checks, _fails, EXPECTED_CHECKS])
	await _teardown()
	quit(1 if _fails > 0 else 0)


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
	# 顺序很关键：**先**把场景拆掉（拆的过程中 battle 可能还会 play 音效，
	# 比如回合结算里的死亡音），**再**停音频。反过来做的话，最后一声会在
	# `_stop_audio()` 之后才开播，照样把 playback 留到退出检查。
	for c in root.get_children():
		if c is AudioBus:
			continue
		c.queue_free()
	await process_frame
	await process_frame
	_stop_audio()
	# 停播之后还要空转：AudioStreamPlaybackWAV 由音频服务器在下次混音时才释放。
	for i in 8:
		await process_frame
	for id in Node.get_orphan_node_ids():
		var n = instance_from_id(id)
		if n is Node and not (n as Node).is_inside_tree():
			n.free()
	await process_frame
	await process_frame


## 【P2-7】退出前把音效总线停掉。
## 本脚本会走真实战斗回调，`AudioBus` 的静态单例 `_inst` 是**懒加载**的：
## 第一次 play 时它把自己 add_child 到 root 下，此后 `_cache` 里一直握着
## `AudioStreamWAV`。如果退出时还有 playback 在播，引擎会报
##   `Leaked instance: AudioStreamWAV ... Reference count: 1` /
##   `Leaked instance: AudioStreamPlaybackWAV ...` +
##   `ERROR: 1 resources still in use at exit`（`res://assets/audio/death.wav`）
## —— 那是「收尾没停音频」的噪声，不是音频系统本身漏。
## 这里只做门禁脚本该做的收尾：停所有播放器、把流引用清空。
## 不改 `src/audio/audio_bus.gd`（本轮范围只到 tools/）。
func _stop_audio() -> void:
	var ab = AudioBus._inst
	if ab == null or not is_instance_valid(ab):
		for c in root.get_children():
			if c is AudioBus:
				ab = c
				break
	if ab == null or not is_instance_valid(ab):
		return
	for n in ab.get_children():
		if n is AudioStreamPlayer:
			var p := n as AudioStreamPlayer
			p.stop()
			p.stream = null
	(ab.get("_cache") as Dictionary).clear()
