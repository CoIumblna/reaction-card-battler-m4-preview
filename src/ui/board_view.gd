extends Control
## 棋盘的显示与点击派发。15 个格子（3 线 × 5 格）+ 总部格。
##
## 【为什么点击在这里统一处理】
## 每个格子是普通 Control，如果各自连输入，就要在 15 个地方重复「是不是合法目标」的判断。
## 反过来，这里只负责「点到了哪个格子 / 哪个单位」，合法与否交给 BoardController
## 对着 sheet["legal_moves"] / sheet["legal_attacks"] 判。
##
## 【界面层不许碰 core 字段】
## tools/preflight.ps1 [9] 会扫 src/ui 下的 `battle.energy` / `battle.turn` 这类写法。
## 所以这里只吃 sheet 字典，一个 core 字段都不读。

signal cell_clicked(line: String, index: int)
signal unit_clicked(unit: Unit)
signal unit_right_clicked(unit: Unit)
signal blank_clicked()

const TILE_GAP := 6.0

var _layout = null            # BoardLayout 实例
var _cells: Dictionary = {}   # "line:index" -> PanelContainer
var _tiles: Dictionary = {}   # 同上 -> UnitTile
var _marks: Dictionary = {}   # 同上 -> 高亮类型 "move" / "attack" / ""
var _flash: Dictionary = {}   # "line:index" -> 剩余闪烁秒数

var _flash_timer: float = 0.0


func _ready() -> void:
	theme = UiTheme.make_theme()
	mouse_filter = Control.MOUSE_FILTER_STOP
	_layout = load("res://src/ui/board_layout.gd").new()
	_build()


func _build() -> void:
	for c in _cells.values():
		if is_instance_valid(c):
			c.queue_free()
	_cells.clear()
	_tiles.clear()

	for cell in _layout.all_cells():
		var line := str(cell["line"])
		var index := int(cell["index"])
		var rect: Rect2 = cell["rect"]
		var key := "%s:%d" % [line, index]

		var panel := PanelContainer.new()
		panel.position = rect.position
		panel.size = rect.size
		panel.custom_minimum_size = rect.size
		panel.mouse_filter = Control.MOUSE_FILTER_STOP
		var sb := StyleBoxFlat.new()
		sb.bg_color = UiTheme.PANEL.darkened(0.25)
		sb.set_corner_radius_all(8)
		sb.set_border_width_all(1)
		sb.border_color = UiTheme.LINE
		panel.add_theme_stylebox_override("panel", sb)
		add_child(panel)
		panel.gui_input.connect(_on_cell_input.bind(line, index))
		_cells[key] = panel

		var tile: Control = load("res://src/ui/unit_tile.gd").new()
		tile.set_anchors_preset(Control.PRESET_FULL_RECT)
		tile.visible = false
		panel.add_child(tile)
		_tiles[key] = tile

	custom_minimum_size = _layout.grid_rect().size
	size = _layout.grid_rect().size


## 外部（battle_screen）每次刷新时调。
func refresh(sheet: Dictionary, moves: Dictionary, attacks: Dictionary, selected: Unit) -> void:
	var lines: Dictionary = sheet.get("lines", {})
	_marks.clear()
	for key in _cells.keys():
		var parts: PackedStringArray = str(key).split(":")
		var line: String = parts[0]
		var index: int = int(parts[1])

		var arr = lines.get(line, [])
		var u: Unit = null
		if typeof(arr) == TYPE_ARRAY and index < arr.size():
			u = arr[index]

		var tile = _tiles[key]
		var panel: PanelContainer = _cells[key]
		var sb: StyleBoxFlat = panel.get_theme_stylebox("panel")

		if u == null:
			tile.visible = false
			sb.bg_color = UiTheme.PANEL.darkened(0.30)
			sb.border_color = UiTheme.LINE
			continue

		tile.visible = true
		var marks: Array = _layout.action_marks(u)
		tile.set_unit(u, marks, u.owner == "enemy" and int(u.has_attacked) != 0)
		sb.bg_color = UiTheme.PANEL
		sb.border_color = UiTheme.element_color(str(u.element))

	# 高亮：可移动的格子 → 亮边框；可攻击的目标 → 红边框
	if selected != null:
		var mv: Array = moves.get(selected, [])
		for m in mv:
			if typeof(m) == TYPE_ARRAY and m.size() == 2:
				var k := "%s:%d" % [str(m[0]), int(m[1])]
				_marks[k] = "move"
		var at: Array = attacks.get(selected, [])
		for t in at:
			if t == null:
				continue
			var pos: Array = _position_in_sheet(lines, t)
			if pos.size() == 2:
				_marks["%s:%d" % [str(pos[0]), int(pos[1])]] = "attack"

	for key in _cells.keys():
		var mk: String = _marks.get(key, "")
		if mk == "":
			continue
		var panel: PanelContainer = _cells[key]
		var sb: StyleBoxFlat = panel.get_theme_stylebox("panel")
		if mk == "move":
			sb.border_color = UiTheme.OK
			sb.set_border_width_all(2)
		else:
			sb.border_color = UiTheme.ERR
			sb.set_border_width_all(2)


func _position_in_sheet(lines: Dictionary, u: Unit) -> Array:
	for line in lines.keys():
		var arr = lines[line]
		if typeof(arr) != TYPE_ARRAY:
			continue
		for i in range(arr.size()):
			if arr[i] == u:
				return [line, i]
	return []


func _on_cell_input(event: InputEvent, line: String, index: int) -> void:
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if not mb.pressed:
		return
	if mb.button_index != MOUSE_BUTTON_LEFT and mb.button_index != MOUSE_BUTTON_RIGHT:
		return
	var key := "%s:%d" % [line, index]
	if _tiles.has(key) and _tiles[key].visible and _tiles[key].unit != null:
		# 右键 = 查看详情（KARDS 里右键也是看卡）
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			unit_right_clicked.emit(_tiles[key].unit)
			accept_event()
			return
		unit_clicked.emit(_tiles[key].unit)
	else:
		if mb.button_index == MOUSE_BUTTON_LEFT:
			cell_clicked.emit(line, index)
	accept_event()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			blank_clicked.emit()


## 命中一格让它闪一下（攻击 / 移动落点反馈）。
func flash_cell(line: String, index: int, seconds: float = 0.25) -> void:
	var key := "%s:%d" % [line, index]
	_flash[key] = seconds


func _process(delta: float) -> void:
	_flash_timer += delta
	if _flash.is_empty():
		return
	var done: Array = []
	for key in _flash.keys():
		_flash[key] = float(_flash[key]) - delta
		if _flash[key] <= 0.0:
			done.append(key)
	for key in done:
		_flash.erase(key)
