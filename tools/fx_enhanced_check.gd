extends SceneTree
## 增强特效自检：实例化演出层，逐个调用新增特效，确认不崩、且 Tween 播完后节点归零。
## 运行：godot --headless --path . --script res://tools/fx_enhanced_check.gd
##
## 【为什么能测】只检查「节点数量 / 接口存在 / 返回值类型」，不读像素；
## 主循环由 `await process_frame` 推进，Tween 真正跑起来，播完 queue_free 生效。
## 每个特效之间留 2 秒（120 帧 @60fps），远大于任何特效的最长存活时间。

const LAYER_SCRIPT := "res://src/ui/fx_layer.gd"
const FX_SCRIPT := "res://src/ui/fx.gd"
const FRAMES_PER_EFFECT := 120     # 2 秒 @ 60fps

var checks: int = 0
var failures: int = 0
var _lay: Control = null

# 七国 id，和 nations.json / battle_screen.gd 一致
const NATIONS := ["mondstadt", "liyue", "inazuma", "sumeru", "fontaine", "natlan", "snezhnaya"]


func _initialize() -> void:
	print("========== 增强特效自检 ==========")
	var scr = load(LAYER_SCRIPT)
	if scr == null:
		_bail("加载不到 %s" % LAYER_SCRIPT)
		_finish()
		return
	_lay = scr.new()
	if _lay == null:
		_bail("fx_layer.new() 失败")
		_finish()
		return
	root.add_child(_lay)
	await process_frame

	_ok(_lay.mouse_filter == Control.MOUSE_FILTER_IGNORE, "[1] 演出层不吃鼠标")
	_ok(_lay.has_method("deploy_nation"), "[2] fx_layer 有 deploy_nation()")

	var from := Vector2(640, 700)
	var to := Vector2(500, 350)
	var c := Color(0.8, 0.7, 0.4)

	# ---- 七国部署特效：每个都验「有节点生成」+「2 秒后归零」
	for nid in NATIONS:
		var before: int = _live_children()
		_lay.call("deploy_nation", from, to, nid, c)
		var spawned: int = _live_children()
		_ok(spawned > before, "[3] deploy_nation(%s) 生成了动画节点（%d → %d）" % [nid, before, spawned])
		var settled: int = await _settle()
		_ok(settled == 0, "[4] deploy_nation(%s) 2 秒后节点归零（剩 %d）" % [nid, settled])

	# ---- 未知国家：走通用落点，不崩
	_lay.call("deploy_nation", from, to, "unknown", c)
	_ok(_live_children() > 0, "[5] 未知国家 id 走通用落点且不崩")
	var u: int = await _settle()
	_ok(u == 0, "[6] 未知国家特效 2 秒后节点归零")

	# ---- 其它表现力增强特效
	var extras := ["special_damage", "combo", "hq_hit", "card_draw"]
	for m in extras:
		if not _lay.has_method(m):
			_ok(false, "[7] fx_layer 缺少 %s()" % m)
			continue
		_ok(true, "[7] fx_layer 有 %s()" % m)
		var before: int = _live_children()
		if m == "card_draw":
			_lay.call(m, from, to, c)
		elif m == "combo":
			_lay.call(m, to, 4)
		elif m == "special_damage":
			_lay.call(m, to, 9, c)
		else:
			_lay.call(m, to, c)
		_ok(_live_children() > before, "[8] %s() 生成了动画节点" % m)
		var settled: int = await _settle()
		_ok(settled == 0, "[9] %s() 2 秒后节点归零（剩 %d）" % [m, settled])

	# ---- 开关：关掉后新增特效一个节点都不许留
	_lay.call("set_enabled", true)
	_lay.call("set_enabled", false)
	await process_frame
	_lay.call("deploy_nation", from, to, "liyue", c)
	_lay.call("special_damage", to, 5)
	_lay.call("combo", to, 3)
	_lay.call("hq_hit", to)
	_lay.call("card_draw", from, to, c)
	_ok(_live_children() == 0, "[10] 关动画后所有新增特效都不生成节点")

	# ---- fx.gd 入口：同步返回 bool，关掉时返回 false，不破坏既有契约
	var fxscr = load(FX_SCRIPT)
	if fxscr != null:
		var fx = fxscr.new()
		fx.call("set_enabled", false)
		var rn = fx.call("play_deploy_nation", _lay, from, to, "mondstadt", c)
		_ok(typeof(rn) == TYPE_BOOL and not bool(rn),
			"[11] fx.play_deploy_nation() 关动画时同步返回 false")
		for m in ["play_special_damage", "play_combo", "play_hq_hit", "play_card_draw"]:
			var r = fx.call(m, _lay, from, to, 3)
			_ok(typeof(r) == TYPE_BOOL and not bool(r),
				"[11] fx.%s() 关动画时同步返回 false" % m)
		fx.call("set_enabled", true)
		var r2 = fx.call("play_deploy_nation", _lay, from, to, "mondstadt", c)
		_ok(typeof(r2) == TYPE_BOOL and bool(r2) and fx.call("last_kind") == "deploy_nation",
			"[12] fx.play_deploy_nation() 开动画时同步返回 true 并记录 last_kind")
	else:
		_ok(false, "[11] 加载不到 %s" % FX_SCRIPT)

	_finish()


## 等最多 ~3 秒，期间主循环推进 Tween；一旦节点归零立即返回。
## headless 下 process_frame 的 delta 不固定，固定帧数不等于固定秒数，
## 所以用「轮询到零 + 上限兜底」而不是数帧。
func _settle() -> int:
	var max_frames: int = FRAMES_PER_EFFECT * 2
	for i in range(max_frames):
		await process_frame
		if _live_children() == 0:
			return 0
	# 再等几帧让 queue_free 落定
	for i in range(4):
		await process_frame
	return _live_children()


func _live_children() -> int:
	if _lay == null:
		return 0
	var n: int = 0
	for child in _lay.get_children():
		if is_instance_valid(child) and not child.is_queued_for_deletion():
			n += 1
	return n


func _ok(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  [ok]   " + msg)
	else:
		failures += 1
		printerr("  [FAIL] " + msg)


func _bail(reason: String) -> void:
	printerr("  [FAIL] " + reason)
	failures += 1
	checks += 1


func _finish() -> void:
	print("---------------------------------------")
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, failures, EXPECTED_CHECKS])
	if failures == 0:
		print("PASS")
		quit(0)
	else:
		print("FAIL")
		quit(1)


## 1(mouse) + 1(has deploy) + 7×2( nations) + 2(unknown) + 4×3(extras)
## + 1(switch) + 5(fx disabled) + 1(fx enabled) = 37
const EXPECTED_CHECKS := 37
