extends SceneTree
## 演出层节点泄漏自检（headless）。
##
## 用法：
##   godot --path . --headless --script res://tools/fx_leak_check.gd
## 末行固定输出 `CHECKS=n FAILS=m EXPECTED=k`，FAILS=0 才算过。
##
## 【这条为什么必须有】fx_layer 的每个演出都是「造十几到几十个节点 → 挂 Tween →
## 播完 queue_free」。漏一个 queue_free 不会报错、不会崩、截图也未必看得出，
## 只是场上的节点随时间单调增长 —— 用户报的「粒子特效显示完忘记删除，一直滞留在场上」
## 就是这一类静默失效。它只能靠「跑一遍全部演出、等动画结束、数残留节点」钉住。
##
## 【为什么两条断言都要】只看「结束后剩 0 个」是不够的：
## 万一某个函数被改成什么都不画，残留自然也是 0，测试会假装通过。
## 所以每个演出都同时断言两件事：
##   ① peak > base —— 它真的把节点摆上场了（演出没被「优化」成空转）；
##   ② settled == 0 —— 演出结束后全部收干净（这才是用户报的 bug 的判据）。
##
## 【为什么按真实毫秒等，而不是只数帧】headless 下主循环跑得远快于 60fps，
## 只数 180 帧可能只过了几十毫秒，长动画（横幅 1.15s、临时舞台 2.2s 回收）还没跑完，
## 残留是「还没到释放时间」而不是「泄漏」。所以：帧数下限 + 真实毫秒下限 + 
## 连续若干帧归零，三个条件同时满足才算「settle 完成」。
##
## 【为什么不能放宽断言】泄漏是真的（本脚本首次运行就抓到 5 处），
## 修的是 fx_layer.gd。断言一旦放宽成「剩余 < N」，这个 bug 就再也不会被发现。

## settle 的判据/上限（毫秒）
const SETTLE_MIN_MS := 700     # 短演出（命中环 0.60s / 飘字 0.98s）也早跑完了
const SETTLE_CAP_MS := 3600     # 超时上限：最长链路是 order_fx 的临时舞台 2.2s 回收
const MIN_FRAMES := 120         # 帧数下限（headless 下这条通常先满足）
const ZERO_FRAMES := 10         # 必须连续这么多帧都是 0，躲开「分阶段回调之间的空档」

## 检查项总数（固定常量：本文件变长变短都要同步改它）
## 1 基线 + 57 演出×2 + 连打×2 + 预览×2 + 强制清场×2 + 清场后再演×2 + 收尾×1 = 124
const EXPECTED_CHECKS := 124

const C := Vector2(640, 400)
const R := Rect2(Vector2(500, 320), Vector2(240, 172))
const GOLD := Color(0.85, 0.78, 0.42)

var checks: int = 0
var fails: int = 0
var lay: Control = null


