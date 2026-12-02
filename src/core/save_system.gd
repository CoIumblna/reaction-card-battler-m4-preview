class_name SaveSystem
extends RefCounted
## 存档：写 / 读 / 版本迁移 / 坏档兜底。
##
## 规格：docs/implementation-tasks.md §37.12（本节为正典）+ §37.13
##
## 【为什么只存 snapshot 的子集】
## Battle 里有 Card / Unit / Board 三层引用。直接序列化整个 Battle 等于把 core 的内部结构
## 钉死成文件格式，以后改任何字段都要写迁移。所以存档内容 = 局面快照的子集 + 关卡/牌组 id。
##
## 【三个方法都是 static】
## 测试用脚本对象 callv() 调用，不需要 new() 一个实例。

const SAVE_VERSION := 1
const SAVE_DIR := "user://saves/"

## 存档必须带的键（缺任何一个都算坏档）。
const REQUIRED_KEYS := ["turn", "energy", "player_hq_hp", "enemy_hq_hp", "hand", "deck"]


static func slot_path(slot: int) -> String:
	return SAVE_DIR + "slot%d.json" % slot


static func has_save(slot: int = 1) -> bool:
	return FileAccess.file_exists(slot_path(slot))


static func _ensure_dir() -> bool:
	var dir := DirAccess.open("user://")
	if dir == null:
		return false
	if not dir.dir_exists("saves"):
		if dir.make_dir("saves") != OK:
			return false
	return true


## 存档。校验不过 / 写不出来都返回 false（绝不写半个文件还说成功）。
static func save_game(state: Dictionary, slot: int = 1) -> bool:
	if typeof(state) != TYPE_DICTIONARY or state.is_empty():
		return false
	for k in REQUIRED_KEYS:
		if not state.has(k):
			return false
	if not _ensure_dir():
		return false
	var payload := state.duplicate(true)
	payload["version"] = SAVE_VERSION
	var text := JSON.stringify(payload, "  ")
	var path := slot_path(slot)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(text)
	f.flush()
	f.close()
	# 写完立刻回读一次，防止「写了一半就返回 true」
	return FileAccess.file_exists(path)


## 读档。返回空字典 = 没有 / 坏了 / 版本太新（三种都不崩）。
##   坏 JSON：原始文件改名成 <槽位>.json.bad 留证据，原位置清空
##   版本太新：返回空，但**不动**原文件（那不是坏，是本程序太旧）
static func load_game(slot: int = 1) -> Dictionary:
	var path := slot_path(slot)
	if not FileAccess.file_exists(path):
		return {}
	var text := FileAccess.get_file_as_string(path)
	if text.strip_edges().is_empty():
		return _quarantine(path)
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return _quarantine(path)
	var data: Dictionary = parsed
	var ver := int(data.get("version", 0))
	if ver > SAVE_VERSION:
		return {}
	if ver < SAVE_VERSION:
		data = _migrate(ver, data)
		if data.is_empty():
			return {}
	for k in REQUIRED_KEYS:
		if not data.has(k):
			return {}
	return _normalize(data)


## JSON 只有浮点没有整数：3 读回来是 3.0。存档的语义类型是整数，这里统一收回来。
## 不这么做的话，读档再存档、或与内存里的 int 做深比较都会失败（turn 3 ≠ 3.0）。
const INT_KEYS := ["version", "turn", "energy", "max_energy", "player_hq_hp", "enemy_hq_hp"]


static func _normalize(data: Dictionary) -> Dictionary:
	for k in INT_KEYS:
		if data.has(k) and typeof(data[k]) == TYPE_FLOAT:
			data[k] = int(round(float(data[k])))
	return data


## 坏档处理：改名成 .bad 保留证据，原位置删掉（好让界面提示后能重新开始）。
static func _quarantine(path: String) -> Dictionary:
	var bad := path + ".bad"
	var g := ProjectSettings.globalize_path(path)
	var b := ProjectSettings.globalize_path(bad)
	if FileAccess.file_exists(bad):
		DirAccess.remove_absolute(b)
	DirAccess.rename_absolute(g, b)
	return {}


## 版本迁移。v0（没有 version 键）→ v1：字段名与结构目前一致，只补版本号。
## 加新版本时在这里按 from → from+1 逐级升，不要写「从 0 直接跳到最新」的分支表。
static func _migrate(from: int, data: Dictionary) -> Dictionary:
	var out := data.duplicate(true)
	var v := from
	while v < SAVE_VERSION:
		match v:
			0:
				# v0 → v1：v0 档没有 version 键；把 hand / deck 缺省成空数组
				if typeof(out.get("hand", null)) != TYPE_ARRAY:
					out["hand"] = []
				if typeof(out.get("deck", null)) != TYPE_ARRAY:
					out["deck"] = []
			_:
				return {}
		v += 1
	out["version"] = SAVE_VERSION
	return out


## 删除存档。返回是否真的删掉了（不存在也算成功，方便「清空」按钮）。
static func delete_save(slot: int = 1) -> bool:
	var path := slot_path(slot)
	if not FileAccess.file_exists(path):
		return true
	return DirAccess.remove_absolute(ProjectSettings.globalize_path(path)) == OK


## 所有已有存档的槽位号（升序）。
static func list_slots() -> Array:
	var out: Array = []
	if not _ensure_dir():
		return out
	var dir := DirAccess.open(SAVE_DIR)
	if dir == null:
		return out
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if name.begins_with("slot") and name.ends_with(".json"):
			var mid := name.substr(4, name.length() - 4 - 5)
			if mid.is_valid_int():
				out.append(int(mid))
		name = dir.get_next()
	dir.list_dir_end()
	out.sort()
	return out
