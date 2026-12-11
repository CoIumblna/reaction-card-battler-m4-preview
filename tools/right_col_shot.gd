extends SceneTree
## 右栏排布截图（P2-1 回归的可视取证）。
##
## 为什么需要它：`cast_check.gd` 的 [6b]/[6c] 是**几何断言**，能证明矩形不相交，
## 但证明不了「玩家眼里那块地方挤不挤、字有没有压在别的字上」。用户反复强调
## 「做 UI 的时候可以使用 vision 审查」，所以这里单独留一份能交给 vision 看的图。
##
## 用法（不能 headless，否则 get_texture() 拿不到画面）：
##   Godot --path . --script res://tools/right_col_shot.gd

var _scene: Node = null
var _t: int = 0

func _initialize() -> void:
	_scene = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_scene)


func _process(_d: float) -> bool:
	_t += 1
	if _t == 6:
		var bt = _scene.get("battle")
		if bt != null and bool(bt.call("is_opening")):
			bt.call("begin_first_turn")
		if bt != null:
			bt.set("energy", 30)
			bt.set("max_energy", 30)
			bt.set("log_lines", PackedStringArray([
				"敌方「火球」对我方步兵造成 3 点伤害",
				"我方「反应·蒸发」额外造成 2 点伤害",
				"敌方部署了滑水史莱姆",
				"我方结束回合",
			]))
	if _t == 10:
		# 找一张指令卡塞进展示窗（真实路径：_show_cast）
		var cards: Array = DataLoader.load_cards()
		for c in cards:
			if str(c.type) == "order" and str(c.effect) != "":
				_scene.call("_show_cast", c)
				break
		_scene.call("_refresh")
	if _t == 20:
		if DisplayServer.get_name() != "headless":
			root.get_texture().get_image().save_png("logs/right_col.png")
			print("saved logs/right_col.png")
			# 右栏裁剪图：x 990..1280 / y 40..800，放大 2 倍便于 vision 看清字
			var img: Image = root.get_texture().get_image()
			var crop: Image = img.get_region(Rect2i(990, 40, 290, 720))
			crop.resize(580, 1440, Image.INTERPOLATE_NEAREST)
			crop.save_png("logs/right_col_zoom.png")
			print("saved logs/right_col_zoom.png")
		quit(0)
	return false
