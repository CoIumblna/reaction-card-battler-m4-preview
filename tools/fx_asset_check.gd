extends SceneTree
## 特效素材接口自检（headless，不读像素）。
##
## 运行：
##   "$GODOT" --path . --headless --script res://tools/fx_asset_check.gd
##
## 验的是「接口契约」，不是美术：
##   [1] assets/fx/manifest.json 存在、是合法 JSON、entries 非空
##   [2] 每条登记都字段齐全、key 不重复
##   [3] FxAssetLib 解析出的 key 集合 == manifest 的 key 集合（两边读的是同一份）
##   [4] 每个登记的 key：exists() 为真、mode_of() 落在三态内
##   [5] texture 模式：tex() 真的能拿到贴图（非 null、宽高 > 0）
##   [6] frames 模式：frames() 拿到的张数 == manifest 声明的 frames
##   [7] 不存在的 key：exists()=false / tex()=null / frames()=[] / mode_of()="none"，**不崩**
##   [8] 空 key 同样安全返回 none
##   [9] reload() 真的清缓存：cache_size() 归零，且重查仍能拿到贴图
##
## 【为什么这条必须存在】
## 用户拿到 AI 图之前，这一条是唯一的「零成本验证路径」：
## 不用开游戏、不用看图，跑一遍就知道「接口通不通、清单和目录对不对得上」。
## 它和 tools/fx_asset_manifest.py --check 是互补的：
##   · .py  查「清单 ↔ 磁盘」的**文件层面**一致性（不需要 Godot）
##   · .gd  查「清单 ↔ 引擎」的**加载层面**可用性（真要 load 一遍）
##
## 【为什么 --headless 也能测】
## Texture2D 的加载不依赖渲染服务器；headless 下 Image / ImageTexture 都正常工作。

const Lib := preload("res://src/fx/fx_asset_lib.gd")
const MANIFEST := "res://assets/fx/manifest.json"

## 三态合法值。mode_of() 只能返回这三个之一，多一个都算违约。
const VALID_MODES := ["texture", "frames", "none"]

var _checks: int = 0
var _fails: int = 0
var _expected: int = 0

## 不存在的 key 用这个名字。带前缀确保永远不会跟真素材撞名。
const GHOST_KEY := "zzz_no_such_asset_99999"


