extends SceneTree
## HUD 组件自检：行为断言 + 截图。
##
## 两件事：
##   1) 行为断言（--headless 也能跑）：手牌 >10 张出 +N、重设不残留、点槽发信号、空槽不发
##   2) 截图：logs/hud_shot.png（干净底板，给 vision 判读样式）
##           logs/hud_over_battle.png（真实战斗界面 + HUD，集成前排雷）
##
## 组件都是自包含的（不认识 Battle），所以这里只需要 new + add_child + set_xxx。
## 截图必须去掉 --headless。

var _hud: Control = null
var _fz: Control = null
var _battle: Node = null
var _layer_a: Array = []
var _t := 0
var _fails := 0
var _clicked: Array = []

## 实测的既有 UI 占用（真值，来自对着 battle.tscn 打印的节点矩形），
## 用来画参考框 + 断言 HUD 不压它们。
## 【2026-12 修正 1】BOARD_RECT 宽原写 670（右沿 950），实测 _board_view 是
## 718 宽（右沿 998）。旧值比实际窄 48px，把「旧 HUD 压在棋盘右沿上」这件事藏住了。
## 【2026-12 修正 2】敌方手牌已从右栏搬到顶栏中间，改为「从屏幕顶边探出」，
## 因此 HAND_RECT 与 TOP_BAR_RECT 相交是设计意图，见 _dump_layout() 里的 allow 表。
const BOARD_RECT := Rect2(280, 58, 718, 480)      # _board_view
## 【2026-12-12 P2-1】右栏纵向重排后实测值：战报 58..208（150 高）、提示行 234..256。
const LOG_RECT := Rect2(1012, 58, 252, 150)       # _log_panel
const HINT_RECT := Rect2(1012, 234, 252, 22)      # _hint
const HAND_BAR_RECT := Rect2(0, 548, 1280, 252)   # _hand_view
const TOP_BAR_RECT := Rect2(0, 0, 1280, 64)       # _top


func _initialize() -> void:
	# 先建真实战斗界面垫底（图 A 阶段会被盖住）
	_battle = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_battle)

	print("[HUD 组件自检]")
	_check_behavior()

	# ---------------- 图 A：干净底板 + HUD
	var bg := ColorRect.new()
	bg.color = Color(0.098, 0.094, 0.086, 1.0)
	bg.size = Vector2(1280, 800)
	root.add_child(bg)
	_layer_a.append(bg)
	_layer_a.append(_ref_rect(BOARD_RECT, Color(0.16, 0.15, 0.13, 1.0), "board %.0f,%.0f %.0fx%.0f" % [BOARD_RECT.position.x, BOARD_RECT.position.y, BOARD_RECT.size.x, BOARD_RECT.size.y]))
	_layer_a.append(_ref_rect(LOG_RECT, Color(0.19, 0.17, 0.15, 1.0), "log 1012,58 252x150"))
	_layer_a.append(_ref_rect(HAND_BAR_RECT, Color(0.13, 0.12, 0.11, 1.0), "hand 0,548 1280x252"))
	_layer_a.append(_ref_rect(TOP_BAR_RECT, Color(0.12, 0.11, 0.10, 1.0), "topbar 0,0 1280x64"))

	_hud = load("res://src/ui/hud_panels.gd").new()
	root.add_child(_hud)
	_layer_a.append(_hud)
	_fz = load("res://src/ui/field_zone.gd").new()
	_hud.call("set_field_zone", _fz)
	_load_fake(_hud, _fz)


# ================================================================ 行为断言

func _ok(cond: bool, msg: String) -> void:
	if cond:
		print("  [ok]   ", msg)
	else:
		_fails += 1
		print("  [FAIL] ", msg)


func _check_behavior() -> void:
	var hud: Control = load("res://src/ui/hud_panels.gd").new()
	root.add_child(hud)
	var fz: Control = load("res://src/ui/field_zone.gd").new()
	hud.call("set_field_zone", fz)
	fz.connect("card_clicked", func(id: String) -> void: _clicked.append(id))

	# 13 张 → 画「这条 rect 放得下的张数」+ 末尾 +N。
	# 【2026-12 修正】旧断言写死 10 / +3，是配合旧常量 MAX_BACKS=10、牌背 40 宽。
	# 现在牌背放到 64x92（KARDS 真实比例），282px 的 rect 只放得下 5 张，
	# 所以期望值改成从组件自己算（_max_backs），不再写死数字。
	hud.call("set_enemy_hand", 13)
	var want: int = int(hud.call("_max_backs"))
	var r1: Control = hud.get("_hand_root")
	var backs := 0
	var overflow := ""
	for c in r1.get_children():
		if str(c.name).begins_with("Back"):
			backs += 1
		elif str(c.name) == "Overflow":
			overflow = str(c.get("text"))
	# 【H1 修正】敌方手牌搬到顶栏中间 x404..786（382 宽，lead 实测顶栏空位 398..790）。
	# avail = 382-18 = 364，pitch = 50：1+floor((364-64)/50) = 7 张。
	# 期望值从组件自算（_max_backs），不写死 —— 以后 lead 再调 rect 宽度这个断言不会假红。
	_ok(want >= 3 and want <= 8, "rect 放得下的张数在 3..8 之间（实际 %d）" % want)
	_ok(backs == want, "13 张手牌只画 %d 张牌背（实际 %d）" % [want, backs])
	_ok(overflow == "+%d" % (13 - want), "溢出显示 +%d（实际 %s）" % [13 - want, overflow])

	# 重设 5 张：旧牌背不能残留
	hud.call("set_enemy_hand", 5)
	var r2: Control = hud.get("_hand_root")
	var backs2 := 0
	for c in r2.get_children():
		if str(c.name).begins_with("Back"):
			backs2 += 1
	_ok(backs2 == mini(5, want), "重设 5 张后只有 %d 个牌背（实际 %d）" % [mini(5, want), backs2])

	# 4 槽：3 有牌 + 1 空
	fz.call("set_fields", [
		{"id": "s001", "name": "A", "desc": "d", "turns": 3, "nation": "sumeru", "element": "none"},
		{"id": "s003", "name": "B", "desc": "d", "turns": 2, "nation": "sumeru", "element": "geo"},
		{"id": "s004", "name": "C", "desc": "d", "turns": 1, "nation": "fontaine", "element": "wind"},
	])
	var arts: Array = fz.get("_arts")
	var badges: Array = fz.get("_badges")
	var paints: Array = fz.get("_paints")
	_ok(arts.size() == 4, "四个槽位（实际 %d）" % arts.size())
	_ok((arts[0] as TextureRect).texture != null, "槽 0 有成品卡面")
	_ok((badges[0] as Control).visible and (badges[1] as Control).visible, "槽 0/1 回合数标签可见")
	_ok(bool((paints[3] as Control).get("empty")), "槽 3 是空槽（虚线）")
	_ok(not bool((paints[0] as Control).get("empty")), "槽 0 不是空槽")

	# 点有牌槽 → card_clicked(id)
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	((paints[0] as Control).get_parent() as Control).emit_signal("gui_input", ev)
	_ok(_clicked.size() == 1 and str(_clicked[0]) == "s001",
		"点槽 0 发出 card_clicked(\"s001\")（实际 %s）" % str(_clicked))
	# 点空槽 → 不发
	((paints[3] as Control).get_parent() as Control).emit_signal("gui_input", ev)
	_ok(_clicked.size() == 1, "点空槽不发信号（实际 %d 次）" % _clicked.size())

	hud.queue_free()
	print("  行为断言失败 %d 项" % _fails)


