extends "res://src/ui/battle_screen.gd"
## 性能探针用的「战斗界面子类」——**只在 tools/perf_check.gd 里用**，不进游戏。
##
## 【为什么要有这个文件】
## perf_check 要统计 battle_screen 内部到底调了多少次 _refresh() / snapshot()。
## 但 battle_screen.gd 不归本轮改（别人在并行改它），不能往里加计数器。
## 于是这里用 GDScript 的 `extends "路径"` 做一个子类，把要观测的几个方法包一层
## `super()` —— 被观测的文件一行都不动，行为逐位一致（子类只加计数）。
##
## 【注意文件名不带下划线前缀】原来的名字是 `_perf_probe_screen.gd`，
## 被别的 agent 当成「临时脚本」清理掉了。改成正式名字后不会再被误删。
##
## 【怎么接上】perf_check.gd 里必须 `set_script()` 再 `add_child()`：
##     _scene = ps.instantiate()
##     _scene.set_script(probe)      # 必须在 add_child 之前
##     root.add_child(_scene)
## 晚了就会漏掉 _ready() 里那一次 _refresh()。

# ---- 计数器（perf_check.gd 用 .get("xxx_calls") 读）
var refresh_calls: int = 0           ## _refresh() 被调用的次数
var fx_state_calls: int = 0          ## _fx_state() 被调用的次数（每次含 1 次全量快照）
var nation_of_calls: int = 0         ## _nation_of() 被调用的次数（每次 1 次全量快照）
var hq_skill_of_calls: int = 0       ## _hq_skill_of() 被调用的次数（每次 1 次全量快照）
var energy_now_calls: int = 0        ## _energy_now() 被调用的次数（每次 1 次全量快照）

# ---- 累计耗时（微秒），只统计 _refresh() 自己花的时间
var refresh_us_total: int = 0


## 归零（perf_check 在热身结束时不需要重置，用差值法；这里留给手动调试用）。
func _reset_probe() -> void:
	refresh_calls = 0
	fx_state_calls = 0
	nation_of_calls = 0
	hq_skill_of_calls = 0
	energy_now_calls = 0
	refresh_us_total = 0


# ================================================================ 被观测的方法
# 每个都是「计数 + 计时 + 完全转交给父类」，不改变任何行为。

func _refresh() -> void:
	refresh_calls += 1
	var t0: int = Time.get_ticks_usec()
	super()
	refresh_us_total += Time.get_ticks_usec() - t0


func _fx_state() -> Dictionary:
	fx_state_calls += 1
	return super()


func _nation_of(u: Unit) -> String:
	nation_of_calls += 1
	return super(u)


func _hq_skill_of(hq: Unit) -> Dictionary:
	hq_skill_of_calls += 1
	return super(hq)


func _energy_now() -> int:
	energy_now_calls += 1
	return super()


# ================================================================ 对外读口
## 这一帧以来 snapshot() 的总调用次数（按已知的调用来折算）。
## 注意：这不是「引擎级」的精确统计，而是「已知哪几个方法会调 snapshot、
## 每个各调几次」的折算。好处是不必改 battle.gd / battle_screen.gd。
##
## 已知的调用关系：
##   _refresh()      1 次（`var sheet := battle.snapshot()`）+ 悬停时可能第 2 次
##   _fx_state()     1 次（函数体第一行）
##   _nation_of()    1 次
##   _hq_skill_of()  1 次
##   _energy_now()   1 次
## 所以下限 = 上面五个计数之和。_refresh 里悬停分支那一次没单独计（要 hook
## 到更细的地方），因此实测值会略低于真值 —— 对「优化前后对比」没有影响。
func snapshot_calls() -> int:
	return refresh_calls + fx_state_calls + nation_of_calls \
		+ hq_skill_of_calls + energy_now_calls
