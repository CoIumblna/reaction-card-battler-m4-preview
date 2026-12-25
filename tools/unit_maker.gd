extends Control
## 卡牌制作工具（单位卡 / 指令卡 / 词条）—— M4 界面基座的第一块砖。
##
## 启动：
##   直接双击 tools\unit_maker.bat
##   或  godot --path . tools/unit_maker.tscn
##
## 想批量验证界面有没有画对（CI / 我自己核对时用）：
##   godot --path . tools/unit_maker.tscn -- --shot=G:/tmp/maker.png --shot-frames=8
##
## 【2026-12-02 重构：从「单位卡编辑器」升级成「卡牌制作器」】
##
##   旧版把「有哪些字段」硬编码在三个函数 + 13 个成员变量里：加字段要改 4 处，
##   加卡型等于重写整个文件。现在**界面不认识任何具体字段**：
##
##       创建控件 = 遍历 doc.fields 造      （_rebuild_form）
##       读控件   = 遍历 doc.fields 读      （_form_to_entry）
##       填控件   = 遍历 doc.fields 填      （_entry_to_form）
##
##   于是加东西只需要动 tools/maker_schema.gd 一个文件：
##     · 加一个字段        → 在字段表里加一行字典
##     · 加一种卡型        → 在 documents() 里加一个字典
##     · 加一整张新表      → 同上（比如状态 / 遗物 / 事件；preview 选 "text" 就行）
##   本文件永远不用再改。
##
##   三个页签的差别全部由数据描述（见 maker_schema.gd 顶部注释）：
##     单位卡 / 指令卡  → 同一份 cards.json 的同一个 cards 数组，靠 filter 区分 type
##     词条            → data/tables/keywords.json 的 keywords 数组
##
## 它做什么：
##   左栏选条目 → 中栏预览 → 右栏改字段 → Ctrl+S 写回 JSON
##   新增 / 覆盖 / 改名 / 删除 四种写回，全部走 tools/card_lib.gd（唯一格式入口）
##
## 它与 M4 的关系（这是关键设计）：
##   单位卡预览用的是 src/ui/card_view.gd —— M4 手牌区将来显示的就是同一个组件。
##   所以在这里调好的「卡面长相」，M4 里不用重做；反过来 M4 改了卡面，这里立刻跟着变。
##   配色与字体来自 src/ui/ui_theme.gd，也只有一份。
##   （指令卡 / 词条现在用文字预览：CardView 还只有单位卡版式，那属于 M4 的活。）
##
## 它不做什么：不参战、不校验平衡、不碰 decks/*.json。

const LIST_W := 220
const FORM_W := 320
const PREVIEW_W := 200

const BASE_TITLE := "卡牌制作工具"

# ---- 注册表与数据
var _docs: Array = []                 # MakerSchema.documents()
var _doc: Dictionary = {}             # 当前页签的文档描述
var _tables: Dictionary = {}          # 路径 → 条目数组（一次性读，切页签不重读）
var _entry_ids: Array[String] = []    # 当前页签列表里显示的 id
var _original_id := ""                # 载入时的 id（判断「覆盖」还是「改名」）
var _is_new := true
var _dirty := false
var _saving := false                  # 防止保存过程中的信号回调把状态弄乱
var _widgets: Dictionary = {}         # 字段 key → 控件（含 multi 的容器）

## 牌组页签专用（layout == "deck"）。牌组不是「表里的一项」，而是一个独立文件，
## 所以它不走 _widgets 那套字段表，而是自己一套控件 + 自己一条读写路径。
var _deck_paths: Array[String] = []   # data/decks/*.json
var _deck_path := ""                  # 当前编辑的牌组文件
var _deck_name: LineEdit
var _deck_hq: OptionButton
var _deck_rows: VBoxContainer
var _deck_total: Label

# ---- 左栏
var _doc_pick: OptionButton
var _list: ItemList
var _filter: LineEdit
# ---- 中栏
var _preview_card: CardView
var _preview_text_root: VBoxContainer
var _pt_title: Label
var _pt_meta: Label
var _pt_body: Label
var _pt_foot: Label
var _pt_refs: Label
var _preview_holder: CenterContainer
# ---- 右栏表单
var _form_box: VBoxContainer
# ---- 底部
var _status: Label
var _errors: RichTextLabel
var _save_btn: Button

# ---- 自然语言效果输入区（第三十二轮；只对带 abilities 字段的文档建：单位卡 / 总部卡）
var _nl_edit: TextEdit
var _nl_name: LineEdit
var _nl_status: Label
var _nl_btn: Button


func _ready() -> void:
	theme = UiTheme.make_theme()
	get_window().title = BASE_TITLE
	_docs = MakerSchema.documents()
	_doc = _docs[0] if not _docs.is_empty() else {}
	_build_ui()
	_reload()
	if not _handle_selftest():
		_handle_shot_mode()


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

	outer.add_child(_build_header())

	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(body)

	body.add_child(_build_left())
	body.add_child(_build_center())
	body.add_child(_build_right())

	outer.add_child(_build_footer())


func _build_header() -> Control:
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)

	head.add_child(UiTheme.label("卡牌制作", UiTheme.FONT_XL, UiTheme.TEXT))

	_doc_pick = OptionButton.new()
	for d in _docs:
		_doc_pick.add_item(str(d.get("label", d.get("id", ""))))
	_doc_pick.selected = 0
	_doc_pick.item_selected.connect(_on_doc_changed)
	head.add_child(_doc_pick)

	head.add_child(UiTheme.label(
		"左栏选条目 → 中栏预览 → 右栏改字段 → Ctrl+S 保存",
		UiTheme.FONT_SM, UiTheme.TEXT_DIM
	))

	var spring := Control.new()
	spring.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spring)

	var reload := Button.new()
	reload.text = "重新读取"
	reload.pressed.connect(_on_reload_pressed)
	head.add_child(reload)
	return head


func _build_left() -> Control:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(LIST_W, 0)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	panel.add_child(box)

	box.add_child(UiTheme.label("条目列表", UiTheme.FONT_MD, UiTheme.TEXT_DIM))

	_filter = LineEdit.new()
	_filter.placeholder_text = "按 id / 名字筛选"
	_filter.text_changed.connect(_on_filter_changed)
	box.add_child(_filter)

	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(_on_list_selected)
	box.add_child(_list)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 6)
	box.add_child(btn_row)

	var add := Button.new()
	add.text = "新建"
	add.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add.pressed.connect(_on_new_pressed)
	btn_row.add_child(add)

	var dup := Button.new()
	dup.text = "复制"
	dup.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dup.pressed.connect(_on_duplicate_pressed)
	btn_row.add_child(dup)

	var del := Button.new()
	del.text = "删除"
	del.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	del.pressed.connect(_on_delete_pressed)
	btn_row.add_child(del)

	return panel


func _build_center() -> Control:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(PREVIEW_W + 40, 0)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)

	box.add_child(UiTheme.label("预览", UiTheme.FONT_MD, UiTheme.TEXT_DIM))

	_preview_holder = CenterContainer.new()
	_preview_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(_preview_holder)

	# 单位卡：真·卡面组件（与 M4 手牌同一份）
	_preview_card = CardView.new()
	_preview_holder.add_child(_preview_card)

	# 指令卡 / 词条：文字摘要（CardView 目前只有单位卡版式）
	_preview_text_root = VBoxContainer.new()
	_preview_text_root.add_theme_constant_override("separation", 6)
	_preview_text_root.custom_minimum_size = Vector2(PREVIEW_W, 0)
	_preview_text_root.visible = false
	_preview_holder.add_child(_preview_text_root)

	var pt_panel := PanelContainer.new()
	pt_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_preview_text_root.add_child(pt_panel)
	var pt_box := VBoxContainer.new()
	pt_box.add_theme_constant_override("separation", 6)
	pt_panel.add_child(pt_box)
	_pt_title = UiTheme.label("", UiTheme.FONT_LG, UiTheme.TEXT)
	_pt_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pt_title.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	pt_box.add_child(_pt_title)
	_pt_meta = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	_pt_meta.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pt_box.add_child(_pt_meta)
	pt_box.add_child(HSeparator.new())
	_pt_body = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT)
	_pt_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pt_body.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	pt_box.add_child(_pt_body)
	_pt_foot = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	_pt_foot.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pt_foot.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	pt_box.add_child(_pt_foot)

	box.add_child(UiTheme.label("保存后 M4 手牌区显示的就是这个样子", UiTheme.FONT_SM, UiTheme.TEXT_DIM))

	# 「谁在用」：删/改之前先知道会波及谁（多表联动的唯一防线）
	var refs_title := UiTheme.label("谁在用", UiTheme.FONT_MD, UiTheme.TEXT_DIM)
	box.add_child(refs_title)
	_pt_refs = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	_pt_refs.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_pt_refs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(_pt_refs)

	return panel


func _build_right() -> Control:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(FORM_W, 0)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)

	# 表单内容是**每次切页签整个重建**的（见 _rebuild_form），
	# 所以这里只留一个空容器，字段表来自 maker_schema.gd。
	_form_box = VBoxContainer.new()
	_form_box.add_theme_constant_override("separation", 7)
	_form_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_form_box)

	return panel


func _build_footer() -> Control:
	var foot := VBoxContainer.new()
	foot.add_theme_constant_override("separation", 6)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	foot.add_child(row)

	_save_btn = Button.new()
	_save_btn.text = "保存（Ctrl+S）"
	_save_btn.pressed.connect(_on_save_pressed)
	row.add_child(_save_btn)

	_status = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_status)

	_errors = RichTextLabel.new()
	_errors.bbcode_enabled = true
	_errors.fit_content = true
	_errors.custom_minimum_size = Vector2(0, 46)
	_errors.scroll_active = false
	foot.add_child(_errors)

	return foot


# ================================================================ 表单（由字段表驱动，本文件不认识任何具体字段）

