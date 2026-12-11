extends SceneTree
## 攻击特效专项自检：**「打击感拉满」与「播完自己消失」同时成立**。
##
## 用法（不加 --headless，虽然本脚本不取像素，但保持与 anim_capture 一致的环境）：
##   godot --path . --script res://tools/fx_probe_attack.gd
## 末行固定输出 `CHECKS=n FAILS=0 EXPECTED=n`。
##
## 【这个脚本要钉住的三件事】
## 1. `attack()` 一调用就**同步**有东西上场（> 0 个子节点）。
##    它是本轮「攻击太弱」的修复对象：旧版 8 个落点结算块各写各的力度，
##    现在统一走 `_hit_impact()`，节点数应当稳定在 40+ 而不是个位数。
## 2. 演出要有**分量**：0.20s 与 0.45s 两个时刻都还必须有节点在播。
##    —— 这条是防「改回一闪就没」。实测 anim_capture 的 f08 拍在演出时钟 ~0.39s，
##    若演示在 0.36s 就收干净，那张截图必然是空场，vision 只能判「没有攻击特效」。
## 3. **绝不泄漏**：0.80s 之后必须回到 0，并且再等一段仍然是 0。
##    用户原话「粒子特效有的显示完忘记删除了」就是这一类 —— 漏一个 queue_free
##    不报错、不崩、只是场上节点单调增长。
##
## 【为什么按真实毫秒等，而不是只数帧】见 fx_leak_check.gd 的同类说明：
## 帧数在快机器上可能只过了几十毫秒，长演出还没到释放时间，
## 会把「还没播完」误判成泄漏。所以这里用 Time.get_ticks_msec() 做真实时钟下限。

## 演出时长的两条硬边界（任务要求 0.45~0.6s，这里留一点余量）
const MIN_ALIVE_MS := 450      # 0.45s 时还必须活着
const SETTLED_MS := 800        # 0.80s 时必须已经清空（任务对 attack() 的硬指标）
## 七种 attack_style 的收尾预算单独放宽到 1.3s。
## 【为什么不能和 attack() 共用 800ms】各形态链路长度本来就不同：magic 的命中是
## 「0.26s 延迟后才炸」，再叠上命中粒子 0.50s 的寿命，最后一批节点在 ~0.77s 才释放，
## 和 0.80s 只差 30ms —— 机器一慢就会假红。这不是泄漏（实测 0.77s 后严格为 0），
## 是「预算和实际贴太近」。给足余量，断言才是在测泄漏而不是在测帧率。
const STYLE_SETTLED_MS := 1300
const RECHECK_MS := 1600       # 再往后仍必须是 0

## 检查项总数：基线 1 + attack 4 + 7 种 attack_style 各 1 + 收尾 1 = 13
const EXPECTED_CHECKS := 13

const C := Vector2(560, 400)

var checks: int = 0
var fails: int = 0
var lay: Control = null


func _initialize() -> void:
	print("========== 攻击特效专项自检 ==========")

	# SceneTree._initialize 阶段 root 自己还没进树，先等两帧再挂层，
	# 否则 _ready 里的 _fit_size()/size_changed 会在「不在树里」的对象上跑。
	await process_frame
	await process_frame

	lay = load("res://src/ui/fx_layer.gd").new()
	root.add_child(lay)
	# 给一个和真实战斗界面一致的尺寸：1280x800。
	# 不给的话 Control 是 0x0，_fit_size() 拿到的是 0，虽然不影响计数，但别再引入变量。
	lay.size = Vector2(1280, 800)
	await process_frame

	# [1] 基线
	_ok(_count() == 0, "[1] 新演出层基线为 0 节点（实际 %d）" % _count())

	# ---- [2..5] attack() 的峰值 / 分量 / 收尾
	var to: Vector2 = C + Vector2(148, 0)
	lay.call("attack", C, to, Color(0.92, 0.55, 0.32))
	var peak: int = _count()
	_ok(peak > 0, "[2] attack() 调用后立刻有特效节点（%d）" % peak)

	await _sleep_ms(200)
	var at_200: int = _count()
	_ok(at_200 > 0, "[3] 0.20s 时仍在播（%d 节点）" % at_200)

	await _sleep_ms(MIN_ALIVE_MS - 200)
	var at_450: int = _count()
	_ok(at_450 > 0, "[4] 0.45s 时仍有节点（%d）—— 演出有分量，不是一闪就没" % at_450)

	await _sleep_ms(SETTLED_MS - MIN_ALIVE_MS)
	var at_800: int = _count()
	_ok(at_800 == 0, "[5] 0.80s 后完全清空（残留 %d）" % at_800)

	# ---- [6..12] 七种 attack_style 各自也必须收干净
	# 「攻击」在实际对局里走的是 battle_screen._attack → fx_layer.attack_style(style)，
	# 而 attack() 只是一条接口。两条路径都要保护，否则只测一条 = 只保护一条。
	var styles := ["slash", "thrust", "blunt", "arrow", "magic", "claw", "fist"]
	for st in styles:
		lay.call("attack_style", C, C + Vector2(140, 0), st, Color(0.85, 0.62, 0.34), "")
		var p: int = _count()
		await _sleep_ms(STYLE_SETTLED_MS)
		var left: int = _count()
		_ok(p > 0 and left == 0,
			"[%d] attack_style(%s) 有峰值且播完清空（峰值 %d，残留 %d）" % [
				6 + styles.find(st), st, p, left])

	# ---- [13] 收尾：再确认一次没有「延迟出现的残留」
	await _sleep_ms(RECHECK_MS - STYLE_SETTLED_MS)
	_ok(_count() == 0, "[13] 再空闲 0.3s 后依然 0 节点（无延迟出现的残留）")

	_finish()


func _count() -> int:
	if lay == null:
		return -1
	return lay.get_child_count()


## 按**真实毫秒**等（不是数帧）。每帧检查一次，够时长就返回。
func _sleep_ms(ms: int) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < ms:
		await process_frame


func _ok(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		fails += 1
		print("  FAIL  ", msg)
	else:
		print("  PASS  ", msg)


func _finish() -> void:
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, EXPECTED_CHECKS])
	if checks != EXPECTED_CHECKS:
		print("FAIL")
	elif fails == 0:
		print("PASS")
	else:
		print("FAIL")
	quit()
