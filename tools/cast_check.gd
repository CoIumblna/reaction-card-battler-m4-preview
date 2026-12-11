extends SceneTree
## 指令卡展示窗自检：打出指令卡后左侧应出现卡面与效果文字。

var checks: int = 0
var fails: int = 0
const EXPECTED_CHECKS := 10
var _scene = null

func _initialize() -> void:
	print("========== 指令展示窗自检 ==========")
	_scene = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_scene)
	await process_frame
	await process_frame

	var bt = _scene.get("battle")
	_ok(bt != null, "[1] battle 就绪")
	if bt == null:
		_finish()
		return
	if bool(bt.call("is_opening")):
		bt.call("begin_first_turn")
	bt.set("energy", 30)
	bt.set("max_energy", 30)
	# 手牌里不一定有指令卡（牌组随机），所以这里自己构造一张真实指令卡，
	# 避免测试依赖抽牌运气。
	var cards: Array = DataLoader.load_cards()
	var card: Card = null
	for c in cards:
		if str(c.type) == "order" and str(c.effect) != "":
			card = c
			break
	_ok(card != null, "[2] 数据里有带特效的指令卡")
	if card == null:
		_finish()
		return

	# 指令卡如果需要目标，先随便找个敌人；没有就走无目标路径
	var panel = _scene.get("_cast_panel")
	_ok(panel != null, "[3] 展示窗节点存在")
	_ok(not bool(panel.visible), "[3] 开局时展示窗是收起的")

	# 直接调界面自己的展示函数（真实路径里由 _check_cast 触发）
	_scene.call("_show_cast", card)
	await process_frame
	_ok(bool(panel.visible), "[4] 展示后可见")
	# 【别用 get_child(0)】展示窗的第一层子节点是背景 Panel，
	# 标题是 _cast_title。按成员取，别按子节点顺序猜。
	var title = _scene.get("_cast_title")
	var shown := ""
	if title is Label:
		shown = str((title as Label).text)
	_ok(shown == str(card.display_name), "[5] 标题是卡名（%s）" % shown)

	# [5b] 说明文字必须落在窗口范围内 —— 之前窗高只给 262，
	# 文字溢到棋盘上去了（用户截图报的「字压到棋盘」）。
	var txt = _scene.get("_cast_text")
	var fits := false
	if txt is Control:
		var t := txt as Control
		var bottom: float = t.position.y + t.size.y
		fits = bottom <= float(panel.size.y) + 0.5 and t.position.y >= 0.0
	_ok(fits, "[5b] 说明文字在展示窗内（不溢出到棋盘）")

	# [6b] 展示窗不得与右栏其它控件几何重叠（P2-1 回归）。
	# 原 bug：展示窗 262..542 把 y340 的提示行和 y526 的制式装备行整个包在里面，
	# 打出指令时说明文字直接压在提示行上。这条断言把「重叠」变成红。
	var cast_r := Rect2(float(panel.position.x), float(panel.position.y),
		float(panel.size.x), float(panel.size.y))
	var others := {
		"_log_panel": _scene.get("_log_panel"),
		"_hint": _scene.get("_hint"),
		"_counter_label": _scene.get("_counter_label"),
		"_field_player": _scene.get("_field_player"),
	}
	var clash: Array = []
	for key in others.keys():
		var n = others[key]
		if n == null or not (n is Control):
			continue
		var c := n as Control
		# 只算显示中的控件：制式装备平时隐藏，隐藏时不算重叠。
		if not c.visible or c.size.y <= 0.0:
			continue
		var r := Rect2(c.position, c.size)
		if cast_r.intersects(r):
			clash.append("%s%s" % [key, str(cast_r.intersection(r))])
	_ok(clash.is_empty(), "[6b] 展示窗不与右栏其它控件重叠（%s）" % ("、".join(clash) if not clash.is_empty() else "无"))
	# [6c] 展示窗整体必须落在手牌区上方（y<548），否则会盖住手牌。
	_ok(cast_r.position.y + cast_r.size.y <= 548.0,
		"[6c] 展示窗下沿在手牌区之上（%.0f <= 548）" % (cast_r.position.y + cast_r.size.y))

	# [6] 走真实路径：把这张指令卡塞进敌方弃牌堆，refresh 应当自动把它竖起来
	panel.visible = false
	_scene.call("_refresh")
	var bt2 = _scene.get("battle")
	var ed: Array = bt2.enemy_discard
	ed.append(card)
	_scene.call("_refresh")
	await process_frame
	_ok(bool(panel.visible), "[6] 敌方打出指令时也自动展示（弃牌堆增量触发）")
	_finish()


func _finish() -> void:
	print("---------------------------------------")
	print("共 %d 项检查，失败 %d 项" % [checks, fails])
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, EXPECTED_CHECKS])
	if checks != EXPECTED_CHECKS:
		fails += 1
	print("PASS" if fails == 0 else "FAIL")
	quit(0 if fails == 0 else 1)


func _ok(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  [ok]   %s" % msg)
	else:
		fails += 1
		printerr("  [FAIL] %s" % msg)
