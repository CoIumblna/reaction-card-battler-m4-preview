extends SceneTree
## M6.2 R4 / docs/架构总览 §7.10：UI 文案 key 全量校验（静态扫描，零依赖）。
##
## 扫 src/ui/*.gd 里所有**静态字符串 key** 的调用：
##     U("key")            （battle_screen.gd 的薄包装 → UiText.t）
##     UiText.t("key")
##     UiText.tf("key", ...)
## 检查它们是否都在 data/tables/ui_text.json 的 `texts` 里；打印：
##   [FAIL] 缺失 key（真实 bug：运行期会显示兜底 "?"）+ 每处引用位置
##   [hint] 定义但未被上述静态调用直接引用的 key（仅提示，不影响退出码）
##
## 【不算静态 key 的（故意忽略）】
##   - 拼接 / 变量：U("lang_" + c)、U(key)、UiText.t(key)、UiText.tf("x_" + n, ...)；
##   - 注释、字符串字面量里出现的 U("...") 文本；
##   - 函数声明 `func U(key: String)` 之类（括号后不是字符串）。
##   注意：经变量 / 拼接 / 辅助函数动态引用的 key 会落进「未静态引用」提示里，
##   那是提示不是判决；本工具的退出码只看「静态引用是否都能在 texts 里找到」。
##
## 运行（headless）：
##   & $env:GODOT --headless --path . --script res://tools/ui_key_check.gd
## 退出码 0 = PASS（无缺失）；1 = FAIL（有缺失）。末行 `PASS` / `FAIL`。
##
## 不依赖 UiText / DataLoader（它们会读 texts 的当前语言）——直接读 JSON 的 `texts`（zh 基准），
## 因为 zh_CN 是兜底语言：texts 里没有的 key 在英文下更不可能有。

const UI_DIR := "res://src/ui"
const UI_TEXT_PATH := "res://data/tables/ui_text.json"
const MAX_VALUE_PREVIEW := 44

var checks: int = 0
var fails: int = 0


func _initialize() -> void:
	print("========== ui_key_check：src/ui 文案 key 静态校验 ==========")
	var dir := DirAccess.open(UI_DIR)
	if dir == null:
		_abort("打不开目录 %s" % UI_DIR)
		return
	var files: Array[String] = []
	for f in dir.get_files():
		if f.ends_with(".gd"):
			files.append(f)
	files.sort()

	# key -> ["src/ui/xxx.gd:行号", ...]
	var refs: Dictionary = {}
	# 辅判（只用于给「未静态引用」分类，不改变 FAIL 判定）：
	# literals = 源码里出现过的全部字符串字面量；prefixes = 后面紧跟 + 或 % 的字面量前缀。
	var literals: Dictionary = {}
	var prefixes: Dictionary = {}
	for f in files:
		var path: String = UI_DIR + "/" + f
		var text: String = FileAccess.get_file_as_string(path)
		_scan_text(path, text, refs)
		_collect_literals(text, literals, prefixes)

	var texts: Dictionary = {}
	var texts_ok: bool = false
	var raw: String = FileAccess.get_file_as_string(UI_TEXT_PATH) if FileAccess.file_exists(UI_TEXT_PATH) else ""
	if raw != "":
		var parsed = JSON.parse_string(raw)
		if typeof(parsed) == TYPE_DICTIONARY and typeof((parsed as Dictionary).get("texts", null)) == TYPE_DICTIONARY:
			texts = (parsed as Dictionary)["texts"]
			texts_ok = true
	if not texts_ok:
		_abort("%s 读不到 / 不是合法 JSON / 缺 `texts` 对象" % UI_TEXT_PATH)
		return

	checks += 1
	var sites: int = 0
	for key in refs.keys():
		sites += (refs[key] as Array).size()
	print("[ok]   data/tables/ui_text.json 可读：texts 共 %d 个 key；扫描 %d 个源文件，%d 处静态调用，%d 个去重 key" % [
		texts.size(), files.size(), sites, refs.size()])
	print("")

	# ---- 缺失 key（FAIL）
	var keys: Array = refs.keys()
	keys.sort()
	var missing: Array[String] = []
	for key in keys:
		checks += 1
		if texts.has(key):
			continue
		fails += 1
		missing.append(str(key))
		var where: Array = refs[key]
		print("[FAIL] 缺失 key：%s  （%d 处引用）" % [str(key), where.size()])
		for w in where:
			print("         %s" % str(w))
	if missing.is_empty():
		print("[ok]   %d 个静态引用的 key 全部存在于 ui_text.json 的 texts 中（无缺失）" % keys.size())
	else:
		print("[FAIL] 共缺失 %d 个 key：%s" % [missing.size(), "、".join(missing)])
	print("")

	# ---- 定义但未被静态引用（仅提示；再按「是否被动态引用」分类，供人工判断）
	var _unref: Array[String] = []
	var tkeys: Array = texts.keys()
	tkeys.sort()
	for key in tkeys:
		if not refs.has(key):
			_unref.append(str(key))
	print("[hint] 定义但未被 U(\"...\") / UiText.t(\"...\") / UiText.tf(\"...\", ...) 静态调用直接引用：共 %d 个 key（仅提示，不计失败）" % _unref.size())
	var dyn_lit: Array[String] = []
	var dyn_pfx: Array[String] = []
	var pfx_of: Dictionary = {}
	var suspect: Array[String] = []
	for key in _unref:
		if literals.has(key):
			dyn_lit.append(key)
		else:
			var hit: String = _dynamic_prefix_for(key, prefixes)
			if hit != "":
				dyn_pfx.append(key)
				pfx_of[key] = hit
			else:
				suspect.append(key)
	print("        分类：经变量/辅助函数/表动态引用 %d 个；前缀拼接/格式串动态引用（近似）%d 个；src/ui 源码里找不到任何引用（疑似废弃/占位）%d 个" % [
		dyn_lit.size(), dyn_pfx.size(), suspect.size()])

	print("")
	print("[hint] 动态引用 A：key 字面量出现在源码别处（作为变量值 / 表 / 辅助函数实参），只是调用点不是静态字面量 —— %d 个" % dyn_lit.size())
	for key in dyn_lit:
		print("       - %s = %s" % [key, _preview(texts[key])])

	print("")
	print("[hint] 动态引用 B：key 可由前缀拼接 / 格式串得到（近似匹配 `\"前缀\" + x` 或 `\"前缀%%s\" %% x`）—— %d 个" % dyn_pfx.size())
	for key in dyn_pfx:
		print("       - %s = %s   （前缀 \"%s\"）" % [key, _preview(texts[key]), str(pfx_of[key])])

	print("")
	print("[hint] 未在 src/ui 源码里找到任何引用（疑似废弃 / 遗留占位，供人工决定是否清理；不计失败）—— %d 个" % suspect.size())
	for key in suspect:
		print("       - %s = %s" % [key, _preview(texts[key])])
	print("")
	print("CHECKS=%d FAILS=%d EXPECTED=%d" % [checks, fails, checks])
	if fails == 0:
		print("PASS")
		quit(0)
	else:
		print("FAIL")
		quit(1)


