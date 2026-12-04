extends Control
## 牌组构筑器（M3.10）：用散装卡拼一套牌组。
##
## 跟 unit_maker 的分工：
##   unit_maker   改「数据表」里的条目（卡、词条、敌人、元素、特效、总部）
##   deck_builder 改「牌组文件」—— 一张总部 + 39 张普通卡，一局用一套
##
## 数据全部来自表，这里不写死任何卡：
##   卡池   ← data/tables/cards.json
##   总部   ← data/tables/hqs.json
##   合法性 ← tools/card_lib.gd 的 validate_deck（与 validate_data / 运行时同一套规则）
##
## 用法：
##   godot --path . tools/deck_builder.tscn
##   godot --path . tools/deck_builder.tscn -- --selftest     # 自检（不写坏文件）
##   godot --path . tools/deck_builder.tscn -- --shot=a.png   # 截图

const TITLE := "牌组构筑"
const POOL_W := 300
const DECK_W := 420

const SELFTEST_CHECKS := 28

var _decks: Array[String] = []
var _path := ""
var _deck: Dictionary = {}
var _cards: Array = []
var _hqs: Array = []
var _dirty := false

# 顶部
var _deck_pick: OptionButton
var _name_edit: LineEdit
var _hq_pick: OptionButton

# 左栏卡池
var _filter: LineEdit
var _type_pick: OptionButton
var _pool_list: ItemList
var _pool_ids: Array = []

# 中栏牌组
var _deck_rows: VBoxContainer
var _total_label: Label
var _stats_box: VBoxContainer

# 底部
var _status: Label
var _errors: Label
var _save_btn: Button


func _ready() -> void:
	theme = UiTheme.make_theme()
	get_window().title = TITLE
	_load_all()
	_build_ui()
	_refresh_all()
	if not _handle_selftest():
		_handle_shot_mode()


# ================================================================ 数据

func _load_all() -> void:
	var rc := CardLib.read(CardLib.CARDS_PATH)
	_cards = rc["cards"] if bool(rc["ok"]) else []
	_hqs = CardLib.hq_catalog()
	_decks = CardLib.list_deck_paths()
	if _path == "" and not _decks.is_empty():
		_path = _decks[0]
	_deck = _read_current()


func _read_current() -> Dictionary:
	if _path == "":
		return {"name": "", "hq": "", "cards": []}
	var d := CardLib.read_deck(_path)
	if not bool(d["ok"]):
		return {"name": "", "hq": "", "cards": []}
	return {"name": str(d["name"]), "hq": str(d["hq"]), "cards": d["lines"]}


## 当前牌组的总张数
func _total_of(cards: Array) -> int:
	return CardLib.deck_total(cards)


func _card_of(id: String) -> Dictionary:
	return CardLib.find_entry(_cards, id)


## 这张卡在 cards.json 里的张数上限（不写就按默认 4）。
func _limit_of(card_id: String) -> int:
	for c in _cards:
		if str(c.get("id", "")) == card_id:
			return int(c.get("limit", CardLib.DEFAULT_LIMIT))
	return CardLib.DEFAULT_LIMIT


func _count_of(id: String) -> int:
	for line in _deck.get("cards", []):
		if typeof(line) == TYPE_DICTIONARY and str(line.get("id", "")) == id:
			return int(line.get("count", 0))
	return 0


# ================================================================ 界面

func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = UiTheme.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	var outer := VBoxContainer.new()
	outer.set_anchors_preset(Control.PRESET_FULL_RECT)
	outer.add_theme_constant_override("separation", 8)
	outer.offset_left = 12
	outer.offset_top = 10
	outer.offset_right = -12
	outer.offset_bottom = -10
	add_child(outer)

	outer.add_child(_build_top())

	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(body)
	body.add_child(_build_pool())
	body.add_child(_build_deck())

	outer.add_child(_build_footer())