## 按当前 doc.fields 重建整个右栏。
func _rebuild_form() -> void:
	for c in _form_box.get_children():
		_form_box.remove_child(c)
		c.queue_free()
	_widgets.clear()

	if _doc.is_empty():
		return

	if str(_doc.get("layout", MakerSchema.LAYOUT_FORM)) == MakerSchema.LAYOUT_DECK:
		_build_deck_form()
		return

	_form_box.add_child(UiTheme.label("字段", UiTheme.FONT_MD, UiTheme.TEXT_DIM))
	var hint := UiTheme.label(str(_doc.get("hint", "")), UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	hint.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_form_box.add_child(hint)

	# 【第三十二轮】带 abilities 字段的文档（单位卡 / 总部卡）：顶部放「自然语言效果」输入区。
	# 放最上面（不是字段列表下面）—— abilities 的上千个多选框会把下面挤很远。
	if _has_field("abilities"):
		_form_box.add_child(_build_nl_box())

	var forced: Dictionary = _doc.get("forced", {})
	for f in _doc.get("fields", []):
		var key := str(f.get("key", ""))
		if key == "":
			continue
		if forced.has(key):
			# 类型这类固定值：只读展示，不造控件（保存时由 forced 写回）
			_form_box.add_child(UiTheme.label(str(f.get("label", key)), UiTheme.FONT_SM, UiTheme.TEXT_DIM))
			_form_box.add_child(UiTheme.label("固定为 " + str(forced[key]), UiTheme.FONT_SM, UiTheme.TEXT_DIM))
			continue
		var w := _make_widget(f)
		if w == null:
			continue
		_form_box.add_child(UiTheme.label(str(f.get("label", key)), UiTheme.FONT_SM, UiTheme.TEXT_DIM))
		_form_box.add_child(w)
		var sub := str(f.get("hint", ""))
		if sub != "":
			var l := UiTheme.label(sub, UiTheme.FONT_SM, UiTheme.TEXT_DIM)
			l.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
			_form_box.add_child(l)

	var spring := Control.new()
	spring.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_form_box.add_child(spring)
	_form_box.add_child(UiTheme.label("改动后按 Ctrl+S 保存", UiTheme.FONT_SM, UiTheme.TEXT_DIM))


# ================================================================ 自然语言效果（第三十二轮）

## 当前文档有没有某个字段（字段表驱动，别去认「unit / hq」这种文档名）。
func _has_field(key: String) -> bool:
	for f in _doc.get("fields", []):
		if str(f.get("key", "")) == key:
			return true
	return false


func _build_nl_box() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	box.add_child(UiTheme.label("自然语言技能效果（EffectNL）", UiTheme.FONT_MD, UiTheme.TEXT))
	var hint := UiTheme.label(
		"一行一条。例：部署：对 1 个敌方单位造成 2 点火元素伤害｜被动：全体友军攻击力 +1｜" +
		"回合开始：抽 1 张牌；获得 1 点指挥点｜主动（2 点）：恢复 1 个友军单位 3 点生命。" +
		" 点按钮 → 自动生成特效条目写进 effects.json，并挂到这张卡的 abilities 上。" +
		" 完整语法见 docs/自然语言特效规范.md。",
		UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	hint.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	box.add_child(hint)

	_nl_edit = TextEdit.new()
	_nl_edit.custom_minimum_size = Vector2(0, 84)
	_nl_edit.placeholder_text = "部署：对 1 个敌方单位造成 2 点火元素伤害"
	box.add_child(_nl_edit)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	_nl_name = LineEdit.new()
	_nl_name.placeholder_text = "技能名（留空 = 自动起名）"
	_nl_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_nl_name)
	_nl_btn = Button.new()
	_nl_btn.text = "解析并应用到卡牌"
	_nl_btn.pressed.connect(_on_nl_apply)
	row.add_child(_nl_btn)
	box.add_child(row)

	_nl_status = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	_nl_status.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	box.add_child(_nl_status)
	return box


func _set_nl_status(text: String, color: Color) -> void:
	if _nl_status == null or not is_instance_valid(_nl_status):
		_set_status(text, color)
		return
	_nl_status.text = text
	_nl_status.add_theme_color_override("font_color", color)


## 把新特效 id 勾进 abilities 的复选框区（没有这一项就补一个 CheckBox）。
func _multi_ensure_checked(key: String, value: String, label: String) -> void:
	if not _widgets.has(key):
		return
	var w = _widgets[key]
	if not (w is Control):
		return
	for c in w.get_children():
		if c is CheckBox and str(c.get_meta("value", "")) == value:
			(c as CheckBox).button_pressed = true
			return
	var cb := CheckBox.new()
	cb.text = label
	cb.set_meta("value", value)
	cb.toggled.connect(_on_field_changed)
	cb.button_pressed = true
	(w as Control).add_child(cb)


## 「解析并应用到卡牌」：
##   自然语言 → EffectNL.parse → EffectNL.build_entry（id/名字/desc/desc_en）→
##   CardLib.validate_effect → CardLib.save_entry 写 effects.json →
##   新 id 勾进 abilities 多选框 → _refresh_validation() → _save() 写 cards.json。
func _on_nl_apply() -> void:
	if _nl_edit == null:
		return
	var text := str(_nl_edit.text).strip_edges()
	if text == "":
		_set_nl_status("先在上面写一句规范的自然语言效果，例如：部署：对 1 个敌方单位造成 2 点火元素伤害", UiTheme.ERR)
		return
	var r := EffectNL.parse(text)
	if not bool(r.get("ok", false)):
		var errs0: Array = r.get("errors", [])
		var first := str(errs0[0]) if errs0.size() > 0 else "解析失败"
		_set_nl_status("✗ " + first, UiTheme.ERR)
		return
	var specs: Array = r.get("effects", [])
	var card_id := ""
	if _widgets.has("id") and _widgets["id"] is LineEdit:
		card_id = str((_widgets["id"] as LineEdit).text).strip_edges()
	if card_id == "":
		_set_nl_status("✗ 先把卡牌 id 填上（或先保存这张卡），再应用自然语言效果", UiTheme.ERR)
		return
	var display := str(_nl_name.text).strip_edges()
	var taken: Array = CardLib.known_effect_ids()
	var created: Array = []
	var idx := 1
	for spec in specs:
		var verrs_spec := EffectNL.validate_spec(spec)
		if verrs_spec.size() > 0:
			_set_nl_status("✗ 第 %d 条不合法：%s" % [idx, str(verrs_spec[0])], UiTheme.ERR)
			return
		var nm := display if (display != "" and specs.size() == 1) else ""
		var entry := EffectNL.build_entry(card_id, idx, spec, nm, taken)
		var verrs := CardLib.validate_effect(entry, taken)
		if verrs.size() > 0:
			_set_nl_status("✗ 第 %d 条没过校验：%s" % [idx, str(verrs[0])], UiTheme.ERR)
			return
		var werr := CardLib.save_entry(CardLib.EFFECTS_PATH, "effects", entry, "insert", CardLib.EFFECT_KEY_ORDER)
		if werr != "":
			_set_nl_status("✗ 写 effects.json 失败：%s" % werr, UiTheme.ERR)
			return
		taken.append(str(entry["id"]))
		created.append(entry)
		idx += 1
	for entry in created:
		var trig := str(entry.get("trigger", ""))
		_multi_ensure_checked("abilities", str(entry["id"]),
			"%s（%s）" % [str(entry["name"]), str(CardLib.EFFECT_TRIGGER_NAMES.get(trig, trig))])
	_refresh_validation()
	if _save_btn.disabled:
		_set_nl_status("✗ 特效已写入 effects.json，但这个卡牌还有问题没修好：%s" % _errors.text.strip_edges(), UiTheme.ERR)
		_reload()
		return
	var ids: Array = []
	for entry in created:
		ids.append(str(entry["id"]))
	_save()
	# _save() 里的 _reload() 会重建表单 → _nl_status 已是新控件，重新写一遍消息。
	_set_nl_status("✓ 已应用 %d 条自然语言效果：%s → 写进 effects.json 并挂到 %s 的 abilities，卡牌已保存" % [created.size(), "、".join(ids), card_id], UiTheme.OK)
	_set_status("自然语言效果已应用（%d 条）" % created.size(), UiTheme.OK)


# ================================================================ 牌组页签（layout == "deck"）
## 牌组跟别的页签不同：**一个文件 = 一套牌组**，不是「表里的一项」。
## 所以它不走 fields 字段表，右栏由下面这几个函数专门画。
## 但它依然是数据驱动的：总部下拉来自 hqs.json，卡池来自 cards.json，
## 上限与合法性全靠 CardLib.validate_deck —— 加新卡、加新总部，这里零改动。

func _build_deck_form() -> void:
	_deck_paths = CardLib.list_deck_paths()
	if _deck_paths.is_empty():
		_form_box.add_child(UiTheme.label("data/decks/ 下一个牌组文件都没有", UiTheme.FONT_SM, UiTheme.ERR))
		return
	if _deck_path == "" or not _deck_paths.has(_deck_path):
		_deck_path = _deck_paths[0]

	var deck := CardLib.read_deck(_deck_path)

	_form_box.add_child(UiTheme.label("牌组", UiTheme.FONT_MD, UiTheme.TEXT_DIM))
	var hint := UiTheme.label(str(_doc.get("hint", "")), UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	hint.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_form_box.add_child(hint)

	# 当前编辑哪个文件
	var path_pick := OptionButton.new()
	for p in _deck_paths:
		path_pick.add_item(p.get_file())
		if p == _deck_path:
			path_pick.select(path_pick.item_count - 1)
	path_pick.item_selected.connect(func(i: int):
		if _dirty:
			_set_status("切换牌组，未保存的改动已放弃", UiTheme.WARN)
		_dirty = false
		_deck_path = _deck_paths[i]
		_rebuild_form()
		_refresh_list()
		_refresh_validation())
	_form_box.add_child(UiTheme.label("牌组文件", UiTheme.FONT_SM, UiTheme.TEXT_DIM))
	_form_box.add_child(path_pick)

	# 名字
	_form_box.add_child(UiTheme.label("牌组名（随便写，只给人看）", UiTheme.FONT_SM, UiTheme.TEXT_DIM))
	_deck_name = LineEdit.new()
	_deck_name.text = str(deck.get("name", ""))
	_deck_name.text_changed.connect(func(_t: String): _on_field_changed())
	_form_box.add_child(_deck_name)

	# 总部
	_form_box.add_child(UiTheme.label("总部卡（开局自动部署到己方支援线 0 号格，不进牌库）", UiTheme.FONT_SM, UiTheme.TEXT_DIM))
	_deck_hq = OptionButton.new()
	var hq_ids: Array = []
	for h in CardLib.hq_catalog():
		if typeof(h) != TYPE_DICTIONARY:
			continue
		hq_ids.append(str(h.get("id", "")))
		_deck_hq.add_item("%s  (%s)" % [str(h.get("name", "")), str(h.get("id", ""))])
	_deck_hq.set_meta("values", hq_ids)
	var cur_hq := str(deck.get("hq", ""))
	var hi := hq_ids.find(cur_hq)
	_deck_hq.select(hi if hi >= 0 else 0)
	_deck_hq.item_selected.connect(func(_i: int): _on_field_changed())
	_form_box.add_child(_deck_hq)

	# 卡表
	_form_box.add_child(HSeparator.new())
	_deck_total = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT_DIM)
	_form_box.add_child(_deck_total)
	_deck_rows = VBoxContainer.new()
	_deck_rows.add_theme_constant_override("separation", 4)
	_form_box.add_child(_deck_rows)
	for line in deck.get("lines", []):
		if typeof(line) == TYPE_DICTIONARY:
			_deck_add_row(str(line.get("id", "")), int(line.get("count", 1)))

	var add := Button.new()
	add.text = "＋ 加一种卡"
	add.pressed.connect(func():
		_deck_add_row("", 1)
		_on_field_changed())
	_form_box.add_child(add)

	var spring := Control.new()
	spring.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_form_box.add_child(spring)
	_form_box.add_child(UiTheme.label("改动后按 Ctrl+S 保存", UiTheme.FONT_SM, UiTheme.TEXT_DIM))
	_deck_refresh_total()


## 牌组里的一行：卡下拉 + 张数 + 删除
func _deck_add_row(card_id: String, count: int) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)

	var pick := OptionButton.new()
	var ids: Array = []
	for c in _all_cards():
		var ct := str(c.get("type", ""))
		# 场地牌（type=field）也是能放进牌组的卡，别漏掉。
		if ct != "unit" and ct != "order" and ct != "field":
			continue
		ids.append(str(c.get("id", "")))
		var lim := int(c.get("limit", CardLib.DEFAULT_LIMIT))
		pick.add_item("%s ×%d上限" % [str(c.get("name", "")), lim])
	pick.set_meta("values", ids)
	var idx := ids.find(card_id)
	pick.select(idx if idx >= 0 else 0)
	pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pick.item_selected.connect(func(_i: int): _on_field_changed())
	row.add_child(pick)

	var cnt := SpinBox.new()
	cnt.min_value = 1
	cnt.max_value = 39
	cnt.step = 1
	cnt.value = max(1, count)
	cnt.custom_minimum_size = Vector2(70, 0)
	cnt.value_changed.connect(func(_v: float): _on_field_changed())
	row.add_child(cnt)

	var del := Button.new()
	del.text = "✕"
	del.tooltip_text = "从牌组里去掉这种卡"
	del.pressed.connect(func():
		_deck_rows.remove_child(row)
		row.queue_free()
		_on_field_changed())
	row.add_child(del)

	_deck_rows.add_child(row)


