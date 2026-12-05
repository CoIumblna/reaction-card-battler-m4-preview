extends SceneTree
## 出图：演示「场地」机制在界面上的样子（双方各铺 2 张场地牌后截图）。
var _sc: Node = null
var _n := 0

func _initialize() -> void:
	var ps := load("res://scenes/battle.tscn")
	_sc = ps.instantiate()
	root.add_child(_sc)

func _process(_d: float) -> bool:
	_n += 1
	if _n == 25:
		_setup_fields()
	elif _n == 60:
		var img := root.get_texture().get_image()
		img.save_png("logs/shot_field_ui.png")
		print("[SHOT] logs/shot_field_ui.png %dx%d" % [img.get_width(), img.get_height()])
		quit(0)
		return true
	return false

func _setup_fields() -> void:
	var b = _sc.get("battle")
	var CardLib = load("res://tools/card_lib.gd")
	var CardScript = load("res://src/core/card.gd")
	var flds: Array = []
	for c in (CardLib.read(CardLib.CARDS_PATH)["cards"] as Array):
		if str(c.get("type", "")) == "field":
			flds.append(c)
	if flds.size() < 4:
		return
	b.opening_phase = false
	b.begin_first_turn()
	b.energy = 12
	b.max_energy = 12
	for i in range(2):
		var pc = CardScript.from_dict(flds[i])
		pc.cost = 0
		b.hand.append(pc)
		b.play_card(pc, null)
		var ec = CardScript.from_dict(flds[i + 2])
		ec.cost = 0
		b.enemy_hand.append(ec)
		b.call("_play_field_card", ec, "enemy")
	_sc.call("_refresh")