func _build_top() -> Control:
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)

	head.add_child(UiTheme.label(TITLE, UiTheme.FONT_XL, UiTheme.TEXT))

	_deck_pick = OptionButton.new()
	_deck_pick.item_selected.connect(_on_deck_pick)
	head.add_child(_deck_pick)

	head.add_child(UiTheme.label("名字", UiTheme.FONT_SM, UiTheme.TEXT_DIM))
	_name_edit = LineEdit.new()
	_name_edit.custom_minimum_size = Vector2(200, 0)
	_name_edit.text_changed.connect(func(_t: String): _on_changed())
	head.add_child(_name_edit)

	head.add_child(UiTheme.label("总部", UiTheme.FONT_SM, UiTheme.TEXT_DIM))
	_hq_pick = OptionButton.new()
	_hq_pick.item_selected.connect(_on_hq_changed)
	head.add_child(_hq_pick)

	var spring := Control.new()
	spring.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spring)

	var new_btn := Button.new()
	new_btn.text = "新建牌组"
	new_btn.pressed.connect(_on_new)
	head.add_child(new_btn)

	var saveas := Button.new()
	saveas.text = "另存为"
	saveas.pressed.connect(_on_save_as)
	head.add_child(saveas)

	var del := Button.new()
	del.text = "删除"
	del.pressed.connect(_on_delete)
	head.add_child(del)

	return head


func _build_pool() -> Control:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(POOL_W, 0)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	panel.add_child(box)

	box.add_child(UiTheme.label("卡池", UiTheme.FONT_MD, UiTheme.TEXT_DIM))

	_filter = LineEdit.new()
	_filter.placeholder_text = "按名字 / id 筛选"
	_filter.text_changed.connect(func(_t: String): _refresh_pool())
	box.add_child(_filter)

	_type_pick = OptionButton.new()
	_type_pick.add_item("全部")
	_type_pick.add_item("单位卡")
	_type_pick.add_item("指令卡")
	_type_pick.set_meta("values", ["", "unit", "order"])
	_type_pick.item_selected.connect(func(_i: int): _refresh_pool())
	box.add_child(_type_pick)

	_pool_list = ItemList.new()
	_pool_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pool_list.item_activated.connect(_on_pool_activate)
	box.add_child(_pool_list)

	box.add_child(UiTheme.label("双击一张卡 → 加入牌组（+1）", UiTheme.FONT_SM, UiTheme.TEXT_DIM))
	return panel


func _build_deck() -> Control:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(DECK_W, 0)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(box)

	box.add_child(UiTheme.label("牌组内容", UiTheme.FONT_MD, UiTheme.TEXT_DIM))
	_total_label = UiTheme.label("", UiTheme.FONT_MD, UiTheme.TEXT)
	box.add_child(_total_label)

	_stats_box = VBoxContainer.new()
	_stats_box.add_theme_constant_override("separation", 2)
	box.add_child(_stats_box)

	box.add_child(HSeparator.new())

	_deck_rows = VBoxContainer.new()
	_deck_rows.add_theme_constant_override("separation", 4)
	_deck_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(_deck_rows)

	return panel


func _build_footer() -> Control:
	var foot := VBoxContainer.new()
	foot.add_theme_constant_override("separation", 6)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	foot.add_child(row)

	_save_btn = Button.new()
	_save_btn.text = "保存（Ctrl+S）"
	_save_btn.pressed.connect(func(): _save())
	row.add_child(_save_btn)

	var reload := Button.new()
	reload.text = "重新读取"
	reload.pressed.connect(func():
		_load_all()
		_refresh_all()
		_set_status("已重新读取", UiTheme.TEXT_DIM))
	row.add_child(reload)

	_status = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_status)

	_errors = UiTheme.label("", UiTheme.FONT_SM, UiTheme.ERR)
	_errors.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	foot.add_child(_errors)
	return foot


# ================================================================ 刷新

func _refresh_all() -> void:
	_refresh_deck_pick()
	_refresh_hq_pick()
	_name_edit.text = str(_deck.get("name", ""))
	_refresh_pool()
	_refresh_deck_rows()
	_refresh_stats()
	_refresh_validation()