## 读牌组表单 → {name, hq, cards}
func _deck_read() -> Dictionary:
	var lines: Array = []
	if _deck_rows != null:
		for row in _deck_rows.get_children():
			if not (row is HBoxContainer):
				continue
			var kids := row.get_children()
			if kids.size() < 3:
				continue
			var pick: OptionButton = kids[0]
			var ids: Array = pick.get_meta("values", [])
			var i := int(pick.selected)
			var id := str(ids[i]) if i >= 0 and i < ids.size() else ""
			if id == "":
				continue
			lines.append({"id": id, "count": int((kids[1] as SpinBox).value)})
	var hq_ids: Array = _deck_hq.get_meta("values", []) if _deck_hq != null else []
	var hi := int(_deck_hq.selected) if _deck_hq != null else -1
	return {
		"name": _deck_name.text.strip_edges() if _deck_name != null else "",
		"hq": str(hq_ids[hi]) if hi >= 0 and hi < hq_ids.size() else "",
		"cards": lines,
	}


func _deck_refresh_total() -> void:
	if _deck_total == null or not is_instance_valid(_deck_total):
		return
	var d := _deck_read()
	var total := CardLib.deck_total(d.get("cards", []) as Array)
	if total == CardLib.DECK_SIZE:
		_deck_total.text = "共 %d 张（正好 %d）+ 1 张总部 ✓" % [total, CardLib.DECK_SIZE]
		_deck_total.add_theme_color_override("font_color", UiTheme.OK)
	else:
		_deck_total.text = "共 %d 张，需要 %d 张 + 1 张总部（还差 %d）" % [
			total, CardLib.DECK_SIZE, CardLib.DECK_SIZE - total]
		_deck_total.add_theme_color_override("font_color", UiTheme.WARN)


## 当前页签所有卡（cards.json 的 cards 数组）
func _all_cards() -> Array:
	var p := CardLib.CARDS_PATH
	if _tables.has(p):
		return _tables[p]
	var r := CardLib.read(p)
	return r["cards"] if bool(r["ok"]) else []


## 牌组保存（Ctrl+S 走这里）
func _save_deck() -> void:
	var d := _deck_read()
	var errs := CardLib.validate_deck(str(d["name"]), str(d["hq"]), d["cards"] as Array)
	if not errs.is_empty():
		_errors.text = "[color=#ff6b66]%s[/color]" % "\n".join(errs)
		_save_btn.disabled = true
		_set_status("牌组校验没通过", UiTheme.ERR)
		return
	var err := CardLib.save_deck(_deck_path, d)
	if err != "":
		_set_status("保存失败：" + err, UiTheme.ERR)
		_errors.text = "[color=#ff6b66]%s[/color]" % err
		return
	_dirty = false
	_set_status("已保存 " + _deck_path.get_file(), UiTheme.OK)
	_rebuild_form()
	_refresh_validation()


## 按字段描述造一个控件。**加新控件类型只需在这里加一个 match 分支。**
func _make_widget(f: Dictionary) -> Control:
	var key := str(f.get("key", ""))
	var widget := str(f.get("widget", MakerSchema.W_TEXT))

	match widget:
		MakerSchema.W_TEXT:
			var le := LineEdit.new()
			le.text_changed.connect(_on_field_changed)
			_widgets[key] = le
			return le

		MakerSchema.W_INT:
			var sb := SpinBox.new()
			sb.min_value = float(f.get("min", 0))
			sb.max_value = float(f.get("max", 99))
			sb.step = 1
			sb.value_changed.connect(_on_field_changed)
			_widgets[key] = sb
			return sb

		MakerSchema.W_FLOAT:
			if bool(f.get("optional", false)):
				# 可选小数：用文本框，留空 = 不写进 JSON（SpinBox 表达不了「空」）
				var le2 := LineEdit.new()
				le2.placeholder_text = "留空 = 不写这个字段"
				le2.text_changed.connect(_on_field_changed)
				_widgets[key] = le2
				return le2
			var sb2 := SpinBox.new()
			sb2.min_value = float(f.get("min", 0.0))
			sb2.max_value = float(f.get("max", 99.0))
			sb2.step = 0.5
			sb2.value_changed.connect(_on_field_changed)
			_widgets[key] = sb2
			return sb2

		MakerSchema.W_CHOICE:
			var ob := OptionButton.new()
			var opts := _resolve_options(f.get("options", []))
			# 可选下拉：第一个选项是「不写这个字段」（值 = 空串），
			# 用来表达「这一项跟我没关系」（比如 stat 只对 stat_mod 有意义）。
			if bool(f.get("optional", false)):
				ob.add_item("（不写）")
				ob.set_meta("values", [""] + opts["values"])
				for i in range(opts["values"].size()):
					ob.add_item(str(opts["labels"][i]))
			else:
				for i in range(opts["values"].size()):
					ob.add_item(str(opts["labels"][i]))
				ob.set_meta("values", opts["values"])
			ob.item_selected.connect(_on_field_changed)
			_widgets[key] = ob
			return ob

		MakerSchema.W_MULTI:
			var box := HBoxContainer.new()
			box.add_theme_constant_override("separation", 12)
			var opts2 := _resolve_options(f.get("options", []))
			var boxes: Array = []
			for i in range(opts2["values"].size()):
				var cb := CheckBox.new()
				cb.text = str(opts2["labels"][i])
				cb.set_meta("value", str(opts2["values"][i]))
				cb.toggled.connect(_on_field_changed)
				box.add_child(cb)
				boxes.append(cb)
			# multi 存的是「容器」，读值时遍历里面的 CheckBox
			box.set_meta("kind", "multi")
			_widgets[key] = box
			return box

		MakerSchema.W_BOOL:
			var cb2 := CheckBox.new()
			cb2.text = "启用"
			cb2.toggled.connect(_on_field_changed)
			_widgets[key] = cb2
			return cb2

		MakerSchema.W_AURAS:
			var vbox := VBoxContainer.new()
			vbox.add_theme_constant_override("separation", 4)
			vbox.set_meta("kind", "auras")
			var rows := VBoxContainer.new()
			rows.name = "Rows"
			rows.add_theme_constant_override("separation", 4)
			vbox.add_child(rows)
			var add := Button.new()
			add.text = "＋ 加一个盾槽"
			add.pressed.connect(func(): _auras_add_row(vbox, {}))
			vbox.add_child(add)
			_widgets[key] = vbox
			return vbox

		_:
			return null


## 往元素盾编辑器里加一行 {element, amount, duration, innate}
func _auras_add_row(holder: VBoxContainer, slot: Dictionary) -> void:
	var rows: VBoxContainer = holder.get_node("Rows")
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)

	var el := OptionButton.new()
	var opts := _resolve_options(MakerSchema.SRC_ELEMENTS)
	for i in range(opts["values"].size()):
		el.add_item(str(opts["labels"][i]))
	el.set_meta("values", opts["values"])
	var want := str(slot.get("element", "water"))
	var idx := (opts["values"] as Array).find(want)
	el.select(idx if idx >= 0 else 0)
	el.item_selected.connect(_on_field_changed)
	row.add_child(el)

	var amt := SpinBox.new()
	amt.min_value = 0.5
	amt.max_value = 20.0
	amt.step = 0.5
	amt.value = float(slot.get("amount", 8.0))
	amt.value_changed.connect(_on_field_changed)
	row.add_child(amt)

	var dur := SpinBox.new()
	dur.min_value = 0
	dur.max_value = 9
	dur.step = 1
	dur.value = int(slot.get("duration", 0))
	dur.value_changed.connect(_on_field_changed)
	dur.tooltip_text = "固有盾写 0（盾靠 3 回合重生，不靠倒计时）"
	row.add_child(dur)

	var innate := CheckBox.new()
	innate.text = "固有"
	innate.button_pressed = bool(slot.get("innate", true))
	innate.toggled.connect(_on_field_changed)
	row.add_child(innate)

	var del := Button.new()
	del.text = "✕"
	del.tooltip_text = "删掉这个盾槽"
	del.pressed.connect(func():
		holder.get_node("Rows").remove_child(row)
		row.queue_free()
		_on_field_changed())
	row.add_child(del)

	rows.add_child(row)


## 读元素盾编辑器 → [{element, amount, duration(, innate)}]
func _auras_read(holder: VBoxContainer) -> Array:
	var out: Array = []
	for row in holder.get_node("Rows").get_children():
		if not (row is HBoxContainer):
			continue
		var kids := row.get_children()
		if kids.size() < 4:
			continue
		var el: OptionButton = kids[0]
		var vals: Array = el.get_meta("values", [])
		var i := int(el.selected)
		var element := str(vals[i]) if i >= 0 and i < vals.size() else "water"
		var slot := {
			"element": element,
			"amount": float((kids[1] as SpinBox).value),
			"duration": int((kids[2] as SpinBox).value),
		}
		if (kids[3] as CheckBox).button_pressed:
			slot["innate"] = true
		out.append(slot)
	return out


## 把选项来源名变成 { values: [值], labels: [显示文字] }。
## **加新来源只需在这里加一个分支。**
func _resolve_options(src) -> Dictionary:
	var values: Array = []
	var labels: Array = []

	if typeof(src) == TYPE_ARRAY:
		for v in src:
			values.append(str(v))
			labels.append(str(v))
		return {"values": values, "labels": labels}

	match str(src):
		MakerSchema.SRC_ELEMENTS:
			# 元素选项来自 elements.json —— 在元素页加一条，单位和敌人的下拉立刻就有它
			for e in _element_ids():
				values.append(str(e))
				labels.append(Element.display_name(str(e)))
		MakerSchema.SRC_CARD_ELEMENTS:
			# 卡牌的 element 允许 "none"（无元素伤害），敌人免疫不允许
			values.append("none")
			labels.append(Element.display_name("none"))
			for e in _element_ids():
				values.append(str(e))
				labels.append(Element.display_name(str(e)))
		MakerSchema.SRC_UNIT_CLASSES:
			for c in CardLib.UNIT_CLASSES:
				values.append(str(c))
				labels.append(str(CardLib.UNIT_CLASS_NAMES.get(str(c), str(c))))
		MakerSchema.SRC_CARD_KINDS:
			for k in CardLib.CARD_KINDS:
				values.append(str(k))
				labels.append(str(CardLib.CARD_KIND_NAMES.get(str(k), str(k))))
		MakerSchema.SRC_TARGETS:
			for t in CardLib.TARGETS:
				values.append(str(t))
				labels.append(str(CardLib.TARGET_NAMES.get(str(t), str(t))))
		MakerSchema.SRC_ELEMENT_KINDS:
			for k in CardLib.ELEMENT_KINDS:
				values.append(str(k))
				labels.append(str(k))
		MakerSchema.SRC_KEYWORDS:
			# 词条选项来自 keywords.json —— 在词条页加一条新词条，单位卡页的下拉立刻就有它
			for kw in _keyword_entries():
				values.append(str(kw.get("id", "")))
				labels.append(str(kw.get("name", kw.get("id", ""))))
		MakerSchema.SRC_EFFECTS:
			# 特效选项来自 effects.json —— 在特效页加一条，单位卡/总部卡的 abilities 立刻可选
			for eff in CardLib.effect_catalog():
				var eid := str(eff.get("id", ""))
				var enm := str(eff.get("name", eid))
				var etrig := str(eff.get("trigger", ""))
				values.append(eid)
				labels.append("%s（%s）" % [enm, str(CardLib.EFFECT_TRIGGER_NAMES.get(etrig, etrig))])
		MakerSchema.SRC_HQS:
			for h in CardLib.hq_catalog():
				values.append(str(h.get("id", "")))
				labels.append(str(h.get("name", h.get("id", ""))))
		MakerSchema.SRC_RARITIES:
			# 稀有度选项来自 CardLib.RARITY_ORDER —— 顺序即稀有度高低
			for r in CardLib.RARITY_ORDER:
				values.append(str(r))
				labels.append(str(CardLib.RARITY_NAMES.get(str(r), str(r))))
		MakerSchema.SRC_EFFECT_TRIGGERS:
			for t in CardLib.EFFECT_TRIGGERS:
				values.append(str(t))
				labels.append(str(CardLib.EFFECT_TRIGGER_NAMES.get(str(t), str(t))))
		MakerSchema.SRC_EFFECT_SCOPES:
			for s in CardLib.EFFECT_SCOPES:
				values.append(str(s))
				labels.append(str(CardLib.EFFECT_SCOPE_NAMES.get(str(s), str(s))))
		MakerSchema.SRC_EFFECT_KINDS:
			for k in CardLib.EFFECT_KINDS:
				values.append(str(k))
				labels.append(str(CardLib.EFFECT_KIND_NAMES.get(str(k), str(k))))
		MakerSchema.SRC_CARD_IDS:
			for c in _all_cards():
				values.append(str(c.get("id", "")))
				labels.append("%s（%s）" % [str(c.get("name", "")), str(c.get("id", ""))])

	return {"values": values, "labels": labels}


