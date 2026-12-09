extends SceneTree
## 对齐量测：把「底带」「命中区」「单位牌」的真实屏幕矩形全部打出来，
## 并和背景图 bg_battle.png 的桌布木纹接缝做对照。
##
## 用法（必须非 headless，要真渲染）：
##   $g --path . --resolution 1280x800 --script res://tools/align_audit.gd

var _t := 0
var _inst: Node = null


func _initialize() -> void:
	var ps: PackedScene = load("res://scenes/battle.tscn")
	_inst = ps.instantiate()
	root.add_child(_inst)


func _process(_d: float) -> bool:
	_t += 1
	if _t < 20:
		return false
	_audit()
	quit(0)
	return true


func _audit() -> void:
	var bv: Control = null
	var hud: Control = null
	for c in _inst.get_children():
		if c.get_script() != null and str(c.get_script().resource_path).ends_with("board_view.gd"):
			bv = c
	print("[AUDIT] board_view pos=%s size=%s" % [bv.position, bv.size])
	var lanes: Dictionary = bv.get("_lanes")
	var bands: Dictionary = bv.get("_bands")
	var tiles: Dictionary = bv.get("_tiles")
	for line in ["enemy_support", "front", "player_support"]:
		var lane: Control = lanes.get(line)
		var band: Control = bands.get(line)
		print("  [%s] band=%s  lane=%s" % [
			line, Rect2(band.global_position, band.size), Rect2(lane.global_position, lane.size)])
		var arr: Array = tiles.get(line, [])
		for t in arr:
			if t.visible:
				var u: Unit = t.get("unit")
				var nm := "?" if u == null else str(u.display_name)
				print("      tile %s  global=%s size=%s" % [nm, t.global_position, t.size])
	# 背景图尺寸与视口
	var tex: Texture2D = load("res://assets/ui/bg_battle.png")
	var vp := root.get_visible_rect().size
	print("[AUDIT] viewport=%s  bg=%s" % [vp, tex.get_size() if tex else Vector2.ZERO])
	# 手工算：底带左右是否与背景同宽
	var b0: Control = bands.get("front")
	print("[AUDIT] band left=%d right=%d  (bg width=%d)" % [
		int(b0.global_position.x), int(b0.global_position.x + b0.size.x), int(tex.get_size().x)])