func _refresh_deck_pick() -> void:
	_deck_pick.clear()
	var names: Array = []
	for p in _decks:
		var d := CardLib.read_deck(p)
		var nm := str(d.get("name", "")) if bool(d["ok"]) else "（读不出来）"
		_deck_pick.add_item("%s  (%s)" % [nm, p.get_file()])
		names.append(p)
	_deck_pick.set_meta("paths", names)
	var idx := names.find(_path)
	_deck_pick.select(idx if idx >= 0 else 0)


func _refresh_hq_pick() -> void:
	_hq_pick.clear()
	var ids: Array = []
	for h in _hqs:
		if typeof(h) != TYPE_DICTIONARY:
			continue
		ids.append(str(h.get("id", "")))
		_hq_pick.add_item("%s  (%d 防)" % [str(h.get("name", "")), int(h.get("defense", 0))])
	_hq_pick.set_meta("values", ids)
	var idx := ids.find(str(_deck.get("hq", "")))
	_hq_pick.select(idx if idx >= 0 else 0)


func _refresh_pool() -> void:
	_pool_ids.clear()
	_pool_list.clear()
	var needle := _filter.text.strip_edges().to_lower()
	var tvals: Array = _type_pick.get_meta("values", [])
	var ti := int(_type_pick.selected)
	var want_type := str(tvals[ti]) if ti >= 0 and ti < tvals.size() else ""
	for c in _cards:
		if typeof(c) != TYPE_DICTIONARY:
			continue
		var ctype := str(c.get("type", ""))
		if ctype != "unit" and ctype != "order":
			continue
		if want_type != "" and ctype != want_type:
			continue
		var id := str(c.get("id", ""))
		var nm := str(c.get("name", ""))
		if needle != "" and not (id.to_lower().contains(needle) or nm.to_lower().contains(needle)):
			continue
		# 已经到上限的卡灰掉，免得玩家一直点却加不进去
		var limit := int(c.get("limit", CardLib.DEFAULT_LIMIT))
		var have := _count_of(id)
		var tag := ""
		if have >= limit:
			tag = "  [满]"
		elif have > 0:
			tag = "  ×%d" % have
		_pool_ids.append(id)
		# 稀有度前缀（KARDS 的 4/3/2/1 张规则就靠它体现）
		var rk := str(c.get("rarity", ""))
		var rk_tag := "" if rk == "" else (CardLib.rarity_name(rk) + " ")
		_pool_list.add_item("%s%d费 %s（%s）%s" % [
			rk_tag, int(c.get("cost", 0)), nm, id, tag])


func _refresh_deck_rows() -> void:
	for c in _deck_rows.get_children():
		_deck_rows.remove_child(c)
		c.queue_free()
	var lines: Array = _deck.get("cards", [])
	if lines.is_empty():
		_deck_rows.add_child(UiTheme.label("（空牌组）双击左边卡池里的卡开始构筑", UiTheme.FONT_SM, UiTheme.TEXT_DIM))
		return
	for line in lines:
		if typeof(line) != TYPE_DICTIONARY:
			continue
		var id := str(line.get("id", ""))
		var cnt := int(line.get("count", 0))
		var card := _card_of(id)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)

		var nm := UiTheme.label("%s  ×%d" % [str(card.get("name", id)), cnt], UiTheme.FONT_SM, UiTheme.TEXT)
		nm.custom_minimum_size = Vector2(150, 0)
		row.add_child(nm)

		var el := UiTheme.label("%d费" % int(card.get("cost", 0)), UiTheme.FONT_SM,
			UiTheme.element_color(str(card.get("element", "none"))))
		row.add_child(el)

		var minus := Button.new()
		minus.text = "－"
		minus.pressed.connect(func(): _change_count(id, -1))
		row.add_child(minus)

		var plus := Button.new()
		plus.text = "＋"
		plus.pressed.connect(func(): _change_count(id, 1))
		row.add_child(plus)

		var rm := Button.new()
		rm.text = "✕"
		rm.tooltip_text = "整种卡移除"
		rm.pressed.connect(func(): _remove_card(id))
		row.add_child(rm)

		_deck_rows.add_child(row)