func _keyword_entries() -> Array:
	var p := CardLib.KEYWORDS_PATH
	if _tables.has(p):
		return _tables[p]
	var r := CardLib.read_table(p, "keywords")
	return r["entries"] if bool(r["ok"]) else []


## 元素 id 清单（表驱动，回落内置常量 + 卡牌专用的 "none"）
func _element_ids() -> Array[String]:
	var out: Array[String] = []
	var p := CardLib.ELEMENTS_PATH
	var entries: Array = _tables[p] if _tables.has(p) else CardLib.element_catalog()
	for e in entries:
		if typeof(e) == TYPE_DICTIONARY:
			var id := str(e.get("id", ""))
			if id != "":
				out.append(id)
	if out.is_empty():
		for e in CardLib.ELEMENTS:
			out.append(str(e))
	return out


# ================================================================ 控件 ↔ 数据（同样只遍历字段表）

func _form_to_entry() -> Dictionary:
	var entry := {}
	for k in _doc.get("forced", {}):
		entry[str(k)] = _doc["forced"][k]

	# 原条目（编辑既有条目时的落盘值）。新建时为空字典。
	var before: Dictionary = {}
	if not _is_new:
		for e in _entries_of(_doc):
			if typeof(e) == TYPE_DICTIONARY and str(e.get("id", "")) == _original_id:
				before = e
				break

	for f in _doc.get("fields", []):
		var key := str(f.get("key", ""))
		if key == "" or entry.has(key):
			continue
		var v = _widget_value(f)
		if v == null:
			continue          # 可选字段留空 → 不写进 JSON
		# omit_if_default：值等于默认值、且原条目本来就没这个键 → 不写。
		# 用途：limit 这类「缺省即合法」的字段，写了就是假 diff（cards.json 里
		# 多数卡本来没有 limit 键，从表单无脑写回会给它们凭空添一行）。
		if bool(f.get("omit_if_default", false)):
			if not before.has(key) and _same_as_default(v, f.get("default", null)):
				continue
		entry[key] = v

	# 【第三十二轮】表单里没有控件的原字段（desc / nation / story / name_en / desc_en / story_en /
	# src / url …）原样保留 —— 否则在制作器里保存一次就会把这些字段抹掉（本轮接自然语言效果时
	# 发现的老账：编辑既有单位卡只改攻击力，保存后 desc/nation 全没了）。
	# 只保留「字段表里没有的键」；字段表有的仍以控件值为准（用户清空就真的清空）。
	var known := {}
	for f in _doc.get("fields", []):
		known[str(f.get("key", ""))] = true
	for k in before:
		if not known.has(str(k)) and not entry.has(str(k)):
			entry[str(k)] = before[k]
	return entry


## 落盘值是否等于默认值（数值按 float 比，避免 4 与 4.0 的差别）
func _same_as_default(v, dflt) -> bool:
	if dflt == null:
		return false
	if typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT:
		return is_equal_approx(float(v), float(dflt))
	return str(v) == str(dflt)


func _widget_value(f: Dictionary):
	var key := str(f.get("key", ""))
	if not _widgets.has(key):
		return null
	var w = _widgets[key]
	match str(f.get("widget", MakerSchema.W_TEXT)):
		MakerSchema.W_TEXT:
			return str(w.text).strip_edges()
		MakerSchema.W_INT:
			return int(w.value)
		MakerSchema.W_FLOAT:
			if bool(f.get("optional", false)):
				var t := str(w.text).strip_edges()
				if t == "":
					return null
				if not t.is_valid_float():
					return 0.0    # 非法输入交给校验报错，别在这里静默改数
				return float(t)
			return float(w.value)
		MakerSchema.W_CHOICE:
			var vals: Array = w.get_meta("values", [])
			var i := int(w.selected)
			var picked := str(vals[i]) if i >= 0 and i < vals.size() else ""
			# 可选下拉选了「（不写）」→ 不写这个键
			if bool(f.get("optional", false)) and picked == "":
				return null
			return picked
		MakerSchema.W_MULTI:
			var picked: Array = []
			for cb in w.get_children():
				if cb is CheckBox and cb.button_pressed:
					picked.append(str(cb.get_meta("value", "")))
			return picked if not picked.is_empty() else null   # 空 → 不写这个键
		MakerSchema.W_BOOL:
			return bool(w.button_pressed)
		MakerSchema.W_AURAS:
			var arr := _auras_read(w)
			return arr if not arr.is_empty() else null   # 空 → 不写 auras 键
	return null


func _entry_to_form(entry: Dictionary) -> void:
	_saving = true
	for f in _doc.get("fields", []):
		var key := str(f.get("key", ""))
		if key == "" or not _widgets.has(key):
			continue
		var v = entry.get(key, f.get("default", null))
		var w = _widgets[key]
		match str(f.get("widget", MakerSchema.W_TEXT)):
			MakerSchema.W_TEXT:
				w.text = "" if v == null else str(v)
			MakerSchema.W_INT:
				w.value = float(int(v)) if v != null else float(f.get("min", 0))
			MakerSchema.W_FLOAT:
				if bool(f.get("optional", false)):
					w.text = "" if v == null else str(v)
				else:
					w.value = float(v) if v != null else float(f.get("min", 0.0))
			MakerSchema.W_CHOICE:
				var vals: Array = w.get_meta("values", [])
				var idx := vals.find(str(v)) if v != null else 0
				w.select(idx if idx >= 0 else 0)
			MakerSchema.W_MULTI:
				var arr: Array = v if typeof(v) == TYPE_ARRAY else ([] if v == null else [v])
				for cb in w.get_children():
					if cb is CheckBox:
						cb.button_pressed = arr.has(str(cb.get_meta("value", "")))
			MakerSchema.W_BOOL:
				w.button_pressed = bool(v) if v != null else false
			MakerSchema.W_AURAS:
				var rows: VBoxContainer = w.get_node("Rows")
				for r in rows.get_children():
					rows.remove_child(r)
					r.queue_free()
				if typeof(v) == TYPE_ARRAY:
					for slot in v:
						if typeof(slot) == TYPE_DICTIONARY:
							_auras_add_row(w, slot)
	_saving = false
	_refresh_preview()


# ================================================================ 预览

## 「谁在用」面板：当前条目的 id 被哪些地方引用。
## 新建（还没落盘）时按 id 查也没意义，直接说「还没保存」。
func _refresh_refs(entry: Dictionary) -> void:
	if _pt_refs == null:
		return
	var id := str(entry.get("id", ""))
	if id == "":
		_pt_refs.text = "（先填 id）"
		_pt_refs.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
		return
	if _is_new:
		_pt_refs.text = "（新条目，保存后端内其它表才能引用它）"
		_pt_refs.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
		return
	var refs := CardLib.referrers_to(str(_doc.get("id", "")), id)
	if refs.is_empty():
		_pt_refs.text = "没人引用它 —— 删掉不会影响别处"
		_pt_refs.add_theme_color_override("font_color", UiTheme.OK)
	else:
		var lines: Array[String] = ["%d 处在用它：" % refs.size()]
		for r in refs:
			lines.append("· " + str(r))
		_pt_refs.text = "\n".join(lines)
		_pt_refs.add_theme_color_override("font_color", UiTheme.WARN)

func _refresh_preview() -> void:
	_preview_card.visible = false
	_preview_text_root.visible = true
	if _is_deck_doc(_doc):
		_deck_refresh_total()
		_refresh_refs({})
		var d := _deck_read()
		var total := CardLib.deck_total(d.get("cards", []) as Array)
		_pt_title.text = str(d.get("name", "")) if str(d.get("name", "")) != "" else "（未命名牌组）"
		var hq_entry := CardLib.find_entry(CardLib.hq_catalog(), str(d.get("hq", "")))
		_pt_meta.text = "总部：%s · %d 防" % [
			str(hq_entry.get("name", "（未选）")), int(hq_entry.get("defense", 0))]
		_pt_body.text = "%d 张普通卡 + 1 张总部\n（%s）" % [total, _deck_path.get_file() if _deck_path != "" else "还没选文件"]
		_pt_foot.text = "需要正好 %d 张" % CardLib.DECK_SIZE
		return

	var entry := _form_to_entry()
	var use_card := str(_doc.get("preview", "card")) == "card"
	_preview_card.visible = use_card
	_preview_text_root.visible = not use_card
	_refresh_refs(entry)

	if use_card:
		_preview_card.set_card(entry)
		return

	_pt_title.text = str(entry.get("name", "")) if str(entry.get("name", "")) != "" else "（未命名）"
	_pt_foot.text = "%s  ×%d" % [str(entry.get("id", "")), int(entry.get("count", 1))]

	var doc_id := str(_doc.get("id", ""))
	if doc_id == "keyword":
		_pt_meta.text = "词条"
		_pt_body.text = str(entry.get("desc", "")) if str(entry.get("desc", "")) != "" else "（还没写说明）"
		if not bool(entry.get("implemented", false)):
			_pt_body.text += "\n\n⚠ 未实装：只写进数据，代码不会认它"
		_pt_foot.text = str(entry.get("id", ""))
	elif doc_id == "enemy":
		_pt_meta.text = "敌人 · %d HP · %d 攻" % [int(entry.get("hp", 0)), int(entry.get("attack", 0))]
		var lines: Array[String] = []
		var imm: Variant = entry.get("immunities", [])
		if typeof(imm) == TYPE_ARRAY and not imm.is_empty():
			var names: Array[String] = []
			for e in imm:
				names.append(Element.display_name(str(e)))
			lines.append("静态免疫：" + "、".join(names))
		var auras: Variant = entry.get("auras", [])
		if typeof(auras) == TYPE_ARRAY and not auras.is_empty():
			for a in auras:
				if typeof(a) == TYPE_DICTIONARY:
					lines.append("%s盾 %s U%s" % [
						Element.display_name(str(a.get("element", ""))),
						str(a.get("amount", 0)),
						"（固有）" if bool(a.get("innate", false)) else "",
					])
		_pt_body.text = "\n".join(lines) if not lines.is_empty() else "（没有免疫，也没有元素盾）"
		_pt_foot.text = str(entry.get("id", ""))
	elif doc_id == "effect":
		var trig := str(entry.get("trigger", ""))
		var scp := str(entry.get("scope", ""))
		var knd := str(entry.get("kind", ""))
		_pt_meta.text = "%s · %s · %s" % [
			str(CardLib.EFFECT_TRIGGER_NAMES.get(trig, trig)),
			str(CardLib.EFFECT_SCOPE_NAMES.get(scp, scp)),
			str(CardLib.EFFECT_KIND_NAMES.get(knd, knd)),
		]
		var body := ""
		if knd == "stat_mod":
			body = "%s %+d" % [str(entry.get("stat", "attack")), int(entry.get("value", 0))]
			if entry.has("value_defense"):
				body += " / 防御 %+d" % int(entry["value_defense"])
		elif knd == "add_card":
			body = "加入手牌：%s" % str(entry.get("card_id", ""))
		elif knd in ["damage", "heal", "draw", "reduce_damage", "deny_draw"]:
			body = "%s %d" % [str(CardLib.EFFECT_KIND_NAMES.get(knd, knd)), int(entry.get("value", 0))]
		else:
			body = str(CardLib.EFFECT_KIND_NAMES.get(knd, knd))
		if trig == "active":
			body += "\n主动技能：花 %d 能量" % int(entry.get("cost", 0))
		if bool(entry.get("once", false)):
			body += "\n一生只触发一次"
		_pt_body.text = body + "\n\n" + str(entry.get("desc", ""))
		if not bool(entry.get("implemented", false)):
			_pt_body.text += "\n\n⚠ 未实装：只写进数据，代码不会认它"
		_pt_foot.text = str(entry.get("id", ""))
	elif doc_id == "hq":
		_pt_meta.text = "总部 · %d 防" % int(entry.get("defense", 0))
		_pt_meta.add_theme_color_override("font_color", UiTheme.element_color(str(entry.get("element", "none"))))
		var names: Array[String] = []
		var abs: Variant = entry.get("abilities", [])
		if typeof(abs) == TYPE_ARRAY:
			for ab in abs:
				var eff := CardLib.effect_by_id(str(ab))
				if eff.is_empty():
					names.append(str(ab) + "（不存在）")
				else:
					var tag := "主动" if str(eff.get("trigger", "")) == "active" else "常态"
					names.append("%s[%s]" % [str(eff.get("name", ab)), tag])
		_pt_body.text = "开局自动部署到己方支援线 0 号格\n不进牌库、不占 count\n\n" + (
			"、".join(names) if not names.is_empty() else "（没有任何特效）")
		if str(entry.get("desc", "")) != "":
			_pt_body.text += "\n\n" + str(entry.get("desc", ""))
		_pt_foot.text = str(entry.get("id", ""))
	elif doc_id == "element":
		_pt_meta.text = "元素 · %s" % Element.display_name(str(entry.get("id", "")))
		_pt_body.text = "附着持续 %d 回合\n\n改这个元素记得同步改 src/core/element.gd" % int(entry.get("duration", 2))
		_pt_meta.add_theme_color_override("font_color", UiTheme.element_color(str(entry.get("id", ""))))
		_pt_foot.text = str(entry.get("id", ""))
	else:
		var kind := str(entry.get("kind", ""))
		var tgt := str(entry.get("target", ""))
		var el := str(entry.get("element", "none"))
		_pt_meta.text = "%s · %s · 费用 %d" % [
			str(CardLib.CARD_KIND_NAMES.get(kind, kind)),
			str(CardLib.TARGET_NAMES.get(tgt, tgt)),
			int(entry.get("cost", 1)),
		]
		_pt_meta.add_theme_color_override("font_color", UiTheme.element_color(el))
		_pt_body.text = "%s %d 点\n元素：%s" % [
			str(CardLib.CARD_KIND_NAMES.get(kind, kind)),
			int(entry.get("power", 0)),
			Element.display_name(el),
		]
		if entry.has("aura_amount"):
			_pt_body.text += "\n附着：%s U" % str(entry["aura_amount"])


