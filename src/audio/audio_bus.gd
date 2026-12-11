class_name AudioBus
extends Node
## 全局音效总线。三个播放池（sfx 8 声道轮转 / ui / music），按 id 找
## `assets/audio/<id>.wav` 播放，找不到就静默跳过。
##
## 规格：tools/audio_check.gd + 任务书 §音效系统
##
## 【为什么用 static var 懒加载单例，而不是 autoload】
## autoload 要在 project.godot 里注册，那是项目级配置改动 —— 本轮写权限不含它。
## static var 懒加载的代价是「第一次 instance() 时才建节点」，好处是
## 任何脚本（含 headless 测试脚本）都能直接 `AudioBus.instance()`，
## 不依赖场景树里预先摆好一个节点。
##
## 【为什么 load() 失败还要再手写一个 WAV 解析兜底】
## Godot 的 .wav 要经过「导入」才能被 `load()` 当成 AudioStreamWAV 读出来，
## 而 headless 验收（audio_check.gd）可能在首次导入之前就跑 —— 那时
## `load()` 返回 null，音效名存实亡。这里在 ResourceLoader.exists() 为假时
## 自己按 RIFF 头解析，保证「文件在就能出声」，与导入状态无关。
##
## 【为什么同一 id 要 50ms 去重】
## 一次 AOE 结算可能在同一帧对 6 个单位各播一次 `damage`；不去重的话
## 6 个完全相同的声音叠加 = 幅度翻 6 倍，直接爆音（比听不见更糟）。

const AUDIO_DIR := "res://assets/audio"
const SFX_CHANNELS := 8
## 同一 id 的最小重触发间隔（毫秒）。低于它的重复触发直接丢弃。
const DEDUPE_MS := 50
## 0.0 音量的 dB 表示。Godot 里 0 线性 = -inf dB，用一个够小的常量代替。
const SILENT_DB := -80.0

## 音效总开关。关掉时 play() 直接 return（不加载、不留状态）。
var enabled: bool = true

## 音量（线性 0.0~1.0）。改它请走 set_sfx_volume / set_music_volume，
## 那两个会把值换算成 dB 分发到播放池上。
var sfx_volume: float = 0.8
var music_volume: float = 0.5

static var _inst: AudioBus = null

var _sfx_players: Array[AudioStreamPlayer] = []
var _ui_player: AudioStreamPlayer = null
var _music_player: AudioStreamPlayer = null
var _sfx_cursor: int = 0

## id -> AudioStream（含 null 结果：不存在也缓存成 null，避免每次都去摸磁盘）
var _cache: Dictionary = {}
## id -> 上次播放的毫秒时间戳（去重用）
var _last_ms: Dictionary = {}
var _pool_ready: bool = false


## 全局单例。已经在场景树里的实例优先复用（避免同进程出现两个 AudioBus）。
static func instance() -> AudioBus:
	if _inst != null and is_instance_valid(_inst):
		return _inst
	var loop := Engine.get_main_loop() as SceneTree
	if loop != null and loop.root != null:
		for c in loop.root.get_children():
			if c is AudioBus:
				_inst = c
				return _inst
		var made := AudioBus.new()
		made.name = "AudioBus"
		loop.root.add_child(made)
		_inst = made
		return _inst
	# 没有 SceneTree（极少数纯脚本环境）：返回一个游离实例，池子会在首次 play 时补建。
	_inst = AudioBus.new()
	return _inst


## 供 audio_check 判断「这个 id 是否真的有素材」。
func has_sound(id: String) -> bool:
	return _stream_for(id) != null


func _ready() -> void:
	_ensure_pool()


# ================================================================ 播放

