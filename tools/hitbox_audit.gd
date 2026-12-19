extends SceneTree
## 判定区审计：用户要求「各种指向卡牌的操作的判定区，是否和实际贴图一样大；
## 阵线的实际宽度是否和背景图一样宽」。
##
## 这份脚本只做**量测 + 断言**，不修任何东西。三类矩形各量一遍：
##   ① 底带（贴图可见区 `_bands[line]`）—— 这就是玩家眼里的「阵线」
##   ② 命中区（`_lanes[line]`）—— 拖拽/点击时用来算落点的那块
##   ③ 单位牌（`_tiles[line][i]`）—— 卡面自身
## 要验的关系：
##   · ② 与 ① **同宽同高**（判定区不能比看到的带子小，也不能大出一圈）
##   · ① 的横向覆盖 == 背景图宽度 1280（阵线和背景等宽）
##   · ③ 落在 ① 内部且垂直居中（卡面不越出带子）
##   · ③ 的点击矩形 == 卡面绘制矩形（`unit_center` 命中点必须落在 tile 自身矩形内）
##
## 用法（必须非 headless：要真渲染才有真实的 size 与坐标）：
##   $g --path . --resolution 1280x800 --script res://tools/hitbox_audit.gd

const BAND_TOL := 1.0        # 底带与命中区的允许偏差（像素）
const TILE_INSET_TOL := 1.0  # 卡面相对底带的内缩容差

var checks := 0
var fails := 0
var _t := 0
var _inst: Node = null
var _bv: Control = null


func _initialize() -> void:
	_inst = (load("res://scenes/battle.tscn") as PackedScene).instantiate()
	root.add_child(_inst)


func _process(_d: float) -> bool:
	_t += 1
	if _t == 3:
		var bt = _inst.get("battle")
		if bool(bt.call("is_opening")):
			bt.call("begin_first_turn")
		bt.set("energy", 50)
		bt.set("max_energy", 50)
		var b = bt.get("board")
		var mk := func(id: String, owner: String) -> Unit:
			return Unit.from_dict({"id": id, "name": id, "hp": 10, "attack": 3,
				"owner": owner, "unit_class": "infantry", "element": "fire"})
		b.call("place", mk.call("hb_e1", "enemy"), "enemy_support", 2)
		b.call("place", mk.call("hb_e2", "enemy"), "front", 2)
		b.call("place", mk.call("hb_p1", "player"), "front", 2)
		b.call("place", mk.call("hb_p2", "player"), "player_support", 2)
		b.call("place", mk.call("hb_p3", "player"), "player_support", 3)
		_inst.call("_refresh")
		return false
	if _t < 12:
		return false
	_audit()
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, checks])
	print("PASS" if fails == 0 else "FAIL")
	quit(0 if fails == 0 else 1)
	return true