func _initialize() -> void:
	print("========== 特效素材接口自检 ==========")

	# ---------- [1] manifest 本体 ----------
	var ok_file := FileAccess.file_exists(MANIFEST)
	_ok(ok_file, "[1] manifest.json 存在（%s）" % MANIFEST)
	if not ok_file:
		_expected = 4
		_finish()
		return

	var txt := ""
	var f := FileAccess.open(MANIFEST, FileAccess.READ)
	if f != null:
		txt = f.get_as_text()
		f.close()

	var parsed: Variant = JSON.parse_string(txt)
	_ok(typeof(parsed) == TYPE_DICTIONARY, "[2] manifest.json 是合法 JSON 且顶层为对象")
	if typeof(parsed) != TYPE_DICTIONARY:
		_expected = 4
		_finish()
		return

	var raw_entries: Variant = (parsed as Dictionary).get("entries", [])
	_ok(typeof(raw_entries) == TYPE_ARRAY and not (raw_entries as Array).is_empty(),
		"[3] entries 是非空数组")

	var rows: Array = []
	if typeof(raw_entries) == TYPE_ARRAY:
		rows = raw_entries as Array

	# ---------- [2] 每条登记的字段完整性 ----------
	var bad_fields: Array = []
	var declared_keys: Array = []
	var dup_keys: Array = []
	var seen := {}
	for row in rows:
		if typeof(row) != TYPE_DICTIONARY:
			bad_fields.append("<非对象>")
			continue
		var d := row as Dictionary
		var k := str(d.get("key", "")).strip_edges()
		var file := str(d.get("file", "")).strip_edges()
		var mode := str(d.get("mode", "")).strip_edges().to_lower()
		if k.is_empty() or file.is_empty() or mode not in ["texture", "frames"]:
			bad_fields.append(k if not k.is_empty() else "<空key>")
		if seen.has(k):
			dup_keys.append(k)
		seen[k] = true
		declared_keys.append(k)

	_ok(bad_fields.is_empty(),
		"[4] 每条登记都有 key / file / 合法 mode（问题条目 %s）" % str(bad_fields))
	_ok(dup_keys.is_empty(), "[5] 登记的 key 不重复（重复 %s）" % str(dup_keys))
	_ok(declared_keys.size() == rows.size(), "[6] 每条都能解析出 key")

	# ---------- [3] 库解析出的 key 集合 == manifest 的 key 集合 ----------
	var lib_keys: Array = Lib.keys()
	var want_keys := declared_keys.duplicate()
	lib_keys.sort()
	want_keys.sort()
	_ok(lib_keys == want_keys,
		"[7] FxAssetLib.keys() 与 manifest 完全一致（库 %d / 清单 %d）" %
		[lib_keys.size(), want_keys.size()])

	# ---------- [4]~[6] 逐条验真实性 ----------
	var not_exists: Array = []
	var bad_mode: Array = []
	var null_tex: Array = []
	var zero_size: Array = []
	var frame_mismatch: Array = []

	for row in rows:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var d := row as Dictionary
		var k := str(d.get("key", "")).strip_edges()
		if k.is_empty():
			continue
		var mode := str(d.get("mode", "texture")).strip_edges().to_lower()

		if not Lib.exists(k):
			not_exists.append(k)
			continue

		var m: String = Lib.mode_of(k)
		if m not in VALID_MODES:
			bad_mode.append("%s=%s" % [k, m])
		if m == "none":
			bad_mode.append("%s=none(但 exists 为真)" % k)

		if mode == "frames":
			var n_want := int(d.get("frames", 0))
			var got: Array = Lib.frames(k)
			if got.size() != n_want:
				frame_mismatch.append("%s %d/%d" % [k, got.size(), n_want])
			# frames 模式的 tex() 必须返回首帧
			if Lib.tex(k) == null:
				null_tex.append(key_label(k, "首帧"))
		else:
			var t: Texture2D = Lib.tex(k)
			if t == null:
				null_tex.append(key_label(k, "tex"))
			elif t.get_width() <= 0 or t.get_height() <= 0:
				zero_size.append(k)

	_ok(not_exists.is_empty(), "[8] 每个登记的 key 都 exists()（缺 %s）" % str(not_exists))
	_ok(bad_mode.is_empty(), "[9] mode_of() 只返回三态之一（越界 %s）" % str(bad_mode))
	_ok(null_tex.is_empty(), "[10] 每个贴图/首帧都能真正拿到 Texture2D（失败 %s）" % str(null_tex))
	_ok(zero_size.is_empty(), "[11] 拿到的贴图宽高都 > 0（异常 %s）" % str(zero_size))
	_ok(frame_mismatch.is_empty(), "[12] frames 模式张数与清单声明一致（不符 %s）" %
		str(frame_mismatch))

	# ---------- [7] 不存在的 key：全链路安全 ----------
	var ghost_exists: bool = Lib.exists(GHOST_KEY)
	_ok(not ghost_exists, "[13] 不存在的 key：exists() 返回 false")
	_ok(Lib.tex(GHOST_KEY) == null, "[14] 不存在的 key：tex() 返回 null（不崩）")
	_ok(Lib.frames(GHOST_KEY).is_empty(), "[15] 不存在的 key：frames() 返回空数组")
	_ok(Lib.mode_of(GHOST_KEY) == "none", "[16] 不存在的 key：mode_of() 返回 none")
	var info_ghost: Dictionary = Lib.info(GHOST_KEY)
	_ok(str(info_ghost.get("mode", "")) == "none", "[17] 不存在的 key：info() 不崩且 mode=none")

	# ---------- [8] 空 key ----------
	_ok(Lib.exists("") == false and Lib.tex("") == null and Lib.mode_of("") == "none",
		"[18] 空 key 同样安全（exists/tex/mode_of 都不崩）")

	# ---------- [9] reload() 清缓存 ----------
	# 先把缓存喂饱：上一轮循环已经查过所有 key
	var before: int = Lib.cache_size()
	_ok(before > 0, "[19] 查询后缓存非空（%d 个 key）" % before)

	Lib.reload()
	_ok(Lib.cache_size() == 0, "[20] reload() 后缓存清空（cache_size=%d）" % Lib.cache_size())

	# reload 之后还得能重新查回来 —— 否则「清缓存」就是「功能坏了」
	var probe_key := ""
	for row in rows:
		if typeof(row) == TYPE_DICTIONARY:
			var k2 := str((row as Dictionary).get("key", ""))
			if not k2.is_empty():
				probe_key = k2
				break
	var re_ok: bool = probe_key.is_empty() or (Lib.exists(probe_key) and Lib.tex(probe_key) != null)
	_ok(re_ok, "[21] reload() 后重新查询仍可用（探针 key=%s）" % probe_key)

	# ---------- [10] 覆盖度自证 ----------
	# 上面 [8]~[12] 是按条循环的「聚合断言」，一条断言背后可能是 N 个素材。
	# 这里把真实覆盖数打出来，避免「0 个素材也全绿」的假通过。
	_ok(lib_keys.size() > 0, "[22] 清单里至少有 1 个 key（否则上面的循环是空转）")

	# ---------- [11] 契约不变式：exists() 为真就必须拿得到贴图 ----------
	# 这是曾经真实踩到过的坑：manifest 没登记、但盘上恰好有同名 PNG 时，
	# mode_of() 走「裸放」分支返回 texture，tex() 却因为查不到条目而返回 null。
	# 症状是调用方 `if exists(k): 用 tex(k)` 拿到 null 崩掉 —— 比「查不到」更坏。
	var broken: Array = []
	for k in lib_keys:
		if Lib.exists(k):
			var m2: String = Lib.mode_of(k)
			var has_tex: bool = Lib.tex(k) != null
			if m2 == "frames":
				if not has_tex:
					broken.append("%s(frames无首帧)" % k)
			elif not has_tex:
				broken.append("%s" % k)
	_ok(broken.is_empty(), "[23] 不变式：exists() 为真 ⇒ tex() 非 null（违反 %s）" % str(broken))

	# ---------- [12] 裸放兜底：盘上有同名 PNG 但 manifest 未登记 ----------
	# 直接造一个临时文件跑一遍，跑完删掉。这条专门钉住上面那个 bug 的修复。
	var raw_key := "_probe_raw_99"
	var probe_path := "res://assets/fx/%s.png" % raw_key
	var made := _write_probe_png(probe_path)
	if not made:
		_ok(true, "[24] 裸放兜底：无法写入临时探针（跳过，不影响结论）")
	else:
		var raw_exists: bool = Lib.exists(raw_key)
		var raw_tex: Texture2D = Lib.tex(raw_key)
		_ok(raw_exists and raw_tex != null and raw_tex.get_width() == 4,
			"[24] 裸放兜底：exists=%s 且 tex=%s（宽 %s）" %
			[str(raw_exists), str(raw_tex != null),
			 str(raw_tex.get_width() if raw_tex != null else -1)])
		_cleanup_probe(probe_path)

	_finish()


## 造一张 4×4 的临时 PNG（用于验证「未登记但盘上有文件」这条路径）。
func _write_probe_png(path: String) -> bool:
	var img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	img.fill(Color(1, 1, 1, 1))
	var err := img.save_png(path)
	return err == OK


func _cleanup_probe(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	Lib.reload()  # 别让探针留在缓存里


func key_label(k: String, what: String) -> String:
	return "%s(%s)" % [k, what]


func _finish() -> void:
	# EXPECTED 由实际循环规模推导：固定 24 条聚合断言。
	if _expected == 0:
		_expected = 24
	if _checks != _expected:
		printerr("  [FAIL] [COVERAGE] 本文件应执行 %d 项，实际 %d 项" % [_expected, _checks])
		_fails += 1
	print("---------------------------------------")
	print("共 %d 项检查，失败 %d 项" % [_checks, _fails])
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [_checks, _fails, _expected])
	if _fails == 0:
		print("PASS")
		quit(0)
		return
	print("FAIL")
	quit(1)
	return


func _ok(cond: bool, msg: String) -> void:
	_checks += 1
	if cond:
		print("  [ok]   " + msg)
	else:
		_fails += 1
		printerr("  [FAIL] " + msg)