func _refresh_stats() -> void:
	for c in _stats_box.get_children():
		_stats_box.remove_child(c)
		c.queue_free()
	var total := _total_of(_deck.get("cards", []))
	var okn := total == CardLib.DECK_SIZE
	_total_label.text = "%d / %d 张%s" % [
		total, CardLib.DECK_SIZE, "  ✓" if okn else "（还差 %d）" % (CardLib.DECK_SIZE - total)]
	_total_label.add_theme_color_override("font_color", UiTheme.OK if okn else UiTheme.WARN)

	# 费用曲线：1..8+
	var buckets := {}
	for line in _deck.get("cards", []):
		if typeof(line) != TYPE_DICTIONARY:
			continue
		var c := _card_of(str(line.get("id", "")))
		var cost := int(c.get("cost", 0))
		var key := mini(cost, 8)
		buckets[key] = int(buckets.get(key, 0)) + int(line.get("count", 0))
	var parts: Array[String] = []
	for k in range(1, 9):
		var n := int(buckets.get(k, 0))
		if n > 0:
			parts.append("%d费×%d" % [k, n])
	_stats_box.add_child(UiTheme.label("费用曲线：" + ("、".join(parts) if not parts.is_empty() else "—"),
		UiTheme.FONT_SM, UiTheme.TEXT_DIM))

	# 元素分布
	var els := {}
	for line in _deck.get("cards", []):
		if typeof(line) != TYPE_DICTIONARY:
			continue
		var c := _card_of(str(line.get("id", "")))
		var e := str(c.get("element", "none"))
		els[e] = int(els.get(e, 0)) + int(line.get("count", 0))
	var eparts: Array[String] = []
	for e in els:
		eparts.append("%s×%d" % [Element.display_name(str(e)), int(els[e])])
	_stats_box.add_child(UiTheme.label("元素：" + ("、".join(eparts) if not eparts.is_empty() else "—"),
		UiTheme.FONT_SM, UiTheme.TEXT_DIM))

	# 单位 / 指令张数
	var nu := 0
	var no := 0
	for line in _deck.get("cards", []):
		if typeof(line) != TYPE_DICTIONARY:
			continue
		var c := _card_of(str(line.get("id", "")))
		if str(c.get("type", "")) == "unit":
			nu += int(line.get("count", 0))
		else:
			no += int(line.get("count", 0))
	_stats_box.add_child(UiTheme.label("单位 %d 张 / 指令 %d 张" % [nu, no],
		UiTheme.FONT_SM, UiTheme.TEXT_DIM))


func _refresh_validation() -> void:
	var errs := CardLib.validate_deck(str(_deck.get("name", "")),
		str(_deck.get("hq", "")), _deck.get("cards", []) as Array)
	if errs.is_empty():
		_errors.text = ""
		_save_btn.disabled = false
		_errors.add_theme_color_override("font_color", UiTheme.OK)
	else:
		var lines: Array[String] = []
		for e in errs:
			lines.append("• " + str(e))
		_errors.text = "\n".join(lines)
		_save_btn.disabled = true
	get_window().title = TITLE + ("  *" if _dirty else "")


func _set_status(text: String, color: Color) -> void:
	_status.text = text
	_status.add_theme_color_override("font_color", color)


func _on_changed() -> void:
	_dirty = true
	_refresh_validation()


# ================================================================ 编辑

func _change_count(id: String, delta: int) -> void:
	var lines: Array = _deck.get("cards", [])
	var card := _card_of(id)
	var limit := int(card.get("limit", CardLib.DEFAULT_LIMIT))
	for line in lines:
		if typeof(line) != TYPE_DICTIONARY or str(line.get("id", "")) != id:
			continue
		var n := int(line.get("count", 0)) + delta
		if n <= 0:
			lines.erase(line)
		elif n > limit:
			_set_status("%s 最多 %d 张（%s）" % [str(card.get("name", id)), limit,
				CardLib.rarity_name(str(card.get("rarity", "")))],
				UiTheme.WARN)
			return
		else:
			line["count"] = n
		_dirty = true
		_refresh_deck_rows()
		_refresh_pool()
		_refresh_stats()
		_refresh_validation()
		_set_status("%s → %d 张" % [str(card.get("name", id)), maxi(n, 0)], UiTheme.TEXT_DIM)
		return
	# 还不在牌组里：加一行（count 1）
	if delta <= 0:
		return
	if limit < 1:
		return
	lines.append({"id": id, "count": 1})
	_dirty = true
	_refresh_deck_rows()
	_refresh_pool()
	_refresh_stats()
	_refresh_validation()
	_set_status("加入 %s" % str(card.get("name", id)), UiTheme.TEXT_DIM)


