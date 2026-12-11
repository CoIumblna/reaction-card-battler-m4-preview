class_name FxAssetLib
extends RefCounted
## 特效贴图素材库：**素材的登记与查询**，只做「查」，不做「画」。
##
## 【为什么要有这一层】
## 现在 `src/ui/fx_layer.gd` 的二十多个对外演出函数全是程序化绘制
## （圆环 / 粒子 / 折线 / 飘字），一张外部图都不依赖 —— 好处是永远不裂图，
## 坏处是「想换成 AI 画的贴图」时没有落脚点：每个函数里都散着
## `Polygon2D`、`Line2D`、`CPUParticles2D` 的造节点代码。
##
## 这一层的职责只有一个：**给一个 key，回答「这素材在不在、怎么读」**。
## 接线由 fx_layer 那一侧做（本层不引用 fx_layer，也不被 fx_layer 依赖），
## 于是「程序化」和「贴图」两套方案可以按 key 逐个切换，互不影响：
##
##     if FxAssetLib.exists("burst_fire_01"):
##         # 有贴图 → 播图
##     else:
##         # 没贴图 → 走原来的程序化绘制
##
## 【铁律：查不到就是 null，绝不报错、绝不崩】
## 素材是「后补」的，绝大多数 key 在用户拿到 AI 图之前根本不存在。
## 所以 exists() 是唯一合法的判空入口；tex() 返回 null 而不是 push_error()，
## 否则一场战斗会刷几百条红字，把真正的问题盖掉。
##
## 【热替换】
## 素材在 `res://` 下，正常要过一遍引擎 import 才能 load()。
## 用户刚把 PNG 丢进目录、还没重启编辑器时，import 是缺的 —— 本层会退回
## `Image.load_from_file()` 直接读盘，于是 `reload()` 之后立刻生效，
## 不用重启 Godot。这条兜底只在开发期有意义（导出包里 res:// 是只读的）。

## 素材根目录。所有相对路径都以它为基准。
const ROOT := "res://assets/fx/"

## 素材清单。**它是素材的唯一真相**：目录里有什么、每个 key 怎么读，全看这里。
const MANIFEST_PATH := ROOT + "manifest.json"

## 合法的 mode 取值。mode_of() 只会返回这三个之一。
const MODE_TEXTURE := "texture"
const MODE_FRAMES := "frames"
const MODE_NONE := "none"

## key -> manifest 里的那行字典（原样保留，不改写）
static var _entries: Dictionary = {}
## key -> Texture2D（只给 mode=texture 用；frames 模式的首帧也走这里）
static var _tex_cache: Dictionary = {}
## key -> Array[Texture2D]
static var _frames_cache: Dictionary = {}
## manifest 只解析一次；reload() 会把它打回去重来
static var _loaded: bool = false


# ============================================================ 对外：查询

## 这个 key 有没有落到实际素材上。
## 判空只有这一个入口 —— 不要自己拼路径去 FileAccess，命名规范可能变。
static func exists(key: String) -> bool:
	return mode_of(key) != MODE_NONE


## 取单张贴图。**不存在返回 null，不报错。**
## frames 模式会返回序列的**第一帧** —— 想让调用方少写一个分支
## （「不管是单图还是序列，先给我一张看看」是最高频的用法）。
static func tex(key: String) -> Texture2D:
	var mode := mode_of(key)
	if mode == MODE_NONE:
		return null
	if _tex_cache.has(key):
		return _tex_cache[key]
	var got: Texture2D = null
	if mode == MODE_FRAMES:
		var list := frames(key)
		if not list.is_empty():
			got = list[0]
	else:
		var e := _entry_of(key)
		if e.is_empty():
			# 裸放：manifest 没登记，但盘上有 assets/fx/<key>.png
			# （mode_of() 已经确认它存在，这里必须走同一条兜底路径，
			#   否则会出现 exists()=true 而 tex()=null 的自相矛盾）
			got = _load_tex(ROOT + key + ".png")
		else:
			got = _load_tex(_path_of(e))
	_tex_cache[key] = got
	return got


