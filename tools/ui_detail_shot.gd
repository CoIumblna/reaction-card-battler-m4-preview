extends SceneTree
## 截图探针：卡牌详情浮层 + 悬停放大卡（人眼验收用）。
var _scene: Node = null
var _f: int = 0

func _initialize() -> void:
	_scene = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_scene)

func _process(_d: float) -> bool:
	_f += 1
	if _f == 3:
		var b = _scene.get("battle")
		if bool(b.call("is_opening")):
			b.call("begin_first_turn")
		b.set("energy", 10)
		_scene.call("_refresh")
		return false
	if _f == 8:
		_scene.call("_on_card_right_clicked", 0)
		return false
	if _f == 14:
		var img := root.get_texture().get_image()
		if img != null:
			img.save_png("logs/detail_panel.png")
			print("[DETAILSHOT] -> logs/detail_panel.png")
		_scene.call("_on_dim_click_for_test") if _scene.has_method("_on_dim_click_for_test") else null
		var d = _scene.get("_detail")
		if d != null:
			d.call("close")
		return false
	if _f == 18:
		# 悬停第 3 张手牌
		var hv = _scene.get("_hand_view")
		hv.call("_on_card_hover", 2)
		_scene.call("_refresh")
		return false
	if _f == 24:
		var img2 := root.get_texture().get_image()
		if img2 != null:
			img2.save_png("logs/hover_panel.png")
			print("[DETAILSHOT] -> logs/hover_panel.png")
		quit(0)
		return true
	return false