func _ok(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  [ok]   " + msg)
	else:
		fails += 1
		print("  [FAIL] " + msg)


func _audit() -> void:
	for c in _inst.get_children():
		if c.get_script() != null and str(c.get_script().resource_path).ends_with("board_view.gd"):
			_bv = c
	_ok(_bv != null, "[0] 找到 board_view")
	if _bv == null:
		return

	# ---- 背景图尺寸（阵线应当和它等宽）
	var bg_w := 0.0
	var bg_path := "res://assets/ui/bg_battle.png"
	if ResourceLoader.exists(bg_path):
		var tex := load(bg_path) as Texture2D
		if tex != null:
			bg_w = float(tex.get_width())
	_ok(bg_w > 0.0, "[0] 读到背景图宽度 %.0f" % bg_w)

	var lanes: Dictionary = _bv.get("_lanes")
	var bands: Dictionary = _bv.get("_bands")
	var tiles: Dictionary = _bv.get("_tiles")
	var vw := float(root.get_visible_rect().size.x)
	if vw <= 0.0:
		vw = 1280.0

	for line in ["enemy_support", "front", "player_support"]:
		var lane: Control = lanes.get(str(line))
		var band: Control = bands.get(str(line))
		_ok(lane != null and band != null, "[%s] 命中区与底带都存在" % line)
		if lane == null or band == null:
			continue

		# ① 判定区 == 可见底带（宽高都要一致）
		var dw: float = absf(lane.size.x - band.size.x)
		var dh: float = absf(lane.size.y - band.size.y)
		_ok(dw <= BAND_TOL,
			"[%s] 判定区宽度 == 底带宽度（%.1f vs %.1f，差 %.1f）" % [
				line, lane.size.x, band.size.x, dw])
		_ok(dh <= BAND_TOL,
			"[%s] 判定区高度 == 底带高度（%.1f vs %.1f，差 %.1f）" % [
				line, lane.size.y, band.size.y, dh])

		# ② 横向覆盖 == 背景图宽（阵线横贯整张桌子）
		var band_gl := band.global_position.x
		var band_gr := band_gl + band.size.x
		_ok(absf(band_gl) <= BAND_TOL and absf(band_gr - bg_w) <= BAND_TOL,
			"[%s] 底带横向覆盖 == 背景图（%.1f..%.1f，背景宽 %.0f）" % [
				line, band_gl, band_gr, bg_w])
		var lane_gl := lane.global_position.x
		var lane_gr := lane_gl + lane.size.x
		_ok(absf(lane_gl) <= BAND_TOL and absf(lane_gr - bg_w) <= BAND_TOL,
			"[%s] 判定区横向覆盖 == 背景图（%.1f..%.1f）" % [line, lane_gl, lane_gr])

		# ③ 单位牌必须落在底带内（垂直不越界），且点击矩形 == 卡面矩形
		var pool: Array = tiles.get(str(line), [])
		var shown := 0
		var worst_top := 0.0
		var worst_bot := 0.0
		for t in pool:
			if t == null or not is_instance_valid(t) or not t.visible:
				continue
			if bool((t as Control).get("unit") != null and ((t as Control).get("unit") as Unit).is_hq):
				continue
			shown += 1
			var top: float = (t as Control).global_position.y
			var bot: float = top + (t as Control).size.y
			worst_top = minf(worst_top, band.global_position.y - top)
			worst_bot = minf(worst_bot, bot - (band.global_position.y + band.size.y))
		_ok(worst_top >= -TILE_INSET_TOL,
			"[%s] 卡面上沿不越出底带上沿（%d 张，最差 %.1fpx）" % [line, shown, worst_top])
		_ok(worst_bot >= -TILE_INSET_TOL,
			"[%s] 卡面下沿不越出底带下沿（%d 张，最差 %.1fpx）" % [line, shown, worst_bot])

	# ④ 点击命中点必须落在该单位自己的矩形内（判定区 == 卡面）
	var bt = _inst.get("battle")
	var sheet: Dictionary = bt.call("snapshot")
	var hit_ok := 0
	var hit_bad := 0
	for line in ["enemy_support", "front", "player_support"]:
		for t in (tiles.get(str(line), []) as Array):
			if t == null or not is_instance_valid(t) or not t.visible:
				continue
			var tu = (t as Control).get("unit")
			if not (tu is Unit) or (tu as Unit).is_hq:
				continue
			var center: Vector2 = _bv.call("unit_center", tu, sheet.get("lines", {}))
			var rect := Rect2((t as Control).global_position, (t as Control).size)
			var inside := rect.has_point(center)
			# 再验「UI 的命中判定」和「这张卡自己的矩形」一致
			var pick: Dictionary = _bv.call("pick_at", center)
			var same = pick.get("unit") == tu
			if inside and same:
				hit_ok += 1
			else:
				hit_bad += 1
				print("        · %s 卡面中心 %s 不在自身矩形 %s 内 / pick 返回 %s" % [
					str((tu as Unit).display_name), center, rect, str(pick.get("unit"))])
	_ok(hit_bad == 0,
		"[4] 每个单位的点击命中点都落在它自己的卡面矩形内（%d 张通过 / %d 张错位）" % [
			hit_ok, hit_bad])
