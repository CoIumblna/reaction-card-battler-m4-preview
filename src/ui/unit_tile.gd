extends Control
## 一个单位的显示块（棋盘格子里或者总部格里）。
##
## 只是显示：不接受点击（点击由 board_view 统一处理，避免每个小块都要装一遍规则）。
## 元素色描边 + 名字 + 攻/血 + 行动标记。

var unit: Unit = null
var _flat: StyleBoxFlat
var _name: Label
var _stats: Label
var _marks: Label


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flat = StyleBoxFlat.new()
	_flat.set_corner_radius_all(8)
	_flat.set_border_width_all(2)
	add_theme_stylebox_override("panel", _flat)

	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.add_theme_constant_override("separation", 1)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)

	_name = UiTheme.label("", UiTheme.FONT_SM, UiTheme.TEXT)
	_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_name.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_name)

	_stats = UiTheme.label("", UiTheme.FONT_MD, UiTheme.TEXT)
	_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_stats.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_stats)

	_marks = UiTheme.label("", UiTheme.FONT_SM, UiTheme.WARN)
	_marks.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_marks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_marks)


func set_unit(u: Unit, marks: Array, dimmed: bool = false) -> void:
	unit = u
	if u == null:
		return
	var tint := UiTheme.element_color(str(u.element))
	_flat.bg_color = UiTheme.PANEL.lerp(tint, 0.20)
	if dimmed:
		_flat.bg_color = _flat.bg_color.darkened(0.35)
	_flat.border_color = tint if not u.is_hq else UiTheme.ACCENT

	_name.text = str(u.display_name)
	_name.add_theme_color_override("font_color", UiTheme.TEXT if not dimmed else UiTheme.TEXT_DIM)

	if u.is_hq:
		_stats.text = "%d / %d" % [u.hp, u.max_hp]
	else:
		_stats.text = "%d  /  %d" % [u.attack, u.hp]
	# 护盾 / 光环这些额外状态用短标记塞在同一行
	var extra: Array = []
	if u.shield > 0:
		extra.append("+%d" % u.shield)
	if not u.auras.is_empty():
		extra.append("*%d" % u.auras.size())
	if not extra.is_empty():
		_stats.text += "  " + " ".join(extra)

	_marks.text = " ".join(marks)