func _initialize() -> void:
	print("========== 演出层节点泄漏自检 ==========")

	# SceneTree._initialize 阶段 root 自己还没进树；先等两帧再挂层，
	# 否则 _ready 里的 _fit_size()/size_changed 连接会在「不在树里」的对象上跑。
	await process_frame
	await process_frame

	lay = load("res://src/ui/fx_layer.gd").new()
	root.add_child(lay)
	await process_frame

	# [1] 基线：新层上不该有任何节点
	_ok(_count(lay) == 0, "[1] 新演出层基线为 0 节点（实际 %d）" % _count(lay))

	# ---- 逐个对外演出函数：单独放一次 → 必须收干净
	#
	# 【为什么 style / signature / nation / element / 指令卡型要展开穷举】
	# 这些函数内部按参数走不同的形状分支，**每条分支是各自独立的节点图**：
	# 曾经 blizzard 的白芯漏了、blunt 的白盘漏了、magic 的符文点漏了 —— 三条都在
	# 「只调一次默认参数」的测法下看不见（默认参数走的是别的分支）。
	# 泄漏检查只测一条分支 = 只保护了那一条分支，所以这里把每个枚举值都摆一次。
	var cases := [
		["damage", [C, 3, Color(1.0, 0.42, 0.34)]],
		["heal", [C, 4]],
		["shield", [C, 5]],
		["shield_break", [C, 5]],
		["attack", [C, C + Vector2(200, 0), Color(0.9, 0.5, 0.3)]],
		["attack_signature", [C, Vector2(1, 0), "g039", Color(0.9, 0.5, 0.3)]],
		["element_burst", [C, "fire", 10]],
		["deploy_nation", [C, C + Vector2(160, 0), "liyue", GOLD]],
		["death", [C]],
		["combo", [C, 5]],
		["hq_hit", [C]],
		["card_draw", [C, C + Vector2(0, 120), GOLD]],
		["card_fly", [C, C + Vector2(120, 0), GOLD]],
		["card_drop", [C, GOLD]],
		["move_trail", [C, C + Vector2(160, 0)]],
		["reaction", [C, "BURN", Color(1.0, 0.6, 0.2)]],
		["attach", [C, Color(0.6, 0.9, 1.0)]],
		["skill", [C, Color(0.6, 0.9, 1.0)]],
		["special_damage", [C, 9, Color(1.0, 0.28, 0.20)]],
		["stat_change", [C, 2]],
		["banner", ["TURN", GOLD]],
	]
	# 攻击风格全枚举（含 magic 的符文点、blunt 的白芯两条历史泄漏分支）
	for st in ["slash", "thrust", "blunt", "arrow", "magic", "claw", "fist"]:
		cases.append(["attack_style/" + st,
			[C, C + Vector2(200, 0), st, Color(0.9, 0.5, 0.3), ""]])
	# 角色彩蛋全枚举
	for cid in ["g027", "g039", "a051", "a011"]:
		cases.append(["attack_signature/" + cid,
			[C, Vector2(1, 0), cid, Color(0.9, 0.5, 0.3)]])
	# 七国部署全枚举
	for nid in ["mondstadt", "liyue", "inazuma", "sumeru", "fontaine", "natlan", "snezhnaya"]:
		cases.append(["deploy_nation/" + nid, [C, C + Vector2(160, 0), nid, GOLD]])
	# 七种元素全枚举
	for el in ["fire", "ice", "lightning", "water", "wind", "geo", "dendro"]:
		cases.append(["element_burst/" + el, [C, el, 10]])
	# 六种招牌卡型（blizzard 的白芯就是在这里漏的）+ 未知卡型的兜底
	for kd in ["carpet_bomb", "meteor", "storm", "tide", "quake", "blizzard", "unknown_kind"]:
		cases.append(["order_fx/" + kd, [R, kd, GOLD]])
	# 国家底形 × 卡型叠加（两段式）：两国足够覆盖「底形 + 叠加层」的组合路径
	for nid in ["liyue", "snezhnaya"]:
		for kd in ["carpet_bomb", "blizzard"]:
			cases.append(["order_fx/%s:%s" % [nid, kd], [R, nid + ":" + kd, GOLD]])
	var idx := 2
	for case in cases:
		var fname: String = str(case[0])
		# 【每个用例前强制回到干净基线】上一条用例如果漏了节点，不清掉的话
		# 后面每一条都会带着它一起数，一个泄漏会刷出十几条 FAIL，掩盖真正的责任人。
		# 注意：这只是**在用例之间**复位场地，不会放宽任何一条断言（断言仍是 == 0）。
		lay.call("clear_all_fx")
		await process_frame
		var base := _count(lay)
		lay.callv(_fn_of(fname), case[1])
		var peak := _count(lay)
		var settled := await _settle()
		_ok(peak > base, "[%d] %s 真的摆上了节点（峰值 %d，基线 %d）" % [idx, fname, peak, base])
		idx += 1
		_ok(settled == 0, "[%d] %s 播完后节点全部释放（残留 %d，应为 0）" % [idx, fname, settled])
		idx += 1

	# ---- 连打：同一帧放一批，确认互不干扰、事后仍然归零
	lay.call("clear_all_fx")
	await process_frame
	var bulk_base := _count(lay)
	for i in range(10):
		lay.call("damage", C, 3)
		lay.call("attack_style", C, C + Vector2(120, 0), "slash", Color(0.9, 0.5, 0.3), "")
	var bulk_peak := _count(lay)
	var bulk_settled := await _settle()
	_ok(bulk_peak > bulk_base, "[%d] 连续 20 次演出真的摆上了节点（峰值 %d）" % [idx, bulk_peak])
	idx += 1
	_ok(bulk_settled == 0, "[%d] 连续 20 次演出后节点全部释放（残留 %d）" % [idx, bulk_settled])
	idx += 1

	# ---- 伤害预览：它是「常驻直到主动清」的设计，单独测
	# （不能并进上面的 0 基线：预览徽标要一直被看着，清场时机由调用方决定）
	lay.call("clear_all_fx")
	await process_frame
	lay.call("damage_preview", C, 5, true, false)
	await process_frame
	var prev_n := _count(lay)
	_ok(prev_n > 0, "[%d] 致命伤害预览（含骷髅三件套）画出了节点（%d）" % [idx, prev_n])
	idx += 1
	lay.call("clear_damage_previews")
	await process_frame
	await process_frame
	_ok(_count(lay) == 0, "[%d] clear_damage_previews() 后预览节点全清（剩 %d）" % [idx, _count(lay)])
	idx += 1

	# ---- 强制清场：演出还在飞的时候调 clear_all_fx()，必须当帧归零
	lay.call("banner", "TURN", GOLD)
	lay.call("order_fx", R, "mondstadt:meteor", GOLD)
	await process_frame
	var mid := _count(lay)
	_ok(mid > 0, "[%d] 强制清场前场上有节点（%d）" % [idx, mid])
	idx += 1
	lay.call("clear_all_fx")
	var after_clear := _count(lay)
	_ok(after_clear == 0, "[%d] clear_all_fx() 后立刻为 0（剩 %d）" % [idx, after_clear])
	idx += 1

	# 清场后再放一次，确认舞台引用没有留下悬挂指针（否则会报 previously freed）
	lay.call("order_fx", R, "liyue:quake", GOLD)
	var replay := _count(lay)
	var replay_settled := await _settle()
	_ok(replay > 0, "[%d] 清场后仍能正常演出（%d 个节点）" % [idx, replay])
	idx += 1
	_ok(replay_settled == 0, "[%d] 清场后再演出仍然收干净（残留 %d）" % [idx, replay_settled])
	idx += 1

	# ---- 收尾：全场结束，层里必须是空的
	_ok(_count(lay) == 0, "[%d] 全部演出结束后场上留存节点为 0（实际 %d）" % [idx, _count(lay)])
	idx += 1

	# 检查项数和 EXPECTED 必须对得上，否则 EXPECTED 就是个假常量
	if checks != EXPECTED_CHECKS:
		printerr("  [FAIL] 检查项数 %d 与 EXPECTED_CHECKS=%d 不一致" % [checks, EXPECTED_CHECKS])
		fails += 1

	print("---------------------------------------")
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, EXPECTED_CHECKS])
	if fails == 0:
		print("PASS")
	else:
		print("FAIL")
	await _teardown()
	quit(1 if fails > 0 else 0)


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