func _abort(reason: String) -> void:
	printerr("[FAIL] %s" % reason)
	print("CHECKS=1 FAILS=1 EXPECTED=1")
	print("FAIL")
	quit(1)


func _preview(v: Variant) -> String:
	var s: String = str(v).replace("\n", " ")
	if s.length() > MAX_VALUE_PREVIEW:
		s = s.substr(0, MAX_VALUE_PREVIEW) + "…"
	return s


# ================================================================ 辅判：动态引用分类
# 只用来给「未被静态调用」的 key 分类（提示），不改变任何 PASS/FAIL 判定。

## 收集源码里所有字符串字面量（注释里的不算）以及「后面紧跟 + 或 %」的字面量前缀。
func _collect_literals(text: String, literals: Dictionary, prefixes: Dictionary) -> void:
	var n: int = text.length()
	var i: int = 0
	while i < n:
		var c: String = text[i]
		if c == "#":
			i = _skip_comment(text, i)
		elif c == "\"" or c == "'":
			var res: Dictionary = _read_string_literal(text, i)
			if res.is_empty():
				i = _skip_string(text, i)
				continue
			var lit: String = str(res["value"])
			literals[lit] = true
			var after: int = _skip_ws(text, int(res["end"]))
			if after < n and (text[after] == "+" or text[after] == "%"):
				# "prefix_" + x  或  "prefix_%s" % x → 前缀 prefix_
				var head: String = lit
				var pct: int = lit.find("%")
				if pct >= 0:
					head = lit.substr(0, pct)
				if head.length() >= 4:
					prefixes[head] = true
			i = int(res["end"])
		else:
			i += 1


## 读一个字符串字面量（从引号开始），返回 {value: String, end: int(结束引号之后)}；读不到返回 {}。
func _read_string_literal(text: String, start: int) -> Dictionary:
	var q: String = text[start]
	var n: int = text.length()
	var triple: bool = start + 2 < n and text[start + 1] == q and text[start + 2] == q
	var k: int = start + (3 if triple else 1)
	var lit: String = ""
	while k < n:
		var c: String = text[k]
		if c == "\\" and k + 1 < n:
			lit += text.substr(k, 2)
			k += 2
			continue
		if triple:
			if c == q and k + 2 < n and text[k + 1] == q and text[k + 2] == q:
				return {"value": lit, "end": k + 3}
		elif c == q:
			return {"value": lit, "end": k + 1}
		elif c == "\n":
			return {}
		lit += c
		k += 1
	return {}


func _dynamic_prefix_for(key: String, prefixes: Dictionary) -> String:
	for p in prefixes.keys():
		var head: String = str(p)
		if key.length() > head.length() and key.begins_with(head):
			return head
	return ""


# ================================================================ 源码扫描器
# 一个够用的 GDScript 词法游标：跳过注释（# 到行尾）与字符串，只在正常代码里认
# 标识符 U / UiText.t / UiText.tf，然后看实参第一个 token 是不是「完整的字符串字面量」。
# 不追求完整语法——目标是零误报（注释/字符串/拼接不抓），漏报只可能漏掉
# 「key 不是直接字面量」的动态调用，而动态调用本来就不在检查范围。