## 取帧序列（序列帧动画用）。非 frames 模式返回**空数组**，不报错。
## 返回的每个元素都保证是非 null 的 Texture2D；缺帧的那一帧会被跳过，
## 于是「10 帧的序列删掉第 7 帧」不会让整段动画挂掉，只是少一帧。
static func frames(key: String) -> Array:
	if mode_of(key) != MODE_FRAMES:
		return []
	if _frames_cache.has(key):
		return _frames_cache[key]
	var out: Array = []
	for p in _frame_paths(_entry_of(key)):
		var t := _load_tex(p)
		if t != null:
			out.append(t)
	_frames_cache[key] = out
	return out


## 这个 key 是单图、序列，还是压根没有。
## "texture" / "frames" / "none" —— 调用方按这三态分支即可。
static func mode_of(key: String) -> String:
	if key.is_empty():
		return MODE_NONE
	_ensure()
	var e := _entry_of(key)
	if not e.is_empty():
		var m := str(e.get("mode", MODE_TEXTURE)).strip_edges().to_lower()
		if m == MODE_FRAMES:
			# frames 模式还得真能数出帧来，否则等于没有
			if int(e.get("frames", 0)) > 0 and not _file_missing(e):
				return MODE_FRAMES
			return MODE_NONE
		if _file_missing(e):
			return MODE_NONE
		return MODE_TEXTURE
	# manifest 没登记，但盘上恰好有同名文件 —— 允许这种「裸放」先跑起来
	if FileAccess.file_exists(ROOT + key + ".png"):
		return MODE_TEXTURE
	return MODE_NONE


## 序列帧的播放帧率（单图返回 0.0，未登记返回 0.0）。
static func fps_of(key: String) -> float:
	_ensure()
	var e := _entry_of(key)
	if e.is_empty():
		return 0.0
	return float(e.get("fps", 0.0))


## 锚点约定："center" / "bottom" / "top"。单图默认 center。
## （贴图中心对齐到特效坐标 vs 底边贴地 —— 火焰/爆炸一般 center，地面裂纹一般 bottom）
static func anchor_of(key: String) -> String:
	_ensure()
	var e := _entry_of(key)
	if e.is_empty():
		return "center"
	return str(e.get("anchor", "center")).strip_edges()


## 素材实际可用的路径（单图；frames 模式返回第一帧的路径）。没有则空串。
static func path_of(key: String) -> String:
	if mode_of(key) == MODE_NONE:
		return ""
	var e := _entry_of(key)
	if e.is_empty():
		# 裸放：与 mode_of()/tex() 的兜底路径保持一致
		return ROOT + key + ".png"
	if str(e.get("mode", MODE_TEXTURE)) == MODE_FRAMES:
		var ps := _frame_paths(e)
		return "" if ps.is_empty() else str(ps[0])
	return _path_of(e)


## manifest 里登记的全部 key（升序）。给工具/文档/调试面板用。
static func keys() -> Array:
	_ensure()
	var out: Array = _entries.keys()
	out.sort()
	return out


## 一次性拿到某个 key 的全部元信息，便于调试打印。
static func info(key: String) -> Dictionary:
	_ensure()
	var e := _entry_of(key)
	if e.is_empty():
		return {"key": key, "mode": MODE_NONE}
	return {
		"key": key,
		"mode": mode_of(key),
		"file": _path_of(e),
		"frames": frames(key).size(),
		"fps": fps_of(key),
		"anchor": anchor_of(key),
		"note": str(e.get("note", "")),
	}


## 当前缓存了几个 key（tex + frames 去重）。
## 只给自检用：reload() 之后必须为 0，这是「缓存真的清了」的唯一证据。
static func cache_size() -> int:
	var seen := {}
	for k in _tex_cache.keys():
		seen[k] = true
	for k in _frames_cache.keys():
		seen[k] = true
	return seen.size()


# ============================================================ 对外：热替换

## 清缓存 + 重读 manifest。**改完素材/清单调这一下就生效**，不用重启。
## 注意：已缓存的 Texture2D 引用会失效（调用方下一帧重新问 tex() 即可）。
static func reload() -> void:
	_entries.clear()
	_tex_cache.clear()
	_frames_cache.clear()
	_loaded = false
	_ensure()