## 用例名形如 "order_fx/blizzard" / "attack_style/magic" / "deploy_nation/liyue"：
## 斜杠前才是真正要调用的函数名，斜杠后只是给出「哪条分支」的可读标签。
func _fn_of(label: String) -> String:
	var i := label.find("/")
	return label if i < 0 else label.substr(0, i)


## 等演出收干净：帧数下限 + 真实毫秒下限 + 连续若干帧为 0，三者同时满足。
## 返回「settle 判定时刻的残留节点数」（0 = 干净收场）。
func _settle() -> int:
	var t0 := Time.get_ticks_msec()
	var frames := 0
	var zero_run := 0
	var last := -1
	while true:
		await process_frame
		frames += 1
		var n := _count(lay)
		last = n
		if n == 0:
			zero_run += 1
		else:
			zero_run = 0
		var el := Time.get_ticks_msec() - t0
		if zero_run >= ZERO_FRAMES and el >= SETTLE_MIN_MS and frames >= MIN_FRAMES:
			return 0
		if el >= SETTLE_CAP_MS:
			return last
	return last


## 递归数节点（含子节点）：舞台/容器里的也算，否则「舞台里漏了东西」会被数漏。
func _count(n: Node) -> int:
	var t := 0
	for c in n.get_children():
		if is_instance_valid(c):
			t += 1 + _count(c)
	return t


func _ok(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  [ok]   ", msg)
	else:
		fails += 1
		printerr("  [FAIL] ", msg)
