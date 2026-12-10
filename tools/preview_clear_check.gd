extends SceneTree
## 回归：伤害预览徽标（含骷髅三件套）必须能被 clear_damage_previews() 全部清掉。
##
## 用户报的现象：「攻击指示骷髅头应当在取消指示之后消失」= 取消后骷髅还留在屏上。
## 根因：damage_preview() 里骷髅本体（Polygon2D）、两只眼窝、三颗牙缝是
## **独立节点**，旧版没打 PREVIEW_META，clear_damage_previews() 扫不到。
## 这个脚本直接构造「致命」预览（lethal=true 才画骷髅），再清，数剩余节点。
var checks := 0
var fails := 0


func _initialize() -> void:
	print("========== 伤害预览清理（骷髅残留回归） ==========")
	var lay = load("res://src/ui/fx_layer.gd").new()
	root.add_child(lay)
	await process_frame

	var c := Vector2(640, 400)

	# [1] 致命预览（骷髅）画完，层里应该有节点
	lay.call("damage_preview", c, 5, true, false)
	await process_frame
	var n1 := _count(lay)
	_ok(n1 > 0, "[1] 致命预览（骷髅）画出了节点（%d 个）" % n1)

	# [2] 清掉之后必须归零 —— 这就是用户报的 bug 的判据
	lay.call("clear_damage_previews")
	await process_frame
	await process_frame
	var n2 := _count(lay)
	_ok(n2 == 0, "[2] clear 后层里没有残留节点（剩 %d 个，应为 0）" % n2)

	# [3] 普通扣血预览同样要能清掉
	lay.call("damage_preview", c, 3, false, false)
	await process_frame
	lay.call("clear_damage_previews")
	await process_frame
	await process_frame
	_ok(_count(lay) == 0, "[3] 普通数字预览 clear 后无残留（剩 %d）" % _count(lay))

	# [4] 混挂：两个致命 + 一个普通，一次 clear 全清
	lay.call("damage_preview", c, 5, true, false)
	lay.call("damage_preview", c + Vector2(100, 0), 4, true, true)
	lay.call("damage_preview", c + Vector2(200, 0), 2, false, false)
	await process_frame
	var n4 := _count(lay)
	lay.call("clear_damage_previews")
	await process_frame
	await process_frame
	_ok(n4 > 0 and _count(lay) == 0, "[4] 多个预览一次清干净（清前 %d，清后 %d）" % [n4, _count(lay)])

	_finish()


func _count(n: Node) -> int:
	var t := 0
	for c in n.get_children():
		if is_instance_valid(c):
			t += 1 + _count(c)
	return t


func _ok(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  [ok]   ", msg)
	else:
		fails += 1
		print("  [FAIL] ", msg)


func _finish() -> void:
	print("CHECKS=%d FAILS=%d" % [checks, fails])
	quit(0 if fails == 0 else 1)
