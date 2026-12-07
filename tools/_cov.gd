extends SceneTree
## 用「特效中文名」在战报里出现来统计新机制真的触发了多少次。
var _games := 10
var _i := 0
var _s = null
var _t := 0
var _names: Array = []
var _hit: Dictionary = {}
var _lines := 0

func _initialize() -> void:
	var effs: Array = DataLoader.load_json("res://data/tables/effects.json")["effects"]
	for e in effs:
		if str(e.get("id", "")).begins_with("lk_"):
			var n := str(e.get("name", ""))
			if n != "" and not _names.has(n):
				_names.append(n)
	print("追踪特效名 ", _names.size(), " 个")
	_start()

func _start() -> void:
	if _s != null:
		_s.queue_free()
		_s = null
	if _i >= _games:
		var names: Array = _hit.keys()
		names.sort()
		print("=== %d 局，命中 %d / %d 条特效 ===" % [_games, names.size(), _names.size()])
		for n in names.slice(0, 40):
			print("  %s ×%d" % [n, _hit[n]])
		quit(0)
		return
	_i += 1
	_s = load("res://scenes/battle.tscn").instantiate()
	root.add_child(_s)
	_t = 0

func _process(_d: float) -> bool:
	if _s == null:
		return false
	_t += 1
	if _t == 3:
		var bt = _s.get("battle")
		if bool(bt.call("is_opening")): bt.call("begin_first_turn")
		bt.set("ai_sides", {"player": true, "enemy": true})
		return false
	if _t > 3:
		var b = _s.get("battle")
		if bool(b.call("is_over")) or _t > 1600:
			var log: String = str(b.call("get_log"))
			_lines += log.split("\n").size()
			for n in _names:
				if log.find(str(n)) >= 0:
					_hit[n] = int(_hit.get(n, 0)) + 1
			_start()
		else:
			b.call("ai_step")
	return false