# ================================================================ 场景搭建

func _ref_rect(r: Rect2, col: Color, label_text: String) -> Node:
	var box := Control.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(box)
	var c := ColorRect.new()
	c.color = col
	c.position = r.position
	c.size = r.size
	box.add_child(c)
	var l := Label.new()
	l.text = label_text
	l.position = r.position + Vector2(8, 6)
	box.add_child(l)
	return box


func _load_fake(hud: Control, fz: Control) -> void:
	hud.call("set_enemy_hand", 8)
	hud.call("set_energy", 3, 5, 2, 4)
	fz.call("set_fields", [
		{"id": "s001", "name": "A", "desc": "", "turns": 3, "nation": "sumeru", "element": "none"},
		{"id": "s003", "name": "B", "desc": "", "turns": 2, "nation": "sumeru", "element": "geo"},
		{"id": "s004", "name": "C", "desc": "", "turns": 1, "nation": "fontaine", "element": "wind"},
	])


func _dump_layout() -> void:
	var pairs := [
		["enemy_hand", _hud.call("enemy_hand_rect")],
		["player_energy", _hud.call("player_energy_rect")],
		["enemy_energy", _hud.call("enemy_energy_rect")],
		["field_zone", Rect2(_fz.position, _fz.size)],
	]
	for pair in pairs:
		print("%-14s %s" % [pair[0], str(pair[1])])
	var bad := 0
	# 【H1】enemy_hand 与 top_bar 相交是「设计意图」，不是碰撞：
	# 敌方手牌就是从屏幕顶边往下探出的那排牌背（KARDS 的观感），
	# rect 故意用负 y，牌背顶端 30px 在屏幕外，可见 62px 正好压在顶栏中间那段空白上
	# （Lead 已把顶栏左簇收到 x26..430、右簇推到 x800..1254，430..800 是空的）。
	# 所以只豁免这一对，board / log / hint / hand_bar 仍然一律禁止压。
	var allow := {"enemy_hand|top_bar": true}
	for pair in pairs:
		var r: Rect2 = pair[1]
		for blk in [["board", BOARD_RECT], ["log", LOG_RECT], ["hint", HINT_RECT],
				["hand_bar", HAND_BAR_RECT], ["top_bar", TOP_BAR_RECT]]:
			var b: Rect2 = blk[1]
			if r.intersects(b):
				if allow.has("%s|%s" % [pair[0], blk[0]]):
					print("[ok] ", pair[0], " 允许压 ", blk[0], "（顶部探出牌背，设计意图）",
						" -> ", r.intersection(b))
					continue
				bad += 1
				print("[overlap] ", pair[0], " x ", blk[0], " -> ", r.intersection(b))
	print("[layout] overlaps = ", bad)


func _process(_d: float) -> bool:
	_t += 1
	if _t == 30:
		_dump_layout()
		if DisplayServer.get_name() != "headless":
			root.get_texture().get_image().save_png("logs/hud_shot.png")
			print("saved logs/hud_shot.png")
		# 藏掉图 A，露出真实战斗界面，再挂一份 HUD 验证真实环境
		for n in _layer_a:
			if n != null and is_instance_valid(n):
				(n as Node).queue_free()
		_layer_a.clear()
		_hud = load("res://src/ui/hud_panels.gd").new()
		_battle.add_child(_hud)
		_fz = load("res://src/ui/field_zone.gd").new()
		_hud.call("set_field_zone", _fz)
		_load_fake(_hud, _fz)
	if _t == 46:
		if DisplayServer.get_name() != "headless":
			root.get_texture().get_image().save_png("logs/hud_over_battle.png")
			print("saved logs/hud_over_battle.png")
		print("[HUD 组件自检] 失败 %d 项" % _fails)
		quit(0 if _fails == 0 else 1)
	return false
