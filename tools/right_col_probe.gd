extends SceneTree
## 右栏几何探针：把 battle.tscn 里右栏相关控件的**真实矩形**打印出来，
## 并两两判交。geometry 断言与截图判读冲突时，这份输出是仲裁依据。
##
## 用法：Godot --path . --headless --script res://tools/right_col_probe.gd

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
	if _t == 10:
		var cards: Array = DataLoader.load_cards()
		for c in cards:
			if str(c.type) == "order" and str(c.effect) != "":
				_scene.call("_show_cast", c)
				break
		_scene.call("_refresh")
	if _t == 14:
		# 展示窗内部的四块也要参与判交 —— 实际踩到的 P2-1b 就是「敌我条压卡面」
		# 和「说明文字压卡面」，只在窗内部，外面看不出来。
		var names := ["_log_panel", "_counter_label", "_hint", "_cast_panel",
			"_cast_title", "_cast_side", "_cast_card", "_cast_text",
			"_field_player", "_hand_view", "_board_view"]
		var rects := {}
		for n in names:
			var c = _scene.get(n)
			if c == null:
				print("%-14s <null>" % n)
				continue
			if not (c is Control):
				print("%-14s <not Control>" % n)
				continue
			var ctl := c as Control
			# 必须用「缩放后」的矩形：CardView 是 200x300 再 scale 0.66，
			# 直接拿 size 会以为它铺到 348 高，和说明文字假重叠。
			var sc := ctl.get_global_transform().get_scale()
			var r := Rect2(ctl.global_position, ctl.size * sc)
			rects[n] = r
			print("%-14s pos=(%.0f,%.0f) size=(%.0fx%.0f) right=%.0f bottom=%.0f visible=%s"
				% [n, r.position.x, r.position.y,
					r.size.x, r.size.y, r.position.x + r.size.x,
					r.position.y + r.size.y, str(ctl.visible)])
		# 展示窗内部：标题/敌我条/卡/说明 四块是否互相重叠
		var cp = _scene.get("_cast_panel")
		if cp != null:
			for n2 in ["_cast_title", "_cast_side", "_cast_card", "_cast_text"]:
				var c2 = _scene.get(n2)
				if c2 is Control:
					var ctl2 := c2 as Control
					print("  %-12s pos=(%.0f,%.0f) size=(%.0fx%.0f) bottom=%.0f"
						% [n2, ctl2.position.x, ctl2.position.y,
							ctl2.size.x, ctl2.size.y, ctl2.position.y + ctl2.size.y])
		# 两两判交。两个注意点：
		# ① _field_player 现在挂在战报面板的 VBox 里（是 _log_panel 的子节点），
		#    「子节点落在父面板里」是正常的，不能当成重叠 —— 跳过祖先/后代对。
		# ② 带 scale 的控件（_cast_card）size 是未缩放的 200x300，真实绘制只有
		#    200*0.66 x 300*0.66，判交必须用缩放后的矩形，否则假红。
		var keys: Array = rects.keys()
		var bad := 0
		for i in range(keys.size()):
			for j in range(i + 1, keys.size()):
				if _is_kin(_scene.get(keys[i]), _scene.get(keys[j])):
					continue
				var a: Rect2 = rects[keys[i]]
				var b: Rect2 = rects[keys[j]]
				if a.intersects(b):
					bad += 1
					print("[OVERLAP] %s x %s -> %s" % [keys[i], keys[j], str(a.intersection(b))])
		print("[right_col_probe] overlaps = %d" % bad)
		quit(0)
	return false


## node 与其祖先/后代不算重叠（子控件本来就该在父面板里）。
func _is_kin(a, b) -> bool:
	if a == null or b == null:
		return false
	return a.is_ancestor_of(b) or b.is_ancestor_of(a)
