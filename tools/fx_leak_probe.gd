extends SceneTree
## 泄漏探针：连续放很多次 order_fx（含国家+卡型两段式、三段式、纯卡型），
## 等若干**秒**后数一次本层子节点数。用来验证 _end_stage() 里「延迟 2.2s 才 free 舞台」
## 不会把缩放舞台永久堆在层里。
##
## 注意：必须按 _delta 累加真实秒数，不能数帧 —— headless 下 _process 跑得远快于 60fps，
## 数帧会把「4 秒」当成 0.4 秒，于是「舞台还没到释放时间」被误判成泄漏。
## 用法：godot --path . --headless --script res://tools/fx_leak_probe.gd

var _lay: Control = null
var _t: float = 0.0
var _fired: bool = false
var _peak: int = 0

func _initialize() -> void:
	var scr = load("res://src/ui/fx_layer.gd")
	_lay = scr.new()
	root.add_child(_lay)
	print("[LEAK] 起始子节点 %d" % _lay.get_child_count())


func _process(delta: float) -> bool:
	_t += delta
	if not _fired and _t > 0.05:
		_fired = true
		var kinds := [
			"liyue:carpet_bomb", "mondstadt:meteor", "inazuma:storm",
			"snezhnaya:blizzard", "fontaine:tide:quake", "natlan:quake",
			"sumeru:storm", "liyue:carpet_bomb:blizzard", "meteor", "bogus:shape"]
		for k in kinds:
			_lay.call("order_fx", Rect2(Vector2(300, 220), Vector2(300, 192)), k,
				Color(0.82, 0.74, 0.46))
		_peak = _lay.get_child_count()
		print("[LEAK] 放了 %d 次，峰值子节点 %d" % [kinds.size(), _peak])
		return false
	if _t > 5.0:
		var n := _lay.get_child_count()
		print("[LEAK] 5 秒后子节点 %d" % n)
		for c in _lay.get_children():
			print("[LEAK]   残留 %s" % c.get_class())
		print("[LEAK] RESULT %s" % ("PASS" if n == 0 else "FAIL"))
		quit(0 if n == 0 else 1)
	return false