## 播一个音效。找不到素材 / 被禁用 / 撞上 50ms 去重窗口 → 静默返回。
## volume_db 是**叠加**在总线音量之上的额外增益（正数更响）。
func play(id: String, volume_db: float = 0.0) -> void:
	if not enabled or id == "":
		return
	if not _can_play():
		return
	if _deduped(id):
		return
	var stream := _stream_for(id)
	if stream == null:
		# 素材缺失是「正常情况」（占位音效可能还没生成），warn 一行就好，绝不报错。
		push_warning("[AudioBus] 缺少音效素材：%s" % id)
		return
	_ensure_pool()
	var p := _next_sfx_player()
	if p == null:
		return
	p.stream = stream
	p.volume_db = _sfx_db() + volume_db
	p.play()


## ui 池（按钮/提示这类不该和被 8 声道抢占的短音）。
func play_ui(id: String, volume_db: float = 0.0) -> void:
	if not enabled or id == "":
		return
	if not _can_play():
		return
	if _deduped(id):
		return
	var stream := _stream_for(id)
	if stream == null:
		push_warning("[AudioBus] 缺少 UI 音效素材：%s" % id)
		return
	_ensure_pool()
	if _ui_player == null:
		return
	_ui_player.stream = stream
	_ui_player.volume_db = _sfx_db() + volume_db
	_ui_player.play()


## 背景音乐。同一时刻只留一首（换曲 = 换 stream 重播）。
func play_music(id: String, volume_db: float = 0.0) -> void:
	if not enabled or id == "":
		return
	if not _can_play():
		return
	var stream := _stream_for(id)
	if stream == null:
		push_warning("[AudioBus] 缺少音乐素材：%s" % id)
		return
	_ensure_pool()
	if _music_player == null:
		return
	_music_player.stream = stream
	_music_player.volume_db = _music_db() + volume_db
	_music_player.play()


func stop_music() -> void:
	if _music_player != null:
		_music_player.stop()


# ================================================================ 音量

## 0.0~1.0。越界一律夹到区间内（配置被手改成 -3 或 20 也不该炸）。
func set_sfx_volume(v: float) -> void:
	sfx_volume = clampf(v, 0.0, 1.0)
	_ensure_pool()
	for p in _sfx_players:
		p.volume_db = _sfx_db()
	if _ui_player != null:
		_ui_player.volume_db = _sfx_db()


func set_music_volume(v: float) -> void:
	music_volume = clampf(v, 0.0, 1.0)
	_ensure_pool()
	if _music_player != null:
		_music_player.volume_db = _music_db()


# ================================================================ 内部

## 50ms 去重。命中返回 true（本次不播）。
func _deduped(id: String) -> bool:
	var now := Time.get_ticks_msec()
	var last = _last_ms.get(id, null)
	if last != null and now - int(last) < DEDUPE_MS:
		return true
	_last_ms[id] = now
	return false


## 能不能真的发声。
## 【为什么要这层判断】AudioStreamPlayer.play() 在节点不在场景树里时会打
## 「Playback can only happen when a node is inside the scene tree」的 ERROR。
## 那行 ASSERT 在 headless 下也会刷屏，而它并不是我们的 bug ——
## 所以先判断，不在树里就当「静音」，不调 play()。
func _can_play() -> bool:
	return is_inside_tree()


func _sfx_db() -> float:
	return linear_to_db(sfx_volume) if sfx_volume > 0.0001 else SILENT_DB


func _music_db() -> float:
	return linear_to_db(music_volume) if music_volume > 0.0001 else SILENT_DB


## 建池。可以重复调用（幂等）：单例可能在没进场景树时就被 new 出来。
func _ensure_pool() -> void:
	if _pool_ready:
		return
	_pool_ready = true
	for i in range(SFX_CHANNELS):
		var p := AudioStreamPlayer.new()
		p.name = "Sfx%d" % i
		p.volume_db = _sfx_db()
		add_child(p)
		_sfx_players.append(p)
	_ui_player = AudioStreamPlayer.new()
	_ui_player.name = "Ui"
	_ui_player.volume_db = _sfx_db()
	add_child(_ui_player)
	_music_player = AudioStreamPlayer.new()
	_music_player.name = "Music"
	_music_player.volume_db = _music_db()
	add_child(_music_player)


