extends SceneTree
## 音效系统自检（headless）。
##
## 用法：
##   godot --headless --path . --script res://tools/audio_check.gd
## 输出末行固定为 `CHECKS=n FAILS=m`，FAILS=0 才算过。
##
## 【为什么必须有这条】音效是「出错也不会崩」的那类代码：文件找不到、
## 音量设成 0、单例建了两个，全都不会抛异常，只是听不见 / 听错。
## 这类静默失效必须靠断言钉住，否则要等到有人戴耳机打一局才发现。
##
## 【为什么不测「听感」】headless 下音频驱动是 dummy，拿不到波形。
## 音色本身由 tools/gen_sfx.py 的合成逻辑保证，这里只验证**管线**：
## 素材齐不齐、能不能播、容不容错、音量变量有没有真的写进去。

const IDS := [
	"card_play", "deploy", "attack_hit", "attack_slash", "damage", "heal",
	"shield", "shield_break", "death", "reaction", "turn_start", "turn_end",
	"hq_hit", "win", "lose", "button", "error",
]

const AUDIO_DIR := "res://assets/audio"
const MIN_SEC := 0.1
const MAX_SEC := 1.2

var _checks: int = 0
var _fails: int = 0
var _bus: AudioBus = null


func _initialize() -> void:
	print("========== 音效系统自检 ==========")

	# 【必须先等两帧】SceneTree._initialize 阶段 root 自己还没进树
	# （实测 root.is_inside_tree() == false）。这时 add_child 到 root 上的节点
	# 不算「在树里」，既建不出可用的播放池，play() 还会刷引擎 ERROR。
	await process_frame
	await process_frame

	var bus := AudioBus.instance()
	_bus = bus
	_ok(bus != null, "[1] AudioBus.instance() 有返回")
	if bus == null:
		await _finish()
		return

	# ---- 单例
	var bus2 := AudioBus.instance()
	_ok(bus2 == bus, "[2] 两次 instance() 返回同一个对象")
	_ok(bus.is_inside_tree(), "[3] 单例已挂进场景树（池子才能正常建）")
	_ok(bus.get_child_count() >= 10,
		"[4] 播放池已建（8 sfx + ui + music，实际 %d）" % bus.get_child_count())

	# ---- 清单：素材齐 + 时长在规格内
	var missing: Array[String] = []
	var offspec: Array[String] = []
	for id in IDS:
		var path := "%s/%s.wav" % [AUDIO_DIR, id]
		if not FileAccess.file_exists(path):
			missing.append(id)
			continue
		var dur := _wav_seconds(path)
		if dur < MIN_SEC or dur > MAX_SEC:
			offspec.append("%s(%.2fs)" % [id, dur])
	_ok(missing.is_empty(), "[5] 17 个音效素材齐全%s" % (
		"" if missing.is_empty() else " 缺：" + ", ".join(missing)))
	_ok(offspec.is_empty(), "[6] 全部时长在 %.1f~%.1fs%s" % [
		MIN_SEC, MAX_SEC, "" if offspec.is_empty() else " 越界：" + ", ".join(offspec)])

	# ---- 每个 id 都能真的被解析成 AudioStream
	var unresolvable: Array[String] = []
	for id in IDS:
		if not bus.has_sound(id):
			unresolvable.append(id)
	_ok(unresolvable.is_empty(), "[7] 每个 id 都能解析出 AudioStream%s" % (
		"" if unresolvable.is_empty() else " 失败：" + ", ".join(unresolvable)))

	# ---- 全部 id 都能 play() 且不报错
	# 【每个之间必须过一帧】同一帧连播 17 个音效，音频线程来不及回收
	# AudioStreamPlayback，进程退出时就会残留「leaked instances」告警。
	# 过一帧 = 让音频线程真的处理过一次，与游戏里「一帧一个音效」的节奏一致。
	bus.enabled = true
	var played := 0
	for id in IDS:
		bus.play(id)
		bus._last_ms.clear()   # 清去重记录，保证每个都真的走一遍播放
		played += 1
		await process_frame
	_ok(played == IDS.size(), "[8] %d 个 id 全部 play() 无异常" % played)

	# ---- 不存在的 id：不崩、不报错
	var crashed := false
	bus.play("no_such_sound_id")
	bus.play("")
	bus.play_ui("also_missing")
	if not is_instance_valid(bus) or bus.get_child_count() < 10:
		crashed = true
	await process_frame
	_ok(not crashed, "[9] 不存在的 id 播放不崩（含空字符串）")

	# ---- 50ms 去重：同 id 连触发只播一次
	bus._last_ms.clear()
	bus.play("button")
	var t0 := int(bus._last_ms.get("button", -1))
	bus.play("button")
	var t1 := int(bus._last_ms.get("button", -1))
	_ok(t0 == t1, "[10] 同一 id 在 50ms 内重复触发被去重（时间戳未刷新）")

	# ---- 音量：内部变量必须真的变，且夹在 0~1
	bus.set_sfx_volume(0.33)
	_ok(is_equal_approx(bus.sfx_volume, 0.33), "[11] set_sfx_volume(0.33) 生效")
	bus.set_music_volume(0.21)
	_ok(is_equal_approx(bus.music_volume, 0.21), "[12] set_music_volume(0.21) 生效")
	bus.set_sfx_volume(5.0)
	_ok(is_equal_approx(bus.sfx_volume, 1.0), "[13] 音量上界被夹到 1.0")
	bus.set_sfx_volume(-3.0)
	_ok(is_equal_approx(bus.sfx_volume, 0.0), "[14] 音量下界被夹到 0.0")

	# ---- 音量真的分发到播放器上（0 静音 = -80dB）
	bus.set_sfx_volume(0.0)
	var muted := true
	for c in bus.get_children():
		if c is AudioStreamPlayer and not (c as AudioStreamPlayer).name.begins_with("Music"):
			if (c as AudioStreamPlayer).volume_db > -79.0:
				muted = false
	_ok(muted, "[15] sfx 音量 0 时播放器全部落到静音 dB")

	# ---- 开关：enabled = false 时 play() 直接 return
	bus.set_sfx_volume(0.8)
	bus.enabled = false
	bus._last_ms.clear()
	bus.play("card_play")
	_ok(not bus._last_ms.has("card_play"), "[16] enabled=false 时 play() 直接返回（未记去重戳）")
	bus.enabled = true

	# ---- 缓存：同一个 id 两次取到的是同一个 AudioStream 实例
	var s1: AudioStream = bus.call("_stream_for", "shield")
	var s2: AudioStream = bus.call("_stream_for", "shield")
	_ok(s1 != null and s1 == s2, "[17] 音频流有缓存（同 id 复用同一实例）")

	await _finish()


