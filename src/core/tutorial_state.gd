class_name TutorialState
extends RefCounted
## 牌组玩法教学关卡（每套牌组一节）的数据与进度存档。
##
## 数据：res://data/tables/deck_tutorials.json（15 节，按 deck 路径挂到每套牌组上）
## 进度：user://tutorial_progress.json（{"version": 1, "cleared": ["tut_deck_01", ...]}）
##
## 与剧情进度（StoryState）是两套独立存档：教学不设解锁链，任何一节随时可打。
## 结构：
##   {schema_version, lessons: [{id, deck, name, title, title_en, summary, summary_en,
##                               enemy, steps: [{check, text, text_en}]}]}
##   steps[].check 是战斗内教学面板（src/ui/battle_lesson.gd）自动推进步骤用的判定名：
##   mulligan / play_unit / play_order / play_field / move / attack / end_turn / any / win。
##
## 测试：tests/tutorial_test.gd —— 它会把 progress_path 指到临时路径，别把玩家存档写坏。

const LESSONS_PATH := "res://data/tables/deck_tutorials.json"
const PROGRESS_PATH := "user://tutorial_progress.json"
const PROGRESS_VERSION := 1
## 引擎认识的步骤判定名（数据校验与测试都按这张表）。
const CHECKS: Array[String] = [
	"mulligan", "play_unit", "play_order", "play_field", "move", "attack",
	"end_turn", "any", "win",
]

## 进度文件路径。测试会改成临时路径；正常游玩不要动它。
static var progress_path: String = PROGRESS_PATH


# ---------------------------------------------------------------- 数据

## 读整份教学表（空字典 = 文件缺失或 JSON 坏）。
static func table() -> Dictionary:
	return DataLoader.load_json(LESSONS_PATH)


## 全部教学关卡（保持数据表里的顺序，只保留字典条目）。
static func lessons() -> Array:
	var rows: Array = table().get("lessons", [])
	var out: Array = []
	for r in rows:
		if typeof(r) == TYPE_DICTIONARY:
			out.append(r)
	return out


static func total() -> int:
	return lessons().size()


static func lesson_by_id(id: String) -> Dictionary:
	for r in lessons():
		if str(r.get("id", "")) == id:
			return r
	return {}


## 按牌组路径找它的教学关卡（battle_screen 用 GameState.tutorial_deck 进来）。
static func lesson_for_deck(deck_path: String) -> Dictionary:
	if deck_path == "":
		return {}
	for r in lessons():
		if str(r.get("deck", "")) == deck_path:
			return r
	return {}


## 本地化取值：en 时优先取 <key>_en，没有就回落中文。
static func localized(d: Dictionary, key: String) -> String:
	if DataLoader.language == "en":
		var en := str(d.get(key + "_en", ""))
		if en != "":
			return en
	return str(d.get(key, ""))


## 一步的文字（按当前语言）。step 是 steps[] 里的一项。
static func step_text(step: Dictionary) -> String:
	return localized(step, "text")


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
	# 只认「本表里真实存在的 id」，替掉手改/旧版本留下的幽灵 id 与重复项。
	var known := {}
	for r in lessons():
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
		push_error("[TutorialState] 写不了进度文件：" + str(progress_path))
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
			push_error("[TutorialState] 写不了进度文件：" + str(progress_path))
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


## 通关一节并落盘。未知 id 返回 false；已经通关过的再点一次不重复写。
static func mark_cleared(id: String) -> bool:
	if lesson_by_id(id).is_empty():
		return false
	var cleared: Array = cleared_ids()
	if cleared.has(id):
		return true
	cleared.append(id)
	return _write_progress(cleared)


## 清空进度（测试 / 「重新开始教学」用）。
static func reset_progress() -> bool:
	return _write_progress([])


## 进教学界面时默认选中的一位：第一个「还没通关」的教学；全通关则选最后一个。
static func next_lesson() -> Dictionary:
	var rows: Array = lessons()
	if rows.is_empty():
		return {}
	for r in rows:
		if not is_cleared(str(r.get("id", ""))):
			return r
	return rows[rows.size() - 1]