func _remove_card(id: String) -> void:
	var lines: Array = _deck.get("cards", [])
	for line in lines:
		if typeof(line) == TYPE_DICTIONARY and str(line.get("id", "")) == id:
			lines.erase(line)
			break
	_dirty = true
	_refresh_deck_rows()
	_refresh_pool()
	_refresh_stats()
	_refresh_validation()


func _on_pool_activate(index: int) -> void:
	if index < 0 or index >= _pool_ids.size():
		return
	_change_count(str(_pool_ids[index]), 1)


func _on_deck_pick(index: int) -> void:
	if _dirty:
		_set_status("切换牌组，未保存的改动已放弃", UiTheme.WARN)
	var paths: Array = _deck_pick.get_meta("paths", [])
	if index < 0 or index >= paths.size():
		return
	_path = str(paths[index])
	_deck = _read_current()
	_dirty = false
	_refresh_all()
	_set_status("已载入 " + _path.get_file(), UiTheme.TEXT_DIM)


func _on_hq_changed(index: int) -> void:
	var vals: Array = _hq_pick.get_meta("values", [])
	if index >= 0 and index < vals.size():
		_deck["hq"] = str(vals[index])
		_dirty = true
		_refresh_validation()


func _on_new() -> void:
	# 新牌组的文件名：new_deck_N.json，跳过已经存在的
	var n := 1
	var path := ""
	while true:
		path = "%snew_deck_%d.json" % [CardLib.DECKS_DIR, n]
		if not FileAccess.file_exists(path):
			break
		n += 1
	var hq_id := ""
	if not _hqs.is_empty() and typeof(_hqs[0]) == TYPE_DICTIONARY:
		hq_id = str(_hqs[0].get("id", ""))
	_path = path
	_deck = {"name": "新牌组 %d" % n, "hq": hq_id, "cards": []}
	_decks = CardLib.list_deck_paths()
	_dirty = true
	_refresh_all()
	_set_status("新牌组（还没保存，先凑满 %d 张）" % CardLib.DECK_SIZE, UiTheme.WARN)


func _on_save_as() -> void:
	var base := _path.get_basename().get_file() if _path != "" else "deck"
	var n := 1
	var path := ""
	while true:
		path = "%s%s_copy%d.json" % [CardLib.DECKS_DIR, base, n]
		if not FileAccess.file_exists(path):
			break
		n += 1
	var old := _path
	_path = path
	var err := _save()
	if err != "" and old != "":
		_path = old
	_decks = CardLib.list_deck_paths()
	_refresh_all()


func _on_delete() -> void:
	if _path == "" or not FileAccess.file_exists(_path):
		_set_status("没有可删的牌组文件", UiTheme.WARN)
		return
	var gone := _path.get_file()
	var err := CardLib.delete_deck(_path)
	if err != "":
		_set_status("删除失败：" + err, UiTheme.ERR)
		return
	_path = ""
	_load_all()
	_dirty = false
	_refresh_all()
	_set_status("已删除 " + gone, UiTheme.OK)


## 保存。返回 "" = 成功；否则错误信息（调用方 _on_save_as 需要知道失败）
func _save() -> String:
	if _path == "":
		_set_status("先「新建牌组」或用下拉选一套已有的", UiTheme.ERR)
		return "no path"
	var payload := {
		"name": str(_deck.get("name", "")),
		"hq": str(_deck.get("hq", "")),
		"cards": _deck.get("cards", []),
	}
	var err := CardLib.save_deck(_path, payload)
	if err != "":
		_set_status("保存失败：" + err, UiTheme.ERR)
		_errors.text = err
		return err
	_dirty = false
	_decks = CardLib.list_deck_paths()
	_refresh_deck_pick()
	_refresh_validation()
	_set_status("已保存 " + _path.get_file(), UiTheme.OK)
	return ""


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.ctrl_pressed:
		if event.keycode == KEY_S:
			_save()
			accept_event()