# ============================================================ 内部

static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	_read_manifest()


static func _read_manifest() -> void:
	if not FileAccess.file_exists(MANIFEST_PATH):
		return
	var f := FileAccess.open(MANIFEST_PATH, FileAccess.READ)
	if f == null:
		return
	var txt := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(txt)  # 清单坏了当没有，绝不把战斗拖崩
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var list: Variant = (parsed as Dictionary).get("entries", [])
	if typeof(list) != TYPE_ARRAY:
		return
	for row in (list as Array):
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var d := row as Dictionary
		var key := str(d.get("key", "")).strip_edges()
		if key.is_empty():
			continue
		_entries[key] = d


static func _entry_of(key: String) -> Dictionary:
	_ensure()
	if _entries.has(key):
		return _entries[key]
	return {}


## manifest 的 file 字段 → 绝对 res:// 路径。允许写相对 ROOT 的短名。
static func _path_of(entry: Dictionary) -> String:
	if entry.is_empty():
		return ""
	var file := str(entry.get("file", "")).strip_edges()
	if file.is_empty():
		return ""
	if file.begins_with("res://"):
		return file
	return ROOT + file


## 这一行对应的文件到底在不在盘上。
## 单图：查文件；frames：查第一帧（够用 —— 中间缺帧由 frames() 静默跳过）。
static func _file_missing(entry: Dictionary) -> bool:
	if entry.is_empty():
		return true
	var abs_path := _path_of(entry)
	if abs_path.is_empty():
		return true
	var probe := abs_path
	if str(entry.get("mode", MODE_TEXTURE)) == MODE_FRAMES:
		var ps := _frame_paths(entry)
		if ps.is_empty():
			return true
		probe = str(ps[0])
	return not _file_ok(probe)


## res:// 判定要同时认「引擎已 import」和「刚丢进来还没 import」两种情况。
static func _file_ok(path: String) -> bool:
	if path.is_empty():
		return false
	if FileAccess.file_exists(path):
		return true
	if ResourceLoader.exists(path):
		return true
	return false


## frames 模式的帧路径展开。两种写法都支持：
##   {"file": "seq/name_%02d.png", "frames": 10}    → 1..10 按 printf 展开
##   {"dir": "seq/name", "frames": 10}              → 目录里按文件名排序取前 frames 张
static func _frame_paths(entry: Dictionary) -> Array:
	var out: Array = []
	var n := int(entry.get("frames", 0))
	if n <= 0:
		return out
	var file := _path_of(entry)
	if not file.is_empty() and file.contains("%"):
		for i in range(1, n + 1):
			out.append(file % i)
		return out
	if not file.is_empty() and not _is_dir(file):
		out.append(file)
		return out
	# 目录模式：按名字排序（零填充命名才能排对，这也是命名规范要求 %02d 的原因）
	var dir_path := str(entry.get("dir", "")).strip_edges()
	if dir_path.is_empty():
		dir_path = file
	if dir_path.is_empty():
		return out
	if not dir_path.begins_with("res://"):
		dir_path = ROOT + dir_path
	var d := DirAccess.open(dir_path)
	if d == null:
		return out
	var names: Array = []
	for f in d.get_files():
		if f.get_extension().to_lower() in ["png", "webp", "jpg", "jpeg", "svg"]:
			names.append(f)
	names.sort()
	for i in range(mini(n, names.size())):
		out.append(dir_path.path_join(str(names[i])))
	return out


static func _is_dir(path: String) -> bool:
	var d := DirAccess.open(path)
	return d != null


## 真正读一张贴图。三级兜底，任何一级失败都返回 null，不 push_error。
static func _load_tex(path: String) -> Texture2D:
	if path.is_empty():
		return null
	if ResourceLoader.exists(path):
		var res: Variant = load(path)
		if res is Texture2D:
			return res as Texture2D
	# 热替换兜底：用户刚放进目录、引擎还没 import 的 PNG
	var abs_path := ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(abs_path):
		var img := Image.load_from_file(abs_path)
		if img != null and not img.is_empty():
			return ImageTexture.create_from_image(img)
	return null