# ================================================================ 数据流

func _reload() -> void:
	_tables.clear()
	for p in MakerSchema.paths():
		var r := CardLib.read_table(p, _array_key_of_path(p))
		if not bool(r["ok"]):
			_set_status("读取失败：" + str(r["error"]), UiTheme.ERR)
			_errors.text = "[color=#ff6b66]%s[/color]" % str(r["error"])
			return
		_tables[p] = r["entries"]
	_deck_paths = CardLib.list_deck_paths()
	_rebuild_form()
	_refresh_list()
	# 启动时自动选中第一条，免得表单空着让人以为坏了
	if _list.item_count > 0 and _list.get_selected_items().is_empty():
		_list.select(0)
		_on_list_selected(0)
	var parts: Array[String] = []
	for d in _docs:
		if _is_deck_doc(d):
			parts.append("%s %d" % [str(d.get("label", "")), _deck_paths.size()])
		else:
			parts.append("%s %d" % [str(d.get("label", "")), _entries_of(d).size()])
	_set_status("已载入 —— " + "、".join(parts), UiTheme.TEXT_DIM)


func _is_deck_doc(d: Dictionary) -> bool:
	return str(d.get("layout", MakerSchema.LAYOUT_FORM)) == MakerSchema.LAYOUT_DECK


func _array_key_of_path(path: String) -> String:
	for d in _docs:
		if str(d.get("path", "")) == path:
			return str(d.get("array_key", "cards"))
	return "cards"


func _entries_of(d: Dictionary) -> Array:
	var p := str(d.get("path", ""))
	if not _tables.has(p):
		return []
	var flt: Dictionary = d.get("filter", {})
	var out: Array = []
	for e in _tables[p]:
		if typeof(e) != TYPE_DICTIONARY:
			continue
		var ok := true
		for k in flt:
			if str(e.get(k, "")) != str(flt[k]):
				ok = false
				break
		if ok:
			out.append(e)
	return out


func _refresh_list() -> void:
	var keep := ""
	if _widgets.has("id") and _widgets["id"] is LineEdit:
		keep = str(_widgets["id"].text)
	_entry_ids.clear()
	_list.clear()

	# 牌组页签：左栏列的是「文件」，不是「表里的一项」
	if _is_deck_doc(_doc):
		for p in _deck_paths:
			var d := CardLib.read_deck(p)
			var nm := str(d.get("name", "")) if bool(d["ok"]) else "（读不出来）"
			_entry_ids.append(p)
			_list.add_item("%s  (%s)" % [nm, p.get_file()])
		for i in range(_entry_ids.size()):
			if _entry_ids[i] == _deck_path:
				_list.select(i)
				break
		return

	var needle := _filter.text.strip_edges().to_lower() if _filter != null else ""
	var entries := _entries_of(_doc)
	for c in entries:
		var id := str(c.get("id", ""))
		var nm := str(c.get("name", ""))
		if needle != "" and not (id.to_lower().contains(needle) or nm.to_lower().contains(needle)):
			continue
		_entry_ids.append(id)
		_list.add_item("%s  (%s)" % [nm, id])
	for i in range(_entry_ids.size()):
		if _entry_ids[i] == keep:
			_list.select(i)
			break


## 当前表单的校验问题（查重时把自己排除掉）
func _current_errors() -> Array[String]:
	if _is_deck_doc(_doc):
		var d := _deck_read()
		return CardLib.validate_deck(str(d["name"]), str(d["hq"]), d["cards"] as Array)
	var entry := _form_to_entry()
	var taken: Array[String] = []
	for id in CardLib.collect_ids(_entries_of(_doc)):
		if id != _original_id:
			taken.append(id)
	return _validate_entry(entry, taken)


## 按 doc.validate 路由到 card_lib 里对应的校验函数。
## **加新卡型只需在这里加一个分支 + 在 card_lib 里加一个 validate_xxx。**
func _validate_entry(entry: Dictionary, taken: Array[String]) -> Array[String]:
	match str(_doc.get("validate", "unit")):
		"unit":
			return CardLib.validate_unit(entry, taken)
		"order":
			return CardLib.validate_order(entry, taken)
		"keyword":
			return CardLib.validate_keyword(entry, taken)
		"enemy":
			return CardLib.validate_enemy(entry, taken)
		"element":
			return CardLib.validate_element(entry, taken)
		"effect":
			return CardLib.validate_effect(entry, taken)
		"hq":
			return CardLib.validate_hq(entry, taken)
		"deck":
			var d := _deck_read()
			return CardLib.validate_deck(str(d["name"]), str(d["hq"]), d["cards"] as Array)
		_:
			return CardLib.validate_card(entry, taken)


func _on_field_changed(_x = null) -> void:
	if _saving:
		return
	_dirty = true
	_deck_refresh_total()
	_refresh_preview()
	_refresh_validation()


func _refresh_validation() -> void:
	var errs := _current_errors()
	if errs.is_empty():
		_errors.text = "[color=#73d98c]校验通过[/color]"
		_save_btn.disabled = false
	else:
		var lines: Array[String] = []
		for e in errs:
			lines.append("• " + str(e))
		_errors.text = "[color=#ff6b66]%s[/color]" % "\n".join(lines)
		_save_btn.disabled = true
	get_window().title = BASE_TITLE + ("  *" if _dirty else "")


# ================================================================ 交互

func _on_doc_changed(index: int) -> void:
	if index < 0 or index >= _docs.size():
		return
	if _dirty:
		_set_status("切换页签，未保存的改动已放弃", UiTheme.WARN)
	_dirty = false
	_doc = _docs[index]
	_original_id = ""
	_is_new = true
	_deck_path = ""
	_rebuild_form()
	_refresh_list()
	if _list.item_count > 0:
		_list.select(0)
		_on_list_selected(0)
	elif not _is_deck_doc(_doc):
		_on_new_pressed()
	_refresh_validation()
	_set_status("已切到「%s」" % str(_doc.get("label", "")), UiTheme.TEXT_DIM)


func _on_filter_changed(_t: String) -> void:
	_refresh_list()


func _on_list_selected(index: int) -> void:
	if index < 0 or index >= _entry_ids.size():
		return
	if _is_deck_doc(_doc):
		_deck_path = _entry_ids[index]
		_rebuild_form()
		_refresh_validation()
		_set_status("已载入牌组 " + _deck_path.get_file(), UiTheme.TEXT_DIM)
		return
	var id := _entry_ids[index]
	var entry := CardLib.find_entry(_entries_of(_doc), id)
	if entry.is_empty():
		return
	_original_id = id
	_is_new = false
	_dirty = false
	_entry_to_form(entry)
	_refresh_validation()
	_set_status("已载入 " + id, UiTheme.TEXT_DIM)


func _on_new_pressed() -> void:
	if _is_deck_doc(_doc):
		# 牌组是「一个文件一套」，新建 = 造一个新文件
		var n := 1
		var new_path := ""
		while true:
			new_path = "res://data/decks/new_deck_%d.json" % n
			if not _deck_paths.has(new_path) and not FileAccess.file_exists(new_path):
				break
			n += 1
		var deck := CardLib.blank_deck()
		deck["name"] = "新牌组 %d" % n
		var err := CardLib.save_deck(new_path, deck)
		if err != "":
			# 空牌组总张数 0 不过 39 张的校验，属于正常：先建文件再填卡
			_set_status("新牌组要先把 39 张填满才能保存（" + err + "）", UiTheme.WARN)
			return
		_deck_path = new_path
		_deck_paths = CardLib.list_deck_paths()
		_rebuild_form()
		_refresh_list()
		_set_status("已新建 " + new_path.get_file(), UiTheme.OK)
		return
	var used := CardLib.collect_ids(_entries_of(_doc))
	var prefix := str(_doc.get("blank_prefix", "new_"))
	var n := 1
	while used.has("%s%d" % [prefix, n]):
		n += 1
	var entry := {}
	for f in _doc.get("fields", []):
		var k := str(f.get("key", ""))
		if k != "" and f.has("default"):
			entry[k] = f["default"]
	for k in _doc.get("forced", {}):
		entry[str(k)] = _doc["forced"][k]
	entry["id"] = "%s%d" % [prefix, n]
	_original_id = ""
	_is_new = true
	_dirty = true
	_entry_to_form(entry)
	_refresh_validation()
	_list.deselect_all()
	_set_status("新条目（还没写进文件）", UiTheme.WARN)


