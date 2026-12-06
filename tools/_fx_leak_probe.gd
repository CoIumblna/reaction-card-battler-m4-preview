extends SceneTree
## 临时探针：打印特效播完后残留节点的类型（用完即删）
func _initialize() -> void:
	var scr = load("res://src/ui/fx_layer.gd")
	var lay = scr.new()
	root.add_child(lay)
	await process_frame
	lay.call("deploy_nation", Vector2(640, 700), Vector2(500, 350), "mondstadt", Color(0.8, 0.7, 0.4))
	lay.call("special_damage", Vector2(500, 350), 9, Color(1, 0.3, 0.2))
	for i in range(150):
		await process_frame
	await process_frame
	for c in lay.get_children():
		print("LEAK TYPE=%s queued=%s moda=%s" % [c.get_class(), str(c.is_queued_for_deletion()), str(c.get("modulate:a"))])
	quit(0)
