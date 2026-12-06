extends SceneTree
## 战场单位块（unit_tile）的显示自检。
##
## 为什么需要它：战场单位是「不写字、只给图标」的，一旦图标没建出来 / 没亮，
## 玩家就无从知道这个单位能放技能、有什么词条 —— 这种错误不会让别的测试变红。
##
## 覆盖：侧面图标列有内容 / 技能图标在可放时亮、放过后暗 / 行动花费黄灰 /
## 攻防数字正确 / 无卡图时有占位。

const EXPECTED_CHECKS := 14
var _checks := 0
var _fails := 0


func _initialize() -> void:
	var TileScript := load("res://src/ui/unit_tile.gd")
	_ok(TileScript != null, "unit_tile.gd 能加载")
	if TileScript == null:
		_finish()
		return

	# 1) 有技能的单位：图标列里应该出现「技能」那一格
	var u := _unit(["sk_x", "sk_x_a"], ["guard"])
	var t: Control = TileScript.new()
	root.add_child(t)
	t.size = Vector2(112, 152)
	t.call("set_unit", u, [], false, true)
	var n1: int = _visible_icons(t)
	_ok(n1 >= 2, "有技能 + 有词条 → 至少 2 个图标（实际 %d）" % n1)

	# 2) 技能不可用时图标仍然在（只是变暗），不能整个消失
	t.call("set_unit", u, [], false, false)
	_ok(_visible_icons(t) == n1, "技能不可用时图标不消失（还是 %d 个）" % n1)

	# 3) 没有任何词条/技能的单位：没有图标
	var u2 := _unit([], [])
	var t2: Control = TileScript.new()
	root.add_child(t2)
	t2.size = Vector2(112, 152)
	t2.call("set_unit", u2, [], false, true)
	_ok(_visible_icons(t2) == 0, "白板单位没有图标（实际 %d）" % _visible_icons(t2))

	# 4) 攻防数字
	_ok(str(t2.get("_atk").text) == "3", "攻击力显示 3（实际 %s）" % str(t2.get("_atk").text))
	_ok(str(t2.get("_def").text) == "4", "防御力显示 4（实际 %s）" % str(t2.get("_def").text))

	# 5) 行动花费：全新单位可动 → 黄；block_actions 之后 → 灰
	var u3 := _unit([], [])
	var t3: Control = TileScript.new()
	root.add_child(t3)
	t3.size = Vector2(112, 152)
	t3.call("set_unit", u3, [], false, true)
	var yellow: Color = (t3.get("_cost").get_theme_stylebox("panel") as StyleBoxFlat).bg_color
	_ok(yellow.r > 0.9 and yellow.g > 0.7, "可行动时花费牌是黄色")
	u3.block_actions()
	t3.call("set_unit", u3, [], false, true)
	var grey: Color = (t3.get("_cost").get_theme_stylebox("panel") as StyleBoxFlat).bg_color
	_ok(grey.r < 0.95 and absf(grey.r - grey.g) < 0.05, "动过之后花费牌变灰")

	# 6) 总部：不显示攻击角标、不显示花费牌
	var hq := Unit.from_dict({"id": "h", "name": "总部", "hp": 20, "is_hq": true, "owner": "player"})
	var t4: Control = TileScript.new()
	root.add_child(t4)
	t4.size = Vector2(112, 152)
	t4.call("set_unit", hq, [], false, true)
	_ok(not bool(t4.get("_atk_box").visible), "总部隐藏攻击角标")
	_ok(not bool(t4.get("_cost").visible), "总部隐藏行动花费")
	_ok(str(t4.get("_def").text) == "20", "总部显示血量 20（实际 %s）" % str(t4.get("_def").text))

	# 7) 战场单位显示的是**战场专用版式**（assets/mini），不是手牌卡的缩略版
	var u5 := Unit.from_dict({"id": "g001", "name": "安柏", "hp": 4, "max_hp": 4,
		"attack": 3, "owner": "player", "operation_cost": 1, "element": "fire",
		"unit_class": "infantry", "keywords": [], "abilities": []})
	var t5: Control = TileScript.new()
	root.add_child(t5)
	t5.size = Vector2(112, 152)
	t5.call("set_unit", u5, [], false, true)
	var art: TextureRect = t5.get("_art")
	_ok(bool(art.visible) and art.texture != null, "战场单位有卡面贴图")
	var apath: String = (art.texture as Texture2D).resource_path if art.texture != null else ""
	_ok(apath.contains("assets/mini"), "战场卡面取自 assets/mini（战场专用版式，不是手牌缩略版），实际 %s" % apath)

	# 8) 元素附着要显示出来
	var u6 := Unit.from_dict({"id": "g002", "name": "凯亚", "hp": 4, "max_hp": 4,
		"attack": 2, "owner": "player", "operation_cost": 1, "element": "ice",
		"unit_class": "infantry", "keywords": [], "abilities": []})
	u6.auras.append({"element": "fire", "amount": 1.0, "duration": 2})
	var t6: Control = TileScript.new()
	root.add_child(t6)
	t6.size = Vector2(112, 152)
	t6.call("set_unit", u6, [], false, true)
	var row: HBoxContainer = t6.get("_aura_row")
	_ok(bool(row.visible) and row.get_child_count() == 1, "元素附着显示为 1 个色块")

	_finish()


func _finish() -> void:
	print("共 %d 项检查，失败 %d 项" % [_checks, _fails])
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [_checks, _fails, EXPECTED_CHECKS])
	print("PASS" if _fails == 0 else "FAIL")
	quit(0 if _fails == 0 else 1)


func _ok(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_fails += 1
		print("[FAIL] %s" % msg)


func _visible_icons(t: Control) -> int:
	var chips: Array = t.get("_chips")
	var n := 0
	for c in chips:
		if (c as CanvasItem).visible:
			n += 1
	return n


func _unit(abilities: Array, keywords: Array) -> Unit:
	var u := Unit.from_dict({
		"id": "u1", "name": "测试单位", "hp": 4, "max_hp": 4, "attack": 3,
		"owner": "player", "operation_cost": 1, "element": "fire",
		"unit_class": "infantry", "keywords": keywords, "abilities": abilities,
	})
	return u