# ================================================================ 截图 / 自检

func _handle_shot_mode() -> void:
	var path := ""
	for raw in OS.get_cmdline_user_args():
		var a := str(raw)
		if a.begins_with("--shot="):
			path = a.substr(7)
	if path == "":
		return
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var err := img.save_png(path)
	if err == OK:
		print("SHOT ok ", path, " ", img.get_width(), "x", img.get_height())
		get_tree().quit(0)
	else:
		printerr("SHOT failed err=", err)
		get_tree().quit(1)


var _st_checks := 0
var _st_fails := 0


func _st(cond: bool, msg: String) -> void:
	_st_checks += 1
	if cond:
		print("  [ok] " + msg)
	else:
		_st_fails += 1
		printerr("  [FAIL] " + msg)


func _handle_selftest() -> bool:
	var want := false
	for raw in OS.get_cmdline_user_args():
		if str(raw) == "--selftest":
			want = true
	if not want:
		return false
	_run_selftest()
	return true


func _run_selftest() -> void:
	print("========== 牌组构筑 自检 ==========")
	var bak_player := FileAccess.get_file_as_string("res://data/decks/player_deck.json")
	_st(bak_player.length() > 0, "起步：能读到 player_deck.json 原文（%d 字节）" % bak_player.length())

	# ---- 0. 载入
	_st(_decks.size() >= 2, "扫到 %d 个牌组文件" % _decks.size())
	_st(not _cards.is_empty(), "卡池有 %d 张卡" % _cards.size())
	_st(_hqs.size() >= 1, "总部表有 %d 张" % _hqs.size())
	_st(_deck_pick.item_count == _decks.size(), "顶部下拉列出 %d 个牌组" % _deck_pick.item_count)
	_st(_hq_pick.item_count == _hqs.size(), "总部下拉列出 %d 张" % _hq_pick.item_count)

	# ---- 1. 载入默认玩家牌组：39 张 + 总部
	_path = "res://data/decks/player_deck.json"
	_deck = _read_current()
	_refresh_all()
	_st(_total_of(_deck["cards"]) == CardLib.DECK_SIZE,
		"player_deck 正好 %d 张（实际 %d）" % [CardLib.DECK_SIZE, _total_of(_deck["cards"])])
	_st(str(_deck.get("hq", "")) != "", "player_deck 选了总部（%s）" % str(_deck.get("hq", "")))
	_st(_save_btn.disabled == false, "合法牌组 → 保存按钮可用")
	_st(_deck_rows.get_child_count() == (_deck["cards"] as Array).size(),
		"牌组行数 = 卡种数（%d）" % _deck_rows.get_child_count())

	# ---- 2. 卡池筛选
	_filter.text = "footman"
	_refresh_pool()
	_st(_pool_ids.has("footman") and _pool_ids.size() == 1, "按 footman 筛选 → 只剩 1 张")
	_filter.text = ""
	_refresh_pool()
	_st(_pool_ids.size() > 5, "清空筛选 → 卡池恢复 %d 张" % _pool_ids.size())

	# ---- 3~5 用的卡从当前牌组里挑，别写死 id（牌组内容是生成的，会变）
	var probe := ""
	for row in _deck["cards"]:
		var cid := str(row.get("id", ""))
		var lim := _limit_of(cid)
		if int(row.get("count", 0)) < lim and int(row.get("count", 0)) >= 1:
			probe = cid
			break
	_st(probe != "", "找到一张还没到上限的卡（%s）" % probe)

	# ---- 3. 加减张数
	if probe != "":
		var before := _count_of(probe)
		_st(before >= 1, "%s 当前 %d 张（可以减）" % [probe, before])
		_change_count(probe, 1)
		_st(_count_of(probe) == before + 1, "%s +1 → %d" % [probe, _count_of(probe)])
		_change_count(probe, -1)
		_st(_count_of(probe) == before, "%s -1 → 回到 %d" % [probe, _count_of(probe)])

	# ---- 4. 到上限的卡加不进去（挑一张已经等于自己 limit 的卡）
	var capped_id := ""
	for row in _deck["cards"]:
		var cid2 := str(row.get("id", ""))
		if int(row.get("count", 0)) >= _limit_of(cid2):
			capped_id = cid2
			break
	if capped_id == "":
		# 牌组里没有满的卡：先把某张加满，再验
		for row in _deck["cards"]:
			var cid3 := str(row.get("id", ""))
			while _count_of(cid3) < _limit_of(cid3):
				_change_count(cid3, 1)
			capped_id = cid3
			break
	var capped := _count_of(capped_id)
	_change_count(capped_id, 1)
	_st(_count_of(capped_id) == capped,
		"%s 已到 limit %d → 再加还是 %d" % [capped_id, _limit_of(capped_id), _count_of(capped_id)])
	_st(_status.text.contains("最多"), "状态栏提示上限（%s）" % _status.text)
	# 把刚才为了造「满」而多加的张数还原，免得影响后面的总张数断言
	while _total_of(_deck["cards"]) > CardLib.DECK_SIZE:
		for row in _deck["cards"]:
			var cid4 := str(row.get("id", ""))
			if _count_of(cid4) > 1:
				_change_count(cid4, -1)
				break

	# ---- 5. 删一种卡 → 总张数不足 → 保存被拦；补回来 → 恢复
	var victim := ""
	for row in _deck["cards"]:
		if int(row.get("count", 0)) >= 1:
			victim = str(row.get("id", ""))
			break
	var victim_n := _count_of(victim)
	_remove_card(victim)
	_st(_count_of(victim) == 0, "移除 %s 成功" % victim)
	_st(_save_btn.disabled, "总张数 %d ≠ %d → 保存被拦" % [_total_of(_deck["cards"]), CardLib.DECK_SIZE])
	for i in range(victim_n):
		_change_count(victim, 1)
	_st(_count_of(victim) == victim_n, "%s 加回 %d 张" % [victim, _count_of(victim)])
	_st(not _save_btn.disabled, "恢复 %d 张 → 保存按钮可用" % _total_of(_deck["cards"]))

	# ---- 6. 换总部 → 保存 → 文件里真的变了
	var old_hq := str(_deck.get("hq", ""))
	var ids: Array = _hq_pick.get_meta("values", [])
	if ids.size() >= 2:
		var pick_i := 1 if str(ids[0]) == old_hq else 0
		_hq_pick.select(pick_i)
		_on_hq_changed(pick_i)
		_st(str(_deck.get("hq", "")) == str(ids[pick_i]), "换总部 → %s" % str(_deck.get("hq", "")))
		var err := _save()
		_st(err == "", "保存成功（%s）" % err)
		var back := CardLib.read_deck("res://data/decks/player_deck.json")
		_st(str(back.get("hq", "")) == str(ids[pick_i]), "落盘后 hq = %s" % str(back.get("hq", "")))
		_st(int(back["total"]) == CardLib.DECK_SIZE, "落盘后仍是 %d 张" % int(back["total"]))

	# ---- 收尾：还原 player_deck.json
	var werr := CardLib.write_text("res://data/decks/player_deck.json", bak_player)
	_st(werr == "", "还原 player_deck.json（%s）" % werr)
	_deck = _read_current()
	_refresh_all()
	_st(str(_deck.get("hq", "")) == old_hq, "还原后 hq 回到 %s" % old_hq)

	print("------------------------------------")
	if _st_checks != SELFTEST_CHECKS:
		printerr("[FAIL] 覆盖不完整：实际 %d 项，SELFTEST_CHECKS = %d" % [_st_checks, SELFTEST_CHECKS])
		_st_fails += 1
	if _st_fails == 0:
		print("共 %d 项检查，失败 0 项" % _st_checks)
		print("PASS")
		get_tree().quit(0)
	else:
		printerr("共 %d 项检查，失败 %d 项" % [_st_checks, _st_fails])
		printerr("FAIL")
		get_tree().quit(1)