## 读 wav 头算时长（秒）。只读文件开头 64 字节，不整份读盘。
func _wav_seconds(path: String) -> float:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return -1.0
	var head := f.get_buffer(mini(64, f.get_length()))
	f.close()
	if head.size() < 44:
		return -1.0
	var byte_rate := head.decode_u32(28)
	var data_size := 0
	var pos := 12
	while pos + 8 <= head.size():
		var cid := head.slice(pos, pos + 4).get_string_from_ascii()
		var size := head.decode_u32(pos + 4)
		if cid == "data":
			data_size = size
			break
		pos += 8 + size + (size & 1)
	if byte_rate <= 0:
		return -1.0
	return float(data_size) / float(byte_rate)


func _ok(cond: bool, msg: String) -> void:
	_checks += 1
	if cond:
		print("  PASS  ", msg)
	else:
		_fails += 1
		printerr("  FAIL  ", msg)


func _finish() -> void:
	print("CHECKS=%d FAILS=%d" % [_checks, _fails])
	# 拆掉单例与播放器，再等几帧才 quit。
	# 【为什么必须等】play() 之后立刻 stop/free/quit，音频线程还没把
	# AudioStreamPlayback 释放掉，引擎退出时就会报
	# 「ObjectDB instances were leaked」「resources still in use」。
	if _bus != null and is_instance_valid(_bus):
		for c in _bus.get_children():
			if c is AudioStreamPlayer:
				(c as AudioStreamPlayer).stop()
				(c as AudioStreamPlayer).stream = null
		_bus._cache.clear()
		for i in range(4):
			await process_frame
		if _bus.get_parent() != null:
			_bus.get_parent().remove_child(_bus)
		_bus.free()
	AudioBus._inst = null
	for i in range(6):
		await process_frame
	quit(0 if _fails == 0 else 1)
