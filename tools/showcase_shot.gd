extends SceneTree
## 出图：把战斗界面塞成一个「中局进行时」的样子再截图。
##
## 为什么需要它：直接截 battle.tscn 只能截到**开局**（0 回合、0 能量、空场、
## 敌方手牌 0 张），HUD 的牌背、指挥点大数字、元素附着、场地牌全是空的，
## vision 判读时看到的是一张空桌子，根本没法验收「KARDS 味道」。
## 这里用真实的 battle API 造一个第 7 回合的中局：
##   · 双方各 4~5 个单位（三条阵线都有）
##   · 玩家手牌 6 张、敌方手牌 4 张
##   · 能量 7/7、敌方 5/8
##   · 玩家 1 张场地牌 + 2 个单位带元素附着
## 然后等若干帧让 UI 布局/动画稳定，再存图。
##
## 用法（**必须非 headless**，headless 不产像素）：
##   $g --path . --resolution 1280x800 --script res://tools/showcase_shot.gd -- \
##        --out logs/showcase.png --frames 70
##
## 注意：这里只调 battle 的公开 API（play_card / _deploy_unit 的包装），
## 不直接写 board.units 内部结构 —— 否则 UI 的 refresh 路径和实战不一致，
## 截图会「看起来对、玩起来不对」。

var _sc: Node = null
var _out := "logs/showcase.png"
var _frames := 70
var _n := 0
var _seeded := false

const CardLib = preload("res://tools/card_lib.gd")
const CardScript = preload("res://src/core/card.gd")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		match args[i]:
			"--out":
				i += 1
				if i < args.size():
					_out = args[i]
			"--frames":
				i += 1
				if i < args.size():
					_frames = int(args[i])
		i += 1
	var ps := load("res://scenes/battle.tscn")
	if ps == null:
		printerr("[SHOWCASE] 场景加载失败")
		quit(1)
		return
	_sc = ps.instantiate()
	root.add_child(_sc)


func _process(_d: float) -> bool:
	_n += 1
	# 第 6 帧：场景 _ready + 首帧布局完成，可以造状态
	if _n == 6 and not _seeded:
		_seeded = true
		_seed()
	if _n < _frames:
		return false
	var img := root.get_texture().get_image()
	if img == null:
		printerr("[SHOWCASE] 取不到画面（是不是加了 --headless？）")
		quit(1)
		return true
	img.save_png(_out)
	print("[SHOWCASE] %s %dx%d" % [_out, img.get_width(), img.get_height()])
	quit(0)
	return true


func _pick(kind: String, owner_nation: String = "", want_element: String = "") -> Array:
	## 从卡表里挑若干张同类卡（返回字典数组，调用方自己 from_dict）。
	var out: Array = []
	var data: Dictionary = CardLib.read(CardLib.CARDS_PATH)
	for c in (data.get("cards", []) as Array):
		if str(c.get("type", "")) != kind:
			continue
		if owner_nation != "" and str(c.get("nation", "")) != owner_nation:
			continue
		if want_element != "" and str(c.get("element", "")) != want_element:
			continue
		out.append(c)
	return out


func _seed() -> void:
	var b = _sc.get("battle")
	if b == null:
		printerr("[SHOWCASE] battle 为空")
		return
	# 关掉换牌阶段，直接进第 1 回合，然后把回合号推上去
	b.opening_phase = false
	b.begin_first_turn()
	b.turn = 7
	b.energy = 7
	b.max_energy = 7
	b.enemy_energy = 5
	b.enemy_max_energy = 8
	var phq = b.call("_hq_of", "player")
	var ehq = b.call("_hq_of", "enemy")
	if phq != null:
		phq.hp = max(1, phq.max_hp - 5)
	if ehq != null:
		ehq.hp = max(1, ehq.max_hp - 2)

	# ---- 玩家：先铺 1 张场地牌
	var fields: Array = _pick("field")
	if not fields.is_empty():
		var fc = CardScript.from_dict(fields[0])
		fc.cost = 0
		b.play_card(fc, null)
	# ---- 玩家：3 个单位（含元素附着）
	var punits: Array = _pick("unit", "natlan")
	if punits.is_empty():
		punits = _pick("unit")
	var placed := 0
	for i in range(punits.size()):
		if placed >= 4:
			break
		var uc = CardScript.from_dict(punits[i])
		uc.cost = 0
		if b.play_card(uc, null, placed):
			placed += 1
	# ---- 敌方：4 个单位
	var eunits: Array = _pick("unit", "liyue")
	if eunits.is_empty():
		eunits = _pick("unit")
	var eplaced := 0
	for i in range(eunits.size()):
		if eplaced >= 4:
			break
		var ec = CardScript.from_dict(eunits[i])
		ec.cost = 0
		b.enemy_energy = 9
		if b.call("_deploy_unit", ec, "enemy", eplaced):
			eplaced += 1
	b.enemy_energy = 5

	# ---- 手牌：玩家 6 张、敌方 4 张
	var orders: Array = _pick("order")
	var hdata: Dictionary = CardLib.read(CardLib.CARDS_PATH)
	var hand_fill := 0
	for c in (hdata.get("cards", []) as Array):
		if hand_fill >= 6:
			break
		if str(c.get("type", "")) == "order":
			var oc = CardScript.from_dict(c)
			oc.cost = min(oc.cost, 3)
			b.hand.append(oc)
			hand_fill += 1
	var ehand_fill := 0
	for c in (hdata.get("cards", []) as Array):
		if ehand_fill >= 4:
			break
		if str(c.get("type", "")) == "unit" and str(c.get("nation", "")) == "liyue":
			b.enemy_hand.append(CardScript.from_dict(c))
			ehand_fill += 1

	# ---- 让 UI 重新读一遍状态
	if _sc.has_method("_refresh"):
		_sc.call("_refresh")