func _on_duplicate_pressed() -> void:
	if _is_deck_doc(_doc):
		# 复制牌组 = 把当前牌组另存成一个新文件
		var cur := CardLib.read_deck(_deck_path)
		if not bool(cur["ok"]):
			_set_status("当前牌组读不出来，没法复制", UiTheme.ERR)
			return
		var n := 1
		var new_path := ""
		while true:
			new_path = "res://data/decks/%s_copy%d.json" % [_deck_path.get_basename().get_file(), n]
			if not FileAccess.file_exists(new_path):
				break
			n += 1
		var twin := {
			"name": str(cur["name"]) + " 副本",
			"hq": str(cur["hq"]),
			"cards": cur["lines"],
		}
		var err := CardLib.save_deck(new_path, twin)
		if err != "":
			_set_status("复制失败：" + err, UiTheme.ERR)
			return
		_deck_path = new_path
		_deck_paths = CardLib.list_deck_paths()
		_rebuild_form()
		_refresh_list()
		_select_id(new_path)
		_set_status("已复制为 " + new_path.get_file(), UiTheme.OK)
		return
	var entry := _form_to_entry()
	var used := CardLib.collect_ids(_entries_of(_doc))
	var base := str(entry.get("id", "copy"))
	var n := 2
	var new_id := "%s_%d" % [base, n]
	while used.has(new_id):
		n += 1
		new_id = "%s_%d" % [base, n]
	entry["id"] = new_id
	entry["name"] = str(entry.get("name", "")) + " 副本"
	_original_id = ""
	_is_new = true
	_dirty = true
	_entry_to_form(entry)
	_refresh_validation()
	_list.deselect_all()
	_set_status("已复制为 " + new_id + "（还没写进文件）", UiTheme.WARN)


func _on_delete_pressed() -> void:
	if _is_deck_doc(_doc):
		if _deck_path == "" or not FileAccess.file_exists(_deck_path):
			_set_status("当前没有可删的牌组文件", UiTheme.WARN)
			return
		var gone_name := _deck_path.get_file()
		var err := CardLib.delete_deck(_deck_path)
		if err != "":
			_set_status("删除失败：" + err, UiTheme.ERR)
			return
		_deck_path = ""
		_deck_paths = CardLib.list_deck_paths()
		_rebuild_form()
		_refresh_list()
		_set_status("已删除牌组文件 " + gone_name, UiTheme.OK)
		return
	if _is_new or _original_id == "":
		_set_status("当前不是已保存的条目，没有可删的", UiTheme.WARN)
		return
	# 删之前先说清「谁在用」——多表联动的第一道防线
	var refs := CardLib.referrers_to(str(_doc.get("id", "")), _original_id)
	var gone := _original_id
	var err := CardLib.delete_entry(str(_doc.get("path", "")), str(_doc.get("array_key", "cards")), gone)
	if err != "":
		_set_status("删除失败：" + err, UiTheme.ERR)
		return
	if refs.is_empty():
		_set_status("已删除 " + gone, UiTheme.OK)
	else:
		_set_status("已删除 %s，但还有 %d 处在引用它：%s" % [gone, refs.size(), "；".join(refs)], UiTheme.WARN)
	_original_id = ""
	_is_new = true
	_dirty = false
	_reload()
	_refresh_validation()


func _on_reload_pressed() -> void:
	if _dirty:
		_set_status("有未保存改动，已放弃", UiTheme.WARN)
	_dirty = false
	_reload()
	_refresh_validation()


func _on_save_pressed() -> void:
	_save()


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.ctrl_pressed:
		if event.keycode == KEY_S:
			_save()
			accept_event()


func _save() -> void:
	if _is_deck_doc(_doc):
		_save_deck()
		return
	if _save_btn.disabled:
		_set_status("校验没通过，先修字段", UiTheme.ERR)
		return
	var entry := _form_to_entry()
	var id := str(entry.get("id", ""))
	var path := str(_doc.get("path", ""))
	var array_key := str(_doc.get("array_key", "cards"))
	var key_order: Array = _doc.get("key_order", CardLib.KEY_ORDER)
	var mode := ""
	if _is_new:
		mode = "insert"
	elif id != _original_id:
		# 改名 = 删旧 + 插新。先确认新 id 不撞车（validate 已查过）
		var del_err := CardLib.delete_entry(path, array_key, _original_id)
		if del_err != "":
			_set_status("改名失败（删旧条目时）：" + del_err, UiTheme.ERR)
			return
		mode = "insert"
	else:
		mode = "replace"

	var err := CardLib.save_entry(path, array_key, entry, mode, key_order)
	if err != "":
		_set_status("保存失败：" + err, UiTheme.ERR)
		_errors.text = "[color=#ff6b66]%s[/color]" % err
		return

	_original_id = id
	_is_new = false
	_dirty = false
	_set_status("已保存 " + id, UiTheme.OK)
	_reload()
	_select_id(id)
	_refresh_validation()


func _select_id(id: String) -> void:
	var idx := _entry_ids.find(id)
	if idx >= 0:
		_list.select(idx)
		_on_list_selected(idx)

func _set_status(text: String, color: Color) -> void:
	_status.text = text
	_status.add_theme_color_override("font_color", color)


# ================================================================ 截图模式（验证用）

## --shot=路径 --shot-frames=N ：开窗口、等 N 帧、把界面存成 PNG、退出。
##   --doc=<id>    可选：截图前先切到某个页签（unit / order / keyword）
##   --card=<id>   可选：截图前先选中某个条目
func _handle_shot_mode() -> void:
	var path := ""
	var frames := 8
	var want_card := ""
	var want_doc := ""
	for raw in OS.get_cmdline_user_args():
		var a := str(raw)
		if a.begins_with("--shot="):
			path = a.substr(7)
		elif a.begins_with("--shot-frames="):
			frames = int(a.substr(14))
		elif a.begins_with("--card="):
			want_card = a.substr(7)
		elif a.begins_with("--doc="):
			want_doc = a.substr(6)
	if path == "":
		return
	if want_doc != "":
		for i in range(_docs.size()):
			if str(_docs[i].get("id", "")) == want_doc:
				_doc_pick.select(i)
				_on_doc_changed(i)
	if want_card != "":
		_select_id(want_card)
	_do_shot(path, frames)


func _do_shot(path: String, frames: int) -> void:
	for i in range(frames):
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


# ================================================================ 自检模式（验证用）

## --selftest ：用代码驱动**真实的这个界面**走一遍
##   选条目 → 改字段 → 保存 → 新建 → 删除，五个页签各一遍，
##   每一步都读回 JSON 断言真的写对了，最后把改动过的文件都还原。
##
## 这是这套工具唯一的「点得动」验证手段：
##   截图只能证明画出来了；这个能证明信号连接、校验、写回、刷新整条链路都通。
## 用法：
##   godot --path . tools/unit_maker.tscn -- --selftest
const SELFTEST_CHECKS := 127

var _st_checks := 0
var _st_fails := 0


func _handle_selftest() -> bool:
	var want := false
	for raw in OS.get_cmdline_user_args():
		if str(raw) == "--selftest":
			want = true
	if not want:
		return false
	_run_selftest()
	return true


func _st(cond: bool, msg: String) -> void:
	_st_checks += 1
	if cond:
		print("  [ok] " + msg)
	else:
		_st_fails += 1
		printerr("  [FAIL] " + msg)


