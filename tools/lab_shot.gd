extends SceneTree
## 机制测试关卡的截图工具。
##
## 为什么单独写一个而不是直接用 tools/screenshot.gd：
## 这个页面「点过按钮之后的样子」才是要验收的样子 —— 不点按钮只能截到空白棋盘。
## 所以这里除了等帧，还会先 fire 一种（或一串）机制，让特效与战报都出现在画面里。
##
## 用法（必须**非** headless，否则渲染器不产出像素）：
##   $g --path . --resolution 1280x800 --script res://tools/lab_shot.gd -- \
##        --out logs/r19_lab.png --frames 90 --kinds damage,chain
##
## --kinds 逗号分隔；缺省打三下（damage / chain / heal），
## 这样一张图里同时有：棋子、特效残影、三条机制的战报。
##
## --click <kind>：不 fire，而是往 viewport 里塞**真实的鼠标事件**点那个按钮
## （move → button down → up），用来确认「按钮真的可点」而不只是 fire() 能跑。
## 点完会核对战报是否新增，结果打印 [LAB-SHOT] CLICK OK / CLICK FAIL。

var _out := "res://logs/r19_lab.png"
var _frames := 90
var _kinds: Array = ["damage", "chain", "heal"]
var _click := ""
var _elapsed := 0
var _instance: Node = null
var _fired := false
var _clicked := false
var _click_done := false
var _click_at := 6
## 第几帧开始点按钮：要等 _ready（建界面 + board_view._ready）跑完，
## 否则 unit_center_sheet 还拿不到 lane 的 global_position，特效会全飘到兜底坐标。
var _fire_at := 6


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		match args[i]:
			"--out":
				i += 1
				if i < args.size():
					_out = args[i]
			"--frames":
				i += 1
				if i < args.size():
					_frames = int(args[i])
			"--kinds":
				i += 1
				if i < args.size():
					_kinds = []
					for k in str(args[i]).split(","):
						if str(k).strip_edges() != "":
							_kinds.append(str(k).strip_edges())
			"--click":
				i += 1
				if i < args.size():
					_click = str(args[i]).strip_edges()
		i += 1

	# 截图是本地调试产物，允许写进 res:// 下的 logs/（工程里已有这个目录）。
	if not DirAccess.dir_exists_absolute("res://logs"):
		DirAccess.make_dir_recursive_absolute("res://logs")

	var ps := load("res://scenes/mechanic_lab.tscn")
	if ps == null:
		printerr("[LAB-SHOT] 场景加载失败")
		quit(1)
		return
	_instance = ps.instantiate()
	root.add_child(_instance)
	print("[LAB-SHOT] 已加载机制测试场，%d 帧后截图，预置 %d 次触发" % [
		_frames, _kinds.size()])


func _process(_delta: float) -> bool:
	_elapsed += 1
	if _click != "":
		# 两拍：先滚动把按钮滚进视口（47 个按钮装不进 800px 高，下面的必须滚），
		# 下一帧再投点击 —— 滚动要一帧让布局结算，否则点到的是滚动前的位置。
		if not _clicked and _elapsed >= _click_at:
			_clicked = true
			_scroll_into_view(_click)
			return false
		if _clicked and not _click_done and _elapsed > _click_at:
			_click_done = true
			_do_click(_click)
			return false
	elif not _fired and _elapsed >= _fire_at:
		_fired = true
		for k in _kinds:
			_instance.call("fire", str(k))
			print("[LAB-SHOT] 触发 %s" % str(k))
		return false
	if _elapsed < _frames:
		return false
	var img := root.get_texture().get_image()
	if img == null:
		printerr("[LAB-SHOT] 取不到画面（是不是加了 --headless？）")
		quit(1)
		return true
	var err := img.save_png(_out)
	if err != OK:
		printerr("[LAB-SHOT] 写文件失败 %s（error %d）" % [_out, err])
		quit(1)
		return true
	print("[LAB-SHOT] 已保存 %s（%dx%d）" % [_out, img.get_width(), img.get_height()])
	quit(0)
	return true


## 把目标按钮滚进视口。ScrollContainer 按 v_scroll 滚动，这里直接算「按钮中心
## 相对滚动内容顶部的位置」再减去半个视口高，等于把它滚到中间。
func _scroll_into_view(kind: String) -> void:
	var btn: Button = (_instance.get("_buttons") as Dictionary).get(kind)
	if btn == null:
		return
	var scroll: ScrollContainer = _instance.get("_side_scroll")
	if scroll == null:
		return
	var target_y: float = btn.get_global_rect().get_center().y + scroll.scroll_vertical
	var want: int = int(target_y - scroll.size.y * 0.5)
	scroll.scroll_vertical = maxi(0, want)
	print("[LAB-SHOT] 滚动左栏到 %d（按钮 %s 原 y=%.0f）" % [
		scroll.scroll_vertical, kind, btn.get_global_rect().get_center().y])


## 往 viewport 里注入真实鼠标事件，点中第 `kind` 个按钮。
## 为什么要这么绕：_buttons[kind].emit_signal("pressed") 只能证明信号连着函数，
## 证明不了这个按钮在画面上坐标对、没被别的控件挡住、mouse_filter 没设错。
## push_input 的事件会走 Godot 完整的 GUI 命中测试 —— 点歪了就点不到，战报不会涨。
func _do_click(kind: String) -> void:
	var btn: Button = (_instance.get("_buttons") as Dictionary).get(kind)
	if btn == null:
		printerr("[LAB-SHOT] 找不到按钮 %s" % kind)
		return
	var before: int = (_instance.get("_ui_log") as Array).size()
	var center: Vector2 = btn.get_global_rect().get_center()

	# push_input 是同步分发的：走 Viewport 完整的 GUI 命中测试，
	# 如果这个坐标上压着别的控件（或按钮被裁掉），点击就落不到它头上。
	var mv := InputEventMouseMotion.new()
	mv.position = center
	mv.global_position = center
	root.push_input(mv)
	print("[LAB-SHOT]   motion 后 hovered=%s" % _describe(root.gui_get_hovered_control()))

	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.button_mask = MOUSE_BUTTON_MASK_LEFT
	down.pressed = true
	down.position = center
	down.global_position = center
	root.push_input(down)

	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.button_mask = 0
	up.pressed = false
	up.position = center
	up.global_position = center
	root.push_input(up)

	var after: int = (_instance.get("_ui_log") as Array).size()
	print("[LAB-SHOT] 真实点击 %s @ %s（按钮矩形 %s）→ 战报 %d→%d 行 %s" % [
		kind, str(center), str(btn.get_global_rect()), before, after,
		"CLICK OK" if after > before else "CLICK FAIL"])


## 把控件描述成「类名/名字/矩形/父链」，便于看清到底是谁吃掉了点击。
func _describe(c: Control) -> String:
	if c == null:
		return "<null>"
	var path: Array = []
	var n: Node = c
	for _i in range(5):
		if n == null:
			break
		var mf := ""
		if n is Control:
			mf = " mf=%d" % int((n as Control).mouse_filter)
		path.append("%s%s" % [String(n.get_path()), mf])
		n = n.get_parent()
	return "%s rect=%s | %s" % [c.get_class(), str(c.get_global_rect()),
		" ← ".join(path)]
