extends SceneTree
## 卡牌工坊页签自检：两个工具都能在壳里建出来，且能互相切换。
##
## 为什么要这份自检：工坊是「内嵌别的场景」的结构，最容易出的问题是
## 场景路径写错、被内嵌的工具 set_anchors 后被压成 0 高、或者切页签时
## 把另一个工具的 visible 状态搞乱。这些都不会报错，只会白屏。

var checks: int = 0
var fails: int = 0
const EXPECTED_CHECKS := 9
var _scene = null


func _initialize() -> void:
	print("========== 卡牌工坊页签自检 ==========")
	_scene = load("res://scenes/workshop.tscn").instantiate()
	root.add_child(_scene)
	await process_frame
	await process_frame
	await process_frame

	_ok(_scene != null, "[1] workshop.tscn 实例化")
	if _scene == null:
		_finish()
		return

	var maker = _scene.get("_maker")
	_ok(maker != null, "[2] 默认页签已建出「卡片制作」")
	_ok(_scene.get("_decks") == null, "[3] 未点过的页签还没建（懒加载）")

	# 切到牌组构筑
	_scene.call("_show_tab", "deck")
	await process_frame
	var deck = _scene.get("_decks")
	_ok(deck != null, "[4] 切页签后建出「牌组构筑」")
	_ok(str(_scene.get("_tab")) == "deck", "[5] 当前页签 = deck")
	_ok(maker != null and not (maker as Control).visible, "[6] 切走后「卡片制作」被隐藏")
	_ok(deck != null and (deck as Control).visible, "[7] 「牌组构筑」可见")
	_ok(deck != null and (deck as Control).size.y > 200.0,
		"[8] 内嵌工具没有被压扁（高 %.0f）" % ((deck as Control).size.y if deck != null else 0.0))

	# 切回来：不能重复实例化
	_scene.call("_show_tab", "maker")
	await process_frame
	var holder = _scene.get("_holder")
	_ok(holder != null and (holder as Node).get_child_count() <= 2,
		"[9] 来回切不重复实例化（子节点 %d）" % ((holder as Node).get_child_count() if holder != null else -1))
	_finish()


func _ok(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  [ok] %s" % msg)
	else:
		fails += 1
		print("  [FAIL] %s" % msg)


func _finish() -> void:
	print("----------------------------------------")
	print("共 %d 项检查，失败 %d 项" % [checks, fails])
	if checks != EXPECTED_CHECKS:
		fails += 1
		print("  [COVERAGE] 实际 %d 项，期望 %d 项" % [checks, EXPECTED_CHECKS])
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, EXPECTED_CHECKS])
	if fails == 0:
		print("WORKSHOP PASS")
	else:
		print("WORKSHOP FAIL")
	quit(0 if fails == 0 else 1)