## 轮转取下一个声道。优先挑「已经放完」的那一路，避免硬切掉正在响的尾巴；
## 实在都在响就按游标强取（宁可切掉也不静音）。
func _next_sfx_player() -> AudioStreamPlayer:
	if _sfx_players.is_empty():
		return null
	for i in range(_sfx_players.size()):
		var idx := (_sfx_cursor + i) % _sfx_players.size()
		if not _sfx_players[idx].playing:
			_sfx_cursor = (idx + 1) % _sfx_players.size()
			return _sfx_players[idx]
	var p := _sfx_players[_sfx_cursor]
	_sfx_cursor = (_sfx_cursor + 1) % _sfx_players.size()
	return p


## 取音频流。命中缓存直接返回（null 也缓存）。
func _stream_for(id: String) -> AudioStream:
	if _cache.has(id):
		return _cache[id]
	var stream := _load_stream(id)
	_cache[id] = stream
	return stream


func _load_stream(id: String) -> AudioStream:
	var path := "%s/%s.wav" % [AUDIO_DIR, id]
	if not FileAccess.file_exists(path):
		return null
	# 走 Godot 的导入资源（有 .import 时最省事，还能吃到引擎的格式优化）
	if ResourceLoader.exists(path):
		var res := load(path)
		if res is AudioStream:
			return res
	# 兜底：自己解析 WAV。headless 首次运行、.import 还没生成时走这里。
	return _parse_wav(path)


## 最小 RIFF/WAVE 解析器：只支持本项目自己产出的
## 「PCM / 单声道 / 16-bit」（tools/gen_sfx.py 的输出格式）。
## 其余格式返回 null —— 宁可不出声，也不要把 8-bit/stereo 的数据当 16-bit 播成噪音。
func _parse_wav(path: String) -> AudioStream:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_warning("[AudioBus] 打不开音频文件：%s" % path)
		return null
	var total := f.get_length()
	if total < 44:
		f.close()
		push_warning("[AudioBus] 音频文件过短，不是合法 WAV：%s" % path)
		return null
	var bytes := f.get_buffer(total)
	f.close()
	if bytes.slice(0, 4).get_string_from_ascii() != "RIFF":
		push_warning("[AudioBus] 不是 RIFF 文件：%s" % path)
		return null
	if bytes.slice(8, 12).get_string_from_ascii() != "WAVE":
		push_warning("[AudioBus] 不是 WAVE 文件：%s" % path)
		return null

	var channels := 1
	var rate := 44100
	var bits := 16
	var pcm := PackedByteArray()
	var pos := 12
	while pos + 8 <= bytes.size():
		var cid := bytes.slice(pos, pos + 4).get_string_from_ascii()
		var size := bytes.decode_u32(pos + 4)
		var body := pos + 8
		if cid == "fmt ":
			if body + 16 > bytes.size():
				break
			channels = bytes.decode_u16(body + 2)
			rate = bytes.decode_u32(body + 4)
			bits = bytes.decode_u16(body + 14)
		elif cid == "data":
			pcm = bytes.slice(body, mini(body + size, bytes.size()))
			break
		# 块按偶数字节对齐（RIFF 规范），否则下一个块头会错位 1 字节。
		pos = body + size + (size & 1)

	if pcm.is_empty():
		push_warning("[AudioBus] WAV 里没有 data 块：%s" % path)
		return null
	if bits != 16 or channels != 1:
		push_warning("[AudioBus] 只支持 16-bit 单声道 WAV，跳过：%s" % path)
		return null

	var st := AudioStreamWAV.new()
	st.format = AudioStreamWAV.FORMAT_16_BITS
	st.mix_rate = rate
	st.stereo = false
	st.data = pcm
	return st
