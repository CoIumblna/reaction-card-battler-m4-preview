extends SceneTree
## 临时摆场脚本：三条阵线全部摆满，用于截图给 vision 复核
## 「单位一多会不会叠在一起 / 卡面有没有和底带对齐」。
##
## 用法（必须非 headless）：
##   godot --path . --script res://tools/overlap_shot.gd -- --out logs/ovl_many.png
##   （加 --hint 会额外挂上「拖拽让位提示」，用来复现拖部署时的画面）
##
## 【P2-5】除了整屏 `--out`，本脚本**自己**再存一张裁好的 `logs/ovl_crop.png`。
## 以前这张 crop 是人工用图片工具裁的，仓库里没有生成器 —— 复核报告引用了它，
## 别人却复现不出同一张图（P2-5）。裁剪矩形在这里定义，规则如下（全部从
## board_view 的**真实几何**读，不写死像素坐标，改布局也不会裁歪）：
##
##   横向 = 三条阵线上**最外侧两张可见卡**的外边缘再各留 PAD 像素。
##          「可见卡」= `_tiles` 里有单位的格子 + `_hq_tiles` 里的总部卡
##          （总部卡不在 `_tiles` 里，是单独一张，漏掉它就会在总部比前线更靠外时裁掉卡角）。
##          卡角是圆角描边，贴着外边缘裁会把描边/角标切掉半个像素，所以留 PAD=12。
##   纵向 = 三条底带上沿到最下面那条底带下沿（= 3*SLOT_H + 2*GAP 那 480px），
##          再各留 PAD。阵线底带本身是判据（「卡面下沿有没有出底带」），
##          裁掉底带边缘就没法看这回事，所以必须整条带上沿/下沿都在框内。
##   夹紧   = 最后与视口求交（Rect2i 不能越界，否则 get_region 返回空图）。
##
## 摆场用的是 5/4/4 张（见 _process 的 place 调用），所以这条矩形实际上就等于
## 「棋盘区 + 最外侧卡边」，正好是复核报告里那张 crop 想看的东西。

## 裁剪外扩量：卡是圆角 + 有描边角标，贴边裁会切掉角；12px 足够放下描边厚度。
const CROP_PAD := 12
## 默认裁剪输出路径（可用 --crop-out 覆盖）。
const DEFAULT_CROP_OUT := "logs/ovl_crop.png"

var _scene: Node = null
var _out := "logs/ovl_many.png"
var _crop_out := DEFAULT_CROP_OUT
var _with_hint := false
var _t := 0
var _frames_after := 0
## 【P2-7】收尾只做一次（_process 每帧都会被调到）。
var _finishing := false


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		match args[i]:
			"--out":
				i += 1
				if i < args.size():
					_out = args[i]
			"--crop-out":
				i += 1
				if i < args.size():
					_crop_out = args[i]
			"--hint":
				_with_hint = true
		i += 1
	_scene = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_scene)


func _process(_d: float) -> bool:
	# 【P2-7】收尾开始后 _process 还会被继续调用（quit 要等两帧才生效），
	# 此时 _scene 已经 queue_free，再碰它就是 "previously freed instance"。
	if _finishing:
		return false
	_t += 1
	if _t == 3:
		var bt = _scene.get("battle")
		if bool(bt.call("is_opening")):
			bt.call("begin_first_turn")
		bt.set("energy", 50)
		bt.set("max_energy", 50)
		var b = bt.get("board")
		# 前线是双方**共用**的一条（core: LINES 只有 3 条），容量 5。
		# 5 张里混放敌我，一眼能看出「多到这里就开始挤」。
		for i in range(5):
			var owner := "enemy" if i % 2 == 0 else "player"
			b.call("place", _mk("f%d" % i, "%s前线%d" % ["敌" if owner == "enemy" else "我", i],
				owner, _el(i)), "front", i)
		# 两条支援线各 4 个单位（0 号格被 HQ 占着）
		for i in range(4):
			b.call("place", _mk("ps%d" % i, "我后%d" % i, "player", _el(i)),
				"player_support", i + 1)
			b.call("place", _mk("es%d" % i, "敌后%d" % i, "enemy", _el(i)),
				"enemy_support", i + 1)
		_scene.call("_refresh")
		return false

	if _t == 24:
		if _with_hint:
			var bv = _scene.get("_board_view")
			bv.call("set_deploy_hint", _hint(bv))
			_scene.call("_refresh")
		return false

	if _t >= 40:
		var img := root.get_texture().get_image()
		if img == null:
			printerr("[SHOT] 取不到画面（是不是加了 --headless？）")
			quit(1)
			return true
		img.save_png(_out)
		print("[SHOT] 已保存 ", _out, " ", img.get_size())
		# 顺带把每张牌的真实矩形打出来，方便和图上对照
		var bv2 = _scene.get("_board_view")
		for ln in ["enemy_support", "front", "player_support"]:
			var xs: Array = []
			for t in (bv2.get("_tiles").get(ln, []) as Array):
				if t.visible and t.get("unit") is Unit:
					xs.append("%.0f" % t.global_position.x)
			print("  [", ln, "] x=", xs)
		# 【P2-5】额外存一张「紧贴三条阵线 + 最外侧卡边」的 crop。
		var rc: Rect2i = crop_rect(bv2, img.get_size())
		var sub := img.get_region(rc)
		if sub == null or sub.is_empty():
			printerr("[SHOT] 裁剪失败：矩形 ", rc, " 超出画面 ", img.get_size())
			quit(1)
			return true
		sub.save_png(_crop_out)
		print("[SHOT] 已保存 ", _crop_out, " ", sub.get_size(), " rect=", rc)
		# 【P2-7】同款收尾：quit 前把根场景和孤儿节点都释放掉，
		# 否则退出时会打一串 `were leaked at exit` 噪声（本脚本原本也有）。
		if not _finishing:
			_finishing = true
			_finish_shot(0)
		return false
	return false


