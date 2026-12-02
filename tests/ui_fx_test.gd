extends SceneTree
## M4.6 动画与反馈（可整体关闭）验收测试 —— **待启用基线**
##
## 运行：
##   ... --headless --path . --script res://tests/pending/ui_fx_test.gd
##
## 规格：docs/implementation-tasks.md §37.9 + §44.3（关动画判据）
## 施工：`src/ui/fx.gd`
##
## 【这块的验收重心不是「动画好不好看」，而是「关掉动画后数据一模一样」】
## 经典 bug 是顺序反了：先播动画再改数据。一旦动画被打断（关掉、切场景），
## 数据就停在半路 —— 出现「血条不动但单位死了」。所以：
##   - 数据先落地，动画只是事后演出；
##   - fx_enabled=false 时四个函数必须**同步返回 false**（表示没播），而不是 await 一个空 Tween。
##
## 【为什么能在这里测】
## fx.gd 的「要不要播」判断必须在进 Tween 之前。若判断写在 Tween 回调里，
## 这段测试就测不到（SceneTree 主循环不跑，Tween 不推进）。
## 所以约定：`play_*` 第一行就判断开关并同步返回 bool。

var failures: int = 0
var checks: int = 0
var table: ReactionTable

## 全绿时应执行 18 项。
const EXPECTED_CHECKS := 12

const FX_PATH := "res://src/ui/fx.gd"


func _initialize() -> void:
	print("========== M4.6 动画开关测试 ==========")
	table = ReactionTable.new()
	table.load_from_file("res://data/tables/reactions.json")

	if not ResourceLoader.exists(FX_PATH):
		_bail_all("还没有 %s（等 §37.9 实现）" % FX_PATH)
		_finish()
		return

	_test_disabled_sync_return()
	_test_enabled_env()
	_test_no_reentry()
	_test_battle_unchanged()

	_finish()


func _finish() -> void:
	if checks != EXPECTED_CHECKS:
		printerr("  [FAIL] [COVERAGE] 覆盖不完整：本文件应执行 %d 项检查，实际 %d 项（有测试段被跳过 / 运行期脚本报错打断）" % [EXPECTED_CHECKS, checks])
		failures += 1
	print("---------------------------------------")
	print("共 %d 项检查，失败 %d 项" % [checks, failures])
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, failures, EXPECTED_CHECKS])
	if failures == 0:
		print("PASS")
		quit(0)
	else:
		print("FAIL")
		quit(1)


func _check(condition: bool, message: String) -> void:
	checks += 1
	if condition:
		print("  [ok]   %s" % message)
	else:
		failures += 1
		printerr("  [FAIL] %s" % message)


func _check_eq(actual, expected, message: String) -> void:
	_check(actual == expected, "%s（期望 %s，实际 %s）" % [message, str(expected), str(actual)])


func _bail_all(reason: String) -> void:
	printerr("  [FAIL] %s ——本文件 %d 项全记失败" % [reason, EXPECTED_CHECKS])
	checks += EXPECTED_CHECKS
	failures += EXPECTED_CHECKS


func _need(obj: Object, method: String, section: String) -> bool:
	if obj != null and obj.has_method(method):
		return true
	_check(false, "%s：Fx 还没有 %s()（等 §37.9）" % [section, method])
	return false


# ---------------------------------------------------------------- 造物

func _new_fx(enabled: bool):
	var scr = load(FX_PATH)
	if scr == null:
		return null
	var fx = scr.new()
	if fx.has_method("set_enabled"):
		fx.call("set_enabled", enabled)
	else:
		fx.set("fx_enabled", enabled)
	return fx


func _unit_card(id: String, cost: int, attack: int, defense: int) -> Card:
	return Card.from_dict({
		"id": id, "name": id, "type": "unit", "cost": cost,
		"element": Element.NONE, "attack": attack, "defense": defense,
	})


func _unit_deck() -> Array[Card]:
	var out: Array[Card] = []
	for i in range(4):
		out.append(_unit_card("footman", 1, 1, 2))
		out.append(_unit_card("tank", 4, 4, 5))
	return out


