extends RefCounted
## 主菜单的数据层：关卡列表来自数据表，按钮可用性来自存档状态。
##
## 规格：docs/implementation-tasks.md §37.10
##
## 【硬约束：本文件不许出现任何卡牌名 / 敌人名】
## ui_menu_test 会把 data/tables 里的中文名逐个当成子串在本文件里搜，命中即判红。
## 所以关卡名字一律从 DataLoader 读，绝不写死；这也是「加一张敌人卡不用改 UI」的前提。

const ENEMIES_PATH := "res://data/tables/enemies.json"
const SAVE_SLOT := 1


## 关卡列表：[{id, display_name, hp, attack, ...}]，条数与 enemies.json 一致。
func level_entries() -> Array:
	var out: Array = []
	for u in DataLoader.load_enemies(ENEMIES_PATH):
		out.append({
			"id": str(u.id),
			"display_name": str(u.display_name),
			"hp": int(u.max_hp),
			"attack": int(u.attack),
			"element": str(u.element),
		})
	return out


## 四个按钮的可用状态。continue 取决于槽位 1 有没有存档。
func button_states() -> Dictionary:
	return {
		"new_game": true,
		"continue": SaveSystem.has_save(SAVE_SLOT),
		"settings": true,
		"quit": true,
	}


func has_continue() -> bool:
	return SaveSystem.has_save(SAVE_SLOT)