func _scan_text(path: String, text: String, refs: Dictionary) -> void:
	var n: int = text.length()
	var i: int = 0
	while i < n:
		var c: String = text[i]
		if c == "#":
			i = _skip_comment(text, i)
		elif c == "\"" or c == "'":
			i = _skip_string(text, i)
		elif _is_ident_start(c) and (i == 0 or (not _is_ident_char(text[i - 1]) and text[i - 1] != ".")):
			var j: int = i + 1
			while j < n and _is_ident_char(text[j]):
				j += 1
			var ident: String = text.substr(i, j - i)
			if ident == "U":
				var p: int = _skip_ws(text, j)
				if p < n and text[p] == "(":
					var key: String = _parse_first_string_arg(text, p + 1, false)
					if key != "":
						_record(refs, path, text, i, key)
			elif ident == "UiText":
				var d: int = _skip_ws(text, j)
				if d < n and text[d] == ".":
					var m: int = _skip_ws(text, d + 1)
					var me: int = m
					while me < n and _is_ident_char(text[me]):
						me += 1
					var meth: String = text.substr(m, me - m)
					if meth == "t" or meth == "tf":
						var p2: int = _skip_ws(text, me)
						if p2 < n and text[p2] == "(":
							var key2: String = _parse_first_string_arg(text, p2 + 1, meth == "tf")
							if key2 != "":
								_record(refs, path, text, i, key2)
			i = j
		else:
			i += 1


func _is_ident_start(c: String) -> bool:
	return (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or c == "_"


func _is_ident_char(c: String) -> bool:
	return _is_ident_start(c) or (c >= "0" and c <= "9")


func _skip_ws(text: String, i: int) -> int:
	var n: int = text.length()
	while i < n:
		var c: String = text[i]
		if c == " " or c == "\t" or c == "\r" or c == "\n":
			i += 1
		else:
			break
	return i


func _skip_comment(text: String, i: int) -> int:
	var n: int = text.length()
	while i < n and text[i] != "\n":
		i += 1
	return i


## 从引号处开始跳过一个字符串字面量（支持单/双引号与三引号），返回字面量之后的下标。
func _skip_string(text: String, start: int) -> int:
	var q: String = text[start]
	var n: int = text.length()
	var triple: bool = start + 2 < n and text[start + 1] == q and text[start + 2] == q
	var k: int = start + (3 if triple else 1)
	while k < n:
		var c: String = text[k]
		if c == "\\":
			k += 2
			continue
		if triple:
			if c == q and k + 2 < n and text[k + 1] == q and text[k + 2] == q:
				return k + 3
		elif c == q:
			return k + 1
		elif c == "\n":
			return k + 1  # 未闭合的单行字符串：止损，别吞掉整个文件
		k += 1
	return n


## 解析「第一个实参是完整的字符串字面量」的调用。成功返回 key，否则返回 ""。
##   U("key") / U("fmt" % x)            → "key"（后面必须是 ) 或 %，遇到 + 就当动态忽略）
##   UiText.t("key")                    → 同上
##   UiText.tf("key", [...]) / ("key")  → 逗号或右括号都算静态 key
func _parse_first_string_arg(text: String, idx: int, is_tf: bool) -> String:
	var n: int = text.length()
	var i: int = _skip_ws(text, idx)
	# StringName / NodePath 前缀 &"..." ^"..." 也算字面量
	if i < n and (text[i] == "&" or text[i] == "^"):
		i = _skip_ws(text, i + 1)
	if i >= n or (text[i] != "\"" and text[i] != "'"):
		return ""
	var q: String = text[i]
	var triple: bool = i + 2 < n and text[i + 1] == q and text[i + 2] == q
	var k: int = i + (3 if triple else 1)
	var lit: String = ""
	var closed: bool = false
	while k < n:
		var c: String = text[k]
		if c == "\\" and k + 1 < n:
			lit += text.substr(k, 2)
			k += 2
			continue
		if triple:
			if c == q and k + 2 < n and text[k + 1] == q and text[k + 2] == q:
				k += 3
				closed = true
				break
		elif c == q:
			k += 1
			closed = true
			break
		elif c == "\n":
			return ""
		lit += c
		k += 1
	if not closed:
		return ""
	var after: int = _skip_ws(text, k)
	if after >= n:
		return ""
	var nc: String = text[after]
	if nc == ")" or nc == "%":
		return lit
	if is_tf and nc == ",":
		return lit
	return ""  # 例如 "lang_" + c、三元表达式、其它表达式 → 动态，忽略


func _record(refs: Dictionary, path: String, text: String, idx: int, key: String) -> void:
	if not refs.has(key):
		refs[key] = []
	var rel: String = path.substr(6) if path.begins_with("res://") else path
	(refs[key] as Array).append("%s:%d" % [rel, _line_of(text, idx)])


func _line_of(text: String, idx: int) -> int:
	var line: int = 1
	var stop: int = mini(idx, text.length())
	for i in range(stop):
		if text[i] == "\n":
			line += 1
	return line