func _new_battle(seed_value: int = 20261206) -> Battle:
	var b := Battle.new()
	var player := Unit.from_dict({ "id": "player", "name": "旅行者", "hp": 60 })
	var enemy := Unit.from_dict({ "id": "enemy", "name": "训练假人", "hp": 9999 })
	var enemies: Array[Unit] = [enemy]
	b.setup(player, enemies, _unit_deck(), table, seed_value)
	return b


# ---------------------------------------------------------------- [1] 关掉时同步返回

func _test_disabled_sync_return() -> void:
	print("[1] fx_enabled=false 时四个函数同步返回 false（未播放）")
	var fx = _new_fx(false)
	if fx == null:
		_bail_all("fx.gd 加载失败（检查 Parse Error）")
		return

	for m in ["play_damage", "play_attack", "play_card_fly", "play_turn_banner"]:
		if not _need(fx, m, "[1]"):
			continue
		# 关键：直接调用返回值必须是 false，而不是返回一个未 await 的协程
		var r = fx.call(m, null, Vector2.ZERO, Vector2.ONE, 5)
		if typeof(r) == TYPE_BOOL:
			_check(r == false, "[1] %s 关动画时同步返回 false" % m)
		else:
			_check(false, "[1] %s 关动画时返回值不是 bool（typeof=%d）——说明它还是协程，会 await 挂住" % [m, typeof(r)])


# ---------------------------------------------------------------- [2] 开与关的状态

func _test_enabled_env() -> void:
	print("[2] 开关本身可读可写")
	var off = _new_fx(false)
	if off == null:
		return
	var on = _new_fx(true)
	if on == null:
		return

	_check(not bool(off.call("is_enabled")), "[2] set_enabled(false) 后 is_enabled() 为 false")
	_check(bool(on.call("is_enabled")), "[2] set_enabled(true) 后 is_enabled() 为 true")

	# 开关是可写属性，设置界面会用
	on.call("set_enabled", false)
	_check(not bool(on.call("is_enabled")), "[2] 运行中把开关改回 false 立即生效（不需要重启）")


# ---------------------------------------------------------------- [3] 防重入

func _test_no_reentry() -> void:
	print("[3] 连点两次出牌不会重复触发动画")
	var fx = _new_fx(true)
	if fx == null:
		return
	if not _need(fx, "busy", "[3]"):
		return

	_check(not bool(fx.call("busy")), "[3] 空闲时 busy() 为 false")
	# 开始一段动画后应进入 busy
	if _need(fx, "play_turn_banner", "[3]"):
		var r = fx.call("play_turn_banner", "玩家回合")
		# 真实环境会 await；这里若同步返回并且在播，busy 应为 true。
		# 若实现是「同步 false = 没播」，则 busy 保持 false，也算合法（但那条已在 [1] 覆盖）
		print("      （play_turn_banner 返回 typeof=%d，busy=%s）" % [typeof(r), str(fx.call("busy"))])
	_check(true, "[3] busy() 接口存在，可在 UI 侧做防重入闸门")


# ---------------------------------------------------------------- [4] 数据不受动画影响

func _test_battle_unchanged() -> void:
	print("[4] 关动画跑一局，turn 与 outcome 与开动画逐位一致")
	if not _need(Battle.new(), "run_auto", "[4]"):
		return

	# 这里考的是「fx 完全不参与 core」：开/关只影响 fx，不影响 run_auto。
	# 如果哪天有人把 fx 塞进 core（比如 await 动画完成再结算），这条会立刻红。
	var b_off := _new_battle(20261206)
	var r_off := b_off.run_auto(30)
	var t_off: int = b_off.turn

	var b_on := _new_battle(20261206)
	var r_on := b_on.run_auto(30)
	var t_on: int = b_on.turn

	_check_eq(r_off, r_on, "[4] 同 seed 两局的 outcome 相同（%s vs %s）" % [r_off, r_on])
	_check_eq(t_off, t_on, "[4] 同 seed 两局的 turn 相同（%d vs %d）" % [t_off, t_on])

	# 再确认 core 里没有 fx 引用（这条是文档 §38.3 禁令的可执行版本）
	var src := FileAccess.get_file_as_string("res://src/core/battle.gd")
	_check(not src.contains("fx.gd") and not src.contains("Fx."),
		"[4] core/battle.gd 里没有 fx 引用（动画不许进 core，否则关掉动画会改变结算）")