func _run_selftest() -> void:
	print("========== 卡牌制作工具 自检 ==========")
	var bak_cards := FileAccess.get_file_as_string(CardLib.CARDS_PATH)
	var bak_kw := FileAccess.get_file_as_string(CardLib.KEYWORDS_PATH)
	var bak_enemies := FileAccess.get_file_as_string(CardLib.ENEMIES_PATH)
	var bak_effects := FileAccess.get_file_as_string(CardLib.EFFECTS_PATH)
	var bak_hqs := FileAccess.get_file_as_string(CardLib.HQS_PATH)
	_st(bak_cards.length() > 0, "起步：能读到 cards.json 原文（%d 字节）" % bak_cards.length())
	_st(bak_kw.length() > 0, "起步：能读到 keywords.json 原文（%d 字节）" % bak_kw.length())
	_st(bak_enemies.length() > 0, "起步：能读到 enemies.json 原文（%d 字节）" % bak_enemies.length())

	var units0 := _count_type("unit")
	var orders0 := _count_type("order")
	var kws0 := _count_kw()
	var enemies0: int = int(CardLib.read_table(CardLib.ENEMIES_PATH, "enemies")["entries"].size())
	var elems0: int = int(CardLib.read_table(CardLib.ELEMENTS_PATH, "elements")["entries"].size())

	# ---- 0. 注册表本身
	_st(_docs.size() >= 3, "注册表里有 %d 个页签（单位卡/指令卡/词条）" % _docs.size())
	_st(not MakerSchema.document("unit").is_empty(), "能按 id 取到 unit 文档")
	_st(not MakerSchema.document("order").is_empty(), "能按 id 取到 order 文档")
	_st(not MakerSchema.document("keyword").is_empty(), "能按 id 取到 keyword 文档")
	_st(MakerSchema.document("unit")["key_order"] == CardLib.KEY_ORDER,
		"unit 文档的 key_order 与 CardLib.KEY_ORDER 一致（否则每次保存造假 diff）")
	_st(MakerSchema.document("keyword")["key_order"] == CardLib.KEYWORD_KEY_ORDER,
		"keyword 文档的 key_order 与 CardLib.KEYWORD_KEY_ORDER 一致")
	_st(MakerSchema.paths().size() == 6, "注册表涉及 %d 个数据文件（去重后，应为 6：cards/keywords/enemies/elements/effects/hqs）" % MakerSchema.paths().size())
	_st(MakerSchema.document("enemy")["key_order"] == CardLib.ENEMY_KEY_ORDER,
		"enemy 文档的 key_order 与 CardLib.ENEMY_KEY_ORDER 一致")
	_st(MakerSchema.document("element")["key_order"] == CardLib.ELEMENT_KEY_ORDER,
		"element 文档的 key_order 与 CardLib.ELEMENT_KEY_ORDER 一致")
	_st(MakerSchema.documents().size() == 8,
		"注册表共 %d 个页签（应为 8：单位/指令/词条/敌人/元素/特效/总部/牌组）" % MakerSchema.documents().size())

	# ---- 1. 单位卡页：选卡 → 表单被填充
	_switch_doc("unit")
	_st(_entry_ids.size() == units0, "单位卡页列出 %d 张（文件里 type=unit 的 %d 张）" % [_entry_ids.size(), units0])
	_st(_list.item_count == units0, "左栏条目数一致（%d）" % _list.item_count)
	_select_id("footman")
	_st(_widgets.has("id"), "表单里造出了 id 控件（字段表驱动）")
	_st(_widget_text("id") == "footman", "选 footman → 表单载入（实际 %s）" % _widget_text("id"))
	var footman_def := int(CardLib.find_card(CardLib.read(CardLib.CARDS_PATH)["cards"], "footman").get("defense", 0))
	# 卡池是生成出来的，攻/防随时可能被平衡脚本改掉，所以自检必须从当前值出发，不能写死
	var footman_atk := int(CardLib.find_card(CardLib.read(CardLib.CARDS_PATH)["cards"], "footman").get("attack", 0))
	var atk_probe := footman_atk + 6
	_st(_widget_val("defense") == footman_def, "载入的 defense = %d（实际 %d）" % [footman_def, _widget_val("defense")])
	_st(_preview_card.visible, "单位卡用真·卡面预览（CardView）")

	# ---- 2. 改字段 → 预览跟着变 → 校验通过
	_set_widget_val("attack", atk_probe)
	_on_field_changed()
	_st(_preview_card.stats_text().contains("攻 %d" % atk_probe), "改 attack %d → 卡面预览同步（%s）" % [atk_probe, _preview_card.stats_text()])
	_st(not _save_btn.disabled, "合法值 → 保存按钮可用")

	# ---- 3. 保存 → 文件真的变了
	_on_save_pressed()
	var c1 := CardLib.find_card(CardLib.read(CardLib.CARDS_PATH)["cards"], "footman")
	_st(int(c1.get("attack", 0)) == atk_probe, "保存后文件里 footman.attack = %d（实际 %d）" % [atk_probe, int(c1.get("attack", 0))])
	_st(int(c1.get("defense", 0)) == footman_def, "没动的字段没丢：defense 仍 %d" % footman_def)
	_st(_count_type("unit") == units0, "单位卡条数没变（%d）" % units0)

	# ---- 4. 非法值 → 保存被拦
	_set_widget_text("name", "")
	_on_field_changed()
	_st(_save_btn.disabled, "名字清空 → 保存按钮被禁用")
	_st(_errors.text.contains("名字"), "错误提示点出名字的问题")
	_set_widget_text("name", "步兵")
	_on_field_changed()
	_set_widget_text("id", "Foot man")
	_on_field_changed()
	_st(_save_btn.disabled, "id 含空格 → 保存被拦")
	_st(_errors.text.contains("id"), "错误提示点出 id 的问题")
	_set_widget_text("id", "footman")
	_on_field_changed()
	_st(not _save_btn.disabled, "改回合法 id → 恢复可保存")
	_set_widget_text("id", "tank")
	_on_field_changed()
	_st(_save_btn.disabled, "id 改成已存在的 tank → 保存被拦（同页查重）")
	_set_widget_text("id", "footman")
	_on_field_changed()

	# ---- 5. 单位卡新建 → 保存 → 删除
	_on_new_pressed()
	_st(_is_new, "点了新建 → 标记为新条目")
	_st(str(_widget_text("id")).begins_with("new_unit_"), "新 id 带文档前缀（%s）" % _widget_text("id"))
	_set_widget_text("id", "zz_selftest")
	_set_widget_text("name", "自检单位")
	_set_widget_val("cost", 3)
	_set_widget_val("attack", 2)
	_set_widget_val("defense", 4)
	_set_widget_val("count", 2)
	_on_field_changed()
	_st(not _save_btn.disabled, "新卡字段合法 → 可保存")
	_on_save_pressed()
	_st(_count_type("unit") == units0 + 1, "保存新卡 → 单位卡 %d 张" % _count_type("unit"))
	var c2 := CardLib.find_card(CardLib.read(CardLib.CARDS_PATH)["cards"], "zz_selftest")
	_st(str(c2.get("name", "")) == "自检单位", "新卡名字写对")
	_on_delete_pressed()
	_st(_count_type("unit") == units0, "删除后单位卡回到 %d 张" % units0)
	_st(CardLib.find_card(CardLib.read(CardLib.CARDS_PATH)["cards"], "zz_selftest").is_empty(),
		"zz_selftest 已消失")

	# ---- 6. 指令卡页：切换页签 → 列表换成指令卡
	_switch_doc("order")
	_st(_entry_ids.size() == orders0, "指令卡页列出 %d 张（文件里 type=order 的 %d 张）" % [_entry_ids.size(), orders0])
	_st(not _entry_ids.has("footman"), "指令卡页里看不到单位卡 footman（filter 生效）")
	_st(_entry_ids.has("fire_bolt"), "指令卡页里能看到 fire_bolt")
	_select_id("fire_bolt")
	_st(_widget_choice("kind") == "damage", "载入 fire_bolt → kind=damage（实际 %s）" % _widget_choice("kind"))
	var fb_power := int(CardLib.find_card(CardLib.read(CardLib.CARDS_PATH)["cards"], "fire_bolt").get("power", 0))
	_st(_widget_val("power") == fb_power, "载入 fire_bolt → power=%d" % fb_power)
	_st(not _preview_card.visible, "指令卡用文字预览（CardView 还没做指令卡版式）")

	# ---- 7. 改指令卡 → 保存 → 改回
	_set_widget_val("power", fb_power + 2)
	_on_field_changed()
	_st(not _save_btn.disabled, "指令卡合法值 → 可保存")
	_on_save_pressed()
	var o1 := CardLib.find_card(CardLib.read(CardLib.CARDS_PATH)["cards"], "fire_bolt")
	_st(int(o1.get("power", 0)) == fb_power + 2, "保存后 fire_bolt.power = %d（实际 %d）" % [fb_power + 2, int(o1.get("power", 0))])
	_st(str(o1.get("kind", "")) == "damage", "顺便没把 kind 写坏（%s）" % str(o1.get("kind", "")))
	_set_widget_val("power", fb_power)
	_on_field_changed()
	_on_save_pressed()

	# ---- 8. 指令卡非法值 → 被拦
	_set_widget_text("id", "")
	_on_field_changed()
	_st(_save_btn.disabled, "指令卡 id 清空 → 保存被拦")
	_set_widget_text("id", "fire_bolt")
	_on_field_changed()
	_st(not _save_btn.disabled, "改回 fire_bolt → 恢复可保存")

	# ---- 9. 新指令卡 → 保存 → 删除
	_on_new_pressed()
	_st(str(_widget_text("id")).begins_with("new_order_"), "指令卡新 id 前缀是 new_order_（%s）" % _widget_text("id"))
	_set_widget_text("id", "zz_selftest_order")
	_set_widget_text("name", "自检指令")
	_set_widget_val("cost", 1)
	_set_widget_val("power", 3)
	_on_field_changed()
	_st(not _save_btn.disabled, "新指令卡字段合法 → 可保存（err=%s）" % "；".join(_current_errors()))
	_on_save_pressed()
	_st(_count_type("order") == orders0 + 1, "保存新指令卡 → 指令卡 %d 张" % _count_type("order"))
	_st(_count_type("unit") == units0, "指令卡保存没污染单位卡条数（%d）" % _count_type("unit"))
	_on_delete_pressed()
	_st(_count_type("order") == orders0, "删除后指令卡回到 %d 张" % orders0)

	# ---- 10. 词条页
	_switch_doc("keyword")
	_st(_entry_ids.size() == kws0, "词条页列出 %d 条（文件里 %d 条）" % [_entry_ids.size(), kws0])
	_select_id("blitz")
	_st(_widget_text("name") == "闪击", "载入 blitz → 显示名 闪击（实际 %s）" % _widget_text("name"))
	_st(bool(_widget_val("implemented")), "blitz 标记为已实装")
	_set_widget_text("desc", "自检改过的说明")
	_on_field_changed()
	_on_save_pressed()
	var k1 := CardLib.find_entry(CardLib.read_table(CardLib.KEYWORDS_PATH, "keywords")["entries"], "blitz")
	_st(str(k1.get("desc", "")) == "自检改过的说明", "保存后 keywords.json 里 blitz.desc 变了")

	# ---- 11. 新词条 → 保存 → 删除
	_on_new_pressed()
	_st(str(_widget_text("id")).begins_with("new_keyword_"), "词条新 id 前缀是 new_keyword_（%s）" % _widget_text("id"))
	_set_widget_text("id", "zz_selftest_kw")
	_set_widget_text("name", "自检词条")
	_set_widget_text("desc", "只用于自检")
	_on_field_changed()
	_st(not _save_btn.disabled, "新词条字段合法 → 可保存")
	_on_save_pressed()
	_st(_count_kw() == kws0 + 1, "保存新词条 → %d 条" % _count_kw())
	_on_delete_pressed()
	_st(_count_kw() == kws0, "删除后词条回到 %d 条" % kws0)

	# ---- 12. 敌人页：切页签 → 载入 → 改 hp → 保存 → 改回
	_switch_doc("enemy")
	_st(_entry_ids.size() == enemies0, "敌人页列出 %d 个（文件里 %d 个）" % [_entry_ids.size(), enemies0])
	_select_id("golem")
	_st(_widget_text("name") == "岩傀儡", "载入 golem → 名字 岩傀儡（实际 %s）" % _widget_text("name"))
	# 数值从数据表现读，不再写死 —— 卡池重平衡会把 golem 的 hp/attack 改掉。
	var golem0 := CardLib.find_entry(CardLib.read_table(CardLib.ENEMIES_PATH, "enemies")["entries"], "golem")
	var golem_hp0 := int(golem0.get("hp", 0))
	var golem_atk0 := int(golem0.get("attack", 0))
	_st(_widget_val("hp") == golem_hp0, "载入 golem → hp=%d（实际 %d）" % [golem_hp0, _widget_val("hp")])
	_st(_widget_val("attack") == golem_atk0, "载入 golem → attack=%d" % golem_atk0)
	_set_widget_val("attack", 8)
	_on_field_changed()
	_st(not _save_btn.disabled, "敌人合法值 → 可保存（err=%s）" % "；".join(_current_errors()))
	_on_save_pressed()
	var e1 := CardLib.find_entry(CardLib.read_table(CardLib.ENEMIES_PATH, "enemies")["entries"], "golem")
	_st(int(e1.get("attack", 0)) == 8, "保存后 golem.attack = 8（实际 %d）" % int(e1.get("attack", 0)))
	_st(int(e1.get("hp", 0)) == golem_hp0, "没动的 hp 没丢（%d）" % int(e1.get("hp", 0)))
	_set_widget_val("attack", golem_atk0)
	_on_field_changed()
	_on_save_pressed()
	_st(CardLib.has_bom(CardLib.ENEMIES_PATH), "enemies.json 的 BOM 保存后还在（否则整份假 diff）")

	# ---- 13. 敌人非法值 → 被拦
	# 注意：hp 的 SpinBox 下界是 1，设不到 0，所以这里用「id 清空」来验证拦截链路
	_set_widget_text("id", "")
	_on_field_changed()
	_st(_save_btn.disabled, "敌人 id 清空 → 保存被拦")
	_set_widget_text("id", "golem")
	_on_field_changed()
	_st(not _save_btn.disabled, "改回 golem → 恢复可保存")

	# ---- 14. 元素页：列出 → 载入 → 元素被卡引用时的查重
	_switch_doc("element")
	_st(_entry_ids.size() == elems0, "元素页列出 %d 个（文件里 %d 个）" % [_entry_ids.size(), elems0])
	_select_id("water")
	_st(_widget_text("name") == "水", "载入 water → 名字 水（实际 %s）" % _widget_text("name"))
	_st(_widget_val("duration") == 2, "载入 water → duration=2")
	_st(CardLib.known_element_ids().has("water"), "known_element_ids() 认 water（表驱动）")
	_st(CardLib.validate_element({"id": "newx", "name": "x", "kind": "base", "duration": 2}).size() > 0,
		"元素表里加了但 element.gd 没有 → 校验会拦（跨层一致性）")

	# ---- 15. 引用扫描：「谁在用」真的能查出来
	var kw_refs := CardLib.referrers_to("keyword", "blitz")
	_st(kw_refs.size() > 0, "blitz 被 %d 处引用（引用扫描能找到）" % kw_refs.size())
	var el_refs := CardLib.referrers_to("element", "water")
	_st(el_refs.size() > 0, "water 被 %d 处引用" % el_refs.size())
	_st(CardLib.referrers_to("keyword", "no_such_keyword").is_empty(), "不存在的 id → 引用列表为空")

	# ---- 16. 特效页：列出 → 载入 → 改字段 → 保存 → 删回
	var eff0: int = CardLib.effect_catalog().size()
	_switch_doc("effect")
	_st(_entry_ids.size() == eff0, "特效页列出 %d 条（文件里 %d 条）" % [_entry_ids.size(), eff0])
	_select_id("heavy_armor_1")
	_st(_widget_text("name") == "重甲 1", "载入 heavy_armor_1 → 名字（实际 %s）" % _widget_text("name"))
	_st(_widget_choice("trigger") == "passive", "载入 → trigger=passive（实际 %s）" % _widget_choice("trigger"))
	_st(_widget_choice("kind") == "reduce_damage", "载入 → kind=reduce_damage（实际 %s）" % _widget_choice("kind"))
	_st(_widget_val("value") == 1, "载入 → value=1（实际 %d）" % _widget_val("value"))
	_st(not _save_btn.disabled, "载入的现成特效 → 校验通过")
	# 数据契约：active 技能必须写 once_per_turn（否则一回合能无限点）
	_set_widget_choice("trigger", "active")
	_on_field_changed()
	_st(_save_btn.disabled, "active 技能没勾 once_per_turn → 保存被拦（数据契约）")
	_set_widget_choice("trigger", "passive")
	_on_field_changed()
	_st(not _save_btn.disabled, "改回 passive → 恢复可保存")
	# 新建 + 保存 + 删除
	_on_new_pressed()
	_st(_original_id == "", "新建特效 → 还没落盘")
	_st(str(_widget_text("id")).begins_with("new_effect_"), "新特效 id 前缀 new_effect_（%s）" % _widget_text("id"))
	_set_widget_text("id", "selftest_effect_x")
	_set_widget_text("name", "自检特效")
	# blank_effect 的默认 kind 是 stat_mod → 必须选一个 stat，否则数据契约拦下
	_set_widget_choice("stat", "attack")
	_on_field_changed()
	_st(not _save_btn.disabled, "合法新特效 → 可保存")
	_on_save_pressed()
	_st(CardLib.effect_catalog().size() == eff0 + 1, "保存新特效 → %d 条" % CardLib.effect_catalog().size())
	_on_delete_pressed()
	_st(CardLib.effect_catalog().size() == eff0, "删除后特效回到 %d 条" % eff0)

	# ---- 17. 总部页：列出 → 载入 → 有特效的总部 → 保存
	var hq0: int = CardLib.hq_catalog().size()
	_switch_doc("hq")
	_st(_entry_ids.size() == hq0, "总部页列出 %d 张（文件里 %d 张）" % [_entry_ids.size(), hq0])
	# 2026-12-05：总部改成「每个国家一张」，hq_command/hq_fortress 等旧 id 已删，
	# 现在带主动技能的是 hq_nat_mondstadt（西风大教堂，20 防，主动：全队 +2 攻）。
	_select_id("hq_nat_mondstadt")
	_st(_widget_text("name") == "西风大教堂", "载入 hq_nat_mondstadt → 名字（实际 %s）" % _widget_text("name"))
	_st(_widget_val("defense") == 20, "载入 → defense=20（实际 %d）" % _widget_val("defense"))
	_st(not CardLib.active_effects_of(CardLib.find_entry(CardLib.hq_catalog(), "hq_nat_mondstadt")).is_empty(),
		"hq_nat_mondstadt 带主动技能（active_effects_of 认出来了）")
	_st(CardLib.referrers_to("hq", "hq_nat_mondstadt").size() >= 1,
		"hq_nat_mondstadt 被 %d 套牌组选定" % CardLib.referrers_to("hq", "hq_nat_mondstadt").size())
	# 新建总部 + 保存 + 删除
	_on_new_pressed()
	_set_widget_text("id", "selftest_hq_x")
	_set_widget_text("name", "自检总部")
	_on_field_changed()
	_st(not _save_btn.disabled, "合法新总部 → 可保存")
	_on_save_pressed()
	_st(CardLib.hq_catalog().size() == hq0 + 1, "保存新总部 → %d 张" % CardLib.hq_catalog().size())
	_on_delete_pressed()
	_st(CardLib.hq_catalog().size() == hq0, "删除后总部回到 %d 张" % hq0)

	# ---- 18. 牌组页：列出文件 → 载入 → 39 张判定 → 改张数被拦
	_switch_doc("deck")
	_st(_entry_ids.size() >= 2, "牌组页列出 %d 个文件" % _entry_ids.size())
	_st(_deck_name != null and _deck_hq != null, "牌组表单造出来了（名字 + 总部下拉）")
	var d0 := _deck_read()
	_st(CardLib.deck_total(d0["cards"] as Array) == CardLib.DECK_SIZE,
		"载入的牌组正好 %d 张（实际 %d）" % [CardLib.DECK_SIZE, CardLib.deck_total(d0["cards"] as Array)])
	_st(not _save_btn.disabled, "合法牌组 → 校验通过")
	# 总张数改成 38 → 必须被拦。
	# 【不能只看第一行】牌组生成器会按费用曲线/守卫保底挑卡，
	# 第一行经常正好是 1 张（limit 1 的稀有卡），减 1 会变成 0 张被表单自己拦掉，
	# 断言就静默跳过、覆盖数少 2 项（实测 112 ≠ 114 就是这么来的）。
	var rows := _deck_rows.get_children()
	if rows.size() > 0:
		var cnt_spin: SpinBox = null
		for r in rows:
			var sp: SpinBox = r.get_children()[1]
			if int(sp.value) > 1:
				cnt_spin = sp
				break
		if cnt_spin == null:
			cnt_spin = rows[0].get_children()[1]
		var old_cnt := int(cnt_spin.value)
		if old_cnt > 1:
			cnt_spin.value = old_cnt - 1
			_on_field_changed()
			_st(_save_btn.disabled, "总张数 38 → 保存被拦（必须正好 39）")
			cnt_spin.value = old_cnt
			_on_field_changed()
			_st(not _save_btn.disabled, "改回 39 → 恢复可保存")
	_st(_deck_total != null and _deck_total.text.contains("39"), "张数提示条显示 39（%s）" % (
		_deck_total.text if _deck_total != null else "null"))

	# ---- 19. 自然语言效果（第三十二轮）：写两句 → 解析 → 写 effects.json → 挂 abilities → 保存
	_switch_doc("unit")
	_select_id("footman")
	_st(_nl_edit != null and _nl_btn != null, "单位卡页有自然语言输入区（EffectNL）")
	_st(_nl_btn.text == "解析并应用到卡牌", "有「解析并应用到卡牌」按钮")
	var eff_before := CardLib.effect_catalog().size()
	_nl_edit.text = "部署：对 1 个敌方单位造成 2 点火元素伤害\n被动：全体友军攻击力 +1"
	_nl_name.text = ""
	_on_nl_apply()
	var fm := CardLib.find_card(CardLib.read(CardLib.CARDS_PATH)["cards"], "footman")
	var ab: Array = fm.get("abilities", [])
	_st(CardLib.effect_catalog().size() == eff_before + 2,
		"自然语言 2 条 → 特效 +2（现 %d 条）" % CardLib.effect_catalog().size())
	_st(ab.size() >= 2, "新特效挂进 footman.abilities（%d 条）" % ab.size())
	var nl_ids: Array = []
	for id in ab:
		if str(id).begins_with("nl_footman_"):
			nl_ids.append(str(id))
	_st(nl_ids.size() == 2, "abilities 里找到 2 条 nl_footman_*（%s）" % str(nl_ids))
	var e_a: Dictionary = CardLib.find_entry(CardLib.effect_catalog(), str(nl_ids[0])) if nl_ids.size() > 0 else {}
	_st(str(e_a.get("trigger", "")) == "on_deploy" and str(e_a.get("kind", "")) == "damage",
		"第 1 条是 部署·伤害（%s/%s）" % [str(e_a.get("trigger", "")), str(e_a.get("kind", ""))])
	_st(int(e_a.get("value", 0)) == 2 and str(e_a.get("scope", "")) == "enemy_unit",
		"第 1 条 value=2 scope=enemy_unit（%s/%s）" % [str(e_a.get("value", "")), str(e_a.get("scope", ""))])
	_st(str(e_a.get("desc_en", "")).contains("Deal 2"), "第 1 条带英文 desc_en")
	var e_b: Dictionary = CardLib.find_entry(CardLib.effect_catalog(), str(nl_ids[1])) if nl_ids.size() > 1 else {}
	_st(str(e_b.get("trigger", "")) == "passive" and str(e_b.get("kind", "")) == "stat_mod",
		"第 2 条是 被动·属性（%s/%s）" % [str(e_b.get("trigger", "")), str(e_b.get("kind", ""))])
	_st(str(e_b.get("stat", "")) == "attack" and int(e_b.get("value", 0)) == 1,
		"第 2 条 stat=attack value=1（%s/%s）" % [str(e_b.get("stat", "")), str(e_b.get("value", ""))])
	_st(str(_nl_status.text).begins_with("✓"), "界面给出成功提示（%s）" % _nl_status.text)
	var eff_now := CardLib.effect_catalog().size()
	_nl_edit.text = "随便写点什么"
	_on_nl_apply()
	_st(str(_nl_status.text).begins_with("✗"), "乱写的句子 → 报错不落盘")
	_st(CardLib.effect_catalog().size() == eff_now, "报错时不改特效条数（%d）" % CardLib.effect_catalog().size())

	# ---- 收尾：所有被自检碰过的文件都还原成自检前的样子
	var werr1 := CardLib.write_text(CardLib.CARDS_PATH, bak_cards)
	_st(werr1 == "", "还原 cards.json（%s）" % werr1)
	var werr2 := CardLib.write_text(CardLib.KEYWORDS_PATH, bak_kw)
	_st(werr2 == "", "还原 keywords.json（%s）" % werr2)
	var werr3 := CardLib.write_text(CardLib.ENEMIES_PATH, bak_enemies)
	_st(werr3 == "", "还原 enemies.json（%s）" % werr3)
	var werr4 := CardLib.write_text(CardLib.EFFECTS_PATH, bak_effects)
	_st(werr4 == "", "还原 effects.json（%s）" % werr4)
	var werr5 := CardLib.write_text(CardLib.HQS_PATH, bak_hqs)
	_st(werr5 == "", "还原 hqs.json（%s）" % werr5)
	var c4 := CardLib.find_card(CardLib.read(CardLib.CARDS_PATH)["cards"], "footman")
	_st(int(c4.get("attack", 0)) == footman_atk, "还原后 footman.attack 回到 %d（实际 %d）" % [
		footman_atk, int(c4.get("attack", 0))])
	var k4 := CardLib.find_entry(CardLib.read_table(CardLib.KEYWORDS_PATH, "keywords")["entries"], "blitz")
	_st(str(k4.get("desc", "")) != "自检改过的说明", "还原后 blitz.desc 回到原文")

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


