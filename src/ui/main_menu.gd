extends RefCounted
## 主菜单的数据层：牌组列表 / 关卡列表都来自数据表，按钮可用性来自存档状态。
##
## 规格：docs/implementation-tasks.md §37.10
##
## 【硬约束：本文件不许出现任何卡牌名 / 敌人名 / 牌组名】
## ui_menu_test 会把 data/tables 里的中文名逐个当成子串在本文件里搜，命中即判红。
## 所以名字一律从 DataLoader 读，绝不写死；这也是「加一套牌组不用改 UI」的前提。

const ENEMIES_PATH := "res://data/tables/enemies.json"
## 国家中文名。**显示用的映射必须经 UiText（ui_text.json）**，
## ui_check [3] 禁止 src/ui 出现中文字面量。

const DECKS_DIR := "res://data/decks/"
const SAVE_SLOT := 1


## 可选的玩家牌组：[{path, name, hq, hq_name, size}]。
## 只列「能被 load_deck 正常读出来」的 —— 坏牌组不应该出现在菜单里。
func deck_entries() -> Array:
	var out: Array = []
	for path in _list_deck_paths():
		var cards := DataLoader.load_deck(path)
		if cards.is_empty():
			continue            # 张数不对 / 未知 id：静默跳过，菜单不该因此崩
		var data := DataLoader.load_json(path)
		var hq_id := DataLoader.load_deck_hq_id(path)
		var hq := DataLoader.load_hq(hq_id)
		var main_nat := str(data.get("nation", ""))
		var ally_nat := str(data.get("ally_nation", ""))
		out.append({
			"path": path,
			"name": str(data.get("name_en", "")) if (DataLoader.language == "en" and str(data.get("name_en", "")) != "") else str(data.get("name", path.get_file())),
			"hq": hq_id,
			"hq_name": str(hq.get("name", hq_id)),
			"size": cards.size(),
			"nation": main_nat,
			"ally_nation": ally_nat,
			"nation_name": UiText.t("nation_" + main_nat),
			"ally_name": UiText.t("nation_" + ally_nat),
		})
	return out


## 关卡列表：[{id, display_name, hp, attack, element, deck, hq, ...}]，条数与 enemies.json 一致。
func level_entries() -> Array:
	var out: Array = []
	var raw: Dictionary = DataLoader.load_json(ENEMIES_PATH)
	var rows: Array = raw.get("enemies", [])
	for i in range(rows.size()):
		if typeof(rows[i]) != TYPE_DICTIONARY:
			continue
		var e: Dictionary = rows[i]
		var nat := str(e.get("nation", ""))
		out.append({
			"id": str(e.get("id", "")),
			"display_name": str(e.get("name_en", "")) if (DataLoader.language == "en" and str(e.get("name_en", "")) != "") else str(e.get("name", "")),
			"hp": int(e.get("hp", 0)),
			"attack": int(e.get("attack", 0)),
			"element": str(e.get("element", "none")),
			"deck": str(e.get("deck", "")),
			"hq": str(e.get("hq", "")),
			"nation": nat,
			"nation_name": UiText.t("nation_" + nat),
			"level": str(e.get("level", "")),
			"desc": str(e.get("desc_en", "")) if (DataLoader.language == "en" and str(e.get("desc_en", "")) != "") else str(e.get("desc", "")),
		})
	return out


## 按钮的可用状态。continue 取决于槽位 1 有没有存档。
func button_states() -> Dictionary:
	return {
		"new_game": true,
		"continue": SaveSystem.has_save(SAVE_SLOT),
		"story": true,
		"settings": true,
		"quit": true,
	}


func has_continue() -> bool:
	return SaveSystem.has_save(SAVE_SLOT)


# ---------------------------------------------------------------- 内部

## 扫 data/decks/ 下的 *.json，排除掉敌方关卡用的那几套。
## 敌方牌组用 enemy_ 前缀命名（见 data/tables/enemies.json 的 deck 字段），
## 这样「加一套玩家牌组 = 丢一个 json 进去」，不用改这个文件。
func _list_deck_paths() -> Array:
	var out: Array = []
	var dir := DirAccess.open(DECKS_DIR)
	if dir == null:
		return out
	dir.list_dir_begin()
	var fn := dir.get_next()
	while fn != "":
		# 跳过敌方牌组（enemy_*）与默认兜底牌组（player_deck.json）。
		# player_deck.json 只是「battle_screen 找不到选中的牌组时」的兜底，
		# 它和 deck_01 内容相同，列出来菜单里会出现两条一模一样的「烈焰快攻」。
		if dir.current_is_dir() or not fn.ends_with(".json"):
			fn = dir.get_next()
			continue
		if fn.begins_with("enemy_") or fn == "player_deck.json":
			fn = dir.get_next()
			continue
		out.append(DECKS_DIR + fn)
		fn = dir.get_next()
	dir.list_dir_end()
	out.sort()      # 目录顺序不保证稳定，排序后菜单里每次顺序一致
	return out
