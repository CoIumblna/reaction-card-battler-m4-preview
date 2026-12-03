extends SceneTree
## 截图 + 自检：单位主动技能这条链路
##   1) 从手牌打出一张「带主动技能」的单位卡
##   2) 在棋盘上选中它 → 技能条出现
##   3) 点技能按钮 → 技能真的结算（能量减少 / 日志出现「发动」）
## 用法：godot --path . --script res://tools/skill_shot.gd -- --out logs/x.png

var _out := "logs/shot_skill.png"
var _frames := 50
var _waited := 0
var _scene: Node = null
var _state := 0
var _b = null
var _logs: Array[String] = []


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for i in range(args.size()):
		if args[i] == "--out" and i + 1 < args.size():
			_out = args[i + 1]
		elif args[i] == "--frames" and i + 1 < args.size():
			_frames = int(args[i + 1])
	_scene = (load("res://scenes/battle.tscn") as PackedScene).instantiate()
	root.add_child(_scene)


func _ok(cond: bool, msg: String) -> void:
	print(("  [ok]   " if cond else "  [FAIL] ") + msg)
	if not cond:
		_logs.append(msg)


func _process(_delta: float) -> bool:
	_waited += 1
	if _state == 0 and _waited >= _frames:
		_b = _scene.get("battle")
		if _b.is_opening():
			_scene.call("_confirm_mulligan")
		# 找一张带主动技能的单位卡；没有就等几个回合抽牌
		var idx := _find_skill_card()
		if idx < 0:
			for _i in range(4):
				_scene.call("_on_end_turn")
				for _k in range(40):
					if str(_scene.get("turn_ctl").call("state")) == "player_turn":
						break
					_scene.call("_process", 0.16)
				idx = _find_skill_card()
				if idx >= 0:
					break
		_ok(idx >= 0, "[1] 手牌里找到带主动技能的单位卡（下标 %d）" % idx)
		if idx < 0:
			quit(1)
			return true
		_scene.call("_on_card_clicked", idx)
		_state = 1
		return false
	if _state == 1:
		var units: Array = _b.units_on_board("player")
		var picked = null
		for u in units:
			if u.is_hq:
				continue
			if not _b.active_skills_of(u).is_empty():
				picked = u
		_ok(picked != null, "[2] 部署后的单位有主动技能记录")
		if picked == null:
			quit(1)
			return true
		_scene.call("_on_unit_clicked", picked)
		_state = 2
		return false
	if _state == 2 and _waited >= _frames + 45:
		var bar: Node = _scene.get("_skill_bar")
		_ok(bar != null and bar.get_child_count() > 0, "[3] 技能条出现了按钮（%d 个）" % (0 if bar == null else bar.get_child_count()))
		# 记下技能前的能量，点第一个可用按钮
		var e0: int = int(_b.snapshot().get("energy", 0))
		var clicked := false
		if bar != null:
			for c in bar.get_children():
				if c is Button and not (c as Button).disabled:
					(c as Button).emit_signal("pressed")
					clicked = true
					break
		_ok(clicked, "[4] 点到第一个可用技能按钮")
		_state = 3
		return false
	if _state == 3 and _waited >= _frames + 80:
		var logs: Array = _b.snapshot().get("log_lines", [])
		var joined := "\n".join(logs)
		_ok(joined.find("发动") >= 0, "[5] 战报里出现「发动」记录")
		var img: Image = root.get_texture().get_image()
		if img != null:
			img.save_png(_out)
			print("[SKILL] 已保存 " + _out)
		print("---------------------------------------")
		print("共 5 项检查，失败 %d 项" % _logs.size())
		quit(0)
		return true
	return false


## 手牌里第一张「部署后能开技能」的单位卡
func _find_skill_card() -> int:
	var hand: Array = _b.snapshot().get("hand", [])
	for i in range(hand.size()):
		var c: Card = hand[i]
		if c.type != "unit":
			continue
		if c.cost > int(_b.snapshot().get("energy", 0)):
			continue
		for a in c.abilities:
			var e: Dictionary = _b.effect_engine.get_effect(str(a))
			if str(e.get("trigger", "")) == "active":
				return i
	return -1
