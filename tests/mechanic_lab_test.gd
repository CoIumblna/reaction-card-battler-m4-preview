extends SceneTree
## 机制测试关卡的 headless 断言（可选但值得有）：
## 逐一点亮 47 个按钮背后的 fire(kind)，确认
##   ① 47 种 kind 全都挂在界面分组里（不重不漏）
##   ② 每一种都能真实结算（core 返回 true 且战报有新增行）
##   ③ 反复点同一个按钮不会把局面点坏（第二次仍然生效）
##
## 用法：
##   $g --path . --headless --script res://tests/mechanic_lab_test.gd
## 退出码：有 FAIL 就 1。

const SCENE := "res://scenes/mechanic_lab.tscn"
## 断言总数。preflight [3] 要求每份测试都声明它（否则「项数漏跑」会被判成通过）。
## 47 种 kind × 1 + 分组不重不漏 1 + 连点 3 次 3 + 重置 3 = 54。
## 断言增删时必须同步改这里，否则 _finish 会判 FAIL。
const EXPECTED_CHECKS := 54
## 这些 kind 在「最小局面」里本来就可能返回 false（条件不满足），
## 与 tools/mechanic_levels.gd 的取舍一致：只要求战报有新增行，不要求 ok=true。
const MAY_FAIL := ["akasha", "tutor_type", "tutor_high", "mill", "intel_pick",
	"resurrect", "mirror", "add_card"]

var _scene: Node = null
var _frames := 0
var _done := false
var _pass := 0
var _fail := 0


func _initialize() -> void:
	var ps := load(SCENE)
	if ps == null:
		printerr("[LAB-TEST] 场景加载失败 %s" % SCENE)
		quit(1)
		return
	_scene = ps.instantiate()
	root.add_child(_scene)


func _process(_delta: float) -> bool:
	if _done:
		return true
	_frames += 1
	# 等 3 帧：_ready 里的建界面 + board_view 自己的 _ready 都跑完再点。
	if _frames < 4:
		return false
	_done = true
	_run()
	return true


func _run() -> void:
	print("========== 机制测试场（mechanic_lab）==========")
	var cov: Dictionary = _scene.call("coverage_check")
	# const 不能用 get() 取（那只查 var），要走脚本常量表。
	var cmap: Dictionary = (_scene.get_script() as Script).get_script_constant_map()
	var kinds: Array = []
	for k in (cmap.get("KIND_ORDER", []) as Array):
		kinds.append(str(k))
	print("KIND_ORDER = %d" % int(cov.get("kinds", 0)))
	_chk(int(cov.get("kinds", 0)) == 47, "47 种 kind 都在清单里",
		"清单只有 %d 种" % int(cov.get("kinds", 0)))
	_chk((cov.get("missing", []) as Array).is_empty(), "分组覆盖无遗漏",
		"分组里缺: %s" % str(cov.get("missing", [])))
	_chk((cov.get("duplicated", []) as Array).is_empty(), "分组无重复",
		"分组里重复: %s" % str(cov.get("duplicated", [])))
	_chk((cov.get("unknown", []) as Array).is_empty(), "分组里没有多余 kind",
		"分组里多余: %s" % str(cov.get("unknown", [])))
	_chk((cov.get("covered", 0) as int) == 47, "covered == 47",
		"covered = %d" % int(cov.get("covered", 0)))

	# ---- 逐个真点：每点一次都要有新增战报
	for kind in kinds:
		_scene.call("reset")
		var before: Array = (_scene.get("_ui_log") as Array).duplicate()
		_scene.call("fire", kind)
		var after: Array = _scene.get("_ui_log")
		var grew: bool = after.size() > before.size()
		var ok: bool = bool(_scene.get("last_ok"))
		var good := grew and (ok or MAY_FAIL.has(kind))
		_chk(good, "[%-13s] 战报 +%d 行（ok=%s）" % [kind,
			after.size() - before.size(), str(ok)],
			"[%-13s] 没生效：战报 +%d 行 ok=%s" % [kind,
				after.size() - before.size(), str(ok)])

	# ---- 反复点：同一个按钮连点 3 次都要有反应（这是「可反复点」的验收）
	_scene.call("reset")
	var repeat_bad: Array = []
	for kind in ["damage", "heal", "shield", "summon", "draw"]:
		for n in range(3):
			var b0: Array = (_scene.get("_ui_log") as Array).duplicate()
			_scene.call("fire", kind)
			if (_scene.get("_ui_log") as Array).size() <= b0.size():
				repeat_bad.append("%s#%d" % [kind, n + 1])
	_chk(repeat_bad.is_empty(), "连点 3 次仍有战报（damage/heal/shield/summon/draw）",
		"这些第 N 次没反应: %s" % str(repeat_bad))

	# ---- 重置：点数要回到初始
	_scene.call("reset")
	var arena: Battle = _scene.get("_arena")
	var st: Dictionary = arena.snapshot()
	_chk(int(st.get("energy", 0)) == 8, "重置后指挥点回到 8",
		"重置后指挥点 = %d" % int(st.get("energy", 0)))

	print("")
	print("---------------------------------------")
	print("LAB PASS=%d FAIL=%d" % [_pass, _fail])
	# 【EXPECTED_CHECKS 校验】项数少了说明有断言被跳过 —— 那是假绿，必须判 FAIL。
	# 只在没有真失败时才报这条，避免「一处红」被项数红盖掉真正原因。
	var total: int = _pass + _fail
	if total != EXPECTED_CHECKS:
		print("CHECKS=%d FAILS=%d EXPECTED=%d" % [total, _fail, EXPECTED_CHECKS])
		print("[LAB-TEST FAIL] 断言项数 %d != EXPECTED_CHECKS %d（有检查被跳过）" % [total, EXPECTED_CHECKS])
		quit(1)
		return
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [total, _fail, EXPECTED_CHECKS])
	if _fail > 0:
		print("[LAB-TEST FAIL]")
		quit(1)
		return
	print("[LAB-TEST PASS]")
	quit(0)


func _chk(cond: bool, ok_msg: String, bad_msg: String) -> void:
	if cond:
		_pass += 1
		print("  PASS  " + ok_msg)
	else:
		_fail += 1
		print("  FAIL  " + bad_msg)