## 收尾 + 退出（异步：要等帧让 queue_free 真落地，_process 里不能直接 await）。
func _finish_shot(code: int) -> void:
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
	quit(code)


## 【P2-5】算裁剪矩形：见文件头注释。
## 入参用 board_view 的**真实**几何（底带 global_rect + tile global_rect），
## 不用棋盘常量硬算 —— 布局一改常量就过期，截图就会裁偏。
func crop_rect(bv, full: Vector2i) -> Rect2i:
	var bv_ctl := bv as Control
	# 纵向：三条底带上沿的最小 y → 最下沿的最大 y（HQ 那条也算，它是阵线的一部分）
	var top := INF
	var bottom := -INF
	for ln in ["enemy_support", "front", "player_support"]:
		var band: Control = (bv_ctl.get("_bands") as Dictionary).get(ln, null)
		if band == null:
			continue
		var gr: Rect2 = band.get_global_rect()
		top = minf(top, gr.position.y)
		bottom = maxf(bottom, gr.position.y + gr.size.y)
	# 横向：三条阵线上所有可见卡（含总部）的最外边缘
	var left := INF
	var right := -INF
	for ln in ["enemy_support", "front", "player_support"]:
		for t in (bv_ctl.get("_tiles").get(ln, []) as Array):
			if not t.visible:
				continue
			var tr: Rect2 = (t as Control).get_global_rect()
			left = minf(left, tr.position.x)
			right = maxf(right, tr.position.x + tr.size.x)
	# 总部卡不在 `_tiles` 里，单独存在 `_hq_tiles`（line -> Control 或 null）。
	# 0 号格就是 HQ 的位置，漏掉它会在总部比前线更靠外时把卡裁掉。
	var hq: Dictionary = bv_ctl.get("_hq_tiles")
	if hq != null:
		for ln in ["enemy_support", "front", "player_support"]:
			var ht = hq.get(ln, null)
			if ht == null or not (ht is Control) or not (ht as Control).visible:
				continue
			var hr: Rect2 = (ht as Control).get_global_rect()
			left = minf(left, hr.position.x)
			right = maxf(right, hr.position.x + hr.size.x)
	if top == INF or left == INF:
		# 一条线都没摆出来：退化成整屏，至少别产出空图
		printerr("[SHOT] 读不到阵线几何，crop 退回整屏")
		return Rect2i(Vector2i.ZERO, full)
	# 外扩 PAD，再与视口求交（Rect2i 越界会让 get_region 返回空）
	var x0: int = int(floor(left)) - CROP_PAD
	var y0: int = int(floor(top)) - CROP_PAD
	var x1: int = int(ceil(right)) + CROP_PAD
	var y1: int = int(ceil(bottom)) + CROP_PAD
	x0 = clampi(x0, 0, full.x)
	y0 = clampi(y0, 0, full.y)
	x1 = clampi(x1, 0, full.x)
	y1 = clampi(y1, 0, full.y)
	return Rect2i(Vector2i(x0, y0), Vector2i(maxi(1, x1 - x0), maxi(1, y1 - y0)))


## 拖部署时的让位提示：插入点右侧 +10、左侧 -10（与 battle_screen._update_deploy_hint 同款）。
func _hint(bv) -> Dictionary:
	var shifts := {}
	var lst: Array = bv.get("_order").get("front", [])
	for i in range(lst.size()):
		shifts[lst[i]] = (1.0 if i >= 2 else -1.0) * 10.0
	return {"line": "front", "index": 2, "shifts": shifts}


func _el(i: int) -> String:
	return ["fire", "water", "ice", "wind", "lightning"][i % 5]


func _mk(id: String, nm: String, owner: String, el: String) -> Unit:
	return Unit.from_dict({
		"id": id, "name": nm, "hp": 10, "attack": 3,
		"owner": owner, "unit_class": "infantry", "element": el,
	})
