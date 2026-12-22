class_name StoryState
extends RefCounted
## 剧情模式「对抗圣土化」的章节数据与进度存档。
##
## 数据：res://data/tables/story_chapters.json（九章：序章 + 七国救赎试炼 + 终章）
## 进度：user://story_progress.json（{"version": 1, "cleared": ["prologue", ...]}）
##
## 规则：第一章永远解锁；第 N 章要等第 N-1 章通关（cleared）之后才解锁。
## 进度只记「通关过的章节 id」，章节顺序一律以数据表的 order 字段为准。
##
## 测试：tests/story_test.gd —— 它会把 progress_path 指到临时路径，别把玩家存档写坏。

const STORY_PATH := "res://data/tables/story_chapters.json"
const PROGRESS_PATH := "user://story_progress.json"
const PROGRESS_VERSION := 1

## 进度文件路径。测试会改成临时路径；正常游玩不要动它。
static var progress_path: String = PROGRESS_PATH


## 读整份剧情表（空字典 = 文件缺失或 JSON 坏）。
static func story() -> Dictionary:
	return DataLoader.load_json(STORY_PATH)


## 按 order 排好序的章节数组（不改数据本身的顺序）。
static func chapters() -> Array:
	var rows: Array = story().get("chapters", [])
	var out: Array = []
	for r in rows:
		if typeof(r) == TYPE_DICTIONARY:
			out.append(r)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("order", 0)) < int(b.get("order", 0)))
	return out


static func total() -> int:
	return chapters().size()


static func chapter_index(id: String) -> int:
	var rows: Array = chapters()
	for i in range(rows.size()):
		if str(rows[i].get("id", "")) == id:
			return i
	return -1


static func chapter_by_id(id: String) -> Dictionary:
	var rows: Array = chapters()
	for r in rows:
		if str(r.get("id", "")) == id:
			return r
	return {}


## 本地化取值：en 时优先取 <key>_en，没有就回落中文。
static func localized(d: Dictionary, key: String) -> String:
	if DataLoader.language == "en":
		var en := str(d.get(key + "_en", ""))
		if en != "":
			return en
	return str(d.get(key, ""))


## 叙述段落（数组）按当前语言取。
static func story_paragraphs(ch: Dictionary) -> Array:
	if DataLoader.language == "en":
		var en: Array = ch.get("story_en", [])
		if not en.is_empty():
			return en
	return ch.get("story", [])


# ---------------------------------------------------------------- 进度存档

static func read_progress() -> Dictionary:
	var empty := {"version": PROGRESS_VERSION, "cleared": []}
	if progress_path == "" or not FileAccess.file_exists(progress_path):
		return empty
	var text := FileAccess.get_file_as_string(progress_path)
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return empty
	var raw = (parsed as Dictionary).get("cleared", [])
	if typeof(raw) != TYPE_ARRAY:
		return empty           # 脏数据（null / 字符串 / 数字）→ 当没进度，不崩
	# 只认「本章表里真实存在的 id」，替掉手改/旧版本留下的幽灵 id 与重复项。
	var known := {}
	for r in chapters():
		known[str(r.get("id", ""))] = true
	var cleared: Array = []
	for c in raw:
		if typeof(c) == TYPE_STRING and known.has(str(c)) and not cleared.has(str(c)):
			cleared.append(str(c))
	var ver := PROGRESS_VERSION
	var vraw = (parsed as Dictionary).get("version", PROGRESS_VERSION)
	if typeof(vraw) == TYPE_INT or typeof(vraw) == TYPE_FLOAT:
		ver = int(vraw)
	return {"version": ver, "cleared": cleared}


static func _write_progress(cleared: Array) -> bool:
	if progress_path == "":
		return false
	var body := JSON.stringify({"version": PROGRESS_VERSION, "cleared": cleared}, "  ")
	# 先写 .tmp 再改名（写一半断电不会留下半截 JSON）。
	var tmp := progress_path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_error("[StoryState] 写不了进度文件：" + str(progress_path))
		return false
	f.store_string(body)
	f.close()
	var abs_dst := ProjectSettings.globalize_path(progress_path)
	if FileAccess.file_exists(progress_path):
		DirAccess.remove_absolute(abs_dst)
	var err := DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), abs_dst)
	if err != OK:
		# 改名失败（少见）→ 直接写目标文件兜底
		var f2 := FileAccess.open(progress_path, FileAccess.WRITE)
		if f2 == null:
			push_error("[StoryState] 写不了进度文件：" + str(progress_path))
			return false
		f2.store_string(body)
		f2.close()
	return true


static func cleared_ids() -> Array:
	return read_progress().get("cleared", [])


static func cleared_count() -> int:
	return (cleared_ids() as Array).size()


static func is_cleared(id: String) -> bool:
	return cleared_ids().has(id)


## 第一章永远解锁；其余章节要上一章已通关。
static func is_unlocked(id: String) -> bool:
	var rows: Array = chapters()
	for i in range(rows.size()):
		if str(rows[i].get("id", "")) == id:
			if i == 0:
				return true
			return is_cleared(str(rows[i - 1].get("id", "")))
	return false


## 通关一章并落盘。未知 id 返回 false；已经通关过的再点一次不重复写。
static func mark_cleared(id: String) -> bool:
	if chapter_index(id) < 0:
		return false
	var cleared: Array = cleared_ids()
	if cleared.has(id):
		return true
	cleared.append(id)
	return _write_progress(cleared)


## 清空进度（测试 / 「重新开始剧情」用）。
static func reset_progress() -> bool:
	return _write_progress([])


## 进剧情界面时默认选中的章节：第一个「已解锁但还没通关」的章节；全通关则选最后一章。
static func next_chapter() -> Dictionary:
	var rows: Array = chapters()
	if rows.is_empty():
		return {}
	for r in rows:
		if not is_cleared(str(r.get("id", ""))) and is_unlocked(str(r.get("id", ""))):
			return r
	return rows[rows.size() - 1]