# ---------------------------------------------------------------- 自检辅助

func _switch_doc(doc_id: String) -> void:
	for i in range(_docs.size()):
		if str(_docs[i].get("id", "")) == doc_id:
			_doc_pick.select(i)
			_on_doc_changed(i)
			return


func _count_type(t: String) -> int:
	var n := 0
	for c in CardLib.read(CardLib.CARDS_PATH)["cards"]:
		if typeof(c) == TYPE_DICTIONARY and str(c.get("type", "")) == t:
			n += 1
	return n


func _count_kw() -> int:
	return CardLib.read_table(CardLib.KEYWORDS_PATH, "keywords")["entries"].size()


func _widget_text(key: String) -> String:
	if not _widgets.has(key):
		return ""
	var w = _widgets[key]
	if w is LineEdit:
		return str(w.text)
	return ""


func _widget_val(key: String) -> int:
	if not _widgets.has(key):
		return -1
	var w = _widgets[key]
	if w is SpinBox:
		return int(w.value)
	if w is OptionButton:
		return int(w.selected)
	return -1


## 读下拉框当前选中的**值**（不是下标）。自检里判断 kind/target/element 用这个。
func _widget_choice(key: String) -> String:
	if not _widgets.has(key):
		return ""
	var w = _widgets[key]
	if w is OptionButton:
		var vals: Array = w.get_meta("values", [])
		var i := int(w.selected)
		return str(vals[i]) if i >= 0 and i < vals.size() else ""
	return ""


## 把下拉框切到某个**值**（不是下标）
func _set_widget_choice(key: String, value: String) -> void:
	if not _widgets.has(key):
		return
	var w = _widgets[key]
	if w is OptionButton:
		var vals: Array = w.get_meta("values", [])
		var i := vals.find(value)
		if i >= 0:
			w.select(i)


func _set_widget_text(key: String, text: String) -> void:
	if not _widgets.has(key):
		return
	var w = _widgets[key]
	if w is LineEdit:
		w.text = text


func _set_widget_val(key: String, v: int) -> void:
	if not _widgets.has(key):
		return
	var w = _widgets[key]
	if w is SpinBox:
		w.value = float(v)
	elif w is OptionButton:
		w.select(v)
