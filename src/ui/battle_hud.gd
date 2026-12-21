extends RefCounted
## battle_hud.gd —— BattleScreen 的「KARDS 式 HUD / 战报字段 / 场地展示区 / 反制席标签」子域（自 battle_screen.gd 逐字搬出，行为不变）。
##
## HUD 与战报刷新：_refresh_hud / _refresh_field_zone / _refresh_fields / _refresh_counters。
## 只读快照并写节点文字，不创建节点、不调 core。
##
## 【接入】battle_screen.gd 的 _ready() 里 `_h_hud = BattleHud.new(self)` 组合进来；不新增节点、不新增信号。
## 所有状态与节点都经 `screen`（BattleScreen 实例，静态类型为基类 BattleScreenBase）读写；
## 对外入口仍是 BattleScreen 上同名的 thin delegate，`screen.call(...)` / `get("...")` 全部照旧。

const BattleScreenBase := preload("res://src/ui/battle_screen_base.gd")

## 宿主 BattleScreen（由 battle_screen.gd 在 _ready() 里注入）。
var screen: BattleScreenBase


func _init(host: BattleScreenBase) -> void:
	screen = host


# ================================================================ 刷新

## KARDS 式 HUD 的每帧刷新：敌方手牌张数、双方指挥点、场地牌四槽。
##
## 这三块都是「看一眼就知道局势」的信息，之前完全没有（敌方手牌完全不可见、
## 指挥点只在顶栏一行小字里、场地牌只有一行「名字·回合」文字）。
func _refresh_hud(sheet: Dictionary) -> void:
	if screen._hud == null:
		return
	var eh: Array = sheet.get("enemy_hand", [])
	screen._hud.call("set_enemy_hand", eh.size())
	# 敌方上限曾经错写成 sheet["max_energy"]（=我方上限）—— 双方上限不同时
	# 指挥点框会显示错的「当前/上限」。snapshot 现在有 enemy_max_energy 了。
	screen._hud.call("set_energy",
		int(sheet.get("energy", 0)), int(sheet.get("max_energy", 0)),
		int(sheet.get("enemy_energy", 0)), int(sheet.get("enemy_max_energy", 0)))
	screen._refresh_field_zone(sheet)


## 场地牌展示区：把 snapshot 的 fields 转成 FieldZone 要的 entries。
## 只显示**我方的**四槽（敌方场地的信息保留原来那行文字，不占左栏空间）。
func _refresh_field_zone(sheet: Dictionary) -> void:
	if screen._field_zone == null:
		return
	var fp: Array = sheet.get("fields", {}).get("player", [])
	var byid := {}
	var entries: Array = []
	for f in fp:
		var cid := str(f.get("id", ""))
		if cid == "":
			continue
		if byid.is_empty():
			for c in DataLoader.load_cards():
				byid[str(c.id)] = c
		var c: Card = byid.get(cid, null)
		entries.append({
			"id": cid,
			"name": str(f.get("name", cid)),
			"desc": str(c.desc) if c != null else "",
			"turns": int(f.get("turns", 0)),
			"nation": str(c.nation) if c != null else "",
			"element": str(c.element) if c != null else "",
		})
	screen._field_zone.call("set_fields", entries)


## 场地栏：「名字×2」。没有场地时显示占位，让玩家知道这个机制存在。
func _refresh_fields(sheet: Dictionary) -> void:
	var fp: Array = sheet.get("fields", {}).get("player", [])
	var fe: Array = sheet.get("fields", {}).get("enemy", [])
	var parts: Array[String] = []
	for f in fp:
		parts.append(UiText.tf("battle_field_fmt", [str(f.get("name", "")),
			int(f.get("turns", 0))]))
	# 制式装备挂同一行：它也是「我方阵营里常驻的东西」，
	# 单开一行会让左侧空隙更碎，所以拼在场地后面。
	var eq: Array = sheet.get("equips", {}).get("player", [])
	for e2 in eq:
		parts.append(screen.U("battle_equip_short") + str(e2.get("name", "")))
	# 没场地就整行隐藏：常驻两行「-」会把战线上的空白挤得很脏。
	if parts.is_empty():
		screen._field_player.text = ""
		screen._field_player.visible = false
	else:
		screen._field_player.text = UiText.t("field_player") + " " + " ".join(parts)
		screen._field_player.visible = true
	var parts2: Array[String] = []
	for f in fe:
		parts2.append(UiText.tf("battle_field_fmt", [str(f.get("name", "")),
			int(f.get("turns", 0))]))
	var eq2: Array = sheet.get("equips", {}).get("enemy", [])
	for e3 in eq2:
		parts2.append(screen.U("battle_equip_short") + str(e3.get("name", "")))
	if parts2.is_empty():
		screen._field_enemy.text = ""
		screen._field_enemy.visible = false
	else:
		screen._field_enemy.text = UiText.t("field_enemy") + " " + " ".join(parts2)
		screen._field_enemy.visible = true


## 右键点按总部 = 放总部技能（不需要目标的那些）。
## 反制席标签。只在真有牌时显示 —— 空的时候连「0/3」都不写，
## 否则玩家一眼就知道「对面有没有反制」，而规则要求他不知道。
func _refresh_counters(sheet: Dictionary) -> void:
	if screen._counter_label == null:
		return
	var n := int((sheet.get("counter_count", {}) as Dictionary).get("player", 0))
	if n <= 0:
		screen._counter_label.text = ""
		screen._counter_label.visible = false
		return
	var cap := int(sheet.get("counter_slots", 3))
	screen._counter_label.visible = true
	var names: Array[String] = []
	for c in screen.battle.counters_of("player"):
		names.append(str(c.get("name", "")))
	screen._counter_label.text = UiText.tf("battle_counter_slot", [n, cap])
	# 顿号也是文案：拼在 tooltip 里一样属于界面文字，走 key 而不是字面量。
	screen._counter_label.tooltip_text = UiText.t("battle_list_sep").join(names)
